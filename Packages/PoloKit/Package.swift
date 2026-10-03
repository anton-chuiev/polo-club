// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "PoloKit",
    platforms: [.iOS(.v17)],
    products: [
        // One umbrella product: the Xcode project links `PoloKit` once,
        // apps import the individual modules they need.
        .library(
            name: "PoloKit",
            targets: ["PoloDomain", "PoloSecurity", "PoloData", "PoloMockServer", "PoloDesign"]
        ),
    ],
    targets: [
        .target(name: "PoloDomain"),
        .target(
            name: "PoloSecurity",
            dependencies: ["PoloDomain"]
        ),
        .target(
            name: "PoloData",
            dependencies: ["PoloDomain", "PoloSecurity"]
        ),
        .target(
            name: "PoloMockServer",
            dependencies: ["PoloDomain", "PoloSecurity", "PoloData"],
            resources: [.process("Resources")]
        ),
        // No dependencies yet: components take plain values, so nothing needs PoloDomain.
        .target(name: "PoloDesign"),
        .testTarget(
            name: "PoloDomainTests",
            dependencies: ["PoloDomain"]
        ),
        .testTarget(
            name: "PoloSecurityTests",
            dependencies: ["PoloSecurity", "PoloDomain"]
        ),
        .testTarget(
            name: "PoloDataTests",
            dependencies: ["PoloData", "PoloMockServer", "PoloSecurity", "PoloDomain"]
        ),
        .testTarget(
            name: "PoloMockServerTests",
            dependencies: ["PoloMockServer", "PoloData", "PoloSecurity", "PoloDomain"]
        ),
    ]
)
