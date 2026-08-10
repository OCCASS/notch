// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "NotchDrop",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "NotchDrop", targets: ["NotchDrop"])
    ],
    targets: [
        .executableTarget(
            name: "NotchDrop",
            path: "Sources/NotchDrop"
        )
    ],
    swiftLanguageModes: [.v5]
)
