import Foundation
import PDFKit
import CoreText
import ImageIO
import UniformTypeIdentifiers
@testable import ConversionEngine

extension Fixtures {
    static func draw(_ text: String, in context: CGContext, x: CGFloat, top: CGFloat, pageHeight: CGFloat,
                     size: CGFloat = 12, bold: Bool = false) {
        let font = CTFontCreateWithName((bold ? "Helvetica-Bold" : "Helvetica") as CFString, size, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
        ]))
        context.textPosition = CGPoint(x: x, y: pageHeight - top - size)
        CTLineDraw(line, context)
    }

    /// A report-like PDF: heading, paragraph, a 3-column table, and a JPEG photo.
    @discardableResult
    func reportPDF(_ name: String = "report.pdf", pages: Int = 1) throws -> URL {
        let url = url(name)
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        let photo = try Fixtures.jpegBackedImage(width: 400, height: 300)
        for p in 1...pages {
            ctx.beginPDFPage(nil)
            Fixtures.draw("Quarterly Report \(p)", in: ctx, x: 72, top: 72, pageHeight: 792, size: 24, bold: true)
            Fixtures.draw("Revenue grew strongly across every region this quarter.", in: ctx, x: 72, top: 120, pageHeight: 792)
            Fixtures.draw("Margins also improved thanks to lower costs.", in: ctx, x: 72, top: 136, pageHeight: 792)
            let rows = [["Product", "Units", "Price"], ["Apple", "3", "1.25"], ["Banana", "12", "0.50"], ["Cherry", "1,200", "7.00"]]
            for (r, row) in rows.enumerated() {
                for (c, cell) in row.enumerated() {
                    Fixtures.draw(cell, in: ctx, x: 72 + CGFloat(c) * 150, top: 180 + CGFloat(r) * 20, pageHeight: 792, bold: r == 0)
                }
            }
            ctx.draw(photo, in: CGRect(x: 72, y: 792 - 300 - 360, width: 200, height: 150))
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return url
    }

    /// A CGImage decoded from JPEG data, so Core Graphics embeds it as a JPEG (DCT) stream.
    static func jpegBackedImage(width: Int, height: Int) throws -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 0.1, green: 0.6, blue: 0.3, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setFillColor(CGColor(srgbRed: 0.9, green: 0.8, blue: 0.1, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))
        return try ImageEncoding.jpegImage(from: ctx.makeImage()!, quality: 0.9)
    }

    /// An image-only PDF of rendered text, like a scan.
    func scannedPDF(_ name: String = "scan.pdf", text: String) throws -> URL {
        let width = 1700, height = 2200
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        Fixtures.draw(text, in: ctx, x: 150, top: 200, pageHeight: CGFloat(height), size: 64)
        let png = url("scan-page.png")
        let dest = CGImageDestinationCreateWithURL(png as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
        let out = url(name)
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let pdf = CGContext(out as CFURL, mediaBox: &box, nil)!
        pdf.beginPDFPage(nil)
        pdf.draw(CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(png as CFURL, nil)!, 0, nil)!, in: box)
        pdf.endPDFPage()
        pdf.closePDF()
        return out
    }

    /// A two-frame TIFF.
    func multiPageTIFF(_ name: String = "pages.tiff") throws -> URL {
        let url = url(name)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.tiff.identifier as CFString, 2, nil)!
        for _ in 0..<2 { CGImageDestinationAddImage(dest, try Fixtures.noiseImage(side: 64), nil) }
        precondition(CGImageDestinationFinalize(dest))
        return url
    }

    func docx(_ name: String, paragraphs: [String]) throws -> URL {
        let url = url(name)
        let blocks = paragraphs.map { DocumentBlock.paragraph(runs: [StyledRun(text: $0)], role: .body, alignment: .left) }
        try DocxWriter(blocks: blocks).write(to: url)
        return url
    }
}

/// Validates Office files the way another application would open them.
enum OfficeValidation {
    @discardableResult
    static func run(_ tool: String, _ args: [String]) -> (status: Int32, output: Data) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        try? p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, data)
    }

    /// ZIP integrity (CRCs, deflate streams) via the system unzip.
    static func zipIsValid(_ url: URL) -> Bool {
        run("/usr/bin/unzip", ["-tq", url.path]).status == 0
    }

    static func entries(_ url: URL) -> [String] {
        String(decoding: run("/usr/bin/unzip", ["-Z1", url.path]).output, as: UTF8.self)
            .split(separator: "\n").map(String.init)
    }

    /// Reads one part. Extracts with ditto because unzip treats "[Content_Types].xml" as a wildcard.
    static func entry(_ url: URL, _ name: String) -> Data {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("unzip-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        run("/usr/bin/ditto", ["-x", "-k", url.path, dir.path])
        return (try? Data(contentsOf: dir.appendingPathComponent(name))) ?? Data()
    }

    /// Every XML part must be well-formed.
    static func xmlPartsAreWellFormed(_ url: URL) -> Bool {
        for name in entries(url) where name.hasSuffix(".xml") || name.hasSuffix(".rels") {
            guard (try? XMLDocument(data: entry(url, name))) != nil else { return false }
        }
        return true
    }

    static var libreOffice: LibreOfficeEngine? { LibreOfficeEngine.locate() }

    /// Opens the file in LibreOffice and renders it to PDF, returning the PDF text.
    static func renderWithLibreOffice(_ url: URL) async throws -> String? {
        guard let engine = libreOffice else { return nil }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lo-check-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let pdf = try await engine.convertToPDF(url, filter: "pdf", into: dir)
        let doc = PDFDocument(url: pdf)!
        return (0..<doc.pageCount).compactMap { doc.page(at: $0)?.string }.joined(separator: "\n")
    }
}

/// Runs a conversion end to end through the ConversionManager.
func convert(_ kind: ConversionKind, _ inputs: [URL], options: ConversionOptions = ConversionOptions(),
             passwords: [String?]? = nil, in directory: URL,
             libreOffice: LibreOfficeEngine?? = .none) async throws -> ConversionOutput {
    let manager = ConversionManager(libreOffice: libreOffice ?? LibreOfficeEngine.locate())
    let wrapped = inputs.enumerated().map { ConversionInput(url: $1, password: passwords?[$0] ?? nil) }
    let jobs = manager.plan(wrapped, kind: kind, options: options)
    var files: [URL] = []
    var notes: [String] = []
    for job in jobs {
        let out = try await manager.run(job, kind: kind, options: options, in: directory) { _ in }
        files += out.files
        notes += out.notes
    }
    return ConversionOutput(files: files, notes: notes)
}
