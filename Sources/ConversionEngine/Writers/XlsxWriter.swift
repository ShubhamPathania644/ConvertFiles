import Foundation

/// Writes Excel workbooks (Office Open XML, .xlsx).
struct XlsxWriter {
    enum Cell: Equatable {
        case text(String)
        case number(Double)
        case empty
    }

    struct Sheet {
        var name: String
        var rows: [[Cell]]
        /// Rows (0-based) shown in bold.
        var boldRows: Set<Int> = []
    }

    var title = ""
    var sheets: [Sheet] = []

    func write(to url: URL) throws {
        let sheets = self.sheets.isEmpty ? [Sheet(name: "Sheet1", rows: [])] : self.sheets
        let names = Self.uniqueSheetNames(sheets.map(\.name))
        var zip = ZipWriter()

        var contentTypes = """
        \(XML.header)
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">\
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>\
        <Default Extension="xml" ContentType="application/xml"/>\
        <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>\
        <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>\
        <Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>
        """
        var workbookSheets = ""
        var workbookRels = """
        \(XML.header)
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        """
        for (i, sheet) in sheets.enumerated() {
            let n = i + 1
            contentTypes += #"<Override PartName="/xl/worksheets/sheet\#(n).xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>"#
            workbookSheets += #"<sheet name="\#(XML.escape(names[i]))" sheetId="\#(n)" r:id="rId\#(n)"/>"#
            workbookRels += #"<Relationship Id="rId\#(n)" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet\#(n).xml"/>"#
            zip.add("xl/worksheets/sheet\(n).xml", sheetXML(sheet))
        }
        contentTypes += "</Types>"
        workbookRels += #"<Relationship Id="rIdStyles" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>"#

        zip.add("[Content_Types].xml", contentTypes)
        zip.add("_rels/.rels", """
        \(XML.header)
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>\
        <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>\
        </Relationships>
        """)
        zip.add("docProps/core.xml", OfficeParts.coreProperties(title: title))
        zip.add("xl/workbook.xml", """
        \(XML.header)
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" \
        xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">\
        <sheets>\(workbookSheets)</sheets></workbook>
        """)
        zip.add("xl/_rels/workbook.xml.rels", workbookRels)
        zip.add("xl/styles.xml", Self.styles)
        try zip.write(to: url)
    }

    private func sheetXML(_ sheet: Sheet) -> String {
        let columnCount = sheet.rows.map(\.count).max() ?? 0
        var cols = ""
        if columnCount > 0 {
            cols = "<cols>"
            for c in 0..<columnCount {
                let longest = sheet.rows.map { row -> Int in
                    guard c < row.count else { return 0 }
                    switch row[c] {
                    case .text(let s): return s.count
                    case .number(let n): return String(n).count
                    case .empty: return 0
                    }
                }.max() ?? 0
                let width = min(60, max(8, Double(longest) * 1.1 + 2))
                cols += #"<col min="\#(c + 1)" max="\#(c + 1)" width="\#(String(format: "%.1f", width))" customWidth="1"/>"#
            }
            cols += "</cols>"
        }
        var data = ""
        for (r, row) in sheet.rows.enumerated() {
            let rowNumber = r + 1
            let style = sheet.boldRows.contains(r) ? #" s="1""# : ""
            data += #"<row r="\#(rowNumber)">"#
            for (c, cell) in row.enumerated() {
                let ref = Self.columnName(c) + String(rowNumber)
                switch cell {
                case .empty: continue
                case .number(let n):
                    data += #"<c r="\#(ref)"\#(style)><v>\#(Self.formatNumber(n))</v></c>"#
                case .text(let s):
                    data += #"<c r="\#(ref)" t="inlineStr"\#(style)><is><t xml:space="preserve">\#(XML.escape(s))</t></is></c>"#
                }
            }
            data += "</row>"
        }
        return """
        \(XML.header)
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" \
        xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">\
        \(cols)<sheetData>\(data)</sheetData></worksheet>
        """
    }

    static func columnName(_ index: Int) -> String {
        var n = index + 1
        var name = ""
        while n > 0 {
            let r = (n - 1) % 26
            name = String(UnicodeScalar(65 + r)!) + name
            n = (n - 1) / 26
        }
        return name
    }

    static func formatNumber(_ n: Double) -> String {
        n == n.rounded() && abs(n) < 1e15 ? String(Int64(n)) : String(n)
    }

    /// Excel sheet names: ≤31 chars, no []:*?/\, unique (case-insensitive).
    static func uniqueSheetNames(_ names: [String]) -> [String] {
        var used = Set<String>()
        return names.map { raw in
            var base = raw.components(separatedBy: CharacterSet(charactersIn: "[]:*?/\\")).joined(separator: " ")
                .trimmingCharacters(in: .whitespaces)
            if base.isEmpty { base = "Sheet" }
            base = String(base.prefix(31))
            var name = base
            var n = 2
            while used.contains(name.lowercased()) {
                let suffix = " (\(n))"
                name = String(base.prefix(31 - suffix.count)) + suffix
                n += 1
            }
            used.insert(name.lowercased())
            return name
        }
    }

    static let styles = """
    \(XML.header)
    <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">\
    <fonts count="2"><font><sz val="11"/><name val="Calibri"/><family val="2"/></font>\
    <font><b/><sz val="11"/><name val="Calibri"/><family val="2"/></font></fonts>\
    <fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>\
    <borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>\
    <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>\
    <cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>\
    <xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs>\
    <cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>\
    </styleSheet>
    """
}
