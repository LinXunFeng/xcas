import Foundation
import XcasCore

private struct PubConfig: Decodable {
  struct Package: Decodable {
    let name: String
    let rootUri: String
  }

  let generator: String
  let configVersion: Int
  let packages: [Package]
}

private struct PubGraph: Decodable {
  let roots: Set<String>
}

struct PubPreflight {
  private let root: URL
  private let app: URL
  private let inputs: [URL: Date]
  let lockDate: Date
  let configDate: Date

  private var lock: URL { root.appendingPathComponent("pubspec.lock") }
  private var config: URL { root.appendingPathComponent(".dart_tool/package_config.json") }
  private var needsLock: Bool { inputs.values.contains { $0 > lockDate } }
  var stale: Bool { needsLock || lockDate > configDate }

  // A rechecked-out app may not yet have its workspace_ref.json. Verify membership
  // using Pub's resolved roots rather than trusting an unrelated parent lockfile.
  init?(directory: URL) {
    var directory = directory
    while directory.path != "/"
      && !files.fileExists(atPath: directory.appendingPathComponent("pubspec.yaml").path)
    {
      directory.deleteLastPathComponent()
    }
    app = directory
    while directory.path != "/" {
      let tool = directory.appendingPathComponent(".dart_tool")
      if files.fileExists(atPath: tool.appendingPathComponent("package_config.json").path) { break }
      directory.deleteLastPathComponent()
    }
    root = directory
    let tool = root.appendingPathComponent(".dart_tool")
    let decoder = JSONDecoder()
    let graphURL = tool.appendingPathComponent("package_graph.json")
    let configURL = tool.appendingPathComponent("package_config.json")
    guard root.path != "/", tool.resolvingSymlinksInPath().path == tool.path,
      let lockDate = Self.date(root.appendingPathComponent("pubspec.lock")),
      let configDate = Self.date(configURL), Self.date(graphURL) != nil,
      let config = try? decoder.decode(PubConfig.self, from: Data(contentsOf: configURL)),
      config.generator == "pub", config.configVersion == 2,
      let graph = try? decoder.decode(PubGraph.self, from: Data(contentsOf: graphURL))
    else { return nil }
    var dates = [URL: Date]()
    let members = config.packages.filter { graph.roots.contains($0.name) }
    guard Set(members.map(\.name)) == graph.roots else { return nil }
    for package in members {
      guard let member = URL(string: package.rootUri, relativeTo: tool)?.absoluteURL,
        member.isFileURL, member.pathComponents.starts(with: root.pathComponents),
        member.resolvingSymlinksInPath().path == member.path
      else { return nil }
      let manifest = member.appendingPathComponent("pubspec.yaml")
      guard let date = Self.date(manifest) else { return nil }
      dates[manifest] = date
      let overrides = member.appendingPathComponent("pubspec_overrides.yaml")
      if files.fileExists(atPath: overrides.path) {
        guard let date = Self.date(overrides) else { return nil }
        dates[overrides] = date
      }
    }
    guard dates[app.appendingPathComponent("pubspec.yaml")] != nil,
      dates[root.appendingPathComponent("pubspec.yaml")] != nil
    else { return nil }
    self.inputs = dates
    self.lockDate = lockDate
    self.configDate = configDate
  }

  private static func date(_ url: URL) -> Date? {
    guard let attrs = try? files.attributesOfItem(atPath: url.path),
      attrs[.type] as? FileAttributeType == .typeRegular
    else { return nil }
    return attrs[.modificationDate] as? Date
  }

  // Pub can leave identical files untouched even after successful validation.
  private func touch(_ url: URL, at time: timespec) -> Bool {
    let fd = open(url.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
    guard fd >= 0 else { return false }
    defer { close(fd) }
    var info = stat()
    return fstat(fd, &info) == 0 && info.st_mode & S_IFMT == S_IFREG && info.st_nlink == 1
      && futimens(fd, [info.st_atimespec, time]) == 0
  }

  private func snapshot() throws -> [URL: Data] {
    var result = [lock: try Data(contentsOf: lock)]
    for file in inputs.keys { result[file] = try Data(contentsOf: file) }
    return result
  }

  func repair(validate: () throws -> Bool) rethrows -> Bool {
    guard stale else { return false }
    let directory = open(root.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    guard directory >= 0 else { return false }
    defer { close(directory) }
    // Never advance a timestamp past an edit made while Pub was running.
    var start = timespec()
    let now = Date()
    guard flock(directory, LOCK_EX | LOCK_NB) == 0,
      clock_gettime(CLOCK_REALTIME, &start) == 0,
      inputs.values.allSatisfy({ $0 <= now }), lockDate <= now, configDate <= now,
      let contents = try? snapshot(), try validate()
    else { return false }

    func unchanged() -> PubPreflight? {
      guard let current = PubPreflight(directory: app), current.root == root,
        current.inputs == inputs, (try? current.snapshot()) == contents
      else { return nil }
      return current
    }

    guard let checked = unchanged() else { return false }
    if !checked.stale { return true }
    guard checked.lockDate <= now else { return false }
    if checked.needsLock && !touch(lock, at: start) { return false }
    if checked.configDate <= now && !touch(config, at: start) { return false }
    return unchanged()?.stale == false
  }
}

extension Invocation {
  func checkPub(enabled: Bool, dryRun: Bool) {
    let flags = action.prefix { $0 != "--" }
    guard enabled, tool == .flutter,
      !flags.contains(where: { $0 == "--packages" || $0.hasPrefix("--packages=") }),
      let check = PubPreflight(directory: cwd), check.stale
    else { return }
    guard !dryRun, !flags.contains("--dry-run"), !flags.contains("--no-pub") else {
      log(
        Language.current.text(
          "Stale Pub timestamps detected. Skipping repair for preview or --no-pub.",
          "检测到过期的 Pub 时间戳。预览或使用 --no-pub 时跳过修复。"))
      return
    }
    let repaired = check.repair {
      let prefix = Array(command.dropLast(action.count))
      let get = prefix + ["pub", "get", "--offline", "--enforce-lockfile"]
      return (try? probe(get, timeout: flutterAction.first == "run" ? 10 : 60, discardOutput: true))
        != nil
    }
    log(
      repaired
        ? Language.current.text(
          "Verified locked dependencies and refreshed Pub timestamps.",
          "已验证锁定的依赖并刷新 Pub 时间戳。")
        : Language.current.text(
          "Could not refresh Pub timestamps. Continuing with the original Flutter command.",
          "无法刷新 Pub 时间戳。继续执行原 Flutter 命令。"))
  }
}
