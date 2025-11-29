// RankIndexLayerTests.swift
// Integration tests for RankIndexMaintainer (Ranking/leaderboard indexes)

import Testing
import Foundation
import FoundationDB
import FDBModel
import FDBCore
import FDBIndexing
import TestShared
@testable import RankIndexLayer

// MARK: - Leaderboard Tests

@Suite("Leaderboard Tests")
struct LeaderboardTests {

    @Test("Top-K: Get top 3 players")
    func getTop3Players() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("RankTest", "TopK", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("rank_idx")

        let kind = RankIndexKind(bucketSize: 100)
        let index = Index(
            name: "Player_score",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "score"),
            subspaceKey: "rank_idx",
            itemTypes: ["Player"]
        )

        let maintainer = RankIndexMaintainer<Player>(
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

        // Insert 5 players with different scores
        try await database.withTransaction { transaction in
            let p1 = Player(id: "player1", name: "Alice", score: 1000, level: 10)
            let p2 = Player(id: "player2", name: "Bob", score: 2500, level: 15)
            let p3 = Player(id: "player3", name: "Charlie", score: 1500, level: 12)
            let p4 = Player(id: "player4", name: "Diana", score: 3000, level: 20)
            let p5 = Player(id: "player5", name: "Eve", score: 800, level: 8)

            try await maintainer.updateIndex(oldItem: nil as Player?, newItem: p1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Player?, newItem: p2, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Player?, newItem: p3, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Player?, newItem: p4, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Player?, newItem: p5, transaction: transaction)
        }

        // Get top 3 players
        try await database.withTransaction { transaction in
            let topK = try await maintainer.getTopK(k: 3, transaction: transaction)

            #expect(topK.count == 3)

            // Should be sorted by score descending
            #expect(topK[0].score == 3000)  // Diana
            #expect(topK[1].score == 2500)  // Bob
            #expect(topK[2].score == 1500)  // Charlie

            // Verify primary keys
            #expect(topK[0].primaryKey[0] as! String == "player4")
            #expect(topK[1].primaryKey[0] as! String == "player2")
            #expect(topK[2].primaryKey[0] as! String == "player3")
        }
    }

    @Test("Top-K: k greater than total players returns all")
    func topKGreaterThanTotal() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("RankTest", "KGreater", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("rank_idx")

        let kind = RankIndexKind(bucketSize: 100)
        let index = Index(
            name: "Player_score",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "score"),
            subspaceKey: "rank_idx",
            itemTypes: ["Player"]
        )

        let maintainer = RankIndexMaintainer<Player>(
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

        // Insert 3 players
        try await database.withTransaction { transaction in
            let p1 = Player(id: "player1", name: "Alice", score: 1000, level: 10)
            let p2 = Player(id: "player2", name: "Bob", score: 2000, level: 15)
            let p3 = Player(id: "player3", name: "Charlie", score: 1500, level: 12)

            try await maintainer.updateIndex(oldItem: nil as Player?, newItem: p1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Player?, newItem: p2, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Player?, newItem: p3, transaction: transaction)
        }

        // Request top 10 but only 3 exist
        try await database.withTransaction { transaction in
            let topK = try await maintainer.getTopK(k: 10, transaction: transaction)

            #expect(topK.count == 3)
        }
    }

    @Test("Top-K: Empty leaderboard returns empty")
    func topKEmptyLeaderboard() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("RankTest", "Empty", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("rank_idx")

        let kind = RankIndexKind(bucketSize: 100)
        let index = Index(
            name: "Player_score",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "score"),
            subspaceKey: "rank_idx",
            itemTypes: ["Player"]
        )

        let maintainer = RankIndexMaintainer<Player>(
            index: index,
            kind: kind,
            subspace: indexSubspace,
            idExpression: FieldKeyExpression(fieldName: "id")
        )

        // Query empty leaderboard
        try await database.withTransaction { transaction in
            let topK = try await maintainer.getTopK(k: 5, transaction: transaction)

            #expect(topK.isEmpty)
        }
    }
}

@Suite("Rank Lookup Tests")
struct RankLookupTests {

    @Test("Get rank for specific score")
    func getRankForScore() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("RankTest", "GetRank", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("rank_idx")

        let kind = RankIndexKind(bucketSize: 100)
        let index = Index(
            name: "Player_score",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "score"),
            subspaceKey: "rank_idx",
            itemTypes: ["Player"]
        )

        let maintainer = RankIndexMaintainer<Player>(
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

        // Insert players: scores 1000, 1500, 2000, 2500, 3000
        try await database.withTransaction { transaction in
            let p1 = Player(id: "player1", name: "Alice", score: 1000, level: 10)
            let p2 = Player(id: "player2", name: "Bob", score: 2500, level: 15)
            let p3 = Player(id: "player3", name: "Charlie", score: 1500, level: 12)
            let p4 = Player(id: "player4", name: "Diana", score: 3000, level: 20)
            let p5 = Player(id: "player5", name: "Eve", score: 2000, level: 14)

            try await maintainer.updateIndex(oldItem: nil as Player?, newItem: p1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Player?, newItem: p2, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Player?, newItem: p3, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Player?, newItem: p4, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Player?, newItem: p5, transaction: transaction)
        }

        try await database.withTransaction { transaction in
            // Rank for score 2500 (Bob) - should be 1 (one player with 3000 is higher)
            let rank2500 = try await maintainer.getRank(score: 2500, transaction: transaction)
            #expect(rank2500 == 1)

            // Rank for score 1500 (Charlie) - should be 3 (3 players are higher: 3000, 2500, 2000)
            let rank1500 = try await maintainer.getRank(score: 1500, transaction: transaction)
            #expect(rank1500 == 3)

            // Rank for score 3000 (Diana, highest) - should be 0
            let rank3000 = try await maintainer.getRank(score: 3000, transaction: transaction)
            #expect(rank3000 == 0)

            // Rank for score 1000 (Alice, lowest) - should be 4
            let rank1000 = try await maintainer.getRank(score: 1000, transaction: transaction)
            #expect(rank1000 == 4)
        }
    }

    @Test("Get rank for non-existent score")
    func getRankForNonExistentScore() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("RankTest", "NonExistent", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("rank_idx")

        let kind = RankIndexKind(bucketSize: 100)
        let index = Index(
            name: "Player_score",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "score"),
            subspaceKey: "rank_idx",
            itemTypes: ["Player"]
        )

        let maintainer = RankIndexMaintainer<Player>(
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

        // Insert players
        try await database.withTransaction { transaction in
            let p1 = Player(id: "player1", name: "Alice", score: 1000, level: 10)
            let p2 = Player(id: "player2", name: "Bob", score: 3000, level: 20)

            try await maintainer.updateIndex(oldItem: nil as Player?, newItem: p1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Player?, newItem: p2, transaction: transaction)
        }

        try await database.withTransaction { transaction in
            // Rank for score 2000 (doesn't exist, but between 1000 and 3000)
            // Should be 1 (one player with 3000 is higher)
            let rank = try await maintainer.getRank(score: 2000, transaction: transaction)
            #expect(rank == 1)
        }
    }
}

@Suite("Score Update Tests")
struct ScoreUpdateTests {

    @Test("Update player score updates leaderboard")
    func updatePlayerScore() async throws {
        try await FDBTestSetup.shared.initialize()
        let database = try FDBClient.openDatabase()

        let testSubspace = Subspace(prefix: Tuple("RankTest", "Update", UUID().uuidString).pack())
        let indexSubspace = testSubspace.subspace("rank_idx")

        let kind = RankIndexKind(bucketSize: 100)
        let index = Index(
            name: "Player_score",
            kind: kind,
            rootExpression: FieldKeyExpression(fieldName: "score"),
            subspaceKey: "rank_idx",
            itemTypes: ["Player"]
        )

        let maintainer = RankIndexMaintainer<Player>(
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

        // Insert initial players
        try await database.withTransaction { transaction in
            let p1 = Player(id: "player1", name: "Alice", score: 1000, level: 10)
            let p2 = Player(id: "player2", name: "Bob", score: 2000, level: 15)

            try await maintainer.updateIndex(oldItem: nil as Player?, newItem: p1, transaction: transaction)
            try await maintainer.updateIndex(oldItem: nil as Player?, newItem: p2, transaction: transaction)
        }

        // Update Alice's score from 1000 to 2500 (should move to #1)
        try await database.withTransaction { transaction in
            let oldAlice = Player(id: "player1", name: "Alice", score: 1000, level: 10)
            let newAlice = Player(id: "player1", name: "Alice", score: 2500, level: 11)

            try await maintainer.updateIndex(oldItem: oldAlice, newItem: newAlice, transaction: transaction)
        }

        // Verify new leaderboard
        try await database.withTransaction { transaction in
            let topK = try await maintainer.getTopK(k: 2, transaction: transaction)

            #expect(topK.count == 2)
            #expect(topK[0].score == 2500)  // Alice is now #1
            #expect(topK[0].primaryKey[0] as! String == "player1")
            #expect(topK[1].score == 2000)  // Bob is #2
            #expect(topK[1].primaryKey[0] as! String == "player2")
        }
    }
}

@Suite("RankIndexKind Tests")
struct RankIndexKindTests {

    @Test("Default initialization")
    func testDefaultInit() {
        let kind = RankIndexKind()

        #expect(kind.bucketSize == 100)
    }

    @Test("Custom initialization")
    func testCustomInit() {
        let kind = RankIndexKind(bucketSize: 500)

        #expect(kind.bucketSize == 500)
    }

    @Test("Identifier")
    func testIdentifier() {
        #expect(RankIndexKind.identifier == "rank")
    }

    @Test("Subspace structure")
    func testSubspaceStructure() {
        #expect(RankIndexKind.subspaceStructure == .hierarchical)
    }
}
