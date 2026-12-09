import Foundation
import CoreGraphics

/// Rebuilds document structure (paragraphs, headings, tables, images) from
/// positioned page content.
enum LayoutAnalyzer {
    /// Body text size: the most common font size, weighted by characters.
    static func bodyFontSize(_ pages: [PageContent]) -> CGFloat {
        var weights: [CGFloat: Int] = [:]
        for page in pages {
            for line in page.lines { weights[line.fontSize, default: 0] += line.text.count }
        }
        return weights.max { $0.value < $1.value }?.key ?? 11
    }

    // MARK: Flowing document (Word, reflowable HTML)

    static func blocks(_ pages: [PageContent], detectTables: Bool, keepPageBreaks: Bool, includeImages: Bool) -> [DocumentBlock] {
        let body = bodyFontSize(pages)
        var blocks: [DocumentBlock] = []
        for (p, page) in pages.enumerated() {
            if p > 0 && keepPageBreaks && !blocks.isEmpty { blocks.append(.pageBreak) }
            blocks += pageBlocks(page, body: body, detectTables: detectTables, includeImages: includeImages)
        }
        return blocks
    }

    private enum Item {
        case lines([TextLine])
        case table([TextLine])
        case image(PlacedImage)

        var top: CGFloat {
            switch self {
            case .lines(let l), .table(let l): return l.first?.frame.minY ?? 0
            case .image(let i): return i.frame.minY
            }
        }
    }

    static func pageBlocks(_ page: PageContent, body: CGFloat, detectTables: Bool, includeImages: Bool) -> [DocumentBlock] {
        // 1. Split lines into table runs and plain-text runs.
        var items: [Item] = []
        var pending: [TextLine] = []
        var tableRun: [TextLine] = []
        func flushTable() {
            if tableRun.count >= 2 {
                if !pending.isEmpty { items.append(.lines(pending)); pending = [] }
                items.append(.table(tableRun))
            } else {
                pending += tableRun
            }
            tableRun = []
        }
        for line in page.lines {
            if detectTables && line.segments.count >= 2 {
                tableRun.append(line)
            } else {
                flushTable()
                pending.append(line)
            }
        }
        flushTable()
        if !pending.isEmpty { items.append(.lines(pending)) }
        if includeImages { items += page.images.map { Item.image($0) } }
        items.sort { $0.top < $1.top }

        // 2. Turn each item into blocks.
        var blocks: [DocumentBlock] = []
        for item in items {
            switch item {
            case .image(let placed):
                blocks.append(.image(placed.image, size: placed.frame.size))
            case .table(let lines):
                blocks.append(table(lines))
            case .lines(let lines):
                blocks += paragraphs(lines, pageWidth: page.size.width, body: body)
            }
        }
        return blocks
    }

    static func role(for line: TextLine, body: CGFloat) -> ParagraphRole {
        let size = line.fontSize
        if size >= body * 1.7 { return .heading1 }
        if size >= body * 1.3 { return .heading2 }
        if line.isBold && size >= body * 1.1 && line.text.count < 90 { return .heading2 }
        return .body
    }

    static func alignment(for line: TextLine, pageWidth: CGFloat) -> ParagraphAlignment {
        let frame = line.frame
        guard frame.width < pageWidth * 0.75 else { return .left }
        if abs(frame.midX - pageWidth / 2) < pageWidth * 0.04 { return .center }
        if frame.minX > pageWidth * 0.5 && pageWidth - frame.maxX < pageWidth * 0.2 { return .right }
        return .left
    }

    static func paragraphs(_ lines: [TextLine], pageWidth: CGFloat, body: CGFloat) -> [DocumentBlock] {
        var blocks: [DocumentBlock] = []
        var current: [TextLine] = []

        func flush() {
            guard let first = current.first else { return }
            var runs: [StyledRun] = []
            for (i, line) in current.enumerated() {
                var lineRuns = line.runs
                if i > 0, var last = runs.last, let next = lineRuns.first {
                    // Re-join words hyphenated across lines; otherwise separate lines with a space.
                    if last.text.hasSuffix("-"), let c = next.text.first, c.isLowercase {
                        last.text.removeLast()
                        runs[runs.count - 1] = last
                    } else {
                        lineRuns[0].text = " " + lineRuns[0].text
                    }
                }
                for run in lineRuns {
                    if let last = runs.last, last.sameStyle(as: run) { runs[runs.count - 1].text += run.text } else { runs.append(run) }
                }
            }
            blocks.append(.paragraph(runs: runs, role: role(for: first, body: body),
                                     alignment: alignment(for: first, pageWidth: pageWidth)))
            current = []
        }

        for line in lines {
            if let previous = current.last {
                let gap = line.frame.minY - previous.frame.maxY
                let sameSize = abs(line.fontSize - previous.fontSize) < 1
                let sameRole = role(for: line, body: body) == role(for: previous, body: body)
                let aligned = abs(line.frame.minX - (current.count > 1 ? previous.frame.minX : current[0].frame.minX)) < max(line.fontSize * 3, 24)
                    || alignment(for: line, pageWidth: pageWidth) == .center
                let close = gap < max(previous.frame.height, line.fontSize) * 0.8
                let headingLine = role(for: line, body: body) != .body
                if !(sameSize && sameRole && aligned && close) || (headingLine && previous.text.count > 60) { flush() }
            }
            current.append(line)
        }
        flush()
        return blocks
    }

    // MARK: Tables

    /// Column bands: merged horizontal extents of the segments of multi-cell lines.
    /// Single-segment lines (titles, captions) are ignored so they can't fuse columns together.
    static func columnBands(_ lines: [TextLine]) -> [ClosedRange<CGFloat>] {
        var intervals: [ClosedRange<CGFloat>] = []
        for line in lines where line.segments.count >= 2 {
            for s in line.segments { intervals.append(s.frame.minX...max(s.frame.minX, s.frame.maxX)) }
        }
        intervals.sort { $0.lowerBound < $1.lowerBound }
        var merged: [ClosedRange<CGFloat>] = []
        for interval in intervals {
            if let last = merged.last, interval.lowerBound <= last.upperBound + 2 {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, interval.upperBound)
            } else {
                merged.append(interval)
            }
        }
        return merged
    }

    static func column(for segment: TextSegment, in bands: [ClosedRange<CGFloat>]) -> Int {
        let mid = segment.frame.midX
        if let i = bands.firstIndex(where: { $0.contains(mid) }) { return i }
        return bands.indices.min { distance(mid, bands[$0]) < distance(mid, bands[$1]) } ?? 0
    }

    private static func distance(_ x: CGFloat, _ band: ClosedRange<CGFloat>) -> CGFloat {
        x < band.lowerBound ? band.lowerBound - x : x - band.upperBound
    }

    static func cells(_ line: TextLine, bands: [ClosedRange<CGFloat>]) -> [String] {
        var row = Array(repeating: "", count: max(bands.count, 1))
        for segment in line.segments {
            let c = bands.isEmpty ? 0 : column(for: segment, in: bands)
            row[c] = row[c].isEmpty ? segment.text : row[c] + " " + segment.text
        }
        return row
    }

    static func table(_ lines: [TextLine]) -> DocumentBlock {
        let width = lines.map(\.frame.maxX).max() ?? 0
        let bands = columnBands(lines)
        let rows = lines.map { cells($0, bands: bands) }
        var widths: [CGFloat] = []
        for (i, band) in bands.enumerated() {
            let next = i + 1 < bands.count ? bands[i + 1].lowerBound : max(width, band.upperBound) + 12
            widths.append(max(36, next - band.lowerBound))
        }
        return .table(rows: rows, columnWidths: widths, headerRow: lines.first?.isBold ?? false)
    }

    // MARK: Spreadsheet

    /// One spreadsheet row per text line, with cells aligned to shared column bands.
    static func sheetRows(_ page: PageContent) -> (rows: [[XlsxWriter.Cell]], boldRows: Set<Int>) {
        let bands = columnBands(page.lines)
        var rows: [[XlsxWriter.Cell]] = []
        var bold = Set<Int>()
        var previous: TextLine?
        for line in page.lines {
            if let previous, line.frame.minY - previous.frame.maxY > max(previous.frame.height, 8) * 1.5 {
                rows.append([]) // keep visual grouping
            }
            var strings: [String]
            if line.segments.count == 1 && line.frame.width >= page.size.width * 0.4 {
                strings = [line.text]  // titles and paragraphs go in column A
            } else {
                strings = cells(line, bands: bands)
            }
            while let last = strings.last, last.isEmpty { strings.removeLast() }
            if line.isBold { bold.insert(rows.count) }
            rows.append(strings.map { $0.isEmpty ? .empty : cellValue($0) })
            previous = line
        }
        return (rows, bold)
    }

    /// Plain numbers become numeric cells; IDs with leading zeros, dates, and currency stay text.
    static func cellValue(_ text: String) -> XlsxWriter.Cell {
        let t = text.trimmingCharacters(in: .whitespaces)
        let pattern = #"^-?(\d{1,3}(,\d{3})+|\d+)(\.\d+)?$"#
        guard t.range(of: pattern, options: .regularExpression) != nil else { return .text(t) }
        let digits = t.hasPrefix("-") ? String(t.dropFirst()) : t
        if digits.count > 1 && digits.hasPrefix("0") && !digits.hasPrefix("0.") { return .text(t) }
        guard let value = Double(t.replacingOccurrences(of: ",", with: "")), digits.count <= 15 else { return .text(t) }
        return .number(value)
    }
}
