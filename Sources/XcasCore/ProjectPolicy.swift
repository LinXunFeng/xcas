import Foundation
import Yams

struct ProjectPolicy: Decodable {
  struct Remote: Decodable {
    let url: String?
    let project: String?
    let push: Bool?
  }

  var remote: Remote?
  var enabled: Bool?
  var root: String?
  var ci: Bool?
  var diagnostics: Bool?
  var pubPreflight: Bool?

  static func load(from directory: URL) throws -> (Self, URL?) {
    var policy = Self()
    var source: URL?
    var folder = directory
    while folder.path != "/" {
      defer { folder.deleteLastPathComponent() }
      guard let file = try policyFile(in: folder) else { continue }

      let data = try Data(contentsOf: file)
      let layer: Self
      do {
        layer = try decode(data, yaml: file.pathExtension == "yaml")
      } catch { throw Failure.invalidProject(file, error) }
      source = source ?? file
      // Walk nearest first. Resolve each relative root in its declaring directory.
      if let remote = layer.remote {
        policy.remote = Remote(
          url: policy.remote?.url ?? remote.url, project: policy.remote?.project ?? remote.project,
          push: policy.remote?.push ?? remote.push)
      }
      policy.root = policy.root ?? layer.root.map {
        URL(fileURLWithPath: $0, relativeTo: folder).standardizedFileURL.path
      }
      policy.enabled = policy.enabled ?? layer.enabled
      policy.ci = policy.ci ?? layer.ci
      policy.diagnostics = policy.diagnostics ?? layer.diagnostics
      policy.pubPreflight = policy.pubPreflight ?? layer.pubPreflight
    }
    return (policy, source)
  }

  private static func policyFile(in directory: URL) throws -> URL? {
    for name in [".xcas.yaml", ".xcas.json"] {
      let file = directory.appendingPathComponent(name, isDirectory: false)
      var info = stat()
      // A broken YAML link must not restore an older JSON policy that permits uploads.
      if lstat(file.path, &info) != 0 && errno == ENOENT { continue }
      guard stat(file.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
        throw Failure("Expected a project file at \(file.path)", "无法读取项目配置文件：\(file.path)")
      }
      return file
    }
    return nil
  }

  private static func decode(_ data: Data, yaml: Bool) throws -> Self {
    func validate(_ fields: [String: Any], keys: Set<String>) throws {
      guard keys.isSuperset(of: fields.keys), !fields.values.contains(where: { $0 is NSNull })
      else { throw Failure.invalidFields }
    }

    var fields: [String: Any]
    if yaml {
      // Only explicit booleans toggle settings. Names like "on" and "no" are strings.
      let resolver = try Resolver.default.replacing(.bool, with: "^(?:true|True|TRUE|false|False|FALSE)$")
      // Implicit encoding lets YAMS_DEFAULT_ENCODING print diagnostics to stdout.
      guard let text = String(data: data, encoding: .utf8),
        let node = try Yams.compose(yaml: text, resolver, .default, .utf8)
      else { throw Failure("Expected a YAML mapping", "需要 YAML 映射") }
      fields = try yamlFields(node)
    } else {
      guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
      else { throw Failure.invalidFields }
      fields = object
    }
    try validate(fields, keys: ["root", "ci", "enabled", "diagnostics", "pubPreflight", "remote"])
    if let url = fields["remote"] as? String { fields["remote"] = ["url": url] }
    if let remote = fields["remote"] {
      guard let values = remote as? [String: Any], !values.isEmpty else { throw Failure.invalidFields }
      try validate(values, keys: ["url", "project", "push"])
    }
    let layer = try JSONDecoder().decode(Self.self, from: JSONSerialization.data(withJSONObject: fields))
    guard layer.root != "" else { throw Failure.emptyRoot }
    guard layer.remote?.url != "" else { throw Failure.invalidFields }
    return layer
  }

  // Inspect just the two policy levels. Do not expand YAML merge keys or coerce quoted booleans.
  private static func yamlFields(_ node: Node, nested: Bool = false) throws -> [String: Any] {
    guard let mapping = node.mapping, node.tag == Tag(.map) else { throw Failure.invalidFields }
    var fields = [String: Any]()
    for (key, value) in mapping {
      guard let name = key.scalar?.string, key.tag == Tag(.str) else { throw Failure.invalidFields }
      if !nested && name == "remote" && value.mapping != nil {
        fields[name] = try yamlFields(value, nested: true)
      } else if let scalar = value.scalar, value.tag == Tag(.str) {
        fields[name] = scalar.string
      } else if let scalar = value.scalar, value.tag == Tag(.bool), scalar.style == .plain,
        let bool = Bool(scalar.string.lowercased())
      {
        fields[name] = bool
      } else {
        throw Failure.invalidFields
      }
    }
    return fields
  }
}
