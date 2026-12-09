import Foundation
import PDFKit
import CoreText
import ImageIO
import UniformTypeIdentifiers
@testable import ConversionEngine

/// Generates real PDF and image files for tests in a private temp directory.
final class Fixtures {
    let directory: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ConvertFilesTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    func url(_ name: String) -> URL { directory.appendingPathComponent(name) }

    func subdirectory(_ name: String) throws -> URL {
        let url = directory.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A PDF whose page N contains the text "\(prefix) N".
    @discardableResult
    func pdf(_ name: String, pages: Int, prefix: String = "Page", size: CGSize = CGSize(width: 612, height: 792),
             imageSide: Int? = nil) throws -> URL {
        let url = url(name)
        var box = CGRect(origin: .zero, size: size)
        let context = CGContext(url as CFURL, mediaBox: &box, [kCGPDFContextTitle as String: "Fixture \(name)"] as CFDictionary)!
        let noise = try imageSide.map { try Self.noiseImage(side: $0) }
        for i in 1...pages {
            context.beginPDFPage(nil)
            let font = CTFontCreateWithName("Helvetica" as CFString, 36, nil)
            let text = NSAttributedString(string: "\(prefix) \(i)", attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
            ])
            let line = CTLineCreateWithAttributedString(text)
            context.textPosition = CGPoint(x: 72, y: size.height - 120)
            CTLineDraw(line, context)
            if let noise { context.draw(noise, in: CGRect(x: 72, y: 72, width: 300, height: 300)) }
            context.endPDFPage()
        }
        context.closePDF()
        return url
    }

    /// Copy of `source` encrypted with an open password.
    func locked(_ name: String, from source: URL, password: String) throws -> URL {
        let out = url(name)
        let doc = PDFDocument(url: source)!
        precondition(doc.write(to: out, withOptions: [.userPasswordOption: password, .ownerPasswordOption: password]))
        return out
    }

    /// Copy of `source` with the given pages rotated by `degrees`.
    func rotated(_ name: String, from source: URL, pages: [Int], degrees: Int) throws -> URL {
        let out = url(name)
        let doc = PDFDocument(url: source)!
        for i in pages { doc.page(at: i)!.rotation = degrees }
        precondition(doc.write(to: out))
        return out
    }

    /// Random-noise RGB image (compresses poorly losslessly, so it inflates PDFs).
    static func noiseImage(side: Int) throws -> CGImage {
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        var seed: UInt64 = 42
        for i in stride(from: 0, to: bytes.count, by: 4) {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            bytes[i] = UInt8(truncatingIfNeeded: seed >> 33)
            bytes[i + 1] = UInt8(truncatingIfNeeded: seed >> 41)
            bytes[i + 2] = UInt8(truncatingIfNeeded: seed >> 49)
            bytes[i + 3] = 255
        }
        let context = CGContext(data: &bytes, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        return context.makeImage()!
    }

    @discardableResult
    func image(_ name: String, width: Int, height: Int, type: UTType) throws -> URL {
        let url = url(name)
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 0.2, green: 0.5, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, context.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(dest))
        return url
    }

    func text(_ name: String, _ contents: String) throws -> URL {
        let url = url(name)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func pageTexts(_ url: URL, password: String? = nil) -> [String] {
        let doc = PDFDocument(url: url)!
        if let password { _ = doc.unlock(withPassword: password) }
        return (0..<doc.pageCount).map { doc.page(at: $0)?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
    }

    static func pageCount(_ url: URL) -> Int { PDFDocument(url: url)?.pageCount ?? -1 }

    static func size(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }
}

/// Thread-safe box for values written from progress callbacks.
final class LockedValue<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T
    init(_ value: T) { _value = value }
    var value: T {
        get { lock.withLock { _value } }
        set { lock.withLock { _value = newValue } }
    }
}
