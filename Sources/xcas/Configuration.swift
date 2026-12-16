import Foundation
import XcasCore

let environment = ProcessInfo.processInfo.environment
let cwd = URL(fileURLWithPath: files.currentDirectoryPath, isDirectory: true)
  .resolvingSymlinksInPath()

func shellQuote(_ value: String) -> String {
  "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

func flutterExports(_ settings: Environment, env: Environment) -> Environment {
  var exports = Environment()
  for (key, value) in settings {
    let variable = "FLUTTER_XCODE_" + key
    if env[variable] == nil { exports[variable] = value }
  }
  return exports
}

struct Invocation {
  let command: [String]
  let tool: BuildTool
  var native: Bool { tool == .xcodebuild }
  let action: [String]

  init(_ args: [String]) throws {
    guard let executable = args.first, !executable.isEmpty, !executable.hasPrefix("-") else {
      throw Failure("Expected an executable name or path")
    }
    command = args
    switch (executable as NSString).lastPathComponent {
    case "xcodebuild":
      tool = .xcodebuild
      action = Array(args.dropFirst())
    case "flutter":
      tool = .flutter
      action = Array(args.dropFirst())
    case "fvm" where args.dropFirst().first == "flutter":
      tool = .flutter
      action = Array(args.dropFirst(2))
    case "fvm" where args.count >= 4 && args[1] == "spawn":
      tool = .flutter
      action = Array(args.dropFirst(3))
    default:
      tool = .other
      action = []
    }
  }

  func configured(_ settings: Environment, env: Environment) -> ([String], Environment) {
    if tool == .other { return (command, env) }
    if tool == .flutter {
      return (command, env.merging(flutterExports(settings, env: env)) { existing, _ in existing })
    }
    var args = command
    for key in settings.keys.sorted() where !action.contains(where: { $0.hasPrefix(key + "=") }) {
      args.append("\(key)=\(settings[key]!)")
    }
    return (args, env)
  }
}
