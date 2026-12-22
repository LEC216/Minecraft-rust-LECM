// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LECMCore",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "LECMCore", targets: ["LECMCore"])],
    targets: [
        .target(name: "LECMCore"),
        .testTarget(name: "LECMCoreTests", dependencies: ["LECMCore"])
    ]
)
