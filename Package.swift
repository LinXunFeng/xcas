// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "xcas",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "XcasCore", targets: ["XcasCore"]),
        .executable(name: "xcas", targets: ["xcas"])
    ],
    targets: [
        .target(name: "XcasCore"),
        .executableTarget(name: "xcas", dependencies: ["XcasCore"]),
        .testTarget(name: "xcasTests", dependencies: ["xcas", "XcasCore"])
    ]
)
