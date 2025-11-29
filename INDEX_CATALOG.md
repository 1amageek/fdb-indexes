# Index Catalog - fdb-indexes

Complete catalog of all index types available in fdb-indexes package.

## Overview

fdb-indexes provides modular, extensible index implementations for FoundationDB-based data layers. Each index type is packaged as a separate module following the IndexKind protocol pattern.

## Index Modules

### ✅ ScalarIndexLayer

**Purpose**: Standard B-tree-like indexes for ordering and range queries

**Features**:
- Single or composite field indexes
- Range queries (`WHERE price >= 100 AND price <= 500`)
- Ordering (`ORDER BY createdAt DESC`)
- Uniqueness constraints
- Covering indexes (store additional fields in value)

**Index Structure**:
```
Key: [indexSubspace][value1][value2]...[primaryKey]
Value: '' (empty) or Tuple(coveringFields...)
```

**Usage**:
```swift
import ScalarIndexLayer

@Persistable
struct User {
    var id: Int64

    #Index<User>([\.email], type: ScalarIndexKind(), unique: true)
    #Index<User>([\.city, \.age], type: ScalarIndexKind())

    var email: String
    var city: String
    var age: Int
}
```

**Performance**:
- Insert/Update: O(log n)
- Range Query: O(log n + k) where k = results
- Point Lookup: O(log n)

---

### ✅ AggregationIndexLayer

**Purpose**: Pre-computed aggregations (COUNT, SUM, MIN, MAX, AVERAGE)

#### CountIndexKind

**Features**:
- Pre-computed counts grouped by fields
- Atomic increment/decrement operations
- O(1) count queries

**Index Structure**:
```
Key: [indexSubspace][groupValue1]...
Value: Int64 (count)
```

**Usage**:
```swift
import AggregationIndexLayer

#Index<User>([\.city], type: CountIndexKind())
// Query: How many users in Tokyo? → O(1) lookup
```

#### SumIndexKind

**Features**:
- Pre-computed sums using Int64 (exact arithmetic)
- Atomic add/subtract operations
- Group-by support

**Index Structure**:
```
Key: [indexSubspace][groupValue1]...
Value: Int64 (sum)
```

**Usage**:
```swift
#Index<Sale>([\.category, \.amount], type: SumIndexKind())
// Query: Total sales for electronics? → O(1) lookup
```

**Important**: Use Int64 for monetary values (e.g., cents not dollars)

#### MinIndexKind & MaxIndexKind

**Features**:
- Efficient min/max using tuple ordering
- O(1) min/max queries via range scan
- Group-by support

**Index Structure**:
```
Key: [indexSubspace][groupValue1]...[value][primaryKey]
Value: '' (empty)
```

**Usage**:
```swift
#Index<Product>([\.category, \.price], type: MinIndexKind())
#Index<Product>([\.category, \.price], type: MaxIndexKind())
// Query: Cheapest/most expensive product in category? → O(1)
```

#### AverageIndexKind

**Features**:
- Maintains both sum and count for exact average
- Atomic operations for concurrent updates
- Use Int64 * 100 for decimal precision

**Index Structure**:
```
Key: [indexSubspace][groupValue1]...[\"sum\"]
Value: Int64 (sum)

Key: [indexSubspace][groupValue1]...[\"count\"]
Value: Int64 (count)
```

**Usage**:
```swift
#Index<Review>([\.productID, \.rating], type: AverageIndexKind())
// Store rating * 100 (e.g., 4.5 stars = 450)
// Query: Average rating? → sum/count
```

---

### ✅ VectorIndexLayer

**Purpose**: Vector similarity search for embeddings and high-dimensional data

**Features**:
- K-nearest neighbor (k-NN) search
- Multiple distance metrics (cosine, euclidean, dotProduct)
- Runtime algorithm selection (flatScan, HNSW, IVF)
- Configurable dimensions and parameters

**Distance Metrics**:
- `.cosine`: Best for normalized vectors, text embeddings
- `.euclidean`: Best for spatial data, unnormalized vectors
- `.dotProduct`: Best for maximum inner product search

#### VectorIndexKind

**Model Definition** (data structure only):
```swift
import VectorIndexLayer

@Persistable
struct Product {
    var id: Int64

    #Index<Product>(
        [\.embedding],
        type: VectorIndexKind(dimensions: 384, metric: .cosine)
    )

    var embedding: [Float32]
}
```

**Runtime Configuration** (algorithm selection):
```swift
// Development: Fast startup, low memory
#if DEBUG
let config: AlgorithmConfiguration = .vectorFlatScan
#else
// Production: High performance
let config: AlgorithmConfiguration = .vectorHNSW(.default)
#endif

let schema = Schema(
    [Product.self],
    indexConfigurations: IndexConfigurationBuilder()
        .configure(Product.self, \.embedding, algorithm: config)
        .build()
)
```

#### Algorithm Options

**flatScan** (Implemented):
- Time: O(n)
- Memory: O(n * d)
- Recall: 100% (exact)
- Best for: <10K vectors, development

**HNSW** (Pending):
- Time: O(log n)
- Memory: O(n * d + n * M * log(n))
- Recall: ~95-99%
- Best for: >10K vectors, production

**IVF** (Pending):
- Time: O(n/k + k)
- Memory: O(n * d + k * d)
- Recall: ~90-95%
- Best for: >100K vectors

**Usage**:
```swift
// Search for 10 nearest neighbors
let results = try await maintainer.search(
    queryVector: embedding,
    k: 10,
    transaction: transaction
)
```

---

### ✅ VersionIndexLayer

**Purpose**: Version history tracking for time-travel queries and audit trails

**Features**:
- Track item snapshots at each version
- FDB versionstamps for monotonic ordering
- Configurable retention strategies
- Point-in-time queries
- Rollback support

**Retention Strategies**:
- `.keepAll`: Unlimited history
- `.keepLast(n)`: Keep only last N versions
- `.keepForDuration(seconds)`: Time-based retention

**Index Structure**:
```
Key: [indexSubspace][primaryKey][versionstamp]
Value: Data (item snapshot)
```

**Usage**:
```swift
import VersionIndexLayer

@Persistable
struct Document {
    var id: UUID

    #Index<Document>([\.id], type: VersionIndexKind(strategy: .keepLast(10)))

    var title: String
    var content: String
}

// Query version history
let history = try await maintainer.getVersionHistory(
    primaryKey: [documentID],
    limit: 5,
    transaction: transaction
)
```

**Versionstamp**: 10-byte value from FDB
- 8 bytes: commit version (globally unique, monotonic)
- 2 bytes: batch order

---

### ✅ RankIndexLayer

**Purpose**: Leaderboards and ranking queries

**Features**:
- Top-K queries (leaderboards)
- Rank lookup (what's my rank?)
- Percentile calculations (95th percentile)
- Count queries (how many above/below score?)

**Algorithm**: Range Tree (simplified version)
- Note: Full Range Tree with hierarchical buckets pending

**Index Structure**:
```
Key: [indexSubspace][\"scores\"][score][primaryKey]
Value: '' (empty)
```

**Usage**:
```swift
import RankIndexLayer

@Persistable
struct Player {
    var id: UUID

    #Index<Player>([\.score], type: RankIndexKind(bucketSize: 100))

    var score: Int64
    var name: String
}

// Top 10 players
let topPlayers = try await maintainer.getTopK(k: 10, transaction: transaction)

// Get player rank
let rank = try await maintainer.getRank(score: playerScore, transaction: transaction)
```

**Performance** (simplified implementation):
- Top-K: O(log n + k)
- Rank lookup: O(n) *
- Count: O(n) *

\* Full Range Tree implementation would be O(log n)

---

### ⏳ FullTextIndexLayer (Pending)

**Purpose**: Full-text search with inverted indexes

**Planned Features**:
- Tokenization and stemming
- Language-specific analyzers
- Boolean queries (AND, OR, NOT)
- Phrase queries

**Planned Usage**:
```swift
#Index<Article>(
    [\.content],
    type: FullTextIndexKind(language: "en", analyzer: .standard)
)
```

---

### ⏳ SpatialIndexLayer (Pending)

**Purpose**: Geospatial indexing for location-based queries

**Planned Features**:
- S2 Geometry encoding (Hilbert curve on sphere)
- Morton Code encoding (Z-order curve)
- Radius queries
- Bounding box queries

**Planned Usage**:
```swift
#Index<Location>(
    [\.latitude, \.longitude],
    type: SpatialIndexKind(type: .s2(level: 15))
)
```

---

## Runtime Algorithm Configuration

**Design Principle**: Separate model definition from runtime optimization

### Model Definition (What to index)
```swift
@Persistable
struct Product {
    var id: Int64

    // Only specify data structure
    #Index<Product>([\.embedding], type: VectorIndexKind(dimensions: 384, metric: .cosine))

    var embedding: [Float32]
}
```

### Runtime Configuration (How to index)
```swift
// Environment-based selection
#if DEBUG
let vectorAlgo: AlgorithmConfiguration = .vectorFlatScan  // Fast startup
#else
let vectorAlgo: AlgorithmConfiguration = .vectorHNSW(.default)  // High performance
#endif

// Configure via IndexConfigurationBuilder
let schema = Schema(
    [Product.self],
    indexConfigurations: IndexConfigurationBuilder()
        .configure(Product.self, \.embedding, algorithm: vectorAlgo)
        .build()
)
```

### AlgorithmConfiguration Options

**Vector Algorithms**:
- `.vectorFlatScan` - Exact search, O(n)
- `.vectorHNSW(HNSWParameters)` - Approximate, O(log n)
- `.vectorIVF(IVFParameters)` - Approximate, O(n/k)

**Spatial Algorithms**:
- `.spatial(level: Int)` - S2/Morton precision level

**Full-Text Algorithms**:
- `.fullTextStandard` - Basic tokenization
- `.fullTextAdvanced(stemming: Bool, stopwords: [String])` - Advanced analysis

---

## Package Structure

```
fdb-indexes/
├── Package.swift
├── README.md
├── INDEX_CATALOG.md (this file)
├── MIGRATION_SUMMARY.md
└── Sources/
    ├── ScalarIndexLayer/
    │   ├── ScalarIndexKind.swift ✅
    │   └── ScalarIndexMaintainer.swift ✅
    ├── AggregationIndexLayer/
    │   ├── CountIndexKind.swift ✅
    │   ├── CountIndexMaintainer.swift ✅
    │   ├── SumIndexKind.swift ✅
    │   ├── SumIndexMaintainer.swift ✅
    │   ├── MinMaxIndexKind.swift ✅
    │   ├── MinMaxIndexMaintainer.swift ✅
    │   ├── AverageIndexKind.swift ✅
    │   └── AverageIndexMaintainer.swift ✅
    ├── VectorIndexLayer/
    │   ├── VectorIndexKind.swift ✅
    │   ├── FlatVectorIndexMaintainer.swift ✅
    │   ├── HNSWIndexMaintainer.swift ⏳
    │   └── IVFIndexMaintainer.swift ⏳
    ├── VersionIndexLayer/
    │   ├── VersionIndexKind.swift ✅
    │   └── VersionIndexMaintainer.swift ✅
    ├── RankIndexLayer/
    │   ├── RankIndexKind.swift ✅
    │   └── RankIndexMaintainer.swift ✅
    ├── FullTextIndexLayer/ ⏳
    └── SpatialIndexLayer/ ⏳
```

## Installation

Add to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/example/fdb-indexes", from: "1.0.0"),
]

targets: [
    .target(
        name: "MyApp",
        dependencies: [
            // Import only what you need
            .product(name: "ScalarIndexLayer", package: "fdb-indexes"),
            .product(name: "AggregationIndexLayer", package: "fdb-indexes"),
            .product(name: "VectorIndexLayer", package: "fdb-indexes"),
        ]
    )
]
```

## Implemented vs Pending

| Module | Status | Files |
|--------|--------|-------|
| ScalarIndexLayer | ✅ Complete | 2/2 |
| AggregationIndexLayer | ✅ Complete | 8/8 |
| VectorIndexLayer | ✅ Complete | 3/3 (Kind + FlatScan + HNSW) |
| VersionIndexLayer | ✅ Complete | 2/2 |
| RankIndexLayer | ✅ Complete | 2/2 |
| SpatialIndexLayer | ✅ Complete | 5/5 (Kind + Maintainer + Geohash + MortonCode + S2) |
| FullTextIndexLayer | ⏳ Pending | 0/2 |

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
        subspace: Subspace,
        configuration: AlgorithmConfiguration? = nil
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

All modules support:
- macOS 15+
- iOS 18+
- tvOS 18+
- watchOS 11+
- visionOS 2+

**Note**: IndexMaintainer implementations require FoundationDB and are server-only (macOS/Linux).

## License

[License information]

## Related Projects

- [fdb-runtime](https://github.com/example/fdb-runtime) - Core runtime and protocols
- [fdb-record-layer](https://github.com/example/fdb-record-layer) - Record/RDB layer
- [fdb-document-layer](https://github.com/example/fdb-document-layer) - Document store layer
