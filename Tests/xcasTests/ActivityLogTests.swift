import XCTest
import XcasCore
import zlib

final class ActivityLogTests: XCTestCase {
  private let base = FileManager.default.temporaryDirectory.appendingPathComponent(
    UUID().uuidString)
  private var derived: URL { base.appendingPathComponent("DerivedData") }
  private var logs: URL { derived.appendingPathComponent("Runner/Logs/Build") }
  private var cache: String { base.appendingPathComponent("27A/CAS").path }
  private var root: URL { base.appendingPathComponent("app with spaces") }
  private var entries = [String: [String: Any]]()

  override func tearDownWithError() throws {
    try FileManager.default.removeItem(at: base)
  }

  @discardableResult
  private func log(_ text: String, status: String = "S", end: Double = 100, start: Double = 90)
    throws -> URL
  {
    try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
    let id = UUID().uuidString
    let file = logs.appendingPathComponent(id + ".xcactivitylog")
    entries[id] = [
      "fileName": file.lastPathComponent, "primaryObservable": ["highLevelStatus": status],
      "timeStartedRecording": start, "timeStoppedRecording": end,
    ]
    try PropertyListSerialization.data(
      fromPropertyList: ["logs": entries], format: .binary, options: 0
    )
    .write(to: logs.appendingPathComponent("LogStoreManifest.plist"))
    let stream = try XCTUnwrap(gzopen(file.path, "wb"))
    gzputs(stream, "SLF013#\(text)\r")
    XCTAssertEqual(gzclose(stream), Z_OK)
    return file
  }

  private var settings: String {
    "    export COMPILATION_CACHE_CAS_PATH=\"\(cache)\"\r"
      + "    export CLANG_OTHER_PREFIX_MAPPINGS=\"\(root.path)=/^wt\"\r"
  }

  func testImportAndRetention() throws {
    let id = try Project(directory: root, environment: [:]).projectID
    try log(
      settings
        + "40\"note: 2 hits / 3 cacheable tasks (67%)\r1(5@33\"2 hits / 3 cacheable tasks (67%)")
    try log(settings + "40\"note: 0 hits / 1 cacheable task (0%)", status: "E", end: 101)
    try log(settings + "12\"note: local cache hit", status: "W", end: 102)
    let history = try History(base: base, limit: 1, projectID: id, derivedData: derived)
    XCTAssertEqual(history.builds, 3)
    XCTAssertEqual(history.records.count, 1)
    XCTAssertNil(history.records.first?.metrics.hitRate)
    XCTAssertEqual(history.failures, 1)
    XCTAssertEqual(history.observed, 2)
    XCTAssertEqual(history.seconds, 33)
    XCTAssertEqual(history.hits, 2)
    XCTAssertEqual(history.total, 4)
    XCTAssertEqual(try History(base: base, limit: 0, derivedData: derived).hitRate, 0.5)
    try FileManager.default.removeItem(at: derived)
    XCTAssertEqual(try History(base: base, build: "27A").builds, 3)
    XCTAssertEqual(try History(base: base, build: "27B").builds, 0)
    XCTAssertEqual(try History(base: base, projectID: "other").builds, 0)
    for file in try FileManager.default.contentsOfDirectory(
      at: base.appendingPathComponent("history"), includingPropertiesForKeys: nil)
    {
      let json = try String(contentsOf: file, encoding: .utf8)
      XCTAssertFalse(json.contains("app with spaces"))
      XCTAssertFalse(json.contains("cacheable"))
    }
  }

  func testIgnoresUnrelatedOrIncompleteLogs() throws {
    try log(" export FLUTTER_XCODE_COMPILATION_CACHE_CAS_PATH=\(cache)")
    try log(" export COMPILATION_CACHE_CAS_PATH=\(cache)-other")
    try log(" export COMPILATION_CACHE_CAS_PATH=\(base.path)-other/27A/CAS")
    try log(settings, end: 0)
    try log(settings, status: "unknown")
    try Data("invalid".utf8).write(to: log(settings))
    let history = try History(base: base, derivedData: derived)
    XCTAssertEqual(history.builds, 0)
  }

  func testEscapedSettingsAndWorkspaceFallback() throws {
    let workspace = root.appendingPathComponent("Runner.xcworkspace")
    try log("\"ValidateCAS \(cache)/builtin tool")
    try PropertyListEncoder().encode(["WorkspacePath": workspace.path]).write(
      to: derived.appendingPathComponent("Runner/info.plist"))
    try log(
      " export COMPILATION_CACHE_CAS_PATH\\=\(cache)\r"
        + " export CLANG_OTHER_PREFIX_MAPPINGS\\=\(root.path)\\=/\\^wt\r"
        + "39\"note: 1 hit / 1 cacheable task (100%)")
    let id = try Project(directory: root, environment: [:]).projectID
    let result = try History(base: base, projectID: id, derivedData: derived)
    XCTAssertEqual(result.builds, 2)
    XCTAssertEqual(result.hitRate, 1)
  }

  func testPackageDirectoryAndChunkBoundaries() throws {
    let padding = String(repeating: "x", count: 65520)
    try log(
      padding + "\"ValidateCAS \(cache)/builtin tool"
        + String(repeating: "x", count: 70000) + "\r" + padding
        + "40\"note: 2 hits / 3 cacheable tasks (67%)")
    try PropertyListEncoder().encode(["WorkspacePath": root.path]).write(
      to: derived.appendingPathComponent("Runner/info.plist"))
    let id = try Project(directory: root, environment: [:]).projectID
    let history = try History(base: base, projectID: id, derivedData: derived)
    XCTAssertEqual(history.hits, 2)
    XCTAssertEqual(history.total, 3)
  }

  func testCompleteMarkerBeforeLongBinarySection() throws {
    let section = String(repeating: "x", count: 70000)
    try log(
      "\"ValidateCAS \(cache)/builtin tool" + section
        + "40\"note: 2 hits / 3 cacheable tasks (67%)" + section)
    XCTAssertEqual(try History(base: base, derivedData: derived).total, 3)
  }

  func testTruncatedLogIsRetried() throws {
    let file = try log(settings + "40\"note: 3 hits / 3 cacheable tasks (100%)")
    let complete = try Data(contentsOf: file)
    try complete.dropLast(6).write(to: file)
    XCTAssertEqual(try History(base: base, derivedData: derived).builds, 0)
    try complete.write(to: file)
    XCTAssertEqual(try History(base: base, derivedData: derived).hits, 3)
  }

  func testMissingProjectIDsDoNotMatch() throws {
    try log("\"ValidateCAS \(cache)/builtin tool")
    try Store(base: base, build: "27A").record(
      Record(
        date: Date(timeIntervalSinceReferenceDate: 101), build: "27A",
        seconds: 12, status: 0, metrics: Metrics(), projectID: nil, tool: .flutter))
    XCTAssertEqual(try History(base: base, derivedData: derived).builds, 2)
  }

  private func invocationSetting(_ id: UUID) -> String {
    " export XCAS_INVOCATION_ID=\(id)\r"
  }

  private var workspace: URL { root.appendingPathComponent("app/ios/Runner.xcworkspace") }
  private func scope(for workspace: URL) throws -> FlutterScope {
    let project = try Project(directory: root, environment: [:]).projectID
    return .workspace(
      ActivityLog.flutterScope(workspace: workspace, projectID: project, cache: cache),
      mapping: project)
  }

  private var window: ClosedRange<Date> {
    Date(timeIntervalSinceReferenceDate: 90)...Date(timeIntervalSinceReferenceDate: 102)
  }

  private func setWorkspace(_ url: URL) throws {
    try PropertyListEncoder().encode(["WorkspacePath": url.path]).write(
      to: derived.appendingPathComponent("Runner/info.plist"))
  }

  func testUntaggedArchiveUsesWorkspaceMappingAndOnlyTheSummaryNote() throws {
    let id = UUID()
    let scope = try scope(for: workspace)
    let summary = "2976 hits / 2981 cacheable tasks (100%)"
    let note = "40\"note: " + summary + "\r1(5@33\"" + summary
    func read() -> (metrics: Metrics, ids: Set<UUID>, remainingScope: FlutterScope?) {
      ActivityLog.metrics(
        in: derived, during: window, cache: cache, invocationID: id, flutterScope: scope
      )
    }

    try log(settings + note)
    XCTAssertNil(read().metrics.hitRate)
    try setWorkspace(root.appendingPathComponent("other/ios/Runner.xcworkspace"))
    XCTAssertNil(read().metrics.hitRate)
    try setWorkspace(workspace)
    try log(settings + invocationSetting(UUID()) + note)
    try log(settings + "export XCAS_INVOCATION_ID=\(UUID())\r" + note)
    try log(settings + " export XCAS_INVOCATION_ID=invalid\r" + note)
    try log(settings + note, start: 89)
    try log(settings + note, end: 103)
    try log(settings.replacingOccurrences(of: "27A", with: "27B") + note)
    try log(settings.replacingOccurrences(of: root.path, with: "/other") + note)
    try log("\"ValidateCAS \(cache)/builtin tool\r" + note)
    let result = read()
    XCTAssertEqual(result.ids.count, 1)
    XCTAssertEqual(result.metrics.hits, 2976)
    XCTAssertEqual(result.metrics.total, 2981)
    XCTAssertEqual(String(format: "%.1f", try XCTUnwrap(result.metrics.hitRate) * 100), "99.8")
    try log(settings + note)
    XCTAssertNil(read().metrics.hitRate)
    try log(settings + invocationSetting(id) + "40\"note: 0 hits / 1 cacheable task")
    XCTAssertEqual(read().metrics.hitRate, 0)
  }

  func testConflictingExportsAreNotEvidence() throws {
    let id = UUID()
    let marker = invocationSetting(id)
    let note = "40\"note: 5 hits / 5 cacheable tasks"
    try log(settings + " export XCAS_INVOCATION_ID=\"\(id)\r" + note)
    try log(settings + marker + "\"ValidateCAS /other/CAS/builtin tool\r" + note)
    try log(settings + marker + invocationSetting(UUID()) + note)
    try log(
      settings + marker + String(repeating: "x", count: 70000) + invocationSetting(UUID()) + note)
    try log(settings + marker + " export CLANG_OTHER_PREFIX_MAPPINGS=/other=/^wt\r" + note)
    try log(settings + marker + " export COMPILATION_CACHE_CAS_PATH=/other/CAS\r" + note)
    try log(settings + marker + " export XCAS_INVOCATION_ID=broken\r" + note)
    let result = ActivityLog.metrics(in: derived, during: window, cache: cache, invocationID: id)
    XCTAssertTrue(result.ids.isEmpty)
    XCTAssertEqual(try History(base: base, derivedData: derived).builds, 0)
  }

  func testConcurrentStreamCountsExcludeAmbiguousCopies() throws {
    let project = try Project(directory: root, environment: [:]).projectID
    let scope = try scope(for: workspace)
    let store = Store(base: base, build: "27A")
    for count in 1...2 {
      try store.record(
        Record(
          date: window.upperBound, build: "27A", seconds: 12, status: 0,
          metrics: Metrics(hits: 1, total: 3), projectID: project, tool: .flutter,
          invocationID: UUID(), flutterScope: scope))
      try log(settings + "40\"note: 1 hit / 3 cacheable tasks")
      try setWorkspace(workspace)
      let result = try History(base: base, derivedData: derived)
      XCTAssertEqual(result.builds, count)
      XCTAssertEqual(result.total, 3 * count)
    }
  }

  func testConsumedUntaggedMatchCannotAcceptAnotherDelayedLog() throws {
    let id = UUID()
    let project = try Project(directory: root, environment: [:]).projectID
    let scope = try scope(for: workspace)
    try log(settings + "40\"note: 1 hit / 2 cacheable tasks")
    try setWorkspace(workspace)
    let initial = ActivityLog.metrics(
      in: derived, during: window, cache: cache, invocationID: id, flutterScope: scope)
    XCTAssertEqual(initial.remainingScope, .closed)
    try Store(base: base, build: "27A").record(
      Record(
        date: window.upperBound, build: "27A", seconds: 12, status: 0,
        metrics: initial.metrics, projectID: project, tool: .flutter, invocationID: id,
        activityIDs: initial.ids, flutterScope: initial.remainingScope))
    try log(settings + "40\"note: 2 hits / 3 cacheable tasks", end: 101)
    try log(settings + invocationSetting(id) + "40\"note: 3 hits / 4 cacheable tasks", end: 102)
    let result = try History(base: base, derivedData: derived)
    XCTAssertEqual(result.builds, 2)
    XCTAssertEqual(result.records.first { $0.tool == .flutter }?.metrics.total, 6)
    XCTAssertEqual(result.records.first { $0.tool == .xcodebuild }?.metrics.total, 3)
    XCTAssertEqual(try History(base: base).total, 9)
  }

  func testHistorySkipsRawWorkspacePaths() throws {
    try Store(base: base, build: "27A").record(
      Record(
        date: window.upperBound, build: "27A", seconds: 12, status: 0,
        metrics: Metrics(), projectID: nil, tool: .flutter, invocationID: UUID(),
        flutterScope: .workspace(workspace.path, mapping: String(repeating: "a", count: 64))))
    let history = try History(base: base)
    XCTAssertEqual(history.skipped, 1)
    XCTAssertEqual(history.builds, 0)
  }

  func testLegacyInvocationWithoutScopeKeepsUniqueProjectMatch() throws {
    let project = try Project(directory: root, environment: [:]).projectID
    try Store(base: base, build: "27A").record(
      Record(
        date: window.upperBound, build: "27A", seconds: 12, status: 0,
        metrics: Metrics(), projectID: project, tool: .flutter, invocationID: UUID(),
        activityIDs: []))
    try log(settings + "40\"note: 1 hit / 2 cacheable tasks")
    let result = try History(base: base, derivedData: derived)
    XCTAssertEqual(result.builds, 1)
    XCTAssertEqual(result.total, 2)
  }

  func testScopedLogCannotBeAssignedToLegacyFlutterApp() throws {
    let project = try Project(directory: root, environment: [:]).projectID
    let store = Store(base: base, build: "27A")
    for (offset, id) in [(0.0, UUID()), (20.0, nil)] {
      try store.record(
        Record(
          date: window.upperBound.addingTimeInterval(offset), build: "27A", seconds: 12, status: 0,
          metrics: Metrics(), projectID: project, tool: .flutter, invocationID: id, activityIDs: [])
      )
      try log(
        settings + "40\"note: 1 hit / 2 cacheable tasks", end: 100 + offset, start: 90 + offset)
    }
    try setWorkspace(workspace)
    let result = try History(base: base, derivedData: derived)
    XCTAssertTrue(
      result.records.filter { $0.tool == .flutter }.allSatisfy { $0.metrics.total == 0 })
    XCTAssertEqual(result.total, 4)
  }

  func testStreamSummaryIsNotRecountedWhenWorkspaceInfoIsMissing() throws {
    // The caller explicitly mapped a different root than the project used for filtering.
    let project = try Project(directory: base, environment: [:]).projectID
    try Store(base: base, build: "27A").record(
      Record(
        date: window.upperBound, build: "27A", seconds: 12, status: 0,
        metrics: Metrics(hits: 1, total: 2), projectID: project, tool: .flutter,
        invocationID: UUID(),
        flutterScope: try scope(for: workspace)))
    try log(settings + "40\"note: 1 hit / 2 cacheable tasks")
    let result = try History(base: base, derivedData: derived)
    XCTAssertEqual(result.builds, 1)
    XCTAssertEqual(result.total, 2)
  }

  func testExplicitMappingOverridesProjectForAttributionOnly() throws {
    let other = try Project(directory: base, environment: [:]).projectID
    try Store(base: base, build: "27A").record(
      Record(
        date: window.upperBound, build: "27A", seconds: 12, status: 0,
        metrics: Metrics(), projectID: other, tool: .flutter, invocationID: UUID(), activityIDs: [],
        flutterScope: try scope(for: workspace)))
    try log(settings + "40\"note: 1 hit / 2 cacheable tasks")
    try setWorkspace(workspace)
    let result = try History(base: base, projectID: other, derivedData: derived)
    XCTAssertEqual(result.builds, 1)
    XCTAssertEqual(result.total, 2)
  }

  func testSharedLogPreventsInferringASecondLog() throws {
    let project = try Project(directory: root, environment: [:]).projectID
    let store = Store(base: base, build: "27A")
    try store.record(
      Record(
        date: window.upperBound, build: "27A", seconds: 12, status: 0,
        metrics: Metrics(), projectID: project, tool: .flutter, invocationID: UUID(),
        activityIDs: [], flutterScope: try scope(for: workspace)))
    try store.record(
      Record(
        date: window.lowerBound.addingTimeInterval(5), build: "27A",
        seconds: 5, status: 0, metrics: Metrics(), projectID: project, tool: .xcodebuild))
    try log(settings + "40\"note: 1 hit / 2 cacheable tasks", end: 94, start: 91)
    try log(settings + "40\"note: 1 hit / 3 cacheable tasks", end: 101, start: 96)
    try setWorkspace(workspace)
    let result = try History(base: base, derivedData: derived)
    XCTAssertEqual(result.records.first { $0.tool == .flutter }?.metrics.total, 0)
    XCTAssertEqual(result.builds, 4)
    XCTAssertEqual(result.total, 5)
  }

  func testLateUntaggedLogMatchesOnlyOneAppInSharedRoot() throws {
    let project = try Project(directory: root, environment: [:]).projectID
    let store = Store(base: base, build: "27A")
    func command(_ url: URL, status: Int32) throws {
      try store.record(
        Record(
          date: window.upperBound, build: "27A", seconds: 12, status: status,
          metrics: Metrics(), projectID: project, tool: .flutter, invocationID: UUID(),
          activityIDs: [],
          flutterScope: try scope(for: url)))
    }
    try command(workspace, status: 0)
    try command(root.appendingPathComponent("other/ios/Runner.xcworkspace"), status: 17)
    try log(settings + "40\"note: 0 hits / 3 cacheable tasks")
    try setWorkspace(workspace)
    let result = try History(base: base, derivedData: derived)
    XCTAssertEqual(result.builds, 2)
    XCTAssertEqual(result.records.first { $0.status == 0 }?.metrics.total, 3)
    XCTAssertEqual(result.records.first { $0.status == 17 }?.metrics.total, 0)
    try command(workspace, status: 1)
    let ambiguous = try History(base: base)
    XCTAssertTrue(
      ambiguous.records.filter { $0.tool == .flutter }.allSatisfy { $0.metrics.total == 0 })
    XCTAssertEqual(ambiguous.total, 3)
  }

  func testQuietFlutterBuildOnlyCountsItsOwnSummaries() throws {
    let id = UUID()
    let marker = invocationSetting(id)
    let note = "40\"note: 2 hits / 3 cacheable tasks (67%)"
    func metrics() -> Metrics {
      ActivityLog.metrics(
        in: derived,
        during: Date(
          timeIntervalSinceReferenceDate: 90)...Date(timeIntervalSinceReferenceDate: 100),
        cache: cache, invocationID: id
      ).metrics
    }
    try log(settings + note)
    try log(settings + invocationSetting(UUID()) + note)
    try log(settings + "export XCAS_INVOCATION_ID=\(UUID())\r" + note)
    try log(settings + marker + note, start: 89)
    try log(settings + marker + note, end: 101)
    try log(settings.replacingOccurrences(of: "27A", with: "27B") + marker + note)
    try log(settings + marker + "40\"note: 0 hits / 0 cacheable tasks")
    XCTAssertNil(metrics().hitRate)
    try log(settings + marker + "40\"note: 0 hits / 1 cacheable task (0%)")
    XCTAssertEqual(metrics().hitRate, 0)
    try log(settings + marker + note)
    let combined = metrics()
    XCTAssertEqual(combined.hits, 2)
    XCTAssertEqual(combined.total, 4)
  }

  func testLateActivitySupplementsAnAlreadyObservedFlutterBuild() throws {
    let id = UUID()
    let marker = invocationSetting(id)
    try log(settings + marker + "40\"note: 1 hit / 2 cacheable tasks")
    let end = Date(timeIntervalSinceReferenceDate: 102)
    try setWorkspace(workspace)
    let initial = ActivityLog.metrics(
      in: derived, during: end.addingTimeInterval(-12)...end, cache: cache, invocationID: id)
    XCTAssertEqual(initial.ids.count, 1)
    // A concurrent stats query may have imported this log before the command was recorded.
    XCTAssertEqual(try History(base: base, derivedData: derived).total, 2)
    let project = try Project(directory: root, environment: [:]).projectID
    try Store(base: base, build: "27A").record(
      Record(
        date: end, build: "27A", seconds: 12, status: 0, metrics: initial.metrics,
        projectID: project,
        tool: .flutter, invocationID: id, activityIDs: initial.ids,
        flutterScope: try scope(for: workspace)))
    try log(settings + marker + "40\"note: 2 hits / 3 cacheable tasks", end: 101)
    let history = try History(base: base, derivedData: derived)
    XCTAssertEqual(history.builds, 1)
    XCTAssertEqual(history.hits, 3)
    XCTAssertEqual(history.total, 5)
    try log(settings + "40\"note: 1 hit / 2 cacheable tasks", end: 102)
    let mixed = try History(base: base, derivedData: derived)
    XCTAssertEqual(mixed.builds, 1)
    XCTAssertEqual(mixed.hits, 4)
    XCTAssertEqual(mixed.total, 7)
    XCTAssertEqual(try History(base: base).total, 7)
  }

  func testConcurrentFlutterBuildsMatchByInvocation() throws {
    let store = Store(base: base, build: "27A")
    let project = try Project(directory: root, environment: [:]).projectID
    for metrics in [Metrics(), Metrics(hits: 2, total: 3)] {
      let id = UUID()
      try store.record(
        Record(
          date: Date(timeIntervalSinceReferenceDate: 101), build: "27A", seconds: 12,
          status: 0, metrics: metrics, projectID: project, tool: .flutter, invocationID: id))
      try log(
        settings + " export XCAS_INVOCATION_ID\\=\(id)\r40\"note: 2 hits / 3 cacheable tasks (67%)")
    }
    for _ in 0..<2 {
      let result = try History(base: base, derivedData: derived)
      XCTAssertEqual(result.builds, 2)
      XCTAssertEqual(result.observed, 2)
      XCTAssertEqual(result.hits, 4)
      XCTAssertEqual(result.total, 6)
    }
  }

  func testMergePreservesWrapper() throws {
    let id = try Project(directory: root, environment: [:]).projectID
    let store = Store(base: base, build: "27A")
    for (end, metrics) in [(101.0, Metrics()), (105.0, Metrics(hits: 1, total: 4))] {
      try store.record(
        Record(
          date: Date(timeIntervalSinceReferenceDate: end), build: "27A",
          seconds: 12, status: 17, metrics: metrics, projectID: id, tool: .flutter))
    }
    try log(settings + "40\"note: 2 hits / 3 cacheable tasks (67%)")
    try log(settings + "40\"note: 3 hits / 3 cacheable tasks (100%)", end: 101)
    try log(settings + "40\"note: 1 hit / 1 cacheable task (100%)", end: 104, start: 102)
    let result = try History(base: base, derivedData: derived)
    XCTAssertEqual(result.builds, 2)
    XCTAssertEqual(result.total, 10)
    XCTAssertEqual(result.hits, 6)
    XCTAssertEqual(result.records.last?.status, 17)
    XCTAssertEqual(result.records.last?.seconds, 12)
    XCTAssertEqual(result.records.last?.tool, .flutter)
  }
}
