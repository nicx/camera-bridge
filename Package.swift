// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CameraBridge",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "CameraBridge",
            path: "Sources/CameraBridge"
        )
    ],
    swiftLanguageModes: [.v5]
)
