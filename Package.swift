// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "Luneta",
    platforms: [.macOS(.v15)],
    // On by default: the direct download, with Sparkle and special access to ~/Luneta, which the Mac App Store refuses,
    // and "Quit and reopen", which the store build leaves out as a caution. `--disable-default-traits` gives the store build.
    traits: ["DirectDownload", .default(enabledTraits: ["DirectDownload"])],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .target(name: "LunetaCore"),
        .executableTarget(
            name: "Luneta",
            dependencies: [
                "LunetaCore",
                .product(name: "Sparkle", package: "Sparkle", condition: .when(traits: ["DirectDownload"])),
            ],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"], .when(traits: ["DirectDownload"])),
            ]
        ),
        .testTarget(name: "LunetaCoreTests", dependencies: ["LunetaCore"]),
        .testTarget(name: "LunetaTests", dependencies: ["Luneta"]),
    ]
)
