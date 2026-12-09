import Foundation

public enum PageSizeOption: String, CaseIterable, Sendable, Codable, Identifiable {
    case fitImage, a4, letter, legal
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .fitImage: return "Same as image"
        case .a4: return "A4"
        case .letter: return "US Letter"
        case .legal: return "US Legal"
        }
    }
    /// Portrait size in points, or nil to match the content.
    public var portraitSize: CGSize? {
        switch self {
        case .fitImage: return nil
        case .a4: return CGSize(width: 595.28, height: 841.89)
        case .letter: return CGSize(width: 612, height: 792)
        case .legal: return CGSize(width: 612, height: 1008)
        }
    }
    public static let paperSizes: [PageSizeOption] = [.a4, .letter, .legal]
}

public enum PageOrientation: String, CaseIterable, Sendable, Codable, Identifiable {
    case automatic, portrait, landscape
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

public enum ImageScaling: String, CaseIterable, Sendable, Codable, Identifiable {
    /// Scale the whole image to fit inside the margins.
    case fit
    /// Scale to cover the page, cropping the overflow.
    case fill
    /// Draw at 72 DPI-equivalent size, shrinking only if it doesn't fit.
    case original
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .fit: return "Fit to page"
        case .fill: return "Fill page"
        case .original: return "Original size"
        }
    }
}

public enum OCRMode: String, CaseIterable, Sendable, Codable, Identifiable {
    /// Recognize text only on pages that have no text layer (scanned pages).
    case automatic
    case off
    public var id: String { rawValue }
    public var title: String { self == .automatic ? "Scanned pages only" : "Off" }
}

public enum HTMLLayout: String, CaseIterable, Sendable, Codable, Identifiable {
    /// Absolutely positioned text and images, matching the PDF pages.
    case exact
    /// Semantic headings, paragraphs, tables, and images that reflow.
    case reflowable
    public var id: String { rawValue }
    public var title: String { self == .exact ? "Keep layout" : "Reflowable" }
}

public enum SheetLayout: String, CaseIterable, Sendable, Codable, Identifiable {
    case sheetPerPage, singleSheet
    public var id: String { rawValue }
    public var title: String { self == .sheetPerPage ? "One sheet per page" : "All pages in one sheet" }
}

/// Every setting a conversion can use. A value type, safe to hand to background work.
public struct ConversionOptions: Sendable, Equatable {
    // PDF → images
    public var dpi: Int = 150
    public var imageQuality: Double = 0.85
    /// Page range like "1-3, 5" (1-based); nil or empty means all pages.
    public var pageRange: String?

    // PDF → documents
    public var ocr: OCRMode = .automatic
    public var detectTables = true
    public var keepPageBreaks = true
    public var includeImages = true
    public var sheetLayout: SheetLayout = .sheetPerPage
    public var htmlLayout: HTMLLayout = .exact
    public var includePageMarkers = false

    // Images → PDF
    public var pageSize: PageSizeOption = .fitImage
    public var orientation: PageOrientation = .automatic
    public var scaling: ImageScaling = .fit
    public var margin: Double = 0
    /// Combine all selected images into one PDF instead of one PDF per image.
    public var combineImages = true

    // Documents → PDF
    public var paperSize: PageSizeOption = .a4
    public var documentMargin: Double = 54
    public var fontSize: Double = 11
    public var excelFitSheetToPage = false
    public var loadRemoteContent = false
    public var printBackgrounds = true
    /// Use LibreOffice for Word files when it's installed.
    public var preferLibreOfficeForWord = true

    public init() {}
}
