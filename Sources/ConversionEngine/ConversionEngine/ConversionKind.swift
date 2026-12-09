import Foundation

public enum ConversionDirection: String, CaseIterable, Codable, Sendable, Identifiable {
    case fromPDF, toPDF
    public var id: String { rawValue }
    public var title: String { self == .fromPDF ? "PDF to Other Formats" : "Other Formats to PDF" }
}

/// Every supported conversion. Each one has a working, tested converter.
public enum ConversionKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case pdfToJPG, pdfToPNG, pdfToTIFF, pdfToWord, pdfToExcel, pdfToPowerPoint, pdfToHTML, pdfToText
    case jpgToPDF, pngToPDF, heicToPDF, tiffToPDF, wordToPDF, excelToPDF, powerPointToPDF, htmlToPDF, textToPDF, rtfToPDF

    public var id: String { rawValue }

    public var source: DocumentFormat {
        switch self {
        case .pdfToJPG, .pdfToPNG, .pdfToTIFF, .pdfToWord, .pdfToExcel, .pdfToPowerPoint, .pdfToHTML, .pdfToText: return .pdf
        case .jpgToPDF: return .jpg
        case .pngToPDF: return .png
        case .heicToPDF: return .heic
        case .tiffToPDF: return .tiff
        case .wordToPDF: return .word
        case .excelToPDF: return .excel
        case .powerPointToPDF: return .powerPoint
        case .htmlToPDF: return .html
        case .textToPDF: return .text
        case .rtfToPDF: return .rtf
        }
    }

    public var target: DocumentFormat {
        switch self {
        case .pdfToJPG: return .jpg
        case .pdfToPNG: return .png
        case .pdfToTIFF: return .tiff
        case .pdfToWord: return .word
        case .pdfToExcel: return .excel
        case .pdfToPowerPoint: return .powerPoint
        case .pdfToHTML: return .html
        case .pdfToText: return .text
        default: return .pdf
        }
    }

    public var direction: ConversionDirection { source == .pdf ? .fromPDF : .toPDF }

    /// The format that isn't PDF (used for cards and history).
    public var otherFormat: DocumentFormat { direction == .fromPDF ? target : source }

    public var title: String { "\(source.title) to \(target.title)" }

    public var isImageInput: Bool { [.jpgToPDF, .pngToPDF, .heicToPDF, .tiffToPDF].contains(self) }
    public var isImageOutput: Bool { [.pdfToJPG, .pdfToPNG, .pdfToTIFF].contains(self) }
    /// PDF → Word/Excel/PowerPoint/HTML/TXT analyse page content (and may use OCR).
    public var analyzesPDFContent: Bool { [.pdfToWord, .pdfToExcel, .pdfToPowerPoint, .pdfToHTML, .pdfToText].contains(self) }

    /// Needs LibreOffice; there is no faithful built-in alternative.
    public var requiresLibreOffice: Bool { self == .excelToPDF || self == .powerPointToPDF }
    /// Uses LibreOffice when available, with a basic built-in fallback.
    public var prefersLibreOffice: Bool { self == .wordToPDF }

    public static func kinds(_ direction: ConversionDirection) -> [ConversionKind] {
        allCases.filter { $0.direction == direction }
    }

    /// Conversions that accept `url` as input.
    public static func kinds(accepting url: URL) -> [ConversionKind] {
        guard let format = DocumentFormat.detect(url) else { return [] }
        return allCases.filter { $0.source == format }
    }
}
