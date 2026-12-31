import AppKit
import SwiftUI

/// Design tokens. Views read colors, spacing and motion from here instead of using literals.
enum DS {
    enum Palette {
        /// One even ground behind everything. What is lit stands out from it, so nothing needs a box or a border.
        static let base = dynamic(light: 0xF9F8F5, dark: 0x060606)
        /// The ground of what floats on its own, such as the toolbar of a screenshot.
        static let panel = dynamic(light: 0xFFFFFF, dark: 0x141312)
        /// Actions that float over a picture.
        static let popover = dynamic(light: 0xFFFFFF, dark: 0x2A2827)
        static let text = dynamic(light: 0x1C1916, dark: 0xFBF8F2)
        static let secondaryText = dynamic(light: 0x4E4841, dark: 0xB9B5AE, strong: (0x2B2722, 0xE6E2DB))
        /// Details that should stay out of the way, such as timestamps. Still 4.5:1 where the light has moved on.
        static let faintText = dynamic(light: 0x5C554D, dark: 0x918D87, strong: (0x3A352F, 0xD2CEC7))
        /// The single primary action of a screen, and what is chosen out of a few.
        static let accent = dynamic(light: 0x1C1916, dark: 0xFBF8F2)
        static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x0B0B0B)
        /// Favorites, and nothing else.
        static let amber = dynamic(light: 0xB26E00, dark: 0xFFC65C, strong: (0x7F4E00, 0xFFC65C))
        /// Focusing, and nothing else: the ring of the timer, its light and the to-do being worked on.
        static let ring = dynamic(light: 0xD4581F, dark: 0xFF9C62)
        static let ringText = dynamic(light: 0xA8420F, dark: 0xFF9C62)
        static let ringWash = adaptive(light: rgb(0xFF9A5C, 0.17), dark: rgb(0xFF9C62, 0.15))
        /// Breaks of the focus timer.
        static let rest = dynamic(light: 0x2FA36B, dark: 0x7AD3A3)
        /// The four groups of to-dos, and what goes with them: a light each.
        static let inbox = dynamic(light: 0x2F6FD6, dark: 0x7FB2FF)
        static let today = dynamic(light: 0xD2405C, dark: 0xFF8B9C)
        static let waiting = dynamic(light: 0x0F8577, dark: 0x5FD3C4)
        static let later = dynamic(light: 0x6A52D6, dark: 0xB3A1FF)
        /// A choice that stands for everything.
        static let all = dynamic(light: 0x8A7A64, dark: 0xE9DFCF)
        static let cozy = dynamic(light: 0xC93D58, dark: 0xF58A9B)
        /// Screenshots and canvases.
        static let shot = dynamic(light: 0x2F9E58, dark: 0x54C278)
        /// What a canvas lies on.
        static let stage = dynamic(light: 0xF1EFEA, dark: 0x0D0D0D)
        static let overdue = dynamic(light: 0xC22F22, dark: 0xFF7A70)
        static let field = overlay(light: 0.05, dark: 0.075, strong: (0.14, 0.20))
        static let line = overlay(light: 0.09, dark: 0.10, strong: (0.60, 0.55))
        /// Between the entries of a list.
        static let separator = overlay(light: 0.07, dark: 0.07, strong: (0.45, 0.40))
        /// Between the columns of a page. A little stronger than in a list, which it has to hold together.
        static let divider = overlay(light: 0.12, dark: 0.15, strong: (0.65, 0.60))
        static let hover = overlay(light: 0.045, dark: 0.07, strong: (0.12, 0.17))
        static let strongHover = overlay(light: 0.08, dark: 0.12, strong: (0.20, 0.27))
        /// A button that should be seen without being the main one.
        static let chip = overlay(light: 0.09, dark: 0.15, strong: (0.22, 0.30))
        static let toast = dynamic(light: 0x1C1916, dark: 0xFBF8F2)
        static let toastText = dynamic(light: 0xFFFFFF, dark: 0x0B0B0B)

        /// For tests and pictures, as an appearance of increased contrast cannot be asked for by its name.
        nonisolated(unsafe) static var isStrong = false

        /// `strong` is for people who have macOS increase the contrast.
        private static func dynamic(light: UInt32, dark: UInt32, strong: (light: UInt32, dark: UInt32)? = nil) -> Color {
            adaptive(light: rgb(light), dark: rgb(dark), strong: strong.map { (rgb($0.light), rgb($0.dark)) })
        }

        /// Warm ink over light surfaces, warm white over dark ones.
        private static func overlay(light: CGFloat, dark: CGFloat, strong: (light: CGFloat, dark: CGFloat)) -> Color {
            adaptive(light: rgb(0x5A3A14, light), dark: rgb(0xFFF6E6, dark), strong: (rgb(0x5A3A14, strong.light), rgb(0xFFF6E6, strong.dark)))
        }

        private static func adaptive(light: NSColor, dark: NSColor, strong: (light: NSColor, dark: NSColor)? = nil) -> Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                let name = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
                let isDark = name == .darkAqua || name == .accessibilityHighContrastDarkAqua
                // An appearance that was chosen in the settings may not tell.
                guard let strong, name == .accessibilityHighContrastAqua || name == .accessibilityHighContrastDarkAqua
                    || isStrong || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast else { return isDark ? dark : light }
                return isDark ? strong.dark : strong.light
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
        static let panel: CGFloat = 32
        /// A message that floats on its own.
        static let notice: CGFloat = 24
        /// Rows, pictures, tiles and fields.
        static let row: CGFloat = 14
        /// The tiles of the sounds and the groups of to-dos.
        static let tile: CGFloat = 16
        /// Small things: a thumbnail in a row, a button under the pointer.
        static let control: CGFloat = 8
    }

    /// Every distance is one of these: 4, 8, 12, 16, 20 or 28.
    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        /// Around the columns of a page, and between them. The space between them has a faint line in its middle.
        static let margin: CGFloat = 12
        static let gap: CGFloat = 20
        /// From the edge of a column to its text, whether that is a title, a choice or an entry.
        static let pane: CGFloat = 28
        /// From the edge of a column to the highlight of a row or a choice, and from there to the text.
        static let list: CGFloat = 12
        static let rowInset: CGFloat = 16
        /// Above and below what stands in a row.
        static let rowPadding: CGFloat = 12
        /// Between the first line of an entry and the smaller line that belongs to it.
        static let line: CGFloat = 4
        /// Between an entry and its tags, which have a ground of their own and need more room.
        static let tags: CGFloat = 8
        /// Above the title of a group within a list, and between that title and the first entry.
        static let groupAbove: CGFloat = 16
        static let groupBelow: CGFloat = 4
    }

    enum Size {
        static let header: CGFloat = 56
        /// The header while something is edited.
        static let toolbar: CGFloat = 44
        static let iconButton: CGFloat = 28
        static let appIcon: CGFloat = 28
        /// A copied picture in the history.
        static let picture = CGSize(width: 104, height: 64)
        static let historyRow: CGFloat = 68
        static let favoriteRow: CGFloat = 44
        static let noteRow: CGFloat = 68
        static let todoRow: CGFloat = 68
        /// The switch between the pages while the pointer is over it. What stands above it in the middle of a page is as wide.
        static let tabs = CGSize(width: 268, height: 28)
        /// The strip below the panes that holds the tabs.
        static let tabStrip: CGFloat = 40
    }

    /// Four sizes. Only the time that is left is larger.
    enum Typeface {
        static let title = Font.system(size: 20, weight: .bold)
        /// The title of a screen that edits something.
        static let toolbar = Font.system(size: 14, weight: .semibold)
        /// The first line of an entry in a list.
        static let entry = Font.system(size: 14)
        static let entryStrong = Font.system(size: 14, weight: .semibold)
        /// Buttons and choices.
        static let body = Font.system(size: 13)
        static let bodyStrong = Font.system(size: 13, weight: .semibold)
        /// What belongs to an entry, tags, and the titles of groups.
        static let caption = Font.system(size: 12)
        static let section = Font.system(size: 12, weight: .semibold)
    }

    /// Four lengths and one curve: quick to start, soft to stop, and never beyond its end.
    enum Motion {
        static let curve = (x1: 0.2, y1: 0.9, x2: 0.25, y2: 1.0)

        /// Highlights and confirmations.
        static let hover = eased(0.14)
        /// Things that move, open or make room.
        static let move = eased(0.24)
        /// One page giving way to the other, and the light moving on.
        static let page = eased(0.32)
        /// The drawer coming down.
        static let drop = 0.42
        private static func eased(_ duration: Double) -> Animation {
            .timingCurve(curve.x1, curve.y1, curve.x2, curve.y2, duration: duration)
        }

        /// Returns `nil` when the person has asked the system to reduce motion.
        static func resolve(_ animation: Animation, reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : animation
        }
    }
}

/// Shows the colors for increased contrast, for the interface snapshots.
public enum ContrastPreview {
    @MainActor public static var isIncreased: Bool {
        get { DS.Palette.isStrong }
        set { DS.Palette.isStrong = newValue }
    }
}
