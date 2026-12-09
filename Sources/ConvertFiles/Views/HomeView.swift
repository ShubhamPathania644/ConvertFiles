import SwiftUI
import ConversionEngine

struct HomeView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxl) {
                header
                DropZone(
                    title: "Drop files to convert",
                    subtitle: "PDFs, images, Word, Excel, PowerPoint, HTML, TXT, or RTF. Choose several at once to convert in a batch.",
                    choose: {
                        let urls = FilePanels.chooseFiles(types: FileIntake.allSupportedTypes)
                        app.receive(urls)
                    },
                    drop: { app.receive($0) }
                )
                HStack(alignment: .top, spacing: Theme.Spacing.l) {
                    CategoryCard(direction: .fromPDF)
                    CategoryCard(direction: .toPDF)
                }
                shortcuts
                recent
            }
            .padding(Theme.Spacing.page)
            .frame(maxWidth: 1000)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Home")
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.l) {
            AppLogo(size: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text("Welcome to ConvertFiles").font(.largeTitle.weight(.bold))
                Text("Convert PDFs to and from everyday formats — privately, on this Mac.")
                    .font(.title3).foregroundStyle(.secondary)
            }
        }
    }

    private var shortcutKinds: [ConversionKind] {
        let frequent = app.history.frequentKinds(limit: 4)
        let defaults: [ConversionKind] = [.pdfToWord, .pdfToJPG, .jpgToPDF, .wordToPDF]
        return Array((frequent + defaults.filter { !frequent.contains($0) }).prefix(4))
    }

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            SectionHeader(app.history.frequentKinds(limit: 1).isEmpty ? "Popular Conversions" : "Frequently Used",
                          symbol: "bolt")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: Theme.Spacing.m)], spacing: Theme.Spacing.m) {
                ForEach(shortcutKinds) { kind in
                    Button { app.open(kind) } label: {
                        HStack(spacing: Theme.Spacing.m) {
                            ConversionArrow(kind: kind, size: 24)
                            Text(kind.title).font(.callout.weight(.medium)).foregroundStyle(.primary)
                            Spacer(minLength: 0)
                        }
                        .cardStyle(padding: Theme.Spacing.m)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var recent: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            SectionHeader("Recent Conversions", symbol: "clock",
                          trailing: app.history.entries.isEmpty ? nil : AnyView(Button("Show All") { app.selection = .history }))
            if app.history.entries.isEmpty {
                Text(app.settings.keepHistory
                     ? "Your converted files will appear here."
                     : "History is turned off in Settings.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardStyle()
            } else {
                VStack(spacing: 0) {
                    ForEach(app.history.entries.prefix(5)) { entry in
                        HistoryRow(entry: entry)
                        if entry.id != app.history.entries.prefix(5).last?.id { Divider() }
                    }
                }
                .cardStyle(padding: Theme.Spacing.s)
            }
        }
    }
}

/// A big, distinct card for one conversion category, listing its formats.
struct CategoryCard: View {
    let direction: ConversionDirection
    @Environment(AppState.self) private var app
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(spacing: Theme.Spacing.m) {
                IconTile(symbol: direction.symbol, tint: direction.tint, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(direction.title).font(.title3.weight(.semibold))
                    Text("\(ConversionKind.kinds(direction).count) formats").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            Text(direction.subtitle).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            FlowLayout(spacing: 6) {
                ForEach(ConversionKind.kinds(direction)) { kind in
                    FormatChip(kind: kind) { app.open(kind) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.l)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(LinearGradient(colors: [direction.tint.opacity(0.10), direction.tint.opacity(0.03)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(direction.tint.opacity(hovering ? 0.6 : 0.25), lineWidth: 1.5)
        )
        .contentShape(Rectangle())
        .onTapGesture { app.selection = .item(for: direction) }
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(direction.title)
        .accessibilityAction { app.selection = .item(for: direction) }
    }
}
