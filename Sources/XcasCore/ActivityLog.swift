import Foundation
import zlib

package struct ActivityLog {
  private let id: UUID
  private let project: URL
  private let interval: DateInterval
  private let status: Int32
  private let summary: Summary

  package static let derivedData = files.homeDirectoryForCurrentUser.appendingPathComponent(
    "Library/Developer/Xcode/DerivedData")
  package static let invocationKey = "XCAS_INVOCATION_ID"

  private struct Manifest: Decodable {
    let logs: [String: Entry]
    struct Entry: Decodable {
      let timeStartedRecording: Double?
      let timeStoppedRecording: Double?
      let primaryObservable: Observable?
      let fileName: String?
    }
    struct Observable: Decodable {
      let highLevelStatus: String?
    }
  }

  // Filter the manifest before decompressing logs. Concurrent builds can share a cache and root.
  package static func metrics(
    in directory: URL = derivedData, during interval: ClosedRange<Date>, cache: String,
    invocationID: UUID
  ) -> (metrics: Metrics, ids: Set<UUID>) {
    var metrics = Metrics()
    var ids = Set<UUID>()
    visit(directory, during: interval, known: []) { log in
      let result = log.summary
      guard result.invocationID == invocationID, result.path == cache else { return }
      ids.insert(log.id)
      metrics.add(result.metrics)
    }
    return (metrics, ids)
  }

  static func scan(
    _ derivedData: URL, base: URL, known: Set<UUID>, receive: (UUID, Record) -> Void
  ) {
    visit(derivedData, known: known) { log in
      let result = log.summary
      let domain = URL(fileURLWithPath: result.path, isDirectory: true).standardizedFileURL
        .deletingLastPathComponent()
      let build = domain.lastPathComponent
      guard result.path.hasSuffix("/CAS"), Toolchain.validBuildID(build),
        domain.deletingLastPathComponent().path == base.standardizedFileURL.path
      else { return }
      let record = Record(
        date: log.interval.end, build: build, seconds: log.interval.duration,
        status: log.status, metrics: result.metrics,
        projectID: result.projectID ?? workspaceID(log.project), tool: .xcodebuild,
        invocationID: result.invocationID)
      if record.valid { receive(log.id, record) }
    }
  }

  private struct Summary {
    let path: String
    let projectID: String?
    let invocationID: UUID?
    let metrics: Metrics
  }

  private static func visit(
    _ derivedData: URL, during window: ClosedRange<Date>? = nil, known: Set<UUID>,
    receive: (ActivityLog) -> Void
  ) {
    let projects = try? files.contentsOfDirectory(
      at: derivedData, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
    var seen = known
    for project in projects ?? [] {
      let logs = project.appendingPathComponent("Logs/Build")
      guard let data = try? Data(contentsOf: logs.appendingPathComponent("LogStoreManifest.plist")),
        let manifest = try? PropertyListDecoder().decode(Manifest.self, from: data)
      else { continue }
      for (id, entry) in manifest.logs {
        guard let uuid = UUID(uuidString: id), entry.fileName == id + ".xcactivitylog",
          !seen.contains(uuid), let start = entry.timeStartedRecording,
          let end = entry.timeStoppedRecording, start > 0, end >= start,
          let status = entry.primaryObservable?.highLevelStatus, ["S", "W", "E"].contains(status)
        else { continue }
        let interval = DateInterval(
          start: Date(timeIntervalSinceReferenceDate: start), duration: end - start)
        if let window, interval.start < window.lowerBound || interval.end > window.upperBound {
          continue
        }
        let file = logs.appendingPathComponent(id + ".xcactivitylog")
        guard let result = parse(file) else { continue }
        seen.insert(uuid)
        receive(
          ActivityLog(
            id: uuid, project: project, interval: interval,
            status: status == "E" ? 1 : 0, summary: result))
      }
    }
  }

  private static func workspaceID(_ directory: URL) -> String? {
    struct Info: Decodable { let WorkspacePath: String }
    guard let data = try? Data(contentsOf: directory.appendingPathComponent("info.plist")),
      let info = try? PropertyListDecoder().decode(Info.self, from: data),
      info.WorkspacePath.hasPrefix("/")
    else { return nil }
    let workspace = URL(fileURLWithPath: info.WorkspacePath, isDirectory: true)
    // For a Swift package Xcode records the package directory itself.
    let folder =
      ["xcworkspace", "xcodeproj"].contains(workspace.pathExtension)
      ? workspace.deletingLastPathComponent() : workspace
    return try? Project(directory: folder, environment: [:]).projectID
  }

  private static func parse(_ file: URL) -> Summary? {
    guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
      let stream = gzopen(file.path, "rb")
    else { return nil }
    defer { gzclose(stream) }
    var path: String?
    var mapping: String?
    var invocationID: UUID?
    var metrics = Metrics()
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 65536)
    let note = Data("\"note: ".utf8)
    var first = true
    while true {
      let count = gzread(stream, &buffer, UInt32(buffer.count))
      guard count >= 0 else { return nil }
      data.append(contentsOf: buffer.prefix(Int(count)))
      if first {
        guard data.starts(with: "SLF".utf8) else { return nil }
        first = false
      }
      // Retain enough lookahead for split settings and notes. SLF binary sections
      // can span many chunks without a console line break.
      let end = count == 0 ? data.endIndex : max(0, data.endIndex - 8192)
      if path == nil {
        path =
          data.setting("COMPILATION_CACHE_CAS_PATH")
          ?? data.value(after: "\"ValidateCAS ", until: "/builtin ")
      }
      if mapping == nil { mapping = data.setting("CLANG_OTHER_PREFIX_MAPPINGS") }
      if invocationID == nil {
        invocationID = data.setting(invocationKey).flatMap(UUID.init(uuidString:))
      }
      var offset = 0
      while let match = data.range(of: note, in: offset..<data.endIndex), match.lowerBound < end {
        offset = match.upperBound
        let line = data[(match.lowerBound + 1)..<min(offset + 96, data.endIndex)].prefix {
          $0 != 13
        }
        metrics.read(String(decoding: line, as: UTF8.self))
      }
      if count == 0 { break }
      data = Data(data[end...])
    }
    // A truncated gzip stream can return zero bytes before the trailer arrives.
    var error: Int32 = 0
    gzerror(stream, &error)
    guard error == Z_OK, let path, path.hasPrefix("/") else { return nil }
    var projectID: String?
    if let mapping, mapping.hasPrefix("/"), mapping.hasSuffix("=/^wt") {
      let root = String(mapping.dropLast(5)).replacingOccurrences(
        of: #"\\(.)"#, with: "$1", options: .regularExpression)
      projectID = Project.identifier(root)
    }
    return Summary(path: path, projectID: projectID, invocationID: invocationID, metrics: metrics)
  }
}

extension Data {
  // SLF stores carriage-return separated console text alongside structured diagnostics.
  fileprivate func value(after marker: String, until delimiter: String = "\r") -> String? {
    guard let start = range(of: Data(marker.utf8))?.upperBound else { return nil }
    let slice = self[start..<Swift.min(start + 8192, endIndex)]
    guard let end = slice.range(of: Data(delimiter.utf8))?.lowerBound else { return nil }
    return String(decoding: slice[..<end], as: UTF8.self)
  }

  fileprivate func setting(_ name: String) -> String? {
    let prefix = " export " + name
    if let raw = value(after: prefix + "\\=") {
      return raw.replacingOccurrences(of: #"\\(.)"#, with: "$1", options: .regularExpression)
    }
    return value(after: prefix + "=")?.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
  }
}
