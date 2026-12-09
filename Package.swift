// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "OrgSwift",
    platforms: [
        .macOS(.v26),
        .iOS(.v26)
    ],
    products: [
        .library(name: "OrgSyntax", targets: ["OrgSyntax"]),
        .library(name: "OrgSwift", targets: ["OrgSwift"]),
        .library(name: "OrgSwiftUI", targets: ["OrgSwiftUI"])
    ],
    targets: [
        .target(name: "OrgSyntax"),
        .target(
            name: "OrgSwift",
            dependencies: ["OrgSyntax"]
        ),
        .target(
            name: "OrgSwiftUI",
            dependencies: ["OrgSwift"]
        ),
        .executableTarget(name: "OrgSwiftBenchmark", dependencies: ["OrgSwift"]),
        .testTarget(name: "OrgSyntaxTests", dependencies: ["OrgSyntax"]),
        .testTarget(name: "OrgSwiftTests", dependencies: ["OrgSwift", "OrgSyntax"]),
        .testTarget(name: "OrgSwiftUITests", dependencies: ["OrgSwiftUI"])
    ]
)
