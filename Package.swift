// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "xcas",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "XcasCore", targets: ["XcasCore"]),
        .executable(name: "xcas", targets: ["xcas"])
    ],
    dependencies: [
        .package(url: "https://github.com/jpsim/Yams.git", from: "6.4.1")
    ],
    targets: [
        .target(name: "XcasCore", dependencies: ["Yams"]),
        .executableTarget(name: "xcas", dependencies: ["XcasCore"]),
        .testTarget(name: "xcasTests", dependencies: ["xcas", "XcasCore"])
    ]
)
