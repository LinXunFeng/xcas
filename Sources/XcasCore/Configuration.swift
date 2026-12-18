import CryptoKit
import Foundation

public typealias Environment = [String: String]
package let files = FileManager.default
package struct Failure: Error, CustomStringConvertible {
  package let description: String
  package init(_ message: String) { description = message }
}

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
      throw Failure("Cannot identify Xcode. Select a full Xcode installation with DEVELOPER_DIR.")
    }
    version = String(words[1])
    build = String(words[4])
    major = number
  }

  public static func detect(executable: String = "/usr/bin/xcodebuild") throws -> Toolchain {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    task.arguments = [executable, "-version"]
    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    try task.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else { throw Failure("xcodebuild -version failed") }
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
      throw Failure("Mapping root must contain the working directory and cannot be /")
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
    throw Failure("Compilation caching requires Xcode 26 or later")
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
    else { throw Failure("Unsupported mapping root: \(root.path)") }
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

  private struct Policy: Decodable {
    var enabled: Bool?
    var root: String?
    var ci: Bool?
    var diagnostics: Bool?
    var pubPreflight: Bool?
  }

  public init(
    directory: URL, environment: Environment = ProcessInfo.processInfo.environment,
    root override: String? = nil, ci: Bool? = nil, diagnostics: Bool? = nil
  ) throws {
    let directory = directory.standardizedFileURL.resolvingSymlinksInPath()
    var folder = directory
    var policy = Policy()
    var source: URL?
    while folder.path != "/" {
      let file = folder.appendingPathComponent(".xcas.json")
      if files.fileExists(atPath: file.path) {
        let data = try Data(contentsOf: file)
        do {
          guard let fields = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            Set(fields.keys).isSubset(of: ["root", "ci", "enabled", "diagnostics", "pubPreflight"]),
            !fields.values.contains(where: { $0 is NSNull })
          else { throw Failure("Invalid fields") }
          policy = try JSONDecoder().decode(Policy.self, from: data)
          guard policy.root != "" else { throw Failure("Empty root") }
        } catch { throw Failure("Invalid project configuration at \(file.path): \(error)") }
        source = file
        break
      }
      folder.deleteLastPathComponent()
    }
    configPath = source?.path
    enabled = policy.enabled ?? true
    self.ci = ci ?? policy.ci ?? false
    self.diagnostics = diagnostics ?? policy.diagnostics ?? false
    pubPreflight = policy.pubPreflight ?? true
    let explicit =
      override
      ?? policy.root.map { URL(fileURLWithPath: $0, relativeTo: folder).standardizedFileURL.path }
    root = try mappingRoot(
      from: directory, explicit: explicit, env: environment, requireValidRoot: enabled
    ).path
    projectID = SHA256.hash(data: Data(root.utf8)).map { String(format: "%02x", $0) }.joined()
  }

  public func settings(for tool: Toolchain, cache: URL) throws -> Environment {
    guard enabled else { return [:] }
    return try buildSettings(
      toolchain: tool, root: URL(fileURLWithPath: root), cache: cache, ci: ci,
      diagnostics: diagnostics)
  }
}
