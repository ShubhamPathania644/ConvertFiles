import Foundation
import CoreGraphics

/// Shared steps for PDF → document conversions.
enum PDFDocumentPipeline {
    /// Analyses pages (80% of progress) and reports OCR use.
    static func analyze(_ job: ConversionJob, context: ConversionContext, includeImages: Bool) throws -> (pages: [PageContent], notes: [String]) {
        let pages = try PDFContentAnalyzer.analyze(job.primary, options: context.options, includeImages: includeImages) {
            context.progress($0 * 0.8)
        }
        var notes: [String] = []
        let ocrPages = pages.filter(\.usedOCR).count
        if ocrPages > 0 {
            notes.append("\(ocrPages) scanned page\(ocrPages == 1 ? " was" : "s were") converted with text recognition (OCR). Check the text for recognition errors.")
        }
        let emptyScanned = pages.filter(\.lines.isEmpty).count
        if context.options.ocr == .off && emptyScanned > 0 {
            notes.append("\(emptyScanned) page\(emptyScanned == 1 ? " has" : "s have") no text layer. Turn on OCR to convert scanned pages.")
        }
        return (pages, notes)
    }

    static func requireContent(_ pages: [PageContent], input: ConversionInput, options: ConversionOptions) throws {
        guard pages.contains(where: \.hasContent) else {
            let reason = options.ocr == .off
                ? "No text or images were found. If this is a scanned document, turn on OCR."
                : "No text or images were found, and no text could be recognized."
            throw ConversionError.conversionFailed(name: input.name, reason: reason)
        }
    }
}

/// PDF → TXT. Uses the text layer, with OCR for scanned pages.
public struct PDFToTextService: Converter {
    public init() {}

    public func convert(_ job: ConversionJob, context: ConversionContext) async throws -> ConversionOutput {
        let (pages, notes) = try PDFDocumentPipeline.analyze(job, context: context, includeImages: false)
        var text = ""
        for page in pages {
            if context.options.includePageMarkers { text += "--- Page \(page.index + 1) ---\n" }
            var previous: TextLine?
            for line in page.lines {
                if let previous, line.frame.minY - previous.frame.maxY > previous.frame.height * 0.8 { text += "\n" }
                text += (line.segments.count > 1 ? line.segments.map(\.text).joined(separator: "\t") : line.text) + "\n"
                previous = line
            }
            text += "\n"
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "--- Page", with: "").isEmpty,
              pages.contains(where: { !$0.lines.isEmpty }) else {
            throw ConversionError.conversionFailed(name: job.primary.name, reason: context.options.ocr == .off
                ? "This PDF has no selectable text. If it's a scanned document, turn on OCR."
                : "No text could be found or recognized in this PDF.")
        }
        let url = context.output("\(job.primary.baseName).txt")
        do { try text.write(to: url, atomically: true, encoding: .utf8) } catch {
            throw ConversionError.wrap(error, fileName: url.lastPathComponent)
        }
        return ConversionOutput(files: [url], notes: notes)
    }
}

/// PDF → Word: editable paragraphs, headings, tables, and images.
public struct PDFToWordService: Converter {
    public init() {}

    public func convert(_ job: ConversionJob, context: ConversionContext) async throws -> ConversionOutput {
        let o = context.options
        let (pages, notes) = try PDFDocumentPipeline.analyze(job, context: context, includeImages: o.includeImages)
        try PDFDocumentPipeline.requireContent(pages, input: job.primary, options: o)
        let blocks = LayoutAnalyzer.blocks(pages, detectTables: o.detectTables, keepPageBreaks: o.keepPageBreaks,
                                           includeImages: o.includeImages)
        let pageSize = pages.first?.size ?? CGSize(width: 612, height: 792)
        // Use the PDF's own left margin when it looks like a real margin.
        let left = pages.flatMap(\.lines).map(\.frame.minX).min() ?? 72
        let margin = min(90, max(36, left))
        let writer = DocxWriter(pageSize: pageSize, margin: margin, title: job.primary.baseName, blocks: blocks)
        let url = context.output("\(job.primary.baseName).docx")
        try writer.write(to: url)
        context.progress(1)
        return ConversionOutput(files: [url], notes: notes)
    }
}

/// PDF → Excel: one row per text line, cells aligned into columns.
public struct PDFToExcelService: Converter {
    public init() {}

    public func convert(_ job: ConversionJob, context: ConversionContext) async throws -> ConversionOutput {
        let o = context.options
        let (pages, notes) = try PDFDocumentPipeline.analyze(job, context: context, includeImages: false)
        guard pages.contains(where: { !$0.lines.isEmpty }) else {
            throw ConversionError.conversionFailed(name: job.primary.name, reason: o.ocr == .off
                ? "No text or tables were found. If this is a scanned document, turn on OCR."
                : "No text or tables were found in this PDF.")
        }
        var sheets: [XlsxWriter.Sheet] = []
        switch o.sheetLayout {
        case .sheetPerPage:
            for page in pages where !page.lines.isEmpty {
                let (rows, bold) = LayoutAnalyzer.sheetRows(page)
                sheets.append(XlsxWriter.Sheet(name: "Page \(page.index + 1)", rows: rows, boldRows: bold))
            }
        case .singleSheet:
            var all: [[XlsxWriter.Cell]] = []
            var bold = Set<Int>()
            for page in pages where !page.lines.isEmpty {
                if !all.isEmpty { all.append([]) }
                let (rows, b) = LayoutAnalyzer.sheetRows(page)
                bold.formUnion(b.map { $0 + all.count })
                all += rows
            }
            sheets = [XlsxWriter.Sheet(name: job.primary.baseName, rows: all, boldRows: bold)]
        }
        let url = context.output("\(job.primary.baseName).xlsx")
        try XlsxWriter(title: job.primary.baseName, sheets: sheets).write(to: url)
        context.progress(1)
        return ConversionOutput(files: [url], notes: notes)
    }
}

/// PDF → PowerPoint: one slide per page with editable text boxes and pictures in place.
public struct PDFToPowerPointService: Converter {
    public init() {}

    public func convert(_ job: ConversionJob, context: ConversionContext) async throws -> ConversionOutput {
        let o = context.options
        let (pages, notes) = try PDFDocumentPipeline.analyze(job, context: context, includeImages: o.includeImages)
        try PDFDocumentPipeline.requireContent(pages, input: job.primary, options: o)
        var slides: [PptxWriter.Slide] = []
        for page in pages {
            var slide = PptxWriter.Slide(pageSize: page.size)
            for line in page.lines {
                if line.segments.count > 1 {
                    // Separate boxes keep columns where they were.
                    let style = line.runs.first ?? StyledRun(text: "")
                    for segment in line.segments {
                        var run = style
                        run.text = segment.text
                        slide.texts.append(.init(frame: segment.frame, runs: [run]))
                    }
                } else {
                    slide.texts.append(.init(frame: line.frame, runs: line.runs))
                }
            }
            slide.pictures = page.images.map { PptxWriter.Picture(frame: $0.frame, image: $0.image) }
            slides.append(slide)
        }
        let url = context.output("\(job.primary.baseName).pptx")
        try PptxWriter(title: job.primary.baseName, slideSize: pages.first?.size ?? CGSize(width: 720, height: 540),
                       slides: slides).write(to: url)
        context.progress(1)
        return ConversionOutput(files: [url], notes: notes)
    }
}

/// PDF → HTML: a single self-contained file (images embedded).
public struct PDFToHTMLService: Converter {
    public init() {}

    public func convert(_ job: ConversionJob, context: ConversionContext) async throws -> ConversionOutput {
        let o = context.options
        let (pages, notes) = try PDFDocumentPipeline.analyze(job, context: context, includeImages: o.includeImages)
        try PDFDocumentPipeline.requireContent(pages, input: job.primary, options: o)
        let title = XML.escape(job.primary.baseName)
        var html = """
        <!DOCTYPE html>
        <html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="generator" content="ConvertFiles"><title>\(title)</title>
        <style>\(o.htmlLayout == .exact ? Self.exactCSS : Self.flowCSS)</style></head><body>

        """
        switch o.htmlLayout {
        case .exact: html += exactBody(pages, includeImages: o.includeImages)
        case .reflowable: html += flowBody(pages, options: o)
        }
        html += "</body></html>\n"
        let url = context.output("\(job.primary.baseName).html")
        do { try html.write(to: url, atomically: true, encoding: .utf8) } catch {
            throw ConversionError.wrap(error, fileName: url.lastPathComponent)
        }
        context.progress(1)
        return ConversionOutput(files: [url], notes: notes)
    }

    private static let exactCSS = """
    body{margin:0;padding:24px 0;background:#e5e7eb;font-family:Helvetica,Arial,sans-serif}
    .page{position:relative;margin:0 auto 24px;background:#fff;box-shadow:0 2px 8px rgba(0,0,0,.15);overflow:hidden}
    .page span{position:absolute;white-space:pre;line-height:1;transform-origin:0 0}
    .page img{position:absolute}
    @media print{body{background:none;padding:0}.page{box-shadow:none;margin:0;page-break-after:always}}
    """

    private static let flowCSS = """
    body{max-width:800px;margin:40px auto;padding:0 24px;font-family:-apple-system,Helvetica,Arial,sans-serif;line-height:1.5;color:#111}
    img{max-width:100%;height:auto}table{border-collapse:collapse;margin:1em 0}td{border:1px solid #ccc;padding:4px 8px;vertical-align:top}
    hr.page-break{border:0;border-top:1px dashed #ccc;margin:2em 0}
    """

    private func style(_ run: StyledRun) -> String {
        var css = "font-family:'\(XML.escape(run.fontFamily))',Helvetica,Arial,sans-serif;font-size:\(fmt(run.fontSize))pt"
        if run.bold { css += ";font-weight:bold" }
        if run.italic { css += ";font-style:italic" }
        if run.colorHex != "000000" { css += ";color:#\(run.colorHex)" }
        return css
    }

    private func fmt(_ v: CGFloat) -> String { String(format: "%.1f", v) }

    private func dataURI(_ image: EmbeddedImage) -> String {
        "data:\(image.mimeType);base64,\(image.data.base64EncodedString())"
    }

    private func exactBody(_ pages: [PageContent], includeImages: Bool) -> String {
        var html = ""
        for page in pages {
            html += #"<section class="page" style="width:\#(fmt(page.size.width))pt;height:\#(fmt(page.size.height))pt">"#
            if includeImages {
                for item in page.images {
                    let f = item.frame
                    html += #"<img alt="" src="\#(dataURI(item.image))" style="left:\#(fmt(f.minX))pt;top:\#(fmt(f.minY))pt;width:\#(fmt(f.width))pt;height:\#(fmt(f.height))pt">"#
                }
            }
            for line in page.lines {
                let pieces: [(CGRect, [StyledRun])] = line.segments.count > 1
                    ? line.segments.map { s in (s.frame, [StyledRun(text: s.text, fontFamily: line.runs.first?.fontFamily ?? "Helvetica",
                                                                    fontSize: line.fontSize, bold: line.isBold,
                                                                    colorHex: line.runs.first?.colorHex ?? "000000")]) }
                    : [(line.frame, line.runs)]
                for (frame, runs) in pieces {
                    html += #"<span style="left:\#(fmt(frame.minX))pt;top:\#(fmt(frame.minY))pt">"#
                    for run in runs { html += #"<span style="position:static;\#(style(run))">\#(XML.escape(run.text))</span>"# }
                    html += "</span>"
                }
            }
            html += "</section>\n"
        }
        return html
    }

    private func flowBody(_ pages: [PageContent], options o: ConversionOptions) -> String {
        let blocks = LayoutAnalyzer.blocks(pages, detectTables: o.detectTables, keepPageBreaks: o.keepPageBreaks,
                                           includeImages: o.includeImages)
        var html = ""
        for block in blocks {
            switch block {
            case .paragraph(let runs, let role, let alignment):
                let tag = role == .heading1 ? "h1" : role == .heading2 ? "h2" : "p"
                let align = alignment == .center ? #" style="text-align:center""# : alignment == .right ? #" style="text-align:right""# : ""
                html += "<\(tag)\(align)>"
                for run in runs {
                    var text = XML.escape(run.text)
                    if run.bold && role == .body { text = "<strong>\(text)</strong>" }
                    if run.italic { text = "<em>\(text)</em>" }
                    if run.colorHex != "000000" { text = #"<span style="color:#\#(run.colorHex)">\#(text)</span>"# }
                    html += text
                }
                html += "</\(tag)>\n"
            case .table(let rows, _, let header):
                html += "<table>\n"
                for (r, row) in rows.enumerated() {
                    let cell = header && r == 0 ? "th" : "td"
                    html += "<tr>" + row.map { "<\(cell)>\(XML.escape($0))</\(cell)>" }.joined() + "</tr>\n"
                }
                html += "</table>\n"
            case .image(let image, let size):
                html += #"<p><img alt="" src="\#(dataURI(image))" width="\#(Int(size.width))"></p>"# + "\n"
            case .pageBreak:
                html += #"<hr class="page-break">"# + "\n"
            }
        }
        return html
    }
}
