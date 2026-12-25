import Foundation
import XcasCore

// Resolve packaged helpers beside the actual CLI. Never search the checkout or PATH
// for a helper that receives cache credentials.
func helper(_ name: String) throws -> URL {
  guard let binary = Bundle.main.executableURL?.resolvingSymlinksInPath() else {
    throw Failure.missingBinary
  }
  let url = binary.deletingLastPathComponent().appendingPathComponent(name)
  guard files.isReadableFile(atPath: url.path) else {
    throw Failure("Install \(name) beside xcas", "请将 \(name) 安装到 xcas 所在目录")
  }
  return url
}

func serve() throws -> Never {
  let server = try helper("xcas-server")
  execv(server.path, CommandLine.unsafeArgv)
  throw Failure("Cannot start xcas-server", "无法启动 xcas-server")
}

final class RemoteProxy {
  private let process = Process()
  private let directory = URL(fileURLWithPath: "/tmp/xcas-\(UUID().uuidString)")
  private var socket: String { directory.appendingPathComponent("cas.sock").path }

  private func stop() {
    if process.isRunning {
      process.terminate()
      process.waitUntilExit()
    }
    try? files.removeItem(at: directory)
  }

  static func start(remote: Project.Remote?, build: String, settings: inout Environment, invocation: Invocation, dry: Bool)
    throws -> RemoteProxy?
  {
    let path = "COMPILATION_CACHE_REMOTE_SERVICE_PATH"
    let plugin = "COMPILATION_CACHE_ENABLE_PLUGIN"
    guard let remote else { return nil }
    for key in [path, plugin] {
      if invocation.native {
        if invocation.action.contains(where: { $0.hasPrefix(key + "=") }) { return nil }
      } else if environment["FLUTTER_XCODE_" + key] != nil {
        return nil
      }
    }
    settings[plugin] = "YES"
    if dry {
      settings[path] = "<private socket>"
      return nil
    }
    let proxy = RemoteProxy()
    let task = proxy.process
    task.executableURL = try helper("xcas-proxy")
    task.arguments = [proxy.socket]
    var env = remote.clientEnvironment()
    env["XCAS_XCODE_BUILD"] = build
    task.environment = env
    task.standardInput = FileHandle.nullDevice
    task.standardOutput = FileHandle.nullDevice
    try files.createDirectory(
      at: proxy.directory, withIntermediateDirectories: false,
      attributes: [.posixPermissions: 0o700])
    try task.run()
    let deadline = ProcessInfo.processInfo.systemUptime + 10
    while task.isRunning && ProcessInfo.processInfo.systemUptime < deadline {
      if files.fileExists(atPath: proxy.socket) {
        settings[path] = proxy.socket
        return proxy
      }
      Thread.sleep(forTimeInterval: 0.02)
    }
    throw Failure("Cannot start remote cache proxy", "无法启动远程缓存代理")
  }

  deinit { stop() }
}

extension Project.Remote {
  func clientEnvironment() -> Environment {
    var env = Self.localEnvironment(environment)
    let token = environment["XCAS_TOKEN"] ?? CacheLogin.token(for: self)
    env["XCAS_TOKEN"] = token
    env["XCAS_REMOTE_URL"] = url
    env["XCAS_PROJECT"] = project
    let upload = push ?? (CacheLogin.permission(self, token: token) == "read-write")
    env["XCAS_PUSH"] = upload ? "1" : "0"
    return env
  }
}
