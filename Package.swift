// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "OrgSwift",
    platforms: [
        .macOS(.v26),
        .iOS(.v26)
    ],
    products: [
        .library(name: "OrgSwift", targets: ["OrgSwift"]),
        .library(name: "OrgSwiftUI", targets: ["OrgSwiftUI"])
    ],
    dependencies: [
        .package(url: "https://github.com/krz-labs/orgstar.git", revision: "b68d8a88f8356e4672c592f41f8acc821671dd1c")
    ],
    targets: [
        .target(
            name: "OrgSwift",
            dependencies: [.product(name: "OrgSyntax", package: "orgstar")]
        ),
        .target(
            name: "OrgSwiftUI",
            dependencies: ["OrgSwift"]
        ),
        .executableTarget(name: "OrgSwiftBenchmark", dependencies: ["OrgSwift"]),
        .testTarget(name: "OrgSwiftTests", dependencies: ["OrgSwift", .product(name: "OrgSyntax", package: "orgstar")]),
        .testTarget(name: "OrgSwiftUITests", dependencies: ["OrgSwiftUI"])
    ]
)
