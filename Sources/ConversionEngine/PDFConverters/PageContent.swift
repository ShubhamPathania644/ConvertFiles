import Foundation
import PDFKit
import AppKit

/// A horizontal piece of a text line separated from its neighbours by a wide
/// gap (a table cell, or a column). Frames are in points, top-left origin.
public struct TextSegment: Sendable, Equatable {
    public var text: String
    public var frame: CGRect
}

/// One visual line of text on a page.
public struct TextLine: Sendable, Equatable {
    public var runs: [StyledRun]
    public var frame: CGRect
    public var segments: [TextSegment]

    public var text: String { runs.map(\.text).joined() }

    /// Size of the largest run, weighted toward the bulk of the text.
    public var fontSize: CGFloat {
        var weights: [CGFloat: Int] = [:]
        for run in runs { weights[(run.fontSize * 2).rounded() / 2, default: 0] += run.text.count }
        return weights.max { $0.value < $1.value }?.key ?? 11
    }

    public var isBold: Bool {
        let total = runs.reduce(0) { $0 + $1.text.count }
        let bold = runs.filter(\.bold).reduce(0) { $0 + $1.text.count }
        return total > 0 && Double(bold) / Double(total) > 0.6
    }
}

public struct PlacedImage: Sendable, Equatable {
    public var frame: CGRect
    public var image: EmbeddedImage
}

/// Everything extracted from one PDF page, in display coordinates.
public struct PageContent: Sendable {
    public var index: Int
    public var size: CGSize
    public var lines: [TextLine]
    public var images: [PlacedImage]
    /// Text came from OCR because the page had no text layer.
    public var usedOCR: Bool

    public var hasContent: Bool { !lines.isEmpty || !images.isEmpty }
}

/// Converts PDF page space into display space (top-left origin, rotation applied).
struct PageGeometry {
    let crop: CGRect
    let rotation: Int
    let displaySize: CGSize

    init(_ page: PDFPage) {
        crop = page.bounds(for: .cropBox)
        rotation = ((page.rotation % 360) + 360) % 360
        displaySize = rotation % 180 == 90 ? CGSize(width: crop.height, height: crop.width) : crop.size
    }

    func point(_ p: CGPoint) -> CGPoint {
        let x = p.x - crop.minX, y = p.y - crop.minY
        let w = crop.width, h = crop.height
        switch rotation {
        case 90: return CGPoint(x: y, y: x)
        case 180: return CGPoint(x: w - x, y: y)
        case 270: return CGPoint(x: h - y, y: w - x)
        default: return CGPoint(x: x, y: h - y)
        }
    }

    func rect(_ r: CGRect) -> CGRect {
        let a = point(CGPoint(x: r.minX, y: r.minY))
        let b = point(CGPoint(x: r.maxX, y: r.maxY))
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}

/// Extracts text lines (with fonts and cells) and positioned images from PDF pages.
public enum PDFContentAnalyzer {
    /// Loads `input` and analyses the pages selected in `options` (all pages by default).
    static func analyze(
        _ input: ConversionInput,
        options: ConversionOptions,
        includeImages: Bool,
        progress: ProgressHandler
    ) throws -> [PageContent] {
        let document = try PDFLoader.open(input.url, password: input.password)
        let indexes = try PageSelection.indexes(options.pageRange, pageCount: document.pageCount)
        var pages: [PageContent] = []
        for (position, index) in indexes.enumerated() {
            try Work.checkCancellation()
            guard let page = document.page(at: index) else { throw ConversionError.renderFailed(page: index + 1) }
            let content = try autoreleasepool {
                try analyze(page, index: index, ocr: options.ocr, includeImages: includeImages)
            }
            pages.append(content)
            progress(Double(position + 1) / Double(indexes.count))
        }
        return pages
    }

    static func analyze(_ page: PDFPage, index: Int, ocr: OCRMode, includeImages: Bool) throws -> PageContent {
        let geometry = PageGeometry(page)
        var lines = textLines(page, geometry: geometry)
        var usedOCR = false
        let textLength = lines.reduce(0) { $0 + $1.text.count }
        if textLength < PDFTextLayer.minimumCharacters && ocr == .automatic {
            lines = try OCRService.recognizeLines(on: page, geometry: geometry, pageNumber: index + 1)
            usedOCR = !lines.isEmpty
        }
        var images: [PlacedImage] = []
        // A scanned page is one big image; its text now comes from OCR, so don't repeat it as a picture.
        if includeImages && !usedOCR {
            images = PDFImageExtractor.images(on: page, geometry: geometry)
        }
        lines.sort { abs($0.frame.minY - $1.frame.minY) < 2 ? $0.frame.minX < $1.frame.minX : $0.frame.minY < $1.frame.minY }
        return PageContent(index: index, size: geometry.displaySize, lines: lines, images: images, usedOCR: usedOCR)
    }

    // MARK: Text

    static func textLines(_ page: PDFPage, geometry: PageGeometry) -> [TextLine] {
        guard let pageString = page.string as NSString?, pageString.length > 0,
              let selection = page.selection(for: page.bounds(for: .mediaBox)) else { return [] }
        var lines: [TextLine] = []
        for lineSelection in selection.selectionsByLine() {
            guard let attributed = lineSelection.attributedString,
                  !attributed.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let runs = styledRuns(attributed)
            guard !runs.isEmpty else { continue }
            let frame = geometry.rect(lineSelection.bounds(for: page))
            let size = runs.map(\.fontSize).max() ?? 11
            var ranges: [NSRange] = []
            for i in 0..<lineSelection.numberOfTextRanges(on: page) { ranges.append(lineSelection.range(at: i, on: page)) }
            var segments = self.segments(page: page, pageString: pageString, ranges: ranges,
                                         geometry: geometry, gap: max(size * 1.5, 10))
            if segments.isEmpty { segments = [TextSegment(text: runs.map(\.text).joined(), frame: frame)] }
            lines.append(TextLine(runs: runs, frame: frame, segments: segments))
        }
        return lines
    }

    /// Splits a line into segments wherever the gap between glyphs exceeds `gap` points.
    ///
    /// PDFKit turns wide gaps into a single space, so only the glyphs on either
    /// side of each space are measured. (`PDFPage.characterBounds(at:)` uses a
    /// different index space from `page.string`, so one-character selections are used.)
    static func segments(page: PDFPage, pageString: NSString, ranges: [NSRange], geometry: PageGeometry, gap: CGFloat) -> [TextSegment] {
        func isSpace(_ i: Int) -> Bool {
            let ch = pageString.character(at: i)
            return ch == 0x20 || ch == 0x09 || ch == 0x0A || ch == 0x0D || ch == 0xA0
        }
        func bounds(_ range: NSRange) -> CGRect? {
            guard let sel = page.selection(for: range) else { return nil }
            let b = sel.bounds(for: page)
            return b.isEmpty ? nil : geometry.rect(b)
        }
        var result: [TextSegment] = []
        for range in ranges {
            let end = min(NSMaxRange(range), pageString.length)
            var segmentStart = range.location
            var i = range.location
            while i < end {
                guard isSpace(i) else { i += 1; continue }
                var j = i
                while j < end && isSpace(j) { j += 1 }
                if i > segmentStart && j < end,
                   let left = bounds(NSRange(location: i - 1, length: 1)),
                   let right = bounds(NSRange(location: j, length: 1)),
                   right.minX - left.maxX > gap {
                    appendSegment(NSRange(location: segmentStart, length: i - segmentStart))
                    segmentStart = j
                }
                i = j
            }
            if segmentStart < end { appendSegment(NSRange(location: segmentStart, length: end - segmentStart)) }
        }
        return result

        func appendSegment(_ r: NSRange) {
            let text = pageString.substring(with: r).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, let frame = bounds(r) else { return }
            result.append(TextSegment(text: text, frame: frame))
        }
    }

    static func styledRuns(_ attributed: NSAttributedString) -> [StyledRun] {
        var runs: [StyledRun] = []
        let full = NSRange(location: 0, length: attributed.length)
        attributed.enumerateAttributes(in: full) { attributes, range, _ in
            let text = (attributed.string as NSString).substring(with: range)
                .replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
            guard !text.isEmpty else { return }
            let font = attributes[.font] as? NSFont
            let color = (attributes[.foregroundColor] as? NSColor)?.usingColorSpace(.sRGB)
            let run = StyledRun(
                text: text,
                fontFamily: FontNames.family(of: font),
                fontSize: font.map { max(1, $0.pointSize) } ?? 11,
                bold: FontNames.isBold(font),
                italic: FontNames.isItalic(font),
                colorHex: color.map(Self.hex) ?? "000000"
            )
            if let last = runs.last, last.sameStyle(as: run) {
                runs[runs.count - 1].text += text
            } else {
                runs.append(run)
            }
        }
        // Trim surrounding whitespace.
        while let first = runs.first, first.text.trimmingCharacters(in: .whitespaces).isEmpty { runs.removeFirst() }
        while let last = runs.last, last.text.trimmingCharacters(in: .whitespaces).isEmpty { runs.removeLast() }
        if !runs.isEmpty {
            runs[0].text = String(runs[0].text.drop { $0 == " " })
            let lastIndex = runs.count - 1
            while runs[lastIndex].text.hasSuffix(" ") { runs[lastIndex].text.removeLast() }
        }
        return runs
    }

    static func hex(_ color: NSColor) -> String {
        let r = Int((color.redComponent * 255).rounded()), g = Int((color.greenComponent * 255).rounded())
        let b = Int((color.blueComponent * 255).rounded())
        return String(format: "%02X%02X%02X", max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
    }
}

enum FontNames {
    /// "ABCDEF+Calibri-Bold" → "Calibri"
    static func family(of font: NSFont?) -> String {
        guard let font else { return "Helvetica" }
        if let family = font.familyName, !family.isEmpty, !family.hasPrefix(".") { return stripSubset(family) }
        var name = stripSubset(font.fontName)
        if let dash = name.firstIndex(of: "-") { name = String(name[..<dash]) }
        for suffix in ["PSMT", "MT", "PS"] where name.hasSuffix(suffix) { name.removeLast(suffix.count) }
        return name.isEmpty ? "Helvetica" : name
    }

    static func stripSubset(_ name: String) -> String {
        let parts = name.split(separator: "+", maxSplits: 1)
        if parts.count == 2, parts[0].count == 6, parts[0].allSatisfy({ $0.isUppercase }) { return String(parts[1]) }
        return name
    }

    static func isBold(_ font: NSFont?) -> Bool {
        guard let font else { return false }
        if font.fontDescriptor.symbolicTraits.contains(.bold) { return true }
        let name = font.fontName.lowercased()
        return ["bold", "black", "heavy", "semibold", "demi"].contains { name.contains($0) }
    }

    static func isItalic(_ font: NSFont?) -> Bool {
        guard let font else { return false }
        if font.fontDescriptor.symbolicTraits.contains(.italic) { return true }
        let name = font.fontName.lowercased()
        return name.contains("italic") || name.contains("oblique")
    }
}

/// Resolves an optional page-range string into 0-based page indexes.
enum PageSelection {
    static func indexes(_ range: String?, pageCount: Int) throws -> [Int] {
        guard let range, !range.trimmingCharacters(in: .whitespaces).isEmpty else { return Array(0..<pageCount) }
        return try PageRangeParser.indexes(range, pageCount: pageCount)
    }
}
