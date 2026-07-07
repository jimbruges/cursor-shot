// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "TrackingScreenRecorder",
    platforms: [
        .macOS(.v15)
    ],
    targets: [
        .executableTarget(
            name: "TrackingScreenRecorder",
            path: "Sources/TrackingScreenRecorder",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ],
            linkerSettings: [
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
            ]
        )
    ]
)
