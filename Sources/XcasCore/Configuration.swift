import CryptoKit
import Foundation

public typealias Environment = [String: String]
package let files = FileManager.default

public struct Toolchain: Encodable {
  public let version: String
  public let build: String
  public let major: Int

  package static func validBuildID(_ value: String) -> Bool {
    !value.isEmpty && value.allSatisfy { $0.isLetter || $0.isNumber }
  }

  public init(_ output: String) throws {
    let words = output.split(whereSeparator: \.isWhitespace)
    guard words.count == 5, words[0] == "Xcode", words[2] == "Build", words[3] == "version",
      let number = Int(words[1].prefix(while: \.isNumber)),
      Self.validBuildID(String(words[4]))
    else {
      throw Failure.unrecognizedXcode
    }
    version = String(words[1])
    build = String(words[4])
    major = number
  }

  public static func detect(executable: String = "/usr/bin/xcodebuild") throws -> Toolchain {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    task.arguments = [executable, "-version"]
    task.environment = Project.Remote.localEnvironment(ProcessInfo.processInfo.environment)
    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    try task.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else { throw Failure.xcodeVersion }
    return try Toolchain(String(decoding: data, as: UTF8.self))
  }
}

package func mappingRoot(
  from directory: URL, explicit: String?, env: Environment, requireValidRoot: Bool = true
) throws -> URL {
  func containing(_ path: String) -> URL? {
    guard !path.isEmpty else { return nil }
    let url = URL(fileURLWithPath: path, relativeTo: directory).standardizedFileURL
      .resolvingSymlinksInPath()
    guard url.path != "/", directory.pathComponents.starts(with: url.pathComponents) else {
      return nil
    }
    return url
  }
  if let explicit {
    if let url = containing(explicit) { return url }
    if requireValidRoot {
      throw Failure.invalidRoot
    }
  }
  if let workspace = env["WORKSPACE"], let url = containing(workspace) { return url }
  var current = directory
  var checkout: URL?
  while current.path != "/" {
    if checkout == nil && files.fileExists(atPath: current.appendingPathComponent(".git").path) {
      checkout = current
    }
    if files.fileExists(atPath: current.appendingPathComponent("melos.yaml").path)
      || (try? String(contentsOf: current.appendingPathComponent("pubspec.yaml"), encoding: .utf8)
        .range(of: #"(?m)^workspace\s*:"#, options: .regularExpression)) != nil
    {
      return current
    }
    current.deleteLastPathComponent()
  }
  return checkout ?? directory
}

package func buildSettings(toolchain: Toolchain, root: URL, cache: URL, ci: Bool, diagnostics: Bool)
  throws
  -> Environment
{
  guard toolchain.major >= 26 else {
    throw Failure.unsupportedXcode
  }
  var settings = [
    "COMPILATION_CACHE_ENABLE_CACHING": "YES",
    "COMPILATION_CACHE_CAS_PATH": cache.path,
  ]
  if diagnostics { settings["COMPILATION_CACHE_ENABLE_DIAGNOSTIC_REMARKS"] = "YES" }
  if ci {
    settings["COMPILER_INDEX_STORE_ENABLE"] = "NO"
    settings["INDEX_ENABLE_DATA_STORE"] = "NO"
  }
  if toolchain.major >= 27 {
    guard root.path != "/", !root.path.contains("="), !root.path.contains("$"),
      !root.path.contains(where: \.isNewline)
    else { throw Failure.unsupportedRoot(root) }
    // OTHER_PREFIX_MAPPINGS is a list even though argv carries a single setting.
    let path = root.path.reduce(into: "") { value, char in
      if char.isWhitespace || "\\\"'".contains(char) { value.append("\\") }
      value.append(char)
    }
    for language in ["SWIFT", "CLANG"] {
      settings["\(language)_ENABLE_PREFIX_MAPPING"] = "YES"
      settings["\(language)_ENABLE_PROJECT_PREFIX_MAPPING"] = "YES"
      settings["\(language)_OTHER_PREFIX_MAPPINGS"] = "\(path)=/^wt"
    }
  }
  return settings
}

public struct Project: Encodable {
  public let configPath: String?
  public let root: String
  public let enabled: Bool
  public let ci: Bool
  public let diagnostics: Bool
  public let pubPreflight: Bool
  public let projectID: String
  public let remote: Remote?

  public struct Remote: Encodable {
    public let url: String
    public let project: String
    public let push: Bool?

    package static func localEnvironment(_ environment: Environment) -> Environment {
      var local = environment
      for key in ["XCAS_REMOTE_URL", "XCAS_TOKEN", "XCAS_PUSH", "XCAS_READ_TOKEN", "XCAS_WRITE_TOKEN"] {
        local.removeValue(forKey: key)
      }
      return local
    }

    public static func validCredentials(project: String, token: String?) -> Bool {
      guard project.range(of: #"\A[A-Za-z0-9_-]{1,64}\z"#, options: .regularExpression) != nil else {
        return false
      }
      guard let token else { return true }
      return token.utf8.count >= 32 && token.utf8.allSatisfy { (33...126).contains($0) }
    }

    public static func endpoint(_ raw: String, authenticated: Bool) -> URL? {
      guard var origin = URLComponents(string: raw), let host = origin.host, !host.isEmpty,
        origin.user == nil, origin.password == nil, origin.query == nil, origin.fragment == nil,
        origin.path.isEmpty || origin.path == "/", !raw.contains("%"),
        (1...65535).contains(origin.port ?? 443)
      else { return nil }
      if origin.scheme == "https" { return origin.url }
      guard origin.scheme == "http" else { return nil }
      if origin.port == nil { origin.port = 45931 }
      if host == "127.0.0.1" { return origin.url }
      // Only literal RFC 1918 addresses qualify for anonymous HTTP.
      var address = in_addr()
      guard !authenticated, inet_pton(AF_INET, host, &address) == 1 else { return nil }
      switch address.s_addr.bigEndian {
      case 0x0A000000...0x0AFFFFFF, 0xAC100000...0xAC1FFFFF, 0xC0A80000...0xC0A8FFFF:
        return origin.url
      default: return nil
      }
    }

    fileprivate init?(_ policy: ProjectPolicy.Remote?, env: Environment) throws {
      if env["XCAS_REMOTE_URL"] == "" || (policy == nil && env["XCAS_REMOTE_URL"] == nil) { return nil }
      let raw = env["XCAS_REMOTE_URL"] ?? policy?.url ?? ""
      let name = env["XCAS_PROJECT"] ?? policy?.project ?? "default"
      guard let endpoint = Self.endpoint(raw, authenticated: env["XCAS_TOKEN"] != nil),
        Self.validCredentials(project: name, token: env["XCAS_TOKEN"])
      else { throw Failure("Invalid remote URL, project or token", "远程缓存地址、项目名或令牌无效") }
      url = endpoint.absoluteString
      project = name
      switch env["XCAS_PUSH"] {
      case nil: push = policy?.push
      case "1", "true": push = true
      case "0", "false": push = false
      default: throw Failure("Invalid XCAS_PUSH", "XCAS_PUSH 取值无效")
      }
    }
  }

  public init(
    directory: URL, environment: Environment = ProcessInfo.processInfo.environment,
    root override: String? = nil, ci: Bool? = nil, diagnostics: Bool? = nil
  ) throws {
    let directory = directory.standardizedFileURL.resolvingSymlinksInPath()
    let (policy, source) = try ProjectPolicy.load(from: directory)
    configPath = source?.path
    enabled = policy.enabled ?? true
    remote = enabled ? try Remote(policy.remote, env: environment) : nil
    self.ci = ci ?? policy.ci ?? false
    self.diagnostics = diagnostics ?? policy.diagnostics ?? false
    pubPreflight = policy.pubPreflight ?? true
    root = try mappingRoot(
      from: directory, explicit: override ?? policy.root, env: environment, requireValidRoot: enabled
    ).path
    projectID = Self.identifier(root)
  }

  static func identifier(_ root: String) -> String {
    SHA256.hash(data: Data(root.utf8)).map { String(format: "%02x", $0) }.joined()
  }

  public func settings(for tool: Toolchain, cache: URL) throws -> Environment {
    guard enabled else { return [:] }
    return try buildSettings(
      toolchain: tool, root: URL(fileURLWithPath: root), cache: cache, ci: ci,
      diagnostics: diagnostics)
  }
}
