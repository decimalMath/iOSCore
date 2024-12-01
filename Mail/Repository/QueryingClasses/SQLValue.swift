// Value types that can be returned from SQL aggregations
public enum SQLValue: Codable, Equatable {
    case integer(Int64)
    case double(Double)
    case string(String)
    case null

    public init(from value: Any?) {
        if let intValue = value as? Int64 {
            self = .integer(intValue)
        } else if let doubleValue = value as? Double {
            self = .double(doubleValue)
        } else if let stringValue = value as? String {
            self = .string(stringValue)
        } else {
            self = .null
        }
    }

    // Convenience accessors
    public var intValue: Int? {
        switch self {
        case .integer(let value): return Int(value)
        case .double(let value): return Int(value)
        case .string(let value): return Int(value)
        case .null: return nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .integer(let value): return Double(value)
        case .double(let value): return value
        case .string(let value): return Double(value)
        case .null: return nil
        }
    }

    public var stringValue: String? {
        switch self {
        case .integer(let value): return String(value)
        case .double(let value): return String(value)
        case .string(let value): return value
        case .null: return nil
        }
    }
}

public struct AggregatedResult: Codable, Equatable {
    public let values: [String: SQLValue]

    public init(values: [String: SQLValue]) {
        self.values = values
    }

    // Helper methods to access values
    public func int(for key: String) -> Int? {
        return values[key]?.intValue
    }

    public func double(for key: String) -> Double? {
        return values[key]?.doubleValue
    }

    public func string(for key: String) -> String? {
        return values[key]?.stringValue
    }

    // Subscript access
    public subscript(key: String) -> SQLValue? {
        return values[key]
    }
}
