import Foundation
import PDFKit
import Testing
@testable import ConversionEngine

@Suite("Images → PDF")
struct ImagesToPDFTests {
    @Test func eachFormat() async throws {
        let f = try Fixtures()
        let cases: [(ConversionKind, URL)] = [
            (.jpgToPDF, try f.image("a.jpg", width: 400, height: 900, type: .jpeg)),
            (.pngToPDF, try f.image("b.png", width: 800, height: 600, type: .png)),
            (.heicToPDF, try f.image("c.heic", width: 300, height: 300, type: .heic)),
            (.tiffToPDF, try f.multiPageTIFF()),
        ]
        for (kind, url) in cases {
            let out = try await convert(kind, [url], in: try f.subdirectory(kind.rawValue))
            #expect(out.files.map(\.pathExtension) == ["pdf"])
        }
        let tiff = try await convert(.tiffToPDF, [try f.multiPageTIFF("t2.tiff")], in: try f.subdirectory("tiff2"))
        #expect(Fixtures.pageCount(tiff.files[0]) == 2) // every TIFF frame becomes a page
        let png = try await convert(.pngToPDF, [try f.image("p.png", width: 800, height: 600, type: .png)], in: try f.subdirectory("p"))
        #expect(PDFDocument(url: png.files[0])?.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 800, height: 600))
    }

    @Test func combineOrSeparate() async throws {
        let f = try Fixtures()
        let images = try (1...3).map { try f.image("i\($0).jpg", width: 200, height: 100, type: .jpeg) }
        let combined = try await convert(.jpgToPDF, images, in: try f.subdirectory("c"))
        #expect(combined.files.map(\.lastPathComponent) == ["Combined Images.pdf"])
        #expect(Fixtures.pageCount(combined.files[0]) == 3)

        var o = ConversionOptions()
        o.combineImages = false
        let separate = try await convert(.jpgToPDF, images, options: o, in: try f.subdirectory("s"))
        #expect(separate.files.map(\.lastPathComponent) == ["i1.pdf", "i2.pdf", "i3.pdf"])
    }

    @Test func paperSizeOrientationAndScaling() async throws {
        let f = try Fixtures()
        let tall = try f.image("t.png", width: 300, height: 900, type: .png)
        var o = ConversionOptions()
        o.pageSize = .a4
        o.orientation = .landscape
        o.margin = 36
        let out = try await convert(.pngToPDF, [tall], options: o, in: f.directory)
        let size = PDFDocument(url: out.files[0])!.page(at: 0)!.bounds(for: .mediaBox).size
        #expect(size.width.rounded() == 842 && size.height.rounded() == 595)
        #expect(ImageToPDFService.placement(CGSize(width: 100, height: 50), in: CGRect(x: 0, y: 0, width: 100, height: 100), scaling: .fill).height == 100)
        #expect(ImageToPDFService.placement(CGSize(width: 100, height: 50), in: CGRect(x: 0, y: 0, width: 400, height: 400), scaling: .original).width == 100)
    }

    @Test func rejectsNonImages() async throws {
        let f = try Fixtures()
        let bogus = try f.text("x.png", "nope")
        await #expect(throws: ConversionError.unsupportedFormat("x.png")) { try await convert(.pngToPDF, [bogus], in: f.directory) }
    }
}

@Suite("Documents → PDF")
struct DocumentsToPDFTests {
    @Test func text() async throws {
        let f = try Fixtures()
        let body = (1...400).map { "Line number \($0) of the sample document." }.joined(separator: "\n")
        var o = ConversionOptions()
        o.paperSize = .letter
        let out = try await convert(.textToPDF, [try f.text("notes.txt", body)], options: o, in: f.directory)
        let texts = Fixtures.pageTexts(out.files[0])
        #expect(texts.count > 3)
        #expect(texts.last?.contains("Line number 400") == true)
        #expect(PDFDocument(url: out.files[0])?.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 612, height: 792))
        await #expect(throws: ConversionError.self) { try await convert(.textToPDF, [try f.text("e.txt", "   \n")], in: f.directory) }
    }

    @Test func rtf() async throws {
        let f = try Fixtures()
        let rtf = try f.text("r.rtf", #"{\rtf1\ansi{\fonttbl\f0 Helvetica;}\f0\b Bold heading\b0\par Body text here.}"#)
        let out = try await convert(.rtfToPDF, [rtf], in: f.directory)
        let text = Fixtures.pageTexts(out.files[0]).joined()
        #expect(text.contains("Bold heading") && text.contains("Body text here."))
        await #expect(throws: ConversionError.self) { try await convert(.rtfToPDF, [try f.text("bad.rtf", "plain")], in: f.directory) }
    }

    @Test func wordBuiltInFallback() async throws {
        let f = try Fixtures()
        let docx = try f.docx("memo.docx", paragraphs: ["Memo to the team", "Please review the attached plan."])
        var o = ConversionOptions()
        o.preferLibreOfficeForWord = false
        let out = try await convert(.wordToPDF, [docx], options: o, in: f.directory, libreOffice: .some(nil))
        #expect(Fixtures.pageTexts(out.files[0]).joined().contains("Please review the attached plan."))
        #expect(out.notes.contains { $0.contains("LibreOffice") })
    }

    @Test func officeEngineMissing() async throws {
        let f = try Fixtures()
        let xlsx = f.url("s.xlsx")
        try XlsxWriter(sheets: [.init(name: "S", rows: [[.text("x")]])]).write(to: xlsx)
        await #expect(throws: ConversionError.engineMissing(engine: "LibreOffice", needed: "Excel to PDF")) {
            try await convert(.excelToPDF, [xlsx], in: f.directory, libreOffice: .some(nil))
        }
    }

    @Test(.enabled(if: LibreOfficeEngine.locate() != nil, "LibreOffice is not installed"))
    func wordExcelPowerPointWithLibreOffice() async throws {
        let f = try Fixtures()
        let docx = try f.docx("memo.docx", paragraphs: ["Memo to the team", "Budget approved."])
        let word = try await convert(.wordToPDF, [docx], in: try f.subdirectory("w"))
        #expect(Fixtures.pageTexts(word.files[0]).joined().contains("Budget approved."))
        #expect(word.notes.isEmpty)

        let xlsx = f.url("sales.xlsx")
        try XlsxWriter(sheets: [.init(name: "Sales", rows: [[.text("Region"), .text("Total")], [.text("North"), .number(1234.5)]],
                                      boldRows: [0])]).write(to: xlsx)
        var o = ConversionOptions()
        o.excelFitSheetToPage = true
        let excel = try await convert(.excelToPDF, [xlsx], options: o, in: try f.subdirectory("x"))
        let sheetText = Fixtures.pageTexts(excel.files[0]).joined()
        #expect(sheetText.contains("North") && sheetText.contains("1234.5"))

        let pptx = f.url("deck.pptx")
        try PptxWriter(slideSize: CGSize(width: 720, height: 405), slides: [
            .init(pageSize: CGSize(width: 720, height: 405), texts: [.init(frame: CGRect(x: 50, y: 50, width: 300, height: 40),
                                                                           runs: [StyledRun(text: "Launch Plan", fontSize: 32, bold: true)])]),
            .init(pageSize: CGSize(width: 720, height: 405), texts: [.init(frame: CGRect(x: 50, y: 50, width: 300, height: 20),
                                                                           runs: [StyledRun(text: "Timeline")])]),
        ]).write(to: pptx)
        let deck = try await convert(.powerPointToPDF, [pptx], in: try f.subdirectory("p"))
        #expect(Fixtures.pageCount(deck.files[0]) == 2)
        #expect(Fixtures.pageTexts(deck.files[0]).joined().contains("Launch Plan"))
    }

    @Test(.enabled(if: LibreOfficeEngine.locate() != nil, "LibreOffice is not installed"))
    func damagedOfficeFile() async throws {
        let f = try Fixtures()
        let bad = try f.text("broken.pptx", "this is not a presentation")
        await #expect(throws: ConversionError.self) { try await convert(.powerPointToPDF, [bad], in: f.directory) }
    }

    @Test @MainActor
    func html() async throws {
        let f = try Fixtures()
        let body = (1...150).map { "<p>Paragraph \($0) of the web page.</p>" }.joined()
        let page = try f.text("page.html", """
        <!DOCTYPE html><html><head><style>h1{color:#c00}</style></head><body><h1>Release Notes</h1>
        <img src="https://example.com/logo.png">\(body)</body></html>
        """)
        let out = try await convert(.htmlToPDF, [page], in: f.directory)
        let texts = Fixtures.pageTexts(out.files[0])
        #expect(texts.count > 1)
        #expect(texts[0].contains("Release Notes"))
        #expect(texts.joined().contains("Paragraph 150"))
        #expect(out.notes.contains { $0.contains("online") })
    }
}
