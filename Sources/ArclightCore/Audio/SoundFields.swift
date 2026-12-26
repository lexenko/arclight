import Foundation

/// Score and arc requests distinguish a missing value from a malformed one.
/// JSONValue.double also accepts booleans and numeric strings, which these inputs reject.
struct SoundFields {
    let values: [String: JSONValue]
    let path: String

    init(_ values: [String: JSONValue], path: String = "") {
        self.values = values
        self.path = path
    }

    subscript(_ key: String) -> JSONValue? {
        guard let value = values[key], value != .null else { return nil }
        return value
    }

    private func name(_ key: String) -> String { path.isEmpty ? key : "\(path).\(key)" }

    private func finite(_ value: JSONValue?, _ field: String) throws -> Double {
        guard case .number(let n)? = value, n.isFinite else {
            throw ModelError.invalid("\(field) needs a finite number.")
        }
        return n
    }

    func number(_ key: String) throws -> Double { try finite(self[key], name(key)) }

    func optionalNumber(_ key: String) throws -> Double? {
        try self[key].map { try finite($0, name(key)) }
    }

    func integer(_ key: String) throws -> Int {
        let n = try number(key)
        guard abs(n) < 1e9, let value = Int(exactly: n) else {
            throw ModelError.invalid("\(name(key)) needs a whole number.")
        }
        return value
    }

    func optionalInteger(_ key: String) throws -> Int? {
        self[key] == nil ? nil : try integer(key)
    }

    func optionalBool(_ key: String) throws -> Bool? {
        guard let value = self[key] else { return nil }
        guard case .bool(let flag) = value else { throw ModelError.invalid("\(name(key)) needs true or false.") }
        return flag
    }

    func numbers(_ key: String) throws -> [Double] {
        guard let array = self[key]?.array else { throw ModelError.invalid("\(name(key)) needs an array of numbers.") }
        return try array.enumerated().map { try finite($1, "\(name(key))[\($0)]") }
    }
}
