// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Luka",
    defaultLocalization: "en",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .executable(name: "Luka", targets: ["Luka"]),
        // The iOS app and its broadcast extension (ios/Luka.xcodeproj) build on this.
        .library(name: "LukaKit", targets: ["LukaKit"]),
    ],
    targets: [
        .target(name: "LukaCore"),
        /// Everything the Mac app, the iOS app and the iOS broadcast extension share:
        /// the Soniox streams, the listening engine, audio conversion, sessions and strings.
        .target(name: "LukaKit", dependencies: ["LukaCore"]),
        .executableTarget(
            name: "Luka",
            dependencies: ["LukaCore", "LukaKit"],
            linkerSettings: [.linkedFramework("CoreAudio"), .linkedFramework("Carbon")]
        ),
        .testTarget(
            name: "LukaCoreTests",
            dependencies: ["LukaCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "LukaKitTests",
            dependencies: ["LukaCore", "LukaKit"]
        ),
    ]
)
