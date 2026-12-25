import CryptoKit
import XCTest
import XcasCore

@testable import xcas

final class UpdateTests: XCTestCase {
  let home = files.temporaryDirectory.appendingPathComponent("update \(UUID())")
    .resolvingSymlinksInPath()
  let marker = "com.linxunfeng.xcas.installer"

  override func tearDownWithError() throws {
    if files.fileExists(atPath: home.path) { try files.removeItem(at: home) }
  }

  func testOptionsAndVersions() throws {
    XCTAssertEqual(try Options(["update"]).operation, .update)
    XCTAssertEqual(try Options(["update", "--check"]).args, ["--check"])
    for args in [["--check", "--check"], ["--"], ["--yes"], ["xcas"]] {
      XCTAssertThrowsError(try Options(["update"] + args))
    }
    let release = Release(tagName: "v0.10.0", assets: [])
    XCTAssertTrue(try release.isNewer(than: "0.9.99"))
    XCTAssertFalse(try release.isNewer(than: "0.10.0"))
    XCTAssertFalse(try release.isNewer(than: "1.0.0"))
    for tag in ["0.5.0", "v1.2", "v1.2.3-beta", "v1.02.3", "v1.2.3/other", "v1.-2.3"] {
      XCTAssertThrowsError(try Release(tagName: tag, assets: []).isNewer(than: cliVersion))
    }
  }

  func testCheckAndNoDowngrade() throws {
    for (tag, check) in [("v99.0.0", true), ("v" + cliVersion, false), ("v0.0.1", false)] {
      try Release(tagName: tag, assets: []).apply(checkOnly: check, binary: nil, home: home) { _ in
        XCTFail("Unexpected archive download")
        return Data()
      }
    }
  }

  private func run(_ executable: String, _ args: [String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = args
    try process.run()
    process.waitUntilExit()
    XCTAssertEqual(process.terminationStatus, 0)
  }

  private let helpers = ["xcas-server", "xcas-proxy", "xcas.init.gradle"]

  private func shellRelease(version: String) throws -> (Release, Data, Data) {
    let candidate = Data("#!/bin/sh\necho xcas \(version)\n".utf8)
    try candidate.write(to: home.appendingPathComponent("xcas"))
    let tar = home.appendingPathComponent("archive")
    for name in helpers {
      try Data(name.utf8).write(to: home.appendingPathComponent(name))
    }
    let args = ["-czf", tar.path, "-C", home.path, "xcas"]
    try run("/usr/bin/tar", args + helpers)
    let archive = try Data(contentsOf: tar)
    let digest = SHA256.hash(data: archive).map { String(format: "%02x", $0) }.joined()
    let asset = Release.Asset(name: "xcas-macos.tar.gz", digest: "sha256:" + digest)
    return (Release(tagName: "v" + version, assets: [asset]), archive, candidate)
  }

  func testShellUpdate() throws {
    let bin = home.appendingPathComponent(".local/bin")
    try files.createDirectory(at: bin, withIntermediateDirectories: true)
    let target = bin.appendingPathComponent("xcas")
    let old = Data("source build".utf8)
    try old.write(to: target)
    let (release, archive, candidate) = try shellRelease(version: "99.0.0")
    XCTAssertThrowsError(
      try release.apply(checkOnly: false, binary: target, home: home) { _ in
        XCTFail("Unmarked source build")
        return archive
      })
    try run("/usr/bin/xattr", ["-w", marker, cliVersion, target.path])
    XCTAssertThrowsError(
      try release.apply(checkOnly: false, binary: target, home: home) { _ in Data() })
    let wrong = Release(tagName: "v99.0.1", assets: release.assets)
    XCTAssertThrowsError(
      try wrong.apply(checkOnly: false, binary: target, home: home) { _ in archive })
    XCTAssertEqual(try Data(contentsOf: target), old)
    let blocked = bin.appendingPathComponent("xcas.init.gradle")
    try files.createDirectory(at: blocked, withIntermediateDirectories: false)
    XCTAssertThrowsError(
      try release.apply(checkOnly: false, binary: target, home: home) { _ in archive })
    XCTAssertFalse(files.fileExists(atPath: bin.appendingPathComponent("xcas-server").path))
    try files.removeItem(at: blocked)
    try release.apply(checkOnly: false, binary: target, home: home) { url in
      XCTAssertEqual(
        url, "https://github.com/LinXunFeng/xcas/releases/download/v99.0.0/xcas-macos.tar.gz")
      return archive
    }
    XCTAssertEqual(try Data(contentsOf: target), candidate)
    var value = [UInt8](repeating: 0, count: 6)
    XCTAssertEqual(getxattr(target.path, marker, &value, value.count, 0, 0), 6)
    XCTAssertEqual(String(decoding: value, as: UTF8.self), "99.0.0")
    XCTAssertEqual(
      try files.contentsOfDirectory(atPath: bin.path).sorted(), ["xcas"] + helpers.sorted())
    for name in helpers {
      let path = bin.appendingPathComponent(name)
      XCTAssertEqual(try Data(contentsOf: path), Data(name.utf8))
      XCTAssertEqual(files.isExecutableFile(atPath: path.path), name != "xcas.init.gradle")
    }
    XCTAssertTrue(files.isExecutableFile(atPath: target.path))
  }

  func testRepairOldInstallerAtCurrentVersion() throws {
    let bin = home.appendingPathComponent(".local/bin")
    try files.createDirectory(at: bin, withIntermediateDirectories: true)
    let target = bin.appendingPathComponent("xcas")
    try Data("old".utf8).write(to: target)
    try run("/usr/bin/xattr", ["-w", marker, cliVersion, target.path])
    let (release, archive, _) = try shellRelease(version: cliVersion)
    try release.apply(checkOnly: false, binary: target, home: home) { _ in archive }
    for name in helpers {
      XCTAssertEqual(try Data(contentsOf: bin.appendingPathComponent(name)), Data(name.utf8))
    }
    try release.apply(checkOnly: false, binary: target, home: home) { _ in
      XCTFail("All helpers are already present")
      return archive
    }
  }

  private func makeBrew() throws -> (binary: URL, receipt: URL, tap: URL) {
    let keg = home.appendingPathComponent("Cellar/xcas/\(cliVersion)")
    let bin = home.appendingPathComponent("bin")
    let tap = home.appendingPathComponent("tap")
    for directory in [
      keg.appendingPathComponent("bin"), bin, tap.appendingPathComponent("Formula"),
    ] {
      try files.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    let binary = bin.appendingPathComponent("xcas")
    let target = keg.appendingPathComponent("bin/xcas")
    try Data("old".utf8).write(to: target)
    try files.createSymbolicLink(at: binary, withDestinationURL: target)
    let receipt = keg.appendingPathComponent("INSTALL_RECEIPT.json")
    let brew = bin.appendingPathComponent("brew")
    let script = """
      #!/bin/sh
      set -eu
      test "$HOMEBREW_NO_AUTO_UPDATE" = 1
      test "$HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK" = 1
      test "$HOMEBREW_NO_INSTALL_CLEANUP" = 1
      cd "$(dirname "$0")"
      case "$*" in
        "outdated --json=v2 --formula homebrew/core/xcas")
          test "$HOMEBREW_FORCE_API_AUTO_UPDATE" = 1
          test "$HOMEBREW_API_AUTO_UPDATE_SECS" = 0
          cat ../outdated.json
          exit 1 ;;
        "--repo LinXunFeng/tap") cd ../tap && pwd ;;
        "upgrade --formula homebrew/core/xcas"|"upgrade LinXunFeng/tap/xcas")
          echo "$*" > ../upgrade-command
          test ! -f ../fail-upgrade
          printf '#!/bin/sh\\necho xcas 99.0.0\\n' > xcas
          chmod +x xcas ;;
        *) exit 1 ;;
      esac
      """
    try Data(script.utf8).write(to: brew)
    try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: brew.path)
    return (binary, receipt, tap)
  }

  func testCoreUpgradeStaysOnCore() throws {
    let (binary, receipt, _) = try makeBrew()
    try Data(#"{"source":{"tap":"homebrew/core"}}"#.utf8).write(to: receipt)
    let metadata = home.appendingPathComponent("outdated.json")
    let release = Release(tagName: "v99.0.0", assets: [])
    func upgrade(check: Bool = false) throws {
      try release.apply(
        checkOnly: check, binary: binary, home: home,
        refresh: { _ in
          XCTFail("Core must not refresh a custom tap")
        }
      ) { _ in
        XCTFail("Core must not download a shell release")
        return Data()
      }
    }
    try upgrade(check: true)
    let command = home.appendingPathComponent("upgrade-command")
    for json in [
      #"{"formulae":[{"name":"xcas","current_version":"99.0.0"}]}"#,
      "invalid", #"{"formulae":[]}"#,
      #"{"formulae":[{"name":"other","current_version":"99.0.0","pinned":false}]}"#,
      #"{"formulae":[{"name":"xcas","current_version":"98.0.0","pinned":false}]}"#,
      #"{"formulae":[{"name":"xcas","current_version":"99.0.0_beta","pinned":false}]}"#,
      #"{"formulae":[{"name":"xcas","current_version":"99.0.0","pinned":true}]}"#,
    ] {
      try Data(json.utf8).write(to: metadata)
      XCTAssertThrowsError(try upgrade(), json)
      XCTAssertFalse(files.fileExists(atPath: command.path))
      XCTAssertEqual(try Data(contentsOf: binary), Data("old".utf8))
    }
    let failure = home.appendingPathComponent("fail-upgrade")
    try Data().write(to: failure)
    let available = #"{"formulae":[{"name":"xcas","current_version":"99.0.0","pinned":false}]}"#
    try Data(available.utf8).write(to: metadata)
    XCTAssertThrowsError(try upgrade())
    try files.removeItem(at: failure)
    try files.removeItem(at: command)
    try upgrade()
    XCTAssertEqual(
      try String(contentsOf: command, encoding: .utf8), "upgrade --formula homebrew/core/xcas\n")
    try files.removeItem(at: command)
    try Data(available.replacingOccurrences(of: "99.0.0", with: "99.0.0_1").utf8).write(
      to: metadata)
    try upgrade()
    XCTAssertTrue(files.fileExists(atPath: command.path))
  }

  func testCustomTapRequiresMatchingReceiptAndFormula() throws {
    let (binary, receipt, tap) = try makeBrew()
    let formula = tap.appendingPathComponent("Formula/xcas.rb")
    let content = Data("published".utf8)
    let digest = SHA256.hash(data: content).map { String(format: "%02x", $0) }.joined()
    let release = Release(
      tagName: "v99.0.0", assets: [.init(name: "xcas.rb", digest: "sha256:" + digest)])
    var refreshes = 0
    func upgrade() throws {
      try release.apply(
        checkOnly: false, binary: binary, home: home,
        refresh: { path in
          XCTAssertEqual(path, tap.path)
          refreshes += 1
        }
      ) { _ in
        XCTFail("Homebrew owns the download")
        return Data()
      }
    }
    try Data(#"{"source":{"tap":"other/tap"}}"#.utf8).write(to: receipt)
    XCTAssertThrowsError(try upgrade())
    XCTAssertEqual(refreshes, 0)
    try Data(#"{"source":{"tap":"linxunfeng/tap"}}"#.utf8).write(to: receipt)
    try Data("stale".utf8).write(to: formula)
    XCTAssertThrowsError(try upgrade())
    XCTAssertEqual(try Data(contentsOf: binary), Data("old".utf8))
    try content.write(to: formula)
    try upgrade()
    XCTAssertEqual(refreshes, 2)
    XCTAssertEqual(
      try String(contentsOf: home.appendingPathComponent("upgrade-command"), encoding: .utf8),
      "upgrade LinXunFeng/tap/xcas\n")
  }
}
