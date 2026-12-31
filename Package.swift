// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RelayTrack",
    platforms: [.iOS("15.1"), .macOS(.v12)],
    products: [.library(name: "RelayTrack", targets: ["RelayTrack"])],
    targets: [
        .target(name: "RelayTrack", resources: [.copy("PrivacyInfo.xcprivacy")]),
        .testTarget(name: "RelayTrackTests", dependencies: ["RelayTrack"], resources: [.copy("Fixtures")])
    ]
)
