import CoreGraphics
import Foundation

/// Where the windows are, so that a click can select one. Only frames are read: no titles, no pictures.
enum ScreenWindows {
    struct Entry {
        /// In points from the top left corner of the main screen.
        let frame: CGRect
        let layer: Int
        let alpha: CGFloat
    }

    /// Front to back.
    static func current() -> [Entry] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        return (list as? [[String: Any]] ?? []).compactMap { info in
            guard let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return Entry(frame: frame, layer: (info[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0,
                         alpha: (info[kCGWindowAlpha as String] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 1)
        }
    }

    /// The windows a click can select on a screen, in points from its top left corner. Of a window that reaches
    /// onto another screen, the part on this one. ClipDrawer's own are in the picture too, so without the canvas or the
    /// settings here a click on them would select what lies behind, often a window as large as the screen.
    static func selectable(_ entries: [Entry], on screen: CGRect) -> [CGRect] {
        entries.compactMap { entry in
            // From the Dock's layer up there are the Dock, the menu bar and the system's own, often invisible, windows.
            guard (0..<Int(CGWindowLevelForKey(.dockWindow))).contains(entry.layer), entry.alpha > 0.05
            else { return nil }
            let part = entry.frame.intersection(screen)
            guard !part.isNull, part.width >= 20, part.height >= 20 else { return nil }
            return part.offsetBy(dx: -screen.minX, dy: -screen.minY)
        }
    }
}
