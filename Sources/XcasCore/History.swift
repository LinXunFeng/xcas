import Foundation

public struct Metrics: Codable {
  public package(set) var hits = 0
  public package(set) var total = 0
  public var hitRate: Double? { total > 0 ? Double(hits) / Double(total) : nil }
  package init(hits: Int = 0, total: Int = 0) {
    self.hits = hits
    self.total = total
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
  public let metrics: Metrics
  public let projectID: String?
  public let tool: BuildTool?

  fileprivate var valid: Bool {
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
    tool: BuildTool
  ) {
    self.date = date
    self.build = build
    self.seconds = seconds
    self.status = status
    self.metrics = metrics
    self.projectID = projectID
    self.tool = tool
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

  public init(base: URL, limit: Int = 20, build: String? = nil, projectID: String? = nil) throws {
    guard limit >= 0 else { throw Failure("History limit cannot be negative") }
    let directory = base.appendingPathComponent("history")
    let entries =
      files.fileExists(atPath: directory.path)
      ? try files.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles)
      : []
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
      guard build == nil || row.build == build, projectID == nil || row.projectID == projectID
      else { continue }
      guard (seconds + row.seconds).isFinite else {
        skipped += 1
        continue
      }
      seconds += row.seconds
      metrics.hits += row.metrics.hits
      metrics.total += row.metrics.total
      builds += 1
      if row.status != 0 { failures += 1 }
      if row.metrics.total > 0 { observed += 1 }
      if limit > 0 { rows.append(row) }
    }
    if limit > 0 { rows.sort { $0.date > $1.date } }
    records = Array(rows.prefix(limit))
    self.skipped = skipped
    self.builds = builds
    self.failures = failures
    self.observed = observed
    self.seconds = seconds
    hits = metrics.hits
    total = metrics.total
    hitRate = metrics.hitRate
  }
}
