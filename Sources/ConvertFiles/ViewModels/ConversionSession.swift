import SwiftUI
import ConversionEngine

/// A file waiting for, going through, or done with conversion.
struct QueuedFile: Identifiable, Equatable {
    enum Status: Equatable {
        case ready, waiting, converting(Double), succeeded, failed(String), cancelled
    }

    let id = UUID()
    let url: URL
    let size: Int64
    let format: DocumentFormat?
    /// Why this file can't be converted; nil when it's fine.
    var problem: String?
    var pageCount: Int?
    var isLocked = false
    var password: String?
    var textLayer: PDFTextLayer?
    var status: Status = .ready
    var outputs: [URL] = []
    var notes: [String] = []

    var name: String { url.lastPathComponent }
    var needsPassword: Bool { isLocked && password == nil }
    var isConvertible: Bool { problem == nil && !needsPassword }
}

/// Where converted files go.
enum Destination: Equatable {
    case sameAsOriginal
    case folder(URL)

    func folder(for input: URL) -> URL {
        switch self {
        case .sameAsOriginal: return input.deletingLastPathComponent()
        case .folder(let url): return url
        }
    }

    var title: String {
        switch self {
        case .sameAsOriginal: return "Same folder as the original"
        case .folder(let url): return FileManager.default.displayName(atPath: url.path)
        }
    }
}

/// One conversion from start to finish: upload → configure → convert → export.
/// It lives in AppState, so a running conversion continues while the user browses elsewhere.
@Observable @MainActor
final class ConversionSession: Identifiable {
    enum Phase: Equatable { case preparing, converting, finished }

    let id = UUID()
    let kind: ConversionKind
    var files: [QueuedFile] = []
    var options: ConversionOptions
    /// nil means "ask when converting".
    var destination: Destination?
    private(set) var phase: Phase = .preparing
    private(set) var overallProgress: Double = 0
    private(set) var wasCancelled = false
    /// Last problem with adding files, shown above the list.
    var notice: String?

    private weak var app: AppState?
    private var task: Task<Void, Never>?

    init(kind: ConversionKind, app: AppState) {
        self.kind = kind
        self.app = app
        options = app.settings.makeOptions()
        switch app.settings.destinationMode {
        case .sameAsOriginal: destination = .sameAsOriginal
        case .defaultFolder: destination = .folder(app.settings.exportFolder)
        case .askEachTime: destination = nil
        }
    }

    // MARK: Step

    /// 0 Upload · 1 Configure · 2 Convert · 3 Export
    var step: Int {
        switch phase {
        case .preparing: return files.isEmpty ? 0 : 1
        case .converting: return 2
        case .finished: return 3
        }
    }

    var engineProblem: ConversionError? { ConversionManager(libreOffice: app?.libreOffice).engineProblem(for: kind) }

    /// Why Convert is disabled, or nil when it can run.
    var blocker: String? {
        if let engineProblem { return engineProblem.localizedDescription }
        if files.isEmpty { return "Add files to convert." }
        if let bad = files.first(where: { $0.problem != nil }) { return "Remove “\(bad.name)” — \(bad.problem ?? "")" }
        if let locked = files.first(where: \.needsPassword) { return "Enter the password for “\(locked.name)”." }
        return nil
    }

    var succeeded: [QueuedFile] { files.filter { $0.status == .succeeded } }
    var failedCount: Int { files.filter { if case .failed = $0.status { return true }; return false }.count }
    var allOutputs: [URL] { succeeded.flatMap(\.outputs) }
    var combinesImages: Bool { kind.isImageInput && options.combineImages && files.count > 1 }

    // MARK: Files

    func add(_ urls: [URL]) {
        guard phase == .preparing else { return }
        let manager = ConversionManager(libreOffice: app?.libreOffice)
        var skipped: [String] = []
        for url in FileIntake.expand(urls) {
            guard !files.contains(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) else { continue }
            let format = DocumentFormat.detect(url)
            if let format, !kind.acceptedFormats.contains(format) {
                skipped.append(url.lastPathComponent)
                continue
            }
            if format == nil {
                skipped.append(url.lastPathComponent)
                continue
            }
            var file = QueuedFile(url: url, size: FileIntake.size(url), format: format)
            file.problem = manager.validationProblem(url, for: kind)
            files.append(file)
            if format == .pdf && file.problem == nil { inspectPDF(file.id) }
        }
        if skipped.isEmpty {
            notice = nil
        } else {
            let accepted = kind.acceptedFormats.map(\.extensionList).joined(separator: ", ")
            notice = "Skipped \(FileIntake.list(skipped)): \(kind.title) accepts \(accepted) files only."
        }
    }

    func remove(_ id: QueuedFile.ID) {
        guard phase == .preparing else { return }
        files.removeAll { $0.id == id }
    }

    func removeAll() {
        guard phase == .preparing else { return }
        files = []
        notice = nil
    }

    func move(from source: IndexSet, to destination: Int) {
        guard phase == .preparing else { return }
        files.move(fromOffsets: source, toOffset: destination)
    }

    /// Returns false if the password is wrong.
    func unlock(_ id: QueuedFile.ID, password: String) -> Bool {
        guard let index = files.firstIndex(where: { $0.id == id }) else { return false }
        guard PDFLoader.verify(password: password, for: files[index].url) else { return false }
        files[index].password = password
        inspectPDF(id)
        return true
    }

    /// Page count and text-layer check (text vs. scanned), off the main thread.
    private func inspectPDF(_ id: QueuedFile.ID) {
        guard let file = files.first(where: { $0.id == id }) else { return }
        let url = file.url, password = file.password
        Task.detached(priority: .userInitiated) {
            let info = try? PDFLoader.info(for: url)
            let layer = (info?.isLocked == true && password == nil) ? nil : PDFLoader.textLayer(of: url, password: password)
            let pages = password.flatMap { try? PDFLoader.open(url, password: $0).pageCount } ?? info?.pageCount
            await MainActor.run {
                guard let index = self.files.firstIndex(where: { $0.id == id }) else { return }
                if info == nil {
                    self.files[index].problem = "“\(url.lastPathComponent)” isn't a valid PDF or is damaged."
                    return
                }
                self.files[index].isLocked = info?.isLocked ?? false
                self.files[index].pageCount = (pages ?? 0) > 0 ? pages : nil
                self.files[index].textLayer = layer
            }
        }
    }

    // MARK: Convert

    func start() {
        guard phase == .preparing, blocker == nil, let app else { return }
        guard let destination else { return }
        wasCancelled = false
        phase = .converting
        overallProgress = 0
        for index in files.indices { files[index].status = .waiting; files[index].outputs = []; files[index].notes = [] }

        let manager = ConversionManager(libreOffice: app.libreOffice)
        let options = options, kind = kind
        let inputs = files.map { ConversionInput(url: $0.url, password: $0.password) }
        let jobs = manager.plan(inputs, kind: kind, options: options)
        task = Task { [weak self] in
            let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled],
                                                                 reason: "Converting files")
            defer { ProcessInfo.processInfo.endActivity(activity) }
            for (index, job) in jobs.enumerated() {
                guard let self else { return }
                if Task.isCancelled { break }
                await self.run(job, number: index, of: jobs.count, manager: manager, options: options, destination: destination)
            }
            self?.finish()
        }
    }

    func cancel() {
        guard phase == .converting else { return }
        wasCancelled = true
        task?.cancel()
    }

    private func run(_ job: ConversionJob, number: Int, of total: Int, manager: ConversionManager,
                     options: ConversionOptions, destination: Destination) async {
        let ids = job.inputs.compactMap { input in files.first { $0.url == input.url }?.id }
        setStatus(ids, .converting(0))
        let workspace: TempWorkspace
        do { workspace = try TempWorkspace() } catch {
            setStatus(ids, .failed(ConversionError.wrap(error).localizedDescription))
            return
        }
        defer { workspace.cleanUp() }

        do {
            let output = try await manager.run(job, kind: kind, options: options, in: workspace.directory) { [weak self] fraction in
                Task { @MainActor in
                    guard let self, self.phase == .converting, !self.wasCancelled else { return }
                    // Late updates can arrive after the job finished; only touch files still converting.
                    for id in ids {
                        if let i = self.files.firstIndex(where: { $0.id == id }), self.files[i].status.isConverting {
                            self.files[i].status = .converting(fraction)
                            self.overallProgress = (Double(number) + fraction) / Double(total)
                        }
                    }
                }
            }
            try Task.checkCancellation()
            let folderName = combinesImages ? "Combined Images PDF" : "\(job.primary.baseName) \(kind.target.title)"
            let delivered = try ConversionExportService.deliver(output.files, to: destination.folder(for: job.primary.url),
                                                                folderName: folderName)
            for id in ids {
                guard let i = files.firstIndex(where: { $0.id == id }) else { continue }
                files[i].status = .succeeded
                files[i].outputs = delivered
                files[i].notes = output.notes
            }
            record(job, status: .succeeded, outputs: delivered, message: output.notes.first)
        } catch {
            let wrapped = ConversionError.wrap(error, fileName: job.primary.name)
            if wrapped == .cancelled || Task.isCancelled || wasCancelled {
                setStatus(ids, .cancelled)
                record(job, status: .cancelled, outputs: [], message: nil)
            } else {
                setStatus(ids, .failed(wrapped.localizedDescription))
                record(job, status: .failed, outputs: [], message: wrapped.localizedDescription)
            }
        }
        overallProgress = Double(number + 1) / Double(total)
    }

    private func finish() {
        for index in files.indices where files[index].status == .waiting || files[index].status.isConverting {
            files[index].status = .cancelled
        }
        phase = .finished
        task = nil
        if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
    }

    private func setStatus(_ ids: [QueuedFile.ID], _ status: QueuedFile.Status) {
        for id in ids { if let i = files.firstIndex(where: { $0.id == id }) { files[i].status = status } }
    }

    private func record(_ job: ConversionJob, status: HistoryEntry.Status, outputs: [URL], message: String?) {
        let name = job.inputs.count > 1 ? "\(job.primary.name) and \(job.inputs.count - 1) more" : job.primary.name
        app?.record(HistoryEntry(originalName: name, originalPath: job.primary.url.path, kind: kind, date: Date(),
                                 status: status, outputPaths: outputs.map(\.path), message: message))
    }
}

extension QueuedFile.Status {
    var isConverting: Bool { if case .converting = self { return true }; return false }
}
