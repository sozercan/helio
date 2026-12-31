// swift-tools-version: 6.2

import PackageDescription

let package = Package(
  name: "HelioCore",
  platforms: [.macOS("26.0")],
  targets: [
    .target(name: "HelioCore"),
    .testTarget(name: "HelioCoreTests", dependencies: ["HelioCore"]),
  ],
  swiftLanguageModes: [.v5],
)
