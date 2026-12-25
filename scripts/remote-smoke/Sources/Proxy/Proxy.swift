import Foundation
import GRPCCore
import GRPCNIOTransportHTTP2Posix

// Wire definitions from swiftlang/llvm-project at 6f4d3cc4f0adf6df3705aeb6bb7a87376854f090,
// llvm/lib/RemoteCachingService/RemoteCacheProto.
private typealias CAS = CompilationCacheService_Cas_V1_CASDBService
private typealias KV = CompilationCacheService_Keyvalue_V1_KeyValueDB

// Report successful operations without logging keys, paths or compiler outputs.
private func event(_ name: String) {
  FileHandle.standardOutput.write(Data((name + "\n").utf8))
}

private actor KeyValueStore: KV.SimpleServiceProtocol {
  typealias Method = KV.Method
  let remote: Remote?
  let objects: ObjectStore
  init(remote: Remote?, objects: ObjectStore) {
    self.remote = remote
    self.objects = objects
  }

  private var values: [Data: CompilationCacheService_Keyvalue_V1_Value] = [:]

  func getValue(request: Method.GetValue.Input, context: ServerContext) async throws
    -> Method.GetValue.Output
  {
    var response = Method.GetValue.Output()
    if values[request.key] == nil, let data = await remote?.fetch("kv", request.key),
      let value = try? CompilationCacheService_Keyvalue_V1_Value(serializedBytes: data),
      await objects.materializeReferences(in: data)
    {
      values[request.key] = value
    }
    if let value = values[request.key] {
      response.outcome = .success
      response.value = value
      event("GetValue")
    } else {
      response.outcome = .keyNotFound
    }
    return response
  }

  func putValue(request: Method.PutValue.Input, context: ServerContext) async throws
    -> Method.PutValue.Output
  {
    values[request.key] = request.value
    _ = await remote?.fetch("kv", request.key, body: try request.value.serializedData())
    event("PutValue")
    return .init()
  }
}

private actor ObjectStore: CAS.SimpleServiceProtocol {
  typealias Method = CAS.Method
  typealias Object = CompilationCacheService_Cas_V1_CASObject
  let remote: Remote?
  let directory: URL
  init(remote: Remote?, directory: URL) {
    self.remote = remote
    self.directory = directory
  }

  private var objects: [Data: Object] = [:]

  // Xcode embeds opaque CAS IDs in its KV values. Tag our IDs so we can
  // recognize them without decoding compiler-specific metadata. A partial
  // hit can prevent Xcode from publishing replacement outputs after a miss.
  private static let tag = Data("xcas-object-v1:".utf8)

  func materializeReferences(in value: Data) async -> Bool {
    var remaining = value[...]
    var pending = [Data]()
    while let range = remaining.range(of: Self.tag) {
      let id = remaining[range.lowerBound...].prefix(Self.tag.count + 32)
      pending.append(Data(id))
      remaining = remaining[id.endIndex...]
    }
    var visited = Set<Data>()
    while let id = pending.popLast() {
      guard visited.insert(id).inserted else { continue }
      guard let object = await lookup(id) else { return false }
      pending.append(contentsOf: object.references.map(\.id))
    }
    return true
  }

  // Retain bytes, never a producer's temporary file path. Hash references as well as data.
  private func store(_ input: Object) async throws -> Data {
    var object = input
    if case .filePath(let path) = object.blob.contents {
      object.blob.data = try Data(contentsOf: URL(fileURLWithPath: path))
    }
    let data = try object.serializedData()
    let id = data.digest
    if let remote {
      // Read-only and disconnected builds still need their own new objects.
      try data.write(to: directory.appending(path: id.hex), options: .atomic)
      _ = await remote.fetch("cas", id, body: data)
      return Self.tag + id
    } else {
      objects[id] = object
    }
    return id
  }

  private func lookup(_ key: Data) async -> Object? {
    guard let remote else { return objects[key] }
    guard key.starts(with: Self.tag), key.count == Self.tag.count + 32 else { return nil }
    let id = Data(key.suffix(32))
    let path = directory.appending(path: id.hex)
    if let local = try? Data(contentsOf: path), local.digest == id {
      return try? Object(serializedBytes: local)
    }
    guard let data = await remote.fetch("cas", id),
      let object = try? Object(serializedBytes: data)
    else { return nil }
    if case .filePath = object.blob.contents { return nil }
    try? data.write(to: path, options: .atomic)
    return object
  }

  func put(request: Method.Put.Input, context: ServerContext) async throws -> Method.Put.Output {
    var response = Method.Put.Output()
    response.casID.id = try await store(request.data)
    event("Put")
    return response
  }

  func save(request: Method.Save.Input, context: ServerContext) async throws -> Method.Save.Output {
    var object = Object()
    object.blob = request.data.blob
    var response = Method.Save.Output()
    response.casID.id = try await store(object)
    event("Save")
    return response
  }

  func get(request: Method.Get.Input, context: ServerContext) async throws -> Method.Get.Output {
    var response = Method.Get.Output()
    if let object = await lookup(request.casID.id) {
      response.outcome = .success
      response.data = object
      event("Get")
    } else {
      response.outcome = .objectNotFound
    }
    return response
  }

  func load(request: Method.Load.Input, context: ServerContext) async throws -> Method.Load.Output {
    var response = Method.Load.Output()
    if let object = await lookup(request.casID.id) {
      response.outcome = .success
      response.data.blob = object.blob
      event("Load")
    } else {
      response.outcome = .objectNotFound
    }
    return response
  }
}

@main
struct Proxy {
  static func main() async throws {
    guard CommandLine.arguments.count == 2 else {
      FileHandle.standardError.write(Data("Usage: xcas-proxy SOCKET_PATH\n".utf8))
      exit(64)
    }
    umask(0o077)
    let socket = URL(fileURLWithPath: CommandLine.arguments[1])
    let env = ProcessInfo.processInfo.environment
    let remote = Remote(env)
    if env["XCAS_REMOTE_URL"] != nil && remote == nil {
      FileHandle.standardError.write(Data("xcas-proxy: invalid remote configuration\n".utf8))
      exit(64)
    }
    var config = HTTP2ServerTransport.Posix.Config.defaults
    config.rpc.maxRequestPayloadSize = 256 << 20
    let objects = ObjectStore(remote: remote, directory: socket.deletingLastPathComponent())
    let server = GRPCServer(
      transport: .http2NIOPosix(
        address: .unixDomainSocket(path: CommandLine.arguments[1]),
        transportSecurity: .plaintext, config: config
      ),
      services: [KeyValueStore(remote: remote, objects: objects), objects]
    )
    try await withThrowingDiscardingTaskGroup { group in
      group.addTask { try await server.serve() }
      _ = try await server.listeningAddress
      event("ready")
      if remote != nil {
        group.addTask {
          while getppid() != 1 { try await Task.sleep(for: .seconds(1)) }
          server.beginGracefulShutdown()
        }
      }
    }
  }
}
