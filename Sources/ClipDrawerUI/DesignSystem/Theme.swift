import AppKit
import SwiftUI

/// Design tokens. Views read colors, spacing and motion from here instead of using literals.
enum DS {
    enum Palette {
        /// Behind everything, and what keeps the dunes in the dark.
        static let base = dynamic(light: 0xEFE9E2, dark: 0x08080A)
        /// One step above it: the ground of what floats on its own, such as the toolbar of a screenshot.
        static let panel = dynamic(light: 0xFFFFFF, dark: 0x101012)
        /// The part of a page. It has no border, and stands out by being one step brighter.
        static let pane = adaptive(light: NSColor(white: 1, alpha: 0.96), dark: rgb(0x101012, 0.94))
        static let disc = adaptive(light: NSColor(white: 1, alpha: 0.90), dark: rgb(0x0B0B0D, 0.80))
        /// A row under the pointer, as a solid color to put its buttons on.
        static let hoveredRow = dynamic(light: 0xF7F6F5, dark: 0x1D1D1E)
        /// Actions that float over a picture.
        static let popover = dynamic(light: 0xFFFFFF, dark: 0x2A2827)
        static let text = dynamic(light: 0x1B1613, dark: 0xF8F6F4)
        static let secondaryText = dynamic(light: 0x5F5650, dark: 0xB7B2AE)
        /// Details that should stay out of the way, such as timestamps. Still 4.5:1 on every ground it is used on.
        static let faintText = dynamic(light: 0x70665F, dark: 0x8F8A87)
        /// The single primary action of a screen.
        static let accent = dynamic(light: 0x1B1613, dark: 0xF8F6F4)
        static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x0C0C0E)
        /// Favorites, and nothing else.
        static let amber = dynamic(light: 0xBD7500, dark: 0xFFC65C)
        /// Focusing, and nothing else: the ring of the timer and the to-do being worked on.
        static let ring = dynamic(light: 0xD9622C, dark: 0xFF9C62)
        static let ringText = dynamic(light: 0xA3441A, dark: 0xFF9C62)
        static let ringWash = adaptive(light: rgb(0xD9622C, 0.10), dark: rgb(0xFF9C62, 0.15))
        /// Breaks of the focus timer.
        static let rest = dynamic(light: 0x2FA36B, dark: 0x7AD3A3)
        static let field = overlay(light: 0.05, dark: 0.08)
        static let line = overlay(light: 0.09, dark: 0.10)
        /// Between the entries of a list.
        static let separator = overlay(light: 0.07, dark: 0.07)
        static let hover = overlay(light: 0.04, dark: 0.06)
        static let strongHover = overlay(light: 0.08, dark: 0.115)
        /// What is chosen out of a few.
        static let chip = overlay(light: 0.09, dark: 0.17)
        static let toast = dynamic(light: 0x1B1613, dark: 0xF8F6F4)
        static let toastText = dynamic(light: 0xFFFFFF, dark: 0x0C0C0E)
        /// Text right on the dunes.
        static let onDunes = dynamic(light: 0x2A1D15, dark: 0xFFFFFF)

        private static func dynamic(light: UInt32, dark: UInt32) -> Color {
            adaptive(light: rgb(light), dark: rgb(dark))
        }

        /// Warm ink over light surfaces, warm white over dark ones.
        private static func overlay(light: CGFloat, dark: CGFloat) -> Color {
            adaptive(light: rgb(0x3A2010, light), dark: rgb(0xFFF3E8, dark))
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
        static let panel: CGFloat = 32
        static let pane: CGFloat = 24
        /// Rows, pictures, tiles and fields.
        static let row: CGFloat = 12
        /// Small things: a thumbnail in a row, a button under the pointer.
        static let control: CGFloat = 8
    }

    /// Every distance is one of these: 4, 8, 12, 16 or 20.
    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        /// Around the panes of a page, and between them.
        static let margin: CGFloat = 12
        static let gap: CGFloat = 12
        /// From the edge of a pane to its text, whether that is a title, a choice or an entry.
        static let pane: CGFloat = 20
        /// From the edge of a pane to the highlight of a row or a choice, and from there to the text.
        static let list: CGFloat = 8
        static let rowInset: CGFloat = 12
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
        static let historyRow: CGFloat = 64
        static let favoriteRow: CGFloat = 44
        static let noteRow: CGFloat = 64
        static let todoRow: CGFloat = 60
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
        /// One page giving way to the other.
        static let page = eased(0.32)
        /// The drawer coming down.
        static let drop = 0.42
        /// The light behind the timer, which is meant to go unnoticed.
        static let light = Animation.easeInOut(duration: 0.9)

        private static func eased(_ duration: Double) -> Animation {
            .timingCurve(curve.x1, curve.y1, curve.x2, curve.y2, duration: duration)
        }

        /// Returns `nil` when the person has asked the system to reduce motion.
        static func resolve(_ animation: Animation, reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : animation
        }
    }
}
