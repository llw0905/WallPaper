import SwiftUI

/// Centralised visual constants.
///
/// Values are tuned for a content-first browsing app: generous whitespace,
/// restrained chrome, and a single accent used only for selection/actions.
enum Theme {
    // MARK: Spacing

    enum Spacing {
        static let grid: CGFloat = 18
        static let cardPadding: CGFloat = 10
        static let section: CGFloat = 22
        static let inline: CGFloat = 8
    }

    // MARK: Grid

    enum Grid {
        /// Tuned so three columns still fit when the detail pane is open on a
        /// 1240 pt window, and four fit when it is closed.
        static let minCardWidth: CGFloat = 210
        static let maxCardWidth: CGFloat = 340
        /// Uniform tile height. Wallhaven thumbnails are fixed-size boxes
        /// (432×243), so every card can be identical and the grid never jumps.
        static let imageHeight: CGFloat = 148
        static let cornerRadius: CGFloat = 12
    }

    // MARK: Typography

    enum Typography {
        static let cardTitle = Font.system(size: 11.5, weight: .medium).monospacedDigit()
        static let cardMeta = Font.system(size: 11).monospacedDigit()
        static let sectionTitle = Font.system(size: 11, weight: .semibold)
        static let detailTitle = Font.system(size: 17, weight: .semibold)
        static let detailMeta = Font.system(size: 12).monospacedDigit()
    }

    // MARK: Metrics

    enum Metrics {
        static let sidebarMinWidth: CGFloat = 208
        static let sidebarIdealWidth: CGFloat = 224
        static let detailPaneWidth: CGFloat = 320
        static let selectionBorder: CGFloat = 2.5
        static let thumbnailRetinaScale: Int = 2
    }
}

/// Accent colour used for selection and primary actions.
extension Color {
    /// A calm indigo that reads well on both light and dark materials.
    static let wallpaperAccent = Color(red: 0.36, green: 0.42, blue: 0.95)
}

/// Colour swatch parsing for the dominant-colour strip.
enum ColorSwatch {
    /// Parses `#RRGGBB` (with or without `#`) into a SwiftUI colour.
    static func color(from hex: String) -> Color? {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, let rgb = UInt32(value, radix: 16) else { return nil }
        return Color(
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255
        )
    }
}
