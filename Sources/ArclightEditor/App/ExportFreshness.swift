import ArclightCore
import Foundation

/// Older projects have no export receipts. Only compare recognisable movie
/// names and the newest numbered copy in the selected export directory.
enum ExportFreshness {
    static func outdated(in folder: URL, store: ProjectStore, active: String) -> String? {
        guard
            let files = try? FileManager.default.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey], options: .skipsHiddenFiles
            )
        else { return nil }
        let scenes = store.orderedScenes
        guard let index = scenes.firstIndex(where: { $0.id == active }) else { return nil }
        let current = scenes[index]
        let names: Set<String> = [active, ExportSheet.fileName(current, at: index, of: scenes.count)]
        let joined = Exporter.joinedName(store.project.name)
        let ids = Set(scenes.map(\.id))
        var single: (String, Double)?, master: (String, Double)?
        for file in files where ["mov", "mp4"].contains(file.pathExtension.lowercased()) {
            var base = file.deletingPathExtension().lastPathComponent
            if !ids.contains(base) && base != joined && !names.contains(base), let suffix = base.lastIndex(of: "-"),
                let n = Int(base[base.index(after: suffix)...]), n >= 2
            {
                base = String(base[..<suffix])
            }
            if base.hasSuffix(".hevc") { base.removeLast(5) }
            guard names.contains(base) || base == joined,
                let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                values.isRegularFile == true, let date = values.contentModificationDate?.timeIntervalSince1970
            else { continue }
            if names.contains(base) {
                if date > single?.1 ?? 0 { single = (file.lastPathComponent, date) }
            } else if date > master?.1 ?? 0 {
                master = (file.lastPathComponent, date)
            }
        }
        func changed(_ scene: Scene, after date: Double) -> Bool {
            let path = store.url.appendingPathComponent(ProjectLayout.scenes).appendingPathComponent(scene.id + ".json")
            if FileStamp.of(path.path) > date { return true }
            return Set(scene.audibleClips.map(\.src)).contains {
                FileStamp.of(AssetPath.url($0, assets: store.assetsURL).path) > date
            }
        }
        let project = FileStamp.of(store.url.appendingPathComponent(ProjectLayout.projectFile).path)
        if let (name, date) = single, project > date || changed(current, after: date) { return name }
        if let (name, date) = master,
            project > date || scenes.contains(where: { changed($0, after: date) })
                || (store.project.soundtrack ?? []).contains(where: {
                    FileStamp.of(AssetPath.url($0.src, assets: store.assetsURL).path) > date
                })
        {
            return name
        }
        return nil
    }
}

extension EditorDocument {
    func refreshExportStatus() {
        let folder = exportJob.dest ?? url.appendingPathComponent(ProjectLayout.exports)
        let old = isThumbnail ? nil : ExportFreshness.outdated(in: folder, store: store, active: scene.id)
        if old != exportJob.outdated { exportJob.outdated = old }
    }
}
