// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "EchoVolume",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "EchoVolume", path: "Sources/EchoVolume")
    ]
)
