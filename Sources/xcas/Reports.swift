import Foundation
import XcasCore

struct Report {
  let command: String
  let json: Bool

  init(_ input: inout [String], passthrough: String?) {
    command = input.first ?? ""
    if passthrough == nil,
      ["config", "status", "doctor", "cache", "stats", "benchmark"].contains(command),
      let index = input.prefix(while: { $0 != "--" }).firstIndex(of: "--json")
    {
      input.remove(at: index)
      json = true
    } else {
      json = false
    }
  }

  private struct Envelope<Value: Encodable>: Encodable {
    let schemaVersion = 1
    let command: String
    let data: Value?
    let error: String?
  }

  private func write<T: Encodable>(_ value: T) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    encoder.dateEncodingStrategy = .iso8601
    let data = try encoder.encode(value)
    FileHandle.standardOutput.write(data + Data([10]))
  }

  func send<T: Encodable>(_ data: T) throws {
    try write(Envelope(command: command, data: data, error: nil))
  }

  func failure(_ error: Error) {
    if json {
      try? write(Envelope<String>(command: command, data: nil, error: String(describing: error)))
    } else {
      log(Language.current.message(error))
    }
  }
}

struct CacheReport: Encodable {
  let action: Store.Action
  let confirmed: Bool
  let entries: [Store.Entry]

  func display() {
    for entry in entries {
      if let bytes = entry.bytes {
        let locale = Locale(identifier: Language.current.text("en_US", "zh_CN"))
        let size = bytes.formatted(.byteCount(style: .binary, spellsOutZero: false).locale(locale))
        print("\(size)\t\(entry.path)")
      } else {
        let action = confirmed
          ? Language.current.text("Removing", "正在删除")
          : Language.current.text("Would remove", "将删除")
        print("\(action) \(entry.path)")
      }
    }
  }
}

struct StatusReport: Encodable {
  let toolchain: Toolchain
  let project: Project
  let cachePath: String
  let prefixMapping: Bool
  let writable: Bool?
  let entries: [Store.Entry]?
}
