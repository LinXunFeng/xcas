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

public struct Record: Codable {
  public let date: Date
  public let build: String
  public let seconds: Double
  public let status: Int32
  public fileprivate(set) var metrics: Metrics
  public let projectID: String?
  public let tool: BuildTool?
  let invocationID: UUID?
  // Non-nil for log-derived metrics. Stream counts already cover the whole command.
  let activityIDs: Set<UUID>?

  var valid: Bool {
    if let projectID, projectID.utf8.count != 64 || !projectID.allSatisfy(\.isHexDigit) {
      return false
    }
    if tool == .other { return false }
    return Toolchain.validBuildID(build) && seconds >= 0 && metrics.hits >= 0
      && metrics.total >= metrics.hits && metrics.total <= Int32.max
      && (0..<253_402_300_800).contains(date.timeIntervalSince1970)
  }

  package init(
    date: Date, build: String, seconds: Double, status: Int32, metrics: Metrics, projectID: String?,
    tool: BuildTool, invocationID: UUID? = nil, activityIDs: Set<UUID>? = nil
  ) {
    self.date = date
    self.build = build
    self.seconds = seconds
    self.status = status
    self.metrics = metrics
    self.projectID = projectID
    self.tool = tool
    self.invocationID = invocationID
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
    let byProject = Dictionary(grouping: commands.indices, by: { commands[$0].projectID })
    let byInvocation = Dictionary(grouping: commands.indices, by: { commands[$0].invocationID })
    for activity in activities {
      let candidates: [Int]
      if let id = activity.invocationID {
        candidates = byInvocation[id] ?? []
      } else if let id = activity.projectID {
        candidates = byProject[id] ?? []
      } else {
        candidates = []
      }
      let matches = candidates.filter { index in
        let command = commands[index]
        return command.build == activity.build && command.date >= activity.date
          && command.date.addingTimeInterval(-command.seconds)
            <= activity.date.addingTimeInterval(-activity.seconds)
      }
      guard matches.count == 1, let index = matches.first else {
        rows.append(activity)
        continue
      }
      let command = commands[index]
      if command.metrics.total == 0 || command.activityIDs != nil {
        rows[index].metrics.add(activity.metrics)
      }
    }
    return rows
  }
}
