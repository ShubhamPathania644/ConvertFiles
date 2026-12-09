import Foundation

/// A private scratch directory for one processing job.
///
/// Outputs are written here first and only moved to the user's chosen location
/// after a successful run, so a failed or cancelled job never leaves partial files
/// behind. The directory is readable only by the current user and is removed by
/// `cleanUp()` (and, as a fallback, at app launch/quit via `removeAll()`).
public final class TempWorkspace: @unchecked Sendable {
    public let directory: URL

    static var root: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ConvertFiles-Work", isDirectory: true)
    }

    public init() throws {
        let fm = FileManager.default
        let root = Self.root
        try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        directory = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    }

    /// A unique, filesystem-safe output URL inside the workspace.
    public func file(named name: String) -> URL {
        let safe = Self.sanitize(name)
        var candidate = directory.appendingPathComponent(safe)
        let base = candidate.deletingPathExtension().lastPathComponent
        let ext = candidate.pathExtension
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        return candidate
    }

    public func cleanUp() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Removes every leftover workspace (e.g. after a crash).
    public static func removeAll() {
        try? FileManager.default.removeItem(at: root)
    }

    static func sanitize(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>").union(.controlCharacters)
        let cleaned = name.components(separatedBy: invalid).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Document" : String(cleaned.prefix(200))
    }
}

/// Naming helpers shared by services.
public enum OutputName {
    /// "Report.pdf" + "compressed" → "Report-compressed.pdf"
    public static func derived(from url: URL, suffix: String, extension ext: String = "pdf") -> String {
        "\(url.deletingPathExtension().lastPathComponent)-\(suffix).\(ext)"
    }
}
