import Foundation

/// Parses human page-range text such as "1-3, 5, 8-" into 1-based closed ranges.
public enum PageRangeParser {
    /// - Parameters:
    ///   - text: Comma- or semicolon-separated pages and ranges. A trailing "-" means "to the end".
    ///   - pageCount: Number of pages in the document, used for validation and open ranges.
    /// - Returns: Ranges in the order typed. Each range is 1-based and within `1...pageCount`.
    public static func parse(_ text: String, pageCount: Int) throws -> [ClosedRange<Int>] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ConversionError.invalidPageRange(text) }

        var result: [ClosedRange<Int>] = []
        let parts = trimmed.split(whereSeparator: { $0 == "," || $0 == ";" })
        for rawPart in parts {
            let part = rawPart.replacingOccurrences(of: " ", with: "")
                .replacingOccurrences(of: "–", with: "-")
            guard !part.isEmpty else { continue }
            let bounds = part.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
            let lower: Int
            let upper: Int
            switch bounds.count {
            case 1:
                guard let page = Int(bounds[0]) else { throw ConversionError.invalidPageRange(String(rawPart)) }
                lower = page; upper = page
            case 2:
                guard let start = bounds[0].isEmpty ? 1 : Int(bounds[0]),
                      let end = bounds[1].isEmpty ? pageCount : Int(bounds[1]) else {
                    throw ConversionError.invalidPageRange(String(rawPart))
                }
                lower = start; upper = end
            default:
                throw ConversionError.invalidPageRange(String(rawPart))
            }
            guard lower >= 1, lower <= upper else { throw ConversionError.invalidPageRange(String(rawPart)) }
            guard upper <= pageCount else { throw ConversionError.pageOutOfRange(page: upper, pageCount: pageCount) }
            result.append(lower...upper)
        }
        guard !result.isEmpty else { throw ConversionError.invalidPageRange(text) }
        return result
    }

    /// Flattens ranges into a sorted, de-duplicated list of 0-based page indexes.
    public static func indexes(_ text: String, pageCount: Int) throws -> [Int] {
        let ranges = try parse(text, pageCount: pageCount)
        return Array(Set(ranges.flatMap { $0 })).sorted().map { $0 - 1 }
    }
}
