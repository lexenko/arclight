import ArclightCore
import Foundation

enum ThemeScope: Hashable {
    case project
    case detached(String)
}

struct ThemeHistory {
    typealias Tokens = [String: JSONValue]
    var current: Tokens
    var undo: [EditorDocument.HistoryEntry<Tokens>] = []
    var redo: [EditorDocument.HistoryEntry<Tokens>] = []
    var last: (key: String, at: Date)?
}

extension EditorDocument {
    var themeScope: ThemeScope {
        if let p = openThumbnail, p.theme.isDetached { return .detached(p.id) }
        return .project
    }

    // Store the actual overrides, not the palette after merging in inherited project tokens.
    private func tokens(for scope: ThemeScope) -> ThemeHistory.Tokens? {
        switch scope {
        case .project: return store.project.theme
        case .detached(let id):
            guard case .detached(let tokens)? = store.thumbnails[id]?.theme else { return nil }
            return tokens
        }
    }

    func discardStaleThemeHistory() {
        themeHistories = themeHistories.filter { tokens(for: $0.key) == $0.value.current }
    }

    private var activeThemeHistory: ThemeHistory? {
        let scope = themeScope
        guard let h = themeHistories[scope], tokens(for: scope) == h.current else { return nil }
        return h
    }

    var canUndoTheme: Bool { activeThemeHistory?.undo.isEmpty == false }
    var canRedoTheme: Bool { activeThemeHistory?.redo.isEmpty == false }

    @discardableResult func replaceTheme(_ theme: ThemeHistory.Tokens, coalesceKey: String? = nil) -> Bool {
        let scope = themeScope
        guard theme != project.theme, let old = tokens(for: scope) else { return false }
        var next = theme
        if case .detached = scope {
            // Editing one override must not freeze the inherited project tokens on this page.
            next = old
            for key in Set(theme.keys).union(project.theme.keys) where theme[key] != project.theme[key] {
                next[key] = theme[key]
            }
        }
        guard old != next else { return false }
        var h = activeThemeHistory ?? ThemeHistory(current: old)
        guard writeTheme(next, to: scope) else { return false }
        let now = Date()
        let coalesce =
            h.last.map {
                $0.key == coalesceKey && now.timeIntervalSince($0.at) < 1 && h.undo.last?.sequence == historySequence
            } ?? false
        if !coalesce {
            historySequence += 1
            h.undo.append(HistoryEntry(value: old, sequence: historySequence))
            if h.undo.count > 100 { h.undo.removeFirst() }
        }
        redoStack.removeAll()
        h.redo.removeAll()
        h.last = coalesceKey.map { ($0, now) }
        h.current = next
        themeHistories[scope] = h
        return true
    }

    func setThemeToken(_ key: String, _ value: JSONValue?) {
        var t = project.theme
        t[key] = value
        replaceTheme(t, coalesceKey: value == nil ? nil : key)
    }

    func applyThemePreset(_ preset: ThemePreset) {
        if replaceTheme(ThemePresets.applying(preset, to: project.theme)) { flash("Theme: \(preset.name)") }
    }

    func undoLatest() {
        if let seq = activeThemeHistory?.undo.last?.sequence, seq > (undoStack.last?.sequence ?? 0) {
            undoTheme()
        } else {
            undo()
        }
    }

    func redoLatest() {
        if let seq = activeThemeHistory?.redo.last?.sequence, seq < (redoStack.last?.sequence ?? .max) {
            redoTheme()
        } else {
            redo()
        }
    }

    @discardableResult func undoTheme() -> Bool {
        let scope = themeScope
        guard var h = activeThemeHistory, let prev = h.undo.popLast(), writeTheme(prev.value, to: scope) else {
            return false
        }
        h.redo.append(HistoryEntry(value: h.current, sequence: prev.sequence))
        h.current = prev.value; h.last = nil
        themeHistories[scope] = h
        flash("Theme change undone")
        return true
    }

    @discardableResult func redoTheme() -> Bool {
        let scope = themeScope
        guard var h = activeThemeHistory, let next = h.redo.popLast(), writeTheme(next.value, to: scope) else {
            return false
        }
        h.undo.append(HistoryEntry(value: h.current, sequence: next.sequence))
        h.current = next.value; h.last = nil
        themeHistories[scope] = h
        return true
    }

    var currentThemePreset: ThemePreset? { ThemePresets.current(project.theme) }

    private func writeTheme(_ theme: ThemeHistory.Tokens, to scope: ThemeScope) -> Bool {
        switch scope {
        case .detached(let id):
            return applyPage(
                id, [["op": "thumbnail", "theme": ["detached": true, "tokens": .object(theme)]]], summary: "theme")
        case .project:
            var p = store.project
            p.theme = theme
            do {
                try store.update(project: p)
                refreshProject()
                return true
            } catch {
                flash("Couldn't save the theme: \(error.localizedDescription)")
                return false
            }
        }
    }
}
