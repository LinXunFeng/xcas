import XCTest
import XcasCore

final class CoreTests: XCTestCase {
  private let base = FileManager.default.temporaryDirectory.appendingPathComponent(
    UUID().uuidString
  )
  .resolvingSymlinksInPath()

  override func tearDownWithError() throws {
    if FileManager.default.fileExists(atPath: base.path) {
      try FileManager.default.removeItem(at: base)
    }
  }

  func testRemoteTransportPolicy() {
    for host in ["10.0.0.1", "172.16.0.1", "172.31.255.254", "192.168.1.100"] {
      let url = "http://\(host):45931"
      XCTAssertNotNil(Project.Remote.endpoint(url, authenticated: false))
      XCTAssertNil(Project.Remote.endpoint(url, authenticated: true))
    }
    for host in ["172.15.0.1", "172.32.0.1", "192.169.1.1", "10.0.0.1.example", "0.0.0.0",
                 "10.0.0.999", "192.168.0.1:65536", "127.0.0.1:0"] {
      XCTAssertNil(Project.Remote.endpoint("http://\(host)", authenticated: false))
    }
  }

  func testRemotePolicy() throws {
    let app = base.appendingPathComponent("app")
    try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
    let file = base.appendingPathComponent(".xcas.json")
    try Data(#"{"remote":{"url":"https://example.org","project":"app","push":true}}"#.utf8)
      .write(to: file)
    let shared = try Project(directory: app, environment: [:])
    XCTAssertEqual(shared.remote?.project, "app")
    XCTAssertEqual(shared.remote?.push, true)
    let local = try Project(directory: app, environment: [
      "XCAS_REMOTE_URL": "http://127.0.0.1:45931", "XCAS_PROJECT": "test",
      "XCAS_PUSH": "false", "XCAS_TOKEN": String(repeating: "secret-canary", count: 3),
    ])
    XCTAssertEqual(local.remote?.url, "http://127.0.0.1:45931")
    XCTAssertEqual(local.remote?.project, "test")
    XCTAssertEqual(local.remote?.push, false)
    XCTAssertFalse(String(decoding: try JSONEncoder().encode(local), as: UTF8.self).contains("secret-canary"))
    XCTAssertNil(try Project(directory: app, environment: ["XCAS_REMOTE_URL": ""]).remote)
    for invalid in [
      "false", "{}", "null", #"{"push":true}"#, #""""#,
      #"{"url":"https://example.org","token":"secret"}"#, #"{"url":"https://x:y@example.org"}"#,
      #"{"url":"http://example.org"}"#, #"{"url":"https://example.org","push":"yes"}"#,
      #"{"url":"https://example.org","project":"../other"}"#,
    ] {
      try Data("{\"remote\":\(invalid)}".utf8).write(to: file)
      XCTAssertThrowsError(try Project(directory: app, environment: [:]))
    }
    try Data(#"{"enabled":false}"#.utf8).write(to: app.appendingPathComponent(".xcas.json"))
    XCTAssertNil(try Project(directory: app, environment: ["XCAS_REMOTE_URL": "https://example.org"]).remote)
  }

  func testPolicyPrecedence() throws {
    let folder = base.appendingPathComponent("project")
    let app = folder.appendingPathComponent("apps/client")
    try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
    try Data(#"{"enabled":false}"#.utf8).write(to: base.appendingPathComponent(".xcas.json"))
    let file = folder.appendingPathComponent(".xcas.json")
    try Data(#"{"enabled":true,"ci":true,"root":".","diagnostics":false}"#.utf8).write(to: file)
    let env = ["WORKSPACE": base.path]
    let project = try Project(directory: app, environment: env)
    XCTAssertEqual(project.configPath, file.path)
    XCTAssertEqual(project.root, folder.path)
    XCTAssertTrue(project.enabled)
    XCTAssertTrue(project.ci)
    XCTAssertFalse(project.diagnostics)
    let override = try Project(
      directory: app, environment: env, root: ".", ci: false, diagnostics: true)
    XCTAssertEqual(override.root, app.path)
    XCTAssertNotEqual(override.projectID, project.projectID)
    XCTAssertFalse(override.ci)
    XCTAssertTrue(override.diagnostics)
    let tool = try Toolchain("Xcode 27.1\nBuild version 27A")
    let settings = try project.settings(for: tool, cache: base)
    XCTAssertEqual(settings["COMPILER_INDEX_STORE_ENABLE"], "NO")
    try FileManager.default.removeItem(at: file)
    let disabled = try Project(directory: app, environment: env)
    XCTAssertTrue(try disabled.settings(for: tool, cache: base).isEmpty)
  }

  func testInvalidPolicy() throws {
    try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    for value in [
      "{", #"{"ci":1}"#, #"{"enabled":null}"#, #"{"unknown":true}"#, #"{"root":"outside"}"#,
      #"{"root":""}"#,
    ] {
      try Data(value.utf8).write(to: base.appendingPathComponent(".xcas.json"))
      XCTAssertThrowsError(try Project(directory: base), value)
    }
  }

  func testMixedHistory() throws {
    let history = base.appendingPathComponent("history")
    try FileManager.default.createDirectory(at: history, withIntermediateDirectories: true)
    let legacy =
      #"{"date":10,"seconds":1.5,"build":"26B","status":0,"metrics":{"hits":1,"total":1}}"#
    for (index, row) in [
      legacy, "broken", legacy.replacingOccurrences(of: #""hits":1"#, with: #""hits":5"#),
    ].enumerated() {
      try Data(row.utf8).write(to: history.appendingPathComponent("\(index).json"))
    }
    for key in ["tool", "build", "projectID"] {
      var row = try XCTUnwrap(
        JSONSerialization.jsonObject(with: Data(legacy.utf8)) as? [String: Any])
      row[key] = "/private/path --argument"
      try JSONSerialization.data(withJSONObject: row).write(
        to: history.appendingPathComponent(key + ".json"))
    }
    let store = Store(base: base, build: "27A")
    let projectID = String(repeating: "a", count: 64)
    for (index, total) in [9, 0].enumerated() {
      try store.record(
        Record(
          date: Date(timeIntervalSinceReferenceDate: Double(20 + index)), build: "27A", seconds: 2,
          status: Int32(index), metrics: Metrics(total: total), projectID: projectID,
          tool: .flutter))
    }
    let result = try History(base: base, limit: 1)
    XCTAssertEqual(result.records.map(\.status), [1])
    XCTAssertEqual(result.skipped, 5)
    XCTAssertEqual(result.builds, 3)
    XCTAssertEqual(result.failures, 1)
    XCTAssertEqual(result.observed, 2)
    XCTAssertEqual(result.seconds, 5.5)
    XCTAssertEqual(result.hitRate, 0.1)
    let totals = try History(base: base, limit: 0)
    XCTAssertTrue(totals.records.isEmpty)
    XCTAssertEqual(totals.builds, result.builds)
    XCTAssertEqual(totals.failures, result.failures)
    XCTAssertEqual(totals.observed, result.observed)
    XCTAssertEqual(totals.hitRate, result.hitRate)
    XCTAssertEqual(try History(base: base, projectID: projectID).hitRate, 0)
    XCTAssertEqual(try History(base: base, build: "26B").hitRate, 1)
    XCTAssertNil(try History(base: base, build: "missing").hitRate)
    XCTAssertThrowsError(try History(base: base, limit: -1))
  }
}
