// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "SevenZipKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SevenZipKit", targets: ["SevenZipKit"]),
    ],
    targets: [
        .target(name: "SevenZipKit"),
        .testTarget(name: "SevenZipKitTests", dependencies: ["SevenZipKit"]),
    ]
)
