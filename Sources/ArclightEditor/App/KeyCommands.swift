import AppKit
import ArclightCore

enum KeyCommands {
    static func handle(_ e: NSEvent) -> NSEvent? {
        let r = route(e)
        if e.keyCode == 49 { ClickTrace.key(e, handled: r == nil) }
        return r
    }

    private static var springTool: ThumbnailTool?

    static func handleUp(_ e: NSEvent) -> NSEvent? {
        if e.keyCode == 49, let t = springTool {
            springTool = nil
            EditorWindowController.frontmost?.doc.tool = t
            return nil
        }
        return e
    }

    private static func route(_ e: NSEvent) -> NSEvent? {
        guard NSApp.keyWindow?.sheetParent == nil, NSApp.keyWindow?.attachedSheet == nil else { return e }
        if let text = NSApp.keyWindow?.firstResponder as? CommentTextView, text.handleSelectionKey(e) { return nil }
        if let spaceResult = routeSpaceKey(e) { return spaceResult.passThrough ? e : nil }
        guard let wc = EditorWindowController.frontmost else { return e }
        let doc = wc.doc
        let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
        let chars = (e.charactersIgnoringModifiers ?? "").lowercased()
        if isAIChatFocused(NSApp.keyWindow), let handled = routeChatFocusKey(e, chars: chars, mods: mods, doc: doc) {
            return handled
        }
        if let fr = routeResponderGuard(e, chars: chars, mods: mods) { return fr.passThrough ? e : nil }
        return routeEditorKey(e, doc: doc, setCinema: wc.setCinema)
    }

    static func routeEditorKey(_ e: NSEvent, doc: EditorDocument, setCinema: (Bool) -> Void) -> NSEvent? {
        let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
        let chars = (e.charactersIgnoringModifiers ?? "").lowercased()
        if let p = doc.overview {
            if mods == .command, chars == "l" { p.loop.toggle(); return nil }
            if mods == .command, chars == "e" {
                doc.exportJob.which = .joined; NotificationCenter.default.post(name: .showExport, object: doc);
                return nil
            }
            guard !mods.contains(.command) else { return e }
            switch e.keyCode {
            case 49: p.toggle()
            case 36, 76: doc.closeProject(edit: true)
            case 53: doc.closeProject(edit: false)
            case 123, 124:
                p.seek(p.time + (e.keyCode == 123 ? -1 : 1) * (mods.contains(.shift) ? 1 : 1 / p.timeline.fps))
            case 126, 125: p.cut(e.keyCode == 125)
            case 115: p.seek(0)
            case 119: p.seek(p.duration)
            default:
                switch chars {
                case "i", "o": p.mark(chars == "i")
                case "x" where mods.contains(.option): p.range = nil
                case "k": p.pause()
                case "l": if !p.playing { p.toggle() }
                default: return e
                }
            }
            return nil
        }
        if doc.soundStudio.active, let focus = doc.soundStudio.performance {
            guard let part = doc.focusedPerformance else { doc.closePerformance(); return nil }
            if doc.soundStudio.printing != nil && [51, 117, 123, 124, 125, 126].contains(e.keyCode) { return nil }
            if e.keyCode == 53 { doc.closePerformance(); return nil }
            if mods == .command && chars == "d" {
                if !e.isARepeat { doc.editFocusedEvent(.duplicate(focus.index)) }
                return nil
            }
            if (chars == "x" || chars == "v") && mods == .command { return nil }
            if mods.subtracting([.option, .shift]).isEmpty {
                if e.keyCode == 51 || e.keyCode == 117 {
                    if !e.isARepeat { doc.editFocusedEvent(.delete(focus.index)) }
                    return nil
                }
                if (123...126).contains(e.keyCode) {
                    guard part.events.indices.contains(focus.index) else { return nil }
                    var event = part.events[focus.index]
                    if e.keyCode == 123 || e.keyCode == 124 {
                        let direction = e.keyCode == 123 ? -1 : 1
                        if !mods.contains(.option) { doc.stepEvent(direction); return nil }
                        event.time += Double(direction * (mods.contains(.shift) ? 6 : 1)) / doc.fps
                    } else {
                        event.pitch += (e.keyCode == 125 ? -1 : 1) * (mods.contains(.option) ? 0.1 : 1)
                    }
                    doc.editFocusedEvent(.update(event))
                    return nil
                }
            }
        }
        if mods.subtracting(.shift) == .command, (123...126).contains(e.keyCode) {
            let k: Double = mods.contains(.shift) ? 10 : 1
            let d: (Double, Double) =
                e.keyCode == 123 ? (-k, 0) : e.keyCode == 124 ? (k, 0) : e.keyCode == 125 ? (0, k) : (0, -k)
            return doc.nudge(dx: d.0, dy: d.1) ? nil : e
        }
        if doc.isThumbnail, thumbnailCommand(e, doc: doc, mods: mods) { return nil }
        if mods.contains(.command) && !mods.contains(.control) && !mods.contains(.option) {
            return routeCommandKey(e, chars: chars, mods: mods, doc: doc)
        }
        // Leave unhandled menu shortcuts (including Option-Command-I) to AppKit.
        guard !mods.contains(.command) else { return e }
        if doc.isThumbnail { return thumbnailKey(e, doc: doc, setCinema: setCinema, mods: mods) }
        return routeMotionKey(e, chars: chars, mods: mods, doc: doc, setCinema: setCinema)
    }

    private static func routeSpaceKey(_ e: NSEvent) -> (passThrough: Bool, Void)? {
        guard e.keyCode == 49, e.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return nil }
        let fr = NSApp.keyWindow?.firstResponder
        if let wc = EditorWindowController.frontmost, wc.doc.isThumbnail,
            !(fr is NSTextView && (fr as? NSTextView)?.isEditable == true),
            NSApp.keyWindow?.attachedSheet == nil
        {
            if !e.isARepeat, wc.doc.tool != .hand { springTool = wc.doc.tool; wc.doc.tool = .hand }
            return (false, ())
        }
        if let t = fr as? NSTextView, t.isEditable { return (true, ()) }
        if fr is NSButton || fr is NSPopUpButton || fr is NSSegmentedControl { return (true, ()) }
        if NSApp.keyWindow?.sheetParent == nil, NSApp.keyWindow?.attachedSheet == nil,
            let wc = EditorWindowController.frontmost
        {
            if fr is NSText { NSApp.keyWindow?.makeFirstResponder(nil) }
            if !wc.doc.isThumbnail && !e.isARepeat { wc.doc.togglePlay() }
        }
        return (false, ())
    }

    private static func routeChatFocusKey(
        _ e: NSEvent, chars: String, mods: NSEvent.ModifierFlags, doc: EditorDocument
    ) -> NSEvent?? {
        if mods == .command, chars == "n" {
            doc.chats.newChat()
            return .some(nil)
        }
        if mods == .command, chars == "k" {
            NotificationCenter.default.post(name: .toggleChatSwitcher, object: doc)
            return .some(nil)
        }
        if e.keyCode == 48, mods == .control || mods == [.control, .shift] {
            doc.chats.step(mods.contains(.shift) ? -1 : 1)
            return .some(nil)
        }
        return nil
    }

    private static func routeResponderGuard(
        _ e: NSEvent, chars: String, mods: NSEvent.ModifierFlags
    ) -> (passThrough: Bool, Void)? {
        if let slider = NSApp.keyWindow?.firstResponder as? SliderInputView, slider.acceptsFirstResponder,
            (123...126).contains(e.keyCode), mods.isEmpty
        {
            return (true, ())
        }
        if let t = NSApp.keyWindow?.firstResponder as? NSTextView, t.isEditable {
            if e.keyCode == 53 {
                if (t as? ChatNSTextView)?.owner?.parent.escape() == true { return (false, ()) }
                NotificationCenter.default.post(name: .escapeInTextField, object: t)
                NSApp.keyWindow?.makeFirstResponder(nil)
                return (false, ())
            }
            return (true, ())
        }
        if let t = NSApp.keyWindow?.firstResponder as? NSTextView, t.isSelectable, mods == .command,
            (chars == "c" && t.selectedRange().length > 0) || chars == "a"
        {
            return (true, ())
        }
        if mods == .command, chars == "c" || chars == "a", FloatingRegions.isFocused(NSApp.keyWindow) {
            return (true, ())
        }
        if NSApp.keyWindow?.firstResponder is NSText { NSApp.keyWindow?.makeFirstResponder(nil) }
        return nil
    }

    private static func routeCommandKey(
        _ e: NSEvent, chars: String, mods: NSEvent.ModifierFlags, doc: EditorDocument
    ) -> NSEvent? {
        switch (chars, mods.contains(.shift)) {
        case ("z", false): doc.undoLatest(); return nil
        case ("z", true): doc.redoLatest(); return nil
        case ("c", false): doc.copySelection(); return nil
        case ("x", false): doc.cutSelection(); return nil
        case ("v", false): doc.paste(); return nil
        case ("d", false): doc.duplicateSelection(); return nil
        case ("g", false): doc.groupSelection(); return nil
        case ("g", true): doc.ungroupSelection(); return nil
        case ("a", true): doc.selection = nil; return nil
        case ("l", false): doc.toggleLoop(); return nil
        case ("/", _), ("?", _): NotificationCenter.default.post(name: .showShortcuts, object: doc); return nil
        case ("0", false): doc.postBoard(.fitArtboard); return nil
        case ("1", false): doc.switchWorkspace(.motion); return nil
        case ("2", false) where Pref.thumbnailsEnabled: doc.switchWorkspace(.thumbnail); return nil
        case ("3", false):
            if !e.isARepeat, doc.canOpenSoundStudio || doc.isThumbnail {
                doc.switchWorkspace(doc.editorMode == .sound ? .motion : .sound)
            }
            return nil
        case ("b", true) where doc.moment.reviewing:
            if !e.isARepeat { doc.auditionMoment(doc.moment.side == .a ? .b : .a) }
            return nil
        case ("b", true) where doc.soundStudio.active && doc.soundStudio.comparison.active:
            doc.toggleSoundCompareSide()
            return nil
        default: return e
        }
    }

    private static func routeMotionKey(
        _ e: NSEvent, chars: String, mods: NSEvent.ModifierFlags, doc: EditorDocument, setCinema: (Bool) -> Void
    ) -> NSEvent? {
        guard !mods.contains(.control) else { return e }
        let shift = mods.contains(.shift), opt = mods.contains(.option)
        switch e.keyCode {
        case 49: doc.togglePlay(); return nil
        case 123:
            if opt, doc.nudgeSound(shift ? -6 : -1) { return nil }; if opt, doc.nudgeSelectedKeys(-1) { return nil };
            doc.step(shift ? -Int(doc.fps) : -1); return nil
        case 124:
            if opt, doc.nudgeSound(shift ? 6 : 1) { return nil }; if opt, doc.nudgeSelectedKeys(1) { return nil };
            doc.step(shift ? Int(doc.fps) : 1); return nil
        case 126:
            if opt { doc.moveSelection(1) } else { doc.jumpKey(forward: false, node: doc.selection) }; return nil
        case 125:
            if opt { doc.moveSelection(-1) } else { doc.jumpKey(forward: true, node: doc.selection) }; return nil
        case 115: doc.playing = false; doc.time = 0; doc.setTimelineOffset(0); return nil
        case 119: doc.playing = false; doc.time = doc.scene.duration; return nil
        case 51, 117: if !doc.deleteSelectedKeys() { doc.deleteSelection() }; return nil
        case 53:
            if doc.moment.choosing != nil { doc.moment.choosing = nil; return nil }
            if doc.moment.isPresented { doc.hideMoment(); return nil }
            if AIPanelState.handleEscape(in: NSApp.keyWindow) { return nil }
            if doc.soundStudio.active && doc.soundStudio.comparison.active {
                doc.endSoundComparison()
                return nil
            }
            if doc.soundStudio.active && doc.soundStudio.range != nil {
                doc.clearSoundRange()
                return nil
            }
            if doc.cinema {
                setCinema(false)
            } else if doc.viewerOnly {
                doc.viewerOnly = false
            } else {
                doc.selection = nil
            }
            return nil
        default: break
        }
        switch chars {
        case "j": doc.shuttle(-1)
        case "k": doc.shuttle(0)
        case "l": doc.shuttle(1)
        case "i", "o":
            if doc.soundStudio.active {
                guard mods.isEmpty else { return e }
                doc.markSoundRangeBoundary(isStart: chars == "i")
            } else {
                doc.setInOut(isIn: chars == "i")
            }
        case "x" where opt:
            if doc.soundStudio.active {
                guard mods == .option else { return e }
                doc.clearSoundRange()
            } else {
                doc.clearInOut()
            }
        case "r" where mods == .shift && doc.canDirectMoment:
            if !e.isARepeat { doc.openMoment(focus: true) }
        case "d": doc.toggleEnabled()
        case "m" where !shift && !opt: doc.addMarkerAtPlayhead()
        case "n": doc.snapping.toggle(); doc.flash("Snapping \(doc.snapping ? "on" : "off")")
        case "z" where shift: doc.zoomToFit()
        case "p": setCinema(!doc.cinema)
        case "f" where shift: setCinema(!doc.cinema)
        case "?": NotificationCenter.default.post(name: .showShortcuts, object: doc)
        default: return e
        }
        return nil
    }

    private static func thumbnailCommand(_ e: NSEvent, doc: EditorDocument, mods: NSEvent.ModifierFlags) -> Bool {
        guard mods.contains(.command), !mods.contains(.control) else { return false }
        let chars = (e.charactersIgnoringModifiers ?? "").lowercased()
        let shift = mods.contains(.shift), opt = mods.contains(.option)
        switch (chars, shift, opt) {
        case ("j", false, false): doc.duplicateSelection()
        case ("]", false, false): doc.moveSelection(1)
        case ("[", false, false): doc.moveSelection(-1)
        case ("]", false, true), ("}", _, true): doc.arrange(toFront: true)
        case ("[", false, true), ("{", _, true): doc.arrange(toFront: false)
        case ("h", true, false): doc.toggleEnabled()
        case ("l", true, false):
            guard let id = doc.selection else { return true }
            doc.setLocked(doc.targets(id), !doc.isLockedDirect(id))
        case ("k", true, false): doc.placeImage(at: nil)
        case ("k", false, false): doc.aiPrompt = .generate
        case ("f", true, false):
            if doc.marquee != nil { doc.aiPrompt = .fill } else { doc.flash("Draw a marquee first (M)") }
        case ("b", false, true): doc.removeBackground()
        case ("=", _, false), ("+", _, false): doc.postBoard(.zoomIn)
        case ("-", _, false): doc.postBoard(.zoomOut)
        case ("0", false, false): doc.postBoard(.actualSize)
        case ("l", false, false): return true
        default: return false
        }
        return true
    }

    private static func thumbnailKey(
        _ e: NSEvent, doc: EditorDocument, setCinema: (Bool) -> Void, mods: NSEvent.ModifierFlags
    ) -> NSEvent? {
        guard mods.intersection([.control, .option, .command]).isEmpty else { return e }
        let shift = mods.contains(.shift)
        switch e.keyCode {
        case 123...126:
            let k: Double = shift ? 10 : 1
            let d: (Double, Double) =
                e.keyCode == 123 ? (-k, 0) : e.keyCode == 124 ? (k, 0) : e.keyCode == 125 ? (0, k) : (0, -k)
            return doc.nudge(dx: d.0, dy: d.1) ? nil : e
        case 51, 117: doc.deleteSelection(); return nil
        case 53:
            if AIPanelState.handleEscape(in: NSApp.keyWindow) { return nil }
            if doc.cinema {
                setCinema(false)
            } else if doc.viewerOnly {
                doc.viewerOnly = false
            } else if doc.aiPrompt != nil {
                doc.aiPrompt = nil
            } else if doc.marquee != nil {
                doc.marquee = nil
            } else if doc.tool != .move {
                doc.tool = .move
            } else {
                doc.selection = nil; doc.multiSelection = []
            }
            return nil
        case 49: return nil
        default: break
        }
        if shift {
            switch e.keyCode {
            case 29: doc.postBoard(.actualSize); return nil
            case 18: doc.postBoard(.fitAll); return nil
            case 19: doc.postBoard(.fitArtboard); return nil
            default: break
            }
        }
        switch (e.charactersIgnoringModifiers ?? "").lowercased() {
        case "v": doc.tool = .move
        case "m": doc.tool = .marquee
        case "w": doc.selectSubject()
        case "t": doc.tool = .text
        case "r": doc.tool = .rect
        case "o": doc.tool = .ellipse
        case "l": doc.tool = .line
        case "h": doc.tool = .hand
        case "z": doc.tool = .zoom
        case "a", "f":
            if let a = doc.target.artboardId, let p = doc.target.thumbnailId,
                let ab = doc.openThumbnail?.artboard(a)
            {
                doc.addArtboard(
                    preset: ArtboardPresets.all.first { $0.size == ab.size }
                        ?? .init(id: "artboard", title: "Artboard", size: ab.size), to: p)
            }
        case "p": setCinema(!doc.cinema)
        case "?": NotificationCenter.default.post(name: .showShortcuts, object: doc)
        default: return e
        }
        return nil
    }

    private static func isAIChatFocused(_ w: NSWindow?) -> Bool {
        guard Pref.chatEnabled else { return false }
        guard let w else { return false }
        if w.windowController is ChatWindowController { return true }
        if w.firstResponder is ChatNSTextView { return true }
        return AIPanelState.isOpen && (!Pref.agentsEnabled || Pref.store.string(forKey: Pref.aiPanelTab) != "activity")
            && FloatingRegions.isFocused(w)
    }
}
