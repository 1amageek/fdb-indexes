// ScalarIndexLayerTests.swift
// Integration tests for ScalarIndexMaintainer (VALUE indexes)

import Testing
import Foundation
import FoundationDB
import TestShared
import FDBModel
import FDBCore
import FDBIndexing
@testable import ScalarIndexLayer

// MARK: - Helper for safe integer casting from Tuple

/// Safely converts a TupleElement to Int64
/// Handles both Int and Int64 types returned from Tuple.unpack
private func toInt64(_ element: (any TupleElement)?) -> Int64 {
    if let i64 = element as? Int64 {
        return i64
    } else if let i = element as? Int {
        return Int64(i)
    } else {
        fatalError("Expected integer type, got \(type(of: element))")
    }
}

// MARK: - Single Field Index Tests

@Suite("Scalar Index: Single Field Tests")
struct ScalarSingleFieldTests {

    @Test("Single field: Index products by category")
    func indexByCategory() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("ScalarTest", "SingleField", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("category_idx")

        // Create index: category
        let kind = ScalarIndexKind()
        let index = Index(
            name: "Product_category",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "category"),
            subspaceKey: "category_idx",
            itemTypes: ["Product"]
        )

        let maintainer = ScalarIndexMaintainer<Product>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        try await database.withTransaction { transaction in
            // Insert products in different categories
            let electronics = Product(productID: 1, category: "Electronics", price: 999, name: "Laptop", inStock: true)
            let clothing = Product(productID: 2, category: "Clothing", price: 50, name: "T-Shirt", inStock: true)
            let books = Product(productID: 3, category: "Books", price: 20, name: "Novel", inStock: true)

            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: electronics, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: clothing, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: books, transaction: transaction)
        }

        // Verify index entries exist
        try await database.withTransaction { transaction in
            let (beginKey, endKey) = indexSubspace.range()
            let sequence = transaction.getRange(
                beginSelector: .firstGreaterOrEqual(beginKey),
                endSelector: .firstGreaterOrEqual(endKey),
                snapshot: false
            )

            var entries: [(category: String, productID: Int64)] = []
            for try await (key, _) in sequence {
                let tuple = try indexSubspace.unpack(key)
                let category = tuple[0] as! String
                let productID = toInt64(tuple[1])
                entries.append((category, productID))
            }

            // Verify 3 entries, sorted by category (Books < Clothing < Electronics)
            #expect(entries.count == 3)
            #expect(entries[0].category == "Books")
            #expect(entries[0].productID == 3)
            #expect(entries[1].category == "Clothing")
            #expect(entries[1].productID == 2)
            #expect(entries[2].category == "Electronics")
            #expect(entries[2].productID == 1)
        }
    }

    @Test("Single field: Range scan by price")
    func rangeScanByPrice() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let kind = ScalarIndexKind()

        let testSubspace = Subspace(prefix: Tuple("ScalarTest", "RangeScan", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("price_idx")

        // Create index: price
        let index = Index(
            name: "Product_price",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "price"),
            subspaceKey: "price_idx",
            itemTypes: ["Product"]
        )

        let maintainer = ScalarIndexMaintainer<Product>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        try await database.withTransaction { transaction in
            // Insert products with various prices
            let products = [
                Product(productID: 1, category: "A", price: 50, name: "Cheap", inStock: true),
                Product(productID: 2, category: "B", price: 150, name: "Mid1", inStock: true),
                Product(productID: 3, category: "C", price: 250, name: "Mid2", inStock: true),
                Product(productID: 4, category: "D", price: 350, name: "Mid3", inStock: true),
                Product(productID: 5, category: "E", price: 1000, name: "Expensive", inStock: true),
            ]

            for product in products {
                try await maintainer.updateIndex(oldItem: nil as Product?, newItem: product, transaction: transaction)
            }
        }

        // Range scan: price >= 100 AND price < 400
        try await database.withTransaction { transaction in
            let beginKey = indexSubspace.pack(Tuple([Int64(100)]))
            let endKey = indexSubspace.pack(Tuple([Int64(400)]))

            let sequence = transaction.getRange(
                beginSelector: .firstGreaterOrEqual(beginKey),
                endSelector: .firstGreaterOrEqual(endKey),
                snapshot: false
            )

            var productIDs: [Int64] = []
            for try await (key, _) in sequence {
                let tuple = try indexSubspace.unpack(key)
                let price = toInt64(tuple[0])
                let productID = toInt64(tuple[1])
                #expect(price >= 100 && price < 400)
                productIDs.append(productID)
            }

            // Should find 3 products: 150, 250, 350
            #expect(productIDs == [2, 3, 4])
        }
    }
}

// MARK: - Composite Field Index Tests

@Suite("Scalar Index: Composite Field Tests")
struct ScalarCompositeFieldTests {

    @Test("Composite: Index orders by (customerID, status)")
    func compositeCustomerStatus() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let kind = ScalarIndexKind()

        let testSubspace = Subspace(prefix: Tuple("ScalarTest", "Composite", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("customer_status_idx")

        // Create composite index: (customerID, status)
        let index = Index(
            name: "Order_customer_status",
            kind: kind,
            rootExpression: ConcatenateKeyExpression(children: [
                FieldKeyExpression(fieldName: "customerID"),
                FieldKeyExpression(fieldName: "status")
            ]),
            subspaceKey: "customer_status_idx",
            itemTypes: ["Order"]
        )

        let maintainer = ScalarIndexMaintainer<Order>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        try await database.withTransaction { transaction in
            // Insert orders for different customers and statuses
            let orders = [
                Order(orderID: 1, customerID: 100, status: "pending", amount: 1000, createdAt: 1000),
                Order(orderID: 2, customerID: 100, status: "shipped", amount: 2000, createdAt: 2000),
                Order(orderID: 3, customerID: 200, status: "pending", amount: 3000, createdAt: 3000),
                Order(orderID: 4, customerID: 200, status: "delivered", amount: 4000, createdAt: 4000),
            ]

            for order in orders {
                try await maintainer.updateIndex(oldItem: nil as Order?, newItem: order, transaction: transaction)
            }
        }

        // Query: customerID = 100
        try await database.withTransaction { transaction in
            let beginKey = indexSubspace.pack(Tuple([Int64(100)]))
            let endKey = indexSubspace.pack(Tuple([Int64(101)]))

            let sequence = transaction.getRange(
                beginSelector: .firstGreaterOrEqual(beginKey),
                endSelector: .firstGreaterOrEqual(endKey),
                snapshot: false
            )

            var entries: [(customerID: Int64, status: String, orderID: Int64)] = []
            for try await (key, _) in sequence {
                let tuple = try indexSubspace.unpack(key)
                let customerID = toInt64(tuple[0])
                let status = tuple[1] as! String
                let orderID = toInt64(tuple[2])
                entries.append((customerID, status, orderID))
            }

            // Should find 2 orders for customer 100, sorted by status (pending < shipped)
            #expect(entries.count == 2)
            #expect(entries[0].status == "pending")
            #expect(entries[0].orderID == 1)
            #expect(entries[1].status == "shipped")
            #expect(entries[1].orderID == 2)
        }
    }
}

// MARK: - Edge Case Tests

@Suite("Scalar Index: Edge Cases")
struct ScalarEdgeCaseTests {

    @Test("Edge case: Duplicate values sorted by primary key")
    func duplicateValuesSortedByPrimaryKey() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let kind = ScalarIndexKind()

        let testSubspace = Subspace(prefix: Tuple("ScalarTest", "Duplicates", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("price_idx")

        let index = Index(
            name: "Product_price",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "price"),
            subspaceKey: "price_idx",
            itemTypes: ["Product"]
        )

        let maintainer = ScalarIndexMaintainer<Product>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        try await database.withTransaction { transaction in
            // Insert 5 products with same price (999)
            for i in [5, 2, 4, 1, 3] {  // Insert in random order
                let product = Product(productID: Int64(i), category: "Test", price: 999, name: "Product\(i)", inStock: true)
                try await maintainer.updateIndex(oldItem: nil as Product?, newItem: product, transaction: transaction)
            }
        }

        // Verify entries are sorted by primary key
        try await database.withTransaction { transaction in
            let beginKey = indexSubspace.pack(Tuple([Int64(999)]))
            let endKey = indexSubspace.pack(Tuple([Int64(1000)]))

            let sequence = transaction.getRange(
                beginSelector: .firstGreaterOrEqual(beginKey),
                endSelector: .firstGreaterOrEqual(endKey),
                snapshot: false
            )

            var productIDs: [Int64] = []
            for try await (key, _) in sequence {
                let tuple = try indexSubspace.unpack(key)
                let productID = toInt64(tuple[1])
                productIDs.append(productID)
            }

            // Should be sorted by primary key: [1, 2, 3, 4, 5]
            #expect(productIDs == [1, 2, 3, 4, 5])
        }
    }

    @Test("Edge case: Update removes old entry and adds new entry")
    func updateRemovesOldAndAddsNew() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let kind = ScalarIndexKind()

        let testSubspace = Subspace(prefix: Tuple("ScalarTest", "Update", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("category_idx")

        let index = Index(
            name: "Product_category",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "category"),
            subspaceKey: "category_idx",
            itemTypes: ["Product"]
        )

        let maintainer = ScalarIndexMaintainer<Product>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Insert product with category "Electronics"
        let oldProduct = Product(productID: 1, category: "Electronics", price: 999, name: "Laptop", inStock: true)

        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: oldProduct, transaction: transaction)
        }

        // Update to category "Computers"
        let newProduct = Product(productID: 1, category: "Computers", price: 999, name: "Laptop", inStock: true)

        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: oldProduct, newItem: newProduct, transaction: transaction)
        }

        // Verify old entry is removed, new entry exists
        try await database.withTransaction { transaction in
            let (beginKey, endKey) = indexSubspace.range()
            let sequence = transaction.getRange(
                beginSelector: .firstGreaterOrEqual(beginKey),
                endSelector: .firstGreaterOrEqual(endKey),
                snapshot: false
            )

            var categories: [String] = []
            for try await (key, _) in sequence {
                let tuple = try indexSubspace.unpack(key)
                let category = tuple[0] as! String
                categories.append(category)
            }

            #expect(categories.count == 1)
            #expect(categories[0] == "Computers")  // Old "Electronics" entry removed
        }
    }

    @Test("Edge case: Delete removes index entry")
    func deleteRemovesIndexEntry() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let kind = ScalarIndexKind()

        let testSubspace = Subspace(prefix: Tuple("ScalarTest", "Delete", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("category_idx")

        let index = Index(
            name: "Product_category",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "category"),
            subspaceKey: "category_idx",
            itemTypes: ["Product"]
        )

        let maintainer = ScalarIndexMaintainer<Product>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        let product = Product(productID: 1, category: "Electronics", price: 999, name: "Laptop", inStock: true)

        // Insert
        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: product, transaction: transaction)
        }

        // Verify entry exists
        try await database.withTransaction { transaction in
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
            #expect(count == 1)
        }

        // Delete
        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: product, newItem: nil as Product?, transaction: transaction)
        }

        // Verify entry is removed
        try await database.withTransaction { transaction in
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
            #expect(count == 0)
        }
    }

    @Test("Edge case: Boolean field indexing")
    func booleanFieldIndexing() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let kind = ScalarIndexKind()

        let testSubspace = Subspace(prefix: Tuple("ScalarTest", "Boolean", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("inStock_idx")

        let index = Index(
            name: "Product_inStock",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "inStock"),
            subspaceKey: "inStock_idx",
            itemTypes: ["Product"]
        )

        let maintainer = ScalarIndexMaintainer<Product>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        try await database.withTransaction { transaction in
            let inStock = Product(productID: 1, category: "Electronics", price: 999, name: "Laptop", inStock: true)
            let outOfStock = Product(productID: 2, category: "Electronics", price: 899, name: "Phone", inStock: false)

            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: inStock, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: outOfStock, transaction: transaction)
        }

        // Verify boolean values are indexed correctly
        try await database.withTransaction { transaction in
            let (beginKey, endKey) = indexSubspace.range()
            let sequence = transaction.getRange(
                beginSelector: .firstGreaterOrEqual(beginKey),
                endSelector: .firstGreaterOrEqual(endKey),
                snapshot: false
            )

            var entries: [(inStock: Bool, productID: Int64)] = []
            for try await (key, _) in sequence {
                let tuple = try indexSubspace.unpack(key)
                // Bool is stored as Int in Tuple
                let inStockValue = tuple[0]
                let inStock: Bool
                if let boolVal = inStockValue as? Bool {
                    inStock = boolVal
                } else if let intVal = inStockValue as? Int64 {
                    inStock = intVal != 0
                } else {
                    inStock = false
                }
                let productID = toInt64(tuple[1])
                entries.append((inStock, productID))
            }

            #expect(entries.count == 2)
            // false (0) comes before true (1) in lexicographic order
            #expect(entries[0].inStock == false)
            #expect(entries[0].productID == 2)
            #expect(entries[1].inStock == true)
            #expect(entries[1].productID == 1)
        }
    }

    @Test("Edge case: Empty string value")
    func emptyStringValue() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let kind = ScalarIndexKind()

        let testSubspace = Subspace(prefix: Tuple("ScalarTest", "EmptyString", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("category_idx")

        let index = Index(
            name: "Product_category",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "category"),
            subspaceKey: "category_idx",
            itemTypes: ["Product"]
        )

        let maintainer = ScalarIndexMaintainer<Product>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        try await database.withTransaction { transaction in
            let emptyCategory = Product(productID: 1, category: "", price: 999, name: "Unknown", inStock: true)
            let normalCategory = Product(productID: 2, category: "Electronics", price: 899, name: "Phone", inStock: true)

            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: emptyCategory, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: normalCategory, transaction: transaction)
        }

        // Verify empty string is indexed
        try await database.withTransaction { transaction in
            let (beginKey, endKey) = indexSubspace.range()
            let sequence = transaction.getRange(
                beginSelector: .firstGreaterOrEqual(beginKey),
                endSelector: .firstGreaterOrEqual(endKey),
                snapshot: false
            )

            var categories: [String] = []
            for try await (key, _) in sequence {
                let tuple = try indexSubspace.unpack(key)
                let category = tuple[0] as! String
                categories.append(category)
            }

            #expect(categories.count == 2)
            // Empty string comes first lexicographically
            #expect(categories[0] == "")
            #expect(categories[1] == "Electronics")
        }
    }

    @Test("Edge case: Unicode strings")
    func unicodeStrings() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let kind = ScalarIndexKind()

        let testSubspace = Subspace(prefix: Tuple("ScalarTest", "Unicode", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("category_idx")

        let index = Index(
            name: "Product_category",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "category"),
            subspaceKey: "category_idx",
            itemTypes: ["Product"]
        )

        let maintainer = ScalarIndexMaintainer<Product>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        try await database.withTransaction { transaction in
            // Japanese
            let japanese = Product(productID: 1, category: "電子機器", price: 999, name: "ノートパソコン", inStock: true)
            // Emoji
            let emoji = Product(productID: 2, category: "🎮 Games", price: 59, name: "Controller", inStock: true)
            // Chinese
            let chinese = Product(productID: 3, category: "书籍", price: 29, name: "小说", inStock: true)
            // Arabic
            let arabic = Product(productID: 4, category: "كتب", price: 19, name: "كتاب", inStock: true)

            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: japanese, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: emoji, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: chinese, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: arabic, transaction: transaction)
        }

        // Verify all unicode strings are indexed correctly
        try await database.withTransaction { transaction in
            let (beginKey, endKey) = indexSubspace.range()
            let sequence = transaction.getRange(
                beginSelector: .firstGreaterOrEqual(beginKey),
                endSelector: .firstGreaterOrEqual(endKey),
                snapshot: false
            )

            var categories: [String] = []
            for try await (key, _) in sequence {
                let tuple = try indexSubspace.unpack(key)
                let category = tuple[0] as! String
                categories.append(category)
            }

            #expect(categories.count == 4)

            // Verify all categories are stored (order depends on UTF-8 encoding)
            let expectedCategories = Set(["電子機器", "🎮 Games", "书籍", "كتب"])
            #expect(Set(categories) == expectedCategories)
        }
    }

    @Test("Edge case: Negative numbers")
    func negativeNumbers() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let kind = ScalarIndexKind()

        let testSubspace = Subspace(prefix: Tuple("ScalarTest", "Negative", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("price_idx")

        let index = Index(
            name: "Product_price",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "price"),
            subspaceKey: "price_idx",
            itemTypes: ["Product"]
        )

        let maintainer = ScalarIndexMaintainer<Product>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        try await database.withTransaction { transaction in
            // Insert products with negative, zero, and positive prices (for discount scenarios)
            let negative = Product(productID: 1, category: "Discount", price: -100, name: "Refund", inStock: true)
            let zero = Product(productID: 2, category: "Free", price: 0, name: "Sample", inStock: true)
            let positive = Product(productID: 3, category: "Normal", price: 100, name: "Regular", inStock: true)

            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: negative, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: zero, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: positive, transaction: transaction)
        }

        // Verify ordering: negative < zero < positive
        try await database.withTransaction { transaction in
            let (beginKey, endKey) = indexSubspace.range()
            let sequence = transaction.getRange(
                beginSelector: .firstGreaterOrEqual(beginKey),
                endSelector: .firstGreaterOrEqual(endKey),
                snapshot: false
            )

            var prices: [Int64] = []
            for try await (key, _) in sequence {
                let tuple = try indexSubspace.unpack(key)
                let price = toInt64(tuple[0])
                prices.append(price)
            }

            #expect(prices.count == 3)
            #expect(prices == [-100, 0, 100])  // Proper ordering
        }
    }

    @Test("Edge case: Large integers")
    func largeIntegers() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let kind = ScalarIndexKind()

        let testSubspace = Subspace(prefix: Tuple("ScalarTest", "LargeInt", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("price_idx")

        let index = Index(
            name: "Product_price",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "price"),
            subspaceKey: "price_idx",
            itemTypes: ["Product"]
        )

        let maintainer = ScalarIndexMaintainer<Product>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        try await database.withTransaction { transaction in
            let small = Product(productID: 1, category: "Test", price: 1, name: "Small", inStock: true)
            let large = Product(productID: 2, category: "Test", price: Int64.max - 1, name: "Large", inStock: true)
            let minValue = Product(productID: 3, category: "Test", price: Int64.min + 1, name: "Min", inStock: true)

            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: small, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: large, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: minValue, transaction: transaction)
        }

        // Verify large integers are handled correctly
        try await database.withTransaction { transaction in
            let (beginKey, endKey) = indexSubspace.range()
            let sequence = transaction.getRange(
                beginSelector: .firstGreaterOrEqual(beginKey),
                endSelector: .firstGreaterOrEqual(endKey),
                snapshot: false
            )

            var prices: [Int64] = []
            for try await (key, _) in sequence {
                let tuple = try indexSubspace.unpack(key)
                let price = toInt64(tuple[0])
                prices.append(price)
            }

            #expect(prices.count == 3)
            // Verify ordering: min < 1 < max
            #expect(prices[0] == Int64.min + 1)
            #expect(prices[1] == 1)
            #expect(prices[2] == Int64.max - 1)
        }
    }

    @Test("Edge case: computeIndexKeys returns expected key")
    func computeIndexKeysReturnsExpectedKey() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let kind = ScalarIndexKind()

        let testSubspace = Subspace(prefix: Tuple("ScalarTest", "ComputeKeys", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("category_idx")

        let index = Index(
            name: "Product_category",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "category"),
            subspaceKey: "category_idx",
            itemTypes: ["Product"]
        )

        let maintainer = ScalarIndexMaintainer<Product>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        let product = Product(productID: 42, category: "Electronics", price: 999, name: "Laptop", inStock: true)
        let productId = Tuple(Int64(42))

        // Compute expected keys
        let expectedKeys = try await maintainer.computeIndexKeys(for: product, id: productId)

        // Insert product
        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: product, transaction: transaction)
        }

        // Verify the key in database matches computed key
        try await database.withTransaction { transaction in
            let (beginKey, endKey) = indexSubspace.range()
            let sequence = transaction.getRange(
                beginSelector: .firstGreaterOrEqual(beginKey),
                endSelector: .firstGreaterOrEqual(endKey),
                snapshot: false
            )

            var storedKeys: [[UInt8]] = []
            for try await (key, _) in sequence {
                storedKeys.append(key)
            }

            #expect(storedKeys.count == 1)
            #expect(expectedKeys.count == 1)
            #expect(storedKeys[0] == expectedKeys[0])
        }
    }

    @Test("Edge case: scanItem builds index entry correctly")
    func scanItemBuildsIndexEntry() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let kind = ScalarIndexKind()

        let testSubspace = Subspace(prefix: Tuple("ScalarTest", "ScanItem", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("price_idx")

        let index = Index(
            name: "Product_price",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "price"),
            subspaceKey: "price_idx",
            itemTypes: ["Product"]
        )

        let maintainer = ScalarIndexMaintainer<Product>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Use scanItem to build index (batch indexing scenario)
        try await database.withTransaction { transaction in
            let product1 = Product(productID: 1, category: "Test", price: 100, name: "P1", inStock: true)
            let product2 = Product(productID: 2, category: "Test", price: 200, name: "P2", inStock: true)

            try await maintainer.scanItem(product1, id: Tuple(Int64(1)), transaction: transaction)
            try await maintainer.scanItem(product2, id: Tuple(Int64(2)), transaction: transaction)
        }

        // Verify index entries created by scanItem
        try await database.withTransaction { transaction in
            let (beginKey, endKey) = indexSubspace.range()
            let sequence = transaction.getRange(
                beginSelector: .firstGreaterOrEqual(beginKey),
                endSelector: .firstGreaterOrEqual(endKey),
                snapshot: false
            )

            var entries: [(price: Int64, id: Int64)] = []
            for try await (key, _) in sequence {
                let tuple = try indexSubspace.unpack(key)
                let price = toInt64(tuple[0])
                let id = toInt64(tuple[1])
                entries.append((price, id))
            }

            #expect(entries.count == 2)
            #expect(entries[0].price == 100)
            #expect(entries[0].id == 1)
            #expect(entries[1].price == 200)
            #expect(entries[1].id == 2)
        }
    }

    @Test("Edge case: Same value, same ID update is idempotent")
    func sameValueSameIdIsIdempotent() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let kind = ScalarIndexKind()

        let testSubspace = Subspace(prefix: Tuple("ScalarTest", "Idempotent", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("category_idx")

        let index = Index(
            name: "Product_category",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "category"),
            subspaceKey: "category_idx",
            itemTypes: ["Product"]
        )

        let maintainer = ScalarIndexMaintainer<Product>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        let product = Product(productID: 1, category: "Electronics", price: 999, name: "Laptop", inStock: true)

        // Insert same product multiple times
        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: nil as Product?, newItem: product, transaction: transaction)
            try await maintainer.updateIndex(oldItem: product, newItem: product, transaction: transaction)
            try await maintainer.updateIndex(oldItem: product, newItem: product, transaction: transaction)
        }

        // Should still only have 1 entry
        try await database.withTransaction { transaction in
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

            #expect(count == 1)
        }
    }
}

// MARK: - ScalarIndexKind Tests

@Suite("ScalarIndexKind Tests")
struct ScalarIndexKindTests {

    @Test("Default initialization")
    func testDefaultInit() {
        let kind = ScalarIndexKind()

        #expect(ScalarIndexKind.identifier == "scalar")
        #expect(ScalarIndexKind.subspaceStructure == .flat)
    }

    @Test("Equality")
    func testEquality() {
        let kind1 = ScalarIndexKind()
        let kind2 = ScalarIndexKind()

        #expect(kind1 == kind2)
    }

    @Test("Codable round-trip")
    func testCodable() throws {
        let kind = ScalarIndexKind()

        let encoder = JSONEncoder()
        let data = try encoder.encode(kind)

        let decoder = JSONDecoder()
        let decoded = try decoder.decode(ScalarIndexKind.self, from: data)

        #expect(type(of: decoded).identifier == "scalar")
    }
}
