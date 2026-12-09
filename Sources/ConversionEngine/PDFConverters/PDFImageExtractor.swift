import Foundation
import PDFKit
import ImageIO

/// Finds the images drawn on a page and where they are drawn, by walking the
/// page's content stream with Core Graphics' PDF scanner.
enum PDFImageExtractor {
    private final class State {
        var ctm = CGAffineTransform.identity
        var stack: [CGAffineTransform] = []
        var found: [(stream: CGPDFStreamRef, ctm: CGAffineTransform)] = []
        var depth = 0
        var table: CGPDFOperatorTableRef?
    }

    static func images(on page: PDFPage, geometry: PageGeometry, limit: Int = 200) -> [PlacedImage] {
        guard let cgPage = page.pageRef else { return [] }
        let state = State()
        guard let table = makeTable() else { return [] }
        state.table = table
        let content = CGPDFContentStreamCreateWithPage(cgPage)
        let scanner = CGPDFScannerCreate(content, table, Unmanaged.passUnretained(state).toOpaque())
        CGPDFScannerScan(scanner)

        var fallbackRender: CGImage?
        var results: [PlacedImage] = []
        for item in state.found.prefix(limit) {
            let userRect = CGRect(x: 0, y: 0, width: 1, height: 1).applying(item.ctm)
            let frame = geometry.rect(userRect).intersection(CGRect(origin: .zero, size: geometry.displaySize))
            guard !frame.isNull, frame.width >= 6, frame.height >= 6, frame.width * frame.height >= 100 else { continue }
            if let image = decode(item.stream) {
                results.append(PlacedImage(frame: frame, image: image))
            } else {
                // Formats we can't decode directly: crop them from a page render.
                if fallbackRender == nil { fallbackRender = try? PageRenderer.image(of: page, dpi: 150, pageNumber: 0) }
                if let render = fallbackRender, let image = crop(render, to: frame, pageSize: geometry.displaySize) {
                    results.append(PlacedImage(frame: frame, image: image))
                }
            }
        }
        return results
    }

    private static func makeTable() -> CGPDFOperatorTableRef? {
        guard let table = CGPDFOperatorTableCreate() else { return nil }
        CGPDFOperatorTableSetCallback(table, "q") { _, info in
            let s = Unmanaged<State>.fromOpaque(info!).takeUnretainedValue()
            s.stack.append(s.ctm)
        }
        CGPDFOperatorTableSetCallback(table, "Q") { _, info in
            let s = Unmanaged<State>.fromOpaque(info!).takeUnretainedValue()
            if let last = s.stack.popLast() { s.ctm = last }
        }
        CGPDFOperatorTableSetCallback(table, "cm") { scanner, info in
            let s = Unmanaged<State>.fromOpaque(info!).takeUnretainedValue()
            var v = [CGPDFReal](repeating: 0, count: 6)
            for i in (0..<6).reversed() {
                guard CGPDFScannerPopNumber(scanner, &v[i]) else { return }
            }
            let m = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5])
            s.ctm = m.concatenating(s.ctm)
        }
        CGPDFOperatorTableSetCallback(table, "Do") { scanner, info in
            let s = Unmanaged<State>.fromOpaque(info!).takeUnretainedValue()
            var namePtr: UnsafePointer<CChar>?
            guard CGPDFScannerPopName(scanner, &namePtr), let namePtr else { return }
            let contentStream = CGPDFScannerGetContentStream(scanner)
            guard let object = CGPDFContentStreamGetResource(contentStream, "XObject", namePtr) else { return }
            var stream: CGPDFStreamRef?
            guard CGPDFObjectGetValue(object, .stream, &stream), let stream,
                  let dict = CGPDFStreamGetDictionary(stream) else { return }
            var subtype: UnsafePointer<CChar>?
            guard CGPDFDictionaryGetName(dict, "Subtype", &subtype), let subtype else { return }
            switch String(cString: subtype) {
            case "Image":
                s.found.append((stream, s.ctm))
            case "Form" where s.depth < 4:
                var matrix = CGAffineTransform.identity
                var array: CGPDFArrayRef?
                if CGPDFDictionaryGetArray(dict, "Matrix", &array), let array, CGPDFArrayGetCount(array) == 6 {
                    var v = [CGPDFReal](repeating: 0, count: 6)
                    for i in 0..<6 { _ = CGPDFArrayGetNumber(array, i, &v[i]) }
                    matrix = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5])
                }
                var resources: CGPDFDictionaryRef?
                if !CGPDFDictionaryGetDictionary(dict, "Resources", &resources) { resources = dict }
                guard let resources, let table = s.table else { return }
                let formStream = CGPDFContentStreamCreateWithStream(stream, resources, contentStream)
                let saved = (s.ctm, s.stack)
                s.ctm = matrix.concatenating(s.ctm)
                s.depth += 1
                let inner = CGPDFScannerCreate(formStream, table, info)
                CGPDFScannerScan(inner)
                s.depth -= 1
                (s.ctm, s.stack) = saved
            default:
                break
            }
        }
        return table
    }

    /// Decodes JPEG streams (passed through untouched) and 8-bit RGB/gray raw images.
    static func decode(_ stream: CGPDFStreamRef) -> EmbeddedImage? {
        guard let dict = CGPDFStreamGetDictionary(stream) else { return nil }
        var isMask: CGPDFBoolean = 0
        if CGPDFDictionaryGetBoolean(dict, "ImageMask", &isMask), isMask != 0 { return nil }
        var format = CGPDFDataFormat.raw
        guard let cfData = CGPDFStreamCopyData(stream, &format) else { return nil }
        let data = cfData as Data

        switch format {
        case .jpegEncoded, .JPEG2000:
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
            let model = image.colorSpace?.model
            if format == .jpegEncoded, model == .rgb || model == .monochrome {
                return EmbeddedImage(data: data, kind: .jpeg, pixelSize: CGSize(width: image.width, height: image.height))
            }
            return encodeRGB(image, asJPEG: true)
        case .raw:
            var width = 0, height = 0, bpc = 0
            guard CGPDFDictionaryGetInteger(dict, "Width", &width), CGPDFDictionaryGetInteger(dict, "Height", &height),
                  CGPDFDictionaryGetInteger(dict, "BitsPerComponent", &bpc), bpc == 8, width > 0, height > 0 else { return nil }
            guard let components = colorComponents(dict) else { return nil }
            let bytesPerRow = width * components
            guard data.count >= bytesPerRow * height, let provider = CGDataProvider(data: data as CFData) else { return nil }
            let space = components == 3 ? CGColorSpaceCreateDeviceRGB() : CGColorSpaceCreateDeviceGray()
            guard let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8 * components,
                                      bytesPerRow: bytesPerRow, space: space, bitmapInfo: CGBitmapInfo(rawValue: 0),
                                      provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
            guard let png = try? ImageEncoding.data(from: image, type: .png) else { return nil }
            return EmbeddedImage(data: png, kind: .png, pixelSize: CGSize(width: width, height: height))
        @unknown default:
            return nil
        }
    }

    /// 3 for RGB, 1 for gray, nil for anything else (CMYK, indexed, …).
    private static func colorComponents(_ dict: CGPDFDictionaryRef) -> Int? {
        var name: UnsafePointer<CChar>?
        if CGPDFDictionaryGetName(dict, "ColorSpace", &name), let name {
            switch String(cString: name) {
            case "DeviceRGB", "CalRGB": return 3
            case "DeviceGray", "CalGray": return 1
            default: return nil
            }
        }
        var array: CGPDFArrayRef?
        if CGPDFDictionaryGetArray(dict, "ColorSpace", &array), let array {
            var family: UnsafePointer<CChar>?
            guard CGPDFArrayGetName(array, 0, &family), let family else { return nil }
            switch String(cString: family) {
            case "ICCBased":
                var icc: CGPDFStreamRef?
                guard CGPDFArrayGetStream(array, 1, &icc), let icc, let iccDict = CGPDFStreamGetDictionary(icc) else { return nil }
                var n = 0
                guard CGPDFDictionaryGetInteger(iccDict, "N", &n) else { return nil }
                return n == 3 || n == 1 ? n : nil
            case "CalRGB": return 3
            case "CalGray": return 1
            default: return nil
            }
        }
        return nil
    }

    private static func encodeRGB(_ image: CGImage, asJPEG: Bool) -> EmbeddedImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let rgb = ctx.makeImage(),
              let data = try? ImageEncoding.data(from: rgb, type: asJPEG ? .jpeg : .png, quality: asJPEG ? 0.9 : nil) else { return nil }
        return EmbeddedImage(data: data, kind: asJPEG ? .jpeg : .png, pixelSize: CGSize(width: image.width, height: image.height))
    }

    static func crop(_ render: CGImage, to frame: CGRect, pageSize: CGSize) -> EmbeddedImage? {
        let sx = CGFloat(render.width) / pageSize.width, sy = CGFloat(render.height) / pageSize.height
        let pixelRect = CGRect(x: frame.minX * sx, y: frame.minY * sy, width: frame.width * sx, height: frame.height * sy).integral
        guard let cropped = render.cropping(to: pixelRect),
              let png = try? ImageEncoding.data(from: cropped, type: .png) else { return nil }
        return EmbeddedImage(data: png, kind: .png, pixelSize: CGSize(width: cropped.width, height: cropped.height))
    }
}
