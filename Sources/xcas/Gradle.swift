import Foundation
import XcasCore

extension Invocation {
  func gradleEnvironment() throws -> Environment {
    let args = command.dropFirst().prefix { $0 != "--" }
    guard !args.contains(where: { ["--no-build-cache", "--offline", "-h", "--help", "--version"].contains($0) })
    else { return environment }
    var directory = cwd
    var home = environment["GRADLE_USER_HOME"]
    if tool == .flutter {
      let android = cwd.appendingPathComponent("android", isDirectory: true)
      let module = cwd.appendingPathComponent(".android", isDirectory: true)
      if files.fileExists(atPath: android.path) {
        directory = android
      } else if files.fileExists(atPath: module.path) {
        directory = module
      } else if flutterAction.dropFirst().first != "aar" {
        return environment
      }
    } else {
      guard !args.contains("-v") else { return environment }
      var iterator = args.makeIterator()
      while let flag = iterator.next() {
        let parts = flag.split(separator: "=", maxSplits: 1)
        switch parts.first {
        case "--project-dir", "-p":
          if let path = parts.count == 2 ? String(parts[1]) : iterator.next() {
            directory = URL(fileURLWithPath: path, isDirectory: true, relativeTo: cwd)
          }
        case "--gradle-user-home", "-g":
          home = parts.count == 2 ? String(parts[1]) : iterator.next()
        default: break
        }
      }
    }
    guard let remote = try Project(directory: directory).remote else { return environment }
    let base = home.map { URL(fileURLWithPath: $0, isDirectory: true, relativeTo: cwd) }
      ?? files.homeDirectoryForCurrentUser.appendingPathComponent(".gradle")
    try installGradleScript(in: base.appendingPathComponent("init.d"))
    var env = remote.clientEnvironment()
    env["XCAS_GRADLE_ACTIVE"] = "1"
    return env
  }
}

// Flutter starts Gradle itself. Keep the shared init script inert outside xcas exec.
func installGradleScript(in directory: URL) throws {
  let script = try String(contentsOf: helper("xcas.init.gradle"), encoding: .utf8)
  let file = directory.appendingPathComponent("xcas-managed.init.gradle")
  let data = Data(generatedConfig(script).utf8)
  try files.createDirectory(at: directory, withIntermediateDirectories: true)
  if files.fileExists(atPath: file.path) {
    let old = try Data(contentsOf: file)
    if old == data { return }
    guard isGeneratedConfig(String(decoding: old, as: UTF8.self)) else {
      throw Failure("Modified Gradle script: \(file.path)", "Gradle 脚本已被修改：\(file.path)")
    }
  }
  try data.write(to: file, options: .atomic)
}
