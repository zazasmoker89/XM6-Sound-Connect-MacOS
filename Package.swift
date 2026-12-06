// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "XM6Connect",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "SonyProtocol", targets: ["SonyProtocol"]),
        .executable(name: "XM6Connect", targets: ["XM6Connect"]),
    ],
    targets: [
        // Pure-Swift implementation of Sony's headphone control protocol.
        // No platform dependencies, so it builds and tests anywhere Swift runs.
        .target(name: "SonyProtocol"),

        // The macOS menu bar app (SwiftUI + IOBluetooth).
        .executableTarget(
            name: "XM6Connect",
            dependencies: ["SonyProtocol"],
            linkerSettings: [.linkedFramework("IOBluetooth", .when(platforms: [.macOS]))]
        ),

        .testTarget(name: "SonyProtocolTests", dependencies: ["SonyProtocol"]),
    ]
)
