// swift-tools-version: 5.9
import PackageDescription

// Absolute path to the staged static archive. Linking by path keeps ld from
// picking libulm_ffi.dylib out of Cargo's target directory.
let macosPackageDir: String = {
    let file = #filePath
    guard let slash = file.lastIndex(of: "/") else { return "." }
    return String(file[..<slash])
}()
let ulmFfiArchive = macosPackageDir + "/.build-ffi/libulm_ffi.a"

let ulmLink: [LinkerSetting] = [
    .unsafeFlags([
        "-Xlinker", ulmFfiArchive,
    ]),
    .linkedLibrary("c++"),
    .linkedLibrary("iconv"),
    .linkedLibrary("objc"),
    .linkedFramework("CoreAudio"),
    .linkedFramework("AudioToolbox"),
    .linkedFramework("AudioUnit"),
    .linkedFramework("CoreFoundation"),
    .linkedFramework("Foundation"),
    .linkedFramework("Security"),
    .linkedFramework("SystemConfiguration"),
    .linkedFramework("AppKit"),
    .linkedFramework("AVFoundation"),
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
