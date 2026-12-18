import Foundation
import XcasCore

enum Language {
  case english, chinese

  static let current = Language(
    override: environment["XCAS_LANG"], preferred: Locale.preferredLanguages.first)

  init(override: String?, preferred: String?) {
    switch override?.lowercased() {
    case "zh": self = .chinese
    case "en": self = .english
    default:
      let code = preferred?.prefix { $0 != "-" && $0 != "_" }
      self = code?.lowercased() == "zh" ? .chinese : .english
    }
  }

  func text(_ english: String, _ chinese: String) -> String {
    self == .chinese ? chinese : english
  }

  func message(_ error: Error) -> String {
    if let failure = error as? Failure { return text(failure.description, failure.chinese) }
    let system = error as NSError
    let reason: String
    switch error {
    case CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile:
      reason = text("File not found", "找不到文件")
    case CocoaError.fileWriteFileExists:
      reason = text("File already exists", "文件已存在")
    case CocoaError.fileReadNoPermission, CocoaError.fileWriteNoPermission:
      reason = text("Permission denied", "权限不足")
    case CocoaError.fileWriteOutOfSpace:
      reason = text("Not enough disk space", "磁盘空间不足")
    case CocoaError.fileReadInapplicableStringEncoding:
      reason = text("Invalid text encoding", "文件编码无效")
    default:
      reason = text("Operation failed", "操作失败") + " (\(system.domain) \(system.code))"
    }
    guard let path = system.userInfo[NSFilePathErrorKey] as? String else { return reason }
    return reason + text(": ", "：") + path
  }
}
