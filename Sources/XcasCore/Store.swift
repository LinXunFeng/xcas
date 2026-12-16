import Foundation

public struct Store {
  public let base: URL
  public let build: String
  package var domain: URL { base.appendingPathComponent(build) }
  public var cache: URL { domain.appendingPathComponent("CAS") }

  public init(base: URL, toolchain: Toolchain) {
    self.init(base: base, build: toolchain.build)
  }

  package init(base: URL, build: String) {
    self.base = base
    self.build = build
  }

  public static func location(environment: [String: String] = ProcessInfo.processInfo.environment)
    throws -> URL
  {
    if let path = environment["XCAS_HOME"] {
      guard path.hasPrefix("/"), URL(fileURLWithPath: path).standardizedFileURL.path != "/" else {
        throw Failure("XCAS_HOME must be an absolute directory other than /")
      }
      return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
    }
    return files.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/xcas")
  }

  package func withLock<T>(exclusive: Bool, inherit: Bool = false, body: () throws -> T) throws -> T
  {
    try files.createDirectory(at: base, withIntermediateDirectories: true)
    let descriptor = open(
      base.appendingPathComponent(".lock").path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard descriptor >= 0 else { throw Failure("Cannot open cache lock in \(base.path)") }
    defer { close(descriptor) }
    guard flock(descriptor, (exclusive ? LOCK_EX : LOCK_SH) | LOCK_NB) == 0 else {
      throw Failure("Cache busy. Finish running builds first.")
    }
    if inherit && fcntl(descriptor, F_SETFD, 0) == -1 { throw Failure("Cannot inherit cache lock") }
    return try body()
  }

  private func isLink(_ url: URL) -> Bool {
    var info = stat()
    return lstat(url.path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFLNK
  }

  package func prepare() throws {
    try files.createDirectory(at: domain, withIntermediateDirectories: true)
    guard !isLink(domain), !isLink(cache) else {
      throw Failure("Refusing linked cache directory")
    }
    let marker = domain.appendingPathComponent(".xcas")
    guard !isLink(marker) else { throw Failure("Refusing linked marker") }
    if !files.fileExists(atPath: cache.path) {
      try Data(build.utf8).write(to: marker, options: .atomic)
      try files.createDirectory(at: cache, withIntermediateDirectories: true)
    }
    guard try Data(contentsOf: marker) == Data(build.utf8) else {
      throw Failure("Foreign cache directory")
    }
    var directory: ObjCBool = false
    guard files.fileExists(atPath: cache.path, isDirectory: &directory), directory.boolValue,
      files.isWritableFile(atPath: cache.path)
    else {
      throw Failure("Cache is not a writable directory")
    }
  }

  package func record(_ result: Record) throws {
    let directory = base.appendingPathComponent("history")
    try files.createDirectory(at: directory, withIntermediateDirectories: true)
    let path = directory.appendingPathComponent(UUID().uuidString + ".json")
    try JSONEncoder().encode(result).write(to: path, options: .atomic)
  }

  public enum Action: String, Encodable { case size, clean, prune }
  public struct Entry: Encodable {
    public let build: String
    public let path: String
    public let bytes: Int64?
  }

  public func manage(_ action: Action, version: String? = nil, confirm: Bool = false) throws
    -> [Entry]
  {
    guard version == nil || action == .clean, !confirm || action != .size else {
      throw Failure("Invalid cache arguments")
    }
    return try withLock(exclusive: confirm) {
      var result: [Entry] = []
      let entries = try files.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)
      for entry in entries.sorted(by: { $0.path < $1.path }) {
        let name = entry.lastPathComponent
        let path = entry.appendingPathComponent("CAS")
        guard Toolchain.validBuildID(name),
          !isLink(entry), !isLink(path), !isLink(entry.appendingPathComponent(".xcas")),
          (try? path.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
          (try? Data(contentsOf: entry.appendingPathComponent(".xcas"))) == Data(name.utf8)
        else { continue }
        if action == .clean && name != (version ?? build) { continue }
        if action == .prune && name == build { continue }
        let bytes = action == .size ? try allocatedBytes(path) : nil
        result.append(Entry(build: name, path: path.path, bytes: bytes))
        if confirm { try files.removeItem(at: path) }
      }
      return result
    }
  }

  private func allocatedBytes(_ path: URL) throws -> Int64 {
    let du = Process()
    du.executableURL = URL(fileURLWithPath: "/usr/bin/du")
    du.arguments = ["-sk", path.path]
    let pipe = Pipe()
    du.standardOutput = pipe
    du.standardError = FileHandle.nullDevice
    try du.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    du.waitUntilExit()
    guard du.terminationStatus == 0,
      let size = Int64(String(decoding: data, as: UTF8.self).prefix(while: \.isNumber))
    else {
      throw Failure("Cannot measure \(path.path)")
    }
    return size * 1024
  }
}
