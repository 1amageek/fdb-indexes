// AggregationIndexLayerTests.swift
// Integration tests for AggregationIndexLayer with FoundationDB

import Testing
import Foundation
import FDBModel
import FDBCore
import FDBIndexing
import FoundationDB
import TestShared
@testable import AggregationIndexLayer

// MARK: - COUNT Index Tests

@Suite("COUNT Aggregation Tests")
struct CountAggregationTests {

    @Test("COUNT: Increments on insert")
    func countIncrementsOnInsert() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("AggregationTest", "Count", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("count_idx")

        let index = Index(
            name: "Sale_category_count",
            kind: CountIndexKind(),
            rootExpression: FieldKeyExpression(fieldName: "category"),
            subspaceKey: "count_idx",
            itemTypes: ["Sale"]
        )

        let maintainer = CountIndexMaintainer<Sale>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Clear test data
        try await database.withTransaction { transaction in
            let range = indexSubspace.range()
            transaction.clearRange(beginKey: range.begin, endKey: range.end)
        }

        // Insert 5 sales in "electronics" category
        try await database.withTransaction { transaction in
            for i in 1...5 {
                let sale = Sale(id: Int64(i), category: "electronics", amount: Int64(i * 100), quantity: Int64(i))
                try await maintainer.updateIndex(oldItem: nil as Sale?, newItem: sale, transaction: transaction)
            }
        }

        // Verify count
        try await database.withTransaction { transaction in
            let count = try await maintainer.getCount(
                groupingValues: ["electronics"],
                transaction: transaction
            )
            #expect(count == 5)
        }
    }

    @Test("COUNT: Decrements on delete")
    func countDecrementsOnDelete() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("AggregationTest", "CountDel", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("count_idx")

        let index = Index(
            name: "Sale_category_count",
            kind: CountIndexKind(),
            rootExpression: FieldKeyExpression(fieldName: "category"),
            subspaceKey: "count_idx",
            itemTypes: ["Sale"]
        )

        let maintainer = CountIndexMaintainer<Sale>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Clear test data
        try await database.withTransaction { transaction in
            let range = indexSubspace.range()
            transaction.clearRange(beginKey: range.begin, endKey: range.end)
        }

        // Insert 5 sales
        let sales = (1...5).map { Sale(id: Int64($0), category: "electronics", amount: Int64($0 * 100), quantity: Int64($0)) }
        try await database.withTransaction { transaction in
            for sale in sales {
                try await maintainer.updateIndex(oldItem: nil as Sale?, newItem: sale, transaction: transaction)
            }
        }

        // Delete 2 sales
        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: sales[0], newItem: nil as Sale?, transaction: transaction)
            try await maintainer.updateIndex(oldItem: sales[1], newItem: nil as Sale?, transaction: transaction)
        }

        // Verify count: 5 - 2 = 3
        try await database.withTransaction { transaction in
            let count = try await maintainer.getCount(
                groupingValues: ["electronics"],
                transaction: transaction
            )
            #expect(count == 3)
        }
    }

    @Test("COUNT: Returns 0 for non-existent groups")
    func countReturnsZeroForNonExistent() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("AggregationTest", "CountZero", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("count_idx")

        let index = Index(
            name: "Sale_category_count",
            kind: CountIndexKind(),
            rootExpression: FieldKeyExpression(fieldName: "category"),
            subspaceKey: "count_idx",
            itemTypes: ["Sale"]
        )

        let maintainer = CountIndexMaintainer<Sale>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Clear test data
        try await database.withTransaction { transaction in
            let range = indexSubspace.range()
            transaction.clearRange(beginKey: range.begin, endKey: range.end)
        }

        // Query non-existent category
        try await database.withTransaction { transaction in
            let count = try await maintainer.getCount(
                groupingValues: ["non_existent"],
                transaction: transaction
            )
            #expect(count == 0)
        }
    }

    @Test("COUNT: Multiple categories are independent")
    func countMultipleCategoriesIndependent() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("AggregationTest", "CountMulti", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("count_idx")

        let index = Index(
            name: "Sale_category_count",
            kind: CountIndexKind(),
            rootExpression: FieldKeyExpression(fieldName: "category"),
            subspaceKey: "count_idx",
            itemTypes: ["Sale"]
        )

        let maintainer = CountIndexMaintainer<Sale>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Clear test data
        try await database.withTransaction { transaction in
            let range = indexSubspace.range()
            transaction.clearRange(beginKey: range.begin, endKey: range.end)
        }

        // Insert sales in different categories
        try await database.withTransaction { transaction in
            for i in 1...3 {
                let sale = Sale(id: Int64(i), category: "electronics", amount: 100, quantity: 1)
                try await maintainer.updateIndex(oldItem: nil as Sale?, newItem: sale, transaction: transaction)
            }
            for i in 4...5 {
                let sale = Sale(id: Int64(i), category: "clothing", amount: 100, quantity: 1)
                try await maintainer.updateIndex(oldItem: nil as Sale?, newItem: sale, transaction: transaction)
            }
        }

        // Verify counts
        try await database.withTransaction { transaction in
            let electronicsCount = try await maintainer.getCount(groupingValues: ["electronics"], transaction: transaction)
            let clothingCount = try await maintainer.getCount(groupingValues: ["clothing"], transaction: transaction)

            #expect(electronicsCount == 3)
            #expect(clothingCount == 2)
        }
    }
}

// MARK: - SUM Index Tests

@Suite("SUM Aggregation Tests")
struct SumAggregationTests {

    @Test("SUM: Accumulates amounts correctly")
    func sumAccumulatesCorrectly() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("AggregationTest", "Sum", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("sum_idx")

        let index = Index(
            name: "Sale_category_amount_sum",
            kind: SumIndexKind(),
            rootExpression: ConcatenateKeyExpression(children: [
                FieldKeyExpression(fieldName: "category"),
                FieldKeyExpression(fieldName: "amount")
            ]),
            subspaceKey: "sum_idx",
            itemTypes: ["Sale"]
        )

        let maintainer = SumIndexMaintainer<Sale>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Clear test data
        try await database.withTransaction { transaction in
            let range = indexSubspace.range()
            transaction.clearRange(beginKey: range.begin, endKey: range.end)
        }

        // Insert sales with different amounts: 1000, 2000, 3000
        try await database.withTransaction { transaction in
            let sale1 = Sale(id: 1, category: "electronics", amount: 1000, quantity: 1)
            let sale2 = Sale(id: 2, category: "electronics", amount: 2000, quantity: 1)
            let sale3 = Sale(id: 3, category: "electronics", amount: 3000, quantity: 1)

            try await maintainer.updateIndex(oldItem: nil as Sale?, newItem: sale1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Sale?, newItem: sale2, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Sale?, newItem: sale3, transaction: transaction)
        }

        // Verify sum: 1000 + 2000 + 3000 = 6000
        try await database.withTransaction { transaction in
            let sum = try await maintainer.getSum(
                groupingValues: ["electronics"],
                transaction: transaction
            )
            #expect(sum == 6000.0)
        }
    }

    @Test("SUM: Handles delete correctly")
    func sumHandlesDeleteCorrectly() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("AggregationTest", "SumDel", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("sum_idx")

        let index = Index(
            name: "Sale_category_amount_sum",
            kind: SumIndexKind(),
            rootExpression: ConcatenateKeyExpression(children: [
                FieldKeyExpression(fieldName: "category"),
                FieldKeyExpression(fieldName: "amount")
            ]),
            subspaceKey: "sum_idx",
            itemTypes: ["Sale"]
        )

        let maintainer = SumIndexMaintainer<Sale>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Clear test data
        try await database.withTransaction { transaction in
            let range = indexSubspace.range()
            transaction.clearRange(beginKey: range.begin, endKey: range.end)
        }

        // Insert sales
        let sale1 = Sale(id: 1, category: "electronics", amount: 1000, quantity: 1)
        let sale2 = Sale(id: 2, category: "electronics", amount: 2000, quantity: 1)
        let sale3 = Sale(id: 3, category: "electronics", amount: 3000, quantity: 1)

        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: nil as Sale?, newItem: sale1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Sale?, newItem: sale2, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Sale?, newItem: sale3, transaction: transaction)
        }

        // Delete sale2 (2000)
        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: sale2, newItem: nil as Sale?, transaction: transaction)
        }

        // Verify sum: 6000 - 2000 = 4000
        try await database.withTransaction { transaction in
            let sum = try await maintainer.getSum(
                groupingValues: ["electronics"],
                transaction: transaction
            )
            #expect(sum == 4000.0)
        }
    }
}

// MARK: - MIN/MAX Index Tests

@Suite("MIN/MAX Aggregation Tests")
struct MinMaxAggregationTests {

    @Test("MIN: Get minimum value by grouping")
    func minGetMinimumValue() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("AggregationTest", "Min", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("min_idx")

        let index = Index(
            name: "Sale_category_amount_min",
            kind: MinIndexKind(),
            rootExpression: ConcatenateKeyExpression(children: [
                FieldKeyExpression(fieldName: "category"),
                FieldKeyExpression(fieldName: "amount")
            ]),
            subspaceKey: "min_idx",
            itemTypes: ["Sale"]
        )

        let maintainer = MinIndexMaintainer<Sale>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Clear test data
        try await database.withTransaction { transaction in
            let range = indexSubspace.range()
            transaction.clearRange(beginKey: range.begin, endKey: range.end)
        }

        // Insert sales: Electronics: $500, $1000, $2000
        try await database.withTransaction { transaction in
            let sale1 = Sale(id: 1, category: "Electronics", amount: 1000, quantity: 1)
            let sale2 = Sale(id: 2, category: "Electronics", amount: 500, quantity: 1)
            let sale3 = Sale(id: 3, category: "Electronics", amount: 2000, quantity: 1)

            try await maintainer.updateIndex(oldItem: nil as Sale?, newItem: sale1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Sale?, newItem: sale2, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Sale?, newItem: sale3, transaction: transaction)
        }

        // Get minimum
        try await database.withTransaction { transaction in
            let min = try await maintainer.getMin(
                groupingValues: ["Electronics"],
                transaction: transaction
            )
            #expect(min == 500)
        }
    }

    @Test("MAX: Get maximum value by grouping")
    func maxGetMaximumValue() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("AggregationTest", "Max", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("max_idx")

        let index = Index(
            name: "Sale_category_amount_max",
            kind: MaxIndexKind(),
            rootExpression: ConcatenateKeyExpression(children: [
                FieldKeyExpression(fieldName: "category"),
                FieldKeyExpression(fieldName: "amount")
            ]),
            subspaceKey: "max_idx",
            itemTypes: ["Sale"]
        )

        let maintainer = MaxIndexMaintainer<Sale>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Clear test data
        try await database.withTransaction { transaction in
            let range = indexSubspace.range()
            transaction.clearRange(beginKey: range.begin, endKey: range.end)
        }

        // Insert sales: Electronics: $500, $1000, $2000
        try await database.withTransaction { transaction in
            let sale1 = Sale(id: 1, category: "Electronics", amount: 1000, quantity: 1)
            let sale2 = Sale(id: 2, category: "Electronics", amount: 500, quantity: 1)
            let sale3 = Sale(id: 3, category: "Electronics", amount: 2000, quantity: 1)

            try await maintainer.updateIndex(oldItem: nil as Sale?, newItem: sale1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Sale?, newItem: sale2, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Sale?, newItem: sale3, transaction: transaction)
        }

        // Get maximum
        try await database.withTransaction { transaction in
            let max = try await maintainer.getMax(
                groupingValues: ["Electronics"],
                transaction: transaction
            )
            #expect(max == 2000)
        }
    }
}

// MARK: - AVERAGE Index Tests

@Suite("AVERAGE Aggregation Tests")
struct AverageAggregationTests {

    @Test("AVERAGE: Calculates correct average")
    func averageCalculatesCorrectly() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("AggregationTest", "Average", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("avg_idx")

        let index = Index(
            name: "Sale_category_amount_avg",
            kind: AverageIndexKind(),
            rootExpression: ConcatenateKeyExpression(children: [
                FieldKeyExpression(fieldName: "category"),
                FieldKeyExpression(fieldName: "amount")
            ]),
            subspaceKey: "avg_idx",
            itemTypes: ["Sale"]
        )

        let maintainer = AverageIndexMaintainer<Sale>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Clear test data
        try await database.withTransaction { transaction in
            let range = indexSubspace.range()
            transaction.clearRange(beginKey: range.begin, endKey: range.end)
        }

        // Insert sales: 100, 200, 300, 400, 500 (average = 300)
        try await database.withTransaction { transaction in
            for i in 1...5 {
                let sale = Sale(id: Int64(i), category: "electronics", amount: Int64(i * 100), quantity: 1)
                try await maintainer.updateIndex(oldItem: nil as Sale?, newItem: sale, transaction: transaction)
            }
        }

        // Verify average: (100 + 200 + 300 + 400 + 500) / 5 = 300
        try await database.withTransaction { transaction in
            let (sum, count, average) = try await maintainer.getAverage(
                groupingValues: ["electronics"],
                transaction: transaction
            )
            #expect(sum == 1500.0)
            #expect(count == 5)
            #expect(average == 300.0)
        }
    }

    @Test("AVERAGE: Handles delete correctly")
    func averageHandlesDeleteCorrectly() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("AggregationTest", "AvgDel", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("avg_idx")

        let index = Index(
            name: "Sale_category_amount_avg",
            kind: AverageIndexKind(),
            rootExpression: ConcatenateKeyExpression(children: [
                FieldKeyExpression(fieldName: "category"),
                FieldKeyExpression(fieldName: "amount")
            ]),
            subspaceKey: "avg_idx",
            itemTypes: ["Sale"]
        )

        let maintainer = AverageIndexMaintainer<Sale>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Clear test data
        try await database.withTransaction { transaction in
            let range = indexSubspace.range()
            transaction.clearRange(beginKey: range.begin, endKey: range.end)
        }

        // Insert sales: 100, 200, 300
        let sale1 = Sale(id: 1, category: "electronics", amount: 100, quantity: 1)
        let sale2 = Sale(id: 2, category: "electronics", amount: 200, quantity: 1)
        let sale3 = Sale(id: 3, category: "electronics", amount: 300, quantity: 1)

        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: nil as Sale?, newItem: sale1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Sale?, newItem: sale2, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Sale?, newItem: sale3, transaction: transaction)
        }

        // Delete sale2 (200)
        try await database.withTransaction { transaction in
            try await maintainer.updateIndex(oldItem: sale2, newItem: nil as Sale?, transaction: transaction)
        }

        // Verify average: (100 + 300) / 2 = 200
        try await database.withTransaction { transaction in
            let (sum, count, average) = try await maintainer.getAverage(
                groupingValues: ["electronics"],
                transaction: transaction
            )
            #expect(sum == 400.0)
            #expect(count == 2)
            #expect(average == 200.0)
        }
    }

    @Test("AVERAGE: Throws error for zero count")
    func averageThrowsErrorForZeroCount() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("AggregationTest", "AvgZero", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("avg_idx")

        let index = Index(
            name: "Sale_category_amount_avg",
            kind: AverageIndexKind(),
            rootExpression: ConcatenateKeyExpression(children: [
                FieldKeyExpression(fieldName: "category"),
                FieldKeyExpression(fieldName: "amount")
            ]),
            subspaceKey: "avg_idx",
            itemTypes: ["Sale"]
        )

        let maintainer = AverageIndexMaintainer<Sale>(
            index: index,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Clear test data
        try await database.withTransaction { transaction in
            let range = indexSubspace.range()
            transaction.clearRange(beginKey: range.begin, endKey: range.end)
        }

        // Query non-existent category (should throw error)
        await #expect(performing: {
            try await database.withTransaction { transaction in
                _ = try await maintainer.getAverage(
                    groupingValues: ["nonexistent"],
                    transaction: transaction
                )
            }
        }, throws: { error in
            if let indexError = error as? IndexError {
                switch indexError {
                case .noData:
                    return true
                default:
                    return false
                }
            }
            return false
        })
    }
}
