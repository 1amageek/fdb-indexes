# fdb-indexes

Modular index implementations for FoundationDB-based data layers.

## Overview

`fdb-indexes` provides pluggable index implementations that work with `fdb-runtime`. Each index type is packaged as a separate module, allowing applications to import only the indexes they need.

## Architecture

```
fdb-indexes/
├── ScalarIndexLayer      - Standard B-tree-like indexes for ordering and range queries
├── VectorIndexLayer      - Vector similarity search (HNSW, IVF, flat scan)
├── FullTextIndexLayer    - Full-text search with inverted indexes
└── AggregationIndexLayer - COUNT, SUM, MIN, MAX aggregation indexes
```

## Installation

### Swift Package Manager

Add `fdb-indexes` to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/example/fdb-runtime", from: "1.0.0"),
    .package(url: "https://github.com/example/fdb-indexes", from: "1.0.0"),
]

targets: [
    .target(
        name: "MyApp",
        dependencies: [
            .product(name: "FDBCore", package: "fdb-runtime"),
            .product(name: "FDBRuntime", package: "fdb-runtime"),

            // Import only the indexes you need
            .product(name: "ScalarIndexLayer", package: "fdb-indexes"),
            .product(name: "VectorIndexLayer", package: "fdb-indexes"),
        ]
    )
]
```

## Usage

### Basic Example

```swift
import FDBCore
import FDBRuntime
import ScalarIndexLayer
import VectorIndexLayer

@Persistable
struct Product {
    var id: Int64

    #Index<Product>([\.category], type: ScalarIndexKind())
    #Index<Product>([\.name], type: ScalarIndexKind(), unique: true)
    #Index<Product>(
        [\.embedding],
        type: VectorIndexKind(
            dimensions: 384,
            metric: .cosine,
            algorithm: .hnsw(HNSWParameters(m: 16, efConstruction: 200))
        )
    )

    var category: String
    var name: String
    var embedding: [Float32]
}
```

### Available Index Types

#### ScalarIndexLayer

Standard B-tree-like indexes for ordering and range queries.

```swift
import ScalarIndexLayer

#Index<User>([\.email], type: ScalarIndexKind(), unique: true)
#Index<Product>([\.category, \.price], type: ScalarIndexKind())
```

**Features**:
- Range queries (`WHERE price >= 100 AND price <= 500`)
- Ordering (`ORDER BY createdAt DESC`)
- Uniqueness constraints
- Composite indexes

#### VectorIndexLayer

Vector similarity search with multiple algorithms.

```swift
import VectorIndexLayer

// HNSW (Hierarchical Navigable Small World)
#Index<Product>(
    [\.embedding],
    type: VectorIndexKind(
        dimensions: 384,
        metric: .cosine,
        algorithm: .hnsw(HNSWParameters(m: 16, efConstruction: 200, efSearch: 100))
    )
)

// IVF (Inverted File Index)
#Index<Product>(
    [\.embedding],
    type: VectorIndexKind(
        dimensions: 768,
        metric: .euclidean,
        algorithm: .ivf(IVFParameters(nlist: 100, nprobe: 10))
    )
)

// Flat scan (exact search, no index structure)
#Index<Product>(
    [\.embedding],
    type: VectorIndexKind(dimensions: 128, metric: .dotProduct, algorithm: .flatScan)
)
```

**Features**:
- K-nearest neighbor search
- Multiple distance metrics (cosine, euclidean, dot product)
- Algorithm selection (HNSW, IVF, flat scan)
- Configurable parameters

#### FullTextIndexLayer

Full-text search with inverted indexes.

```swift
import FullTextIndexLayer

#Index<Article>(
    [\.content],
    type: FullTextIndexKind(language: "en", analyzer: .standard)
)

#Index<Article>(
    [\.title],
    type: FullTextIndexKind(language: "en", analyzer: .whitespace)
)
```

**Features**:
- Tokenization and stemming
- Language-specific analyzers
- Boolean queries (AND, OR, NOT)
- Phrase queries

#### AggregationIndexLayer

Pre-computed aggregations (COUNT, SUM, MIN, MAX).

```swift
import AggregationIndexLayer

// Count users by city
#Index<User>([\.city], type: CountIndexKind())

// Sum of sales amount by product category
#Index<Sale>([\.category, \.amount], type: SumIndexKind())

// Min/Max prices by product category
#Index<Product>([\.category, \.price], type: MinIndexKind())
#Index<Product>([\.category, \.price], type: MaxIndexKind())
```

**Features**:
- Incremental updates (atomic operations)
- Group-by support
- Efficient aggregation queries

## Third-Party Extensions

You can create custom index types by implementing the `IndexKind` protocol:

```swift
import FDBIndexing
import FoundationDB

public struct GeohashIndexKind: IndexKind {
    public static let identifier = "com.example.geohash"
    public static let subspaceStructure = SubspaceStructure.hierarchical

    public let precision: Int

    public init(precision: Int = 9) {
        self.precision = precision
    }

    public func makeIndexMaintainer<Item>(
        index: Index,
        subspace: Subspace
    ) throws -> any IndexMaintainer<Item> {
        return GeohashIndexMaintainer<Item>(
            index: index,
            precision: precision,
            subspace: subspace
        )
    }
}
```

## Platform Support

| Module | Platforms |
|--------|-----------|
| ScalarIndexLayer | macOS 15+, iOS 18+, tvOS 18+, watchOS 11+, visionOS 2+ |
| VectorIndexLayer | macOS 15+, iOS 18+, tvOS 18+, watchOS 11+, visionOS 2+ |
| FullTextIndexLayer | macOS 15+, iOS 18+, tvOS 18+, watchOS 11+, visionOS 2+ |
| AggregationIndexLayer | macOS 15+, iOS 18+, tvOS 18+, watchOS 11+, visionOS 2+ |

**Note**: IndexMaintainer implementations require FoundationDB and are server-only (macOS/Linux).

## License

[License information]

## Related Projects

- [fdb-runtime](https://github.com/example/fdb-runtime) - Core runtime and protocols
- [fdb-record-layer](https://github.com/example/fdb-record-layer) - Record/RDB layer
- [fdb-document-layer](https://github.com/example/fdb-document-layer) - Document store layer
