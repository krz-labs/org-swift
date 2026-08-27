// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "OrgSwift",
    platforms: [
        .macOS(.v13),
        .iOS(.v16)
    ],
    products: [
        .library(name: "OrgSwift", targets: ["OrgSwift"])
    ],
    targets: [
        .target(
            name: "OrgSwift",
            swiftSettings: [.enableUpcomingFeature("BareSlashRegexLiterals")]
        ),
        .testTarget(name: "OrgSwiftTests", dependencies: ["OrgSwift"])
    ]
)
