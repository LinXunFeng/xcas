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

// Every supervised build of this Runner holds a shared lock. A contender clears the
// owner's one-byte marker, so an earlier exit cannot hide an overlap.
final class FlutterObservation {
  private let fd: Int32
  private var owner = false
  let scope: String
  let mapping: String

  init(directory: URL, scope: String, mapping: String) {
    self.mapping = mapping
    self.scope = scope
    let path = directory.appendingPathComponent(".flutter-\(scope).lock").path
    fd = open(path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0o600)
    var info = stat()
    guard fd >= 0, fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
      info.st_nlink == 1, info.st_uid == geteuid(), info.st_size <= 1
    else { return }

    // Reserve before launch. Signaling overlap only shrinks the marker, even on a full disk.
    let first = flock(fd, LOCK_EX | LOCK_NB) == 0
    let reserved = first && ftruncate(fd, 1) == 0
    while flock(fd, LOCK_SH) != 0 {
      if errno != EINTR { return }
    }
    if !first, ftruncate(fd, 0) != 0 {
      // If the filesystem cannot signal the owner, wait until it can no longer claim our log.
      while flock(fd, LOCK_EX) != 0 {
        if errno != EINTR { return }
      }
      flock(fd, LOCK_SH)
    }
    owner = reserved
  }

  deinit {
    if fd >= 0 { close(fd) }
  }

  var uniqueScope: String? {
    var info = stat()
    guard owner, fstat(fd, &info) == 0, info.st_nlink == 1, info.st_size == 1 else { return nil }
    return scope
  }
}

extension Invocation {
  func observeRunner(directory: URL, env: Environment)
    -> FlutterObservation?
  {
    let workspace: URL
    func setting(_ key: String) -> String? {
      if !native { return env["FLUTTER_XCODE_" + key] }
      let prefix = key + "="
      return action.first { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
    }
    guard let cache = setting("COMPILATION_CACHE_CAS_PATH"),
      let projectID = ActivityLog.mappedProjectID(setting("CLANG_OTHER_PREFIX_MAPPINGS"))
    else { return nil }
    if native {
      guard
        let flag = action.firstIndex(of: "-workspace"),
        let path = action.dropFirst(flag + 1).first
      else { return nil }
      workspace = URL(fileURLWithPath: path, relativeTo: cwd)
      guard workspace.lastPathComponent == "Runner.xcworkspace" else { return nil }
    } else {
      guard let target = flutterAction.dropFirst().first else { return nil }
      let platform = target.hasPrefix("macos") ? "macos" : "ios"
      workspace = cwd.appendingPathComponent("\(platform)/Runner.xcworkspace")
    }
    let scope = ActivityLog.flutterScope(workspace: workspace, projectID: projectID, cache: cache)
    return FlutterObservation(directory: directory, scope: scope, mapping: projectID)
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
  let cache = env["FLUTTER_XCODE_COMPILATION_CACHE_CAS_PATH"]
  var observation: FlutterObservation?
  if projectID != nil, let base = try? Store.location(environment: env) {
    observation = try Invocation(args).observeRunner(
      directory: base.appendingPathComponent(build), env: env)
  }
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
  // A stream summary already covers this build. Keep its scope to suppress duplicate imports
  // even if a concurrent command made inference unsafe.
  var scope: FlutterScope? = tool == .flutter ? .closed : nil
  if let observation {
    let digest = metrics.total == 0 ? observation.uniqueScope : observation.scope
    scope = digest.map { .workspace($0, mapping: observation.mapping) } ?? .closed
  }
  if metrics.total == 0, let invocationID, let cache {
    (metrics, activityIDs, scope) = ActivityLog.metrics(
      during: finished.addingTimeInterval(-seconds)...finished, cache: cache,
      invocationID: invocationID, flutterScope: scope)
  }
  return Record(
    date: finished, build: build, seconds: seconds,
    status: process.terminationStatus + (process.terminationReason == .exit ? 0 : 128),
    metrics: metrics, projectID: projectID,
    tool: tool, invocationID: invocationID, activityIDs: activityIDs, flutterScope: scope)
}

// Preserve the terminal and signal behavior when forwarding commands.
func replaceProcess(_ originalCommand: [String], env: Environment) throws -> Never {
  for key in environment.keys where env[key] == nil {
    guard unsetenv(key) == 0 else { throw Failure.setVariable(key) }
  }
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
