import Foundation

extension URL {
    public init(expandingPath path: String) {
        self = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
    }
}
