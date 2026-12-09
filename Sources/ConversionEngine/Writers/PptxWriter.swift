import Foundation
import CoreGraphics

/// Writes PowerPoint presentations (Office Open XML, .pptx) with editable,
/// positioned text boxes and pictures.
struct PptxWriter {
    struct TextBox {
        var frame: CGRect          // points, top-left origin
        var runs: [StyledRun]
    }

    struct Picture {
        var frame: CGRect          // points, top-left origin
        var image: EmbeddedImage
    }

    struct Slide {
        /// The page size the frames are measured in; content is scaled to the slide size.
        var pageSize: CGSize
        var texts: [TextBox] = []
        var pictures: [Picture] = []
    }

    var title = ""
    var slideSize = CGSize(width: 720, height: 540)
    var slides: [Slide] = []

    private static let emu: CGFloat = 12_700
    private static let ns = #"xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main""#

    func write(to url: URL) throws {
        // PowerPoint accepts slide sizes from 1 to 56 inches.
        let cx = Int(min(max(slideSize.width * Self.emu, 914_400), 51_206_400))
        let cy = Int(min(max(slideSize.height * Self.emu, 914_400), 51_206_400))
        var zip = ZipWriter()

        var contentTypes = """
        \(XML.header)
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">\
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>\
        <Default Extension="xml" ContentType="application/xml"/>\
        <Default Extension="png" ContentType="image/png"/>\
        <Default Extension="jpeg" ContentType="image/jpeg"/>\
        <Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>\
        <Override PartName="/ppt/slideMasters/slideMaster1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml"/>\
        <Override PartName="/ppt/slideLayouts/slideLayout1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"/>\
        <Override PartName="/ppt/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>\
        <Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>
        """
        var slideIDs = ""
        var presentationRels = """
        \(XML.header)
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="slideMasters/slideMaster1.xml"/>\
        <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="theme/theme1.xml"/>
        """
        var mediaCount = 0
        for (i, slide) in slides.enumerated() {
            let n = i + 1
            contentTypes += #"<Override PartName="/ppt/slides/slide\#(n).xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>"#
            slideIDs += #"<p:sldId id="\#(255 + n)" r:id="rId\#(n + 2)"/>"#
            presentationRels += #"<Relationship Id="rId\#(n + 2)" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide\#(n).xml"/>"#

            let scaleX = CGFloat(cx) / Self.emu / max(slide.pageSize.width, 1)
            let scaleY = CGFloat(cy) / Self.emu / max(slide.pageSize.height, 1)
            var shapes = ""
            var slideRels = """
            \(XML.header)
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
            <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>
            """
            var shapeID = 2
            for (p, picture) in slide.pictures.enumerated() {
                mediaCount += 1
                let name = "image\(mediaCount).\(picture.image.fileExtension)"
                zip.add("ppt/media/\(name)", picture.image.data)
                let rel = "rIdImg\(p + 1)"
                slideRels += #"<Relationship Id="\#(rel)" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="../media/\#(name)"/>"#
                shapes += pictureXML(id: shapeID, rel: rel, frame: scaled(picture.frame, scaleX, scaleY))
                shapeID += 1
            }
            for text in slide.texts {
                shapes += textXML(id: shapeID, frame: scaled(text.frame, scaleX, scaleY), runs: text.runs, scale: min(scaleX, scaleY))
                shapeID += 1
            }
            slideRels += "</Relationships>"
            zip.add("ppt/slides/slide\(n).xml", """
            \(XML.header)
            <p:sld \(Self.ns)><p:cSld><p:spTree>\(Self.groupHeader)\(shapes)</p:spTree></p:cSld>\
            <p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>
            """)
            zip.add("ppt/slides/_rels/slide\(n).xml.rels", slideRels)
        }
        contentTypes += "</Types>"
        presentationRels += "</Relationships>"

        zip.add("[Content_Types].xml", contentTypes)
        zip.add("_rels/.rels", """
        \(XML.header)
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/>\
        <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>\
        </Relationships>
        """)
        zip.add("docProps/core.xml", OfficeParts.coreProperties(title: title))
        zip.add("ppt/presentation.xml", """
        \(XML.header)
        <p:presentation \(Self.ns) saveSubsetFonts="1">\
        <p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst>\
        <p:sldIdLst>\(slideIDs)</p:sldIdLst>\
        <p:sldSz cx="\(cx)" cy="\(cy)"/><p:notesSz cx="6858000" cy="9144000"/></p:presentation>
        """)
        zip.add("ppt/_rels/presentation.xml.rels", presentationRels)
        zip.add("ppt/slideMasters/slideMaster1.xml", """
        \(XML.header)
        <p:sldMaster \(Self.ns)><p:cSld><p:bg><p:bgPr><a:solidFill><a:srgbClr val="FFFFFF"/></a:solidFill><a:effectLst/></p:bgPr></p:bg>\
        <p:spTree>\(Self.groupHeader)</p:spTree></p:cSld>\
        <p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" \
        accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>\
        <p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst>\
        <p:txStyles><p:titleStyle/><p:bodyStyle/><p:otherStyle/></p:txStyles></p:sldMaster>
        """)
        zip.add("ppt/slideMasters/_rels/slideMaster1.xml.rels", """
        \(XML.header)
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>\
        <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="../theme/theme1.xml"/>\
        </Relationships>
        """)
        zip.add("ppt/slideLayouts/slideLayout1.xml", """
        \(XML.header)
        <p:sldLayout \(Self.ns) type="blank" preserve="1"><p:cSld name="Blank"><p:spTree>\(Self.groupHeader)</p:spTree></p:cSld>\
        <p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>
        """)
        zip.add("ppt/slideLayouts/_rels/slideLayout1.xml.rels", """
        \(XML.header)
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="../slideMasters/slideMaster1.xml"/>\
        </Relationships>
        """)
        zip.add("ppt/theme/theme1.xml", Self.theme)
        try zip.write(to: url)
    }

    private func scaled(_ r: CGRect, _ sx: CGFloat, _ sy: CGFloat) -> CGRect {
        CGRect(x: r.minX * sx, y: r.minY * sy, width: r.width * sx, height: r.height * sy)
    }

    private func xfrm(_ r: CGRect) -> String {
        let x = Int(max(0, r.minX) * Self.emu), y = Int(max(0, r.minY) * Self.emu)
        let w = Int(max(1, r.width) * Self.emu), h = Int(max(1, r.height) * Self.emu)
        return #"<a:xfrm><a:off x="\#(x)" y="\#(y)"/><a:ext cx="\#(w)" cy="\#(h)"/></a:xfrm>"#
    }

    private func textXML(id: Int, frame: CGRect, runs: [StyledRun], scale: CGFloat) -> String {
        // Slightly widen boxes so font substitution doesn't clip the text.
        let box = CGRect(x: frame.minX, y: frame.minY, width: frame.width * 1.08 + 4, height: frame.height)
        var runXML = ""
        for run in runs {
            let size = max(100, Int((run.fontSize * scale * 100).rounded()))
            let font = XML.escape(run.fontFamily)
            runXML += #"<a:r><a:rPr lang="en-US" sz="\#(size)" b="\#(run.bold ? 1 : 0)" i="\#(run.italic ? 1 : 0)" dirty="0">"#
            runXML += #"<a:solidFill><a:srgbClr val="\#(run.colorHex)"/></a:solidFill><a:latin typeface="\#(font)"/><a:cs typeface="\#(font)"/></a:rPr>"#
            runXML += "<a:t>\(XML.escape(run.text))</a:t></a:r>"
        }
        return """
        <p:sp><p:nvSpPr><p:cNvPr id="\(id)" name="Text \(id)"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>\
        <p:spPr>\(xfrm(box))<a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/></p:spPr>\
        <p:txBody><a:bodyPr wrap="none" lIns="0" tIns="0" rIns="0" bIns="0" rtlCol="0" anchor="t"><a:noAutofit/></a:bodyPr>\
        <a:lstStyle/><a:p>\(runXML)</a:p></p:txBody></p:sp>
        """
    }

    private func pictureXML(id: Int, rel: String, frame: CGRect) -> String {
        """
        <p:pic><p:nvPicPr><p:cNvPr id="\(id)" name="Picture \(id)"/><p:cNvPicPr><a:picLocks noChangeAspect="1"/></p:cNvPicPr><p:nvPr/></p:nvPicPr>\
        <p:blipFill><a:blip r:embed="\(rel)"/><a:stretch><a:fillRect/></a:stretch></p:blipFill>\
        <p:spPr>\(xfrm(frame))<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr></p:pic>
        """
    }

    private static let groupHeader = #"<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>"#

    private static let theme: String = {
        func color(_ name: String, _ hex: String) -> String { "<a:\(name)><a:srgbClr val=\"\(hex)\"/></a:\(name)>" }
        let colors = color("dk1", "000000") + color("lt1", "FFFFFF") + color("dk2", "1F2937") + color("lt2", "F3F4F6")
            + color("accent1", "E8463D") + color("accent2", "F59E0B") + color("accent3", "10B981")
            + color("accent4", "3B82F6") + color("accent5", "8B5CF6") + color("accent6", "64748B")
            + color("hlink", "2563EB") + color("folHlink", "7C3AED")
        let fonts = #"<a:latin typeface="Helvetica"/><a:ea typeface=""/><a:cs typeface=""/>"#
        let solid = #"<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>"#
        let line = #"<a:ln w="9525"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln>"#
        return """
        \(XML.header)
        <a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="ConvertFiles">\
        <a:themeElements><a:clrScheme name="ConvertFiles">\(colors)</a:clrScheme>\
        <a:fontScheme name="ConvertFiles"><a:majorFont>\(fonts)</a:majorFont><a:minorFont>\(fonts)</a:minorFont></a:fontScheme>\
        <a:fmtScheme name="ConvertFiles"><a:fillStyleLst>\(solid)\(solid)\(solid)</a:fillStyleLst>\
        <a:lnStyleLst>\(line)\(line)\(line)</a:lnStyleLst>\
        <a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle>\
        <a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst>\
        <a:bgFillStyleLst>\(solid)\(solid)\(solid)</a:bgFillStyleLst></a:fmtScheme></a:themeElements>\
        <a:objectDefaults/><a:extraClrSchemeLst/></a:theme>
        """
    }()
}
