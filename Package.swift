// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "fdb-indexes",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        // Basic index layers (standard indexes)
        .library(name: "ScalarIndexLayer", targets: ["ScalarIndexLayer"]),
        .library(name: "AggregationIndexLayer", targets: ["AggregationIndexLayer"]),
        .library(name: "VersionIndexLayer", targets: ["VersionIndexLayer"]),

        // Advanced index layers (specialized indexes)
        .library(name: "VectorIndexLayer", targets: ["VectorIndexLayer"]),
        .library(name: "RankIndexLayer", targets: ["RankIndexLayer"]),
        .library(name: "SpatialIndexLayer", targets: ["SpatialIndexLayer"]),
        .library(name: "FullTextIndexLayer", targets: ["FullTextIndexLayer"]),
        .library(name: "PermutedIndexLayer", targets: ["PermutedIndexLayer"]),

        // All-in-one package
        .library(name: "FDBIndexes", targets: ["FDBIndexes"]),
    ],
    dependencies: [
        // fdb-runtime dependency (local path for development)
        .package(path: "../fdb-runtime"),
        // fdb-swift-bindings dependency (local path for development)
        .package(path: "../fdb-swift-bindings"),
        // swift-log for logging
        .package(url: "https://github.com/apple/swift-log.git", from: "1.0.0")
    ],
    targets: [
        // MARK: - Scalar Index Layer
        // Standard B-tree-like indexes for ordering and range queries
        .target(
            name: "ScalarIndexLayer",
            dependencies: [
                .product(name: "FDBModel", package: "fdb-runtime"),
                .product(name: "FDBCore", package: "fdb-runtime"),
                .product(name: "FDBIndexing", package: "fdb-runtime"),
                .product(name: "FoundationDB", package: "fdb-swift-bindings"),
            ],
            path: "Sources/ScalarIndexLayer",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),

        // MARK: - Aggregation Index Layer
        // COUNT, SUM, MIN, MAX, AVERAGE aggregation indexes
        .target(
            name: "AggregationIndexLayer",
            dependencies: [
                .product(name: "FDBModel", package: "fdb-runtime"),
                .product(name: "FDBCore", package: "fdb-runtime"),
                .product(name: "FDBIndexing", package: "fdb-runtime"),
                .product(name: "FoundationDB", package: "fdb-swift-bindings"),
            ],
            path: "Sources/AggregationIndexLayer",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),

        // MARK: - Version Index Layer
        // Version history tracking with retention strategies
        .target(
            name: "VersionIndexLayer",
            dependencies: [
                .product(name: "FDBModel", package: "fdb-runtime"),
                .product(name: "FDBCore", package: "fdb-runtime"),
                .product(name: "FDBIndexing", package: "fdb-runtime"),
                .product(name: "FoundationDB", package: "fdb-swift-bindings"),
            ],
            path: "Sources/VersionIndexLayer",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),

        // MARK: - Vector Index Layer
        // Advanced vector similarity search (Flat, HNSW, IVF)
        .target(
            name: "VectorIndexLayer",
            dependencies: [
                .product(name: "FDBModel", package: "fdb-runtime"),
                .product(name: "FDBCore", package: "fdb-runtime"),
                .product(name: "FDBIndexing", package: "fdb-runtime"),
                .product(name: "FoundationDB", package: "fdb-swift-bindings"),
                .product(name: "Logging", package: "swift-log"),
            ],
            path: "Sources/VectorIndexLayer",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),

        // MARK: - Rank Index Layer
        // Leaderboards and ranking queries using Range Tree
        .target(
            name: "RankIndexLayer",
            dependencies: [
                .product(name: "FDBModel", package: "fdb-runtime"),
                .product(name: "FDBCore", package: "fdb-runtime"),
                .product(name: "FDBIndexing", package: "fdb-runtime"),
                .product(name: "FoundationDB", package: "fdb-swift-bindings"),
            ],
            path: "Sources/RankIndexLayer",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),

        // MARK: - Spatial Index Layer
        // Geospatial queries (Geohash, S2, Morton)
        .target(
            name: "SpatialIndexLayer",
            dependencies: [
                .product(name: "FDBModel", package: "fdb-runtime"),
                .product(name: "FDBCore", package: "fdb-runtime"),
                .product(name: "FDBIndexing", package: "fdb-runtime"),
                .product(name: "FoundationDB", package: "fdb-swift-bindings"),
            ],
            path: "Sources/SpatialIndexLayer",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),

        // MARK: - Full-Text Index Layer
        // Full-text search with inverted index
        .target(
            name: "FullTextIndexLayer",
            dependencies: [
                .product(name: "FDBModel", package: "fdb-runtime"),
                .product(name: "FDBCore", package: "fdb-runtime"),
                .product(name: "FDBIndexing", package: "fdb-runtime"),
                .product(name: "FoundationDB", package: "fdb-swift-bindings"),
            ],
            path: "Sources/FullTextIndexLayer",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),

        // MARK: - Permuted Index Layer
        // Alternative field orderings for compound indexes
        .target(
            name: "PermutedIndexLayer",
            dependencies: [
                .product(name: "FDBModel", package: "fdb-runtime"),
                .product(name: "FDBCore", package: "fdb-runtime"),
                .product(name: "FDBIndexing", package: "fdb-runtime"),
                .product(name: "FoundationDB", package: "fdb-swift-bindings"),
            ],
            path: "Sources/PermutedIndexLayer",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),

        // MARK: - All-in-one
        .target(
            name: "FDBIndexes",
            dependencies: [
                "ScalarIndexLayer",
                "AggregationIndexLayer",
                "VersionIndexLayer",
                "VectorIndexLayer",
                "RankIndexLayer",
                "SpatialIndexLayer",
                "FullTextIndexLayer",
                "PermutedIndexLayer",
            ],
            path: "Sources/FDBIndexes",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),

        // MARK: - Tests
        // Shared test utilities
        .target(
            name: "TestShared",
            dependencies: [
                .product(name: "FDBModel", package: "fdb-runtime"),
                .product(name: "FDBCore", package: "fdb-runtime"),
                .product(name: "FDBIndexing", package: "fdb-runtime"),
                .product(name: "FoundationDB", package: "fdb-swift-bindings"),
            ],
            path: "Tests/Shared",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "ScalarIndexLayerTests",
            dependencies: ["ScalarIndexLayer", "TestShared"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .unsafeFlags(["-L/usr/local/lib"]),
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "/usr/local/lib"])
            ]
        ),
        .testTarget(
            name: "AggregationIndexLayerTests",
            dependencies: ["AggregationIndexLayer", "TestShared"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .unsafeFlags(["-L/usr/local/lib"]),
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "/usr/local/lib"])
            ]
        ),
        .testTarget(
            name: "VersionIndexLayerTests",
            dependencies: ["VersionIndexLayer", "TestShared"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .unsafeFlags(["-L/usr/local/lib"]),
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "/usr/local/lib"])
            ]
        ),
        .testTarget(
            name: "VectorIndexLayerTests",
            dependencies: ["VectorIndexLayer", "TestShared"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .unsafeFlags(["-L/usr/local/lib"]),
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "/usr/local/lib"])
            ]
        ),
        .testTarget(
            name: "RankIndexLayerTests",
            dependencies: ["RankIndexLayer", "TestShared"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .unsafeFlags(["-L/usr/local/lib"]),
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "/usr/local/lib"])
            ]
        ),
        .testTarget(
            name: "SpatialIndexLayerTests",
            dependencies: ["SpatialIndexLayer", "TestShared"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .unsafeFlags(["-L/usr/local/lib"]),
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "/usr/local/lib"])
            ]
        ),
        .testTarget(
            name: "FullTextIndexLayerTests",
            dependencies: ["FullTextIndexLayer", "TestShared"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .unsafeFlags(["-L/usr/local/lib"]),
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "/usr/local/lib"])
            ]
        ),
        .testTarget(
            name: "PermutedIndexLayerTests",
            dependencies: ["PermutedIndexLayer", "TestShared"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .unsafeFlags(["-L/usr/local/lib"]),
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "/usr/local/lib"])
            ]
        ),
    ]
)
