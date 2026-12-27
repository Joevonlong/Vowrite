// swift-tools-version: 5.10
import PackageDescription

// Offline harness for the exact delivery code compiled into both iOS targets.
let package = Package(
    name: "RecordingDelivery",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../VowriteKit")],
    targets: [
        .target(name: "RecordingDelivery", dependencies: ["VowriteKit"],
                path: "Sources/Services", exclude: ["BackgroundRecordingService.swift"]),
        .testTarget(name: "RecordingDeliveryTests", dependencies: ["RecordingDelivery", "VowriteKit"])
    ]
)
