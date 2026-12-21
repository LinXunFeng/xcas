import Foundation

public struct Metrics: Codable {
  public package(set) var hits = 0
  public package(set) var total = 0
  public var hitRate: Double? { total > 0 ? Double(hits) / Double(total) : nil }
  package init(hits: Int = 0, total: Int = 0) {
    self.hits = hits
    self.total = total
  }

  package mutating func add(_ other: Metrics) {
    hits += other.hits
    total += other.total
  }

  package mutating func read(_ line: String) {
    // Per-task remarks repeat a single lookup. Only trust Xcode's summary.
    guard let note = line.range(of: "note: ") else { return }
    let parts = line[note.upperBound...].split(separator: " ", maxSplits: 6)
    guard parts.count >= 6, ["hit", "hits"].contains(parts[1]), parts[2] == "/",
      parts[4] == "cacheable",
      ["task", "tasks"].contains(parts[5]), let n = Int(parts[0]), let count = Int(parts[3]),
      n >= 0, count >= n, count <= Int32.max
    else { return }
    hits += n
    total += count
  }
}

public enum BuildTool: String, Codable { case xcodebuild, flutter, other }

// Absent on older records. A closed scope must never fall back to project-only matching.
package enum FlutterScope: Codable, Equatable {
  case workspace(String, mapping: String)
  case closed
}

public struct Record: Codable {
  public let date: Date
  public let build: String
  public let seconds: Double
  public let status: Int32
  public fileprivate(set) var metrics: Metrics
  public let projectID: String?
  public let tool: BuildTool?
  let invocationID: UUID?
  let flutterScope: FlutterScope?
  // Non-nil for log-derived metrics. Stream counts already cover the whole command.
  let activityIDs: Set<UUID>?

  fileprivate var hasStreamMetrics: Bool { metrics.total > 0 && activityIDs == nil }

  fileprivate func matches(_ activity: Record) -> Bool {
    guard build == activity.build, date >= activity.date,
      date.addingTimeInterval(-seconds) <= activity.date.addingTimeInterval(-activity.seconds)
    else { return false }
    if let id = activity.invocationID { return invocationID == id }
    switch flutterScope {
    case .closed: return false
    case .workspace:
      if let scope = activity.flutterScope { return scope == flutterScope }
      // Without workspace evidence we can suppress a possible stream copy, never infer counts.
      return hasStreamMetrics
    case nil:
      // Preserve old project-only pairs, but never assign newly scoped logs to a legacy Flutter app.
      return tool != .flutter || activity.flutterScope == nil || hasStreamMetrics
    }
  }

  var valid: Bool {
    func validDigest(_ value: String) -> Bool {
      value.utf8.count == 64 && value.allSatisfy(\.isHexDigit)
    }
    if let projectID, !validDigest(projectID) { return false }
    if case .workspace(let digest, let mapping) = flutterScope,
      !validDigest(digest) || !validDigest(mapping)
    {
      return false
    }
    if tool == .other { return false }
    return Toolchain.validBuildID(build) && seconds >= 0 && metrics.hits >= 0
      && metrics.total >= metrics.hits && metrics.total <= Int32.max
      && (0..<253_402_300_800).contains(date.timeIntervalSince1970)
  }

  package init(
    date: Date, build: String, seconds: Double, status: Int32, metrics: Metrics, projectID: String?,
    tool: BuildTool, invocationID: UUID? = nil, activityIDs: Set<UUID>? = nil,
    flutterScope: FlutterScope? = nil
  ) {
    self.date = date
    self.build = build
    self.seconds = seconds
    self.status = status
    self.metrics = metrics
    self.projectID = projectID
    self.tool = tool
    self.invocationID = invocationID
    self.flutterScope = flutterScope
    self.activityIDs = activityIDs
  }
}

public struct History: Encodable {
  public let records: [Record]
  public let skipped: Int
  public let builds: Int
  public let failures: Int
  public let observed: Int
  public let seconds: Double
  public let hits: Int
  public let total: Int
  public let hitRate: Double?

  public init(
    base: URL, limit: Int = 20, build: String? = nil, projectID: String? = nil,
    derivedData: URL? = nil
  ) throws {
    guard limit >= 0 else { throw Failure.negativeLimit }
    let directory = base.appendingPathComponent("history")
    let entries =
      files.fileExists(atPath: directory.path)
      ? try files.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles)
      : []
    var supervised = [Record]()
    var imported = [UUID: Record]()
    var rows = [Record]()
    var builds = 0
    var failures = 0
    var observed = 0
    var skipped = 0
    var metrics = Metrics()
    var seconds = 0.0
    let decoder = JSONDecoder()
    for file in entries where file.pathExtension == "json" {
      guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
        let row = try? decoder.decode(Record.self, from: Data(contentsOf: file)),
        row.valid
      else {
        skipped += 1
        continue
      }
      let name = file.deletingPathExtension().lastPathComponent
      if name.hasPrefix("activity-"),
        let id = UUID(uuidString: String(name.dropFirst("activity-".count)))
      {
        imported[id] = row
      } else {
        supervised.append(row)
      }
    }
    // Summaries already included by exec must survive log rotation. Import only additional logs.
    let included = Set(supervised.flatMap { $0.activityIDs ?? [] })
    for id in included { imported.removeValue(forKey: id) }
    if let derivedData {
      ActivityLog.scan(derivedData, base: base, known: included.union(imported.keys)) { id, row in
        imported[id] = row
        // A read-only store can still report the current observations.
        try? Store(base: base, build: row.build).record(row, activityID: id)
      }
    }
    for row in Self.merge(supervised, activities: imported.values).sorted(by: { $0.date > $1.date })
    {
      guard build == nil || row.build == build, projectID == nil || row.projectID == projectID
      else { continue }
      guard (seconds + row.seconds).isFinite else {
        skipped += 1
        continue
      }
      seconds += row.seconds
      metrics.add(row.metrics)
      builds += 1
      if row.status != 0 { failures += 1 }
      if row.metrics.total > 0 { observed += 1 }
      if rows.count < limit { rows.append(row) }
    }
    records = rows
    self.skipped = skipped
    self.builds = builds
    self.failures = failures
    self.observed = observed
    self.seconds = seconds
    hits = metrics.hits
    total = metrics.total
    hitRate = metrics.hitRate
  }

  // One Flutter command can span several Xcode builds. Keep command metrics when present.
  private static func merge(_ commands: [Record], activities: some Sequence<Record>)
    -> [Record]
  {
    var rows = commands
    // Explicit prefix mappings can differ from the project selected for history filtering.
    let byMappingOrProject = Dictionary(grouping: commands.indices) { index -> String? in
      let command = commands[index]
      if case .workspace(_, let mapping) = command.flutterScope { return mapping }
      return command.projectID
    }
    let byInvocation = Dictionary(grouping: commands.indices, by: { commands[$0].invocationID })
    var untagged = [Int: [Record]]()
    var ambiguous = Set<Int>()
    for activity in activities {
      let candidates: [Int]
      if let id = activity.invocationID {
        candidates = byInvocation[id] ?? []
      } else if let id = activity.projectID {
        candidates = byMappingOrProject[id] ?? []
      } else {
        candidates = []
      }
      let matches = candidates.filter { commands[$0].matches(activity) }
      // A log shared by multiple commands also rules out any other inferred match for them.
      if activity.invocationID == nil, matches.count > 1 { ambiguous.formUnion(matches) }
      // Do not count a possible duplicate of observed stream metrics as a separate build.
      if activity.invocationID == nil,
        matches.contains(where: {
          let command = commands[$0]
          return (command.flutterScope != nil || command.tool == .flutter)
            && command.hasStreamMetrics
        })
      {
        continue
      }
      guard matches.count == 1, let index = matches.first else {
        rows.append(activity)
        continue
      }
      let command = commands[index]
      guard !command.hasStreamMetrics else { continue }
      if activity.invocationID == nil, command.flutterScope != nil {
        untagged[index, default: []].append(activity)
      } else {
        rows[index].metrics.add(activity.metrics)
      }
    }
    for (index, logs) in untagged {
      guard !ambiguous.contains(index), logs.count == 1, let log = logs.first else {
        rows.append(contentsOf: logs)
        continue
      }
      rows[index].metrics.add(log.metrics)
    }
    return rows
  }
}
