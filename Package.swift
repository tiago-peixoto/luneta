// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Luneta",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .target(name: "LunetaCore"),
        .executableTarget(
            name: "Luneta",
            dependencies: ["LunetaCore", .product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
        .testTarget(name: "LunetaCoreTests", dependencies: ["LunetaCore"]),
        .testTarget(name: "LunetaTests", dependencies: ["Luneta"]),
    ]
)
