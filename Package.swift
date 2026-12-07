// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LiteTrans",
    platforms: [
        .macOS(.v12)
    ],
    products: [
        .executable(name: "LiteTrans", targets: ["LiteTrans"])
    ],
    targets: [
        .executableTarget(
            name: "LiteTrans",
            path: "Sources/LiteTrans",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Vision"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("NaturalLanguage"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
