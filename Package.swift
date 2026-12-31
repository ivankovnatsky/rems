// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "rems",
    platforms: [
        .macOS(.v12)
    ],
    products: [
        .executable(name: "rems", targets: ["rems"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", .upToNextMinor(from: "1.3.1")),
    ],
    targets: [
        .executableTarget(
            name: "rems",
            dependencies: ["RemsLibrary"]
        ),
        .systemLibrary(name: "CSQLite3"),
        .target(
            name: "RemsLibrary",
            dependencies: [
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                "CSQLite3",
            ]
        ),
        .testTarget(
            name: "RemsTests",
            dependencies: ["RemsLibrary"]
        ),
    ],
    swiftLanguageModes: [.v5]
)
