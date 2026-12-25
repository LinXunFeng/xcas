import XCTest
import XcasCore

@testable import xcas

final class LoginTests: XCTestCase {
  private func remote(_ url: String, project: String = "app") throws -> Project.Remote {
    try XCTUnwrap(Project(
      directory: FileManager.default.temporaryDirectory,
      environment: ["XCAS_REMOTE_URL": url, "XCAS_PROJECT": project]
    ).remote)
  }

  func testKeychainScope() throws {
    func key(_ url: String, _ project: String = "app") throws -> NSDictionary {
      try CacheLogin.query(remote(url, project: project)) as NSDictionary
    }
    let base = try key("https://cache.example")
    XCTAssertEqual(try key("http://127.0.0.1"), try key("http://127.0.0.1:45931"))
    XCTAssertEqual(base, try key("https://CACHE.example:443/"))
    XCTAssertNotEqual(base, try key("https://cache.example", "App"))
    XCTAssertNotEqual(base, try key("https://cache.example:8443"))
    XCTAssertNotEqual(base, try key("https://other.example"))
    XCTAssertNotEqual(try key("https://127.0.0.1:443"), try key("http://127.0.0.1:443"))
    let lan = try remote("http://192.168.0.1:45931")
    XCTAssertThrowsError(try CacheLogin.query(lan))
    XCTAssertNil(CacheLogin.token(for: lan))
    XCTAssertNil(CacheLogin.permission(lan, token: String(repeating: "a", count: 32)))
  }

  func testPermissionProbe() throws {
    let server = Process()
    server.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    server.arguments = ["-I", "-c", """
      import base64, http.server
      class Handler(http.server.BaseHTTPRequestHandler):
          def log_message(self, *args): pass
          def do_GET(self):
              auth = self.headers.get("Authorization")
              expected = "Basic " + base64.b64encode(b"xcas:" + b"a"*32).decode()
              status, text = 200, b"read-write"
              if self.path == "/permissions/app" and auth is None: text = b"read"
              elif self.path == "/permissions/redirect": status = 302
              elif self.path == "/permissions/invalid": text = b"read-write!"
              elif self.path != "/permissions/app" or auth != expected: status = 401
              self.send_response(status)
              if status == 302: self.send_header("Location", "/permissions/app")
              self.end_headers()
              self.wfile.write(text)
      server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
      print(server.server_port, flush=True)
      server.serve_forever()
      """]
    let pipe = Pipe()
    server.standardOutput = pipe
    server.environment = [:]
    try server.run()
    defer {
      server.terminate()
      server.waitUntilExit()
    }
    let output = String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self)
    let port = try XCTUnwrap(Int(output.trimmingCharacters(in: .whitespacesAndNewlines)))
    let url = "http://127.0.0.1:\(port)"
    let app = try remote(url)
    let token = String(repeating: "a", count: 32)
    XCTAssertEqual(CacheLogin.permission(app, token: nil), "read")
    XCTAssertEqual(CacheLogin.permission(app, token: token), "read-write")
    XCTAssertNil(CacheLogin.permission(app, token: token + "z"))
    XCTAssertNil(CacheLogin.permission(try remote(url, project: "redirect"), token: token))
    XCTAssertNil(CacheLogin.permission(try remote(url, project: "invalid"), token: token))
  }
}
