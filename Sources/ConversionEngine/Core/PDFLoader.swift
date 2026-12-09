import Foundation
import PDFKit

/// Facts about a PDF gathered without keeping the document open.
public struct PDFFileInfo: Sendable, Equatable {
    public let url: URL
    public let pageCount: Int
    public let fileSize: Int64
    public let isEncrypted: Bool
    public let isLocked: Bool
}

/// How a PDF stores its text.
public enum PDFTextLayer: String, Sendable {
    /// Every page has selectable text.
    case text
    /// No page has text: it's scanned or photographed, and needs OCR.
    case scanned
    /// Some pages are scanned.
    case mixed

    /// Pages with fewer characters than this are treated as scanned (matches the OCR trigger).
    static let minimumCharacters = 3
}

/// Opens and validates PDF files. Every service loads documents through here
/// so invalid, damaged, and password-protected files are handled consistently.
public enum PDFLoader {
    /// Opens a PDF, unlocking it with `password` if needed.
    /// - Throws: a `ConversionError` describing exactly why the file can't be used.
    public static func open(_ url: URL, password: String? = nil) throws -> PDFDocument {
        let name = url.lastPathComponent
        try FileChecks.requireReadableFile(url)
        guard let document = PDFDocument(url: url) else {
            throw ConversionError.invalidPDF(name)
        }
        if document.isLocked {
            guard let password, !password.isEmpty else { throw ConversionError.passwordRequired(name) }
            guard document.unlock(withPassword: password) else { throw ConversionError.incorrectPassword(name) }
        }
        guard document.pageCount > 0 else { throw ConversionError.emptyDocument(name) }
        return document
    }

    /// Inspects a PDF without requiring a password. Locked files report `isLocked == true`
    /// and `pageCount == 0` rather than throwing, so the UI can ask for the password.
    public static func info(for url: URL) throws -> PDFFileInfo {
        let name = url.lastPathComponent
        try FileChecks.requireReadableFile(url)
        guard let document = PDFDocument(url: url) else { throw ConversionError.invalidPDF(name) }
        if !document.isLocked && document.pageCount == 0 { throw ConversionError.emptyDocument(name) }
        return PDFFileInfo(
            url: url,
            pageCount: document.isLocked ? 0 : document.pageCount,
            fileSize: FileChecks.size(of: url),
            isEncrypted: document.isEncrypted,
            isLocked: document.isLocked
        )
    }

    /// Whether a PDF's pages carry real text or are scanned images.
    /// Samples up to `sampleLimit` pages spread across the document, so it stays fast on long files.
    public static func textLayer(of url: URL, password: String? = nil, sampleLimit: Int = 24) -> PDFTextLayer? {
        guard let document = try? open(url, password: password) else { return nil }
        let count = document.pageCount
        let step = max(1, count / sampleLimit)
        var withText = 0, sampled = 0
        for index in stride(from: 0, to: count, by: step) {
            sampled += 1
            let characters = document.page(at: index)?.string?.trimmingCharacters(in: .whitespacesAndNewlines).count ?? 0
            if characters >= PDFTextLayer.minimumCharacters { withText += 1 }
        }
        if withText == sampled { return .text }
        return withText == 0 ? .scanned : .mixed
    }

    /// Returns true if `password` unlocks the PDF at `url`.
    public static func verify(password: String, for url: URL) -> Bool {
        guard let document = PDFDocument(url: url) else { return false }
        return !document.isLocked || document.unlock(withPassword: password)
    }
}

enum FileChecks {
    static func requireReadableFile(_ url: URL) throws {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            throw ConversionError.fileNotFound(url.lastPathComponent)
        }
        guard fm.isReadableFile(atPath: url.path) else {
            throw ConversionError.notReadable(url.lastPathComponent)
        }
    }

    static func size(of url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    /// Fails early when the destination volume clearly can't hold the output.
    static func requireSpace(_ bytes: Int64, at directory: URL) throws {
        guard bytes > 0 else { return }
        let values = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let available = values?.volumeAvailableCapacityForImportantUsage, available < bytes {
            throw ConversionError.insufficientStorage
        }
    }
}
