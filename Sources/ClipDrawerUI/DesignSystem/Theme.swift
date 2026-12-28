import AppKit
import SwiftUI

/// Design tokens. Views read colors, spacing and motion from here instead of using literals.
enum DS {
    enum Palette {
        static let panel = dynamic(light: 0xE9EAED, dark: 0x1D1E21)
        /// The raised surface behind the text being edited.
        static let tray = dynamic(light: 0xFFFFFF, dark: 0x292A2E)
        /// Floating groups of hover actions.
        static let popover = dynamic(light: 0xFFFFFF, dark: 0x3A3B41)
        static let text = dynamic(light: 0x1B1C1F, dark: 0xF2F2F4)
        static let secondaryText = dynamic(light: 0x5A5D64, dark: 0xA9ABB2)
        /// Details that should stay out of the way, such as timestamps.
        static let faintText = dynamic(light: 0x686B72, dark: 0x85878F)
        /// Reserved for favorites and the single primary action of a screen.
        static let amber = dynamic(light: 0xC77F00, dark: 0xF6BC45)
        /// Text on an amber fill, dark in both themes to stay readable.
        static let onAmber = dynamic(light: 0x2A1D00, dark: 0x2A1D00)
        /// Breaks of the focus timer.
        static let rest = dynamic(light: 0x2FA36B, dark: 0x7AD3A3)
        static let field = overlay(light: 0.065, dark: 0.08)
        static let line = overlay(light: 0.09, dark: 0.09)
        /// Between the entries of a list. Fainter than the lines between columns.
        static let separator = overlay(light: 0.07, dark: 0.06)
        static let hover = overlay(light: 0.05, dark: 0.065)
        static let strongHover = overlay(light: 0.08, dark: 0.12)
        static let toast = dynamic(light: 0x26272B, dark: 0xF2F2F4)
        static let toastText = dynamic(light: 0xF5F5F6, dark: 0x1B1C1F)

        private static func dynamic(light: UInt32, dark: UInt32) -> Color {
            adaptive(light: rgb(light), dark: rgb(dark))
        }

        /// Black over light surfaces, white over dark ones.
        private static func overlay(light: CGFloat, dark: CGFloat) -> Color {
            adaptive(light: NSColor(white: 0, alpha: light), dark: NSColor(white: 1, alpha: dark))
        }

        private static func adaptive(light: NSColor, dark: NSColor) -> Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            })
        }

        private static func rgb(_ hex: UInt32) -> NSColor {
            NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        }
    }

    enum Radius {
        static let panel: CGFloat = 22
        static let tray: CGFloat = 16
        static let row: CGFloat = 12
        static let thumbnail: CGFloat = 8
        static let control: CGFloat = 8
    }

    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
    }

    enum Size {
        static let header: CGFloat = 44
        static let iconButton: CGFloat = 28
        static let appIcon: CGFloat = 28
        static let historyRow: CGFloat = 60
        static let favoriteRow: CGFloat = 32
        static let todoRow: CGFloat = 34
        static let thumbnail = CGSize(width: 104, height: 60)
    }

    enum Typeface {
        static let title = Font.system(size: 14, weight: .semibold)
        static let body = Font.system(size: 13)
        static let bodyStrong = Font.system(size: 13, weight: .semibold)
        static let section = Font.system(size: 12, weight: .semibold)
        static let caption = Font.system(size: 11.5)
        static let timestamp = Font.system(size: 10.5)
    }

    enum Motion {
        static let hover = Animation.easeOut(duration: 0.12)
        /// An item arriving in a list, for example a new favorite.
        static let land = Animation.spring(response: 0.35, dampingFraction: 0.72)

        /// Returns `nil` when the person has asked the system to reduce motion.
        static func resolve(_ animation: Animation, reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : animation
        }
    }
}
