// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ClaudeDictionary",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "ClaudeDictionary", path: "Sources/ClaudeDictionary")
    ]
)
