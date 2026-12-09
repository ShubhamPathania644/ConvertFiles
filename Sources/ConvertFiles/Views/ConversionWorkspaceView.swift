import SwiftUI
import ConversionEngine

/// Upload → Configure → Convert → Export for one conversion.
struct ConversionWorkspaceView: View {
    @Bindable var session: ConversionSession
    @Environment(AppState.self) private var app

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(alignment: .top, spacing: 0) {
                fileArea
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                sidePanel
                    .frame(width: 330)
                    .frame(maxHeight: .infinity)
            }
        }
        .navigationTitle(session.kind.title)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: Theme.Spacing.m) {
            Button {
                app.closeSession()
            } label: {
                Label("All Formats", systemImage: "chevron.left")
            }
            .buttonStyle(.borderless)
            .disabled(session.phase == .converting)
            .help(session.phase == .converting ? "Available when the conversion finishes" : "Choose a different conversion")
            Divider().frame(height: 28)
            ConversionArrow(kind: session.kind, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.kind.title).font(.title3.weight(.semibold))
                Text(session.kind.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: Theme.Spacing.m)
            StepIndicator(current: session.step)
                .layoutPriority(1)
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.m)
    }

    // MARK: Files

    @ViewBuilder private var fileArea: some View {
        if session.files.isEmpty {
            VStack(spacing: Theme.Spacing.l) {
                notices
                DropZone(
                    title: "Add \(sourceDescription)",
                    subtitle: "Drag files here, or choose them. Select several to convert in one batch.\nAccepted: \(acceptedList)",
                    tint: session.kind.tint,
                    choose: chooseFiles,
                    drop: { session.add($0) }
                )
                Spacer()
            }
            .padding(Theme.Spacing.xl)
        } else {
            VStack(spacing: 0) {
                HStack {
                    Text(summaryLine).font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    if session.phase == .preparing {
                        Button("Clear", action: session.removeAll).buttonStyle(.borderless)
                        Button(action: chooseFiles) { Label("Add Files", systemImage: "plus") }
                    }
                }
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.vertical, Theme.Spacing.s)
                notices.padding(.horizontal, Theme.Spacing.l)
                List {
                    ForEach(session.files) { file in
                        FileRow(file: file, session: session)
                    }
                    .onMove(perform: moveAction)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .dropDestination(for: URL.self) { urls, _ in
                    guard session.phase == .preparing else { return false }
                    session.add(urls)
                    return true
                }
            }
        }
    }

    @ViewBuilder private var notices: some View {
        if let notice = session.notice {
            Banner(kind: .warning, message: notice, dismiss: { session.notice = nil })
                .padding(.bottom, Theme.Spacing.s)
        }
    }

    private var moveAction: ((IndexSet, Int) -> Void)? {
        guard session.phase == .preparing else { return nil }
        let session = session
        return { session.move(from: $0, to: $1) }
    }

    private var sourceDescription: String {
        session.kind.isImageInput ? "images" : "\(session.kind.source.title) files"
    }

    private var acceptedList: String { session.kind.acceptedFormats.map(\.extensionList).joined(separator: ", ") }

    private var summaryLine: String {
        let count = session.files.count
        let total = session.files.reduce(Int64(0)) { $0 + $1.size }
        return "\(count) file\(count == 1 ? "" : "s") · \(Format.bytes(total))"
    }

    private func chooseFiles() {
        let types = session.kind.acceptedFormats.flatMap(\.contentTypes)
        session.add(FilePanels.chooseFiles(types: types, message: "Choose \(sourceDescription) to convert"))
    }

    // MARK: Side panel

    @ViewBuilder private var sidePanel: some View {
        switch session.phase {
        case .preparing: ConfigurePanel(session: session)
        case .converting: ProgressPanel(session: session)
        case .finished: ResultsPanel(session: session)
        }
    }
}

// MARK: - File row

private struct FileRow: View {
    let file: QueuedFile
    let session: ConversionSession
    @State private var showingPassword = false

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            FileThumbnail(url: file.url, format: file.format, side: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(file.name).font(.body.weight(.medium)).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 6) {
                    Text(details).font(.caption).foregroundStyle(.secondary)
                    layerBadge
                    if file.isLocked {
                        Badge(text: file.password == nil ? "Locked" : "Unlocked",
                              symbol: file.password == nil ? "lock.fill" : "lock.open.fill",
                              tint: file.password == nil ? .orange : .secondary)
                    }
                }
                statusLine
            }
            Spacer(minLength: Theme.Spacing.s)
            trailing
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button("Show Original in Finder") { FilePanels.reveal([file.url]) }
            if !file.outputs.isEmpty { Button("Show Converted File in Finder") { FilePanels.reveal(file.outputs) } }
            if session.phase == .preparing {
                Divider()
                Button("Remove", role: .destructive) { session.remove(file.id) }
            }
        }
    }

    private var details: String {
        var parts = [file.format?.title ?? file.url.pathExtension.uppercased(), Format.bytes(file.size)]
        if let pages = file.pageCount { parts.append("\(pages) page\(pages == 1 ? "" : "s")") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var layerBadge: some View {
        if let layer = file.textLayer, session.kind.direction == .fromPDF {
            switch layer {
            case .text:
                Badge(text: "Text PDF", symbol: "text.cursor", tint: Theme.Palette.green)
                    .help("Pages contain selectable text, which is converted directly.")
            case .scanned, .mixed:
                let label = layer == .scanned ? "Scanned" : "Partly scanned"
                if !session.kind.analyzesPDFContent {
                    Badge(text: label, symbol: "doc.viewfinder", tint: .secondary)
                        .help("Scanned pages are rendered as images, exactly as they appear.")
                } else if session.options.ocr == .automatic {
                    Badge(text: "\(label) · OCR", symbol: "text.viewfinder", tint: Theme.Palette.purple)
                        .help("Text on scanned pages will be recognized on this Mac. Check the result for recognition errors.")
                } else {
                    Badge(text: "\(label) · OCR off", symbol: "exclamationmark.triangle.fill", tint: .orange)
                        .help("Turn on OCR to get text from scanned pages.")
                }
            }
        }
    }

    @ViewBuilder private var statusLine: some View {
        if let problem = file.problem {
            Label(problem, systemImage: "exclamationmark.octagon.fill").font(.caption).foregroundStyle(.red)
        } else if file.needsPassword && session.phase == .preparing {
            Label("Password-protected. Enter its password to convert it.", systemImage: "lock.fill")
                .font(.caption).foregroundStyle(.orange)
        } else {
            switch file.status {
            case .ready:
                EmptyView()
            case .waiting:
                Text("Waiting…").font(.caption).foregroundStyle(.secondary)
            case .converting(let fraction):
                HStack(spacing: 6) {
                    ProgressView(value: fraction).frame(maxWidth: 220)
                    Text(Format.percent(fraction)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            case .succeeded:
                VStack(alignment: .leading, spacing: 2) {
                    Label(outputDescription, systemImage: "checkmark.circle.fill")
                        .font(.caption).foregroundStyle(.green)
                        .lineLimit(1).truncationMode(.middle)
                    ForEach(file.notes, id: \.self) { note in
                        Label(note, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            case .failed(let message):
                Label(message, systemImage: "xmark.octagon.fill").font(.caption).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            case .cancelled:
                Label("Cancelled — not converted", systemImage: "minus.circle").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var outputDescription: String {
        if file.outputs.count == 1 { return "→ \(file.outputs[0].lastPathComponent)" }
        let folder = file.outputs.first?.deletingLastPathComponent().lastPathComponent ?? ""
        return "→ \(file.outputs.count) files in “\(folder)”"
    }

    @ViewBuilder private var trailing: some View {
        switch session.phase {
        case .preparing:
            HStack(spacing: Theme.Spacing.s) {
                if file.needsPassword {
                    Button("Unlock…") { showingPassword = true }
                        .popover(isPresented: $showingPassword, arrowEdge: .bottom) {
                            PasswordPrompt(name: file.name) { session.unlock(file.id, password: $0) }
                        }
                }
                Button { session.remove(file.id) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless).foregroundStyle(.secondary)
                    .help("Remove from list").accessibilityLabel("Remove \(file.name)")
            }
        case .converting:
            EmptyView()
        case .finished:
            if file.status == .succeeded, !file.outputs.isEmpty {
                HStack(spacing: Theme.Spacing.s) {
                    Button("Open") {
                        if file.outputs.count == 1 { FilePanels.open(file.outputs[0]) }
                        else if let folder = file.outputs.first?.deletingLastPathComponent() { FilePanels.open(folder) }
                    }
                    Button { FilePanels.reveal(file.outputs) } label: { Image(systemName: "folder") }
                        .help("Show in Finder").accessibilityLabel("Show \(file.name) output in Finder")
                }
                .controlSize(.small)
            }
        }
    }
}

private struct PasswordPrompt: View {
    let name: String
    let unlock: (String) -> Bool
    @State private var password = ""
    @State private var wrong = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Unlock “\(name)”").font(.headline)
            Text("The password is used only for this conversion and isn't saved.")
                .font(.caption).foregroundStyle(.secondary)
            SecureField("Password", text: $password).onSubmit(submit)
            if wrong { Text("That password is incorrect.").font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Unlock", action: submit).keyboardShortcut(.defaultAction).disabled(password.isEmpty)
            }
        }
        .padding()
        .frame(width: 300)
    }

    private func submit() {
        if unlock(password) { dismiss() } else { wrong = true }
    }
}

// MARK: - Configure

private struct ConfigurePanel: View {
    @Bindable var session: ConversionSession
    @Environment(AppState.self) private var app

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if let problem = session.engineProblem {
                    Section {
                        Banner(kind: .warning, message: "\(problem.localizedDescription)") {
                            HStack {
                                Button("Get LibreOffice…") { NSWorkspace.shared.open(LibreOfficeInfo.downloadURL) }
                                Button("Settings") { app.selection = .settings }
                            }
                        }
                    }
                }
                OptionsSections(kind: session.kind, options: $session.options, fileCount: session.files.count,
                                libreOffice: app.libreOffice)
                Section("Save To") {
                    DestinationPicker(session: session)
                }
            }
            .formStyle(.grouped)
            Divider()
            VStack(spacing: Theme.Spacing.s) {
                if let blocker = session.blocker, !session.files.isEmpty || session.engineProblem != nil {
                    Text(blocker).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button(action: convert) {
                    Label(convertTitle, systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(PrimaryButtonStyle(tint: session.kind.tint))
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(session.blocker != nil)
            }
            .padding(Theme.Spacing.l)
        }
    }

    private var convertTitle: String {
        let n = session.files.count
        if session.combinesImages { return "Combine \(n) Images into PDF" }
        return n > 1 ? "Convert \(n) Files" : "Convert"
    }

    private func convert() {
        if session.destination == nil {
            guard let folder = FilePanels.chooseFolder(prompt: "Save Here", message: "Choose where to save the converted files",
                                                       startingAt: app.settings.exportFolder) else { return }
            session.destination = .folder(folder)
            session.start()
            session.destination = nil // keep asking each time
        } else {
            session.start()
        }
    }
}

private struct DestinationPicker: View {
    @Bindable var session: ConversionSession
    @Environment(AppState.self) private var app

    private enum Choice: Hashable { case same, defaultFolder, custom, ask, choose }

    var body: some View {
        Picker("Location", selection: choice) {
            Text("Same folder as original").tag(Choice.same)
            Text("Default: \(FileManager.default.displayName(atPath: app.settings.exportFolder.path))").tag(Choice.defaultFolder)
            if case .folder(let url) = session.destination, url != app.settings.exportFolder {
                Text(FileManager.default.displayName(atPath: url.path)).tag(Choice.custom)
            }
            Text("Ask when converting").tag(Choice.ask)
            Divider()
            Text("Choose Folder…").tag(Choice.choose)
        }
        if case .folder(let url) = session.destination {
            LabeledContent("Folder") {
                Text(Format.path(url)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .help(url.path)
            }
        }
        Text("Existing files are never overwritten. Multi-file results go in their own folder.")
            .font(.caption).foregroundStyle(.secondary)
    }

    private var choice: Binding<Choice> {
        Binding(get: {
            switch session.destination {
            case .none: return .ask
            case .sameAsOriginal: return .same
            case .folder(let url): return url == app.settings.exportFolder ? .defaultFolder : .custom
            }
        }, set: { newValue in
            switch newValue {
            case .same: session.destination = .sameAsOriginal
            case .defaultFolder: session.destination = .folder(app.settings.exportFolder)
            case .custom: break
            case .ask: session.destination = nil
            case .choose:
                if let folder = FilePanels.chooseFolder(prompt: "Choose", message: "Choose where to save the converted files") {
                    session.destination = .folder(folder)
                }
            }
        })
    }
}

// MARK: - Progress

private struct ProgressPanel: View {
    let session: ConversionSession

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            Text("Converting…").font(.title3.weight(.semibold))
            let done = session.files.filter { [.succeeded, .cancelled].contains($0.status) || $0.status.isFailed }.count
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: session.overallProgress)
                HStack {
                    Text("\(done) of \(session.files.count) files done").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text(Format.percent(session.overallProgress)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            Label("You can keep using the app. The conversion continues in the background.", systemImage: "info.circle")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if session.kind.analyzesPDFContent && session.options.ocr == .automatic
                && session.files.contains(where: { $0.textLayer == .scanned || $0.textLayer == .mixed }) {
                Label("Recognizing text on scanned pages takes longer.", systemImage: "text.viewfinder")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(role: .cancel, action: session.cancel) {
                Label("Cancel", systemImage: "stop.fill").frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .keyboardShortcut(".", modifiers: .command)
            .disabled(session.wasCancelled)
        }
        .padding(Theme.Spacing.l)
    }
}

// MARK: - Results

private struct ResultsPanel: View {
    let session: ConversionSession
    @Environment(AppState.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            HStack(spacing: Theme.Spacing.m) {
                Image(systemName: symbol).font(.system(size: 34)).foregroundStyle(color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3.weight(.semibold))
                    Text(subtitle).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !folders.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Saved in").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(folders, id: \.self) { folder in
                        Button { FilePanels.open(folder) } label: {
                            Label(Format.path(folder), systemImage: "folder.fill")
                                .lineLimit(1).truncationMode(.middle)
                        }
                        .buttonStyle(.link)
                        .help("Open \(folder.path)")
                    }
                }
            }
            if !session.allOutputs.isEmpty {
                HStack {
                    if session.allOutputs.count == 1 {
                        Button("Open") { FilePanels.open(session.allOutputs[0]) }
                    }
                    Button("Show in Finder") { FilePanels.reveal(session.allOutputs) }
                }
                .controlSize(.large)
            }
            Spacer()
            Button { app.open(session.kind) } label: {
                Label("Convert More Files", systemImage: "plus")
            }
            .buttonStyle(PrimaryButtonStyle(tint: session.kind.tint))
            Button { app.closeSession() } label: {
                Text("Choose Another Conversion").frame(maxWidth: .infinity)
            }
            .controlSize(.large)
        }
        .padding(Theme.Spacing.l)
    }

    private var folders: [URL] {
        var seen: [URL] = []
        for file in session.succeeded {
            guard let folder = file.outputs.first?.deletingLastPathComponent(), !seen.contains(folder) else { continue }
            seen.append(folder)
        }
        return seen
    }

    private var converted: Int { session.succeeded.count }
    private var failed: Int { session.failedCount }
    private var cancelled: Int { session.files.filter { $0.status == .cancelled }.count }

    private var title: String {
        if converted == 0 { return session.wasCancelled ? "Conversion Cancelled" : "Conversion Failed" }
        if failed > 0 || cancelled > 0 { return "Partly Converted" }
        return "Conversion Complete"
    }

    private var subtitle: String {
        var parts: [String] = []
        if converted > 0 { parts.append("\(converted) converted") }
        if failed > 0 { parts.append("\(failed) failed") }
        if cancelled > 0 { parts.append("\(cancelled) cancelled") }
        let summary = parts.joined(separator: ", ") + "."
        return failed > 0 ? summary + " See the list for the reason." : summary
    }

    private var symbol: String {
        converted == 0 ? (session.wasCancelled ? "stop.circle.fill" : "xmark.octagon.fill")
            : (failed + cancelled > 0 ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
    }

    private var color: Color {
        converted == 0 ? (session.wasCancelled ? .secondary : .red) : (failed + cancelled > 0 ? .orange : .green)
    }
}

extension QueuedFile.Status {
    var isFailed: Bool { if case .failed = self { return true }; return false }
}
