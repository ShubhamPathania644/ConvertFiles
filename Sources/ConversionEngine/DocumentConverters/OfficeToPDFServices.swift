import Foundation
import AppKit
import PDFKit

/// Word → PDF. Uses LibreOffice for full layout fidelity; without it, falls back
/// to macOS's built-in Word reader (text and basic formatting) and says so.
public struct WordToPDFService: Converter {
    public init() {}

    public func convert(_ job: ConversionJob, context: ConversionContext) async throws -> ConversionOutput {
        let input = job.primary
        if context.options.preferLibreOfficeForWord, let engine = context.libreOffice {
            context.progress(0.1)
            let pdf = try await engine.convertToPDF(input.url, filter: "pdf:writer_pdf_Export", into: context.directory)
            return ConversionOutput(files: [pdf])
        }
        let types: [String: NSAttributedString.DocumentType] = ["docx": .officeOpenXML, "doc": .docFormat, "odt": .openDocument]
        guard let type = types[input.url.pathExtension.lowercased()] else { throw ConversionError.unsupportedFormat(input.name) }
        let text: NSAttributedString
        do {
            text = try NSAttributedString(url: input.url, options: [.documentType: type], documentAttributes: nil)
        } catch {
            throw ConversionError.conversionFailed(name: input.name, reason: "The file may be damaged or password-protected.")
        }
        let url = context.output("\(input.baseName).pdf")
        try TextLayoutRenderer.render(text, title: input.baseName, options: context.options, to: url, progress: context.progress)
        return ConversionOutput(files: [url], notes: [
            "Converted with the built-in macOS engine: text, basic formatting, and simple tables are kept; images, headers, footers, and complex layouts may be missing. Install LibreOffice for full-fidelity Word conversion.",
        ])
    }
}

/// Excel → PDF (requires LibreOffice).
public struct ExcelToPDFService: Converter {
    public init() {}

    public func convert(_ job: ConversionJob, context: ConversionContext) async throws -> ConversionOutput {
        guard let engine = context.libreOffice else {
            throw ConversionError.engineMissing(engine: "LibreOffice", needed: "Excel to PDF")
        }
        let filter = context.options.excelFitSheetToPage
            ? #"pdf:calc_pdf_Export:{"SinglePageSheets":{"type":"boolean","value":"true"}}"#
            : "pdf:calc_pdf_Export"
        context.progress(0.1)
        let pdf = try await engine.convertToPDF(job.primary.url, filter: filter, into: context.directory)
        return ConversionOutput(files: [pdf])
    }
}

/// PowerPoint → PDF (requires LibreOffice). One page per slide.
public struct PowerPointToPDFService: Converter {
    public init() {}

    public func convert(_ job: ConversionJob, context: ConversionContext) async throws -> ConversionOutput {
        guard let engine = context.libreOffice else {
            throw ConversionError.engineMissing(engine: "LibreOffice", needed: "PowerPoint to PDF")
        }
        context.progress(0.1)
        let pdf = try await engine.convertToPDF(job.primary.url, filter: "pdf:impress_pdf_Export", into: context.directory)
        return ConversionOutput(files: [pdf])
    }
}

/// TXT (and Markdown source) → PDF with selectable text.
public struct TextToPDFService: Converter {
    public init() {}

    public func convert(_ job: ConversionJob, context: ConversionContext) async throws -> ConversionOutput {
        let input = job.primary
        try FileChecks.requireReadableFile(input.url)
        var encoding = String.Encoding.utf8
        let string: String
        if let s = try? String(contentsOf: input.url, usedEncoding: &encoding) {
            string = s
        } else if let s = try? String(contentsOf: input.url, encoding: .isoLatin1) {
            string = s
        } else {
            throw ConversionError.unsupportedFormat(input.name)
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.15
        let text = NSAttributedString(string: string, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: CGFloat(context.options.fontSize), weight: .regular),
            .foregroundColor: NSColor.black,
            .paragraphStyle: paragraph,
        ])
        let url = context.output("\(input.baseName).pdf")
        try TextLayoutRenderer.render(text, title: input.baseName, options: context.options, to: url, progress: context.progress)
        return ConversionOutput(files: [url])
    }
}

/// RTF → PDF, keeping fonts, styles, colours, and alignment.
public struct RTFToPDFService: Converter {
    public init() {}

    public func convert(_ job: ConversionJob, context: ConversionContext) async throws -> ConversionOutput {
        let input = job.primary
        try FileChecks.requireReadableFile(input.url)
        let text: NSAttributedString
        do {
            text = try NSAttributedString(url: input.url, options: [.documentType: NSAttributedString.DocumentType.rtf],
                                          documentAttributes: nil)
        } catch {
            throw ConversionError.conversionFailed(name: input.name, reason: "It isn't a valid RTF document, or it is damaged.")
        }
        let url = context.output("\(input.baseName).pdf")
        try TextLayoutRenderer.render(text, title: input.baseName, options: context.options, to: url, progress: context.progress)
        return ConversionOutput(files: [url])
    }
}

/// Paginates attributed text onto PDF pages with TextKit. Text stays selectable.
enum TextLayoutRenderer {
    static func render(_ text: NSAttributedString, title: String, options: ConversionOptions, to output: URL,
                       progress: ProgressHandler) throws {
        guard !text.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ConversionError.conversionFailed(name: title, reason: "It has no text to convert.")
        }
        let size = options.paperSize.portraitSize ?? PageSizeOption.a4.portraitSize!
        let margin = CGFloat(options.documentMargin)
        let textRect = CGRect(origin: .zero, size: size).insetBy(dx: margin, dy: margin)
        guard textRect.width > 72, textRect.height > 72 else {
            throw ConversionError.invalidOption("The margins are too large for this paper size.")
        }

        let storage = NSTextStorage(attributedString: text)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        var ranges: [NSRange] = []
        while true {
            try Work.checkCancellation()
            let container = NSTextContainer(size: textRect.size)
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            let range = layout.glyphRange(for: container)
            if range.length == 0 { layout.removeTextContainer(at: layout.textContainers.count - 1); break }
            ranges.append(range)
            if NSMaxRange(range) >= layout.numberOfGlyphs { break }
            if ranges.count > 20_000 { throw ConversionError.invalidOption("This document is too long to convert.") }
        }

        let context = try PageRenderer.pdfContext(writingTo: output, info: [kCGPDFContextTitle as String: title])
        var closed = false
        defer { if !closed { context.closePDF() } }
        let previous = NSGraphicsContext.current
        defer { NSGraphicsContext.current = previous }
        for (index, range) in ranges.enumerated() {
            try Work.checkCancellation()
            PageRenderer.beginPage(context, size: size)
            context.saveGState()
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            layout.drawBackground(forGlyphRange: range, at: textRect.origin)
            layout.drawGlyphs(forGlyphRange: range, at: textRect.origin)
            context.restoreGState()
            context.endPDFPage()
            progress(Double(index + 1) / Double(ranges.count))
        }
        context.closePDF()
        closed = true
        try PDFVerifier.verify(output)
    }
}

enum PDFVerifier {
    /// Re-opens a written PDF to make sure it is valid and has pages.
    static func verify(_ url: URL) throws {
        guard let document = PDFDocument(url: url), document.pageCount > 0 else {
            throw ConversionError.writeFailed(url.lastPathComponent)
        }
    }
}
