import AppKit
import ImageIO

/// Small versions of pictures, no larger than they are shown.
actor Thumbnails {
    static let shared = Thumbnails()

    /// Enough for what a tall drawer shows at once, so opening it again is instant.
    private let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 4_000_000
        return cache
    }()

    /// One picture at a time: while it is made smaller, a 4K picture takes over 30 MB.
    func load(_ url: URL, filling size: CGSize, showsAll: Bool = false) -> CGImage? {
        let key = "\(Int(size.width))x\(Int(size.height))\(showsAll ? " all" : "") \(url.path)" as NSString
        if let image = cache.object(forKey: key) { return image }
        // Scrolled past in the meantime.
        guard !Task.isCancelled, let image = Images.thumbnail(url, filling: size, showsAll: showsAll) else { return nil }
        cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }

    /// Large enough to look at closely. It is not kept.
    func large(_ url: URL, in room: CGSize, density: CGFloat) -> (image: CGImage, size: CGSize, isPart: Bool)? {
        Task.isCancelled ? nil : Images.large(url, in: room, density: density)
    }

    func clear() { cache.removeAllObjects() }
}

/// App icons at the size the lists show them. An icon from the system carries every size up to 1024 pixels.
@MainActor
enum AppIcons {
    private static var icons: [String: CGImage] = [:]

    static func icon(_ bundleID: String) -> CGImage? {
        if let icon = icons[bundleID] { return icon }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let side = Int(DS.Size.appIcon * 2)
        let icon = autoreleasepool { () -> CGImage? in
            guard let context = Images.context(width: side, height: side) else { return nil }
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            NSWorkspace.shared.icon(forFile: url.path).draw(in: NSRect(x: 0, y: 0, width: side, height: side))
            return context.makeImage()
        }
        icons[bundleID] = icon
        return icon
    }
}
