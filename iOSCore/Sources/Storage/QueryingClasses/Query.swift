public struct Query<S: Storable>: Equatable, Codable, Sendable {
    internal var whereClauses: [String]
    internal var sortByClauses: [String]
    public var page: Page?
    public var cursor: Cursor?
    internal let itemName: String

    internal init(itemName: String) {
        self.itemName = itemName
        self.whereClauses = []
        self.sortByClauses = []
        self.page = Page()
        self.cursor = nil
    }
    
    /// Cursor for keyset/cursor-based pagination
    public struct Cursor: Equatable, Codable, Sendable {
        public let field: String           // The indexed field to cursor on
        public let value: String           // The cursor value (encoded)
        public let tiebreakerId: String?   // ID for tiebreaker when field values match
        public let direction: Direction    // ASC or DESC
        
        public enum Direction: String, Codable, Sendable {
            case ascending = "ASC"
            case descending = "DESC"
            
            var comparison: String {
                switch self {
                case .ascending: return ">"
                case .descending: return "<"
                }
            }
            
            var comparisonOrEqual: String {
                switch self {
                case .ascending: return ">="
                case .descending: return "<="
                }
            }
        }
        
        public init(field: String, value: String, tiebreakerId: String? = nil, direction: Direction = .descending) {
            self.field = field
            self.value = value
            self.tiebreakerId = tiebreakerId
            self.direction = direction
        }
    }

    public static func == (lhs: Query, rhs: Query) -> Bool {
        lhs.page == rhs.page && lhs.sql() == rhs.sql()
    }

    public func set(page: Page) -> Query<S> {
        var newQuery = self
        newQuery.page = page
        return newQuery
    }

    public func addFilter(field: S.IndexedFields, expression: String) -> Query<S> where S: Indexable {
        var newQuery = self
        newQuery.whereClauses.append("\(field.stringValue) \(expression)")
        return newQuery
    }

    public func addSort(field: S.IndexedFields, expression: String) -> Query<S> where S: Indexable {
        var newQuery = self
        newQuery.sortByClauses.append("\(field.stringValue) \(expression)")
        return newQuery
    }

    public func addFilter(expression: String) -> Query<S> where S: Indexable {
        var newQuery = self
        newQuery.whereClauses.append("\(expression)")
        return newQuery
    }

    public func addSort(expression: String) -> Query<S> where S: Indexable {
        var newQuery = self
        newQuery.sortByClauses.append("\(expression)")
        return newQuery
    }
    
    // MARK: - Cursor Pagination
    
    /// Use cursor-based pagination instead of OFFSET (much faster for large tables)
    public func setCursor(field: S.IndexedFields, value: String, direction: Cursor.Direction = .descending) -> Query<S> where S: Indexable {
        var newQuery = self
        newQuery.cursor = Cursor(field: field.stringValue, value: value, direction: direction)
        newQuery.page = nil  // Cursor and offset are mutually exclusive
        return newQuery
    }
    
    /// Set cursor with tiebreaker ID (for stable ordering when field values are equal)
    public func setCursor(field: S.IndexedFields, value: String, tiebreakerId: String, direction: Cursor.Direction = .descending) -> Query<S> where S: Indexable {
        var newQuery = self
        newQuery.cursor = Cursor(field: field.stringValue, value: value, tiebreakerId: tiebreakerId, direction: direction)
        newQuery.page = nil
        return newQuery
    }
    
    /// Set cursor with limit (how many items to fetch after cursor)
    public func setCursor(field: S.IndexedFields, value: String, limit: Int, direction: Cursor.Direction = .descending) -> Query<S> where S: Indexable {
        var newQuery = self
        newQuery.cursor = Cursor(field: field.stringValue, value: value, direction: direction)
        newQuery.page = Page(start: 0, count: limit)  // Use page just for LIMIT, not OFFSET
        return newQuery
    }

    public func sql() -> String {
        var query = "SELECT id, fullObjectData from \(itemName)"
        
        // Build WHERE clause
        var allWhereClauses = whereClauses
        
        // Add cursor condition if present
        if let cursor = cursor {
            if let tiebreakerId = cursor.tiebreakerId {
                // Composite cursor: (field, id) > (value, tiebreakerId)
                // This handles ties properly
                let cursorClause = """
                    (\(cursor.field) \(cursor.direction.comparison) '\(cursor.value)' OR \
                    (\(cursor.field) = '\(cursor.value)' AND id \(cursor.direction.comparison) '\(tiebreakerId)'))
                    """
                allWhereClauses.append(cursorClause)
            } else {
                // Simple cursor
                allWhereClauses.append("\(cursor.field) \(cursor.direction.comparisonOrEqual) '\(cursor.value)'")
            }
        }
        
        query += allWhereClauses.count > 0 ? " WHERE \(allWhereClauses.joined(separator: " AND "))" : ""
        
        // ORDER BY
        if let cursor = cursor, sortByClauses.isEmpty {
            // Auto-add ORDER BY for cursor field if not specified
            query += " ORDER BY \(cursor.field) \(cursor.direction.rawValue), id \(cursor.direction.rawValue)"
        } else if sortByClauses.count > 0 {
            query += " ORDER BY \(sortByClauses.joined(separator: ", "))"
        }
        
        // LIMIT (without OFFSET for cursor pagination)
        if let cursor = cursor, let page = page {
            query += " LIMIT \(page.count)"  // Just count, no offset
        } else if let page = page {
            query += " \(page.sql)"  // Traditional OFFSET pagination
        }
        
        return query
    }

    public var sqlCount: String {
        var query = "SELECT count(id) from \(itemName)"
        query += whereClauses.count > 0 ? " WHERE \(whereClauses.joined(separator: " AND "))" : ""
        return query
    }
    
    /// For cursor pagination, we often don't need exact count
    /// This returns an estimated count using MAX(rowid)
    public var sqlEstimatedCount: String {
        "SELECT MAX(rowid) from \(itemName)"
    }
}
