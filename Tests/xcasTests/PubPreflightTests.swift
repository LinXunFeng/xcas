import XCTest
import XcasCore

@testable import xcas

final class PubPreflightTests: XCTestCase {
  private let root = files.temporaryDirectory.appendingPathComponent(
    "Pub test \(UUID().uuidString)", isDirectory: true
  ).resolvingSymlinksInPath()
  private var app: URL { root.appendingPathComponent("app one", isDirectory: true) }
  private var config: URL { root.appendingPathComponent(".dart_tool/package_config.json") }
  private var lock: URL { root.appendingPathComponent("pubspec.lock") }

  private func write(_ url: URL, _ text: String, age: Double = 90) throws {
    try Data(text.utf8).write(to: url)
    try files.setAttributes(
      [.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: url.path)
  }

  override func setUpWithError() throws {
    try files.createDirectory(at: app, withIntermediateDirectories: true)
    try files.createDirectory(
      at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
    try write(root.appendingPathComponent("pubspec.yaml"), "name: root")
    try write(app.appendingPathComponent("pubspec.yaml"), "name: app")
    try write(lock, "locked", age: 60)
    try write(
      config,
      """
      {"generator":"pub","configVersion":2,"packages":[
        {"name":"root","rootUri":"../"},{"name":"app","rootUri":"../app%20one"}]}
      """, age: 30)
    try write(
      root.appendingPathComponent(".dart_tool/package_graph.json"), #"{"roots":["root","app"]}"#)
  }

  override func tearDownWithError() throws { try files.removeItem(at: root) }

  func testNewWorktreeAndSecondLaunch() throws {
    XCTAssertFalse(try XCTUnwrap(PubPreflight(directory: app)).stale)
    try write(app.appendingPathComponent("pubspec.yaml"), "name: app", age: 10)
    let check = try XCTUnwrap(PubPreflight(directory: app))
    let original = try Data(contentsOf: config)
    XCTAssertTrue(check.stale)
    try check.repair {}
    XCTAssertEqual(try Data(contentsOf: lock), Data("locked".utf8))
    XCTAssertEqual(try Data(contentsOf: config), original)
    let next = try XCTUnwrap(PubPreflight(directory: app))
    XCTAssertFalse(next.stale)
    try next.repair { XCTFail("unexpected get") }
  }

  func testStaleConfigOnlyAndOverrides() throws {
    try write(lock, "locked", age: 15)
    let check = try XCTUnwrap(PubPreflight(directory: app))
    try check.repair {}
    let next = try XCTUnwrap(PubPreflight(directory: app))
    XCTAssertEqual(next.lockDate, check.lockDate)
    XCTAssertFalse(next.stale)
    try write(root.appendingPathComponent("pubspec_overrides.yaml"), "", age: 5)
    XCTAssertTrue(try XCTUnwrap(PubPreflight(directory: app)).stale)
  }

  func testFailedValidationAndConcurrentEdit() throws {
    try write(app.appendingPathComponent("pubspec_overrides.yaml"), "", age: 5)
    let check = try XCTUnwrap(PubPreflight(directory: app))
    XCTAssertThrowsError(try check.repair { throw Failure.probeTimeout }) {
      XCTAssertEqual(String(describing: $0), Failure.probeTimeout.description)
    }
    XCTAssertThrowsError(
      try check.repair {
        let manifest = self.app.appendingPathComponent("pubspec.yaml")
        let original = try manifest.resourceValues(forKeys: [.contentModificationDateKey])
        try self.write(manifest, "name: changed")
        try files.setAttributes(
          [.modificationDate: try XCTUnwrap(original.contentModificationDate)],
          ofItemAtPath: manifest.path)
      }
    ) { XCTAssertTrue(String(describing: $0).contains("pubspec.yaml changed")) }
    let next = try XCTUnwrap(PubPreflight(directory: app))
    XCTAssertEqual(next.lockDate, check.lockDate)
    XCTAssertEqual(next.configDate, check.configDate)
  }

  func testUnrelatedNestedProjectAndInvalidMetadata() throws {
    try write(root.appendingPathComponent(".dart_tool/package_graph.json"), #"{"roots":["root"]}"#)
    XCTAssertNil(PubPreflight(directory: app))
    XCTAssertNotNil(PubPreflight(directory: root))
    try write(config, "{}")
    XCTAssertNil(PubPreflight(directory: root))
    try files.removeItem(at: config)
    XCTAssertNil(PubPreflight(directory: root))
  }

  func testLaunchFromSubdirectoryAndChangedLock() throws {
    let ios = app.appendingPathComponent("ios", isDirectory: true)
    try files.createDirectory(at: ios, withIntermediateDirectories: false)
    try write(lock, "initial", age: 10)
    let check = try XCTUnwrap(PubPreflight(directory: ios))
    XCTAssertTrue(check.stale)
    XCTAssertThrowsError(
      try check.repair {
        try self.write(self.lock, "changed", age: 10)
      }
    ) { XCTAssertTrue(String(describing: $0).contains("pubspec.lock changed")) }
    XCTAssertEqual(PubPreflight(directory: ios)?.configDate, check.configDate)
  }

  func testFutureDatesAndLinkedFiles() throws {
    try write(lock, "future", age: -60)
    let check = try XCTUnwrap(PubPreflight(directory: app))
    XCTAssertThrowsError(try check.repair { XCTFail("unexpected get") }) {
      XCTAssertTrue(String(describing: $0).contains("pubspec.lock timestamp is in the future"))
    }
    try files.removeItem(at: lock)
    try files.createSymbolicLink(at: lock, withDestinationURL: config)
    XCTAssertNil(PubPreflight(directory: app))
  }

  func testLinkedConfigIsNotTouched() throws {
    try write(lock, "locked", age: 10)
    try files.linkItem(at: config, to: root.appendingPathComponent("linked"))
    let check = try XCTUnwrap(PubPreflight(directory: app))
    XCTAssertThrowsError(try check.repair {}) {
      XCTAssertTrue(
        String(describing: $0).contains("package_config.json is not a regular file with one link"))
    }
    XCTAssertEqual(PubPreflight(directory: app)?.configDate, check.configDate)
  }

  func testPubProbeFailures() {
    XCTAssertThrowsError(try validatePub(["/bin/sleep", "3"], timeout: 0.1)) {
      XCTAssertTrue(String(describing: $0).contains("pub get timed out after 0.1s"))
    }
    XCTAssertThrowsError(try validatePub(["/bin/sh", "-c", "kill -TERM $$"], timeout: 2)) {
      XCTAssertTrue(String(describing: $0).contains("signal 15"))
    }
    XCTAssertEqual(
      pubFailure(status: 1, stderr: "private").description, "pub get exited with code 1")
    XCTAssertTrue(
      pubFailure(status: 1, stderr: "Unable to satisfy `pubspec.yaml` using `pubspec.lock`.")
        .description.contains("needs updating"))
    XCTAssertTrue(
      pubFailure(status: 1, stderr: "version solving failed.").description.contains(
        "version solving failed"))
  }
}
