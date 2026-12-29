// swift-tools-version: 6.0

import PackageDescription

/// Works the built Kraken by hand: every test clicks, drags and types in its window, then checks what came of it. It is
/// a package of its own so that it builds in seconds and never builds the engine. Run it with make test-ui.
let package = Package(
  name: "KrakenUI",
  platforms: [
    .macOS(.v15),
  ],
  targets: [
    .testTarget(
      name: "KrakenUITests",
      resources: [
        .copy("Scenes"),
      ],
      swiftSettings: [
        .swiftLanguageMode(.v5),
      ]
    ),
  ]
)
