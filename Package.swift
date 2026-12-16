// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NTFuse",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "NTFuse", targets: ["NTFuse"])
    ],
    targets: [
        .executableTarget(
            name: "NTFuse",
            path: "Sources/NTFuse"
        )
    ]
)
