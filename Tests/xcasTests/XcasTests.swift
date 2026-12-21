import XCTest
import XcasCore

@testable import xcas

final class XcasTests: XCTestCase {
  let dir = files.temporaryDirectory.appendingPathComponent(
    "xcas tests '\(UUID().uuidString)", isDirectory: true
  ).resolvingSymlinksInPath()
  override func setUpWithError() throws {
    try files.createDirectory(at: dir, withIntermediateDirectories: true)
  }
  override func tearDownWithError() throws { try files.removeItem(at: dir) }

  func settings(_ major: Int) throws -> Environment {
    let toolchain = try Toolchain("Xcode \(major).1\nBuild version 27A9275\n")
    return try buildSettings(
      toolchain: toolchain, root: dir, cache: dir, ci: false, diagnostics: true)
  }

  func testLanguageSelection() {
    XCTAssertEqual(Language(override: "en", preferred: "zh-Hans-CN"), .english)
    XCTAssertEqual(Language(override: "zh", preferred: "en-US"), .chinese)
    XCTAssertEqual(Language(override: nil, preferred: "zh-Hant-TW"), .chinese)
    XCTAssertEqual(Language(override: "invalid", preferred: "zh_CN"), .chinese)
    XCTAssertEqual(Language(override: nil, preferred: "fr-FR"), .english)
    XCTAssertEqual(Language(override: nil, preferred: nil), .english)
  }

  func testCommandHelp() throws {
    for command in [
      "exec", "benchmark", "doctor", "status", "config", "stats", "env", "init", "rollback",
      "cache", "cache clean", "cache size", "cache prune", "flutter", "flutter init",
      "flutter rollback", "update",
    ] {
      let args = command.components(separatedBy: " ")
      for flag in ["-h", "--help"] {
        let options = try Options(args + [flag])
        XCTAssertEqual(options.operation, .help)
        let english = help(for: options.helpTopic, language: .english)
        let chinese = help(for: options.helpTopic, language: .chinese)
        XCTAssertTrue(english.hasPrefix("Usage: xcas " + args[0]))
        XCTAssertTrue(chinese.hasPrefix("用法： xcas " + args[0]))
      }
    }
    XCTAssertThrowsError(try Options(["--version", "--help"]))
    XCTAssertThrowsError(try Options(["stats", "--help"], json: true))
    XCTAssertEqual(try Options(["exec", "--", "flutter", "-h"]).args, ["flutter", "-h"])
    XCTAssertEqual(try Options(["--help"], passthrough: "flutter").operation, .exec)
  }

  func testVersions() throws {
    XCTAssertThrowsError(try Toolchain("Xcode"))
    XCTAssertThrowsError(try settings(25))
    XCTAssertNil(try settings(26)["CLANG_ENABLE_PREFIX_MAPPING"])
    let values = try settings(27)
    XCTAssertEqual(values["SWIFT_ENABLE_PROJECT_PREFIX_MAPPING"], "YES")
    XCTAssertEqual(values["CLANG_OTHER_PREFIX_MAPPINGS"], values["SWIFT_OTHER_PREFIX_MAPPINGS"])
    XCTAssertTrue(values["SWIFT_OTHER_PREFIX_MAPPINGS"]!.contains("xcas\\ tests\\ \\'"))
    XCTAssertNil(values["INDEX_ENABLE_DATA_STORE"])
    XCTAssertEqual(values["COMPILATION_CACHE_CAS_PATH"], dir.path)
  }

  func testRootPrecedence() throws {
    let checkout = dir.appendingPathComponent("app", isDirectory: true)
    let child = checkout.appendingPathComponent("ios", isDirectory: true)
    try files.createDirectory(at: child, withIntermediateDirectories: true)
    try Data().write(to: checkout.appendingPathComponent(".git"))
    func root(_ explicit: String? = nil, _ workspace: String = "/not/inside") throws -> String {
      try mappingRoot(from: child, explicit: explicit, env: ["WORKSPACE": workspace]).path
    }
    XCTAssertEqual(try root(), checkout.path)
    try Data("name: foo\nworkspace:\n - app".utf8).write(
      to: dir.appendingPathComponent("pubspec.yaml"))
    XCTAssertEqual(try root(), dir.path)
    XCTAssertEqual(try root(nil, checkout.path), checkout.path)
    XCTAssertEqual(try root(".", checkout.path), child.path)
    XCTAssertThrowsError(try root("/"))
    XCTAssertThrowsError(try root("/unrelated"))
  }

  func testForwarding() throws {
    for input in flutterPrefixes {
      let args = input + ["build", "ios", "--dart-define=hello world"]
      let (command, env) = try Invocation(args).configured(
        ["A": "a", "B": "b"], env: ["FLUTTER_XCODE_A": "override"])
      XCTAssertEqual(command, args)
      XCTAssertEqual(env, ["FLUTTER_XCODE_A": "override", "FLUTTER_XCODE_B": "b"])
    }
    let (command, _) = try Invocation(["xcodebuild", "A=no"]).configured(
      ["A": "yes", "B": "b"], env: [:])
    XCTAssertEqual(command, ["xcodebuild", "A=no", "B=b"])
    XCTAssertEqual(try Invocation(["fvm", "use", "3"]).tool, .other)
    XCTAssertThrowsError(try validateBenchmark(Invocation(["sh", "build", "ios"]), env: [:]))
    XCTAssertEqual(shellQuote("a'b"), "'a'\\''b'")
  }

  func testMetrics() {
    var result = Metrics()
    for text in [
      "Cache hit", "note: replay cache hit", "note: 5 hits / 3 cacheable tasks (0%)",
      "note: 0 hits / 0 cacheable tasks",
    ] { result.read(text) }
    XCTAssertEqual(result.description(in: .english), "cache n/a")
    XCTAssertEqual(result.description(in: .chinese), "无缓存命中数据")
    result.read("  note: 2 hits / 4 cacheable tasks (50%)")
    result.read("note: 0 hits / 1 cacheable tasks (0%)")
    XCTAssertEqual(result.description(in: .english), "cache 2/5 (40.0%)")
    XCTAssertEqual(result.description(in: .chinese), "缓存命中 2/5 (40.0%)")
    result.read("note: 1 hit / 1 cacheable task (100%)")
    XCTAssertEqual(result.description(in: .english), "cache 3/6 (50.0%)")
  }

  func testLockAndCleanup() throws {
    var input = ["cache"]
    let report = Report(&input, passthrough: nil)
    let current = Store(base: dir, build: "27A")
    let old = Store(base: dir, build: "26B")
    try current.withLock(exclusive: false) {
      try current.prepare()
      try old.prepare()
      XCTAssertThrowsError(try cacheCommand(["prune", "--yes"], store: current, report: report))
    }
    try cacheCommand(["prune"], store: current, report: report)
    XCTAssertTrue(files.fileExists(atPath: old.cache.path))
    try cacheCommand(["prune", "--yes"], store: current, report: report)
    XCTAssertFalse(files.fileExists(atPath: old.cache.path))
    XCTAssertTrue(files.fileExists(atPath: current.cache.path))
    try files.createSymbolicLink(at: old.cache, withDestinationURL: current.cache)
    XCTAssertThrowsError(try old.prepare())
    try cacheCommand(["clean", "--build", "26B", "--yes"], store: current, report: report)
    XCTAssertTrue(files.fileExists(atPath: old.cache.path))
    try cacheCommand(["clean", "--yes"], store: current, report: report)
    XCTAssertFalse(files.fileExists(atPath: current.cache.path))
  }

  func testPassthroughPrecedence() throws {
    for args in [[], ["--help"], ["doctor"], ["exec", "--", "status", "--ci"]] {
      let options = try Options(args, passthrough: "react-native")
      XCTAssertEqual(options.operation, .exec)
      XCTAssertEqual(options.args, ["react-native"] + args)
      XCTAssertFalse(options.ci)
    }
    for args in [["flutter", "run"], ["exec", "flutter"], ["--ci", "flutter"]] {
      XCTAssertThrowsError(try Options(args))
    }
    let generic = try Invocation(["react-native", "run-ios"])
    let (command, env) = generic.configured(["A": "b"], env: [:])
    XCTAssertEqual(command, generic.command)
    XCTAssertTrue(env.isEmpty)
  }

  func testCLIAndBenchmarkGuards() throws {
    let options = try Options(["exec", "--ci", "--", "flutter", "build", "ios", "--ci"])
    XCTAssertTrue(options.ci)
    XCTAssertEqual(options.args, ["flutter", "build", "ios", "--ci"])
    XCTAssertThrowsError(try Options(["exec", "--root"]))
    var input = ["benchmark"]
    let report = Report(&input, passthrough: nil)
    for command in [
      ["xcodebuild", "clean", "build"], ["flutter", "build", "ipa"], ["fvm", "flutter", "run"],
    ] {
      XCTAssertThrowsError(
        try benchmark(
          Invocation(command), [:], Store(base: dir, build: "27A"), dry: true, report: report))
    }
  }

  func testRejectsBenchmarkOverridesAndQueries() throws {
    let flutter = try Invocation(["flutter", "build", "ios"])
    let native = try Invocation([
      "xcodebuild", "-scheme", "Hello", "-destination", "platform=macOS", "build",
    ])
    for call in [flutter, native] {
      XCTAssertNoThrow(try validateBenchmark(call, env: [:]))
      XCTAssertThrowsError(
        try validateBenchmark(call, env: ["XCODE_XCCONFIG_FILE": "user.xcconfig"]))
      XCTAssertThrowsError(try validateBenchmark(Invocation(call.command + ["-h"]), env: [:]))
    }
    for key in [
      "CONFIGURATION_TEMP_DIR", "BUILD_DIR", "OBJROOT", "OBJROOT[sdk=iphoneos*]", "SYMROOT",
      "COMPILATION_CACHE_CAS_PATH",
    ] {
      XCTAssertThrowsError(
        try validateBenchmark(Invocation(native.command + [key + "=/tmp"]), env: [:]))
      XCTAssertThrowsError(try validateBenchmark(flutter, env: ["FLUTTER_XCODE_" + key: "/tmp"]))
    }
  }
}
