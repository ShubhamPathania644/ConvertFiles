import SwiftUI
import ConversionEngine

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// Where converted files are saved by default.
enum DestinationMode: String, CaseIterable, Identifiable {
    case sameAsOriginal, defaultFolder, askEachTime
    var id: String { rawValue }
    var title: String {
        switch self {
        case .sameAsOriginal: return "Same folder as the original"
        case .defaultFolder: return "Default export folder"
        case .askEachTime: return "Ask every time"
        }
    }
}

/// User preferences, stored in UserDefaults. Each change is saved immediately.
@Observable @MainActor
final class AppSettings {
    private let defaults: UserDefaults

    var appearance: Appearance { didSet { set(appearance.rawValue, "appearance"); applyAppearance() } }
    var destinationMode: DestinationMode { didSet { set(destinationMode.rawValue, "destinationMode") } }
    var exportFolder: URL { didSet { set(exportFolder.path, "exportFolder") } }
    var imageQuality: Double { didSet { set(imageQuality, "imageQuality") } }
    var dpi: Int { didSet { set(dpi, "dpi") } }
    var documentPageSize: PageSizeOption { didSet { set(documentPageSize.rawValue, "documentPageSize") } }
    var imagePageSize: PageSizeOption { didSet { set(imagePageSize.rawValue, "imagePageSize") } }
    var ocr: OCRMode { didSet { set(ocr.rawValue, "ocr") } }
    var detectTables: Bool { didSet { set(detectTables, "detectTables") } }
    var preferLibreOfficeForWord: Bool { didSet { set(preferLibreOfficeForWord, "preferLibreOfficeForWord") } }
    var keepHistory: Bool { didSet { set(keepHistory, "keepHistory") } }
    var libreOfficePath: String { didSet { set(libreOfficePath, "libreOfficePath") } }

    static let resolutions = [72, 150, 300, 600]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func value<T>(_ key: String, _ fallback: T) -> T { defaults.object(forKey: key) as? T ?? fallback }
        appearance = Appearance(rawValue: value("appearance", "")) ?? .system
        destinationMode = DestinationMode(rawValue: value("destinationMode", "")) ?? .defaultFolder
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
        let savedFolder = value("exportFolder", "")
        exportFolder = savedFolder.isEmpty ? downloads : URL(fileURLWithPath: savedFolder, isDirectory: true)
        imageQuality = min(1, max(0.3, value("imageQuality", 0.85)))
        dpi = Self.resolutions.contains(value("dpi", 150)) ? value("dpi", 150) : 150
        documentPageSize = PageSizeOption(rawValue: value("documentPageSize", "")).flatMap { $0 == .fitImage ? nil : $0 }
            ?? (Locale.current.region?.identifier == "US" ? .letter : .a4)
        imagePageSize = PageSizeOption(rawValue: value("imagePageSize", "")) ?? .fitImage
        ocr = OCRMode(rawValue: value("ocr", "")) ?? .automatic
        detectTables = value("detectTables", true)
        preferLibreOfficeForWord = value("preferLibreOfficeForWord", true)
        keepHistory = value("keepHistory", true)
        libreOfficePath = value("libreOfficePath", "")
    }

    private func set(_ value: Any, _ key: String) { defaults.set(value, forKey: key) }

    func applyAppearance() {
        switch appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    /// Starting options for a new conversion, from the user's defaults.
    func makeOptions() -> ConversionOptions {
        var o = ConversionOptions()
        o.dpi = dpi
        o.imageQuality = imageQuality
        o.ocr = ocr
        o.detectTables = detectTables
        o.paperSize = documentPageSize
        o.pageSize = imagePageSize
        o.preferLibreOfficeForWord = preferLibreOfficeForWord
        return o
    }

    func resetToDefaults() {
        for key in ["appearance", "destinationMode", "exportFolder", "imageQuality", "dpi", "documentPageSize",
                    "imagePageSize", "ocr", "detectTables", "preferLibreOfficeForWord", "keepHistory", "libreOfficePath"] {
            defaults.removeObject(forKey: key)
        }
        let fresh = AppSettings(defaults: defaults)
        appearance = fresh.appearance
        destinationMode = fresh.destinationMode
        exportFolder = fresh.exportFolder
        imageQuality = fresh.imageQuality
        dpi = fresh.dpi
        documentPageSize = fresh.documentPageSize
        imagePageSize = fresh.imagePageSize
        ocr = fresh.ocr
        detectTables = fresh.detectTables
        preferLibreOfficeForWord = fresh.preferLibreOfficeForWord
        keepHistory = fresh.keepHistory
        libreOfficePath = fresh.libreOfficePath
    }
}
