import Foundation
import PDFKit
import ImageIO
import Testing
@testable import ConversionEngine

@Suite("Formats and plumbing")
struct PlumbingTests {
    @Test func catalogue() {
        #expect(ConversionKind.kinds(.fromPDF).map(\.target) == [.jpg, .png, .tiff, .word, .excel, .powerPoint, .html, .text])
        #expect(ConversionKind.kinds(.toPDF).map(\.source) == [.jpg, .png, .heic, .tiff, .word, .excel, .powerPoint, .html, .text, .rtf])
        #expect(DocumentFormat.detect(URL(fileURLWithPath: "/a/B.JPEG")) == .jpg)
        #expect(DocumentFormat.detect(URL(fileURLWithPath: "/a/b.xlsx")) == .excel)
        #expect(DocumentFormat.detect(URL(fileURLWithPath: "/a/b.zip")) == nil)
        #expect(ConversionKind.kinds(accepting: URL(fileURLWithPath: "/a/b.pdf")).count == 8)
        #expect(ConversionKind.kinds(accepting: URL(fileURLWithPath: "/a/b.docx")) == [.wordToPDF])
    }

    @Test func pageRanges() throws {
        #expect(try PageRangeParser.parse("1-3, 5; 8-", pageCount: 10) == [1...3, 5...5, 8...10])
        #expect(throws: ConversionError.pageOutOfRange(page: 9, pageCount: 5)) { try PageRangeParser.parse("2-9", pageCount: 5) }
        #expect(throws: ConversionError.self) { try PageRangeParser.parse("abc", pageCount: 5) }
    }

    @Test func validationAndEngineChecks() throws {
        let f = try Fixtures()
        let manager = ConversionManager(libreOffice: nil)
        #expect(manager.validationProblem(try f.pdf("a.pdf", pages: 1), for: .pdfToWord) == nil)
        #expect(manager.validationProblem(f.url("a.pdf"), for: .wordToPDF)?.contains("isn't a Word file") == true)
        #expect(manager.validationProblem(try f.text("empty.txt", ""), for: .textToPDF)?.contains("empty") == true)
        #expect(manager.validationProblem(f.url("missing.pdf"), for: .pdfToText)?.contains("could not be found") == true)
        #expect(manager.engineProblem(for: .excelToPDF) == .engineMissing(engine: "LibreOffice", needed: "Excel to PDF"))
        #expect(manager.engineProblem(for: .wordToPDF) == nil)
    }

    @Test func textLayerAndMixedImages() throws {
        let f = try Fixtures()
        #expect(PDFLoader.textLayer(of: try f.pdf("t.pdf", pages: 3)) == .text)
        #expect(PDFLoader.textLayer(of: try f.scannedPDF(text: "Invoice 42")) == .scanned)
        #expect(PDFLoader.textLayer(of: try f.text("bad.pdf", "nope")) == nil)
        let manager = ConversionManager(libreOffice: nil)
        let png = try f.image("a.png", width: 10, height: 10, type: .png)
        #expect(manager.validationProblem(png, for: .jpgToPDF) == nil)
        #expect(manager.validationProblem(try f.text("n.txt", "x"), for: .jpgToPDF) != nil)
    }

    @Test func zipWriterProducesValidArchives() throws {
        let f = try Fixtures()
        var zip = ZipWriter()
        zip.add("a.txt", String(repeating: "hello ", count: 1000))
        zip.add("dir/b.bin", Data((0..<5000).map { UInt8(truncatingIfNeeded: $0 &* 7919) }))
        zip.add("empty.txt", Data())
        let url = f.url("t.zip")
        try zip.write(to: url)
        #expect(OfficeValidation.zipIsValid(url))
        #expect(OfficeValidation.entries(url) == ["a.txt", "dir/b.bin", "empty.txt"])
        #expect(String(decoding: OfficeValidation.entry(url, "a.txt"), as: UTF8.self) == String(repeating: "hello ", count: 1000))
        #expect(XML.escape("a<b & \"c\"\u{1}") == "a&lt;b &amp; &quot;c&quot;")
    }

    @Test func exportNeverOverwrites() throws {
        let f = try Fixtures()
        let dest = try f.subdirectory("dest")
        try Data("old".utf8).write(to: dest.appendingPathComponent("a.pdf"))
        let one = try f.text("a.pdf", "new")
        let delivered = try ConversionExportService.deliver([one], to: dest, folderName: "x")
        #expect(delivered.map(\.lastPathComponent) == ["a (2).pdf"])
        let many = try [f.text("p1.jpg", "1"), f.text("p2.jpg", "2")]
        let folder = try ConversionExportService.deliver(many, to: dest, folderName: "Report JPG")
        #expect(folder.map { $0.deletingLastPathComponent().lastPathComponent } == ["Report JPG", "Report JPG"])
        #expect(try String(contentsOf: dest.appendingPathComponent("a.pdf"), encoding: .utf8) == "old")
    }
}

@Suite("PDF → images")
struct PDFToImageTests {
    func pixels(_ url: URL) -> (Int, Int) {
        let p = CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithURL(url as CFURL, nil)!, 0, nil) as! [CFString: Any]
        return (p[kCGImagePropertyPixelWidth] as! Int, p[kCGImagePropertyPixelHeight] as! Int)
    }

    @Test(arguments: [ConversionKind.pdfToJPG, .pdfToPNG, .pdfToTIFF])
    func everyPageIncludingRotated(kind: ConversionKind) async throws {
        let f = try Fixtures()
        let base = try f.pdf("doc.pdf", pages: 3, size: CGSize(width: 200, height: 100))
        let src = try f.rotated("rot.pdf", from: base, pages: [1], degrees: 90)
        var o = ConversionOptions()
        o.dpi = 144
        let out = try await convert(kind, [src], options: o, in: try f.subdirectory("o"))
        let ext = kind.target.outputExtension
        #expect(out.files.map(\.lastPathComponent) == (1...3).map { "rot-page-\($0).\(ext)" })
        #expect(pixels(out.files[0]) == (400, 200))
        #expect(pixels(out.files[1]) == (200, 400))
    }

    @Test func pageRangeSinglePageAndPassword() async throws {
        let f = try Fixtures()
        var o = ConversionOptions()
        o.pageRange = "2"
        o.dpi = 72
        let out = try await convert(.pdfToPNG, [try f.pdf("doc.pdf", pages: 12)], options: o, in: try f.subdirectory("a"))
        #expect(out.files.map(\.lastPathComponent) == ["doc-page-02.png"])
        let single = try await convert(.pdfToJPG, [try f.pdf("one.pdf", pages: 1)], in: try f.subdirectory("b"))
        #expect(single.files.map(\.lastPathComponent) == ["one.jpg"])

        let locked = try f.locked("l.pdf", from: try f.pdf("s.pdf", pages: 2), password: "hunter2")
        await #expect(throws: ConversionError.passwordRequired("l.pdf")) {
            try await convert(.pdfToJPG, [locked], in: try f.subdirectory("c"))
        }
        let ok = try await convert(.pdfToJPG, [locked], passwords: ["hunter2"], in: try f.subdirectory("d"))
        #expect(ok.files.count == 2)
    }

    @Test func cancellation() async throws {
        let f = try Fixtures()
        let src = try f.pdf("doc.pdf", pages: 40)
        let dir = try f.subdirectory("o")
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await convert(.pdfToPNG, [src], in: dir)
        }
        await #expect(throws: ConversionError.cancelled) { try await task.value }
    }
}

@Suite("PDF → documents")
struct PDFToDocumentTests {
    @Test func textWithTabsForColumns() async throws {
        let f = try Fixtures()
        let out = try await convert(.pdfToText, [try f.reportPDF()], in: f.directory)
        let text = try String(contentsOf: out.files[0], encoding: .utf8)
        #expect(text.contains("Quarterly Report 1"))
        #expect(text.contains("Apple\t3\t1.25"))
    }

    @Test func scannedPDFUsesOCR() async throws {
        let f = try Fixtures()
        let scan = try f.scannedPDF(text: "Invoice Number 48213")
        let out = try await convert(.pdfToText, [scan], in: f.directory)
        #expect(try String(contentsOf: out.files[0], encoding: .utf8).contains("Invoice Number 48213"))
        #expect(out.notes.contains { $0.contains("OCR") })

        var off = ConversionOptions()
        off.ocr = .off
        await #expect(throws: ConversionError.self) { try await convert(.pdfToText, [scan], options: off, in: f.directory) }
        // With OCR off the page image is still converted, and the user is told why there's no text.
        let imageOnly = try await convert(.pdfToWord, [scan], options: off, in: f.directory)
        #expect(imageOnly.notes.contains { $0.contains("Turn on OCR") })
    }

    @Test func word() async throws {
        let f = try Fixtures()
        let out = try await convert(.pdfToWord, [try f.reportPDF(pages: 2)], in: f.directory)
        let docx = out.files[0]
        #expect(docx.pathExtension == "docx")
        #expect(OfficeValidation.zipIsValid(docx))
        #expect(OfficeValidation.xmlPartsAreWellFormed(docx))
        let entries = OfficeValidation.entries(docx)
        #expect(entries.contains("word/media/image1.jpeg")) // the photo, passed through as JPEG
        let xml = String(decoding: OfficeValidation.entry(docx, "word/document.xml"), as: UTF8.self)
        #expect(xml.contains(#"<w:pStyle w:val="Heading1"/>"#))
        #expect(xml.contains("<w:tbl>"))
        #expect(xml.contains(#"<w:br w:type="page"/>"#))
        // The two body lines are rebuilt into one paragraph.
        #expect(xml.contains("this quarter.</w:t></w:r><w:r>") || xml.contains("this quarter. Margins"))

        // macOS's own Word reader can open it…
        let read = try NSAttributedString(url: docx, options: [.documentType: NSAttributedString.DocumentType.officeOpenXML],
                                          documentAttributes: nil).string
        #expect(read.contains("Quarterly Report 1") && read.contains("Banana") && read.contains("1,200"))
        // …and so can LibreOffice.
        if let rendered = try await OfficeValidation.renderWithLibreOffice(docx) {
            #expect(rendered.contains("Quarterly Report 2"))
            #expect(rendered.contains("Cherry"))
        }
    }

    @Test func excel() async throws {
        let f = try Fixtures()
        let out = try await convert(.pdfToExcel, [try f.reportPDF(pages: 2)], in: f.directory)
        let xlsx = out.files[0]
        #expect(OfficeValidation.zipIsValid(xlsx))
        #expect(OfficeValidation.xmlPartsAreWellFormed(xlsx))
        #expect(OfficeValidation.entries(xlsx).filter { $0.hasPrefix("xl/worksheets/") }.count == 2)
        let sheet = String(decoding: OfficeValidation.entry(xlsx, "xl/worksheets/sheet1.xml"), as: UTF8.self)
        #expect(sheet.contains("<t xml:space=\"preserve\">Apple</t>"))
        #expect(sheet.contains("<v>1.25</v>"))   // numbers are numeric cells
        #expect(sheet.contains("<v>1200</v>"))   // thousands separators parsed
        let workbook = String(decoding: OfficeValidation.entry(xlsx, "xl/workbook.xml"), as: UTF8.self)
        #expect(workbook.contains(#"name="Page 1""#) && workbook.contains(#"name="Page 2""#))
        if let rendered = try await OfficeValidation.renderWithLibreOffice(xlsx) {
            #expect(rendered.contains("Banana"))
        }

        var single = ConversionOptions()
        single.sheetLayout = .singleSheet
        let one = try await convert(.pdfToExcel, [try f.reportPDF("r2.pdf", pages: 2)], options: single, in: try f.subdirectory("s"))
        #expect(OfficeValidation.entries(one.files[0]).filter { $0.hasPrefix("xl/worksheets/") }.count == 1)
    }

    @Test func powerPoint() async throws {
        let f = try Fixtures()
        let out = try await convert(.pdfToPowerPoint, [try f.reportPDF(pages: 3)], in: f.directory)
        let pptx = out.files[0]
        #expect(OfficeValidation.zipIsValid(pptx))
        #expect(OfficeValidation.xmlPartsAreWellFormed(pptx))
        let entries = OfficeValidation.entries(pptx)
        #expect(entries.filter { $0.hasPrefix("ppt/slides/slide") && $0.hasSuffix(".xml") }.count == 3)
        #expect(entries.contains { $0.hasPrefix("ppt/media/") })
        let presentation = String(decoding: OfficeValidation.entry(pptx, "ppt/presentation.xml"), as: UTF8.self)
        #expect(presentation.contains(#"<p:sldSz cx="7772400" cy="10058400"/>"#)) // 8.5 × 11 in
        if let rendered = try await OfficeValidation.renderWithLibreOffice(pptx) {
            #expect(rendered.contains("Quarterly Report 3"))
            #expect(rendered.contains("Banana"))
        }
    }

    @Test(arguments: HTMLLayout.allCases)
    func html(layout: HTMLLayout) async throws {
        let f = try Fixtures()
        var o = ConversionOptions()
        o.htmlLayout = layout
        let out = try await convert(.pdfToHTML, [try f.reportPDF(pages: 2)], options: o, in: f.directory)
        let html = try String(contentsOf: out.files[0], encoding: .utf8)
        #expect(html.hasPrefix("<!DOCTYPE html>"))
        #expect(html.contains("Quarterly Report 2") && html.contains("Banana"))
        #expect(html.contains("data:image/jpeg;base64,"))
        #expect((try? XMLDocument(xmlString: html, options: .documentTidyHTML)) != nil)
        if layout == .exact {
            #expect(html.components(separatedBy: #"<section class="page""#).count == 3)
        } else {
            #expect(html.contains("<h1>") && html.contains("<table>"))
        }
    }

    @Test func largeDocument() async throws {
        let f = try Fixtures()
        let src = try f.reportPDF("big.pdf", pages: 150)
        let start = Date()
        let out = try await convert(.pdfToWord, [src], in: f.directory)
        #expect(OfficeValidation.zipIsValid(out.files[0]))
        #expect(Date().timeIntervalSince(start) < 60)
    }
}
