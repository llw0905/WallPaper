// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "WallPaper",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "WallPaper", targets: ["WallPaper"]),
    ],
    targets: [
        // All logic lives in the library so it can be unit-tested without
        // launching the GUI (an executable target cannot be imported by tests).
        .target(
            name: "WallPaperKit",
            path: "Sources/WallPaperKit"
        ),
        // Thin GUI shell: owns @main and the window/scene setup.
        .executableTarget(
            name: "WallPaper",
            dependencies: ["WallPaperKit"],
            path: "Sources/WallPaper"
        ),
        .testTarget(
            name: "WallPaperKitTests",
            dependencies: ["WallPaperKit"],
            path: "Tests/WallPaperKitTests",
            resources: [.copy("Fixtures")]
        ),
    ]
)
