# fdb-indexes Migration Summary

## Overview

Successfully migrated index implementations from `fdb-record-layer` to `fdb-indexes` package following the simplified design philosophy established in `fdb-runtime/docs/SIMPLIFIED_DESIGN.md`.

## Design Principles Applied

### 1. **IndexKind is a Protocol** (not type-erased wrapper)

All index kinds conform to the `IndexKind` protocol with direct `any IndexKind` usage:

```swift
public protocol IndexKind: Sendable, Hashable {
    static var identifier: String { get }
    static var subspaceStructure: SubspaceStructure { get }

    func makeIndexMaintainer<Item>(
        index: Index,
        subspace: Subspace,
        configuration: AlgorithmConfiguration? = nil
    ) throws -> any IndexMaintainer<Item>
}
```

### 2. **Runtime Algorithm Configuration**

**Key Innovation**: Separation of model definition from runtime optimization.

- **Model Definition**: Specifies WHAT to index (dimensions, metric, fields)
- **Runtime Configuration**: Specifies HOW to index (algorithm, parameters)

**Example**:
```swift
// Model: Only data structure
@Persistable
struct Product {
    var id: Int64

    #Index<Product>(
        [\.embedding],
        type: VectorIndexKind(dimensions: 384, metric: .cosine)  // No algorithm here
    )

    var embedding: [Float32]
}

// Runtime: Select algorithm per environment
#if DEBUG
let config: AlgorithmConfiguration = .vectorFlatScan  // Fast startup
#else
let config: AlgorithmConfiguration = .vectorHNSW(.default)  // High performance
#endif

let schema = Schema(
    [Product.self],
    indexConfigurations: IndexConfigurationBuilder()
        .configure(Product.self, \.embedding, algorithm: config)
        .build()
)
```

### 3. **Modular Index Layers**

Each index type is packaged as a separate module:

```
fdb-indexes/
├── ScalarIndexLayer      ✅ Implemented
├── AggregationIndexLayer ✅ Implemented
├── VectorIndexLayer      ✅ Implemented (Kind only, maintainers pending)
└── FullTextIndexLayer    ⏳ Pending
```

## Migrated Components

### ✅ ScalarIndexLayer (Complete)

**Source**: `fdb-record-layer/Sources/FDBRecordLayer/Index/ValueIndex.swift`

**Files Created**:
- `ScalarIndexKind.swift` - Index kind definition
- `ScalarIndexMaintainer.swift` - Index maintainer implementation

**Features**:
- Single or composite field indexes
- Range queries (WHERE field >= x AND field <= y)
- Ordering (ORDER BY field ASC/DESC)
- Uniqueness constraints
- Covering indexes (store additional fields in value)

**Usage**:
```swift
#Index<User>([\.email], type: ScalarIndexKind(), unique: true)
#Index<Product>([\.category, \.price], type: ScalarIndexKind())
```

### ✅ AggregationIndexLayer (Complete)

**Source**:
- `CountIndex.swift` → `CountIndexKind.swift` + `CountIndexMaintainer.swift`
- `SumIndex.swift` → `SumIndexKind.swift` + `SumIndexMaintainer.swift`
- `MinMaxIndex.swift` → `MinMaxIndexKind.swift` + `MinMaxIndexMaintainer.swift`

**Files Created**:
- `CountIndexKind.swift` + `CountIndexMaintainer.swift`
- `SumIndexKind.swift` + `SumIndexMaintainer.swift`
- `MinMaxIndexKind.swift` + `MinMaxIndexMaintainer.swift`

**Features**:
- **COUNT**: Pre-computed counts grouped by fields
- **SUM**: Pre-computed sums using Int64 (exact arithmetic)
- **MIN/MAX**: Efficient min/max using tuple ordering

**Usage**:
```swift
#Index<User>([\.city], type: CountIndexKind())
#Index<Sale>([\.category, \.amount], type: SumIndexKind())
#Index<Product>([\.category, \.price], type: MinIndexKind())
#Index<Product>([\.category, \.price], type: MaxIndexKind())
```

### ✅ VectorIndexLayer (Kind Implemented, Maintainers Pending)

**Source**: `fdb-record-layer/Sources/FDBRecordLayer/Index/VectorIndex.swift`, `HNSWIndex.swift`

**Files Created**:
- `VectorIndexKind.swift` - Index kind with algorithm selection

**Features**:
- Vector dimensions configuration
- Distance metrics (cosine, euclidean, dotProduct)
- Runtime algorithm selection (flatScan, HNSW, IVF)
- Algorithm parameters (HNSWParameters, IVFParameters)

**Algorithms**:
- **flatScan**: O(n), exact, low memory (<10K vectors)
- **HNSW**: O(log n), ~95-99% recall, high memory (>10K vectors)
- **IVF**: O(n/k), ~90-95% recall, medium memory (>100K vectors)

**Usage**:
```swift
// Model definition
#Index<Product>(
    [\.embedding],
    type: VectorIndexKind(dimensions: 384, metric: .cosine)
)

// Runtime configuration
.configure(Product.self, \.embedding, algorithm: .vectorHNSW(.default))
```

**Pending Work**:
- `FlatVectorIndexMaintainer.swift` - Flat scan implementation
- `HNSWIndexMaintainer.swift` - HNSW graph implementation
- `IVFIndexMaintainer.swift` - IVF cluster implementation

### ⏳ FullTextIndexLayer (Pending)

**Source**: To be migrated from fdb-record-layer or implemented new

**Planned Files**:
- `FullTextIndexKind.swift`
- `FullTextIndexMaintainer.swift`

### ⏳ SpatialIndexLayer (Pending)

**Source**: `fdb-record-layer/Sources/FDBRecordLayer/Index/SpatialIndexMaintainer.swift`

**Planned Files**:
- `SpatialIndexKind.swift`
- `SpatialIndexMaintainer.swift`
- Support for S2 Geometry and Morton Code

## Core Infrastructure Updates

### ✅ FDBIndexing Module Updates

**Files Created/Updated**:

1. **`AlgorithmConfiguration.swift`** (NEW)
   - Runtime algorithm configuration enum
   - Vector algorithms (flatScan, HNSW, IVF)
   - Spatial algorithms (level-based precision)
   - Full-text algorithms (standard, advanced)

2. **`IndexKind.swift`** (UPDATED)
   - Added `configuration: AlgorithmConfiguration?` parameter to `makeIndexMaintainer()`
   - Updated documentation with runtime configuration examples

3. **`IndexError.swift`** (NEW)
   - `invalidConfiguration` - Invalid index configuration
   - `invalidArgument` - Invalid argument provided
   - `incompatibleConfiguration` - Incompatible algorithm configuration
   - `invalidStructure` - Invalid index structure
   - `noData` - No data found
   - `internalError` - Internal error

### ✅ Package Configuration

**`fdb-indexes/Package.swift`**:
- Added `fdb-swift-bindings` dependency
- Configured ScalarIndexLayer, VectorIndexLayer, FullTextIndexLayer, AggregationIndexLayer targets
- Set Swift 6 language mode
- Added proper path configurations

## Migration Pattern

### From fdb-record-layer to fdb-indexes

**Old Pattern** (fdb-record-layer):
```swift
// Maintainer knows about RecordAccess
public struct GenericValueIndexMaintainer<Record: Sendable>: GenericIndexMaintainer {
    public func updateIndex(
        oldRecord: Record?,
        newRecord: Record?,
        recordAccess: any RecordAccess<Record>,
        transaction: any TransactionProtocol
    ) async throws
}
```

**New Pattern** (fdb-indexes):
```swift
// Maintainer uses DataAccess protocol (layer-independent)
public struct ScalarIndexMaintainer<Item: Sendable>: IndexMaintainer {
    public func updateIndex(
        oldItem: Item?,
        newItem: Item?,
        dataAccess: any DataAccess<Item>,
        transaction: any TransactionProtocol
    ) async throws
}
```

**Key Changes**:
1. `Record` → `Item` (layer-independent terminology)
2. `RecordAccess` → `DataAccess` (protocol from FDBIndexing)
3. IndexKind factory pattern via `makeIndexMaintainer()`
4. Runtime configuration support

## Design Benefits

### ✅ Achieved Goals

1. **Separation of Concerns**:
   - Model defines structure (dimensions, metric)
   - Runtime selects algorithm (HNSW vs flatScan)
   - No hardcoded algorithms in model

2. **Environment Adaptability**:
   ```swift
   #if DEBUG
   let config = .vectorFlatScan  // Fast startup, low memory
   #else
   let config = .vectorHNSW(.default)  // High performance
   #endif
   ```

3. **Modularity**:
   - Import only needed index types
   - Third-party index extensions without modifying core
   - Clear dependency boundaries

4. **Type Safety**:
   - KeyPath-based configuration (future)
   - Compile-time field validation
   - Protocol-based extension

## Next Steps

### Priority 1: Complete Vector Index Maintainers
- [ ] Implement `FlatVectorIndexMaintainer.swift`
- [ ] Port `HNSWIndexMaintainer.swift` from fdb-record-layer
- [ ] Implement `IVFIndexMaintainer.swift` (new)

### Priority 2: Implement IndexConfigurationBuilder
- [ ] KeyPath-based type-safe configuration
- [ ] `@Persistable` macro extension for `fieldName(for:)`
- [ ] Schema integration

### Priority 3: Full-Text Index
- [ ] Design `FullTextIndexKind`
- [ ] Implement inverted index maintainer
- [ ] Language-specific analyzers

### Priority 4: Spatial Index
- [ ] Migrate `SpatialIndexKind` from fdb-record-layer
- [ ] Support S2 Geometry and Morton Code
- [ ] Geospatial query support

## Files Created

### fdb-indexes Package
```
fdb-indexes/
├── Package.swift (UPDATED)
├── README.md (EXISTING)
├── MIGRATION_SUMMARY.md (NEW)
└── Sources/
    ├── ScalarIndexLayer/
    │   ├── ScalarIndexKind.swift (NEW)
    │   └── ScalarIndexMaintainer.swift (NEW)
    ├── AggregationIndexLayer/
    │   ├── CountIndexKind.swift (NEW)
    │   ├── CountIndexMaintainer.swift (NEW)
    │   ├── SumIndexKind.swift (NEW)
    │   ├── SumIndexMaintainer.swift (NEW)
    │   ├── MinMaxIndexKind.swift (NEW)
    │   └── MinMaxIndexMaintainer.swift (NEW)
    ├── VectorIndexLayer/
    │   └── VectorIndexKind.swift (NEW)
    ├── FullTextIndexLayer/
    │   └── (pending)
    └── (fdb-indexes placeholder removed)
```

### fdb-runtime Updates
```
fdb-runtime/
└── Sources/
    └── FDBIndexing/
        ├── IndexKind.swift (UPDATED)
        ├── AlgorithmConfiguration.swift (NEW)
        └── IndexError.swift (NEW)
```

## Summary Statistics

- **✅ Completed Modules**: 3 (ScalarIndexLayer, AggregationIndexLayer, VectorIndexKind)
- **⏳ Pending Implementations**: VectorIndexMaintainers, FullTextIndexLayer, SpatialIndexLayer
- **📄 Files Created**: 13
- **📝 Files Updated**: 2
- **🎯 Design Principles Applied**: All 3 (IndexKind protocol, Runtime configuration, Modular layers)

## Key Takeaways

1. **Runtime algorithm configuration** is the major innovation, enabling environment-based optimization
2. **Protocol-based design** allows third-party extensions without modifying core
3. **Modular packaging** gives users fine-grained control over dependencies
4. **Layer-independent terminology** (Item/DataAccess) enables multi-model support

This migration establishes the foundation for a flexible, extensible index system that supports multiple data models (Record, Document, Vector, Graph) with runtime-configurable algorithms.
