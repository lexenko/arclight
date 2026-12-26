// A batch or a file being validated may still have duplicate IDs. Match Scene.node's
// first occurrence in every lookup, including when the first layer has no parent.
extension Array where Element == Node {
    var byID: [String: Node] {
        Dictionary(lazy.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    var parentsByID: [String: String?] {
        Dictionary(lazy.map { ($0.id, $0.parent) }, uniquingKeysWith: { first, _ in first })
    }

    var indicesByID: [String: Int] {
        Dictionary(indices.lazy.map { (self[$0].id, $0) }, uniquingKeysWith: { first, _ in first })
    }
}
