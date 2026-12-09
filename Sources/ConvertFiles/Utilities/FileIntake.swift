import AppKit
import UniformTypeIdentifiers
import ConversionEngine

/// Turns dropped or chosen items into a flat list of files.
enum FileIntake {
    /// Folders contribute their top-level, non-hidden files.
    static func expand(_ urls: [URL]) -> [URL] {
        let fm = FileManager.default
        var result: [URL] = []
        for url in urls {
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue {
                let children = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isRegularFileKey],
                                                            options: [.skipsHiddenFiles])) ?? []
                result += children
                    .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
                    .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            } else {
                result.append(url)
            }
        }
        return result
    }

    static func size(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    /// "a.pdf", "a.pdf and b.pdf", "a.pdf, b.pdf, and 3 more"
    static func list(_ names: [String]) -> String {
        let quoted = names.map { "“\($0)”" }
        switch quoted.count {
        case 0: return ""
        case 1: return quoted[0]
        case 2: return "\(quoted[0]) and \(quoted[1])"
        case 3: return "\(quoted[0]), \(quoted[1]), and \(quoted[2])"
        default: return "\(quoted[0]), \(quoted[1]), and \(quoted.count - 2) more"
        }
    }

    static var allSupportedTypes: [UTType] { DocumentFormat.allCases.flatMap(\.contentTypes) }
}

/// Native open panels and Finder actions.
@MainActor
enum FilePanels {
    static func chooseFiles(types: [UTType], message: String? = nil) -> [URL] {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = types
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = "Add"
        panel.message = message ?? ""
        return panel.runModal() == .OK ? panel.urls : []
    }

    static func chooseFolder(prompt: String = "Choose", message: String? = nil, startingAt: URL? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = prompt
        panel.message = message ?? ""
        panel.directoryURL = startingAt
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func chooseApplication() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Use"
        panel.message = "Choose LibreOffice.app"
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func reveal(_ urls: [URL]) {
        let existing = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !existing.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(existing)
    }

    static func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }
}

enum Format {
    static func bytes(_ count: Int64) -> String { ByteCountFormatter.string(fromByteCount: count, countStyle: .file) }
    static func percent(_ fraction: Double) -> String { fraction.formatted(.percent.precision(.fractionLength(0))) }

    /// "~/Downloads" style path for display.
    static func path(_ url: URL) -> String {
        (url.path as NSString).abbreviatingWithTildeInPath
    }
}
