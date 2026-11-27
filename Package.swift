// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Luneta",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "LunetaCore"),
        .executableTarget(name: "Luneta", dependencies: ["LunetaCore"]),
        .testTarget(name: "LunetaCoreTests", dependencies: ["LunetaCore"]),
        .testTarget(name: "LunetaTests", dependencies: ["Luneta"]),
    ]
)
