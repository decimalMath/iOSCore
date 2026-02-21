//
//  String.swift
//  Core
//
//  Created by Lucas Lain on 4/26/21.
//

import Foundation
import CommonCrypto

extension String {
    /// Decodes the JSON string into an object of the specified `Decodable` type.
    /// - Parameter type: The type of the object to decode.
    /// - Returns: An instance of the specified type if decoding is successful, or `nil` if it fails.
    func decodeJSON<T: Decodable>(to type: T.Type) -> T? {
        guard let data = self.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            print("Decoding error: \(error)")
            return nil
        }
    }
}
