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
  private func touch(_ url: URL, at time: timespec) throws {
    let name = url.lastPathComponent
    let fd = open(url.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
    guard fd >= 0 else { throw systemFailure("open \(name)", "打开 \(name)") }
    defer { close(fd) }
    var info = stat()
    guard fstat(fd, &info) == 0 else { throw systemFailure("inspect \(name)", "检查 \(name)") }
    guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else {
      throw Failure("\(name) is not a regular file with one link", "\(name) 不是单链接的普通文件")
    }
    guard futimens(fd, [info.st_atimespec, time]) == 0 else {
      throw systemFailure("update \(name) timestamp", "更新 \(name) 时间戳")
    }
  }

  private func snapshot() throws -> [URL: Data] {
    var result = [URL: Data]()
    for file in [lock] + inputs.keys {
      do {
        result[file] = try Data(contentsOf: file)
      } catch {
        let name = file.lastPathComponent
        let code = (error as NSError).code
        throw Failure("cannot read \(name) (error \(code))", "无法读取 \(name)（错误码 \(code)）")
      }
    }
    return result
  }

  func repair(validate: () throws -> Void) throws {
    guard stale else { return }
    let directory = open(root.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    guard directory >= 0 else { throw systemFailure("open Pub workspace", "打开 Pub 工作区") }
    defer { close(directory) }
    // Never advance a timestamp past an edit made while Pub was running.
    var start = timespec()
    let now = Date()
    guard flock(directory, LOCK_EX | LOCK_NB) == 0 else {
      throw systemFailure("lock Pub workspace", "锁定 Pub 工作区")
    }
    guard clock_gettime(CLOCK_REALTIME, &start) == 0 else {
      throw systemFailure("read system clock", "读取系统时间")
    }
    if let file = inputs.first(where: { $0.value > now })?.key
      ?? (lockDate > now ? lock : configDate > now ? config : nil)
    {
      let name = file.lastPathComponent
      throw Failure("\(name) timestamp is in the future", "\(name) 时间戳晚于当前时间")
    }
    let contents = try snapshot()
    try validate()

    func unchanged() throws -> PubPreflight {
      guard let current = PubPreflight(directory: app), current.root == root else {
        throw Failure("Pub workspace metadata changed or is unreadable", "Pub 工作区元数据已变更或无法读取")
      }
      guard current.inputs == inputs else {
        throw Failure("Pub manifests or overrides changed", "Pub 清单或覆盖配置已变更")
      }
      let latest = try current.snapshot()
      if let file = contents.first(where: { latest[$0.key] != $0.value })?.key {
        let name = file.lastPathComponent
        throw Failure("\(name) changed during validation", "验证期间 \(name) 已变更")
      }
      return current
    }

    let checked = try unchanged()
    guard checked.stale else { return }
    guard checked.lockDate <= now else {
      throw Failure("pubspec.lock timestamp changed during validation", "验证期间 pubspec.lock 时间戳已变更")
    }
    if checked.needsLock { try touch(lock, at: start) }
    if checked.configDate <= now { try touch(config, at: start) }
    guard try !unchanged().stale else {
      throw Failure("Pub timestamps are still stale after refresh", "刷新后 Pub 时间戳仍然过期")
    }
  }
}

private func systemFailure(_ operation: String, _ chinese: String, code: Int32 = errno) -> Failure {
  let reason = String(cString: strerror(code))
  return Failure("cannot \(operation) (\(reason))", "无法\(chinese)（\(Failure.chineseReason(code))）")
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
    let language = Language.current
    do {
      try check.repair {
        let prefix = Array(command.dropLast(action.count))
        let get = prefix + ["pub", "get", "--offline", "--enforce-lockfile"]
        try validatePub(get, timeout: flutterAction.first == "run" ? 10 : 60)
      }
      log(
        language.text(
          "Verified locked dependencies and refreshed Pub timestamps.",
          "已验证锁定的依赖并刷新 Pub 时间戳。"))
    } catch {
      let reason = language.message(error)
      log(
        language.text(
          "Could not refresh Pub timestamps: \(reason). Continuing with the original Flutter command.",
          "无法刷新 Pub 时间戳：\(reason)。继续执行原 Flutter 命令。"))
    }
  }
}

func validatePub(_ command: [String], timeout: TimeInterval) throws {
  guard let (task, stderr) = try runProbe(command, timeout: timeout, stderr: true) else {
    let seconds = timeout.formatted(.number.locale(Locale(identifier: "en_US_POSIX")))
    throw Failure("pub get timed out after \(seconds)s", "pub get 超时（\(seconds) 秒）")
  }
  let status = task.terminationStatus
  if task.terminationReason == .uncaughtSignal {
    throw Failure("pub get killed by signal \(status)", "pub get 被信号 \(status) 终止")
  }
  guard status == 0 else { throw pubFailure(status: status, stderr: stderr) }
}

// Pub diagnostics may contain private dependency names, URLs and credentials.
func pubFailure(status: Int32, stderr: String) -> Failure {
  let message = stderr.lowercased()
  let exit = "pub get exited with code \(status)"
  let zh = "pub get 退出码 \(status)"
  if message.contains("could not find package") && message.contains("in cache") {
    return Failure("\(exit) (offline cache miss)", "\(zh)（离线缓存缺失）")
  }
  if message.contains("unable to satisfy `pubspec.yaml` using `pubspec.lock`") {
    return Failure("\(exit) (pubspec.lock needs updating)", "\(zh)（需要更新 pubspec.lock）")
  }
  if message.contains("version solving failed") {
    return Failure("\(exit) (version solving failed)", "\(zh)（依赖版本解析失败）")
  }
  return Failure(exit, zh)
}
