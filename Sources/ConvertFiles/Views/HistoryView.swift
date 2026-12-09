import SwiftUI
import ConversionEngine

struct HistoryView: View {
    @Environment(AppState.self) private var app
    @State private var selection = Set<HistoryEntry.ID>()
    @State private var search = ""
    @State private var confirmingClear = false

    private var entries: [HistoryEntry] {
        guard !search.isEmpty else { return app.history.entries }
        return app.history.entries.filter {
            $0.originalName.localizedCaseInsensitiveContains(search) || $0.kind.title.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        Group {
            if app.history.entries.isEmpty {
                ContentUnavailableView {
                    Label("No Recent Conversions", systemImage: "clock.arrow.circlepath")
                } description: {
                    Text(app.settings.keepHistory
                         ? "Files you convert will be listed here. Only names, formats, dates, and locations are kept — never file contents."
                         : "History is turned off in Settings.")
                }
            } else {
                table
            }
        }
        .navigationTitle("Recent Conversions")
        .searchable(text: $search, placement: .toolbar, prompt: "Search files")
        .toolbar {
            ToolbarItemGroup {
                Button { remove(selection) } label: { Label("Remove", systemImage: "minus.circle") }
                    .disabled(selection.isEmpty)
                    .help("Remove the selected entries from history (files are not deleted)")
                Button { confirmingClear = true } label: { Label("Clear History", systemImage: "trash") }
                    .disabled(app.history.entries.isEmpty)
                    .help("Clear all history (files are not deleted)")
            }
        }
        .confirmationDialog("Clear all conversion history?", isPresented: $confirmingClear) {
            Button("Clear History", role: .destructive) { app.history.clear(); selection = [] }
        } message: {
            Text("This removes the list only. Your original and converted files are not touched.")
        }
    }

    private var table: some View {
        Table(entries, selection: $selection) {
            TableColumn("File") { entry in
                HStack(spacing: Theme.Spacing.s) {
                    IconTile(symbol: entry.sourceFormat.symbol, tint: entry.sourceFormat.tint, size: 22)
                    Text(entry.originalName).lineLimit(1).truncationMode(.middle).help(entry.originalPath)
                }
            }
            .width(min: 180, ideal: 260)
            TableColumn("Conversion") { entry in
                Text("\(entry.sourceFormat.title) → \(entry.targetFormat.title)")
            }
            .width(min: 110, ideal: 140)
            TableColumn("Date") { entry in
                Text(entry.date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
            }
            .width(min: 120, ideal: 150)
            TableColumn("Status") { entry in
                StatusLabel(entry: entry)
            }
            .width(min: 90, ideal: 110)
            TableColumn("Saved In") { entry in
                if let folder = entry.outputFolder {
                    Text(Format.path(folder)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        .help(folder.path)
                } else {
                    Text(entry.message ?? "—").foregroundStyle(.secondary).lineLimit(1).help(entry.message ?? "")
                }
            }
        }
        .contextMenu(forSelectionType: HistoryEntry.ID.self) { ids in
            let chosen = app.history.entries.filter { ids.contains($0.id) }
            let outputs = chosen.flatMap(\.existingOutputs)
            Button("Open") { outputs.forEach(FilePanels.open) }.disabled(outputs.isEmpty)
            Button("Show in Finder") { FilePanels.reveal(outputs) }.disabled(outputs.isEmpty)
            Button("Show Original in Finder") {
                FilePanels.reveal(chosen.map { URL(fileURLWithPath: $0.originalPath) })
            }
            if chosen.count == 1, let kind = chosen.first?.kind {
                Button("Convert Another \(kind.source.title) to \(kind.target.title)…") { app.open(kind) }
            }
            Divider()
            Button("Remove from History") { remove(ids) }
        } primaryAction: { ids in
            app.history.entries.filter { ids.contains($0.id) }.flatMap(\.existingOutputs).forEach(FilePanels.open)
        }
        .onDeleteCommand { remove(selection) }
    }

    private func remove(_ ids: Set<HistoryEntry.ID>) {
        app.history.remove(ids)
        selection.subtract(ids)
    }
}

private struct StatusLabel: View {
    let entry: HistoryEntry

    var body: some View {
        if entry.status == .succeeded && entry.existingOutputs.isEmpty {
            Label("Moved or deleted", systemImage: "questionmark.folder").foregroundStyle(.secondary)
                .help("The converted file is no longer at its saved location.")
        } else {
            Label(entry.status.title, systemImage: symbol).foregroundStyle(color)
                .help(entry.message ?? entry.status.title)
        }
    }

    private var symbol: String {
        switch entry.status {
        case .succeeded: return "checkmark.circle.fill"
        case .failed: return "xmark.octagon.fill"
        case .cancelled: return "minus.circle"
        }
    }

    private var color: Color {
        switch entry.status {
        case .succeeded: return .green
        case .failed: return .red
        case .cancelled: return .secondary
        }
    }
}

/// Compact history row used on Home.
struct HistoryRow: View {
    let entry: HistoryEntry
    @Environment(AppState.self) private var app

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            IconTile(symbol: entry.targetFormat.symbol, tint: entry.targetFormat.tint, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.originalName).lineLimit(1).truncationMode(.middle)
                Text("\(entry.kind.title) · \(entry.date.formatted(.relative(presentation: .named)))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            StatusLabel(entry: entry).font(.caption).labelStyle(.iconOnly)
            let outputs = entry.existingOutputs
            Button("Open") { outputs.forEach(FilePanels.open) }.disabled(outputs.isEmpty)
            Button { FilePanels.reveal(outputs) } label: { Image(systemName: "folder") }
                .disabled(outputs.isEmpty).help("Show in Finder")
        }
        .controlSize(.small)
        .padding(.horizontal, Theme.Spacing.s)
        .padding(.vertical, 6)
    }
}
