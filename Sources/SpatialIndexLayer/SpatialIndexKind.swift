// SpatialIndexKind.swift
// SpatialIndexLayer - Geospatial indexing with S2/Morton encoding
//
// Provides geospatial queries using S2 Geometry or Morton Code encoding.

import Foundation
import FDBModel
import FDBCore
import FDBIndexing
import FoundationDB

/// Spatial encoding type
public enum SpatialEncoding: String, Sendable, Codable, Hashable {
    /// S2 Geometry encoding (Hilbert curve on sphere)
    /// Best for: Geographic coordinates (latitude/longitude)
    case s2

    /// Morton Code encoding (Z-order curve)
    /// Best for: Cartesian coordinates (x, y, z)
    case morton
}

/// Spatial index kind for geospatial queries
///
/// **Purpose**: Spatial indexing for location-based queries
/// - Radius queries (find within N meters)
/// - Bounding box queries (find in rectangle)
/// - Multiple encoding schemes (S2 Geometry, Morton Code)
///
/// **Index Structure**:
/// ```
/// Key: [indexSubspace][spatialCode][primaryKey]
/// Value: '' (empty)
/// ```
///
/// **Usage**:
/// ```swift
/// @Persistable
/// struct Restaurant {
///     var id: String = ULID().ulidString
///
///     #Index<Restaurant>(
///         [\.latitude, \.longitude],
///         type: SpatialIndexKind(
///             encoding: .s2,
///             level: 15
///         )
///     )
///
///     var latitude: Double
///     var longitude: Double
/// }
/// ```
public struct SpatialIndexKind: IndexKind {
    /// Identifier: "spatial"
    public static let identifier = "spatial"

    /// Subspace structure: flat
    public static let subspaceStructure = SubspaceStructure.flat

    /// Spatial encoding scheme
    public let encoding: SpatialEncoding

    /// Precision level
    /// - S2: 0-30 (15 is typical for ~1m precision)
    /// - Morton: 0-30 for 2D, 0-20 for 3D
    public let level: Int

    /// Initialize spatial index kind
    ///
    /// - Parameters:
    ///   - encoding: Spatial encoding scheme
    ///   - level: Precision level
    public init(encoding: SpatialEncoding = .s2, level: Int = 15) {
        self.encoding = encoding
        self.level = level
    }

    /// Type validation
    public static func validateTypes(_ types: [Any.Type]) throws {
        guard types.count >= 2 && types.count <= 3 else {
            throw SpatialIndexError.invalidConfiguration("Spatial index requires 2-3 fields (lat/lon or x/y/z)")
        }
    }
}

// MARK: - Hashable Conformance

extension SpatialIndexKind {
    public func hash(into hasher: inout Hasher) {
        hasher.combine(Self.identifier)
        hasher.combine(encoding)
        hasher.combine(level)
    }

    public static func == (lhs: SpatialIndexKind, rhs: SpatialIndexKind) -> Bool {
        return lhs.encoding == rhs.encoding && lhs.level == rhs.level
    }
}

// MARK: - IndexKindMaintainable Conformance

extension SpatialIndexKind: IndexKindMaintainable {
    /// Create index maintainer for spatial indexes
    public func makeIndexMaintainer<Item: Persistable>(
        index: Index,
        subspace: Subspace,
        idExpression: KeyExpression,
        configurations: [any IndexConfiguration]
    ) -> any IndexMaintainer<Item> {
        return SpatialIndexMaintainer<Item>(
            index: index,
            kind: self,
            subspace: subspace.subspace(index.name),
            idExpression: idExpression
        )
    }
}

// MARK: - Spatial Index Errors

/// Errors specific to spatial index operations
public enum SpatialIndexError: Error, CustomStringConvertible {
    case invalidConfiguration(String)
    case invalidCoordinates(String)

    public var description: String {
        switch self {
        case .invalidConfiguration(let message):
            return "Invalid spatial index configuration: \(message)"
        case .invalidCoordinates(let message):
            return "Invalid coordinates: \(message)"
        }
    }
}
