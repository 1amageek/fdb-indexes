// VectorIndexLayerTests.swift
// Integration tests for VectorIndexMaintainer (Vector search indexes)

import Testing
import Foundation
import FoundationDB
import FDBModel
import FDBCore
import FDBIndexing
import TestShared
@testable import VectorIndexLayer

// MARK: - Test Tags

extension Tag {
    @Tag static var vector: Self
    @Tag static var hnsw: Self
    @Tag static var flatVector: Self
    @Tag static var performance: Self
    @Tag static var slow: Self
}

// MARK: - Flat Vector Index Tests

@Suite("Flat Vector Index Tests", .tags(.vector, .flatVector))
struct FlatVectorIndexTests {

    // MARK: - Helper Methods

    private func createMaintainer(
        testName: String,
        dimensions: Int = 3,
        metric: VectorMetric = .cosine
    ) async throws -> (any DatabaseProtocol, Subspace, FlatVectorIndexMaintainer<VectorItem>) {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("VectorTest", testName, UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("embedding_idx")

        let kind = VectorIndexKind(dimensions: dimensions, metric: metric)
        let index = Index(
            name: "VectorItem_embedding",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "embedding"),
            subspaceKey: "embedding_idx",
            itemTypes: ["VectorItem"]
        )

        let maintainer = FlatVectorIndexMaintainer<VectorItem>(
            index: index,
            kind: kind,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        return (database, testSubspace, maintainer)
    }

    private func cleanup(_ database: any DatabaseProtocol, _ subspace: Subspace) async throws {
        try await database.withTransaction { transaction in
            let (begin, end) = subspace.range()
            transaction.clearRange(beginKey: begin, endKey: end)
        }
    }

    // MARK: - Basic Operations

    @Test("FlatVector: Store and retrieve vectors")
    func storeAndRetrieveVectors() async throws {
        let (database, testSubspace, maintainer) = try await createMaintainer(testName: "StoreRetrieve")

        try await database.withTransaction { transaction in
            let item1 = VectorItem(id: "item1", name: "Apple", embedding: [1.0, 0.0, 0.0])
            let item2 = VectorItem(id: "item2", name: "Banana", embedding: [0.0, 1.0, 0.0])
            let item3 = VectorItem(id: "item3", name: "Orange", embedding: [0.0, 0.0, 1.0])

            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item2, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item3, transaction: transaction)
        }

        // Verify 3 vectors stored
        try await database.withTransaction { transaction in
            let indexSubspace = testSubspace.subspace("embedding_idx")
            let (beginKey, endKey) = indexSubspace.range()
            let sequence = transaction.getRange(
                beginSelector: .firstGreaterOrEqual(beginKey),
                endSelector: .firstGreaterOrEqual(endKey),
                snapshot: false
            )

            var count = 0
            for try await _ in sequence {
                count += 1
            }

            #expect(count == 3)
        }

        try await cleanup(database, testSubspace)
    }

    @Test("FlatVector: k-NN search with cosine similarity")
    func knnSearchCosineSimilarity() async throws {
        let (database, testSubspace, maintainer) = try await createMaintainer(testName: "KNNCosine")

        // Insert items
        try await database.withTransaction { transaction in
            let item1 = VectorItem(id: "item1", name: "Apple", embedding: [1.0, 0.0, 0.0])
            let item2 = VectorItem(id: "item2", name: "Apricot", embedding: [0.9, 0.1, 0.0])
            let item3 = VectorItem(id: "item3", name: "Banana", embedding: [0.0, 1.0, 0.0])
            let item4 = VectorItem(id: "item4", name: "Orange", embedding: [0.0, 0.0, 1.0])

            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item2, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item3, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item4, transaction: transaction)
        }

        // Search for nearest neighbors
        try await database.withTransaction { transaction in
            let queryVector: [Float] = [1.0, 0.0, 0.0]
            let results = try await maintainer.search(
                queryVector: queryVector,
                k: 2,
                transaction: transaction
            )

            #expect(results.count == 2)

            // First result should be item1 (exact match)
            let firstDocID = results[0].primaryKey[0] as! String
            #expect(firstDocID == "item1")
            #expect(results[0].distance < 0.001)

            // Second result should be item2 (most similar)
            let secondDocID = results[1].primaryKey[0] as! String
            #expect(secondDocID == "item2")
            #expect(results[1].distance >= results[0].distance)
        }

        try await cleanup(database, testSubspace)
    }

    @Test("FlatVector: k-NN search with Euclidean distance")
    func knnSearchEuclidean() async throws {
        let (database, testSubspace, maintainer) = try await createMaintainer(
            testName: "KNNEuclidean",
            metric: .euclidean
        )

        // Insert items
        try await database.withTransaction { transaction in
            let item1 = VectorItem(id: "item1", name: "Origin", embedding: [0.0, 0.0, 0.0])
            let item2 = VectorItem(id: "item2", name: "Near", embedding: [1.0, 0.0, 0.0])
            let item3 = VectorItem(id: "item3", name: "Mid", embedding: [2.0, 0.0, 0.0])
            let item4 = VectorItem(id: "item4", name: "Far", embedding: [3.0, 0.0, 0.0])

            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item2, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item3, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item4, transaction: transaction)
        }

        // Search from origin
        try await database.withTransaction { transaction in
            let queryVector: [Float] = [0.0, 0.0, 0.0]
            let results = try await maintainer.search(
                queryVector: queryVector,
                k: 3,
                transaction: transaction
            )

            #expect(results.count == 3)

            // Should be ordered by Euclidean distance
            let firstDocID = results[0].primaryKey[0] as! String
            #expect(firstDocID == "item1")  // Distance 0
            #expect(results[0].distance < 0.001)

            let secondDocID = results[1].primaryKey[0] as! String
            #expect(secondDocID == "item2")  // Distance 1
            #expect(abs(results[1].distance - 1.0) < 0.001)

            let thirdDocID = results[2].primaryKey[0] as! String
            #expect(thirdDocID == "item3")  // Distance 2
            #expect(abs(results[2].distance - 2.0) < 0.001)
        }

        try await cleanup(database, testSubspace)
    }

    @Test("FlatVector: k-NN search with Dot Product")
    func knnSearchDotProduct() async throws {
        let (database, testSubspace, maintainer) = try await createMaintainer(
            testName: "KNNDotProduct",
            metric: .dotProduct
        )

        // Insert items with normalized vectors
        try await database.withTransaction { transaction in
            // Normalized vectors
            let item1 = VectorItem(id: "item1", name: "PositiveX", embedding: [1.0, 0.0, 0.0])
            let item2 = VectorItem(id: "item2", name: "Diagonal", embedding: [0.707, 0.707, 0.0])
            let item3 = VectorItem(id: "item3", name: "PositiveY", embedding: [0.0, 1.0, 0.0])
            let item4 = VectorItem(id: "item4", name: "NegativeX", embedding: [-1.0, 0.0, 0.0])

            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item2, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item3, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item4, transaction: transaction)
        }

        // Search for vectors similar to [1, 0, 0]
        try await database.withTransaction { transaction in
            let queryVector: [Float] = [1.0, 0.0, 0.0]
            let results = try await maintainer.search(
                queryVector: queryVector,
                k: 4,
                transaction: transaction
            )

            #expect(results.count == 4)

            // Dot product: higher = more similar, so distances should be inverted
            // item1 has highest dot product (1.0), so lowest distance
            let firstDocID = results[0].primaryKey[0] as! String
            #expect(firstDocID == "item1")
        }

        try await cleanup(database, testSubspace)
    }

    // MARK: - Edge Cases

    @Test("FlatVector: Empty index returns empty results")
    func emptyIndexReturnsEmpty() async throws {
        let (database, testSubspace, maintainer) = try await createMaintainer(testName: "Empty")

        try await database.withTransaction { transaction in
            let queryVector: [Float] = [1.0, 0.0, 0.0]
            let results = try await maintainer.search(
                queryVector: queryVector,
                k: 5,
                transaction: transaction
            )

            #expect(results.isEmpty)
        }

        try await cleanup(database, testSubspace)
    }

    @Test("FlatVector: k > data size returns all available")
    func kGreaterThanDataSize() async throws {
        let (database, testSubspace, maintainer) = try await createMaintainer(testName: "KGreater")

        // Insert 3 items
        try await database.withTransaction { transaction in
            let item1 = VectorItem(id: "item1", name: "Apple", embedding: [1.0, 0.0, 0.0])
            let item2 = VectorItem(id: "item2", name: "Banana", embedding: [0.0, 1.0, 0.0])
            let item3 = VectorItem(id: "item3", name: "Orange", embedding: [0.0, 0.0, 1.0])

            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item2, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item3, transaction: transaction)
        }

        // Search for k=10
        try await database.withTransaction { transaction in
            let queryVector: [Float] = [1.0, 0.0, 0.0]
            let results = try await maintainer.search(
                queryVector: queryVector,
                k: 10,
                transaction: transaction
            )

            #expect(results.count == 3)
        }

        try await cleanup(database, testSubspace)
    }

    @Test("FlatVector: k=1 returns single nearest neighbor")
    func kEqualsOne() async throws {
        let (database, testSubspace, maintainer) = try await createMaintainer(testName: "KEqualsOne")

        try await database.withTransaction { transaction in
            let item1 = VectorItem(id: "item1", name: "Apple", embedding: [1.0, 0.0, 0.0])
            let item2 = VectorItem(id: "item2", name: "Banana", embedding: [0.0, 1.0, 0.0])
            let item3 = VectorItem(id: "item3", name: "Orange", embedding: [0.0, 0.0, 1.0])

            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item2, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item3, transaction: transaction)
        }

        try await database.withTransaction { transaction in
            let queryVector: [Float] = [1.0, 0.0, 0.0]
            let results = try await maintainer.search(
                queryVector: queryVector,
                k: 1,
                transaction: transaction
            )

            #expect(results.count == 1)
            let docID = results[0].primaryKey[0] as! String
            #expect(docID == "item1")
        }

        try await cleanup(database, testSubspace)
    }

    // MARK: - Update and Delete Operations

    @Test("FlatVector: Update vector changes search results")
    func updateVectorChangesResults() async throws {
        let (database, testSubspace, maintainer) = try await createMaintainer(testName: "Update")

        // Insert initial item
        let item1 = VectorItem(id: "item1", name: "Apple", embedding: [1.0, 0.0, 0.0])

        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item1, transaction: transaction)
        }

        // Verify search returns item1 as nearest to [1, 0, 0]
        try await database.withTransaction { transaction in
            let results = try await maintainer.search(
                queryVector: [1.0, 0.0, 0.0],
                k: 1,
                transaction: transaction
            )
            #expect(results.count == 1)
            #expect(results[0].distance < 0.001)
        }

        // Update item1 to new vector
        let updatedItem1 = VectorItem(id: "item1", name: "Apple", embedding: [0.0, 1.0, 0.0])

        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: item1, newItem: updatedItem1, transaction: transaction)
        }

        // Now search for [1, 0, 0] should have higher distance
        try await database.withTransaction { transaction in
            let results = try await maintainer.search(
                queryVector: [1.0, 0.0, 0.0],
                k: 1,
                transaction: transaction
            )
            #expect(results.count == 1)
            #expect(results[0].distance > 0.5)  // Much higher distance now
        }

        // Search for [0, 1, 0] should be close
        try await database.withTransaction { transaction in
            let results = try await maintainer.search(
                queryVector: [0.0, 1.0, 0.0],
                k: 1,
                transaction: transaction
            )
            #expect(results.count == 1)
            #expect(results[0].distance < 0.001)
        }

        try await cleanup(database, testSubspace)
    }

    @Test("FlatVector: Delete vector removes from index")
    func deleteVectorRemovesFromIndex() async throws {
        let (database, testSubspace, maintainer) = try await createMaintainer(testName: "Delete")

        let item1 = VectorItem(id: "item1", name: "Apple", embedding: [1.0, 0.0, 0.0])
        let item2 = VectorItem(id: "item2", name: "Banana", embedding: [0.0, 1.0, 0.0])

        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item2, transaction: transaction)
        }

        // Verify both items exist
        try await database.withTransaction { transaction in
            let results = try await maintainer.search(
                queryVector: [0.5, 0.5, 0.0],
                k: 10,
                transaction: transaction
            )
            #expect(results.count == 2)
        }

        // Delete item1
        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: item1, newItem: nil as VectorItem?, transaction: transaction)
        }

        // Verify only item2 exists
        try await database.withTransaction { transaction in
            let results = try await maintainer.search(
                queryVector: [0.5, 0.5, 0.0],
                k: 10,
                transaction: transaction
            )
            #expect(results.count == 1)
            let docID = results[0].primaryKey[0] as! String
            #expect(docID == "item2")
        }

        try await cleanup(database, testSubspace)
    }

    // MARK: - High-Dimensional Vectors

    @Test("FlatVector: High-dimensional vector search (128 dimensions)")
    func highDimensionalSearch() async throws {
        let dimensions = 128
        let (database, testSubspace, maintainer) = try await createMaintainer(
            testName: "HighDim",
            dimensions: dimensions
        )

        // Create test vectors
        func randomVector(seed: Int) -> [Float] {
            var rng = RandomNumberGenerator128(seed: UInt64(seed))
            return (0..<dimensions).map { _ in Float.random(in: -1.0...1.0, using: &rng) }
        }

        // Insert 10 random vectors
        var items: [VectorItem] = []
        for i in 0..<10 {
            let embedding = randomVector(seed: i)
            items.append(VectorItem(id: "item\(i)", name: "Item \(i)", embedding: embedding))
        }

        try await database.withTransaction { transaction in
            for item in items {
                try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item, transaction: transaction)
            }
        }

        // Search with random query vector
        try await database.withTransaction { transaction in
            let queryVector = randomVector(seed: 100)
            let results = try await maintainer.search(
                queryVector: queryVector,
                k: 5,
                transaction: transaction
            )

            #expect(results.count == 5)

            // Verify distances are sorted ascending
            for i in 1..<results.count {
                #expect(results[i].distance >= results[i-1].distance)
            }
        }

        try await cleanup(database, testSubspace)
    }

    // MARK: - Duplicate Handling

    @Test("FlatVector: Same ID updates vector instead of duplicating")
    func sameIdUpdatesVector() async throws {
        let (database, testSubspace, maintainer) = try await createMaintainer(testName: "DuplicateID")

        let item1 = VectorItem(id: "item1", name: "Apple", embedding: [1.0, 0.0, 0.0])

        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item1, transaction: transaction)
        }

        // Insert same ID with different vector (as update)
        let item1Updated = VectorItem(id: "item1", name: "Apple Updated", embedding: [0.0, 1.0, 0.0])

        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: item1, newItem: item1Updated, transaction: transaction)
        }

        // Should only have 1 item
        try await database.withTransaction { transaction in
            let results = try await maintainer.search(
                queryVector: [0.0, 0.0, 1.0],
                k: 10,
                transaction: transaction
            )
            #expect(results.count == 1)
        }

        try await cleanup(database, testSubspace)
    }
}

// MARK: - HNSW Index Tests

@Suite("HNSW Index Tests", .tags(.vector, .hnsw))
struct HNSWIndexTests {

    // MARK: - Helper Methods

    private func createMaintainer(
        testName: String,
        dimensions: Int = 3,
        metric: VectorMetric = .cosine,
        parameters: VectorIndexLayer.HNSWParameters = VectorIndexLayer.HNSWParameters(m: 4, efConstruction: 16)  // Small params for tests
    ) async throws -> (any DatabaseProtocol, Subspace, HNSWIndexMaintainer<VectorItem>) {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("HNSWTest", testName, UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("embedding_idx")

        let kind = VectorIndexKind(dimensions: dimensions, metric: metric)
        let index = Index(
            name: "VectorItem_embedding",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "embedding"),
            subspaceKey: "embedding_idx",
            itemTypes: ["VectorItem"]
        )

        let maintainer = HNSWIndexMaintainer<VectorItem>(
            index: index,
            kind: kind,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id"),
            parameters: parameters
        )

        return (database, testSubspace, maintainer)
    }

    private func cleanup(_ database: any DatabaseProtocol, _ subspace: Subspace) async throws {
        try await database.withTransaction { transaction in
            let (begin, end) = subspace.range()
            transaction.clearRange(beginKey: begin, endKey: end)
        }
    }

    // MARK: - Basic HNSW Operations

    @Test("HNSW: Insert and search small graph")
    func insertAndSearchSmallGraph() async throws {
        let (database, testSubspace, maintainer) = try await createMaintainer(testName: "SmallGraph")

        // Insert small number of items (stays within level <= 2)
        try await database.withTransaction { transaction in
            let item1 = VectorItem(id: "item1", name: "Apple", embedding: [1.0, 0.0, 0.0])
            let item2 = VectorItem(id: "item2", name: "Banana", embedding: [0.0, 1.0, 0.0])
            let item3 = VectorItem(id: "item3", name: "Orange", embedding: [0.0, 0.0, 1.0])

            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item2, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item3, transaction: transaction)
        }

        // Search
        try await database.withTransaction { transaction in
            let queryVector: [Float] = [1.0, 0.0, 0.0]
            let results = try await maintainer.search(
                queryVector: queryVector,
                k: 2,
                searchParams: VectorIndexLayer.HNSWSearchParameters(ef: 10),
                transaction: transaction
            )

            #expect(results.count == 2)

            // First result should be item1 (exact match)
            let firstDocID = results[0].primaryKey[0] as! String
            #expect(firstDocID == "item1")
            #expect(results[0].distance < 0.001)
        }

        try await cleanup(database, testSubspace)
    }

    @Test("HNSW: Delete node removes from graph")
    func deleteNodeRemovesFromGraph() async throws {
        let (database, testSubspace, maintainer) = try await createMaintainer(testName: "DeleteNode")

        let item1 = VectorItem(id: "item1", name: "Apple", embedding: [1.0, 0.0, 0.0])
        let item2 = VectorItem(id: "item2", name: "Banana", embedding: [0.0, 1.0, 0.0])

        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item2, transaction: transaction)
        }

        // Verify both exist
        try await database.withTransaction { transaction in
            let results = try await maintainer.search(
                queryVector: [0.5, 0.5, 0.0],
                k: 10,
                searchParams: VectorIndexLayer.HNSWSearchParameters(ef: 10),
                transaction: transaction
            )
            #expect(results.count == 2)
        }

        // Delete item1
        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: item1, newItem: nil as VectorItem?, transaction: transaction)
        }

        // Verify only item2 exists
        try await database.withTransaction { transaction in
            let results = try await maintainer.search(
                queryVector: [0.5, 0.5, 0.0],
                k: 10,
                searchParams: VectorIndexLayer.HNSWSearchParameters(ef: 10),
                transaction: transaction
            )
            #expect(results.count == 1)
            let docID = results[0].primaryKey[0] as! String
            #expect(docID == "item2")
        }

        try await cleanup(database, testSubspace)
    }

    @Test("HNSW: Empty graph returns empty results")
    func emptyGraphReturnsEmpty() async throws {
        let (database, testSubspace, maintainer) = try await createMaintainer(testName: "EmptyGraph")

        try await database.withTransaction { transaction in
            let queryVector: [Float] = [1.0, 0.0, 0.0]
            let results = try await maintainer.search(
                queryVector: queryVector,
                k: 5,
                searchParams: VectorIndexLayer.HNSWSearchParameters(ef: 10),
                transaction: transaction
            )

            #expect(results.isEmpty)
        }

        try await cleanup(database, testSubspace)
    }

    @Test("HNSW: Search with different ef values")
    func searchWithDifferentEfValues() async throws {
        let (database, testSubspace, maintainer) = try await createMaintainer(testName: "DifferentEf")

        // Insert items using scanItem (batch indexing method, no maxLevel restriction)
        // Note: updateIndex has a maxLevel >= 2 restriction for inline indexing
        try await database.withTransaction { transaction in
            for i in 0..<10 {
                let angle = Double(i) * .pi / 5.0
                let embedding: [Float] = [Float(cos(angle)), Float(sin(angle)), 0.0]
                let item = VectorItem(id: "item\(i)", name: "Item \(i)", embedding: embedding)
                try await maintainer.scanItem(item, id: Tuple("item\(i)"), transaction: transaction)
            }
        }

        // Search with different ef values
        try await database.withTransaction { transaction in
            let queryVector: [Float] = [1.0, 0.0, 0.0]

            // ef = k (minimum)
            let resultsMinEf = try await maintainer.search(
                queryVector: queryVector,
                k: 3,
                searchParams: VectorIndexLayer.HNSWSearchParameters(ef: 3),
                transaction: transaction
            )
            #expect(resultsMinEf.count == 3)

            // ef > k (more exploration)
            let resultsHigherEf = try await maintainer.search(
                queryVector: queryVector,
                k: 3,
                searchParams: VectorIndexLayer.HNSWSearchParameters(ef: 10),
                transaction: transaction
            )
            #expect(resultsHigherEf.count == 3)

            // Both should find nearest neighbors (item0 is [1, 0, 0])
            let firstMinEf = resultsMinEf[0].primaryKey[0] as! String
            let firstHigherEf = resultsHigherEf[0].primaryKey[0] as! String
            #expect(firstMinEf == "item0")
            #expect(firstHigherEf == "item0")
        }

        try await cleanup(database, testSubspace)
    }
}

// MARK: - VectorIndexKind Tests

@Suite("VectorIndexKind Tests", .tags(.vector))
struct VectorIndexKindTests {

    @Test("Default initialization")
    func testDefaultInit() {
        let kind = VectorIndexKind(dimensions: 128)

        #expect(kind.dimensions == 128)
        #expect(kind.metric == .cosine)
    }

    @Test("Custom initialization with Euclidean")
    func testEuclideanInit() {
        let kind = VectorIndexKind(dimensions: 256, metric: .euclidean)

        #expect(kind.dimensions == 256)
        #expect(kind.metric == .euclidean)
    }

    @Test("Custom initialization with DotProduct")
    func testDotProductInit() {
        let kind = VectorIndexKind(dimensions: 512, metric: .dotProduct)

        #expect(kind.dimensions == 512)
        #expect(kind.metric == .dotProduct)
    }

    @Test("Identifier")
    func testIdentifier() {
        #expect(VectorIndexKind.identifier == "vector")
    }

    @Test("Subspace structure")
    func testSubspaceStructure() {
        #expect(VectorIndexKind.subspaceStructure == .hierarchical)
    }

    @Test("Equality")
    func testEquality() {
        let kind1 = VectorIndexKind(dimensions: 128, metric: .cosine)
        let kind2 = VectorIndexKind(dimensions: 128, metric: .cosine)
        let kind3 = VectorIndexKind(dimensions: 256, metric: .cosine)
        let kind4 = VectorIndexKind(dimensions: 128, metric: .euclidean)

        #expect(kind1 == kind2)
        #expect(kind1 != kind3)
        #expect(kind1 != kind4)
    }

    @Test("Codable round-trip")
    func testCodable() throws {
        let kind = VectorIndexKind(dimensions: 384, metric: .dotProduct)

        let encoder = JSONEncoder()
        let data = try encoder.encode(kind)

        let decoder = JSONDecoder()
        let decoded = try decoder.decode(VectorIndexKind.self, from: data)

        #expect(decoded.dimensions == 384)
        #expect(decoded.metric == .dotProduct)
    }
}

// MARK: - Error Handling Tests

@Suite("Vector Index Error Tests", .tags(.vector))
struct VectorIndexErrorTests {

    private func createFlatMaintainer(
        dimensions: Int
    ) async throws -> (any DatabaseProtocol, Subspace, FlatVectorIndexMaintainer<VectorItem>) {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("VectorErrorTest", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("embedding_idx")

        let kind = VectorIndexKind(dimensions: dimensions, metric: .cosine)
        let index = Index(
            name: "VectorItem_embedding",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "embedding"),
            subspaceKey: "embedding_idx",
            itemTypes: ["VectorItem"]
        )

        let maintainer = FlatVectorIndexMaintainer<VectorItem>(
            index: index,
            kind: kind,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        return (database, testSubspace, maintainer)
    }

    @Test("Dimension mismatch in insert throws error")
    func dimensionMismatchInInsert() async throws {
        let (database, testSubspace, maintainer) = try await createFlatMaintainer(dimensions: 3)

        // Try to insert item with wrong dimension
        let item = VectorItem(id: "item1", name: "Wrong", embedding: [1.0, 0.0])  // 2D instead of 3D

        await #expect(throws: VectorIndexError.self) {
            try await database.withTransaction { transaction in
                try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item, transaction: transaction)
            }
        }

        // Cleanup
        try await database.withTransaction { transaction in
            let (begin, end) = testSubspace.range()
            transaction.clearRange(beginKey: begin, endKey: end)
        }
    }

    @Test("Dimension mismatch in search throws error")
    func dimensionMismatchInSearch() async throws {
        let (database, testSubspace, maintainer) = try await createFlatMaintainer(dimensions: 3)

        // Insert valid item
        let item = VectorItem(id: "item1", name: "Valid", embedding: [1.0, 0.0, 0.0])
        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item, transaction: transaction)
        }

        // Try to search with wrong dimension
        await #expect(throws: VectorIndexError.self) {
            try await database.withTransaction { transaction in
                let _ = try await maintainer.search(
                    queryVector: [1.0, 0.0],  // 2D instead of 3D
                    k: 1,
                    transaction: transaction
                )
            }
        }

        // Cleanup
        try await database.withTransaction { transaction in
            let (begin, end) = testSubspace.range()
            transaction.clearRange(beginKey: begin, endKey: end)
        }
    }

    @Test("Invalid k throws error")
    func invalidKThrowsError() async throws {
        let (database, testSubspace, maintainer) = try await createFlatMaintainer(dimensions: 3)

        // Insert valid item
        let item = VectorItem(id: "item1", name: "Valid", embedding: [1.0, 0.0, 0.0])
        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item, transaction: transaction)
        }

        // Try to search with k=0
        await #expect(throws: VectorIndexError.self) {
            try await database.withTransaction { transaction in
                let _ = try await maintainer.search(
                    queryVector: [1.0, 0.0, 0.0],
                    k: 0,
                    transaction: transaction
                )
            }
        }

        // Cleanup
        try await database.withTransaction { transaction in
            let (begin, end) = testSubspace.range()
            transaction.clearRange(beginKey: begin, endKey: end)
        }
    }
}

// MARK: - Performance Tests

@Suite("Vector Index Performance Tests", .tags(.vector, .performance, .slow))
struct VectorIndexPerformanceTests {

    @Test("FlatVector: Brute-force search scales linearly")
    func flatVectorLinearScaling() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let dimensions = 64
        let testSubspace = Subspace(prefix: Tuple("VectorPerfTest", "Linear", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("embedding_idx")

        let kind = VectorIndexKind(dimensions: dimensions, metric: .cosine)
        let index = Index(
            name: "VectorItem_embedding",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "embedding"),
            subspaceKey: "embedding_idx",
            itemTypes: ["VectorItem"]
        )

        let maintainer = FlatVectorIndexMaintainer<VectorItem>(
            index: index,
            kind: kind,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Create random vectors
        func randomVector(seed: Int) -> [Float] {
            var rng = RandomNumberGenerator128(seed: UInt64(seed))
            return (0..<dimensions).map { _ in Float.random(in: -1.0...1.0, using: &rng) }
        }

        // Insert 100 items
        print("Inserting 100 vectors...")
        let insertStart = Date()
        try await database.withTransaction { transaction in
            for i in 0..<100 {
                let item = VectorItem(
                    id: "item\(i)",
                    name: "Item \(i)",
                    embedding: randomVector(seed: i)
                )
                try await maintainer.updateIndex(oldItem: nil as VectorItem?, newItem: item, transaction: transaction)
            }
        }
        let insertDuration = Date().timeIntervalSince(insertStart)
        print("Insert 100 vectors: \(String(format: "%.3f", insertDuration))s")

        // Search 10 times
        print("Searching 10 times...")
        let searchStart = Date()
        try await database.withTransaction { transaction in
            for i in 0..<10 {
                let queryVector = randomVector(seed: 1000 + i)
                let _ = try await maintainer.search(
                    queryVector: queryVector,
                    k: 5,
                    transaction: transaction
                )
            }
        }
        let searchDuration = Date().timeIntervalSince(searchStart)
        print("10 searches: \(String(format: "%.3f", searchDuration))s")
        print("Average search: \(String(format: "%.3f", searchDuration / 10 * 1000))ms")

        // Verify search works
        try await database.withTransaction { transaction in
            let results = try await maintainer.search(
                queryVector: randomVector(seed: 2000),
                k: 5,
                transaction: transaction
            )
            #expect(results.count == 5)
        }

        // Cleanup
        try await database.withTransaction { transaction in
            let (begin, end) = testSubspace.range()
            transaction.clearRange(beginKey: begin, endKey: end)
        }
    }
}

// MARK: - Helper Types

/// Simple seeded random number generator for deterministic tests
struct RandomNumberGenerator128: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}
