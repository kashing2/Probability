// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StrikeCore",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [
        .library(name: "StrikeCore", targets: ["StrikeCore"])
    ],
    targets: [
        .target(name: "StrikeCore", resources: [.process("Resources")]),
        .testTarget(name: "StrikeCoreTests", dependencies: ["StrikeCore"])
    ]
)
