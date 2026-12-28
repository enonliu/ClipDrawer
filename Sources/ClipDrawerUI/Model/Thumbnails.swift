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
    func load(_ url: URL, filling size: CGSize) -> CGImage? {
        let key = "\(Int(size.width))x\(Int(size.height)) \(url.path)" as NSString
        if let image = cache.object(forKey: key) { return image }
        // Scrolled past in the meantime.
        guard !Task.isCancelled, let image = Images.thumbnail(url, filling: size) else { return nil }
        cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }

    func clear() { cache.removeAllObjects() }
}
