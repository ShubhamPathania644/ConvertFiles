import SwiftUI
import ConversionEngine

enum SidebarItem: String, CaseIterable, Identifiable, Hashable {
    case home, fromPDF, toPDF, history, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .fromPDF: return "PDF to Other Formats"
        case .toPDF: return "Other Formats to PDF"
        case .history: return "Recent Conversions"
        case .settings: return "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .home: return "house"
        case .fromPDF: return "arrow.up.doc"
        case .toPDF: return "arrow.down.doc"
        case .history: return "clock.arrow.circlepath"
        case .settings: return "gearshape"
        }
    }

    var direction: ConversionDirection? {
        switch self {
        case .fromPDF: return .fromPDF
        case .toPDF: return .toPDF
        default: return nil
        }
    }

    static func item(for direction: ConversionDirection) -> SidebarItem { direction == .fromPDF ? .fromPDF : .toPDF }
}

/// App-wide state: navigation, the current conversion, settings, history, and engines.
@Observable @MainActor
final class AppState {
    var selection: SidebarItem = .home
    let settings = AppSettings()
    let history = HistoryStore()
    /// The open conversion. Only one runs at a time.
    private(set) var session: ConversionSession?
    private(set) var libreOffice: LibreOfficeEngine?
    /// PDFs dropped on Home, waiting for the user to pick a target format.
    var pendingPDFs: [URL] = []
    /// A message for the user (shown as an alert).
    var alert: String?

    init() {
        refreshLibreOffice()
    }

    func refreshLibreOffice() {
        libreOffice = LibreOfficeEngine.locate(customPath: settings.libreOfficePath)
    }

    var isConverting: Bool { session?.phase == .converting }

    /// Opens the workspace for `kind`, optionally with files already added.
    func open(_ kind: ConversionKind, files: [URL] = []) {
        if let session, session.phase == .converting {
            selection = .item(for: session.kind.direction)
            alert = "“\(session.kind.title)” is still converting. Wait for it to finish, or cancel it, before starting another conversion."
            return
        }
        let new = ConversionSession(kind: kind, app: self)
        new.add(files)
        session = new
        selection = .item(for: kind.direction)
    }

    /// Back to the format list. A running conversion can't be closed.
    func closeSession() {
        guard !isConverting else { return }
        session = nil
    }

    /// Files from a drop on Home, the Dock icon, Finder's Open With, or File ▸ Open.
    func receive(_ urls: [URL]) {
        let files = FileIntake.expand(urls)
        guard !files.isEmpty else { return }
        if let session, session.phase == .preparing, selection == .item(for: session.kind.direction),
           files.allSatisfy({ DocumentFormat.detect($0).map(session.kind.acceptedFormats.contains) ?? false }) {
            session.add(files)
            return
        }
        let unsupported = files.filter { DocumentFormat.detect($0) == nil }
        let supported = files.filter { DocumentFormat.detect($0) != nil }
        let formats = Set(supported.compactMap(DocumentFormat.detect))
        guard !supported.isEmpty else {
            alert = "ConvertFiles can't convert \(FileIntake.list(unsupported.map(\.lastPathComponent))). Supported files are PDF, images (JPG, PNG, HEIC, TIFF), Word, Excel, PowerPoint, HTML, TXT, and RTF."
            return
        }
        if formats == [.pdf] {
            pendingPDFs = supported
        } else if formats.allSatisfy(\.isImage), let first = supported.first.flatMap(DocumentFormat.detect),
                  let kind = ConversionKind.allCases.first(where: { $0.isImageInput && $0.source == first }) {
            open(kind, files: supported)
        } else if formats.count == 1, let format = formats.first,
                  let kind = ConversionKind.allCases.first(where: { $0.direction == .toPDF && $0.source == format }) {
            open(kind, files: supported)
        } else {
            alert = "These files are different types (\(formats.map(\.title).sorted().joined(separator: ", "))). Convert one type at a time."
            return
        }
        if !unsupported.isEmpty {
            alert = "Skipped \(FileIntake.list(unsupported.map(\.lastPathComponent))) — that file type isn't supported."
        }
    }

    func record(_ entry: HistoryEntry) {
        guard settings.keepHistory else { return }
        history.add(entry)
    }
}
