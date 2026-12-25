import XCTest

@testable import xcas

let flutterPrefixes = [["flutter"], ["fvm", "flutter"], ["fvm", "spawn", "3.44.9"]]

final class FlutterTargetTests: XCTestCase {
  private func observationDirectory() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    addTeardownBlock { try FileManager.default.removeItem(at: dir) }
    return dir
  }

  func testConcurrentObservationsDisableInferenceUntilBothExit() throws {
    let dir = try observationDirectory()
    func observe(_ scope: String) -> FlutterObservation {
      FlutterObservation(directory: dir, scope: scope, mapping: "root")
    }
    do {
      let first = observe("app")
      XCTAssertEqual(first.uniqueScope, "app")
      XCTAssertEqual(observe("other").uniqueScope, "other")
      XCTAssertNil(observe("app").uniqueScope)
      XCTAssertNil(first.uniqueScope)
    }
    XCTAssertEqual(observe("app").uniqueScope, "app")
  }

  func testStreamScopeSurvivesExclusiveLockContention() throws {
    let dir = try observationDirectory()
    let fd = open(dir.appendingPathComponent(".flutter-app.lock").path, O_CREAT | O_RDWR, 0o600)
    XCTAssertGreaterThanOrEqual(fd, 0)
    defer { close(fd) }
    XCTAssertEqual(flock(fd, LOCK_EX | LOCK_NB), 0)
    XCTAssertEqual(ftruncate(fd, 1), 0)
    let released = DispatchSemaphore(value: 0)
    DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(50)) {
      flock(fd, LOCK_UN)
      released.signal()
    }
    let contender = FlutterObservation(directory: dir, scope: "app", mapping: "root")
    released.wait()
    XCTAssertEqual(lseek(fd, 0, SEEK_END), 0)
    XCTAssertNil(contender.uniqueScope)
    XCTAssertEqual(contender.scope, "app")
    withExtendedLifetime(contender) {
      XCTAssertNil(FlutterObservation(directory: dir, scope: "app", mapping: "root").uniqueScope)
    }
  }

  func testNativeRunnerDisablesFlutterInferenceWhileOtherWorkspacesStayIndependent() throws {
    let dir = try observationDirectory()
    func observe(_ command: [String]) throws -> FlutterObservation {
      try XCTUnwrap(
        Invocation(command).observeRunner(
          directory: dir,
          env: [
            "FLUTTER_XCODE_COMPILATION_CACHE_CAS_PATH": "/test/CAS",
            "FLUTTER_XCODE_CLANG_OTHER_PREFIX_MAPPINGS": "/app=/^wt",
          ]))
    }
    for prefix in flutterPrefixes {
      let flutter = try observe(prefix + ["build", "ipa"])
      let native = [
        "xcodebuild", "COMPILATION_CACHE_CAS_PATH=/test/CAS",
        "CLANG_OTHER_PREFIX_MAPPINGS=/app=/^wt", "-workspace",
      ]
      XCTAssertNotNil(try observe(native + ["other/ios/Runner.xcworkspace"]).uniqueScope)
      XCTAssertNotNil(flutter.uniqueScope)
      XCTAssertNil(try observe(native + ["ios/Runner.xcworkspace"]).uniqueScope)
      XCTAssertNil(flutter.uniqueScope)
    }
  }

  func testBuiltInSelectorsNeverProbe() {
    for (id, expected): (String, FlutterTarget) in [
      ("chrome", .other), ("edge", .other), ("web-server", .other),
      ("android", .android), ("linux", .other), ("windows", .other),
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
      "List of devices attached\nopaque-123\tdevice\nemulator-5586\tdevice\n192.0.2.1:5555\tdevice\nabc\toffline\n"
    for id in ["opaque-123", "emulator-5586", "192.0.2.1:5555"] {
      XCTAssertEqual(FlutterTarget.resolve(["run", "-d", id]) { listing }, .android)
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

  func testGradleRouting() throws {
    for prefix in flutterPrefixes {
      for action in [["run", "-dandroid"], ["build", "apk"], ["build", "appbundle"], ["build", "aar"]] {
        XCTAssertEqual(try Invocation(prefix + action).route, .gradle)
      }
    }
    XCTAssertEqual(try Invocation(["./gradlew", "assembleDebug"]).route, .gradle)
  }

  func testCacheRouting() throws {
    for prefix in flutterPrefixes {
      for action in [
        ["run", "-d", "chrome"], ["-d", "chrome", "run"],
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
