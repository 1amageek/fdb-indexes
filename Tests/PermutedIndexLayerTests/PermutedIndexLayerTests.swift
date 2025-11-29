// PermutedIndexLayerTests.swift
// Integration tests for PermutedIndexMaintainer (Alternative field orderings)

import Testing
import Foundation
import FoundationDB
import FDBModel
import FDBCore
import FDBIndexing
import TestShared
@testable import PermutedIndexLayer

// MARK: - Permutation Tests

@Suite("Permutation Tests")
struct PermutationTests {

    @Test("Create valid permutation")
    func createValidPermutation() throws {
        let p = try Permutation(indices: [1, 0, 2])

        #expect(p.indices == [1, 0, 2])
        #expect(p.size == 3)
        #expect(!p.isIdentity)
    }

    @Test("Create identity permutation")
    func createIdentityPermutation() {
        let p = Permutation.identity(size: 3)

        #expect(p.indices == [0, 1, 2])
        #expect(p.isIdentity)
    }

    @Test("Empty permutation throws error")
    func emptyPermutationThrows() {
        #expect(throws: PermutedIndexError.self) {
            _ = try Permutation(indices: [])
        }
    }

    @Test("Invalid permutation throws error")
    func invalidPermutationThrows() {
        // Missing index
        #expect(throws: PermutedIndexError.self) {
            _ = try Permutation(indices: [0, 0, 2])
        }

        // Out of range
        #expect(throws: PermutedIndexError.self) {
            _ = try Permutation(indices: [0, 1, 5])
        }
    }

    @Test("Apply permutation")
    func applyPermutation() throws {
        let p = try Permutation(indices: [1, 0, 2])
        let original = ["A", "B", "C"]
        let permuted = try p.apply(original)

        #expect(permuted == ["B", "A", "C"])
    }

    @Test("Apply permutation to wrong size throws")
    func applyWrongSizeThrows() throws {
        let p = try Permutation(indices: [1, 0, 2])

        #expect(throws: PermutedIndexError.self) {
            _ = try p.apply(["A", "B"])  // Only 2 elements
        }
    }

    @Test("Inverse permutation")
    func inversePermutation() throws {
        let p = try Permutation(indices: [1, 0, 2])
        let inverse = p.inverse

        // Apply permutation then inverse should return original
        let original = ["A", "B", "C"]
        let permuted = try p.apply(original)
        let restored = try inverse.apply(permuted)

        #expect(restored == original)
    }

    @Test("Permutation description")
    func permutationDescription() throws {
        let p = try Permutation(indices: [1, 0, 2])

        #expect(p.description == "[1, 0, 2]")
    }
}

// MARK: - PermutedIndexKind Tests

@Suite("PermutedIndexKind Tests")
struct PermutedIndexKindTests {

    @Test("Identifier")
    func testIdentifier() {
        #expect(PermutedIndexKind.identifier == "permuted")
    }

    @Test("Subspace structure")
    func testSubspaceStructure() {
        #expect(PermutedIndexKind.subspaceStructure == .flat)
    }

    @Test("Hashable conformance")
    func testHashable() throws {
        let p1 = try Permutation(indices: [1, 0, 2])
        let p2 = try Permutation(indices: [2, 1, 0])

        let kind1 = PermutedIndexKind(permutation: p1)
        let kind2 = PermutedIndexKind(permutation: p1)
        let kind3 = PermutedIndexKind(permutation: p2)

        #expect(kind1 == kind2)
        #expect(kind1 != kind3)
    }
}

// MARK: - PermutedIndexMaintainer Tests

@Suite("PermutedIndexMaintainer Tests")
struct PermutedIndexMaintainerTests {

    @Test("Insert and query with permuted order")
    func insertAndQuery() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("PermutedTest", "Basic", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("permuted_idx")

        // Permutation: [1, 0, 2] reorders (country, city, district) to (city, country, district)
        let permutation = try Permutation(indices: [1, 0, 2])
        let kind = PermutedIndexKind(permutation: permutation)

        // Compound expression for (country, city, district)
        let rootExpression = ConcatenateKeyExpression(
            children: [
                FieldKeyExpression(fieldName: "country"),
                FieldKeyExpression(fieldName: "city"),
                FieldKeyExpression(fieldName: "district")
            ]
        )

        let index = Index(
            name: "Address_city_country_district",
            kind: kind,
            rootExpression: rootExpression,
            subspaceKey: "permuted_idx",
            itemTypes: ["Address"]
        )

        let maintainer = PermutedIndexMaintainer<Address>(
            index: index,
            kind: kind,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Clear test data
        try await database.withTransaction { transaction in
            let range = indexSubspace.range()
            transaction.clearRange(beginKey: range.begin, endKey: range.end)
        }

        // Insert test addresses
        try await database.withTransaction { transaction in
            let a1 = Address(id: "addr1", country: "Japan", city: "Tokyo", district: "Shibuya", postalCode: "150-0001")
            let a2 = Address(id: "addr2", country: "Japan", city: "Osaka", district: "Umeda", postalCode: "530-0001")
            let a3 = Address(id: "addr3", country: "USA", city: "Tokyo", district: "Downtown", postalCode: "10001")

            try await maintainer.updateIndex(oldItem: nil as Address?, newItem: a1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Address?, newItem: a2, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Address?, newItem: a3, transaction: transaction)
        }

        // Query by city prefix (permuted order: city first)
        try await database.withTransaction { transaction in
            // Find all addresses in "Tokyo" (different countries)
            let tokyoAddresses = try await maintainer.scanByPrefix(
                prefixValues: ["Tokyo"],
                transaction: transaction
            )

            #expect(tokyoAddresses.count == 2)  // Japan-Tokyo and USA-Tokyo

            // Find addresses in "Osaka"
            let osakaAddresses = try await maintainer.scanByPrefix(
                prefixValues: ["Osaka"],
                transaction: transaction
            )

            #expect(osakaAddresses.count == 1)
        }
    }

    @Test("Exact match query")
    func exactMatchQuery() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("PermutedTest", "Exact", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("permuted_idx")

        let permutation = try Permutation(indices: [1, 0, 2])
        let kind = PermutedIndexKind(permutation: permutation)

        let rootExpression = ConcatenateKeyExpression(
            children: [
                FieldKeyExpression(fieldName: "country"),
                FieldKeyExpression(fieldName: "city"),
                FieldKeyExpression(fieldName: "district")
            ]
        )

        let index = Index(
            name: "Address_city_country_district",
            kind: kind,
            rootExpression: rootExpression,
            subspaceKey: "permuted_idx",
            itemTypes: ["Address"]
        )

        let maintainer = PermutedIndexMaintainer<Address>(
            index: index,
            kind: kind,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Clear test data
        try await database.withTransaction { transaction in
            let range = indexSubspace.range()
            transaction.clearRange(beginKey: range.begin, endKey: range.end)
        }

        // Insert test addresses
        try await database.withTransaction { transaction in
            let a1 = Address(id: "addr1", country: "Japan", city: "Tokyo", district: "Shibuya", postalCode: "150-0001")
            let a2 = Address(id: "addr2", country: "Japan", city: "Tokyo", district: "Shinjuku", postalCode: "160-0001")

            try await maintainer.updateIndex(oldItem: nil as Address?, newItem: a1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Address?, newItem: a2, transaction: transaction)
        }

        // Exact match: (Tokyo, Japan, Shibuya) in permuted order
        try await database.withTransaction { transaction in
            let results = try await maintainer.scanByExactMatch(
                values: ["Tokyo", "Japan", "Shibuya"],
                transaction: transaction
            )

            #expect(results.count == 1)
            #expect(results[0][0] as! String == "addr1")
        }
    }

    @Test("Update index on item change")
    func updateOnItemChange() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("PermutedTest", "Update", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("permuted_idx")

        let permutation = try Permutation(indices: [1, 0, 2])
        let kind = PermutedIndexKind(permutation: permutation)

        let rootExpression = ConcatenateKeyExpression(
            children: [
                FieldKeyExpression(fieldName: "country"),
                FieldKeyExpression(fieldName: "city"),
                FieldKeyExpression(fieldName: "district")
            ]
        )

        let index = Index(
            name: "Address_city_country_district",
            kind: kind,
            rootExpression: rootExpression,
            subspaceKey: "permuted_idx",
            itemTypes: ["Address"]
        )

        let maintainer = PermutedIndexMaintainer<Address>(
            index: index,
            kind: kind,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Clear test data
        try await database.withTransaction { transaction in
            let range = indexSubspace.range()
            transaction.clearRange(beginKey: range.begin, endKey: range.end)
        }

        // Insert initial address
        try await database.withTransaction { transaction in
            let a1 = Address(id: "addr1", country: "Japan", city: "Tokyo", district: "Shibuya", postalCode: "150-0001")
            try await maintainer.updateIndex(oldItem: nil as Address?, newItem: a1, transaction: transaction)
        }

        // Update: Move from Tokyo to Osaka
        try await database.withTransaction { transaction in
            let oldA1 = Address(id: "addr1", country: "Japan", city: "Tokyo", district: "Shibuya", postalCode: "150-0001")
            let newA1 = Address(id: "addr1", country: "Japan", city: "Osaka", district: "Umeda", postalCode: "530-0001")
            try await maintainer.updateIndex(oldItem: oldA1, newItem: newA1, transaction: transaction)
        }

        // Verify: Tokyo should be empty, Osaka should have 1
        try await database.withTransaction { transaction in
            let tokyoAddresses = try await maintainer.scanByPrefix(
                prefixValues: ["Tokyo"],
                transaction: transaction
            )
            #expect(tokyoAddresses.isEmpty)

            let osakaAddresses = try await maintainer.scanByPrefix(
                prefixValues: ["Osaka"],
                transaction: transaction
            )
            #expect(osakaAddresses.count == 1)
        }
    }

    @Test("Delete removes index entry")
    func deleteRemovesEntry() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("PermutedTest", "Delete", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("permuted_idx")

        let permutation = try Permutation(indices: [1, 0, 2])
        let kind = PermutedIndexKind(permutation: permutation)

        let rootExpression = ConcatenateKeyExpression(
            children: [
                FieldKeyExpression(fieldName: "country"),
                FieldKeyExpression(fieldName: "city"),
                FieldKeyExpression(fieldName: "district")
            ]
        )

        let index = Index(
            name: "Address_city_country_district",
            kind: kind,
            rootExpression: rootExpression,
            subspaceKey: "permuted_idx",
            itemTypes: ["Address"]
        )

        let maintainer = PermutedIndexMaintainer<Address>(
            index: index,
            kind: kind,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Clear test data
        try await database.withTransaction { transaction in
            let range = indexSubspace.range()
            transaction.clearRange(beginKey: range.begin, endKey: range.end)
        }

        // Insert address
        try await database.withTransaction { transaction in
            let a1 = Address(id: "addr1", country: "Japan", city: "Tokyo", district: "Shibuya", postalCode: "150-0001")
            try await maintainer.updateIndex(oldItem: nil as Address?, newItem: a1, transaction: transaction)
        }

        // Delete address
        try await database.withTransaction { transaction in
            let a1 = Address(id: "addr1", country: "Japan", city: "Tokyo", district: "Shibuya", postalCode: "150-0001")
            try await maintainer.updateIndex(oldItem: a1, newItem: nil as Address?, transaction: transaction)
        }

        // Verify: Should be empty
        try await database.withTransaction { transaction in
            let allEntries = try await maintainer.scanAll(transaction: transaction)
            #expect(allEntries.isEmpty)
        }
    }

    @Test("Scan all entries")
    func scanAllEntries() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("PermutedTest", "ScanAll", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("permuted_idx")

        let permutation = try Permutation(indices: [1, 0, 2])
        let kind = PermutedIndexKind(permutation: permutation)

        let rootExpression = ConcatenateKeyExpression(
            children: [
                FieldKeyExpression(fieldName: "country"),
                FieldKeyExpression(fieldName: "city"),
                FieldKeyExpression(fieldName: "district")
            ]
        )

        let index = Index(
            name: "Address_city_country_district",
            kind: kind,
            rootExpression: rootExpression,
            subspaceKey: "permuted_idx",
            itemTypes: ["Address"]
        )

        let maintainer = PermutedIndexMaintainer<Address>(
            index: index,
            kind: kind,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Clear test data
        try await database.withTransaction { transaction in
            let range = indexSubspace.range()
            transaction.clearRange(beginKey: range.begin, endKey: range.end)
        }

        // Insert test addresses
        try await database.withTransaction { transaction in
            let a1 = Address(id: "addr1", country: "Japan", city: "Tokyo", district: "Shibuya", postalCode: "150-0001")
            let a2 = Address(id: "addr2", country: "Japan", city: "Osaka", district: "Umeda", postalCode: "530-0001")

            try await maintainer.updateIndex(oldItem: nil as Address?, newItem: a1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Address?, newItem: a2, transaction: transaction)
        }

        // Scan all entries
        try await database.withTransaction { transaction in
            let allEntries = try await maintainer.scanAll(transaction: transaction)

            #expect(allEntries.count == 2)

            // Entries should be sorted by permuted order (city first)
            // Osaka comes before Tokyo alphabetically
            #expect(allEntries[0].permutedFields[0] as! String == "Osaka")
            #expect(allEntries[1].permutedFields[0] as! String == "Tokyo")
        }
    }

    @Test("Convert permuted values to original order")
    func convertToOriginalOrder() async throws {
        let permutation = try Permutation(indices: [1, 0, 2])
        let kind = PermutedIndexKind(permutation: permutation)

        let rootExpression = ConcatenateKeyExpression(
            children: [
                FieldKeyExpression(fieldName: "country"),
                FieldKeyExpression(fieldName: "city"),
                FieldKeyExpression(fieldName: "district")
            ]
        )

        let index = Index(
            name: "test",
            kind: kind,
            rootExpression: rootExpression,
            subspaceKey: "test",
            itemTypes: ["Address"]
        )

        let maintainer = PermutedIndexMaintainer<Address>(
            index: index,
            kind: kind,
            subspace: Subspace(prefix: [0]),
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Permuted order: (city, country, district) = ("Tokyo", "Japan", "Shibuya")
        let permutedValues: [any TupleElement] = ["Tokyo", "Japan", "Shibuya"]

        // Should convert back to: (country, city, district) = ("Japan", "Tokyo", "Shibuya")
        let originalValues = try maintainer.toOriginalOrder(permutedValues)

        #expect(originalValues[0] as! String == "Japan")   // country
        #expect(originalValues[1] as! String == "Tokyo")   // city
        #expect(originalValues[2] as! String == "Shibuya") // district
    }
}

// MARK: - Field Count Mismatch Tests

@Suite("Field Count Validation Tests")
struct FieldCountValidationTests {

    @Test("Mismatch between permutation size and fields throws")
    func mismatchThrows() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("PermutedTest", "Mismatch", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("permuted_idx")

        // Permutation for 3 fields
        let permutation = try Permutation(indices: [1, 0, 2])
        let kind = PermutedIndexKind(permutation: permutation)

        // But expression only has 2 fields
        let rootExpression = ConcatenateKeyExpression(
            children: [
                FieldKeyExpression(fieldName: "country"),
                FieldKeyExpression(fieldName: "city")
            ]
        )

        let index = Index(
            name: "Address_mismatch",
            kind: kind,
            rootExpression: rootExpression,
            subspaceKey: "permuted_idx",
            itemTypes: ["Address"]
        )

        let maintainer = PermutedIndexMaintainer<Address>(
            index: index,
            kind: kind,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Should throw when trying to index
        await #expect(throws: PermutedIndexError.self) {
            try await database.withTransaction { transaction in
                let a1 = Address(id: "addr1", country: "Japan", city: "Tokyo", district: "Shibuya", postalCode: "150-0001")
                try await maintainer.updateIndex(oldItem: nil as Address?, newItem: a1, transaction: transaction)
            }
        }
    }
}
