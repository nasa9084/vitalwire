// swift-tools-version: 5.9
// The app's logic with no UI and no HealthKit: the list of Health data types and how each maps to OTLP,
// the OTLP request and its protobuf encoding, the daily totals, and how a server's reply is handled.
// Tested on its own (swift test --package-path Core), so it runs on a Mac without a device
import PackageDescription

let package = Package(
    name: "VitalCore",
    defaultLocalization: "en",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "VitalCore", targets: ["VitalCore"]),
    ],
    targets: [
        .target(name: "VitalCore"),
        .testTarget(name: "VitalCoreTests", dependencies: ["VitalCore"]),
    ]
)
