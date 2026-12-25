// swift-tools-version: 6.1
import PackageDescription

let package = Package(
  name: "RemoteSmoke",
  platforms: [.macOS(.v15)],
  products: [.executable(name: "xcas-proxy", targets: ["Proxy"])],
  dependencies: [
    .package(name: "xcas", path: "../.."),
    .package(url: "https://github.com/grpc/grpc-swift-2.git", from: "2.0.0"),
    .package(url: "https://github.com/grpc/grpc-swift-nio-transport.git", from: "2.0.0"),
    .package(url: "https://github.com/grpc/grpc-swift-protobuf.git", from: "2.0.0"),
  ],
  targets: [
    .executableTarget(
      name: "Proxy",
      dependencies: [
        .product(name: "XcasCore", package: "xcas"),
        .product(name: "GRPCCore", package: "grpc-swift-2"),
        .product(name: "GRPCNIOTransportHTTP2Posix", package: "grpc-swift-nio-transport"),
        .product(name: "GRPCProtobuf", package: "grpc-swift-protobuf"),
      ],
      plugins: [.plugin(name: "GRPCProtobufGenerator", package: "grpc-swift-protobuf")]
    )
  ]
)
