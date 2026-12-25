import Foundation
import LocalAuthentication
import Security
import XcasCore

enum CacheLogin {
  static func query(_ remote: Project.Remote) throws -> [CFString: Any] {
    guard let url = Project.Remote.endpoint(remote.url, authenticated: true),
      let scheme = url.scheme, let host = url.host
    else {
      throw Failure("Login requires HTTPS or HTTP on 127.0.0.1", "登录需要 HTTPS 或本机 127.0.0.1 的 HTTP 地址")
    }
    let origin = "\(scheme)://\(host.lowercased()):\(url.port ?? 443)"
    return [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: "com.linxunfeng.xcas \(origin)",
      kSecAttrAccount: remote.project,
    ]
  }

  static func token(for remote: Project.Remote) -> String? {
    guard var item = try? query(remote) else { return nil }
    let context = LAContext()
    context.interactionNotAllowed = true
    item[kSecUseAuthenticationContext] = context
    item[kSecReturnData] = true
    var result: CFTypeRef?
    guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess,
      let data = result as? Data, let token = String(data: data, encoding: .utf8),
      Project.Remote.validCredentials(project: remote.project, token: token)
    else { return nil }
    return token
  }

  static func login(_ remote: Project.Remote) throws {
    let item = try query(remote)
    let prompt = "\(remote.url) [\(remote.project)] " + Language.current.text("Token: ", "令牌：")
    var buffer = [CChar](repeating: 0, count: 4096)
    guard readpassphrase(prompt, &buffer, buffer.count, RPP_REQUIRE_TTY) != nil else {
      throw Failure("Run login in an interactive terminal", "请在交互式终端中登录")
    }
    let token = String(cString: buffer)
    guard token.utf8.count < buffer.count - 1, permission(remote, token: token) != nil else {
      throw Failure("Cannot verify cache access. Check the server, project and token.",
                    "无法验证缓存权限，请检查服务器、项目和令牌。")
    }
    var newItem = item
    let data = Data(token.utf8)
    newItem[kSecValueData] = data
    var status = SecItemAdd(newItem as CFDictionary, nil)
    if status == errSecDuplicateItem {
      status = SecItemUpdate(item as CFDictionary, [kSecValueData: data] as CFDictionary)
    }
    try check(status)
  }

  static func logout(_ remote: Project.Remote) throws {
    let status = SecItemDelete(try query(remote) as CFDictionary)
    if status != errSecItemNotFound { try check(status) }
  }

  private static func check(_ status: OSStatus) throws {
    guard status == errSecSuccess else {
      throw Failure("Keychain operation failed (\(status))", "钥匙串操作失败（\(status)）")
    }
  }

  static func permission(_ remote: Project.Remote, token: String?) -> String? {
    guard let url = Project.Remote.endpoint(remote.url, authenticated: token != nil),
      Project.Remote.validCredentials(project: remote.project, token: token)
    else { return nil }
    var request = URLRequest(url: url.appending(path: "permissions/\(remote.project)"))
    if let token {
      let auth = Data("xcas:\(token)".utf8).base64EncodedString()
      request.setValue("Basic \(auth)", forHTTPHeaderField: "Authorization")
    }
    let config = URLSessionConfiguration.ephemeral
    config.urlCredentialStorage = nil
    config.urlCache = nil
    let probe = PermissionProbe()
    let session = URLSession(configuration: config, delegate: probe, delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    session.dataTask(with: request).resume()
    guard probe.done.wait(timeout: .now() + 3) == .success else { return nil }
    return probe.permission
  }
}

// URLSession delivers delegate callbacks serially. Only publish a complete, bounded response.
private final class PermissionProbe: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  let done = DispatchSemaphore(value: 0)
  private var body = Data()
  private(set) var permission: String?

  func urlSession(
    _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    guard body.count + data.count <= 10 else {
      dataTask.cancel()
      return
    }
    body.append(data)
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    defer { done.signal() }
    guard error == nil, (task.response as? HTTPURLResponse)?.statusCode == 200,
      let value = String(data: body, encoding: .utf8), value == "read" || value == "read-write"
    else { return }
    permission = value
  }
}
