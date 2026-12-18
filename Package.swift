// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MistralOCRApp",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "MistralOCRApp",
            resources: [
                .copy("Resources/sRGB.icc"),
                .copy("Resources/paddle_bridge.py")
            ]
        )
    ]
)
