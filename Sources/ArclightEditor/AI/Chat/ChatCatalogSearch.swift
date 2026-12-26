import ArclightCore
import Foundation

protocol ChatCatalogOption {
    var id: String { get }
    var shortName: String { get }
    var provider: String { get }
}

extension GatewayModelOption: ChatCatalogOption {}
extension HermesModelOption: ChatCatalogOption {}

/// Group once per catalog update or keystroke. ACP lists unlabelled entries
/// under Other and puts the selected provider first. Gateway preserves its order.
struct ChatCatalogSearch<Model: ChatCatalogOption> {
    let providers: [String]
    let matches: [Model]
    let query: String

    init(_ models: [Model], text: String, provider: String?, acpSelection: String? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let needle = trimmed.lowercased()
        var seen = Set<String>()
        var order: [String] = []
        var active: String?
        var results: [Model] = []
        for model in models {
            let name = model.provider.isEmpty && acpSelection != nil ? "Other" : model.provider
            if !name.isEmpty && seen.insert(name).inserted { order.append(name) }
            if model.id == acpSelection && active == nil { active = model.provider }
            if let provider, provider != name { continue }
            if needle.isEmpty || model.shortName.lowercased().contains(needle)
                || model.provider.lowercased().contains(needle) || model.id.lowercased().contains(needle)
            {
                results.append(model)
            }
        }
        if let active, let index = order.firstIndex(of: active), index > 0 {
            order.remove(at: index)
            order.insert(active, at: 0)
        }
        providers = order
        matches = results
        query = trimmed
    }
}
