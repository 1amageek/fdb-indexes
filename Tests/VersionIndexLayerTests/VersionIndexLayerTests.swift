// VersionIndexLayerTests.swift
// Integration tests for VersionIndexMaintainer (Version history indexes)

import Testing
import Foundation
import FoundationDB
import TestShared
import FDBModel
import FDBCore
import FDBIndexing
@testable import VersionIndexLayer

// MARK: - Version Index Tests

@Suite("Version History Tests")
struct VersionHistoryTests {

    @Test("Store multiple version snapshots")
    func storeMultipleVersionSnapshots() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("VersionTest", "Snapshots", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("version_idx")

        let kind = VersionIndexKind(strategy: .keepAll)
        let index = Index(
            name: "Document_version",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "documentID"),
            subspaceKey: "version_idx",
            itemTypes: ["Document"]
        )

        let maintainer = VersionIndexMaintainer<Document>(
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

        // Insert 3 versions of same document
        try await database.withTransaction { transaction in
            let doc1 = Document(documentID: 1, title: "Title v1", content: "Content v1", version: 1)
            try await maintainer.updateIndex(oldItem: nil as Document?, newItem: doc1, transaction: transaction)
        }

        // Small delay to ensure different commit versions
        try await Task.sleep(nanoseconds: 10_000_000)  // 10ms

        try await database.withTransaction { transaction in
            let doc2 = Document(documentID: 1, title: "Title v2", content: "Content v2", version: 2)
            let old = Document(documentID: 1, title: "Title v1", content: "Content v1", version: 1)
            try await maintainer.updateIndex(oldItem: old, newItem: doc2, transaction: transaction)
        }

        try await Task.sleep(nanoseconds: 10_000_000)  // 10ms

        try await database.withTransaction { transaction in
            let doc3 = Document(documentID: 1, title: "Title v3", content: "Content v3", version: 3)
            let old = Document(documentID: 1, title: "Title v2", content: "Content v2", version: 2)
            try await maintainer.updateIndex(oldItem: old, newItem: doc3, transaction: transaction)
        }

        // Retrieve version history
        try await database.withTransaction { transaction in
            let history = try await maintainer.getVersionHistory(
                primaryKey: [1 as Int64],
                transaction: transaction
            )

            // Should have 3 versions
            #expect(history.count == 3)

            // Verify versions are in order (newest first)
            if history.count >= 2 {
                #expect(history[0].version > history[1].version)
            }
        }
    }

    @Test("Retrieve version history with limit")
    func retrieveVersionHistoryWithLimit() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("VersionTest", "Limit", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("version_idx")

        let kind = VersionIndexKind(strategy: .keepAll)
        let index = Index(
            name: "Document_version",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "documentID"),
            subspaceKey: "version_idx",
            itemTypes: ["Document"]
        )

        let maintainer = VersionIndexMaintainer<Document>(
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

        // Insert 5 versions
        for v in 1...5 {
            try await database.withTransaction { transaction in
                let doc = Document(documentID: 1, title: "Title v\(v)", content: "Content v\(v)", version: v)
                let old = v > 1 ? Document(documentID: 1, title: "Title v\(v-1)", content: "Content v\(v-1)", version: v-1) : nil
                try await maintainer.updateIndex(oldItem: old, newItem: doc, transaction: transaction)
            }
            try await Task.sleep(nanoseconds: 10_000_000)  // 10ms
        }

        // Retrieve only last 3 versions
        try await database.withTransaction { transaction in
            let history = try await maintainer.getVersionHistory(
                primaryKey: [1 as Int64],
                limit: 3,
                transaction: transaction
            )

            #expect(history.count == 3)
        }
    }

    @Test("Empty history for non-existent document")
    func emptyHistoryForNonExistent() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("VersionTest", "Empty", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("version_idx")

        let kind = VersionIndexKind(strategy: .keepAll)
        let index = Index(
            name: "Document_version",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "documentID"),
            subspaceKey: "version_idx",
            itemTypes: ["Document"]
        )

        let maintainer = VersionIndexMaintainer<Document>(
            index: index,
            kind: kind,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Query version history for non-existent document
        try await database.withTransaction { transaction in
            let history = try await maintainer.getVersionHistory(
                primaryKey: [999 as Int64],
                transaction: transaction
            )

            #expect(history.isEmpty)
        }
    }
}

@Suite("Version Retention Strategy Tests")
struct VersionRetentionStrategyTests {

    @Test("keepLast(N): Retains only last N versions")
    func keepLastNVersions() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("VersionTest", "KeepLast", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("version_idx")

        let kind = VersionIndexKind(strategy: .keepLast(3))  // Keep only last 3
        let index = Index(
            name: "Document_version",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "documentID"),
            subspaceKey: "version_idx",
            itemTypes: ["Document"]
        )

        let maintainer = VersionIndexMaintainer<Document>(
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

        // Insert 5 versions (should keep only last 3)
        for v in 1...5 {
            try await database.withTransaction { transaction in
                let doc = Document(documentID: 1, title: "Title v\(v)", content: "Content v\(v)", version: v)
                let old = v > 1 ? Document(documentID: 1, title: "Title v\(v-1)", content: "Content v\(v-1)", version: v-1) : nil
                try await maintainer.updateIndex(oldItem: old, newItem: doc, transaction: transaction)
            }
            try await Task.sleep(nanoseconds: 10_000_000)  // 10ms
        }

        // Verify only 3 versions remain
        try await database.withTransaction { transaction in
            let history = try await maintainer.getVersionHistory(
                primaryKey: [1 as Int64],
                transaction: transaction
            )

            #expect(history.count == 3)
        }
    }

    @Test("keepAll: Retains all versions")
    func keepAllVersions() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("VersionTest", "KeepAll", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("version_idx")

        let kind = VersionIndexKind(strategy: .keepAll)
        let index = Index(
            name: "Document_version",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "documentID"),
            subspaceKey: "version_idx",
            itemTypes: ["Document"]
        )

        let maintainer = VersionIndexMaintainer<Document>(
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

        // Insert 5 versions (all should be kept)
        for v in 1...5 {
            try await database.withTransaction { transaction in
                let doc = Document(documentID: 1, title: "Title v\(v)", content: "Content v\(v)", version: v)
                let old = v > 1 ? Document(documentID: 1, title: "Title v\(v-1)", content: "Content v\(v-1)", version: v-1) : nil
                try await maintainer.updateIndex(oldItem: old, newItem: doc, transaction: transaction)
            }
            try await Task.sleep(nanoseconds: 10_000_000)  // 10ms
        }

        // Verify all 5 versions are kept
        try await database.withTransaction { transaction in
            let history = try await maintainer.getVersionHistory(
                primaryKey: [1 as Int64],
                transaction: transaction
            )

            #expect(history.count == 5)
        }
    }

    @Test("Multiple documents have independent version histories")
    func multipleDocsIndependentHistories() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("VersionTest", "MultiDocs", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("version_idx")

        let kind = VersionIndexKind(strategy: .keepAll)
        let index = Index(
            name: "Document_version",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "documentID"),
            subspaceKey: "version_idx",
            itemTypes: ["Document"]
        )

        let maintainer = VersionIndexMaintainer<Document>(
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

        // Insert 2 versions for doc1
        for v in 1...2 {
            try await database.withTransaction { transaction in
                let doc = Document(documentID: 1, title: "Doc1 v\(v)", content: "Content1 v\(v)", version: v)
                let old = v > 1 ? Document(documentID: 1, title: "Doc1 v\(v-1)", content: "Content1 v\(v-1)", version: v-1) : nil
                try await maintainer.updateIndex(oldItem: old, newItem: doc, transaction: transaction)
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        // Insert 3 versions for doc2
        for v in 1...3 {
            try await database.withTransaction { transaction in
                let doc = Document(documentID: 2, title: "Doc2 v\(v)", content: "Content2 v\(v)", version: v)
                let old = v > 1 ? Document(documentID: 2, title: "Doc2 v\(v-1)", content: "Content2 v\(v-1)", version: v-1) : nil
                try await maintainer.updateIndex(oldItem: old, newItem: doc, transaction: transaction)
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        // Verify doc1 has 2 versions
        try await database.withTransaction { transaction in
            let history1 = try await maintainer.getVersionHistory(
                primaryKey: [1 as Int64],
                transaction: transaction
            )
            #expect(history1.count == 2)
        }

        // Verify doc2 has 3 versions
        try await database.withTransaction { transaction in
            let history2 = try await maintainer.getVersionHistory(
                primaryKey: [2 as Int64],
                transaction: transaction
            )
            #expect(history2.count == 3)
        }
    }
}
