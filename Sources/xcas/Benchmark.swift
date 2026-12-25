import Foundation
import XcasCore

func validateBenchmark(_ invocation: Invocation, env: Environment) throws {
  guard invocation.tool != .other else { throw Failure.benchmarkTool }
  func overridesBuild(_ assignment: String) -> Bool {
    // Xcode accepts conditional keys such as OBJROOT[sdk=iphoneos*].
    let key = assignment.trimmingCharacters(in: .whitespaces).prefix {
      $0.isLetter || $0.isNumber || $0 == "_"
    }
    return key.hasPrefix("COMPILATION_CACHE_") || key.hasSuffix("_DIR") || key.hasSuffix("_ROOT")
      || key.hasSuffix("_PATH")
      || [
        "OBJROOT", "SYMROOT", "DSTROOT", "CACHE_ROOT",
        "CLANG_ENABLE_COMPILE_CACHE", "SWIFT_ENABLE_COMPILE_CACHE",
      ].contains(String(key))
  }
  guard env["XCODE_XCCONFIG_FILE"] == nil else {
    throw Failure.benchmarkEnvironment
  }
  let action = invocation.action
  guard
    !action.contains(where: {
      ["--help", "-h", "-help", "--version", "-version", "--dry-run"].contains($0)
    })
  else {
    throw Failure.benchmarkQuery
  }
  if invocation.native {
    guard action.contains("build"),
      !action.contains(where: {
        [
          "clean", "archive", "install", "-exportArchive", "-derivedDataPath", "test",
          "build-for-testing", "test-without-building", "installhdrs", "installsrc", "analyze",
          "-exportNotarizedApp", "-showBuildSettings", "-showdestinations", "-list", "-dry-run",
          "-xcconfig",
          "-resolvePackageDependencies", "-showsdks", "-showBuildSettingsForIndex",
        ].contains($0)
          || ($0.contains("=") && overridesBuild($0))
      })
    else { throw Failure.benchmarkXcode }
  } else {
    let prefix = "FLUTTER_XCODE_"
    guard action.starts(with: ["build", "ios"]), !action.contains("--config-only"),
      !env.keys.contains(where: {
        $0.hasPrefix(prefix) && overridesBuild(String($0.dropFirst(prefix.count)))
      })
    else {
      throw Failure.benchmarkFlutter
    }
  }
}

private enum Phase: String, CaseIterable {
  case baseline, cold, warm

  var title: String {
    switch self {
    case .baseline: return Language.current.text(rawValue, "无缓存")
    case .cold: return Language.current.text(rawValue, "冷缓存")
    case .warm: return Language.current.text(rawValue, "热缓存")
    }
  }
}

private struct BenchmarkReport: Encodable {
  let dryRun: Bool
  var runs: [String: Record] = [:]

  func output(to report: Report, phases: [Phase]) throws {
    if report.json { return try report.send(self) }
    let lines = phases.compactMap { phase in
      runs[phase.rawValue].map { "\(phase.title): \($0.summary)" }
    }
    log(lines.joined(separator: "\n"))
  }
}

func benchmark(
  _ invocation: Invocation, _ settings: Environment, _ store: Store, dry: Bool,
  report: Report, pubPreflight: Bool = true
) throws
  -> Int32
{
  try validateBenchmark(invocation, env: environment)
  invocation.checkPub(enabled: pubPreflight, dryRun: dry)
  let directory = files.temporaryDirectory.appendingPathComponent("xcas-\(UUID().uuidString)")
  let intermediates = directory.appendingPathComponent("DerivedData")
  let cache = directory.appendingPathComponent("CAS")
  var results = BenchmarkReport(dryRun: dry)
  if dry {
    if report.json {
      try report.send(results)
      return 0
    }
    print(
      Language.current.text(
        "baseline (CAS off), cold, warm; temporary intermediates and CAS in \(directory.path)",
        "依次执行无缓存、冷缓存和热缓存构建。临时构建文件和缓存目录：\(directory.path)"))
    return 0
  }
  try files.createDirectory(at: directory, withIntermediateDirectories: false)
  defer { try? files.removeItem(at: directory) }
  for phase in Phase.allCases {
    var options = settings
    options["COMPILATION_CACHE_ENABLE_CACHING"] = phase == .baseline ? "NO" : "YES"
    options["COMPILATION_CACHE_CAS_PATH"] = cache.path
    if !invocation.native {
      options["OBJROOT"] = intermediates.appendingPathComponent("Intermediates").path
      options["SYMROOT"] = intermediates.appendingPathComponent("Products").path
    }
    var env = Project.Remote.localEnvironment(environment)
    for key in options.keys { env.removeValue(forKey: "FLUTTER_XCODE_" + key) }
    var (args, child) = invocation.configured(options, env: env)
    if invocation.native { args += ["-derivedDataPath", intermediates.path] }
    log(Language.current.text("Benchmark ", "基准测试：") + phase.title)
    let result = try run(
      args, env: child, build: store.build, tool: invocation.tool,
      output: report.json ? .standardError : .standardOutput)
    results.runs[phase.rawValue] = result
    if result.status != 0 {
      try results.output(to: report, phases: [phase])
      return result.status
    }
    if files.fileExists(atPath: intermediates.path) { try files.removeItem(at: intermediates) }
  }
  try results.output(to: report, phases: Phase.allCases)
  return 0
}
