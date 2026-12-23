// swift-tools-version: 6.0
import PackageDescription

// The journal half of bebe: days, habits, photos, on-device search and iCloud sync.
// It stays in Swift 5 language mode; the app target around it uses Swift 6.
let package = Package(
    name: "BebeKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "BebeKit", targets: ["BebeKit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.6.0"),
        .package(url: "https://github.com/ntna141/Gemmbeddings", branch: "main"),
    ],
    targets: [
        .target(
            name: "BebeKit",
            dependencies: [
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "Gemmbeddings", package: "Gemmbeddings"),
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
