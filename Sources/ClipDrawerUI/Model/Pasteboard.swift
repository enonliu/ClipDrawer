import AppKit
import ClipDrawerCore
import Combine
import ImageIO
import UniformTypeIdentifiers

extension NSPasteboard.PasteboardType {
    /// Put on everything ClipDrawer copies itself, so the monitor does not record it as new.
    static let clipDrawer = NSPasteboard.PasteboardType("com.enonliu.clipdrawer.own")
}

/// What the pasteboard held at one moment. Images still need converting, off the main thread.
public enum RawClip: Sendable {
    case ready(ClipPayload)
    case image(Data)
    /// Being read by another process.
    case elsewhere(PictureReader)

    enum Outcome { case payload(ClipPayload), nothing, failed }

    static let maxRichBytes = 5_000_000

    /// Files first, because Finder also offers their names as text; text before images,
    /// because spreadsheets also offer a picture of the copied cells. The exception is an image
    /// copied in Safari, whose text is only its address.
    /// With the pasteboard's `change`, pictures are read in another process where possible.
    @MainActor
    static func read(_ pasteboard: NSPasteboard, change: Int? = nil) -> RawClip? {
        let offersImage = pasteboard.availableType(from: imageTypes) != nil
        let paths = files(on: pasteboard)
        if !paths.isEmpty {
            if offersImage, hidesPicture(paths, on: pasteboard) { return image(on: pasteboard, change: change) }
            return .ready(ClipPayload(paths: paths))
        }
        if let text = pasteboard.string(forType: .string), !text.isEmpty,
           !(offersImage && isAddress(text, of: pasteboard)) {
            func rich(_ type: NSPasteboard.PasteboardType) -> Data? {
                pasteboard.data(forType: type).flatMap { $0.count <= maxRichBytes ? $0 : nil }
            }
            return .ready(ClipPayload(text: text, rtf: rich(.rtf), html: rich(.html)))
        }
        return offersImage ? image(on: pasteboard, change: change) : nil
    }

    @MainActor
    static func files(on pasteboard: NSPasteboard) -> [String] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return (pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []).map(\.path)
    }

    /// A chat app may copy a picture as a file in its own folder, which only that app may read, with the picture beside it.
    /// What comes with an icon is from the Finder, and the picture is then only that icon.
    @MainActor
    private static func hidesPicture(_ paths: [String], on pasteboard: NSPasteboard) -> Bool {
        paths.count == 1 && PrivateFolders.contain(paths[0]) && Images.isImageFile(paths[0])
            && pasteboard.availableType(from: [.init("com.apple.icns")]) == nil
    }

    @MainActor
    private static func image(on pasteboard: NSPasteboard, change: Int?) -> RawClip? {
        if let change, let reader = PictureReader(pasteboard, change: change) { return .elsewhere(reader) }
        return picture(on: pasteboard).map { .image($0) }
    }

    private static let imageTypes: [NSPasteboard.PasteboardType] = [.png, .tiff, .init("public.jpeg"), .init("public.heic")]

    @MainActor
    static func picture(on pasteboard: NSPasteboard) -> Data? {
        for type in imageTypes {
            if let data = pasteboard.data(forType: type) { return data }
        }
        return nil
    }

    @MainActor
    private static func isAddress(_ text: String, of pasteboard: NSPasteboard) -> Bool {
        guard let url = pasteboard.string(forType: .URL) else { return false }
        func plain(_ s: String) -> String { s.removingPercentEncoding ?? s }
        return plain(text) == plain(url)
    }

    func payload() -> ClipPayload? {
        if case .payload(let payload) = outcome() { return payload }
        return nil
    }

    func outcome() -> Outcome {
        switch self {
        case .ready(let payload): return .payload(payload)
        case .image(let data): return Images.payload(from: data).map { .payload($0) } ?? .nothing
        case .elsewhere(let reader): return reader.outcome()
        }
    }
}

/// Works on files and compressed data, and keeps no decoded copies: a 4K picture is 33 MB once decoded.
enum Images {
    private static let options = [kCGImageSourceShouldCache: false] as CFDictionary

    static func payload(from data: Data) -> ClipPayload? {
        autoreleasepool {
            guard let source = CGImageSourceCreateWithData(data as CFData, options),
                  let (index, width, height) = largestImage(source) else { return nil }
            if CGImageSourceGetType(source) as String? == UTType.png.identifier {
                return ClipPayload(png: data, width: width, height: height)
            }
            // Keeps the pixel density and orientation of the original.
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)
            else { return nil }
            CGImageDestinationAddImageFromSource(destination, source, index, options)
            guard CGImageDestinationFinalize(destination) else { return nil }
            return ClipPayload(png: output as Data, width: width, height: height)
        }
    }

    /// A smaller copy. Rows that do not fill a whole new row are left off at the bottom.
    static func reduced(_ image: CGImage, by scale: CGFloat) -> CGImage? {
        guard scale != 1 else { return image }
        let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        let width = Int(size.width.rounded()), height = Int(size.height)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: CGFloat(height) - size.height, width: CGFloat(width), height: size.height))
        return context.makeImage()
    }

    static func payload(from image: CGImage, dpi: Double?) -> ClipPayload? {
        autoreleasepool {
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)
            else { return nil }
            let properties: [CFString: Any] = dpi.map { [kCGImagePropertyDPIWidth: $0, kCGImagePropertyDPIHeight: $0] } ?? [:]
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { return nil }
            return ClipPayload(png: output as Data, width: image.width, height: image.height)
        }
    }

    /// A copied TIFF often holds the same picture at normal and at Retina size.
    private static func largestImage(_ source: CGImageSource) -> (index: Int, width: Int, height: Int)? {
        (0..<CGImageSourceGetCount(source))
            .compactMap { index in info(source, index).map { (index, $0.width, $0.height) } }
            .max { $0.1 < $1.1 }
    }

    /// The stored size, and whether the picture lies on its side.
    private static func info(_ source: CGImageSource, _ index: Int = 0) -> (width: Int, height: Int, orientation: Int, dpi: Double?)? {
        guard let info = CGImageSourceCopyPropertiesAtIndex(source, index, options) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }
        return (width, height, info[kCGImagePropertyOrientation] as? Int ?? 1, info[kCGImagePropertyDPIWidth] as? Double)
    }

    static func isImageFile(_ path: String) -> Bool {
        UTType(filenameExtension: (path as NSString).pathExtension)?.conforms(to: .image) == true
    }

    /// In the layout the screen uses, so showing the picture needs no converted copy.
    static func context(width: Int, height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }

    /// As large as `PicturePeek` shows it. Of a very long picture this is the top, or the left end.
    static func large(_ url: URL, in room: CGSize, density: CGFloat) -> (image: CGImage, size: CGSize, isPart: Bool)? {
        autoreleasepool {
            guard room.width > 40, room.height > 40, let source = CGImageSourceCreateWithURL(url as CFURL, options), let info = info(source) else { return nil }
            let turned = info.orientation > 4
            let pixels = CGSize(width: turned ? info.height : info.width, height: turned ? info.width : info.height)
            let fit = PicturePeek.fit(pixels, in: room)
            guard let image = upright(source, maxPixels: Int((max(pixels.width, pixels.height) * min(fit.zoom * density, 1)).rounded(.up))) else { return nil }
            guard fit.isPart else { return (image, fit.size, false) }
            let part = CGFloat(image.width) / pixels.width / fit.zoom
            let shown = CGSize(width: min(fit.size.width * part, CGFloat(image.width)).rounded(), height: min(fit.size.height * part, CGFloat(image.height)).rounded())
            guard let context = context(width: Int(shown.width), height: Int(shown.height)) else { return nil }
            context.draw(image, in: CGRect(x: 0, y: shown.height - CGFloat(image.height), width: CGFloat(image.width), height: CGFloat(image.height)))
            return context.makeImage().map { ($0, fit.size, true) }
        }
    }

    /// The middle of a picture, just large enough to fill `size`, in pixels. Or all of it, to fit in there.
    static func thumbnail(_ url: URL, filling size: CGSize, showsAll: Bool = false) -> CGImage? {
        autoreleasepool {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, options), let info = info(source) else { return nil }
            let turned = info.orientation > 4
            let width = CGFloat(turned ? info.height : info.width), height = CGFloat(turned ? info.width : info.height)
            let across = size.width / width, down = size.height / height
            let scale = min(showsAll ? min(across, down) : max(across, down), 1)
            guard let small = upright(source, maxPixels: Int((max(width, height) * scale).rounded(.up))) else { return nil }
            // What is cropped away, most of a long screenshot, is not kept.
            let shown = CGSize(width: min(size.width, CGFloat(small.width)), height: min(size.height, CGFloat(small.height)))
            guard let context = context(width: Int(shown.width), height: Int(shown.height)) else { return nil }
            context.draw(small, in: CGRect(x: ((shown.width - CGFloat(small.width)) / 2).rounded(),
                                           y: ((shown.height - CGFloat(small.height)) / 2).rounded(),
                                           width: CGFloat(small.width), height: CGFloat(small.height)))
            return context.makeImage()
        }
    }

    private static func upright(_ source: CGImageSource, maxPixels: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceShouldCache: false,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(maxPixels, 1),
        ] as CFDictionary)
    }

    /// A picture kept compressed. It is decoded small to look at, and in full only for a moment.
    struct Compressed {
        /// Upright, in pixels.
        let size: CGSize
        let dpi: Double?
        private let source: CGImageSource
        private let orientation: Int

        init?(_ data: Data) {
            guard let source = CGImageSourceCreateWithData(data as CFData, options), let info = info(source) else { return nil }
            self.source = source
            orientation = info.orientation
            dpi = info.dpi
            size = orientation > 4 ? CGSize(width: info.height, height: info.width) : CGSize(width: info.width, height: info.height)
        }

        func preview(maxHeight: CGFloat) -> CGImage? {
            let scale = min(maxHeight / size.height, 1)
            return autoreleasepool { upright(source, maxPixels: Int((max(size.width, size.height) * scale).rounded(.up))) }
        }

        /// Decodes while it is drawn, unless it has to be turned first.
        func full() -> CGImage? {
            orientation == 1 ? CGImageSourceCreateImageAtIndex(source, 0, options)
                : upright(source, maxPixels: Int(max(size.width, size.height)))
        }
    }
}

/// Some older apps only accept TIFF. It is uncompressed, so it is made when an app asks for it.
private final class TIFFProvider: NSObject, NSPasteboardItemDataProvider {
    private let png: Data
    init(_ png: Data) { self.png = png }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        autoreleasepool {
            if let tiff = NSBitmapImageRep(data: png)?.tiffRepresentation { item.setData(tiff, forType: type) }
        }
    }
}

enum PasteboardWriter {
    @MainActor
    static func write(text: String, rtf: Data?, html: Data?, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        if let rtf { pasteboard.setData(rtf, forType: .rtf) }
        if let html { pasteboard.setData(html, forType: .html) }
        pasteboard.setString("", forType: .clipDrawer)
    }

    @MainActor
    static func write(png: Data, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        autoreleasepool {
            let item = NSPasteboardItem()
            item.setData(png, forType: .png)
            item.setString("", forType: .clipDrawer)
            item.setDataProvider(TIFFProvider(png), forTypes: [.tiff])
            pasteboard.writeObjects([item])
        }
    }

    @MainActor
    static func write(paths: [String], to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.writeObjects(paths.map { path in
            // Without being told, `URL` looks at the file to see whether it is a folder.
            (PrivateFolders.contain(path) ? URL(fileURLWithPath: path, isDirectory: false) : URL(fileURLWithPath: path)) as NSURL
        })
        pasteboard.addTypes([.clipDrawer], owner: nil)
        pasteboard.setString("", forType: .clipDrawer)
    }
}

/// macOS has no notification for copies, so the change counter is polled.
@MainActor
final class PasteboardMonitor {
    private let pasteboard: NSPasteboard
    private let onCopy: (ClipPayload) -> Void
    private var lastChange: Int
    private(set) var timer: Timer?
    private var screens: Set<AnyCancellable> = []
    /// After the other process failed, pictures are read in this one until then.
    private var readHereUntil = Date.distantPast
    private let converter = DispatchQueue(label: "clipdrawer.images", qos: .userInitiated)

    init(pasteboard: NSPasteboard, onCopy: @escaping (ClipPayload) -> Void) {
        self.pasteboard = pasteboard
        self.onCopy = onCopy
        lastChange = pasteboard.changeCount
    }

    func start() {
        // Nobody copies anything while the screens are off. What another device copied last is there when they come on again.
        let center = NSWorkspace.shared.notificationCenter
        center.publisher(for: NSWorkspace.screensDidSleepNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.pause() } }.store(in: &screens)
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            center.publisher(for: name).sink { [weak self] _ in MainActor.assumeIsolated { self?.poll() } }.store(in: &screens)
        }
        poll()
    }

    private func pause() {
        timer?.invalidate()
        timer = nil
    }

    private func poll() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            // Without events AppKit does not empty its own pool, and a copy elsewhere brings none.
            MainActor.assumeIsolated { autoreleasepool { self?.check() } }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func check() {
        guard pasteboard.changeCount != lastChange else { return }
        // Cleared, but the copying app has not written anything yet: look again at the next tick.
        guard pasteboard.types?.isEmpty == false else { return }
        lastChange = pasteboard.changeCount
        if pasteboard.types?.contains(.clipDrawer) == true { return }
        // The drawer takes the keyboard without becoming the frontmost app.
        let app = NSApplication.shared.keyWindow is DrawerPanel
            ? NSRunningApplication.current : NSWorkspace.shared.frontmostApplication
        let change = lastChange
        guard let raw = RawClip.read(pasteboard, change: Date() < readHereUntil ? nil : change) else { return }
        // Kept if the picture beside them turns out to be unreadable.
        let paths = RawClip.files(on: pasteboard)
        let bundleID = app?.bundleIdentifier, name = app?.localizedName
        // One serial queue keeps copies in the order they were made.
        converter.async { [weak self] in
            autoreleasepool {
                var payload: ClipPayload
                switch raw.outcome() {
                case .payload(let read): payload = read
                case .nothing:
                    guard !paths.isEmpty else { return }
                    payload = ClipPayload(paths: paths)
                case .failed:
                    DispatchQueue.main.async { self?.readAgain(change) }
                    return
                }
                payload.sourceBundleID = bundleID
                payload.sourceName = name
                let finished = payload
                DispatchQueue.main.async { autoreleasepool { self?.onCopy(finished) } }
            }
        }
    }

    /// The other process did not work, so this one reads pictures for a while, starting with the one just missed.
    private func readAgain(_ change: Int) {
        readHereUntil = Date().addingTimeInterval(600)
        guard change == lastChange else { return }
        lastChange = -1
        check()
    }
}
