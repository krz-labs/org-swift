// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "OrgSwift",
    platforms: [
        .macOS(.v13),
        .iOS(.v16)
    ],
    products: [
        .library(name: "OrgSwift", targets: ["OrgSwift"]),
        .library(name: "OrgSwiftUI", targets: ["OrgSwiftUI"])
    ],
    targets: [
        .target(
            name: "OrgSwift",
            swiftSettings: [.enableUpcomingFeature("BareSlashRegexLiterals")]
        ),
        .target(
            name: "OrgSwiftUI",
            dependencies: ["OrgSwift"],
            swiftSettings: [.enableUpcomingFeature("BareSlashRegexLiterals")]
        ),
        .executableTarget(name: "OrgSwiftBenchmark", dependencies: ["OrgSwift"]),
        .testTarget(name: "OrgSwiftTests", dependencies: ["OrgSwift"]),
        .testTarget(name: "OrgSwiftUITests", dependencies: ["OrgSwiftUI"])
    ]
)
