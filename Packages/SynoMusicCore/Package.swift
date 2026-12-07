// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SynoMusicCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "SynoMusicCore", targets: ["SynoMusicCore"])
    ],
    targets: [
        .target(
            name: "SynoMusicCore",
            path: "Sources/SynoMusicCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "SynoMusicProbe",
            dependencies: ["SynoMusicCore"],
            path: "Sources/SynoMusicProbe"
        ),
        .testTarget(
            name: "SynoMusicCoreTests",
            dependencies: ["SynoMusicCore"],
            path: "Tests/SynoMusicCoreTests"
        )
    ]
)
