import CryptoKit
import Foundation
import XcasCore

extension Data {
  var hex: String { map { String(format: "%02x", $0) }.joined() }
  var digest: Data { Data(SHA256.hash(data: self)) }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}

// Each supervised build gets its own session. Stop publishing keys after any failed
// upload, since the corresponding object graph may be incomplete.
actor Remote {
  private let base: URL
  private let project: String
  private let authorization: String?
  private let push: Bool
  private let session: URLSession
  private var disabled = false
  private let namespace: Data

  init?(_ env: [String: String]) {
    let token = env["XCAS_TOKEN"]
    guard let raw = env["XCAS_REMOTE_URL"],
      let url = Project.Remote.endpoint(raw, authenticated: token != nil),
      let name = env["XCAS_PROJECT"], Project.Remote.validCredentials(project: name, token: token),
      let build = env["XCAS_XCODE_BUILD"], !build.isEmpty
    else { return nil }
    base = url
    namespace = Data("xcas-v2/\(build)/".utf8)
    project = name
    push = env["XCAS_PUSH"] == "1"
    authorization = token.map { "Basic " + Data("xcas:\($0)".utf8).base64EncodedString() }
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 5
    config.timeoutIntervalForResource = 30
    config.urlCache = nil
    config.urlCredentialStorage = nil
    config.httpCookieStorage = nil
    session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
  }

  func fetch(_ kind: String, _ key: Data, body: Data? = nil) async -> Data? {
    guard !disabled, body == nil || push else { return nil }
    let id = kind == "kv" ? (namespace + key).digest : key
    guard id.count == 32 else { return nil }
    let url = base.appending(path: kind).appending(path: project).appending(path: id.hex)
    var request = URLRequest(url: url)
    request.setValue(authorization, forHTTPHeaderField: "Authorization")
    request.httpMethod = body == nil ? "GET" : "PUT"
    request.httpBody = body
    do {
      let (data, response) = try await session.data(for: request)
      let status = (response as? HTTPURLResponse)?.statusCode
      if body == nil && status == 404 { return nil }
      if let status, (200..<300).contains(status),
        body != nil || kind == "kv" || data.digest == key
      {
        return data
      }
    } catch {}
    if !disabled {
      FileHandle.standardError.write(
        Data("xcas-proxy: remote cache unavailable, using local results\n".utf8))
      disabled = true
    }
    return nil
  }
}
