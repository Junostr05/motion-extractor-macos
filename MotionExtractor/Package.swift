// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "MotionExtractor",
    platforms: [
        .macOS(.v15)
    ],
    targets: [
        .executableTarget(
            name: "MotionExtractor",
            path: "Sources/MotionExtractor"
        )
    ]
)
