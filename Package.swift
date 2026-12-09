// swift-tools-version: 6.1
import Foundation
import PackageDescription

// onetbb's library name, libtbb.12.dylib on apple platforms, tbb12.dll on windows, libtbb.so elsewhere
#if os(Windows)
  let tbbLibrary = "tbb12"
#elseif os(Linux) || os(Android) || os(OpenBSD)
  let tbbLibrary = "tbb"
#else
  let tbbLibrary = "tbb.12"
#endif

let package = Package(
  name: "Akari",
  platforms: [
    .macOS(.v15),
    .visionOS(.v1),
    .iOS(.v18),
    .tvOS(.v18)
  ],
  products: [
    .library(
      name: "Akari",
      type: .dynamic,
      targets: ["AkariCore", "AkariRender", "AkariHydra", "HdAkari"]
    ),
    .library(name: "AkariCore", targets: ["AkariCore"]),
    .executable(name: "Kraken", targets: ["Kraken"])
  ],
  dependencies: [
    .package(url: "https://github.com/wabiverse/swift-usd.git", from: "26.11.14"),
    .package(url: "https://github.com/moreSwift/swift-cross-ui.git", from: "0.11.0"),
    .package(url: "https://github.com/wabiverse/MetaOneTBB.git", from: "2.0.5"),
    .package(url: "https://github.com/wabiverse/MetaOpenVDB.git", from: "1.1.3"),
    .package(url: "https://github.com/wabiverse/MetaPtex.git", from: "1.0.0"),
    .package(url: "https://github.com/wabiverse/MetaOpenSubdiv.git", from: "2.0.6"),
    .package(url: "https://github.com/wabiverse/MetaOpenColorIO.git", from: "1.0.1"),
    .package(url: "https://github.com/wabiverse/Lattice.git", from: "1.0.3"),
    .package(url: "https://github.com/wabiverse/LabCamera.git", from: "1.0.0"),
    .package(url: "https://github.com/furbytm/SwiftLabGL.git", from: "0.3.5"),
    .package(url: "https://github.com/furbytm/Nanocolor.git", from: "1.0.0"),
    .package(url: "https://github.com/wabiverse/MetaOpenImageIO.git", from: "1.1.2"),
    .package(url: "https://github.com/wabiverse/MetaTIFF.git", from: "1.0.2"),
    .package(url: "https://github.com/wabiverse/SwiftLabGeomVoxSplat.git", from: "0.0.1"),
  ],
  targets: [
    // TODO: support externally provided openusd builds.
    // .plugin(
    //   name: "BuildOpenUSD",
    //   capability: .buildTool()
    // ),
    // .target(
    //   name: "OpenUSD",
    //   plugins: [
    //     // depends on the OpenUSD build_usd.py build script
    //     // to pull in the OpenUSD dependency via this package's
    //     // BuildOpenUSD plugin.
    //     .plugin(name: "BuildOpenUSD")
    //   ]
    // ),

    .target(
      name: "AkariImaging",
      cxxSettings: [
        .define("_LIBCPP_ABI_NO_COMPRESSED_PAIR_PADDING")
      ],
      swiftSettings: [
        .interoperabilityMode(.Cxx)
      ]
    ),

    .target(
      name: "AkariCore",
      dependencies: [
        .product(name: "LabGL", package: "SwiftLabGL"),
      ],
      swiftSettings: [
        .interoperabilityMode(.Cxx)
      ]
    ),

    .target(
      name: "AkariRender",
      dependencies: [
        .target(name: "AkariCore"),
        .target(name: "HdAkari"),
        .product(name: "HydraKit", package: "swift-usd"),
        // TODO: support externally provided openusd builds.
        // .target(name: "OpenUSD"),
        .product(name: "LatticeCore", package: "Lattice"),
        .product(name: "LatticeUSD", package: "Lattice"),
        // lattice's overlays call opencolorio without linking it
        .product(name: "OpenColorIO", package: "MetaOpenColorIO"),
        .product(name: "Nanocolor", package: "Nanocolor"),
        .product(name: "LabGL", package: "SwiftLabGL"),
        .product(name: "LabFX", package: "SwiftLabGL"),
        .product(name: "LabCamera", package: "LabCamera"),
        .product(name: "LabCameraCxx", package: "LabCamera"),
      ],
      resources: [
        .process("Resources")
      ],
      cxxSettings: [
        .define("_LIBCPP_ABI_NO_COMPRESSED_PAIR_PADDING")
      ],
      swiftSettings: [
        .interoperabilityMode(.Cxx)
      ]
    ),

    .target(
      name: "AkariHydra",
      dependencies: [
        .target(name: "AkariRender"),
        .target(name: "HdAkari"),
        // TODO: support externally provided openusd builds.
        // .target(name: "OpenUSD"),
        .product(name: "HydraKit", package: "swift-usd")
      ],
      cxxSettings: [
        .define("_LIBCPP_ABI_NO_COMPRESSED_PAIR_PADDING")
      ],
      swiftSettings: [
        .interoperabilityMode(.Cxx)
      ]
    ),

    .target(
      name: "HdAkari",
      dependencies: [
        .target(name: "AkariImaging"),
        // TODO: support externally provided openusd builds.
        // .target(name: "OpenUSD"),
        .product(name: "HydraKit", package: "swift-usd"),
        .product(name: tbbLibrary, package: "MetaOneTBB"),
        .product(name: "OpenVDB", package: "MetaOpenVDB"),
        .product(name: "Ptex", package: "MetaPtex"),
        .product(name: "OpenSubdiv", package: "MetaOpenSubdiv"),
        .product(name: "LabGL", package: "SwiftLabGL"),
        .product(name: "Nanocolor", package: "Nanocolor"),
      ],
      resources: [
        .process("Resources")
      ],
      cxxSettings: [
        .define("_LIBCPP_ABI_NO_COMPRESSED_PAIR_PADDING"),
        .define("HDAKARI_EXPORTS", to: "1"),
        .define("MFB_PACKAGE_NAME", to: "HdAkari"),
        .define("MFB_ALT_PACKAGE_NAME", to: "HdAkari"),
        .define("MFB_PACKAGE_MODULE", to: "HdAkari")
      ] + vanillaOpenUSDCxxSettings,
      linkerSettings: pluginLinkerSettings
    ),

    .executableTarget(
      name: "Kraken",
      dependencies: [
        .product(name: "LatticeCore", package: "Lattice"),
        .product(name: "LatticeMetal", package: "Lattice"),
        .product(name: "LatticeUSD", package: "Lattice"),
        .product(name: "lattice", package: "Lattice"),
        .product(name: "OpenColorIO", package: "MetaOpenColorIO"),
        .target(name: "AkariCore"),
        .target(name: "AkariRender"),
        .target(name: "AkariHydra"),
        .target(name: "HdAkari"),
        // TODO: support externally provided openusd builds.
        // .target(name: "OpenUSD"),
        .product(name: "HydraKit", package: "swift-usd"),
        .product(name: "HydraKitUI", package: "swift-usd"),
        .product(name: "SwiftCrossUI", package: "swift-cross-ui"),
        .product(name: "VoxSplat", package: "SwiftLabGeomVoxSplat"),
      ],
      resources: [
        // the kraken script module sources, compiled with each script
        .copy("ScriptKit"),
        // the sample asset library the asset browser ships with
        .copy("AssetLibrary"),
        // the lit studios the asset viewer shows artifacts in
        .copy("Studios"),
      ],
      cxxSettings: [
        .define("_LIBCPP_ABI_NO_COMPRESSED_PAIR_PADDING")
      ],
      swiftSettings: [
        .interoperabilityMode(.Cxx)
      ]
    ),

    .testTarget(
      name: "AkariCoreTests",
      dependencies: [
        .target(name: "AkariCore")
      ],
      swiftSettings: [
        .interoperabilityMode(.Cxx)
      ]
    ),

    .testTarget(
      name: "AkariRenderTests",
      dependencies: [
        .target(name: "AkariCore"),
        .target(name: "AkariRender"),
        .target(name: "AkariHydra"),
      ],
      cxxSettings: [
        .define("_LIBCPP_ABI_NO_COMPRESSED_PAIR_PADDING")
      ],
      swiftSettings: [
        .interoperabilityMode(.Cxx)
      ]
    )
  ],
  cxxLanguageStandard: .gnucxx17
)

// usdview with python, qt and its renderers inside, built from source on a mac
#if os(macOS)
  if !usesPrebuiltOpenUSD
  {
    package.products.append(.executable(name: "usdview", targets: ["usdview"]))

    package.dependencies += [
      .package(url: "https://github.com/wabiverse/MetaversePythonFramework.git", from: "3.11.10"),
      .package(url: "https://github.com/wabiverse/MetaPySide.git", from: "6.10.3"),
      usd("usd_hdStorm"),
      usd("usd_hdEmbree"),
    ]

    package.targets.append(
      .executableTarget(
        name: "usdview",
        dependencies: [
          .product(name: "Python", package: "MetaversePythonFramework"),
          .product(name: "PySide", package: "MetaPySide"),
          .product(name: "UsdPython", package: "swift-usd"),
          .product(name: "hdStorm", package: "usd_hdStorm"),
          .product(name: "hdEmbree", package: "usd_hdEmbree"),
        ],
        resources: [
          .embedInCode("Resources/main.py")
        ],
        linkerSettings: [
          // libAkari.dylib, the renderer stays a library of its own like storm and embree
          .linkedLibrary("Akari")
        ]
      )
    )
  }
#endif

// the plugin weakly links the openusd frameworks akari calls, HydraKit does not pass them on
var usesPrebuiltOpenUSD: Bool
{
  #if os(macOS)
    let env = ProcessInfo.processInfo.environment
    return env["SWIFTUSD_ANDROID_SUPPORT_ENABLED"] != "1" && env["WITH_APPLE_SWIFTUSD"] == "1"
  #else
    return false
  #endif
}

var isPlugin: Bool
{
  ProcessInfo.processInfo.environment["AKARI_PLUGIN"] == "1"
}

// only swift-usd has HgiMetal::CreateExternalTexture to wrap labgl's aovs with, the plugin has to load into any openusd
var vanillaOpenUSDCxxSettings: [CXXSetting]
{
  return isPlugin || usesPrebuiltOpenUSD ? [.define("AKARI_VANILLA_OPENUSD", to: "1")] : []
}

var pluginLinkerSettings: [LinkerSetting]
{
  guard usesPrebuiltOpenUSD else { return isPlugin ? sourceOpenUSDLinkerSettings : [] }

  let frameworks = [
    "Usd_Arch", "Usd_Tf", "Usd_Gf", "Usd_Vt", "Usd_Work", "Usd_Ar", "Usd_Sdf", "Usd_Usd",
    "Usd_UsdGeom", "Usd_UsdMedia", "Usd_UsdRender", "Usd_GeomUtil", "Usd_PxOsd",
    "Usd_Hf", "Usd_Hd", "Usd_Hgi", "Usd_HgiMetal", "Usd_Hio",
    "TBB", "OpenVDB", "OsdCPU",
  ]
  let weak = frameworks.flatMap { ["-Xlinker", "-weak_framework", "-Xlinker", $0] }

  // the Ptex product builds but never reaches the plugin's link line
  return [.unsafeFlags(weak), .linkedLibrary("Ptex")]
}

// a function stays weak when only vanillaOpenUSD.cpp says so, the linker would go by the swift code that links it strongly
var sourceOpenUSDLinkerSettings: [LinkerSetting]
{
  [.unsafeFlags(["-Xlinker", "-weak_reference_mismatches", "-Xlinker", "weak"])]
}

/// an openusd library package, from github or from the usd_* packages make universe converted from a custom openusd
func usd(_ name: String) -> Package.Dependency
{
  if let root = ProcessInfo.processInfo.environment["SWIFTUSD_PACKAGES"]
  {
    return .package(path: "\(root)/\(name)")
  }
  return .package(url: "https://github.com/wabiverse/\(name).git", from: "26.11.10")
}
