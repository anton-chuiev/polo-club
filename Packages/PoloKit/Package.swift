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
            targets: ["PoloDomain", "PoloSecurity"]
        ),
    ],
    targets: [
        .target(name: "PoloDomain"),
        .target(
            name: "PoloSecurity",
            dependencies: ["PoloDomain"]
        ),
        .testTarget(
            name: "PoloSecurityTests",
            dependencies: ["PoloSecurity", "PoloDomain"]
        ),
    ]
)
