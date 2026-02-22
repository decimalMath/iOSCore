//
//  Page.swift
//  Core
//
//  Created by 1Hyper Space on 4/15/21.
//

import Foundation

public struct Page: Codable, Equatable, Sendable {

    public let start: Int
    public let count: Int

    public init(start: Int = 0, count: Int? = nil) {
        self.start = start
        self.count = count ?? Constants.pageSize
    }

    public var next: Page {
        Page(start: start + self.count, count: self.count)
    }

    public var name: String {
        "Limit \(start) - Count \(count)"
    }

    public var sql: String {
        "LIMIT \(start), \(count)"
    }

    public func contains(index: Int) -> Bool {
        return (start...(start+count)).contains(index)
    }

    public static func around(_ index: Int) -> Page {
        Page(start: max(index - Constants.pageSize, 0), count: Constants.pageSize)
    }
}
