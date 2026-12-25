import CryptoKit
import Foundation
import XcasCore

private let marker = "com.linxunfeng.xcas.installer"
private let invalidRelease = Failure("Invalid xcas release metadata", "xcas 发布信息无效")
private let unmanaged = Failure(
  "Unknown installation. Rebuild from source or reinstall with the official installer.",
  "无法确认安装来源。请重新编译源码或使用官方安装脚本重新安装。")

private func output(_ executable: String, _ arguments: [String], brew: Bool = false) throws -> Data
{
  let process = Process()
  process.executableURL = URL(fileURLWithPath: executable)
  process.arguments = arguments
  let outdated = brew && arguments.first == "outdated"
  if brew || executable == "/usr/bin/git" {
    var env = environment
    for key in [
      "GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR", "GIT_INDEX_FILE", "GIT_OBJECT_DIRECTORY",
    ] {
      env.removeValue(forKey: key)
    }
    env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
    env["HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK"] = "1"
    env["HOMEBREW_NO_INSTALL_CLEANUP"] = "1"
    if outdated {
      // Revalidate API metadata without updating Homebrew or other taps.
      env["HOMEBREW_FORCE_API_AUTO_UPDATE"] = "1"
      env["HOMEBREW_API_AUTO_UPDATE_SECS"] = "0"
      env.removeValue(forKey: "HOMEBREW_API_UPDATED")
    }
    process.environment = env
  }
  let pipe = Pipe()
  process.standardOutput = pipe
  try process.run()
  let data = pipe.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  // A named formula with an available update makes brew outdated exit 1.
  guard process.terminationReason == .exit,
    process.terminationStatus == 0 || (outdated && process.terminationStatus == 1 && !data.isEmpty)
  else {
    let tool = process.executableURL!.lastPathComponent
    throw Failure("Update failed running \(tool)", "升级失败，执行 \(tool) 出错")
  }
  return data
}

private func download(_ url: String) throws -> Data {
  try output("/usr/bin/curl", ["-qfsSL", "--proto", "=https", "--max-time", "90", url])
}

struct Release: Decodable {
  struct Asset: Decodable {
    let name: String
    let digest: String?
  }
  let tagName: String
  let assets: [Asset]

  var version: String { String(tagName.dropFirst()) }

  func isNewer(than current: String) throws -> Bool {
    func parts(_ value: String) throws -> [Int] {
      let numbers = value.split(separator: ".").compactMap { Int($0) }
      guard numbers.count == 3, numbers.allSatisfy({ $0 >= 0 }),
        numbers.map(String.init).joined(separator: ".") == value
      else { throw invalidRelease }
      return numbers
    }
    guard tagName.hasPrefix("v") else { throw invalidRelease }
    return try parts(current).lexicographicallyPrecedes(parts(version))
  }

  private func verify(_ data: Data, name: String) throws {
    let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    guard assets.contains(where: { $0.name == name && $0.digest == "sha256:" + digest }) else {
      throw Failure(
        "SHA-256 mismatch for \(name). Try again later.", "\(name) 的 SHA-256 不匹配，请稍后重试。")
    }
  }

  private static let helpers = ["xcas-server", "xcas-proxy", "xcas.init.gradle"]

  private func installShell(at target: URL, fetch: (String) throws -> Data) throws {
    let original = try FileHandle(forReadingFrom: target)
    defer { try? original.close() }
    guard flock(original.fileDescriptor, LOCK_EX | LOCK_NB) == 0 else {
      throw Failure("Another update is running", "已有升级任务正在运行")
    }
    func marked() -> Bool {
      var bytes = [UInt8](repeating: 0, count: cliVersion.utf8.count)
      return getxattr(target.path, marker, &bytes, bytes.count, 0, XATTR_NOFOLLOW) == bytes.count
        && bytes.elementsEqual(cliVersion.utf8)
    }
    guard marked() else { throw unmanaged }
    let archive = try fetch(
      "https://github.com/LinXunFeng/xcas/releases/download/\(tagName)/xcas-macos.tar.gz")
    try verify(archive, name: "xcas-macos.tar.gz")
    let staging = target.deletingLastPathComponent().appendingPathComponent(".xcas-\(UUID())")
    try files.createDirectory(
      at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? files.removeItem(at: staging) }
    let tar = staging.appendingPathComponent("archive")
    try archive.write(to: tar)
    let candidate = staging.appendingPathComponent("xcas")
    // Stream only known files so archive entries cannot create links or write other paths.
    // Install the CLI last so an interrupted upgrade can be retried with the old version.
    let names = Self.helpers + ["xcas"]
    let bin = target.deletingLastPathComponent()
    for name in names {
      let file = staging.appendingPathComponent(name)
      let data = try output("/usr/bin/tar", ["-xOzf", tar.path, name])
      guard !data.isEmpty else { throw invalidRelease }
      var directory: ObjCBool = false
      if files.fileExists(atPath: bin.appendingPathComponent(name).path, isDirectory: &directory),
        directory.boolValue
      {
        throw POSIXError(.EISDIR)
      }
      try data.write(to: file)
      let mode = name == "xcas.init.gradle" ? 0o644 : 0o755
      try files.setAttributes([.posixPermissions: mode], ofItemAtPath: file.path)
    }
    try checkVersion(candidate)
    _ = try output("/usr/bin/xattr", ["-w", marker, version, candidate.path])
    guard marked() else { throw unmanaged }
    for name in names {
      let source = staging.appendingPathComponent(name)
      guard rename(source.path, bin.appendingPathComponent(name).path) == 0 else {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
      }
    }
  }

  private func checkVersion(_ executable: URL) throws {
    guard try output(executable.path, ["--version"]) == Data("xcas \(version)\n".utf8) else {
      throw Failure("Expected xcas \(version)", "预期版本为 xcas \(version)")
    }
  }

  private enum Tap: String {
    case core = "homebrew/core"
    case custom = "linxunfeng/tap"
  }

  private func brewInstallation(for binary: URL) throws -> (prefix: URL, tap: Tap) {
    let keg = binary.deletingLastPathComponent().deletingLastPathComponent()
    let prefix = keg.deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    let receipt = keg.appendingPathComponent("INSTALL_RECEIPT.json")
    guard
      binary.path
        == prefix.appendingPathComponent("Cellar/xcas/\(keg.lastPathComponent)/bin/xcas").path,
      let data = try? Data(contentsOf: receipt),
      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let source = json["source"] as? [String: Any], let name = source["tap"] as? String,
      let tap = Tap(rawValue: name),
      prefix.appendingPathComponent("bin/xcas").resolvingSymlinksInPath().path == binary.path
    else { throw unmanaged }
    return (prefix, tap)
  }

  private static func refreshTap(_ path: String) throws {
    let git = ["-C", path]
    let origin = try output("/usr/bin/git", git + ["remote", "get-url", "origin"])
    let remote = String(decoding: origin, as: UTF8.self).trimmingCharacters(in: .newlines)
      .lowercased()
    guard
      ["https://github.com/linxunfeng/homebrew-tap", "git@github.com:linxunfeng/homebrew-tap"]
        .contains(where: { remote == $0 || remote == $0 + ".git" }),
      try output("/usr/bin/git", git + ["status", "--porcelain"]).isEmpty,
      try output("/usr/bin/git", git + ["branch", "--show-current"]) == Data("main\n".utf8)
    else {
      throw Failure(
        "Expected a clean LinXunFeng/tap checkout on main", "请确认 LinXunFeng/tap 位于 main 分支且没有本地改动")
    }
    _ = try output("/usr/bin/git", git + ["pull", "--ff-only", "origin", "main"])
  }

  private func matchesCoreVersion(_ value: String) -> Bool {
    if value == version { return true }
    // Homebrew appends a numeric revision when it rebuilds the same upstream release.
    let prefix = version + "_"
    let revision = value.dropFirst(prefix.count)
    return value.hasPrefix(prefix) && !revision.isEmpty
      && revision.allSatisfy { $0.isASCII && $0.isNumber }
  }

  private func upgradeBrew(for binary: URL, refresh: (String) throws -> Void) throws {
    let (prefix, tap) = try brewInstallation(for: binary)
    let brew = prefix.appendingPathComponent("bin/brew").path
    switch tap {
    case .core:
      let formula = "homebrew/core/xcas"
      let data = try output(brew, ["outdated", "--json=v2", "--formula", formula], brew: true)
      struct Outdated: Decodable {
        struct Formula: Decodable {
          let name: String
          let current_version: String
          let pinned: Bool
        }
        let formulae: [Formula]
      }
      guard let entries = try? JSONDecoder().decode(Outdated.self, from: data).formulae,
        entries.count <= 1, entries.allSatisfy({ $0.name == "xcas" })
      else {
        throw Failure("Unexpected output from brew outdated", "无法识别 brew outdated 的输出")
      }
      if entries.first?.pinned == true {
        throw Failure("xcas is pinned in Homebrew", "Homebrew 已锁定 xcas 版本")
      }
      guard let entry = entries.first, matchesCoreVersion(entry.current_version) else {
        throw Failure(
          "Homebrew core does not offer xcas \(version) yet. Retry later.",
          "Homebrew 官方源暂未提供 xcas \(version)，请稍后重试。")
      }
      _ = try output(brew, ["upgrade", "--formula", formula], brew: true)
    case .custom:
      let repo = try output(brew, ["--repo", "LinXunFeng/tap"], brew: true)
      let path = String(decoding: repo, as: UTF8.self).trimmingCharacters(in: .newlines)
      guard path.hasPrefix("/") else { throw unmanaged }
      try refresh(path)
      let formula = URL(fileURLWithPath: path).appendingPathComponent("Formula/xcas.rb")
      try verify(Data(contentsOf: formula), name: "xcas.rb")
      _ = try output(brew, ["upgrade", "LinXunFeng/tap/xcas"], brew: true)
    }
    try checkVersion(prefix.appendingPathComponent("bin/xcas"))
  }

  func apply(
    checkOnly: Bool, binary: URL?, home: URL, refresh: (String) throws -> Void = Release.refreshTap,
    fetch: (String) throws -> Data
  ) throws {
    let newer = try isNewer(than: cliVersion)
    print(
      Language.current.text(
        "Installed: \(cliVersion)  Latest: \(version)",
        "当前版本：\(cliVersion)  最新版本：\(version)"))
    guard !checkOnly, newer || version == cliVersion else { return }
    let binary = binary?.resolvingSymlinksInPath()
    let bin = home.appendingPathComponent(".local/bin").resolvingSymlinksInPath()
    let shell = binary?.path == bin.appendingPathComponent("xcas").path
    // Older curl installers extracted only xcas, even from a multi-file release.
    if !newer {
      guard shell else { return }
      let missing = Self.helpers.contains {
        !files.fileExists(atPath: bin.appendingPathComponent($0).path)
      }
      guard missing else { return }
    }
    guard let binary else { throw unmanaged }
    if shell {
      try installShell(at: binary, fetch: fetch)
    } else {
      try upgradeBrew(for: binary, refresh: refresh)
    }
    print(Language.current.text("Updated to xcas \(version)", "已升级到 xcas \(version)"))
  }
}

func update(checkOnly: Bool) throws {
  let data = try download("https://api.github.com/repos/LinXunFeng/xcas/releases/latest")
  let decoder = JSONDecoder()
  decoder.keyDecodingStrategy = .convertFromSnakeCase
  let release = try decoder.decode(Release.self, from: data)
  let home =
    environment["HOME"].map { URL(fileURLWithPath: $0) } ?? files.homeDirectoryForCurrentUser
  try release.apply(
    checkOnly: checkOnly, binary: Bundle.main.executableURL, home: home, fetch: download)
}
