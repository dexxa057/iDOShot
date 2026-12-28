// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "iDOShot",
    defaultLocalization: "fr",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "iDOShotCore", targets: ["iDOShotCore"]),
        .executable(name: "iDOShot", targets: ["iDOShot"])
    ],
    targets: [
        .target(
            name: "iDOShotCore",
            path: "Sources/iDOShotCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreImage"),
                .linkedFramework("Vision"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("ImageIO"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedFramework("NaturalLanguage"),
                .linkedFramework("Carbon"),
                .unsafeFlags(["-weak_framework", "Translation", "-weak_framework", "FoundationModels"])
            ]
        ),
        .executableTarget(
            name: "iDOShot",
            dependencies: ["iDOShotCore"],
            path: "Sources/iDOShot",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("Vision"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("NaturalLanguage"),
                .linkedFramework("Carbon"),
                .unsafeFlags(["-weak_framework", "Translation", "-weak_framework", "FoundationModels"])
            ]
        ),
        .testTarget(
            name: "iDOShotTests",
            dependencies: ["iDOShotCore"],
            path: "Tests/iDOShotTests"
        )
    ]
)
