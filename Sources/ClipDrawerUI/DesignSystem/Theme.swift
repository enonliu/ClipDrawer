import AppKit
import SwiftUI

/// Design tokens. Views read colors, spacing and motion from here instead of using literals.
enum DS {
    enum Palette {
        /// Under a pane, and the fill of what floats on its own, such as the toolbar of a screenshot.
        static let panel = dynamic(light: 0xF6F9FA, dark: 0x232744)
        /// Floating groups of hover actions.
        static let popover = dynamic(light: 0xFFFFFF, dark: 0x434A70)
        static let text = dynamic(light: 0x101C25, dark: 0xFFFFFF)
        static let secondaryText = dynamic(light: 0x435663, dark: 0xC3C6D6)
        /// Details that should stay out of the way, such as timestamps.
        static let faintText = dynamic(light: 0x566874, dark: 0xA3A7BE)
        /// The single primary action of a screen.
        static let accent = dynamic(light: 0x14222C, dark: 0xFFFFFF)
        static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x1A1F3A)
        /// Favorites.
        static let amber = dynamic(light: 0xC27A00, dark: 0xFFC857)
        /// Text on an amber fill, dark in both themes to stay readable.
        static let onAmber = dynamic(light: 0x2A1D00, dark: 0x2A1D00)
        /// The time that is left while focusing.
        static let ring = dynamic(light: 0xE0703C, dark: 0xFFB27A)
        /// Breaks of the focus timer.
        static let rest = dynamic(light: 0x2FA36B, dark: 0x7AD3A3)
        static let field = overlay(light: 0.06, dark: 0.10)
        static let line = overlay(light: 0.10, dark: 0.10)
        /// Between the entries of a list.
        static let separator = overlay(light: 0.08, dark: 0.08)
        static let hover = overlay(light: 0.05, dark: 0.07)
        static let strongHover = overlay(light: 0.10, dark: 0.15)
        /// What is chosen out of a few, and the tile in front of an entry.
        static let chip = adaptive(light: NSColor(white: 1, alpha: 0.85), dark: NSColor(white: 1, alpha: 0.15))
        static let toast = dynamic(light: 0x14222C, dark: 0xF4F5FA)
        static let toastText = dynamic(light: 0xF6F9FA, dark: 0x1A1F3A)

        /// The tint of a pane, from its top to its bottom. The dunes shine through a little.
        static let paneTop = adaptive(light: NSColor(white: 1, alpha: 0.88), dark: rgb(0x272B4C, 0.82))
        static let paneBottom = adaptive(light: rgb(0xF4F7F9, 0.80), dark: rgb(0x15182F, 0.86))
        static let paneRim = adaptive(light: rgb(0x10222C, 0.13), dark: NSColor(white: 1, alpha: 0.17))
        /// Text right on the dunes, whose lower end is dark in both themes.
        static let onDunes = Color.white.opacity(0.85)
        /// The light caught by the upper edge of a pane.
        static let paneLight = adaptive(light: NSColor(white: 1, alpha: 1), dark: NSColor(white: 1, alpha: 0.42))
        static let paneShadow = adaptive(light: rgb(0x17394A, 0.26), dark: rgb(0x050714, 0.55))

        private static func dynamic(light: UInt32, dark: UInt32) -> Color {
            adaptive(light: rgb(light), dark: rgb(dark))
        }

        /// Ink over light surfaces, white over dark ones.
        private static func overlay(light: CGFloat, dark: CGFloat) -> Color {
            adaptive(light: rgb(0x10222C, light), dark: NSColor(white: 1, alpha: dark))
        }

        private static func adaptive(light: NSColor, dark: NSColor) -> Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            })
        }

        private static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
            NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: alpha
            )
        }
    }

    enum Radius {
        static let panel: CGFloat = 34
        static let pane: CGFloat = 26
        static let tray: CGFloat = 16
        static let row: CGFloat = 14
        static let picture: CGFloat = 14
        static let thumbnail: CGFloat = 12
        static let control: CGFloat = 10
    }

    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        /// Around the panes of a page, and between them.
        static let margin: CGFloat = 14
        static let gap: CGFloat = 12
        /// From the edge of a pane to its text. Rows reach further out by `rowInset`, so their highlight has room.
        static let pane: CGFloat = 22
        static let rowInset: CGFloat = 10
        /// Above and below what stands in a row.
        static let rowPadding: CGFloat = 10
        /// Between the first line of an entry and the smaller line that belongs to it.
        static let line: CGFloat = 5
        /// Between an entry and its tags, which have a ground of their own and need more room.
        static let tags: CGFloat = 9
        /// Above the title of a group within a list, and between that title and the first entry.
        static let groupAbove: CGFloat = 16
        static let groupBelow: CGFloat = 6
    }

    enum Size {
        static let header: CGFloat = 60
        /// The header while something is edited.
        static let toolbar: CGFloat = 44
        static let iconButton: CGFloat = 28
        static let appIcon: CGFloat = 28
        /// A copied picture in the history.
        static let picture = CGSize(width: 104, height: 60)
        static let historyRow: CGFloat = 60
        static let favoriteRow: CGFloat = 52
        static let noteRow: CGFloat = 64
        static let todoRow: CGFloat = 58
        /// The switch between the pages while the pointer is over it. What stands above it in the middle of a page is as wide.
        static let tabs = CGSize(width: 268, height: 28)
        /// The strip below the panes that holds the tabs.
        static let tabStrip: CGFloat = 38
    }

    enum Typeface {
        static let title = Font.system(size: 17, weight: .semibold)
        /// The title of a screen that edits something.
        static let toolbar = Font.system(size: 14, weight: .semibold)
        /// The first line of an entry in a list.
        static let entry = Font.system(size: 14.5)
        static let entryStrong = Font.system(size: 14.5, weight: .semibold)
        static let body = Font.system(size: 13)
        static let bodyStrong = Font.system(size: 13, weight: .semibold)
        static let section = Font.system(size: 12, weight: .semibold)
        static let caption = Font.system(size: 12)
        /// The quietest text there is, such as when a to-do was edited.
        static let timestamp = Font.system(size: 11)
    }

    enum Motion {
        static let hover = Animation.easeOut(duration: 0.12)
        /// An item arriving in a list, for example a new favorite.
        static let land = Animation.spring(response: 0.35, dampingFraction: 0.72)

        /// The marker that moves to the page being chosen.
        static let slide = Animation.spring(response: 0.38, dampingFraction: 0.78)
        /// One page giving way to the other.
        static let page = Animation.spring(response: 0.36, dampingFraction: 0.9)

        /// Returns `nil` when the person has asked the system to reduce motion.
        static func resolve(_ animation: Animation, reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : animation
        }
    }
}
