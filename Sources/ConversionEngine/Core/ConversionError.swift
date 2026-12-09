import Foundation

/// Every failure a conversion can report. Messages are written for end users,
/// not developers: no error codes, and each one suggests what to do next.
public enum ConversionError: LocalizedError, Equatable {
    case fileNotFound(String)
    case notReadable(String)
    case unsupportedFormat(String)
    case invalidPDF(String)
    case passwordRequired(String)
    case incorrectPassword(String)
    case emptyDocument(String)
    case noInput
    case invalidPageRange(String)
    case pageOutOfRange(page: Int, pageCount: Int)
    case noPagesSelected
    case invalidOption(String)
    case insufficientStorage
    case permissionDenied(String)
    case writeFailed(String)
    case imageTooLarge
    case renderFailed(page: Int)
    case cancelled
    /// A required external engine (e.g. LibreOffice) is not installed.
    case engineMissing(engine: String, needed: String)
    /// The engine ran but could not convert this file.
    case conversionFailed(name: String, reason: String)
    case timedOut(String)

    public var errorDescription: String? {
        switch self {
        case .fileNotFound(let name):
            return "“\(name)” could not be found. It may have been moved or deleted."
        case .notReadable(let name):
            return "“\(name)” could not be read. Check that you have permission to open it."
        case .unsupportedFormat(let name):
            return "“\(name)” is not a supported file type for this tool."
        case .invalidPDF(let name):
            return "“\(name)” is not a valid PDF, or it is damaged."
        case .passwordRequired(let name):
            return "“\(name)” is password-protected. Enter its password to continue."
        case .incorrectPassword(let name):
            return "The password for “\(name)” is incorrect."
        case .emptyDocument(let name):
            return "“\(name)” has no pages."
        case .noInput:
            return "Add at least one file to continue."
        case .invalidPageRange(let text):
            return "“\(text)” is not a valid page range. Use page numbers and ranges like 1-3, 5, 8-10."
        case .pageOutOfRange(let page, let count):
            return "Page \(page) does not exist. This document has \(count) page\(count == 1 ? "" : "s")."
        case .noPagesSelected:
            return "Select at least one page."
        case .invalidOption(let message):
            return message
        case .insufficientStorage:
            return "There is not enough free disk space to finish. Free up some space and try again."
        case .permissionDenied(let name):
            return "ConvertFiles doesn’t have permission to write to “\(name)”. Choose a different location."
        case .writeFailed(let name):
            return "“\(name)” could not be saved."
        case .imageTooLarge:
            return "The requested image size is too large. Choose a lower resolution."
        case .renderFailed(let page):
            return "Page \(page) could not be rendered."
        case .cancelled:
            return "The conversion was cancelled."
        case .engineMissing(let engine, let needed):
            return "\(needed) needs \(engine), which isn't installed. Install it (free) from libreoffice.org or with “brew install --cask libreoffice”, then try again."
        case .conversionFailed(let name, let reason):
            return "“\(name)” could not be converted. \(reason)"
        case .timedOut(let name):
            return "Converting “\(name)” took too long and was stopped. The file may be very large or damaged."
        }
    }
}

extension ConversionError {
    /// Maps arbitrary errors (Foundation, Cocoa, cancellation) to a user-facing `ConversionError`.
    public static func wrap(_ error: Error, fileName: String = "the file") -> ConversionError {
        if let tool = error as? ConversionError { return tool }
        if error is CancellationError { return .cancelled }
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain {
            switch ns.code {
            case NSFileWriteOutOfSpaceError: return .insufficientStorage
            case NSFileWriteNoPermissionError, NSFileReadNoPermissionError: return .permissionDenied(fileName)
            case NSFileNoSuchFileError, NSFileReadNoSuchFileError: return .fileNotFound(fileName)
            case NSUserCancelledError: return .cancelled
            default: break
            }
        }
        if ns.domain == NSPOSIXErrorDomain, ns.code == Int(ENOSPC) { return .insufficientStorage }
        return .writeFailed(fileName)
    }
}
