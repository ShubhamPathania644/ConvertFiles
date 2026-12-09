import SwiftUI
import QuickLookThumbnailing
import ConversionEngine

// MARK: - Icons and logo

/// Rounded-square icon tile used for formats and categories.
struct IconTile: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 40

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(tint.gradient)
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.44, weight: .semibold))
                    .foregroundStyle(.white)
            )
            .shadow(color: tint.opacity(0.3), radius: 4, y: 2)
            .accessibilityHidden(true)
    }
}

/// The app icon, drawn from the same artwork as the Dock and Finder icon.
struct AppLogo: View {
    var size: CGFloat = 36

    var body: some View {
        Image(nsImage: AppIconArtwork.image(side: size, insetFraction: 0))
            .resizable()
            .frame(width: size, height: size)
            .shadow(color: Theme.Palette.brand.opacity(0.25), radius: size * 0.08, y: size * 0.03)
            .accessibilityLabel("ConvertFiles")
    }
}

/// "PDF → Word" pair of small format icons.
struct ConversionArrow: View {
    let kind: ConversionKind
    var size: CGFloat = 26

    var body: some View {
        HStack(spacing: 4) {
            IconTile(symbol: kind.source.symbol, tint: kind.source.tint, size: size)
            Image(systemName: "arrow.right").font(.system(size: size * 0.4, weight: .bold)).foregroundStyle(.tertiary)
            IconTile(symbol: kind.target.symbol, tint: kind.target.tint, size: size)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(kind.title)
    }
}

// MARK: - Badges and chips

struct Badge: View {
    let text: String
    var symbol: String?
    var tint: Color = .secondary

    var body: some View {
        HStack(spacing: 3) {
            if let symbol { Image(systemName: symbol) }
            Text(text)
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(tint)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(tint.opacity(0.12), in: Capsule())
        .fixedSize()
    }
}

/// Shows which engine a conversion relies on. Never claims more than is installed.
struct EngineBadges: View {
    let kind: ConversionKind
    let libreOffice: LibreOfficeEngine?

    var body: some View {
        HStack(spacing: 4) {
            if kind.requiresLibreOffice {
                if libreOffice == nil {
                    Badge(text: "Requires LibreOffice", symbol: "exclamationmark.triangle.fill", tint: .orange)
                        .help("Install LibreOffice (free) to enable this conversion. See Settings.")
                } else {
                    Badge(text: "LibreOffice", symbol: "checkmark.seal.fill", tint: Theme.Palette.green)
                }
            } else if kind.prefersLibreOffice {
                if libreOffice == nil {
                    Badge(text: "Basic engine", symbol: "info.circle", tint: .secondary)
                        .help("Without LibreOffice, Word files convert with macOS's built-in reader: text and basic formatting only.")
                } else {
                    Badge(text: "LibreOffice", symbol: "checkmark.seal.fill", tint: Theme.Palette.green)
                }
            }
            if kind.analyzesPDFContent {
                Badge(text: "OCR for scans", symbol: "text.viewfinder", tint: Theme.Palette.purple)
                    .help("Scanned pages are recognized on this Mac with Apple Vision.")
            }
        }
    }
}

/// Clickable format chip ("Word") that opens one conversion.
struct FormatChip: View {
    let kind: ConversionKind
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: kind.otherFormat.symbol).font(.caption)
                Text(kind.otherFormat.title).font(.callout.weight(.medium))
            }
            .foregroundStyle(hovering ? .white : kind.tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(kind.tint.opacity(hovering ? 1 : 0.12), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(kind.title)
        .accessibilityLabel(kind.title)
    }
}

/// Simple wrapping layout for chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0,
                      height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !rows[rows.count - 1].indices.isEmpty && rows[rows.count - 1].width + spacing + size.width > width {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows
    }
}

// MARK: - Buttons

/// Large, filled call-to-action button.
struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = Theme.Palette.brand
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.vertical, 10)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isEnabled ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(Color.secondary.opacity(0.35)))
            )
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Drop zone

struct DropZone: View {
    let title: String
    let subtitle: String
    var buttonTitle = "Choose Files"
    var tint: Color = Theme.Palette.brand
    var compact = false
    let choose: () -> Void
    let drop: ([URL]) -> Void
    @State private var targeted = false

    var body: some View {
        VStack(spacing: compact ? Theme.Spacing.m : Theme.Spacing.l) {
            Image(systemName: targeted ? "arrow.down.doc.fill" : "arrow.down.doc")
                .font(.system(size: compact ? 30 : 40, weight: .light))
                .foregroundStyle(tint)
                .symbolEffect(.bounce, value: targeted)
            VStack(spacing: Theme.Spacing.xs) {
                Text(title).font(compact ? .headline : .title3.weight(.semibold))
                Text(subtitle).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            Button(action: choose) {
                Label(buttonTitle, systemImage: "folder").frame(minWidth: 150)
            }
            .buttonStyle(PrimaryButtonStyle(tint: tint))
            .fixedSize()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, compact ? Theme.Spacing.xl : 36)
        .padding(.horizontal, Theme.Spacing.xl)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous)
                .fill(tint.opacity(targeted ? 0.12 : 0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous)
                .strokeBorder(tint.opacity(targeted ? 0.9 : 0.35), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
        )
        .animation(.easeOut(duration: 0.15), value: targeted)
        .dropDestination(for: URL.self) { urls, _ in
            drop(urls)
            return !urls.isEmpty
        } isTargeted: { targeted = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Drop zone. \(title)")
    }
}

// MARK: - Status

struct StepIndicator: View {
    let current: Int
    private let steps = ["Upload", "Configure", "Convert", "Export"]

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            ForEach(steps.indices, id: \.self) { index in
                HStack(spacing: 6) {
                    ZStack {
                        Circle().fill(index <= current ? Theme.Palette.brand : Color.secondary.opacity(0.2))
                        if index < current || (index == 3 && current == 3) {
                            Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                        } else {
                            Text("\(index + 1)").font(.system(size: 10, weight: .bold))
                                .foregroundStyle(index == current ? .white : .secondary)
                        }
                    }
                    .frame(width: 18, height: 18)
                    Text(steps[index])
                        .font(.caption.weight(index == current ? .semibold : .regular))
                        .foregroundStyle(index <= current ? .primary : .secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                if index < steps.count - 1 {
                    Rectangle().fill(index < current ? Theme.Palette.brand : Color.secondary.opacity(0.25))
                        .frame(width: 18, height: 1.5)
                }
            }
        }
        .animation(Theme.springy, value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(current + 1) of 4: \(steps[min(current, 3)])")
    }
}

struct Banner<Actions: View>: View {
    enum Kind { case error, warning, info }
    let kind: Kind
    let message: String
    var dismiss: (() -> Void)?
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.s) {
            Image(systemName: symbol).foregroundStyle(color)
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text(message).font(.callout).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                actions()
            }
            if let dismiss {
                Button(action: dismiss) { Image(systemName: "xmark").font(.caption.weight(.bold)) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Dismiss")
                    .accessibilityLabel("Dismiss")
            }
        }
        .padding(Theme.Spacing.m)
        .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).strokeBorder(color.opacity(0.3)))
    }

    private var symbol: String {
        switch kind {
        case .error: return "exclamationmark.octagon.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }

    private var color: Color {
        switch kind {
        case .error: return .red
        case .warning: return .orange
        case .info: return .blue
        }
    }
}

extension Banner where Actions == EmptyView {
    init(kind: Kind, message: String, dismiss: (() -> Void)? = nil) {
        self.init(kind: kind, message: message, dismiss: dismiss) { EmptyView() }
    }
}

// MARK: - Thumbnails

/// Finder-style thumbnail of any file (Quick Look), with a format icon while it loads.
struct FileThumbnail: View {
    let url: URL
    var format: DocumentFormat?
    var side: CGFloat = 40
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                    .shadow(color: .black.opacity(0.15), radius: 1.5, y: 1)
            } else if let format {
                IconTile(symbol: format.symbol, tint: format.tint, size: side * 0.8)
            } else {
                Image(systemName: "doc").font(.system(size: side * 0.5)).foregroundStyle(.secondary)
            }
        }
        .frame(width: side, height: side)
        .task(id: url) {
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: side, height: side),
                                                       scale: NSScreen.main?.backingScaleFactor ?? 2,
                                                       representationTypes: .thumbnail)
            image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        }
        .accessibilityHidden(true)
    }
}

extension View {
    /// Rounded card with hairline border and soft shadow.
    func cardStyle(padding: CGFloat = Theme.Spacing.l, radius: CGFloat = Theme.Radius.card) -> some View {
        self
            .padding(padding)
            .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.subtleBorder))
            .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
    }
}
