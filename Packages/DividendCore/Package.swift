// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DividendCore",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [.library(name: "DividendCore", targets: ["DividendCore"])],
    targets: [
        .target(name: "DividendCore", resources: [.process("Resources")]),
        .testTarget(name: "DividendCoreTests", dependencies: ["DividendCore"], resources: [.copy("Fixtures")]),
    ]
)
