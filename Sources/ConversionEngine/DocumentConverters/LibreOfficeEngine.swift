import Foundation
import PDFKit

/// Runs LibreOffice in headless mode for Office → PDF conversion.
///
/// LibreOffice is free software (MPL 2.0). Release builds of ConvertFiles bundle a
/// trimmed copy in `Contents/Helpers/LibreOffice.app`, marked as a background agent
/// (`LSUIElement`) so it never shows in the Dock. Development builds fall back to an
/// installed copy. Either way it runs as a separate process, fully offline, with a
/// private temporary profile, and keeps no record of converted documents.
public struct LibreOfficeEngine: Sendable, Equatable {
    public let executable: URL

    public init(executable: URL) { self.executable = executable }

    /// Where the app bundle embeds LibreOffice.
    public static var bundledExecutable: URL {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/LibreOffice.app/Contents/MacOS/soffice")
    }

    /// Lookup order: `CONVERTFILES_LIBREOFFICE` (tests), the copy inside the app bundle,
    /// a custom path from Settings (app bundle or binary), then standard install locations.
    public static func locate(customPath: String? = nil) -> LibreOfficeEngine? {
        var candidates: [String] = []
        if let override = ProcessInfo.processInfo.environment["CONVERTFILES_LIBREOFFICE"], !override.isEmpty {
            candidates.append(override)
        }
        candidates.append(bundledExecutable.path)
        if let customPath, !customPath.isEmpty {
            candidates.append(customPath.hasSuffix(".app") ? customPath + "/Contents/MacOS/soffice" : customPath)
        }
        candidates += [
            "/Applications/LibreOffice.app/Contents/MacOS/soffice",
            NSHomeDirectory() + "/Applications/LibreOffice.app/Contents/MacOS/soffice",
        ]
        let fm = FileManager.default
        return candidates.first { fm.isExecutableFile(atPath: $0) }.map { LibreOfficeEngine(executable: URL(fileURLWithPath: $0)) }
    }

    /// True for the copy shipped inside ConvertFiles (hidden from the Dock).
    public var isBundled: Bool {
        executable.standardizedFileURL.path.hasPrefix(Bundle.main.bundleURL.standardizedFileURL.path + "/")
    }

    /// The LibreOffice.app that contains the executable.
    public var appBundle: URL {
        executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    /// Version from the app bundle, e.g. "26.8.3".
    public var version: String? {
        Bundle(url: appBundle)?.infoDictionary?["CFBundleShortVersionString"] as? String
    }

    /// Private profile shared within one app session; removed with other temp files on quit.
    static var profileDirectory: URL {
        TempWorkspace.root.appendingPathComponent("libreoffice-profile", isDirectory: true)
    }

    /// Converts `input` to PDF using `filter` (e.g. "pdf:writer_pdf_Export") and returns the PDF.
    /// LibreOffice instances sharing one profile hand work to each other or fail, so runs are serialized.
    public func convertToPDF(_ input: URL, filter: String, into directory: URL, timeout: TimeInterval = 300) async throws -> URL {
        try await LibreOfficeGate.shared.acquire()
        defer { Task { await LibreOfficeGate.shared.release() } }
        try Work.checkCancellation()
        return try await run(input, filter: filter, into: directory, timeout: timeout)
    }

    private func run(_ input: URL, filter: String, into directory: URL, timeout: TimeInterval) async throws -> URL {
        let name = input.lastPathComponent
        try FileChecks.requireReadableFile(input)
        // LibreOffice imports unrecognized bytes as plain text instead of failing,
        // which would turn a damaged file into a PDF of garbage. Check the container first.
        guard OfficeSignature.matches(input) else {
            throw ConversionError.conversionFailed(name: name, reason: "It isn't a valid \(input.pathExtension.uppercased()) file. It may be damaged or have the wrong extension.")
        }
        // A private output folder per call, so same-named inputs can't collide.
        let outDir = directory.appendingPathComponent("lo-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: outDir) }
        try FileManager.default.createDirectory(at: Self.profileDirectory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])

        let process = Process()
        process.executableURL = executable
        process.arguments = [
            "--headless", "--invisible", "--nologo", "--nodefault", "--nofirststartwizard",
            "--nolockcheck", "--norestore",
            "-env:UserInstallation=\(Self.profileDirectory.absoluteString)",
            "--convert-to", filter, "--outdir", outDir.path, input.path,
        ]
        // Output is discarded (never shown to users); null devices avoid a full pipe stalling the process.
        process.standardError = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice

        let timedOut = LockedFlag()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                process.terminationHandler = { _ in continuation.resume() }
                do {
                    try process.run()
                } catch {
                    process.terminationHandler = nil
                    continuation.resume(throwing: ConversionError.conversionFailed(name: name, reason: "LibreOffice could not be started."))
                    return
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                    if process.isRunning { timedOut.set(); process.terminate() }
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
        try Work.checkCancellation()
        if timedOut.isSet { throw ConversionError.timedOut(name) }

        let expected = outDir.appendingPathComponent(input.deletingPathExtension().lastPathComponent + ".pdf")
        guard process.terminationStatus == 0, FileManager.default.fileExists(atPath: expected.path) else {
            throw ConversionError.conversionFailed(name: name, reason: "LibreOffice couldn't read it. The file may be damaged, password-protected, or not a real \(input.pathExtension.uppercased()) file.")
        }
        guard let pdf = PDFDocument(url: expected), pdf.pageCount > 0 else {
            throw ConversionError.conversionFailed(name: name, reason: "The PDF LibreOffice produced is empty.")
        }
        let destination = FileNaming.uniqueURL(in: directory, name: input.deletingPathExtension().lastPathComponent + ".pdf")
        try FileManager.default.moveItem(at: expected, to: destination)
        return destination
    }
}

/// Container signatures of Office formats: OOXML and ODF are ZIP archives, legacy formats are OLE2.
enum OfficeSignature {
    static let zip: [UInt8] = [0x50, 0x4B, 0x03, 0x04]
    static let ole2: [UInt8] = [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]
    static let zipExtensions: Set<String> = ["docx", "xlsx", "pptx", "odt", "ods", "odp"]
    static let oleExtensions: Set<String> = ["doc", "xls", "ppt"]

    static func matches(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        guard zipExtensions.contains(ext) || oleExtensions.contains(ext) else { return true }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let head = [UInt8]((try? handle.read(upToCount: 8)) ?? Data())
        if zipExtensions.contains(ext) { return head.starts(with: zip) }
        return head.starts(with: ole2)
    }
}

/// FIFO async mutex: one LibreOffice process at a time.
actor LibreOfficeGate {
    static let shared = LibreOfficeGate()
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async throws {
        if !busy { busy = true; return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func release() {
        if waiters.isEmpty { busy = false } else { waiters.removeFirst().resume() }
    }
}

final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
}
