import Foundation

// Protocol for defining aggregate functions
public protocol AggregateFunction {
    var sqlString: String { get }
}

// Common aggregate functions
public enum CommonAggregates: AggregateFunction {
    case count(field: String)
    case sum(field: String)
    case avg(field: String)
    case min(field: String)
    case max(field: String)

    public var sqlString: String {
        switch self {
        case .count(let field): return "COUNT(\(field))"
        case .sum(let field): return "SUM(\(field))"
        case .avg(let field): return "AVG(\(field))"
        case .min(let field): return "MIN(\(field))"
        case .max(let field): return "MAX(\(field))"
        }
    }
}

public struct AggregatedQuery<S: Storable>: Codable, Equatable {
    private var baseQuery: Query<S>
    private var selectClauses: [String]
    private var groupByClauses: [String]
    private var aggregateClauses: [String]
    private var havingClauses: [String]
    private var aggregateAliases: Set<String>

    public init(itemName: String) {
        self.baseQuery = Query(itemName: itemName)
        self.selectClauses = []
        self.groupByClauses = []
        self.aggregateClauses = []
        self.havingClauses = []
        self.aggregateAliases = []
    }

    public func addGroupBy(field: S.IndexedFields) -> AggregatedQuery<S> where S: Indexable {
        var newQuery = self
        newQuery.groupByClauses.append(field.stringValue)
        return newQuery
    }

    public func addAggregate(_ aggregate: AggregateFunction, alias: String? = nil) -> AggregatedQuery<S> {
        var newQuery = self
        let actualAlias = alias ?? aggregate.sqlString.replacingOccurrences(of: "(", with: "_")
            .replacingOccurrences(of: ")", with: "")
            .replacingOccurrences(of: " ", with: "_")

        let clause = "\(aggregate.sqlString) AS \(actualAlias)"
        newQuery.aggregateClauses.append(clause)
        newQuery.aggregateAliases.insert(actualAlias)
        return newQuery
    }

    public func addHaving(expression: String) -> AggregatedQuery<S> {
        var newQuery = self
        newQuery.havingClauses.append(expression)
        return newQuery
    }

    public func addSortByAggregate(alias: String, direction: String = "ASC") -> AggregatedQuery<S> {
        guard aggregateAliases.contains(alias) else {
            print("Warning: Sorting by '\(alias)' which is not a defined aggregate alias")
            return self
        }
        var newQuery = self
        newQuery.baseQuery = newQuery.baseQuery.addSort(expression: "\(alias) \(direction)")
        return newQuery
    }

    public func addSelect(field: S.IndexedFields) -> AggregatedQuery<S> where S: Indexable {
        var newQuery = self
        newQuery.selectClauses.append(field.stringValue)
        return newQuery
    }

    // Delegate base Query methods
    public func addFilter(field: S.IndexedFields, expression: String) -> AggregatedQuery<S> where S: Indexable {
        var newQuery = self
        newQuery.baseQuery = baseQuery.addFilter(field: field, expression: expression)
        return newQuery
    }

    public func addSort(field: S.IndexedFields, expression: String) -> AggregatedQuery<S> where S: Indexable {
        var newQuery = self
        newQuery.baseQuery = baseQuery.addSort(field: field, expression: expression)
        return newQuery
    }

    public func sql(with page: Page? = nil) -> String {
        let selectColumns = (selectClauses + aggregateClauses).joined(separator: ", ")

        var query = "SELECT \(selectColumns) FROM \(baseQuery.itemName)"

        if !baseQuery.whereClauses.isEmpty {
            query += " WHERE \(baseQuery.whereClauses.joined(separator: " AND "))"
        }

        if !groupByClauses.isEmpty {
            query += " GROUP BY \(groupByClauses.joined(separator: ", "))"
        }

        if !havingClauses.isEmpty {
            query += " HAVING \(havingClauses.joined(separator: " AND "))"
        }

        if !baseQuery.sortByClauses.isEmpty {
            query += " ORDER BY \(baseQuery.sortByClauses.joined(separator: ", "))"
        }

        if let page = page {
            query += " \(page.sql)"
        }

        return query
    }

    public var sqlCount: String {
        if groupByClauses.isEmpty {
            return baseQuery.sqlCount
        }

        var query = "SELECT COUNT(*) FROM ("
        query += self.sql()
        query += ") AS grouped_counts"
        return query
    }
}

// Usage example extension
extension AggregatedQuery {
    public func addCount(field: S.IndexedFields, alias: String? = nil) -> AggregatedQuery<S> where S: Indexable {
        let actualAlias = alias ?? "count_\(field.stringValue)"
        return addAggregate(CommonAggregates.count(field: field.stringValue), alias: actualAlias)
    }

    public func addSum(field: S.IndexedFields, alias: String? = nil) -> AggregatedQuery<S> where S: Indexable {
        let actualAlias = alias ?? "sum_\(field.stringValue)"
        return addAggregate(CommonAggregates.sum(field: field.stringValue), alias: actualAlias)
    }
}
