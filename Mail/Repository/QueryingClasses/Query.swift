public struct Query<S: Storable>: Equatable, Codable {
    internal var whereClauses: [String]
    internal var sortByClauses: [String]
    public var page: Page?
    internal let itemName: String

    internal init(itemName: String) {
        self.itemName = itemName
        self.whereClauses = []
        self.sortByClauses = []
        self.page = Page()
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

    public func sql() -> String {
        var query = "SELECT id, fullObjectData from \(itemName)"
        query += whereClauses.count > 0 ? " WHERE \(whereClauses.joined(separator: " AND "))" : ""
        query += sortByClauses.count > 0 ? " ORDER BY \(sortByClauses.joined(separator: ", "))" : ""
        if let page = page {
            query += " \(page.sql)"
        }
        return query
    }

    public var sqlCount: String {
        var query = "SELECT count(id) from \(itemName)"
        query += whereClauses.count > 0 ? " WHERE \(whereClauses.joined(separator: " AND "))" : ""
        return query
    }
}
