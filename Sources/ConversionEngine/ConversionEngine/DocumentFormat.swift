import Foundation
import UniformTypeIdentifiers

/// File formats the app reads or writes.
public enum DocumentFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case pdf, jpg, png, heic, tiff, word, excel, powerPoint, html, text, rtf

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pdf: return "PDF"
        case .jpg: return "JPG"
        case .png: return "PNG"
        case .heic: return "HEIC"
        case .tiff: return "TIFF"
        case .word: return "Word"
        case .excel: return "Excel"
        case .powerPoint: return "PowerPoint"
        case .html: return "HTML"
        case .text: return "TXT"
        case .rtf: return "RTF"
        }
    }

    /// Extension used when this format is produced.
    public var outputExtension: String {
        switch self {
        case .pdf: return "pdf"
        case .jpg: return "jpg"
        case .png: return "png"
        case .heic: return "heic"
        case .tiff: return "tiff"
        case .word: return "docx"
        case .excel: return "xlsx"
        case .powerPoint: return "pptx"
        case .html: return "html"
        case .text: return "txt"
        case .rtf: return "rtf"
        }
    }

    /// Extensions accepted as input for this format.
    public var inputExtensions: [String] {
        switch self {
        case .pdf: return ["pdf"]
        case .jpg: return ["jpg", "jpeg"]
        case .png: return ["png"]
        case .heic: return ["heic", "heif"]
        case .tiff: return ["tif", "tiff"]
        case .word: return ["docx", "doc", "odt"]
        case .excel: return ["xlsx", "xls", "ods"]
        case .powerPoint: return ["pptx", "ppt", "odp"]
        case .html: return ["html", "htm"]
        case .text: return ["txt", "text", "md", "markdown"]
        case .rtf: return ["rtf"]
        }
    }

    public static let imageFormats: [DocumentFormat] = [.jpg, .png, .heic, .tiff]
    public var isImage: Bool { Self.imageFormats.contains(self) }

    public var contentTypes: [UTType] {
        inputExtensions.compactMap { UTType(filenameExtension: $0) }
    }

    /// Detects the format of a file from its extension. Content is validated later by each converter.
    public static func detect(_ url: URL) -> DocumentFormat? {
        let ext = url.pathExtension.lowercased()
        return allCases.first { $0.inputExtensions.contains(ext) }
    }
}
