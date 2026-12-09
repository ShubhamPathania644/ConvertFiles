import SwiftUI
import ConversionEngine

struct RootView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        @Bindable var app = app
        NavigationSplitView {
            List(selection: $app.selection) {
                ForEach(SidebarItem.allCases) { item in
                    SidebarRow(item: item).tag(item)
                }
            }
            .listStyle(.sidebar)
            .safeAreaInset(edge: .top) {
                HStack(spacing: Theme.Spacing.s) {
                    AppLogo(size: 26)
                    Text("ConvertFiles").font(.headline)
                    Spacer()
                }
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.bottom, Theme.Spacing.s)
            }
            .safeAreaInset(edge: .bottom) {
                Label("Works offline. Files stay on this Mac.", systemImage: "lock.shield")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Theme.Spacing.l)
            }
            .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 280)
        } detail: {
            detail
                .frame(minWidth: 640, minHeight: 520)
                .background(Theme.windowBackground)
        }
        .confirmationDialog(pdfDialogTitle, isPresented: pendingPDFsPresented, titleVisibility: .visible) {
            ForEach(ConversionKind.kinds(.fromPDF)) { kind in
                Button(kind.target.title) {
                    let files = app.pendingPDFs
                    app.pendingPDFs = []
                    app.open(kind, files: files)
                }
            }
            Button("Cancel", role: .cancel) { app.pendingPDFs = [] }
        } message: {
            Text("Choose the format to convert to.")
        }
        .alert("ConvertFiles", isPresented: alertPresented) {
            Button("OK") { app.alert = nil }
        } message: {
            Text(app.alert ?? "")
        }
    }

    @ViewBuilder private var detail: some View {
        switch app.selection {
        case .home: HomeView()
        case .fromPDF: CategoryView(direction: .fromPDF)
        case .toPDF: CategoryView(direction: .toPDF)
        case .history: HistoryView()
        case .settings: SettingsView()
        }
    }

    private var pdfDialogTitle: String {
        app.pendingPDFs.count == 1 ? "Convert “\(app.pendingPDFs[0].lastPathComponent)” to…" : "Convert \(app.pendingPDFs.count) PDFs to…"
    }

    private var pendingPDFsPresented: Binding<Bool> {
        Binding(get: { !app.pendingPDFs.isEmpty }, set: { if !$0 { app.pendingPDFs = [] } })
    }

    private var alertPresented: Binding<Bool> {
        Binding(get: { app.alert != nil }, set: { if !$0 { app.alert = nil } })
    }
}

private struct SidebarRow: View {
    let item: SidebarItem
    @Environment(AppState.self) private var app

    var body: some View {
        HStack {
            Label(item.title, systemImage: item.symbol)
            Spacer()
            if let session = app.session, session.phase == .converting, item.direction == session.kind.direction {
                ProgressView(value: session.overallProgress)
                    .progressViewStyle(.circular)
                    .controlSize(.small)
                    .help("Converting — \(Format.percent(session.overallProgress))")
            } else if let session = app.session, session.phase == .finished, item.direction == session.kind.direction,
                      app.selection != item {
                Image(systemName: session.failedCount > 0 ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(session.failedCount > 0 ? .orange : .green)
                    .help(session.failedCount > 0 ? "Finished with errors" : "Finished")
            }
        }
    }
}
