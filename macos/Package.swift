// swift-tools-version: 5.9
import PackageDescription

let ulmLink: [LinkerSetting] = [
    .unsafeFlags([
        "-L../target/debug",
        "-L../target/release",
        "-Ltarget/debug",
        "-Ltarget/release",
        "-L../target/aarch64-apple-darwin/debug",
        "-L../target/aarch64-apple-darwin/release",
    ]),
    .linkedLibrary("ulm_ffi"),
    .linkedLibrary("c++"),
    .linkedFramework("CoreAudio"),
    .linkedFramework("AudioToolbox"),
    .linkedFramework("AudioUnit"),
    .linkedFramework("CoreFoundation"),
    .linkedFramework("Security"),
    .linkedFramework("AppKit"),
    .linkedFramework("SwiftUI"),
    .linkedFramework("UniformTypeIdentifiers"),
    .linkedFramework("MediaPlayer"),
    .linkedFramework("Network"),
    .linkedFramework("CryptoKit"),
    .linkedFramework("Carbon"),
]

let package = Package(
    name: "Ulm",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Ulm", targets: ["UlmApp"]),
        .library(name: "UlmCore", targets: ["UlmCore"]),
    ],
    targets: [
        .target(
            name: "CUlm",
            path: "Sources/CUlm",
            publicHeadersPath: "include"
        ),
        .target(
            name: "UlmCore",
            dependencies: ["CUlm"],
            linkerSettings: ulmLink
        ),
        .executableTarget(
            name: "UlmApp",
            dependencies: ["UlmCore", "CUlm"],
            linkerSettings: ulmLink
        ),
        .testTarget(
            name: "UlmCoreTests",
            dependencies: ["UlmCore", "CUlm"],
            linkerSettings: ulmLink
        ),
    ]
)
