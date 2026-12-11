// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Goatify",
  platforms: [.macOS(.v14)],
  targets: [
    .executableTarget(name: "Goatify", path: "Sources/Goatify"),
    .testTarget(name: "GoatifyTests", dependencies: ["Goatify"], path: "Tests/GoatifyTests"),
  ]
)
