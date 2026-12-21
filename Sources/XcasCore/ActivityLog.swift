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

  package static func mappedProjectID(_ mapping: String?) -> String? {
    guard let mapping, mapping.hasPrefix("/"), mapping.hasSuffix("=/^wt") else { return nil }
    let root = String(mapping.dropLast(5)).replacingOccurrences(
      of: #"\\(.)"#, with: "$1", options: .regularExpression)
    return Project.identifier(root)
  }

  // A workspace can share its mapping root with several Flutter apps. Store only the digest.
  package static func flutterScope(workspace: URL, projectID: String, cache: String) -> String {
    let path = workspace.standardizedFileURL.resolvingSymlinksInPath().path
    return Project.identifier("\(path)\0\(projectID)\0\(cache)")
  }

  private var workspace: URL? {
    struct Info: Decodable { let WorkspacePath: String }
    guard let data = try? Data(contentsOf: project.appendingPathComponent("info.plist")),
      let info = try? PropertyListDecoder().decode(Info.self, from: data),
      info.WorkspacePath.hasPrefix("/")
    else { return nil }
    return URL(fileURLWithPath: info.WorkspacePath, isDirectory: true)
  }

  private func scope(for workspace: URL?) -> FlutterScope? {
    guard let workspace, let projectID = summary.projectID else { return nil }
    return .workspace(
      Self.flutterScope(workspace: workspace, projectID: projectID, cache: summary.path),
      mapping: projectID)
  }

  // Filter the manifest before decompressing logs. Concurrent builds can share a cache and root.
  package static func metrics(
    in directory: URL = derivedData, during interval: ClosedRange<Date>, cache: String,
    invocationID: UUID, flutterScope: FlutterScope? = nil
  ) -> (metrics: Metrics, ids: Set<UUID>, remainingScope: FlutterScope?) {
    var metrics = Metrics()
    var ids = Set<UUID>()
    var untagged = [ActivityLog]()
    visit(directory, during: interval, known: []) { log in
      let result = log.summary
      guard result.path == cache else { return }
      if result.invocationID == nil {
        if let flutterScope, log.scope(for: log.workspace) == flutterScope { untagged.append(log) }
        return
      }
      guard result.invocationID == invocationID else { return }
      ids.insert(log.id)
      metrics.add(result.metrics)
    }
    if untagged.count == 1, let log = untagged.first {
      ids.insert(log.id)
      metrics.add(log.summary.metrics)
    }
    return (metrics, ids, untagged.isEmpty ? flutterScope : .closed)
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
      let workspace = log.workspace
      let record = Record(
        date: log.interval.end, build: build, seconds: log.interval.duration,
        status: log.status, metrics: result.metrics,
        projectID: result.projectID ?? workspace.flatMap(workspaceID), tool: .xcodebuild,
        invocationID: result.invocationID, flutterScope: log.scope(for: workspace))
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

  private static func workspaceID(_ workspace: URL) -> String? {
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
    var marker: String?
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
      guard data.collect("COMPILATION_CACHE_CAS_PATH", before: end, into: &path),
        data.collect("CLANG_OTHER_PREFIX_MAPPINGS", before: end, into: &mapping),
        data.collect(invocationKey, before: end, into: &marker),
        data.collectCAS(before: end, into: &path)
      else { return nil }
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
    let invocationID = marker.flatMap(UUID.init(uuidString:))
    guard marker == nil || invocationID != nil else { return nil }
    let projectID = mappedProjectID(mapping)
    return Summary(path: path, projectID: projectID, invocationID: invocationID, metrics: metrics)
  }
}

extension Data {
  // SLF stores carriage-return separated console text alongside structured diagnostics.
  fileprivate func collectCAS(before end: Int, into path: inout String?) -> Bool {
    let prefix = Data("\"ValidateCAS ".utf8)
    let delimiter = Data("/builtin ".utf8)
    var offset = startIndex
    while let match = range(of: prefix, in: offset..<endIndex), match.lowerBound < end {
      offset = match.upperBound
      let bytes = self[offset...].prefix(8192)
      guard let stop = bytes.range(of: delimiter)?.lowerBound else { continue }
      let current = String(decoding: bytes[..<stop], as: UTF8.self)
      if let path, path != current { return false }
      path = current
    }
    return true
  }

  // Xcode repeats settings across build steps, with both literal and shell-escaped assignments.
  fileprivate func collect(_ name: String, before end: Int, into value: inout String?) -> Bool {
    let prefix = Data(("export " + name).utf8)
    var offset = startIndex
    while let match = range(of: prefix, in: offset..<endIndex), match.lowerBound < end {
      offset = match.upperBound
      if match.lowerBound > startIndex,
        ![9, 10, 13, 32, 34].contains(self[match.lowerBound - 1])
      {
        continue
      }
      let suffix = self[offset...]
      let escaped = suffix.starts(with: "\\=".utf8)
      guard escaped || suffix.first == 61 else { continue }
      let bytes = suffix.dropFirst(escaped ? 2 : 1).prefix(8192)
      guard let stop = bytes.firstIndex(of: 13) else { return false }
      let raw = String(decoding: bytes[..<stop], as: UTF8.self)
      let current: String
      if escaped {
        current = raw.replacingOccurrences(of: #"\\(.)"#, with: "$1", options: .regularExpression)
      } else if raw.hasPrefix("\"") || raw.hasSuffix("\"") {
        guard raw.count >= 2, raw.hasPrefix("\""), raw.hasSuffix("\"") else { return false }
        current = String(raw.dropFirst().dropLast())
      } else {
        current = raw
      }
      if let value, value != current { return false }
      value = current
    }
    return true
  }
}
