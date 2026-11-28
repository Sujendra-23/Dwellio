// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "DwellioCore", platforms: [.macOS(.v13), .iOS(.v16)], products: [.library(name: "DwellioCore", targets: ["DwellioCore"])], targets: [.target(name: "DwellioCore", path: "Sources/Core"), .testTarget(name: "DwellioCoreTests", dependencies: ["DwellioCore"], path: "Tests")])
