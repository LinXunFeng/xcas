import Foundation
import XcasCore

enum FlutterTarget: Equatable {
  case apple, android, other, unknown

  static func resolve(_ arguments: [String], androidDevices: () -> String?) -> FlutterTarget {
    var id: String?
    var args = arguments.makeIterator()
    while let arg = args.next(), arg != "--" {
      if arg == "-d" || arg == "--device-id" {
        id = args.next()
      } else if arg.hasPrefix("--device-id=") || arg.hasPrefix("-d=") {
        id = String(arg.drop(while: { $0 != "=" }).dropFirst())
      } else if arg.hasPrefix("-d"), arg.count > 2 {
        id = String(arg.dropFirst(2))
      }
    }
    guard let id, !id.isEmpty else { return .unknown }
    switch id.lowercased() {
    case "macos", "ios": return .apple
    case "android": return .android
    case "chrome", "edge", "web-server", "web", "linux", "windows": return .other
    case "all": return .unknown
    default:
      // A physical Android serial can look just like an Apple device identifier.
      let connected = androidDevices()?.split(whereSeparator: \.isNewline).contains { line in
        let fields = line.split(whereSeparator: \.isWhitespace)
        return fields.count >= 2 && fields[0] == id && fields[1] == "device"
      }
      return connected == true ? .android : .unknown
    }
  }

  static func adbDevices() -> String? {
    let roots: [String?] = [
      environment["ANDROID_HOME"], environment["ANDROID_SDK_ROOT"],
      files.homeDirectoryForCurrentUser.appendingPathComponent("Library/Android/sdk").path,
    ]
    let adb =
      roots.compactMap { $0 }.filter { !$0.isEmpty }
      .map { $0 + "/platform-tools/adb" }.first(where: files.isExecutableFile) ?? "adb"
    return try? probe([adb, "devices"], timeout: 0.6)
  }
}

// Probes must not consume Flutter's machine input, print to the debug protocol or stall F5.
func probe(_ command: [String], timeout: TimeInterval) throws -> String {
  guard let (task, output) = try runProbe(command, timeout: timeout, stderr: false) else {
    throw Failure.probeTimeout
  }
  guard task.terminationStatus == 0 else { throw Failure.probeFailed(command[0]) }
  return output
}

func runProbe(_ command: [String], timeout: TimeInterval, stderr: Bool) throws -> (Process, String)?
{
  let task = Process()
  task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
  task.arguments = command
  task.environment = Project.Remote.localEnvironment(environment)
  task.standardInput = FileHandle.nullDevice
  let output = Pipe()
  task.standardError = stderr ? output : FileHandle.nullDevice
  task.standardOutput = stderr ? FileHandle.nullDevice : output
  let fd = output.fileHandleForReading.fileDescriptor
  guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { throw Failure.probeOutput }
  let done = DispatchSemaphore(value: 0)
  task.terminationHandler = { _ in done.signal() }
  try task.run()
  let deadline = DispatchTime.now() + timeout
  // Drain noisy probes without waiting for EOF from a daemon inheriting the pipe.
  let outputLimit = 65536
  var data = Data()
  var tail = Data()
  var buffer = [UInt8](repeating: 0, count: 16384)
  func drain() -> Int {
    let count = read(fd, &buffer, buffer.count)
    guard count > 0 else { return 0 }
    let kept = min(count, outputLimit - data.count)
    data.append(contentsOf: buffer.prefix(kept))
    if stderr && kept < count {
      tail.append(contentsOf: buffer[kept..<count])
      if tail.count > outputLimit { tail.removeFirst(tail.count - outputLimit) }
    }
    return count
  }
  while DispatchTime.now() < deadline && task.isRunning {
    if drain() == 0, done.wait(timeout: min(deadline, .now() + .milliseconds(10))) == .success {
      break
    }
  }
  if task.isRunning {
    let pid = task.processIdentifier
    // Flutter and FVM may have started another process to run Pub.
    kill(getpgid(pid) == pid ? -pid : pid, SIGKILL)
    return nil
  }
  var remaining = outputLimit
  while remaining > 0 {
    let count = drain()
    if count == 0 { break }
    remaining -= count
  }
  data.append(tail)
  return (task, String(decoding: data, as: UTF8.self))
}

extension Invocation {
  // Dart Code puts run first. CLI users can supply global flags before the verb.
  var flutterAction: ArraySlice<String> {
    var args = action[...]
    while let arg = args.first, arg.hasPrefix("-"), arg != "--" {
      args = args.dropFirst(arg == "-d" || arg == "--device-id" ? 2 : 1)
    }
    return args
  }

  enum Route { case passthrough, gradle, flutterRun, build }

  var route: Route {
    if tool == .other {
      return ["gradle", "gradlew"].contains((command[0] as NSString).lastPathComponent) ? .gradle : .passthrough
    }
    let flags = action.prefix { $0 != "--" }
    if flags.contains(where: { ["-h", "--help", "-help", "--version"].contains($0) }) {
      return .passthrough
    }
    if native { return flags.contains("-version") ? .passthrough : .build }
    let args = flutterAction
    switch args.first {
    case "run":
      let target = FlutterTarget.resolve(action, androidDevices: FlutterTarget.adbDevices)
      if target == .android { return .gradle }
      return target == .other ? .passthrough : .flutterRun
    case "build":
      if ["apk", "appbundle", "aar"].contains(args.dropFirst().first ?? "") { return .gradle }
      return ["ios", "ipa", "xcarchive", "ios-framework", "macos", "macos-framework"].contains(
        args.dropFirst().first ?? "") ? .build : .passthrough
    default:
      return .passthrough
    }
  }
}

func launchFlutter(_ invocation: Invocation, options: Options) throws -> Never {
  // Unknown device IDs may still select Android. Only explicit Apple runs
  // can drop Gradle credentials without probing ADB again.
  let apple = FlutterTarget.resolve(invocation.action, androidDevices: { nil }) == .apple
  let launchEnv = apple ? Project.Remote.localEnvironment(environment) : environment
  var prepared = false
  do {
    let project = try options.project()
    if !project.enabled {
      prepared = true
      try replaceProcess(invocation.command, env: launchEnv)
    }
    let tool = try Toolchain(probe(["/usr/bin/xcodebuild", "-version"], timeout: 3))
    let store = Store(base: try Store.location(), toolchain: tool)
    let settings = try project.settings(for: tool, cache: store.cache)
    let (args, child) = invocation.configured(settings, env: launchEnv)
    return try store.withLock(exclusive: false, inherit: true) {
      try store.prepare()
      invocation.checkPub(enabled: project.pubPreflight, dryRun: false)
      prepared = true
      try replaceProcess(args, env: child)
    }
  } catch  where !prepared {
    if options.diagnostics {
      log(
        Language.current.text("Launching Flutter without cache: ", "不使用缓存启动 Flutter：")
          + Language.current.message(error))
    }
    try replaceProcess(invocation.command, env: launchEnv)
  }
}
