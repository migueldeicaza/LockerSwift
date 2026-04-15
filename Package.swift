// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Locker",
    platforms: [
        .macOS(.v14),
    ],
    dependencies: [
        // Vapor web framework
        .package(url: "https://github.com/vapor/vapor.git", from: "4.110.0"),
        // Fluent ORM + database drivers
        .package(url: "https://github.com/vapor/fluent.git", from: "4.12.0"),
        .package(url: "https://github.com/vapor/fluent-postgres-driver.git", from: "2.10.0"),
        .package(url: "https://github.com/vapor/fluent-sqlite-driver.git", from: "4.8.0"),
        // Leaf templating engine
        .package(url: "https://github.com/vapor/leaf.git", from: "4.4.0"),
        // Swift Crypto (AES-256-GCM, HMAC-SHA256)
        .package(url: "https://github.com/apple/swift-crypto.git", from: "3.10.0"),
        // Soto AWS SDK (S3/R2 storage)
        .package(url: "https://github.com/soto-project/soto.git", from: "7.5.0"),
        // VirtualBash — sandboxed bash interpreter
        .package(path: "/Users/miguel/cvs/bash/VirtualBash"),
    ],
    targets: [
        // ── Libraries ─────────────────────────────────────────────────────
        .target(
            name: "LockerCore",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto"),
            ]
        ),
        .target(
            name: "LockerDatabase",
            dependencies: [
                .product(name: "Fluent", package: "fluent"),
                .product(name: "FluentPostgresDriver", package: "fluent-postgres-driver"),
                .product(name: "Vapor", package: "vapor"),
                "LockerCore",
            ]
        ),
        .target(
            name: "LockerStorage",
            dependencies: [
                .product(name: "SotoS3", package: "soto"),
                .product(name: "Crypto", package: "swift-crypto"),
                "LockerCore",
            ]
        ),
        .target(
            name: "LockerAI",
            dependencies: []
        ),
        .target(
            name: "LockerEmail",
            dependencies: [
                .product(name: "Vapor", package: "vapor"),
                "LockerCore",
            ]
        ),
        .target(
            name: "LockerS3API",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "Vapor", package: "vapor"),
                "LockerCore",
                "LockerDatabase",
                "LockerStorage",
            ]
        ),
        .target(
            name: "LockerPlugins",
            dependencies: [
                .product(name: "Vapor", package: "vapor"),
                .product(name: "Fluent", package: "fluent"),
                "LockerCore",
                "LockerDatabase",
                "LockerStorage",
            ]
        ),

        // ── Main Application ──────────────────────────────────────────────
        .executableTarget(
            name: "App",
            dependencies: [
                .product(name: "Vapor", package: "vapor"),
                .product(name: "Fluent", package: "fluent"),
                .product(name: "FluentPostgresDriver", package: "fluent-postgres-driver"),
                .product(name: "FluentSQLiteDriver", package: "fluent-sqlite-driver"),
                .product(name: "Leaf", package: "leaf"),
                .product(name: "Crypto", package: "swift-crypto"),
                "LockerCore",
                "LockerDatabase",
                "LockerStorage",
                "LockerEmail",
                "LockerAI",
                "LockerS3API",
                "LockerPlugins",
                .product(name: "VirtualBash", package: "VirtualBash"),
            ],
            resources: [
                .copy("Resources/Views"),
                .copy("Resources/Public"),
            ]
        ),

        // ── Tests ─────────────────────────────────────────────────────────
        .testTarget(
            name: "AppTests",
            dependencies: [
                "App",
                .product(name: "XCTVapor", package: "vapor"),
            ]
        ),
        .testTarget(
            name: "LockerCoreTests",
            dependencies: ["LockerCore"]
        ),
        .testTarget(
            name: "LockerDatabaseTests",
            dependencies: [
                "LockerDatabase",
                .product(name: "Fluent", package: "fluent"),
            ]
        ),
        .testTarget(
            name: "LockerStorageTests",
            dependencies: ["LockerStorage"]
        ),
    ]
)
