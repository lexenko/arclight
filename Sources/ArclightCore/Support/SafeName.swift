import Foundation

public enum SafeName {
    public static let maxLength = 128
    public static let maxComponentBytes = 240

    @discardableResult
    public static func id(_ s: String, what: String = "id") throws -> String {
        guard !s.isEmpty else { throw ModelError.invalid("\(what) is empty") }
        guard s.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil else {
            throw ModelError.invalid("\(what) may only contain letters, digits, - and _")
        }
        guard s.count <= maxLength else { throw ModelError.invalid("\(what) is longer than \(maxLength) characters") }
        return s
    }

    @discardableResult
    public static func fileName(_ s: String, what: String = "name") throws -> String {
        guard !s.isEmpty else { throw ModelError.invalid("\(what) is empty") }
        guard s.range(of: "^[A-Za-z0-9_-][A-Za-z0-9._ -]*$", options: .regularExpression) != nil else {
            throw ModelError.invalid(
                "\(what) must be a plain file name (letters, digits, '.', '-', '_' and spaces; no folders): '\(s)'")
        }
        guard s.count <= maxLength else { throw ModelError.invalid("\(what) is longer than \(maxLength) characters") }
        return s
    }

    @discardableResult
    public static func component(_ s: String, what: String = "name") throws -> String {
        guard !s.isEmpty else { throw ModelError.invalid("\(what) is empty") }
        guard !s.hasPrefix("."), !s.contains("/"),
            !s.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
        else {
            throw ModelError.invalid("\(what) '\(s)' is not a valid file name (no folders, no leading dot)")
        }
        guard s.utf8.count <= maxComponentBytes else {
            throw ModelError.invalid("\(what) is longer than \(maxComponentBytes) bytes")
        }
        return s
    }

    public static func isComponent(_ s: String) -> Bool { (try? component(s)) != nil }
}
