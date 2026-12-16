import XCTest

@testable import xcas

let flutterPrefixes = [["flutter"], ["fvm", "flutter"], ["fvm", "spawn", "3.44.9"]]

final class FlutterTargetTests: XCTestCase {
  func testBuiltInSelectorsNeverProbe() {
    for (id, expected): (String, FlutterTarget) in [
      ("chrome", .other), ("edge", .other), ("web-server", .other),
      ("android", .other), ("linux", .other), ("windows", .other),
      ("ios", .apple), ("macos", .apple), ("all", .unknown),
    ] {
      for selector in [
        ["-d", id], ["--device-id", id], ["-d" + id], ["--device-id=" + id], ["-d=" + id],
      ] {
        let args =
          ["run", "--machine", "--start-paused"] + selector + [
            "--target", "lib/main.dart", "--", "-d", "other",
          ]
        XCTAssertEqual(
          FlutterTarget.resolve(args) {
            XCTFail("unexpected probe")
            return nil
          }, expected)
      }
    }
  }

  func testExactDeviceMatch() {
    let listing =
      "List of devices attached\nopaque-123\tdevice\nemulator-5586\tdevice\n192.168.1.8:5555\tdevice\nabc\toffline\n"
    for id in ["opaque-123", "emulator-5586", "192.168.1.8:5555"] {
      XCTAssertEqual(FlutterTarget.resolve(["run", "-d", id]) { listing }, .other)
    }
    for id in ["opaque", "abc", "not-in-list", "device", "attached"] {
      XCTAssertEqual(FlutterTarget.resolve(["run", "--device-id=" + id]) { listing }, .unknown)
    }
    XCTAssertEqual(FlutterTarget.resolve(["run", "-d", "opaque"]) { nil }, .unknown)
    XCTAssertEqual(
      FlutterTarget.resolve(["run", "--dart-define=foo=-dchrome"]) {
        XCTFail()
        return nil
      }, .unknown)
  }

  func testCacheRouting() throws {
    for prefix in flutterPrefixes {
      for action in [
        ["run", "-d", "chrome"], ["-d", "chrome", "run"], ["build", "apk"], ["build", "appbundle"],
        ["build", "--help"], ["build", "bundle"], ["build", "ios", "-h"],
        ["run", "--help"], ["build", "future"], ["attach"],
        ["devices", "--machine"],
      ] {
        XCTAssertEqual(try Invocation(prefix + action).route, .passthrough)
      }
      for action in [
        ["run", "-d", "macos"], ["run"], ["--verbose", "-d", "macos", "run"], ["build", "ipa"],
        ["build", "ios"], ["build", "macos"], ["build", "xcarchive"],
        ["build", "ios-framework"], ["build", "macos-framework"],
      ] {
        XCTAssertEqual(
          try Invocation(prefix + action).route, action.contains("run") ? .flutterRun : .build)
      }
    }
  }

  func testBoundedProbe() throws {
    XCTAssertEqual(try probe(["/bin/echo", "device"], timeout: 2), "device\n")
    XCTAssertThrowsError(try probe(["/usr/bin/false"], timeout: 2))
    let start = ProcessInfo.processInfo.systemUptime
    XCTAssertThrowsError(try probe(["/bin/sleep", "5"], timeout: 0.1))
    XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 2)
  }
}
