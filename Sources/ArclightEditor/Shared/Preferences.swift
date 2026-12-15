import ArclightCore
import Foundation

enum Pref {
    static var store: UserDefaults = {
        guard ProcessInfo.processInfo.arguments.contains(where: { $0.contains(".xctest") }),
            let d = throwawayStore(in: testFolder)
        else { return .standard }
        atexit { try? FileManager.default.removeItem(at: Pref.testFolder) }
        return d
    }()
    private static var testFolder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(
            "arclight-test-settings-\(ProcessInfo.processInfo.processIdentifier)")
    }

    static func throwawayStore(in folder: URL) -> UserDefaults? {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return UserDefaults(suiteName: folder.appendingPathComponent("settings").path)
    }

    static let theme = "ui.theme"
    static let chatFeature = "ui.features.chat"
    static let agentsFeature = "ui.features.agents"
    static let scriptFeature = "ui.features.script"
    static var chatEnabled: Bool { PrefChanges.shared.read(chatFeature) as? Bool ?? true }
    static var agentsEnabled: Bool { PrefChanges.shared.read(agentsFeature) as? Bool ?? true }
    static var scriptEnabled: Bool { PrefChanges.shared.read(scriptFeature) as? Bool ?? true }
    static var panelEnabled: Bool { chatEnabled || agentsEnabled }
    static let thumbnails = "ui.features.thumbnails"
    static var thumbnailsEnabled: Bool { Pref.store.bool(forKey: thumbnails) }
    static let snapping = "ui.snapping"

    static let leftWidth = "ui.leftWidth"
    static let rightWidth = "ui.rightWidth"
    static let timelineHeight = "ui.timelineHeight"
    static let leftVisible = "ui.panel.leftVisible"
    static let rightVisible = "ui.panel.rightVisible"
    static let timelineVisible = "ui.panel.timelineVisible"

    static let aiPanel = "ui.aiPanel"
    static let aiFloat = "ui.aiFloat"
    static let aiFloating = "ui.aiPanel.floating"
    static let aiWidth = "ui.aiPanel.width"
    static let aiPanelTab = "ui.aiPanel.tab"
    static let aiPanelExpanded = "aiPanel.expanded"
    static let chatPlanOpen = "chat.planOpen"
    static let thumbnailLayersSplit = "thumbnail.layersSplit"
    static func activitySeen(_ project: URL) -> String { "ui.activitySeen." + project.standardizedFileURL.path }

    static let activityWho = "ui.activity.who"
    static let activityThisScene = "ui.activity.thisScene"
    static let activityReads = "ui.activity.reads"
    static let assetsCollapsed = "ui.assets.collapsed"

    static let layerDensity = "layers.density"
    static let layerRowHeight = "layers.rowHeight"
    static let audioLaneHeight = "timeline.audioLaneHeight"
    static let soundsLaneHeight = "timeline.soundsLaneHeight"
    static func layersCollapsed(projectPath: String, scene: String) -> String {
        "layers.collapsed.\(projectPath).\(scene)"
    }

    static let rulers = "canvas.rulers"
    static let centerLines = "canvas.centerLines"
    static let safeAreas = "canvas.safeAreas"
    static let thirds = "canvas.thirds"
    static let timestampBadge = "thumbnail.timestampBadge"
    static let feedThumbnail = "thumbnail.feedThumbnail"

    static let recentProjects = "recentProjects"
    static let mcpHarness = "ai.mcpHarness"
    static let clickTrace = "debug.clickTrace"

    static func storedSnapping(_ d: UserDefaults = Pref.store) -> Bool { d.object(forKey: snapping) as? Bool ?? true }
}
