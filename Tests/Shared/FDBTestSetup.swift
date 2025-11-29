// FDBTestSetup.swift
// Shared FDB initialization for all test targets

import Foundation
import FoundationDB

/// Shared FDB initialization singleton for all tests
///
/// This actor ensures FDBClient.initialize() is called only once
/// across all test suites, preventing "API version may be set only once" errors.
public actor FDBTestSetup {
    public static let shared = FDBTestSetup()
    private var initTask: Task<Void, Error>?

    private init() {}

    public func initialize() async throws {
        if let task = initTask {
            return try await task.value
        }

        let task = Task {
            try await FDBClient.initialize()
        }
        initTask = task
        try await task.value
    }
}
