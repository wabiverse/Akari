// swift-tools-version: 6.0
import PackageDescription

/// make universe, picks where each of akari's dependencies comes from, cloned into folders beside akari
let package = Package(
  name: "Universe",
  platforms: [.macOS(.v13)],
  products: [
    .executable(name: "universe", targets: ["universe"])
  ],
  targets: [
    .executableTarget(name: "universe", swiftSettings: [.swiftLanguageMode(.v5)])
  ]
)
