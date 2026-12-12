import AppKit
import UniformTypeIdentifiers

enum FilePicker {
    static func files(_ types: [UTType] = [], multiple: Bool = false, message: String? = nil) -> [URL] {
        let p = NSOpenPanel()
        if multiple { p.allowsMultipleSelection = true }
        if !types.isEmpty { p.allowedContentTypes = types }
        if let message { p.message = message }
        return p.runModal() == .OK ? p.urls : []
    }

    static var projectTypes: [UTType] {
        ["arclight"].compactMap { UTType(filenameExtension: $0, conformingTo: .package) } + [.folder]
    }

    static func project(message: String? = nil) -> URL? {
        let p = NSOpenPanel()
        p.canChooseFiles = true; p.canChooseDirectories = true
        p.treatsFilePackagesAsDirectories = false
        p.allowedContentTypes = projectTypes
        if let message { p.message = message }
        return p.runModal() == .OK ? p.url : nil
    }

    static func folder(
        message: String? = nil, prompt: String? = nil, canCreate: Bool = false, startingAt dir: URL? = nil
    ) -> URL? {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false
        if canCreate { p.canCreateDirectories = true }
        if let message { p.message = message }
        if let prompt { p.prompt = prompt }
        if let dir { p.directoryURL = dir }
        return p.runModal() == .OK ? p.url : nil
    }
}
