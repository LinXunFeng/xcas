import XCTest
import XcasCore

final class ProjectPolicyTests: XCTestCase {
  private let workspace = FileManager.default.temporaryDirectory
    .appendingPathComponent(UUID().uuidString, isDirectory: true).resolvingSymlinksInPath()

  override func tearDownWithError() throws {
    if FileManager.default.fileExists(atPath: workspace.path) {
      try FileManager.default.removeItem(at: workspace)
    }
  }

  @discardableResult
  private func write(_ text: String, in directory: URL, legacy: Bool = false) throws -> URL {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let file = directory.appendingPathComponent(legacy ? ".xcas.json" : ".xcas.yaml")
    try Data(text.utf8).write(to: file)
    return file
  }

  func testWorkspaceAndRepositoryOverrides() throws {
    let app = workspace.appendingPathComponent("apps/client")
    let package = workspace.appendingPathComponent("packages/shared")
    for repo in [app, package] {
      try FileManager.default.createDirectory(at: repo.appendingPathComponent(".git"), withIntermediateDirectories: true)
    }
    let base = try write("""
      # Shared with all repositories
      root: .
      ci: true
      diagnostics: true
      pubPreflight: false
      remote: http://192.168.1.100  # default port
      """, in: workspace)
    let shared = try Project(directory: package, environment: [:])
    XCTAssertEqual(shared.configPath, base.path)
    XCTAssertEqual(shared.remote?.url, "http://192.168.1.100:45931")
    XCTAssertEqual(shared.remote?.project, "default")
    XCTAssertNil(shared.remote?.push)

    try write("""
      remote:
        project: '123'
        push: true
      """, in: app.deletingLastPathComponent())
    let local = try write("""
      ci: false
      remote:
        push: false
      """, in: app)
    let client = try Project(directory: app, environment: [:])
    XCTAssertEqual(client.configPath, local.path)
    XCTAssertEqual(client.root, workspace.path)
    XCTAssertFalse(client.ci)
    XCTAssertTrue(client.diagnostics)
    XCTAssertFalse(client.pubPreflight)
    XCTAssertEqual(client.remote?.url, shared.remote?.url)
    XCTAssertEqual(client.remote?.project, "123")
    XCTAssertEqual(client.remote?.push, false)

    try write("remote: https://other.example.org", in: app)
    let changed = try Project(directory: app, environment: [:])
    XCTAssertEqual(changed.remote?.url, "https://other.example.org")
    XCTAssertEqual(changed.remote?.project, "123")
    XCTAssertEqual(changed.remote?.push, true)
    XCTAssertNil(try Project(directory: app, environment: ["XCAS_REMOTE_URL": ""]).remote)
    let env = ["XCAS_PROJECT": "ci", "XCAS_PUSH": "0", "XCAS_REMOTE_URL": "https://cache.example.org:8443"]
    let overridden = try Project(directory: app, environment: env, root: ".", ci: true)
    XCTAssertEqual(overridden.root, app.path)
    XCTAssertTrue(overridden.ci)
    XCTAssertEqual(overridden.remote?.url, env["XCAS_REMOTE_URL"])
    XCTAssertEqual(overridden.remote?.project, "ci")
    XCTAssertEqual(overridden.remote?.push, false)
    try write("ci: null", in: workspace)
    XCTAssertThrowsError(try Project(directory: app, environment: [:]))
  }

  func testSelectOneFilePerDirectoryDuringMigration() throws {
    let child = workspace.appendingPathComponent("app")
    try write(#"{"ci":true,"remote":"https://legacy.example.org"}"#, in: workspace, legacy: true)
    let old = try write(#"{"enabled":false,"diagnostics":true}"#, in: child, legacy: true)
    let yaml = try write("remote: {project: app, push: false}", in: child)
    let mixed = try Project(directory: child, environment: [:])
    XCTAssertEqual(mixed.configPath, yaml.path)
    XCTAssertTrue(mixed.enabled)
    XCTAssertTrue(mixed.ci)
    XCTAssertFalse(mixed.diagnostics)
    XCTAssertEqual(mixed.remote?.url, "https://legacy.example.org")
    XCTAssertEqual(mixed.remote?.project, "app")
    XCTAssertEqual(mixed.remote?.push, false)

    try write("remote: [broken", in: child)
    XCTAssertThrowsError(try Project(directory: child, environment: [:])) {
      XCTAssertTrue(String(describing: $0).contains(yaml.path))
    }
    try FileManager.default.removeItem(at: yaml)
    try write("ci: true\nremote: https://cache.example.org", in: workspace)
    try write("invalid legacy file", in: workspace, legacy: true)
    let legacy = try Project(directory: child, environment: [:])
    XCTAssertEqual(legacy.configPath, old.path)
    XCTAssertFalse(legacy.enabled)
    XCTAssertTrue(legacy.ci)
    XCTAssertNil(legacy.remote)
  }

  func testBrokenYAMLLinkDoesNotRestoreLegacyUploads() throws {
    try write(#"{"remote":{"url":"https://cache.example.org","push":true}}"#, in: workspace, legacy: true)
    let yaml = workspace.appendingPathComponent(".xcas.yaml")
    let target = workspace.appendingPathComponent("team.yaml")
    try FileManager.default.createSymbolicLink(at: yaml, withDestinationURL: target)
    XCTAssertThrowsError(try Project(directory: workspace, environment: [:])) {
      XCTAssertTrue(String(describing: $0).contains(yaml.path))
    }
    try Data("remote: {url: https://cache.example.org, push: false}".utf8).write(to: target)
    let project = try Project(directory: workspace, environment: [:])
    XCTAssertEqual(project.configPath, yaml.path)
    XCTAssertEqual(project.remote?.push, false)
  }

  func testInvalidYAMLDoesNotExposeValues() throws {
    for value in [
      "", "# empty", "[ci, true]", "ci: 1", "enabled: 'false'", "diagnostics: null",
      "root: ''", "root: []", "pubPreflight: ~", "unknown: true", "ci: true\nci: false",
      "remote: {}", "remote: null", "remote: false", "remote: ''", "remote: {push: true}",
      "remote: {url: https://cache.example.org, push: 'false'}",
      "remote: {url: https://cache.example.org, push: yes}",
      "remote: {url: https://cache.example.org, push: !!bool yes}",
      "remote: {url: https://cache.example.org, push: !!bool 'true'}",
      "remote: {url: https://cache.example.org, project: 123}",
      "remote: {url: https://cache.example.org, token: secret-canary}",
      "remote: {url: https://secret-canary@cache.example.org}",
      "remote: [secret-canary", "ci: true\n---\nci: false", "? [ci, enabled]\n: true",
    ] {
      try write(value, in: workspace)
      XCTAssertThrowsError(try Project(directory: workspace, environment: [:]), value) {
        XCTAssertFalse(String(describing: $0).contains("secret-canary"))
      }
    }
  }
}
