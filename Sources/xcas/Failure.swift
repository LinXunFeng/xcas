import Foundation
import XcasCore

extension Failure {
  static let benchmarkTool = Failure(
    "Benchmark requires xcodebuild or Flutter", "基准测试需要 xcodebuild 或 Flutter")
  static let benchmarkEnvironment = Failure(
    "Unset XCODE_XCCONFIG_FILE before benchmarking", "请在基准测试前取消设置 XCODE_XCCONFIG_FILE")
  static let benchmarkQuery = Failure(
    "A benchmark requires a build, not a query", "基准测试需要构建命令，无法使用查询命令")
  static let benchmarkXcode = Failure(
    "Use an explicit xcodebuild ... build without cache or output overrides",
    "请使用 xcodebuild ... build，不要覆盖缓存或输出设置")
  static let benchmarkFlutter = Failure(
    "Use flutter build ios without cache or output overrides in a fresh shell",
    "请在新的 Shell 中执行 flutter build ios，不要覆盖缓存或输出设置")
  static func setVariable(_ key: String) -> Failure {
    Failure("Cannot set \(key)", "无法设置 \(key)")
  }
  static let allocateExecutable = Failure("Cannot allocate executable name", "无法为可执行文件名分配内存")
  static func chineseReason(_ code: Int32) -> String {
    switch code {
    case ENOENT: return "找不到文件或目录"
    case EACCES, EPERM: return "权限不足"
    case ENOEXEC: return "可执行文件格式错误"
    case ENOTDIR: return "路径中包含非目录项"
    case EWOULDBLOCK: return "资源暂时不可用"
    default: return "系统错误 \(code)"
    }
  }
  static func unknownCommand(_ first: String) -> Failure {
    Failure(
      "Unknown command \(first). Use xcas exec -- COMMAND ...",
      "未知命令 \(first)。请使用 xcas exec -- COMMAND ...")
  }
  static let invalidLimit = Failure("Expected --limit N", "请使用 --limit N，N 必须为非负整数")
  static let invalidBuild = Failure("Expected --build ID", "请使用 --build ID 指定 Xcode 构建标识")
  static let missingRoot = Failure("Missing --root directory", "请在 --root 后指定目录")
  static func unknownOption(_ first: String) -> Failure {
    Failure("Unknown option \(first)", "未知选项 \(first)")
  }
  static let execUsage = Failure(
    "Expected xcas exec [OPTIONS] -- COMMAND ...", "用法：xcas exec [选项] -- 命令 ...")
  static let unexpectedArguments = Failure("Unexpected arguments", "存在多余参数")
  static let xcconfigPath = Failure("Path cannot be represented in xcconfig", "无法在 xcconfig 中表示该路径")
  static let modifiedConfig = Failure(
    "Refusing to remove modified or foreign configuration", "配置已修改或非 xcas 生成，已取消删除")
  static let missingCacheAction = Failure(
    "Expected cache size, clean or prune", "请指定 cache size、cache clean 或 cache prune")
  static let invalidCacheAction = Failure("Invalid cache action", "缓存操作无效")
  static let disabled = Failure("Caching disabled by project", "项目已禁用缓存")
  static let missingExecutable = Failure("Expected an executable name or path", "请指定可执行文件名或路径")
  static let flutterUsage = Failure(
    "Expected xcas flutter init [--vscode | --android-studio] or rollback",
    "用法：xcas flutter init [--vscode | --android-studio] 或 xcas flutter rollback")
  static let missingManifest = Failure(
    "Run xcas flutter init in the Flutter app directory containing pubspec.yaml",
    "请在包含 pubspec.yaml 的 Flutter 应用目录中执行 xcas flutter init")
  static func fileType(_ url: URL) -> Failure {
    Failure("Unexpected file type at \(url.path)", "文件类型不符合预期：\(url.path)")
  }
  static func existingLaunch(_ path: String) -> Failure {
    Failure("Flutter (xcas) already exists in \(path)", "\(path) 中已存在 Flutter (xcas)")
  }
  static let userStudioConfig = Failure(
    "Existing .run/Flutter_xcas.run.xml belongs to the user", "现有的 .run/Flutter_xcas.run.xml 属于用户")
  static let modifiedStudioConfig = Failure(
    "Refusing to overwrite modified .run/Flutter_xcas.run.xml",
    ".run/Flutter_xcas.run.xml 已修改，已取消覆盖")
  static func controlCharacter(_ key: String) -> Failure {
    Failure("Unsupported control character in \(key)", "\(key) 中含有不支持的控制字符")
  }
  static let invalidMarkers = Failure(
    "Invalid xcas markers in .vscode/launch.json", ".vscode/launch.json 中的 xcas 标记无效")
  static let modifiedLaunch = Failure(
    "Refusing to overwrite modified Flutter (xcas) launch settings", "Flutter (xcas) 启动配置已修改，已取消覆盖")
  static let modifiedMarkers = Failure(
    "Modified xcas markers in .vscode/launch.json", ".vscode/launch.json 中的 xcas 标记已修改")
  static let unsafeLaunch = Failure(
    "Cannot safely edit .vscode/launch.json", "无法安全编辑 .vscode/launch.json")
  static let userLaunch = Failure(
    "A user launch configuration named Flutter (xcas) already exists",
    "用户已创建名为 Flutter (xcas) 的启动配置")
  static let missingBinary = Failure("Cannot locate xcas", "找不到 xcas 可执行文件")
  static let missingConfigurations = Failure(
    "Cannot locate configurations in .vscode/launch.json",
    "在 .vscode/launch.json 中找不到 configurations")
  static let probeTimeout = Failure("Probe timed out", "探测超时")
  static func probeFailed(_ executable: String) -> Failure {
    Failure("\(executable) probe failed", "\(executable) 探测失败")
  }
  static let probeOutput = Failure("Cannot read probe output", "无法读取探测结果")
}
