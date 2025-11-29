// FullTextIndexLayerTests.swift
// Tests for FullTextIndexLayer

import Testing
import Foundation
import FoundationDB
import FDBModel
import FDBCore
import FDBIndexing
import TestShared
@testable import FullTextIndexLayer

@Suite("FullTextIndexKind Tests")
struct FullTextIndexKindTests {

    @Test("Default initialization")
    func testDefaultInit() {
        let kind = FullTextIndexKind()

        #expect(kind.tokenizer == .simple)
        #expect(kind.storePositions == true)
        #expect(kind.ngramSize == 3)
        #expect(kind.minTermLength == 2)
    }

    @Test("Custom initialization")
    func testCustomInit() {
        let kind = FullTextIndexKind(
            tokenizer: .stem,
            storePositions: false,
            ngramSize: 4,
            minTermLength: 3
        )

        #expect(kind.tokenizer == .stem)
        #expect(kind.storePositions == false)
        #expect(kind.ngramSize == 4)
        #expect(kind.minTermLength == 3)
    }

    @Test("Identifier")
    func testIdentifier() {
        #expect(FullTextIndexKind.identifier == "fulltext")
    }

    @Test("Subspace structure")
    func testSubspaceStructure() {
        #expect(FullTextIndexKind.subspaceStructure == .hierarchical)
    }

    @Test("Equality")
    func testEquality() {
        let kind1 = FullTextIndexKind(tokenizer: .simple, storePositions: true)
        let kind2 = FullTextIndexKind(tokenizer: .simple, storePositions: true)
        let kind3 = FullTextIndexKind(tokenizer: .stem, storePositions: true)

        #expect(kind1 == kind2)
        #expect(kind1 != kind3)
    }

    @Test("Hashable")
    func testHashable() {
        let kind1 = FullTextIndexKind(tokenizer: .simple, storePositions: true)
        let kind2 = FullTextIndexKind(tokenizer: .simple, storePositions: true)

        var set: Set<FullTextIndexKind> = []
        set.insert(kind1)
        set.insert(kind2)

        #expect(set.count == 1)
    }

    @Test("Type validation - valid types")
    func testValidTypes() throws {
        try FullTextIndexKind.validateTypes([String.self])
        try FullTextIndexKind.validateTypes([String.self, String.self])
    }

    @Test("Type validation - empty throws")
    func testEmptyTypesThrows() {
        #expect(throws: FullTextIndexError.self) {
            try FullTextIndexKind.validateTypes([])
        }
    }
}

@Suite("TokenizationStrategy Tests")
struct TokenizationStrategyTests {

    @Test("All strategies are valid")
    func testAllStrategies() {
        let strategies: [TokenizationStrategy] = [.simple, .stem, .ngram, .keyword]
        #expect(strategies.count == 4)
    }

    @Test("Raw values")
    func testRawValues() {
        #expect(TokenizationStrategy.simple.rawValue == "simple")
        #expect(TokenizationStrategy.stem.rawValue == "stem")
        #expect(TokenizationStrategy.ngram.rawValue == "ngram")
        #expect(TokenizationStrategy.keyword.rawValue == "keyword")
    }
}

@Suite("FullTextIndexMaintainer Integration Tests")
struct FullTextIndexMaintainerTests {

    @Test("Index article and search term")
    func indexAndSearchTerm() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("FullTextTest", "Search", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("fulltext_idx")

        let kind = FullTextIndexKind(tokenizer: .simple, storePositions: true)
        let index = Index(
            name: "Article_body",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "body"),
            subspaceKey: "fulltext_idx",
            itemTypes: ["Article"]
        )

        let maintainer = FullTextIndexMaintainer<Article>(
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

        // Insert articles
        try await database.withTransaction { transaction in
            let article1 = Article(id: "article1", title: "Swift Programming", body: "Swift is a powerful programming language")
            let article2 = Article(id: "article2", title: "Python Guide", body: "Python is a popular language for machine learning")
            let article3 = Article(id: "article3", title: "Rust Tutorial", body: "Rust is a systems programming language")

            try await maintainer.updateIndex(oldItem: nil as Article?, newItem: article1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Article?, newItem: article2, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Article?, newItem: article3, transaction: transaction)
        }

        // Search for "language"
        try await database.withTransaction { transaction in
            let results = try await maintainer.searchTerm("language", transaction: transaction)

            // All 3 articles contain "language"
            #expect(results.count == 3)
        }

        // Search for "swift"
        try await database.withTransaction { transaction in
            let results = try await maintainer.searchTerm("swift", transaction: transaction)

            // Only article1 contains "swift"
            #expect(results.count == 1)
            // The result elements should contain the article ID
            let firstResult = results[0]
            #expect(!firstResult.isEmpty)
        }
    }

    @Test("AND query")
    func andQuery() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("FullTextTest", "AND", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("fulltext_idx")

        let kind = FullTextIndexKind(tokenizer: .simple, storePositions: true)
        let index = Index(
            name: "Article_body",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "body"),
            subspaceKey: "fulltext_idx",
            itemTypes: ["Article"]
        )

        let maintainer = FullTextIndexMaintainer<Article>(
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

        // Insert articles
        try await database.withTransaction { transaction in
            let article1 = Article(id: "article1", title: "Swift Programming", body: "Swift is a powerful programming language")
            let article2 = Article(id: "article2", title: "Python Guide", body: "Python is popular programming language")
            let article3 = Article(id: "article3", title: "Rust Tutorial", body: "Rust is a systems language")

            try await maintainer.updateIndex(oldItem: nil as Article?, newItem: article1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Article?, newItem: article2, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Article?, newItem: article3, transaction: transaction)
        }

        // Search for "programming" AND "language"
        try await database.withTransaction { transaction in
            let results = try await maintainer.searchTermsAND(["programming", "language"], transaction: transaction)

            // Only article1 and article2 contain both terms
            #expect(results.count == 2)
        }
    }

    @Test("OR query")
    func orQuery() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("FullTextTest", "OR", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("fulltext_idx")

        let kind = FullTextIndexKind(tokenizer: .simple, storePositions: true)
        let index = Index(
            name: "Article_body",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "body"),
            subspaceKey: "fulltext_idx",
            itemTypes: ["Article"]
        )

        let maintainer = FullTextIndexMaintainer<Article>(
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

        // Insert articles
        try await database.withTransaction { transaction in
            let article1 = Article(id: "article1", title: "Swift Programming", body: "Swift is powerful")
            let article2 = Article(id: "article2", title: "Python Guide", body: "Python is popular")
            let article3 = Article(id: "article3", title: "Rust Tutorial", body: "Rust is fast")

            try await maintainer.updateIndex(oldItem: nil as Article?, newItem: article1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Article?, newItem: article2, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Article?, newItem: article3, transaction: transaction)
        }

        // Search for "swift" OR "python"
        try await database.withTransaction { transaction in
            let results = try await maintainer.searchTermsOR(["swift", "python"], transaction: transaction)

            // article1 and article2 contain either term
            #expect(results.count == 2)
        }
    }

    @Test("Update article removes old terms")
    func updateArticle() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("FullTextTest", "Update", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("fulltext_idx")

        let kind = FullTextIndexKind(tokenizer: .simple, storePositions: true)
        let index = Index(
            name: "Article_body",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "body"),
            subspaceKey: "fulltext_idx",
            itemTypes: ["Article"]
        )

        let maintainer = FullTextIndexMaintainer<Article>(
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

        // Insert article
        try await database.withTransaction { transaction in
            let article = Article(id: "article1", title: "Swift Guide", body: "Swift programming language")
            try await maintainer.updateIndex(oldItem: nil as Article?, newItem: article, transaction: transaction)
        }

        // Verify "swift" is indexed
        try await database.withTransaction { transaction in
            let results = try await maintainer.searchTerm("swift", transaction: transaction)
            #expect(results.count == 1)
        }

        // Update article with different content
        try await database.withTransaction { transaction in
            let oldArticle = Article(id: "article1", title: "Swift Guide", body: "Swift programming language")
            let newArticle = Article(id: "article1", title: "Python Guide", body: "Python programming language")
            try await maintainer.updateIndex(oldItem: oldArticle, newItem: newArticle, transaction: transaction)
        }

        // Verify "swift" is no longer indexed
        try await database.withTransaction { transaction in
            let swiftResults = try await maintainer.searchTerm("swift", transaction: transaction)
            #expect(swiftResults.count == 0)

            let pythonResults = try await maintainer.searchTerm("python", transaction: transaction)
            #expect(pythonResults.count == 1)
        }
    }
}
