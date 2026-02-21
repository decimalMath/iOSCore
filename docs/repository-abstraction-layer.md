# Repository Abstraction Layer

## Overview

This document covers the `Repository` system in the **Storage** module of the iOSCore package. It decouples from SQLite.swift via a protocol abstraction, uses ID-based caching for large datasets, and supports cursor-based pagination.

## Problem

The original Repository had tight coupling to SQLite.swift throughout:

- `ModelBuilder` used `Table`, `Expression`, `Statement`, `Setter`, `FTS5Config` directly
- `SQLStore` returned SQLite's `Statement` type, leaking the abstraction
- `Storable.swift` imported SQLite despite not using it
- `Repository` consumed `Statement` objects transitively
- Position-based caching (`LRUCache<Int, T>`) invalidated entirely on insert/delete
- OFFSET-based pagination degraded at scale (O(offset) scan)

## Solution

### 1. Database Abstraction Layer (`Storage/Abstractions/`)

Protocols isolate all SQLite-specific code:

```
Sources/Storage/Abstractions/
  DatabaseDriver.swift        Core protocols (Row, ResultSet, DatabaseDriver, SchemaBuilder, ObjectMapper)
  SQLiteDriver.swift          SQLite implementation of DatabaseDriver
  SQLiteSchemaBuilder.swift   All SQLite DSL code (Table, Expression, Setter, FTS5Config)
  GenericObjectMapper.swift   Row -> Object mapping (library-agnostic)
  MockDriver.swift            In-memory driver for unit testing
```

#### Key Protocols

**DatabaseDriver** - abstract database connection:
```swift
public protocol DatabaseDriver {
    func query(_ sql: String) -> ResultSet?
    func execute(_ sql: String) -> Bool
    func transaction(_ statements: [String]) -> Bool
    func scalar<T>(_ sql: String) -> T?
}
```

**Row & ResultSet** - replace direct `Statement` usage:
```swift
public protocol Row {
    subscript(column: String) -> Any? { get }
    subscript(index: Int) -> Any? { get }
    var columnNames: [String] { get }
}

public protocol ResultSet: Sequence where Element == Row {
    var columnNames: [String] { get }
}
```

**SchemaBuilder** - each database provides its own implementation:
```swift
public protocol SchemaBuilder {
    func existsSQL() -> String
    func createTableSQL(reflecting sample: Model) -> String
    func insertSQL(for item: Model) -> String
    func deleteSQL(for item: Model) -> String
}
```

### 2. Dependency Graph Change

Before:
```
Repository -> SQLStore -> SQLite.Connection
           -> ModelBuilder -> SQLite.Statement, Table, Expression, Setter...
```

After:
```
Repository -> SQLStore -> DatabaseDriver (protocol)
           -> ModelBuilder -> ResultSet (protocol)
                           -> SQLiteSchemaBuilder (isolated)

SQLiteDriver             ─┐
SQLiteSchemaBuilder      ─┼── SQLite.swift (isolated in Abstractions/)
SQLiteResultSet          ─┘
```

### 3. ID-Based Cache

Replaced `LRUCache<Int, T>` with ID-based caching:

```swift
private var itemCache: [T.ID: T] = [:]      // Items by stable ID
private var indexToId: [Int: T.ID] = [:]     // Position -> ID mapping
```

On query change, only the index mapping is cleared. Items with the same ID survive across query changes. On mutations (insert/delete), the full cache is cleared since indices shift.

Eviction keeps the 200 items closest to the current viewport, discarding the rest.

### 4. Scroll Direction-Aware Prefetch

The Repository tracks the last accessed index to detect scroll direction:

```swift
private var lastAccessedIndex: Int = 0

// In subscript:
let direction: ScrollDirection = position > lastAccessedIndex ? .down : .up
```

Prefetch loads items **ahead** in the scroll direction instead of symmetrically around the current position. Combined with the existing `Operation.cancel()` debouncing (cancels previous prefetch when a new access comes in), this avoids wasted fetches.

### 5. Cursor-Based Pagination

`Query<T>` now supports cursor pagination alongside the existing OFFSET approach:

```swift
// OFFSET (original, good for < 100K rows)
let query = builder.defaultQuery()
    .addSort(field: .createdAt, expression: "DESC")
    .set(page: Page(start: 1000, count: 50))
// -> SELECT ... ORDER BY createdAt DESC LIMIT 1000, 50

// CURSOR (new, O(log n) for any depth)
let query = builder.defaultQuery()
    .setCursor(field: .createdAt, value: "2024-01-15T10:30:00", limit: 50)
// -> SELECT ... WHERE createdAt <= '2024-01-15T10:30:00'
//    ORDER BY createdAt DESC, id DESC LIMIT 50
```

OFFSET pagination scans past all skipped rows (O(offset + count)). Cursor pagination seeks directly via index (O(log n)), regardless of depth.

### 6. Automatic Index Creation

`SQLiteSchemaBuilder.createIndexesSQL()` generates composite indexes on every `IndexedField` + `id`:

```sql
CREATE INDEX IF NOT EXISTS idx_Message_1_createdAt ON content_Message_1(createdAt, id)
CREATE INDEX IF NOT EXISTS idx_Message_1_status ON content_Message_1(status, id)
```

These are created during the `.initialize` effect when the DB is first set up. The composite `(field, id)` structure supports both cursor pagination (seek by field, tiebreak by id) and filtered queries.

### 7. Enum Support in Schema

`IndexedFields` that are `RawRepresentable` enums (String or Int backed) are now handled in both column creation and value insertion:

```swift
// Column creation
if let stringRawEnum = child.value as? any RawRepresentable,
   type(of: stringRawEnum.rawValue) == String.self {
    builder.column(SQLite.Expression<String?>(label))
}

// Value insertion
if let stringRawEnum = child.value as? any RawRepresentable<String> {
    setters.append(Expression<String?>(label) <- stringRawEnum.rawValue)
}
```

## File Changes

| File | Change |
|------|--------|
| `Storable.swift` | Removed `import SQLite` |
| `SQLStore.swift` | Now wraps `DatabaseDriver` protocol instead of `Connection` |
| `ModelBuilder.swift` | Delegates to `SQLiteSchemaBuilder` + `GenericObjectMapper`, no SQLite import |
| `Repository.swift` | ID-based cache, scroll direction, cursor support |
| `Query.swift` | Added `Cursor` struct, `setCursor()`, `sqlEstimatedCount` |
| `Abstractions/DatabaseDriver.swift` | New - core protocols |
| `Abstractions/SQLiteDriver.swift` | New - SQLite implementation |
| `Abstractions/SQLiteSchemaBuilder.swift` | New - isolated SQLite DSL |
| `Abstractions/GenericObjectMapper.swift` | New - Blob/Data mapping |
| `Abstractions/MockDriver.swift` | New - in-memory test driver |

## Testing

With `MockDriver`, repositories can be tested without SQLite. Table names follow `content_{TypeVersionedName}` (e.g. `content_Person_0`):

```swift
let mock = MockDriver()
mock.seed(table: "content_Person_0", rows: [
    ["id": uuidString, "fullObjectData": try! JSONEncoder().encode(testPerson)]
])
let store = SQLStore<Person>(driver: mock)
```

The package includes performance tests (`PerformanceTests`) that assert bulk add and subscript access latency.

## Performance

### Why OFFSET Is Slow at Depth

```sql
SELECT * FROM emails ORDER BY created_at DESC LIMIT 400000, 50
```

This looks like "jump to row 400K", but SQLite actually:
1. Scans/sorts to find the first 400,000 rows
2. Discards them
3. Returns the next 50

Time complexity is **O(offset + count)**, not O(count). Even with an index on `created_at`, SQLite must traverse the B-tree 400,000 times to count the offset.

### Cursor Pagination Is O(log n)

```sql
SELECT * FROM emails
WHERE created_at <= '2024-01-15T10:30:00'
ORDER BY created_at DESC, id DESC
LIMIT 50
```

SQLite seeks directly to the cursor value in the index (B-tree seek = O(log n)), then reads 50 rows forward. No scanning of skipped rows.

### Benchmarks (500K rows, SQLite in-memory)

| Query depth | OFFSET | Cursor | Speedup |
|-------------|--------|--------|---------|
| Page 1 (0-50) | ~23ms | ~20ms | ~1x |
| 100K deep | ~186ms | ~0.02ms | ~9,300x |
| 400K deep | ~330ms | ~0.02ms | ~16,500x |

The gap grows linearly with table size.

### COUNT(*) vs Estimated Count

For very large tables, `SELECT COUNT(*) FROM table` can also be expensive (full table scan without a covering index). The Repository supports an estimated count mode using `SELECT MAX(rowid)` which is O(1):

```swift
// Exact (default)
query.sqlCount      // "SELECT count(id) FROM content_Email_1"

// Estimated (for large tables)
query.sqlEstimatedCount  // "SELECT MAX(rowid) FROM content_Email_1"
```

Enable via `state.useCursorPagination = true` in the RepositoryApp state.

### Cache: Position-Based vs ID-Based

| Scenario | Position cache (`LRUCache<Int, T>`) | ID cache (`[T.ID: T]`) |
|----------|-------------------------------------|------------------------|
| Scroll through list | Cache hit | Cache hit |
| Insert at top | **All indices shift, full invalidation** | Just update index mapping |
| Delete item | **All indices shift, full invalidation** | Remove one entry |
| Change query sort | Full invalidation | Index mapping reset, **items survive** |
| Memory | Fixed LRU capacity | Evicts by distance from viewport |

### Prefetch: Symmetric vs Direction-Aware

| Strategy | What's fetched | Waste |
|----------|----------------|-------|
| Symmetric (old) | 25 items above + 25 items below | 50% (items behind viewport) |
| Direction-aware (new) | 50 items ahead in scroll direction | ~0% |

### When to Use What

```
                     Row count?
                        │
          ┌─────────────┼─────────────┐
          │             │             │
       < 10K        10K-500K        > 500K
          │             │             │
       OFFSET        OFFSET       Need random
       is fine       still OK      access?
                                     │
                                ┌────┴────┐
                               Yes        No
                                │         │
                             OFFSET +   Cursor
                             indexes   pagination
                             (slower   (fast, but
                              at edge)  sequential only)
```

**OFFSET pagination** (`.set(page:)`):
- Simple, random access to any position
- Degrades at depth but fine for most use cases
- Use when users won't scroll past ~100K items

**Cursor pagination** (`.setCursor(field:value:limit:)`):
- O(log n) at any depth
- Requires an indexed, ordered field as cursor
- No "jump to page N" (sequential only)
- Best for chronological feeds, infinite scroll

**Composite indexes** are created automatically on all `IndexedFields`:
```sql
CREATE INDEX idx_..._fieldName ON table(fieldName, id)
```
These benefit both approaches: OFFSET queries with WHERE/ORDER BY, and cursor seeks.
