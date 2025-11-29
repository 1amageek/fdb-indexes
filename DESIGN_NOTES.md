# fdb-indexes Design Notes

## Numeric Type Support in Aggregation Indexes

### Current Issue (as of 2025-01-23)

The `SumIndexMaintainer` and `AverageIndexMaintainer` have code that attempts to cast `TupleElement` to `Int16` and `Int8`, but these types do NOT conform to `TupleElement` in fdb-swift-bindings.

**Problematic Code**:
```swift
// This ALWAYS fails - Int16 does not conform to TupleElement
} else if let int16 = element as? Int16 {
    return Int64(int16)
}

// This ALWAYS fails - Int8 does not conform to TupleElement
} else if let int8 = element as? Int8 {
    return Int64(int8)
}
```

**Compiler Warning**:
```
warning: cast from 'any TupleElement' to unrelated type 'Int16' always fails
warning: cast from 'any TupleElement' to unrelated type 'Int8' always fails
```

### TupleElement-Conforming Integer Types

According to fdb-swift-bindings, only these integer types conform to `TupleElement`:

| Type | Size | Signed | TupleElement | Notes |
|------|------|--------|--------------|-------|
| Int64 | 64-bit | Yes | ✅ | **Recommended** - platform-independent |
| Int | Platform | Yes | ✅ | 64-bit on macOS/Linux (same as Int64) |
| Int32 | 32-bit | Yes | ✅ | For interop or explicit 32-bit |
| UInt64 | 64-bit | No | ✅ | Positive values only |
| Int16 | 16-bit | Yes | ❌ | **Not supported** |
| Int8 | 8-bit | Yes | ❌ | **Not supported** |
| UInt32 | 32-bit | No | ❌ | **Not supported** |
| UInt16 | 16-bit | No | ❌ | **Not supported** |
| UInt8 | 8-bit | No | ❌ | **Not supported** |

### Design Decision

**Remove Int16/Int8 support** from aggregation indexes because:

1. **Correctness**: These casts always fail at runtime
2. **Clarity**: Don't promise support we can't deliver
3. **Platform Alignment**: macOS default `Int` is 64-bit anyway
4. **Memory Trade-off**: Slightly more DB storage, but clearer semantics

**Supported Types** (after fix):
- `Int64` - Primary recommendation
- `Int` - Converts to Int64 (same size on 64-bit platforms)
- `Int32` - Converts to Int64 (for interop)
- `UInt64` - Converts to Int64 with overflow check

**Unsupported Types**:
- `Double`, `Float` - Rejected for exact arithmetic (use Int64 for cents, not dollars)
- `Int16`, `Int8`, `UInt*` (except UInt64) - Not TupleElement

### User Guidance

If users need to store small integers (Int16/Int8):

```swift
// ❌ This won't work
struct BadExample {
    var count: Int16  // Not TupleElement!
}

// ✅ Cast to Int32 or Int64 explicitly
struct GoodExample {
    var smallValue: Int16

    // For aggregation, provide Int64 accessor
    var countAsInt64: Int64 {
        return Int64(smallValue)
    }
}
```

### Next Steps

1. Update `SumIndexMaintainer.extractNumericValue()` to remove Int16/Int8 casts
2. Update `AverageIndexMaintainer.extractNumericValue()` similarly
3. Update documentation/comments to reflect supported types
4. Consider adding validation in `SumIndexKind.validateTypes()` if possible
