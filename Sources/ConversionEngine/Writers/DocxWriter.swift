import Foundation
import CoreGraphics

/// Writes Word documents (Office Open XML, .docx) with real paragraphs,
/// headings, tables, and images — editable in Word, Pages, and LibreOffice.
struct DocxWriter {
    var pageSize: CGSize = CGSize(width: 612, height: 792)
    var margin: CGFloat = 72
    var title: String = ""
    var blocks: [DocumentBlock] = []

    private static let emuPerPoint: CGFloat = 12_700

    func write(to url: URL) throws {
        var zip = ZipWriter()
        var media: [(name: String, image: EmbeddedImage)] = []
        var body = ""
        var drawingID = 1

        let contentWidth = max(144, pageSize.width - 2 * margin)
        let contentHeight = max(144, pageSize.height - 2 * margin)

        for block in blocks {
            switch block {
            case .paragraph(let runs, let role, let alignment):
                body += paragraphXML(runs: runs, role: role, alignment: alignment)
            case .pageBreak:
                body += #"<w:p><w:r><w:br w:type="page"/></w:r></w:p>"#
            case .table(let rows, let widths, let headerRow):
                body += tableXML(rows: rows, widths: widths, headerRow: headerRow, maxWidth: contentWidth)
            case .image(let image, let size):
                let name = "image\(media.count + 1).\(image.fileExtension)"
                media.append((name, image))
                let scale = min(1, contentWidth / max(size.width, 1), contentHeight / max(size.height, 1))
                let cx = Int(size.width * scale * Self.emuPerPoint)
                let cy = Int(size.height * scale * Self.emuPerPoint)
                body += imageXML(relID: "rIdImg\(media.count)", id: drawingID, name: name, cx: cx, cy: cy)
                drawingID += 1
            }
        }

        let twips = { (pt: CGFloat) in Int((pt * 20).rounded()) }
        let document = """
        \(XML.header)
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" \
        xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" \
        xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" \
        xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" \
        xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><w:body>\(body)\
        <w:sectPr><w:pgSz w:w="\(twips(pageSize.width))" w:h="\(twips(pageSize.height))"/>\
        <w:pgMar w:top="\(twips(margin))" w:right="\(twips(margin))" w:bottom="\(twips(margin))" w:left="\(twips(margin))" \
        w:header="720" w:footer="720" w:gutter="0"/></w:sectPr></w:body></w:document>
        """

        var rels = """
        \(XML.header)
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        <Relationship Id="rIdStyles" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
        """
        for (index, item) in media.enumerated() {
            rels += #"<Relationship Id="rIdImg\#(index + 1)" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/\#(item.name)"/>"#
        }
        rels += "</Relationships>"

        zip.add("[Content_Types].xml", """
        \(XML.header)
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">\
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>\
        <Default Extension="xml" ContentType="application/xml"/>\
        <Default Extension="png" ContentType="image/png"/>\
        <Default Extension="jpeg" ContentType="image/jpeg"/>\
        <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>\
        <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>\
        <Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>\
        </Types>
        """)
        zip.add("_rels/.rels", """
        \(XML.header)
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>\
        <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>\
        </Relationships>
        """)
        zip.add("docProps/core.xml", OfficeParts.coreProperties(title: title))
        zip.add("word/document.xml", document)
        zip.add("word/styles.xml", Self.styles(bodyFont: dominantFont))
        zip.add("word/_rels/document.xml.rels", rels)
        for item in media { zip.add("word/media/\(item.name)", item.image.data) }
        try zip.write(to: url)
    }

    private var dominantFont: String {
        var counts: [String: Int] = [:]
        for case .paragraph(let runs, _, _) in blocks {
            for run in runs { counts[run.fontFamily, default: 0] += run.text.count }
        }
        return counts.max { $0.value < $1.value }?.key ?? "Helvetica"
    }

    private func paragraphXML(runs: [StyledRun], role: ParagraphRole, alignment: ParagraphAlignment) -> String {
        var pPr = ""
        switch role {
        case .heading1: pPr += #"<w:pStyle w:val="Heading1"/>"#
        case .heading2: pPr += #"<w:pStyle w:val="Heading2"/>"#
        case .body: break
        }
        switch alignment {
        case .center: pPr += #"<w:jc w:val="center"/>"#
        case .right: pPr += #"<w:jc w:val="right"/>"#
        case .left: break
        }
        var xml = "<w:p>" + (pPr.isEmpty ? "" : "<w:pPr>\(pPr)</w:pPr>")
        for run in runs { xml += runXML(run) }
        return xml + "</w:p>"
    }

    private func runXML(_ run: StyledRun, forceBold: Bool = false) -> String {
        let font = XML.escape(run.fontFamily)
        var rPr = #"<w:rFonts w:ascii="\#(font)" w:hAnsi="\#(font)" w:cs="\#(font)"/>"#
        if run.bold || forceBold { rPr += "<w:b/>" }
        if run.italic { rPr += "<w:i/>" }
        if run.colorHex != "000000" { rPr += #"<w:color w:val="\#(run.colorHex)"/>"# }
        let halfPoints = max(2, Int((run.fontSize * 2).rounded()))
        rPr += #"<w:sz w:val="\#(halfPoints)"/><w:szCs w:val="\#(halfPoints)"/>"#
        return #"<w:r><w:rPr>\#(rPr)</w:rPr><w:t xml:space="preserve">\#(XML.escape(run.text))</w:t></w:r>"#
    }

    private func tableXML(rows: [[String]], widths: [CGFloat], headerRow: Bool, maxWidth: CGFloat) -> String {
        let columns = max(widths.count, rows.map(\.count).max() ?? 0)
        guard columns > 0 else { return "" }
        var w = widths.count == columns ? widths : Array(repeating: maxWidth / CGFloat(columns), count: columns)
        let total = w.reduce(0, +)
        if total > maxWidth || total <= 0 { w = w.map { $0 / max(total, 1) * maxWidth } }
        let twips = w.map { max(200, Int($0 * 20)) }

        var xml = #"<w:tbl><w:tblPr><w:tblStyle w:val="TableGrid"/><w:tblW w:w="0" w:type="auto"/>"#
        xml += "<w:tblBorders>"
        for edge in ["top", "left", "bottom", "right", "insideH", "insideV"] {
            xml += #"<w:\#(edge) w:val="single" w:sz="4" w:space="0" w:color="BFBFBF"/>"#
        }
        xml += "</w:tblBorders><w:tblLook w:val=\"04A0\"/></w:tblPr><w:tblGrid>"
        for t in twips { xml += #"<w:gridCol w:w="\#(t)"/>"# }
        xml += "</w:tblGrid>"
        for (r, row) in rows.enumerated() {
            xml += "<w:tr>"
            for c in 0..<columns {
                let text = c < row.count ? row[c] : ""
                xml += #"<w:tc><w:tcPr><w:tcW w:w="\#(twips[c])" w:type="dxa"/></w:tcPr><w:p>"#
                if !text.isEmpty {
                    let run = StyledRun(text: text, fontFamily: dominantFont, fontSize: 10)
                    xml += runXML(run, forceBold: headerRow && r == 0)
                }
                xml += "</w:p></w:tc>"
            }
            xml += "</w:tr>"
        }
        return xml + "</w:tbl><w:p/>"
    }

    private func imageXML(relID: String, id: Int, name: String, cx: Int, cy: Int) -> String {
        """
        <w:p><w:r><w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0">\
        <wp:extent cx="\(cx)" cy="\(cy)"/><wp:docPr id="\(id)" name="Picture \(id)"/>\
        <a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">\
        <pic:pic><pic:nvPicPr><pic:cNvPr id="\(id)" name="\(name)"/><pic:cNvPicPr/></pic:nvPicPr>\
        <pic:blipFill><a:blip r:embed="\(relID)"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>\
        <pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="\(cx)" cy="\(cy)"/></a:xfrm>\
        <a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>\
        </a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>
        """
    }

    static func styles(bodyFont: String) -> String {
        let f = XML.escape(bodyFont)
        return """
        \(XML.header)
        <w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">\
        <w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="\(f)" w:hAnsi="\(f)" w:cs="\(f)"/>\
        <w:sz w:val="22"/><w:szCs w:val="22"/><w:lang w:val="en-US"/></w:rPr></w:rPrDefault>\
        <w:pPrDefault><w:pPr><w:spacing w:after="120" w:line="264" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults>\
        <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>\
        <w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/>\
        <w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:spacing w:before="240" w:after="120"/><w:outlineLvl w:val="0"/></w:pPr>\
        <w:rPr><w:b/><w:sz w:val="32"/><w:szCs w:val="32"/></w:rPr></w:style>\
        <w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:basedOn w:val="Normal"/>\
        <w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:spacing w:before="200" w:after="80"/><w:outlineLvl w:val="1"/></w:pPr>\
        <w:rPr><w:b/><w:sz w:val="26"/><w:szCs w:val="26"/></w:rPr></w:style>\
        <w:style w:type="table" w:default="1" w:styleId="TableNormal"><w:name w:val="Normal Table"/>\
        <w:tblPr><w:tblInd w:w="0" w:type="dxa"/><w:tblCellMar><w:top w:w="0" w:type="dxa"/>\
        <w:left w:w="108" w:type="dxa"/><w:bottom w:w="0" w:type="dxa"/><w:right w:w="108" w:type="dxa"/></w:tblCellMar></w:tblPr></w:style>\
        <w:style w:type="table" w:styleId="TableGrid"><w:name w:val="Table Grid"/><w:basedOn w:val="TableNormal"/>\
        <w:pPr><w:spacing w:after="0" w:line="240" w:lineRule="auto"/></w:pPr></w:style>\
        </w:styles>
        """
    }
}

enum OfficeParts {
    static func coreProperties(title: String) -> String {
        let now = ISO8601DateFormatter().string(from: Date())
        return """
        \(XML.header)
        <cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" \
        xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" \
        xmlns:dcmitype="http://purl.org/dc/dcmitype/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">\
        <dc:title>\(XML.escape(title))</dc:title><dc:creator>ConvertFiles</dc:creator>\
        <dcterms:created xsi:type="dcterms:W3CDTF">\(now)</dcterms:created>\
        <dcterms:modified xsi:type="dcterms:W3CDTF">\(now)</dcterms:modified>\
        </cp:coreProperties>
        """
    }
}
