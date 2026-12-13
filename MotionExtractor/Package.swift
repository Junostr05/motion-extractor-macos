// swift-tools-version:6.4
import PackageDescription

let package = Package(
    name: "MotionExtractor",
    platforms: [
        .macOS(.v27)
    ],
    targets: [
        .executableTarget(
            name: "MotionExtractor",
            path: "Sources/MotionExtractor"
        ),
        .testTarget(
            name: "MotionExtractorTests",
            dependencies: ["MotionExtractor"],
            path: "Tests/MotionExtractorTests"
        )
    ]
)
