import SwiftUI
import ConversionEngine

/// "PDF to Other Formats" / "Other Formats to PDF": pick a conversion, then work in it.
struct CategoryView: View {
    let direction: ConversionDirection
    @Environment(AppState.self) private var app

    var body: some View {
        if let session = app.session, session.kind.direction == direction {
            ConversionWorkspaceView(session: session)
                .id(session.id)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    HStack(spacing: Theme.Spacing.l) {
                        IconTile(symbol: direction.symbol, tint: direction.tint, size: 48)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(direction.title).font(.largeTitle.weight(.bold))
                            Text(direction.subtitle).font(.title3).foregroundStyle(.secondary)
                        }
                    }
                    if let session = app.session, session.phase == .converting {
                        Banner(kind: .info, message: "“\(session.kind.title)” is converting. You can choose a new conversion when it's done.") {
                            Button("Show Progress") { app.selection = .item(for: session.kind.direction) }
                        }
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 360), spacing: Theme.Spacing.l)],
                              alignment: .leading, spacing: Theme.Spacing.l) {
                        ForEach(ConversionKind.kinds(direction)) { ConversionCard(kind: $0) }
                    }
                    if direction == .toPDF && app.libreOffice == nil {
                        Banner(kind: .info, message: "Excel and PowerPoint conversion uses LibreOffice, a free office suite installed separately. Word files convert without it, with basic formatting.") {
                            Button("LibreOffice Settings…") { app.selection = .settings }
                        }
                    }
                }
                .padding(Theme.Spacing.page)
                .frame(maxWidth: 1100)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(direction.title)
        }
    }
}

struct ConversionCard: View {
    let kind: ConversionKind
    @Environment(AppState.self) private var app
    @State private var hovering = false

    var body: some View {
        Button { app.open(kind) } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                ConversionArrow(kind: kind, size: 32)
                Text(kind.title).font(.headline).foregroundStyle(.primary)
                Text(kind.subtitle)
                    .font(.callout).foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                EngineBadges(kind: kind, libreOffice: app.libreOffice)
                    .frame(minHeight: 16, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(kind.tint.opacity(hovering ? 0.55 : 0), lineWidth: 1.5)
            )
            .scaleEffect(hovering ? 1.01 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
        .accessibilityLabel(kind.title)
        .accessibilityHint(kind.subtitle)
    }
}
