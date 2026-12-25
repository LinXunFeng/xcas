import Foundation
import Yams

// Keep the original description for library clients and JSON reports.
package struct Failure: Error, CustomStringConvertible {
  package let description: String
  package let chinese: String

  package init(_ english: String, _ chinese: String) {
    description = english
    self.chinese = chinese
  }

  package static let unrecognizedXcode = Failure(
    "Cannot identify Xcode. Select a full Xcode installation with DEVELOPER_DIR.",
    "无法识别 Xcode。请通过 DEVELOPER_DIR 选择完整的 Xcode 安装目录。")
  package static let xcodeVersion = Failure(
    "xcodebuild -version failed", "执行 xcodebuild -version 失败")
  package static let invalidRoot = Failure(
    "Mapping root must contain the working directory and cannot be /", "映射根目录必须包含当前工作目录，且不能为 /")
  package static let unsupportedXcode = Failure(
    "Compilation caching requires Xcode 26 or later", "编译缓存需要 Xcode 26 或更高版本")
  package static func unsupportedRoot(_ root: URL) -> Failure {
    Failure("Unsupported mapping root: \(root.path)", "不支持的映射根目录：\(root.path)")
  }
  package static let invalidFields = Failure("Invalid fields", "配置字段无效")
  package static let emptyRoot = Failure("Empty root", "root 不能为空")
  package static func invalidProject(_ file: URL, _ error: Error) -> Failure {
    let reason: Failure
    // Never render parser descriptions. They can contain the source line and secrets.
    switch error {
    case let failure as Failure:
      reason = failure
    case DecodingError.typeMismatch(_, let context):
      let key = context.codingPath.map(\.stringValue).joined(separator: ".")
      reason = Failure("Invalid type for \(key)", "字段 \(key) 的类型不正确")
    case YamlError.duplicatedKeysInMapping(_, let context):
      reason = Failure("Duplicate YAML key at \(context.mark)", "YAML 键重复，位置 \(context.mark)")
    case YamlError.parser(_, _, let mark, _), YamlError.scanner(_, _, let mark, _),
      YamlError.composer(_, _, let mark, _):
      reason = Failure("Invalid YAML at \(mark)", "YAML 格式无效，位置 \(mark)")
    default:
      let format = file.pathExtension.uppercased()
      reason = Failure("Invalid \(format)", "\(format) 格式无效")
    }
    return Failure(
      "Invalid project configuration at \(file.path): \(reason.description)",
      "项目配置无效：\(file.path)（\(reason.chinese)）")
  }
  package static let negativeLimit = Failure("History limit cannot be negative", "历史记录条数不能为负数")
  package static let invalidHome = Failure(
    "XCAS_HOME must be an absolute directory other than /", "XCAS_HOME 必须是绝对路径，且不能为 /")
  package static func openLock(_ base: URL) -> Failure {
    Failure("Cannot open cache lock in \(base.path)", "无法打开 \(base.path) 下的缓存锁")
  }
  package static let cacheBusy = Failure(
    "Cache busy. Finish running builds first.", "缓存正在使用中。请等待构建结束。")
  package static let inheritLock = Failure("Cannot inherit cache lock", "无法继承缓存锁")
  package static let linkedCache = Failure("Refusing linked cache directory", "缓存目录是符号链接，已拒绝使用")
  package static let linkedMarker = Failure("Refusing linked marker", "缓存标记文件是符号链接，已拒绝使用")
  package static let foreignCache = Failure("Foreign cache directory", "该缓存目录不属于 xcas")
  package static let unwritableCache = Failure("Cache is not a writable directory", "缓存路径不是可写目录")
  package static let invalidCacheArguments = Failure("Invalid cache arguments", "缓存参数无效")
  package static func measureCache(_ path: URL) -> Failure {
    Failure("Cannot measure \(path.path)", "无法统计磁盘占用：\(path.path)")
  }
}
