import Foundation
import ConversionEngine

/// One conversion in Recent Conversions. Only metadata is stored: names, formats,
/// dates, status, and file paths. File contents are never copied or kept.
struct HistoryEntry: Codable, Identifiable, Hashable {
    enum Status: String, Codable {
        case succeeded, failed, cancelled
        var title: String {
            switch self {
            case .succeeded: return "Converted"
            case .failed: return "Failed"
            case .cancelled: return "Cancelled"
            }
        }
    }

    var id = UUID()
    var originalName: String
    var originalPath: String
    var kind: ConversionKind
    var date: Date
    var status: Status
    var outputPaths: [String]
    var message: String?

    var sourceFormat: DocumentFormat { kind.source }
    var targetFormat: DocumentFormat { kind.target }
    var outputs: [URL] { outputPaths.map { URL(fileURLWithPath: $0) } }
    /// Folder that holds the converted file(s).
    var outputFolder: URL? { outputs.first?.deletingLastPathComponent() }
    var existingOutputs: [URL] { outputs.filter { FileManager.default.fileExists(atPath: $0.path) } }
}

/// Persists history as JSON in Application Support.
@Observable @MainActor
final class HistoryStore {
    private(set) var entries: [HistoryEntry] = []
    private let fileURL: URL
    static let limit = 500

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("ConvertFiles", isDirectory: true)
            self.fileURL = support.appendingPathComponent("history.json")
        }
        load()
    }

    func add(_ entry: HistoryEntry) {
        entries.insert(entry, at: 0)
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
        save()
    }

    func remove(_ ids: Set<HistoryEntry.ID>) {
        entries.removeAll { ids.contains($0.id) }
        save()
    }

    func clear() {
        entries = []
        save()
    }

    /// Most-used conversions, most frequent first.
    func frequentKinds(limit: Int) -> [ConversionKind] {
        var counts: [ConversionKind: Int] = [:]
        for entry in entries where entry.status == .succeeded { counts[entry.kind, default: 0] += 1 }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.title < $1.key.title }
            .prefix(limit).map(\.key)
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        entries = (try? JSONDecoder().decode([HistoryEntry].self, from: data)) ?? []
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(entries).write(to: fileURL, options: .atomic)
        } catch {
            NSLog("ConvertFiles: could not save history: \(error.localizedDescription)")
        }
    }
}
