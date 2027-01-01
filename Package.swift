// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AxisZero",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "AxisZero", path: "Sources")]
)
