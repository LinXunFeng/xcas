import Foundation
import XcasCore

func log(_ text: String) {
  FileHandle.standardError.write(Data(("xcas: " + text + "\n").utf8))
}

extension Metrics {
  func description(in language: Language) -> String {
    guard let hitRate else { return language.text("cache n/a", "无缓存命中数据") }
    return language.text("cache", "缓存命中") + " \(hits)/\(total) ("
      + String(format: "%.1f%%)", 100 * hitRate)
  }
}

extension Record {
  var summary: String {
    "\(date.ISO8601Format()) \(build) \(Language.current.text("exit", "退出码")) \(status) "
      + String(format: "%.2fs", seconds)
      + " \(metrics.description(in: .current))"
  }
}

private final class Stream {
  let pipe = Pipe()
  var metrics = Metrics()

  func forward(to output: FileHandle, group: DispatchGroup) {
    DispatchQueue.global().async(group: group) { [self] in
      var pending = Data()
      while true {
        let data = pipe.fileHandleForReading.availableData
        if data.isEmpty { break }
        output.write(data)
        pending.append(data)
        while let end = pending.firstIndex(of: 10) {
          let line = pending[..<end]
          if line.contains(58) { metrics.read(String(decoding: line, as: UTF8.self)) }
          pending.removeSubrange(...end)
        }
        if pending.count > 65536 { pending.removeAll() }
      }
      metrics.read(String(decoding: pending, as: UTF8.self))
    }
  }
}

func run(
  _ args: [String], env: Environment, build: String, tool: BuildTool,
  projectID: String? = nil,
  output: FileHandle = .standardOutput
) throws -> Record {
  let process = Process()
  process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
  process.arguments = args
  let invocationID = tool == .flutter ? UUID() : nil
  var child = env
  if let invocationID { child[ActivityLog.invocationKey] = invocationID.uuidString }
  process.environment = child
  let out = Stream()
  let err = Stream()
  process.standardOutput = out.pipe
  process.standardError = err.pipe
  let start = ProcessInfo.processInfo.systemUptime
  try process.run()
  let signals = [SIGINT, SIGTERM, SIGHUP].map { number in
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
    source.setEventHandler {
      if process.isRunning { kill(process.processIdentifier, number) }
    }
    source.resume()
    return source
  }
  defer {
    for source in signals {
      source.cancel()
      signal(Int32(source.handle), SIG_DFL)
    }
  }
  let group = DispatchGroup()
  out.forward(to: output, group: group)
  err.forward(to: .standardError, group: group)
  process.waitUntilExit()
  group.wait()
  let finished = Date()
  let seconds = ProcessInfo.processInfo.systemUptime - start
  var metrics = out.metrics
  metrics.add(err.metrics)
  var activityIDs: Set<UUID>?
  if metrics.total == 0, let invocationID,
    let cache = env["FLUTTER_XCODE_COMPILATION_CACHE_CAS_PATH"]
  {
    (metrics, activityIDs) = ActivityLog.metrics(
      during: finished.addingTimeInterval(-seconds)...finished, cache: cache,
      invocationID: invocationID)
  }
  return Record(
    date: finished, build: build, seconds: seconds,
    status: process.terminationStatus + (process.terminationReason == .exit ? 0 : 128),
    metrics: metrics, projectID: projectID,
    tool: tool, invocationID: invocationID, activityIDs: activityIDs)
}

// Preserve the terminal and signal behavior when forwarding commands.
func replaceProcess(_ originalCommand: [String], env: Environment) throws -> Never {
  for (key, value) in env where environment[key] != value {
    guard setenv(key, value, 1) == 0 else { throw Failure.setVariable(key) }
  }
  // The forwarded arguments are the original argv suffix. Re-encoding them would
  // replace non-UTF-8 bytes. Only IDE launches substitute the executable at argv[0].
  let offset = Int(CommandLine.argc) - originalCommand.count
  let argv = CommandLine.unsafeArgv.advanced(by: offset)
  if offset == 0 {
    guard let executable = strdup(originalCommand[0]) else {
      throw Failure.allocateExecutable
    }
    argv[0] = executable
  }
  execvp(argv[0]!, argv)
  let code = errno
  throw Failure(
    "Cannot run \(originalCommand[0]): \(String(cString: strerror(code)))",
    "无法运行 \(originalCommand[0])：\(Failure.chineseReason(code))")
}
