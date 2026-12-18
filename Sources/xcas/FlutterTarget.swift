import Foundation
import XcasCore

enum FlutterTarget: Equatable {
  case apple, other, unknown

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
    case "android", "chrome", "edge", "web-server", "web", "linux", "windows": return .other
    case "all": return .unknown
    default:
      // A physical Android serial can look just like an Apple device identifier.
      let connected = androidDevices()?.split(whereSeparator: \.isNewline).contains { line in
        let fields = line.split(whereSeparator: \.isWhitespace)
        return fields.count >= 2 && fields[0] == id && fields[1] == "device"
      }
      return connected == true ? .other : .unknown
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
func probe(_ command: [String], timeout: TimeInterval, discardOutput: Bool = false) throws -> String
{
  let task = Process()
  task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
  task.arguments = command
  task.standardInput = FileHandle.nullDevice
  task.standardError = FileHandle.nullDevice
  let output = Pipe()
  task.standardOutput = discardOutput ? FileHandle.nullDevice : output
  let done = DispatchSemaphore(value: 0)
  task.terminationHandler = { _ in done.signal() }
  try task.run()
  guard done.wait(timeout: .now() + timeout) == .success else {
    if task.isRunning {
      let pid = task.processIdentifier
      // Flutter and FVM may have started another process to run Pub.
      kill(getpgid(pid) == pid ? -pid : pid, SIGKILL)
    }
    throw Failure.probeTimeout
  }
  guard task.terminationStatus == 0 else { throw Failure.probeFailed(command[0]) }
  if discardOutput { return "" }
  let handle = output.fileHandleForReading
  // A daemon started by a probe may retain a copy of the output descriptor.
  guard fcntl(handle.fileDescriptor, F_SETFL, O_NONBLOCK) == 0 else {
    throw Failure.probeOutput
  }
  return String(decoding: try handle.read(upToCount: 65536) ?? Data(), as: UTF8.self)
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

  enum Route { case passthrough, flutterRun, build }

  var route: Route {
    if tool == .other { return .passthrough }
    let flags = action.prefix { $0 != "--" }
    if flags.contains(where: { ["-h", "--help", "-help", "--version"].contains($0) }) {
      return .passthrough
    }
    if native { return flags.contains("-version") ? .passthrough : .build }
    let args = flutterAction
    switch args.first {
    case "run":
      let target = FlutterTarget.resolve(action, androidDevices: FlutterTarget.adbDevices)
      return target == .other ? .passthrough : .flutterRun
    case "build":
      return ["ios", "ipa", "xcarchive", "ios-framework", "macos", "macos-framework"].contains(
        args.dropFirst().first ?? "") ? .build : .passthrough
    default:
      return .passthrough
    }
  }
}

func launchFlutter(_ invocation: Invocation, options: Options) throws -> Never {
  var prepared = false
  do {
    let project = try options.project()
    if !project.enabled {
      prepared = true
      try replaceProcess(invocation.command, env: environment)
    }
    let tool = try Toolchain(probe(["/usr/bin/xcodebuild", "-version"], timeout: 3))
    let store = Store(base: try Store.location(), toolchain: tool)
    let settings = try project.settings(for: tool, cache: store.cache)
    let (args, child) = invocation.configured(settings, env: environment)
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
    try replaceProcess(invocation.command, env: environment)
  }
}
