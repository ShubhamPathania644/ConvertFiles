import Foundation
import ImageIO
import UniformTypeIdentifiers

enum FileNaming {
    /// `name` in `directory`, or "name (2).ext", "name (3).ext", … if taken.
    static func uniqueURL(in directory: URL, name: String) -> URL {
        var url = directory.appendingPathComponent(name)
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appendingPathComponent(ext.isEmpty ? "\(base) (\(n))" : "\(base) (\(n)).\(ext)")
            n += 1
        }
        return url
    }

    /// Zero-padded page number so files sort correctly in Finder.
    static func padded(_ n: Int, digits: Int) -> String {
        let s = String(n)
        return String(repeating: "0", count: max(0, digits - s.count)) + s
    }
}

enum ImageEncoding {
    static func data(from image: CGImage, type: UTType, quality: CGFloat? = nil) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            throw ConversionError.invalidOption("This image format is not supported on this Mac.")
        }
        var properties: [CFString: Any] = [:]
        if let quality { properties[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ConversionError.renderFailed(page: 0) }
        return data as Data
    }

    /// Encodes to JPEG and decodes again so the resulting CGImage is backed by
    /// JPEG data, which Core Graphics embeds in PDFs without re-encoding.
    static func jpegImage(from image: CGImage, quality: CGFloat) throws -> CGImage {
        let jpeg = try data(from: image, type: .jpeg, quality: quality)
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let decoded = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ConversionError.renderFailed(page: 0)
        }
        return decoded
    }

    static func write(_ image: CGImage, to url: URL, type: UTType, quality: CGFloat? = nil) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            throw ConversionError.writeFailed(url.lastPathComponent)
        }
        var properties: [CFString: Any] = [:]
        if let quality { properties[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ConversionError.writeFailed(url.lastPathComponent) }
    }
}
