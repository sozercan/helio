// swift-tools-version: 6.0

import PackageDescription

let package = Package(
  name: "repo-check",
  platforms: [.macOS(.v15)],
  targets: [
    .target(name: "RepoChecks"),
    .executableTarget(name: "repo-check", dependencies: ["RepoChecks"]),
    .testTarget(name: "RepoChecksTests", dependencies: ["RepoChecks"]),
  ],
  swiftLanguageModes: [.v5],
)
