import AppKit
import ClipDrawerCore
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

    static let maxRichBytes = 5_000_000

    /// Files first, because Finder also offers their names as text; text before images,
    /// because spreadsheets also offer a picture of the copied cells. The exception is an image
    /// copied in Safari, whose text is only its address.
    @MainActor
    static func read(_ pasteboard: NSPasteboard) -> RawClip? {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL], !urls.isEmpty {
            return .ready(ClipPayload(paths: urls.map(\.path)))
        }
        let imageTypes: [NSPasteboard.PasteboardType] = [.png, .tiff, .init("public.jpeg"), .init("public.heic")]
        let offersImage = pasteboard.availableType(from: imageTypes) != nil
        if let text = pasteboard.string(forType: .string), !text.isEmpty,
           !(offersImage && isAddress(text, of: pasteboard)) {
            func rich(_ type: NSPasteboard.PasteboardType) -> Data? {
                pasteboard.data(forType: type).flatMap { $0.count <= maxRichBytes ? $0 : nil }
            }
            return .ready(ClipPayload(text: text, rtf: rich(.rtf), html: rich(.html)))
        }
        for type in imageTypes {
            if let data = pasteboard.data(forType: type) { return .image(data) }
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
        switch self {
        case .ready(let payload): return payload
        case .image(let data): return Images.payload(from: data)
        }
    }
}

enum Images {
    static func payload(from data: Data) -> ClipPayload? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let (index, image) = largestImage(source) else { return nil }
        if CGImageSourceGetType(source) as String? == UTType.png.identifier {
            return ClipPayload(png: data, width: image.width, height: image.height)
        }
        // Keeps the pixel density and orientation of the original.
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImageFromSource(destination, source, index, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return ClipPayload(png: output as Data, width: image.width, height: image.height)
    }

    static func payload(from image: CGImage, dpi: Double?) -> ClipPayload? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        let properties: [CFString: Any] = dpi.map { [kCGImagePropertyDPIWidth: $0, kCGImagePropertyDPIHeight: $0] } ?? [:]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return ClipPayload(png: output as Data, width: image.width, height: image.height)
    }

    /// A copied TIFF often holds the same picture at normal and at Retina size.
    private static func largestImage(_ source: CGImageSource) -> (Int, CGImage)? {
        (0..<CGImageSourceGetCount(source))
            .compactMap { index in CGImageSourceCreateImageAtIndex(source, index, nil).map { (index, $0) } }
            .max { $0.1.width < $1.1.width }
    }

    static func isImageFile(_ path: String) -> Bool {
        UTType(filenameExtension: (path as NSString).pathExtension)?.conforms(to: .image) == true
    }

    static func thumbnail(_ url: URL, maxPixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ] as CFDictionary)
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
        pasteboard.setData(png, forType: .png)
        // Some older apps only accept TIFF.
        if let tiff = NSImage(data: png)?.tiffRepresentation { pasteboard.setData(tiff, forType: .tiff) }
        pasteboard.setString("", forType: .clipDrawer)
    }

    @MainActor
    static func write(paths: [String], to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.writeObjects(paths.map { URL(fileURLWithPath: $0) as NSURL })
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
    private var timer: Timer?
    private let converter = DispatchQueue(label: "clipdrawer.images", qos: .userInitiated)

    init(pasteboard: NSPasteboard, onCopy: @escaping (ClipPayload) -> Void) {
        self.pasteboard = pasteboard
        self.onCopy = onCopy
        lastChange = pasteboard.changeCount
    }

    func start() {
        let timer = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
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
        guard let raw = RawClip.read(pasteboard) else { return }
        let bundleID = app?.bundleIdentifier, name = app?.localizedName
        // One serial queue keeps copies in the order they were made.
        converter.async { [weak self] in
            guard var payload = raw.payload() else { return }
            payload.sourceBundleID = bundleID
            payload.sourceName = name
            let finished = payload
            DispatchQueue.main.async { self?.onCopy(finished) }
        }
    }
}
