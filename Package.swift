// swift-tools-version: 6.0
// Modified for Losergrid: replaces the historical Usergrid package manifest.
import PackageDescription
let package = Package(name: "LosergridKit", platforms: [.iOS(.v17), .macOS(.v14)],
 products: [.library(name: "LosergridKit", targets: ["LosergridKit"])],
 targets: [.target(name: "LosergridKit"), .testTarget(name: "LosergridKitTests", dependencies: ["LosergridKit"], path: "Tests/LosergridKitTests")])
