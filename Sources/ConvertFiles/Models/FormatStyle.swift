import SwiftUI
import ConversionEngine

/// How formats and conversions look in the UI: icons, colours, and short descriptions.
extension DocumentFormat {
    var symbol: String {
        switch self {
        case .pdf: return "doc.richtext.fill"
        case .jpg, .png, .heic: return "photo.fill"
        case .tiff: return "photo.stack.fill"
        case .word: return "doc.text.fill"
        case .excel: return "tablecells.fill"
        case .powerPoint: return "play.rectangle.fill"
        case .html: return "chevron.left.forwardslash.chevron.right"
        case .text: return "text.alignleft"
        case .rtf: return "doc.plaintext.fill"
        }
    }

    var tint: Color {
        switch self {
        case .pdf: return Theme.Palette.brand
        case .jpg: return Theme.Palette.amber
        case .png: return Color(red: 0.13, green: 0.62, blue: 0.72)
        case .heic: return Color(red: 0.85, green: 0.35, blue: 0.62)
        case .tiff: return Color(red: 0.45, green: 0.47, blue: 0.80)
        case .word: return Theme.Palette.blue
        case .excel: return Theme.Palette.green
        case .powerPoint: return Color(red: 0.90, green: 0.45, blue: 0.18)
        case .html: return Theme.Palette.purple
        case .text: return Theme.Palette.slate
        case .rtf: return Color(red: 0.25, green: 0.55, blue: 0.55)
        }
    }

    /// Extensions shown to users, e.g. "DOCX, DOC, ODT".
    var extensionList: String { inputExtensions.filter { $0 != "jpeg" && $0 != "tif" && $0 != "htm" && $0 != "text" && $0 != "markdown" }
        .map { $0.uppercased() }.joined(separator: ", ") }
}

extension ConversionDirection {
    var symbol: String { self == .fromPDF ? "arrow.up.doc.fill" : "arrow.down.doc.fill" }
    var tint: Color { self == .fromPDF ? Theme.Palette.blue : Theme.Palette.brand }
    var subtitle: String {
        self == .fromPDF
            ? "Turn PDFs into images, editable documents, spreadsheets, slides, web pages, or text."
            : "Create PDFs from images, Office documents, web pages, and text files."
    }
}

extension ConversionKind {
    var symbol: String { otherFormat.symbol }
    var tint: Color { otherFormat.tint }

    var subtitle: String {
        switch self {
        case .pdfToJPG: return "Save each page as a JPG image."
        case .pdfToPNG: return "Save each page as a lossless PNG image."
        case .pdfToTIFF: return "Save each page as a TIFF image."
        case .pdfToWord: return "Editable DOCX with headings, paragraphs, tables, and images."
        case .pdfToExcel: return "Tables and numbers placed into spreadsheet cells."
        case .pdfToPowerPoint: return "One slide per page with editable text boxes and images."
        case .pdfToHTML: return "A web page that keeps the page layout, or reflows."
        case .pdfToText: return "Plain text from the text layer, or OCR for scans."
        case .jpgToPDF: return "Turn photos into a PDF, one image per page."
        case .pngToPDF: return "Turn screenshots and graphics into a PDF."
        case .heicToPDF: return "Convert iPhone and iPad photos into a PDF."
        case .tiffToPDF: return "Multi-page TIFFs and scans into a PDF."
        case .wordToPDF: return "DOCX, DOC, and ODT documents to PDF."
        case .excelToPDF: return "XLSX, XLS, and ODS spreadsheets to PDF."
        case .powerPointToPDF: return "PPTX, PPT, and ODP presentations to PDF."
        case .htmlToPDF: return "Local HTML pages to a paginated PDF."
        case .textToPDF: return "Plain text and Markdown files to PDF."
        case .rtfToPDF: return "Rich Text documents with their formatting."
        }
    }

    /// File types the open panel and drop targets accept.
    var acceptedFormats: [DocumentFormat] { isImageInput ? DocumentFormat.imageFormats : [source] }
}
