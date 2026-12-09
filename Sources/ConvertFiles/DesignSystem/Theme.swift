import SwiftUI

/// Design tokens: spacing, radii, colours, and typography used across the app.
enum Theme {
    enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
        static let page: CGFloat = 32
    }

    enum Radius {
        static let small: CGFloat = 8
        static let card: CGFloat = 14
        static let large: CGFloat = 20
    }

    enum Palette {
        static let brand = Color(red: 0.91, green: 0.27, blue: 0.24)
        static let brandSecondary = Color(red: 0.98, green: 0.50, blue: 0.30)
        static let coral = Color(red: 0.93, green: 0.33, blue: 0.29)
        static let green = Color(red: 0.20, green: 0.68, blue: 0.43)
        static let amber = Color(red: 0.96, green: 0.62, blue: 0.10)
        static let blue = Color(red: 0.22, green: 0.50, blue: 0.95)
        static let purple = Color(red: 0.55, green: 0.36, blue: 0.93)
        static let slate = Color(red: 0.33, green: 0.42, blue: 0.53)
    }

    static let brandGradient = LinearGradient(
        colors: [Palette.brandSecondary, Palette.brand],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    /// Card surface that adapts to light and dark mode.
    static let cardBackground = Color(nsColor: .controlBackgroundColor)
    static let windowBackground = Color(nsColor: .windowBackgroundColor)
    static let subtleBorder = Color.primary.opacity(0.08)
    static let springy = Animation.spring(response: 0.32, dampingFraction: 0.82)
}

struct SectionHeader: View {
    let title: String
    var symbol: String?
    var trailing: AnyView?

    init(_ title: String, symbol: String? = nil, trailing: AnyView? = nil) {
        self.title = title
        self.symbol = symbol
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            if let symbol { Image(systemName: symbol).foregroundStyle(.secondary) }
            Text(title).font(.title3.weight(.semibold))
            Spacer()
            trailing
        }
    }
}
