# Complete Migration Status - fdb-record-layer to fdb-indexes

This document tracks the complete migration of all index implementations from `fdb-record-layer/Sources/FDBRecordLayer/Index/` to `fdb-indexes`.

## Source Files Inventory (25 files total)

| # | Source File | Status | Target Location | Notes |
|---|-------------|--------|----------------|-------|
| 1 | ValueIndex.swift | ✅ Complete | ScalarIndexLayer/ | Migrated as ScalarIndexKind + ScalarIndexMaintainer |
| 2 | CountIndex.swift | ✅ Complete | AggregationIndexLayer/ | Migrated as CountIndexKind + CountIndexMaintainer |
| 3 | SumIndex.swift | ✅ Complete | AggregationIndexLayer/ | Migrated as SumIndexKind + SumIndexMaintainer |
| 4 | MinMaxIndex.swift | ✅ Complete | AggregationIndexLayer/ | Migrated as MinMaxIndexKind + MinMaxIndexMaintainer |
| 5 | AverageIndexMaintainer.swift | ✅ Complete | AggregationIndexLayer/ | Migrated as AverageIndexKind + AverageIndexMaintainer |
| 6 | VectorIndex.swift | 🟡 Partial | VectorIndexLayer/ | VectorIndexKind + FlatVectorIndexMaintainer done, HNSW/IVF pending |
| 7 | VersionIndex.swift | ✅ Complete | VersionIndexLayer/ | Migrated as VersionIndexKind + VersionIndexMaintainer |
| 8 | RankIndex.swift | 🟡 Partial | RankIndexLayer/ | Simplified version migrated, full Range Tree pending |
| 9 | **HNSWIndex.swift** | ⏳ Pending | VectorIndexLayer/ | 1643 lines - Complex HNSW implementation |
| 10 | HNSWIndexBuilder.swift | ⏳ Pending | VectorIndexLayer/ | Batch building for HNSW |
| 11 | VectorIndexNoOpMaintainer.swift | ⏳ Pending | VectorIndexLayer/ | No-op for batch-only HNSW |
| 12 | SpatialIndexMaintainer.swift | ⏳ Pending | SpatialIndexLayer/ | Geospatial indexing |
| 13 | Geohash.swift | ⏳ Pending | SpatialIndexLayer/ | Helper for geohash encoding |
| 14 | MortonCode.swift | ⏳ Pending | SpatialIndexLayer/ | Helper for Z-order curve encoding |
| 15 | PermutedIndex.swift | ⏳ Pending | PermutedIndexLayer/ | Alternative orderings for compound indexes |
| 16 | RankedSet.swift | ⏳ Pending | Utilities/ | Utility class for ranked collections |
| 17 | RangeSet.swift | ⏳ Pending | Utilities/ | Utility class for range management |
| 18 | RankQuery.swift | ⏳ Pending | RankIndexLayer/ | Query interface for rank indexes |
| 19 | OnlineIndexer.swift | ⏳ Pending | Tools/ | Batch index building |
| 20 | OnlineIndexScrubber.swift | ⏳ Pending | Tools/ | Index verification and repair |
| 21 | ScrubberResult.swift | ⏳ Pending | Tools/ | Results from index scrubbing |
| 22 | IndexMaintainer.swift | ✅ Complete | (Protocol in fdb-runtime) | Already in FDBIndexing |
| 23 | IndexManager.swift | ⏳ Pending | Management/ | Index lifecycle management |
| 24 | IndexStateManager.swift | ⏳ Pending | Management/ | Index state tracking |
| 25 | AnyGenericIndexMaintainer.swift | ⏳ Pending | Core/ | Type erasure wrapper |

## Migration Statistics

- ✅ **Complete**: 7 files (28%)
- 🟡 **Partial**: 2 files (8%)
- ⏳ **Pending**: 16 files (64%)

## Completed Modules

### ✅ ScalarIndexLayer (2 files)
- ScalarIndexKind.swift
- ScalarIndexMaintainer.swift

**Features**: Range queries, ordering, uniqueness constraints, covering indexes

### ✅ AggregationIndexLayer (8 files)
- CountIndexKind.swift + CountIndexMaintainer.swift
- SumIndexKind.swift + SumIndexMaintainer.swift
- MinMaxIndexKind.swift + MinMaxIndexMaintainer.swift
- AverageIndexKind.swift + AverageIndexMaintainer.swift

**Features**: Pre-computed COUNT, SUM, MIN, MAX, AVERAGE with atomic operations

### ✅ VersionIndexLayer (2 files)
- VersionIndexKind.swift
- VersionIndexMaintainer.swift

**Features**: Version history tracking, time-travel queries, versionstamp support

### 🟡 VectorIndexLayer (2/4 files)
- ✅ VectorIndexKind.swift (with runtime algorithm configuration)
- ✅ FlatVectorIndexMaintainer.swift (exact k-NN, O(n))
- ⏳ HNSWIndexMaintainer.swift (approximate k-NN, O(log n))
- ⏳ IVFIndexMaintainer.swift (approximate k-NN for large datasets)

**Features**: Vector similarity search, multiple distance metrics, algorithm selection

### 🟡 RankIndexLayer (2 files, simplified)
- ✅ RankIndexKind.swift
- ✅ RankIndexMaintainer.swift (simplified, O(n) rank lookup)
- ⏳ Full Range Tree implementation from fdb-record-layer

**Features**: Leaderboards, percentile queries, top-K (needs full Range Tree for O(log n))

## Pending Modules

### ⏳ VectorIndexLayer - HNSW Implementation (3 files)

**Files to migrate**:
1. **HNSWIndex.swift** (1643 lines)
   - Priority: HIGH
   - Complexity: VERY HIGH
   - Components:
     - HNSWNodeMetadata: Node-level metadata (level assignment)
     - Layer storage: Multi-layer graph structure
     - Neighbor management: M connections per layer
     - Search algorithm: ef-based greedy search
     - Insert algorithm: Multi-layer insertion with pruning
     - Distance calculations: Cosine, Euclidean, Dot Product

2. **HNSWIndexBuilder.swift**
   - Priority: HIGH
   - Purpose: Batch building for HNSW indexes
   - Avoids transaction timeout during bulk inserts

3. **VectorIndexNoOpMaintainer.swift**
   - Priority: MEDIUM
   - Purpose: Skip inline indexing for HNSW (batch-only mode)
   - Rationale: HNSW inline updates can exceed 12K ops → transaction timeout

**Target Structure**:
```
Sources/VectorIndexLayer/
├── VectorIndexKind.swift ✅
├── FlatVectorIndexMaintainer.swift ✅
├── HNSWIndexMaintainer.swift ⏳
├── HNSWIndexBuilder.swift ⏳
├── VectorIndexNoOpMaintainer.swift ⏳
└── IVFIndexMaintainer.swift ⏳
```

### ⏳ SpatialIndexLayer (4 files)

**Files to migrate**:
1. **SpatialIndexMaintainer.swift**
   - Geospatial indexing (latitude/longitude)
   - S2 Geometry or Morton Code encoding

2. **Geohash.swift**
   - Geohash encoding/decoding
   - Precision levels (character count)

3. **MortonCode.swift**
   - Z-order curve encoding
   - 2D → 1D mapping

4. **SpatialIndexKind.swift** (NEW)
   - IndexKind implementation
   - Support both S2 and Morton Code algorithms via AlgorithmConfiguration

**Target Structure**:
```
Sources/SpatialIndexLayer/
├── SpatialIndexKind.swift ⏳
├── SpatialIndexMaintainer.swift ⏳
├── Geohash.swift ⏳
└── MortonCode.swift ⏳
```

### ⏳ PermutedIndexLayer (2 files)

**Files to migrate**:
1. **PermutedIndex.swift**
   - Alternative orderings for compound indexes
   - Permutation struct (reorder field indices)
   - No data duplication (uses primary index + reordering)

2. **PermutedIndexKind.swift** (NEW)
   - IndexKind implementation
   - Permutation configuration

**Target Structure**:
```
Sources/PermutedIndexLayer/
├── PermutedIndexKind.swift ⏳
└── PermutedIndexMaintainer.swift ⏳
```

### ⏳ FullTextIndexLayer (Planned)

**Status**: Not yet implemented in fdb-record-layer
**Target Structure**:
```
Sources/FullTextIndexLayer/
├── FullTextIndexKind.swift ⏳
├── FullTextIndexMaintainer.swift ⏳
├── Tokenizer.swift ⏳
└── Stemmer.swift ⏳
```

### ⏳ Utility Classes (3 files)

**Files to migrate**:
1. **RankedSet.swift**
   - Ordered set with ranking support
   - Used by RankIndexMaintainer

2. **RangeSet.swift**
   - Efficient range management
   - Merge adjacent ranges

3. **AnyGenericIndexMaintainer.swift**
   - Type erasure wrapper for IndexMaintainer
   - Enables heterogeneous index collections

**Target Structure**:
```
Sources/FDBIndexingUtilities/
├── RankedSet.swift ⏳
├── RangeSet.swift ⏳
└── AnyGenericIndexMaintainer.swift ⏳
```

### ⏳ Index Management Tools (5 files)

**Files to migrate**:
1. **OnlineIndexer.swift**
   - Batch index building
   - Progress tracking
   - Resume after interruption

2. **OnlineIndexScrubber.swift**
   - Index verification
   - Inconsistency detection
   - Repair operations

3. **ScrubberResult.swift**
   - Results from scrubbing operations
   - Error reporting

4. **IndexManager.swift**
   - Index lifecycle (create, drop, rebuild)
   - State transitions

5. **IndexStateManager.swift**
   - Index state persistence
   - States: Building, Ready, Disabled, Write-Only

**Target Structure**:
```
Sources/FDBIndexingTools/
├── OnlineIndexer.swift ⏳
├── OnlineIndexScrubber.swift ⏳
├── ScrubberResult.swift ⏳
├── IndexManager.swift ⏳
└── IndexStateManager.swift ⏳
```

### ⏳ Rank Query Interface (1 file)

**Files to migrate**:
1. **RankQuery.swift**
   - Query builder for rank operations
   - Top-K, percentile, rank lookup APIs

**Target Structure**:
```
Sources/RankIndexLayer/
├── RankIndexKind.swift ✅
├── RankIndexMaintainer.swift ✅ (simplified)
└── RankQuery.swift ⏳
```

## Migration Priority

### Phase 1: Critical Index Types (HIGH)
1. **HNSW Implementation** (HNSWIndex.swift, HNSWIndexBuilder.swift, VectorIndexNoOpMaintainer.swift)
   - Required for production vector search
   - Most complex component (1643 lines)

2. **SpatialIndexLayer** (SpatialIndexMaintainer.swift, Geohash.swift, MortonCode.swift, SpatialIndexKind.swift)
   - Geospatial queries are common use case

### Phase 2: Advanced Features (MEDIUM)
3. **PermutedIndexLayer** (PermutedIndex.swift, PermutedIndexKind.swift)
   - Alternative orderings without data duplication

4. **RankIndexLayer - Full Range Tree** (upgrade current simplified implementation)
   - O(log n) rank lookup instead of O(n)

5. **Utility Classes** (RankedSet.swift, RangeSet.swift, AnyGenericIndexMaintainer.swift)
   - Supporting infrastructure

### Phase 3: Tools and Management (LOW)
6. **Index Management Tools** (OnlineIndexer.swift, IndexManager.swift, IndexStateManager.swift, OnlineIndexScrubber.swift, ScrubberResult.swift)
   - Operational tooling

7. **Query Interfaces** (RankQuery.swift)
   - Convenience APIs

## New Package Structure

After complete migration, Package.swift should include:

```swift
products: [
    // Index Layers
    .library(name: "ScalarIndexLayer", targets: ["ScalarIndexLayer"]),
    .library(name: "VectorIndexLayer", targets: ["VectorIndexLayer"]),
    .library(name: "SpatialIndexLayer", targets: ["SpatialIndexLayer"]),
    .library(name: "PermutedIndexLayer", targets: ["PermutedIndexLayer"]),
    .library(name: "FullTextIndexLayer", targets: ["FullTextIndexLayer"]),
    .library(name: "AggregationIndexLayer", targets: ["AggregationIndexLayer"]),
    .library(name: "VersionIndexLayer", targets: ["VersionIndexLayer"]),
    .library(name: "RankIndexLayer", targets: ["RankIndexLayer"]),

    // Supporting Libraries
    .library(name: "FDBIndexingUtilities", targets: ["FDBIndexingUtilities"]),
    .library(name: "FDBIndexingTools", targets: ["FDBIndexingTools"]),
]
```

## Migration Checklist

- [x] ScalarIndexLayer (ValueIndex.swift)
- [x] AggregationIndexLayer (Count, Sum, MinMax, Average)
- [x] VersionIndexLayer
- [x] VectorIndexLayer - FlatScan
- [x] RankIndexLayer - Simplified
- [ ] VectorIndexLayer - HNSW (1643 lines)
- [ ] VectorIndexLayer - HNSW Builder
- [ ] VectorIndexLayer - NoOp Maintainer
- [ ] VectorIndexLayer - IVF
- [ ] SpatialIndexLayer - Complete
- [ ] PermutedIndexLayer
- [ ] Utility Classes (RankedSet, RangeSet, AnyGenericIndexMaintainer)
- [ ] Index Management Tools (OnlineIndexer, IndexManager, IndexStateManager, OnlineIndexScrubber)
- [ ] RankIndexLayer - Full Range Tree
- [ ] RankQuery API
- [ ] FullTextIndexLayer

## Notes

- **HNSW is the largest pending component** (1643 lines) - requires careful migration
- **All utility classes must be migrated** before full Range Tree implementation
- **Index management tools are independent** and can be migrated last
- **Design philosophy preserved**: IndexKind protocol + runtime algorithm configuration
- **No behavioral changes**: Maintain API compatibility with fdb-record-layer
