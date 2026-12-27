import AppKit
import CoreMedia
import CoreVideo
import ImageIO
import IOSurface

/// A picture in memory that the window server can show directly. A `CGImage` in a view is copied for that, sometimes
/// more than once, and a Retina screen takes up to 60 MB each time.
final class ScreenPicture {
    let surface: IOSurfaceRef
    let width: Int
    let height: Int
    /// Keeps ScreenCaptureKit from using the surface again for another picture.
    private var owner: CVPixelBuffer?

    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    /// `draw` gets a context whose origin is the bottom left corner. It has to fill all of it.
    init?(width: Int, height: Int, draw: (CGContext) -> Void) {
        let properties: [CFString: Any] = [kIOSurfaceWidth: width, kIOSurfaceHeight: height, kIOSurfaceBytesPerElement: 4,
                                           kIOSurfacePixelFormat: kCVPixelFormatType_32BGRA]
        guard width > 0, height > 0, let surface = IOSurfaceCreate(properties as CFDictionary) else { return nil }
        self.surface = surface
        self.width = width
        self.height = height
        setColorSpace()
        IOSurfaceLock(surface, [], nil)
        defer { IOSurfaceUnlock(surface, [], nil) }
        guard let context = CGContext(data: IOSurfaceGetBaseAddress(surface), width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: IOSurfaceGetBytesPerRow(surface), space: Self.space,
                                      // With alpha, or the layer could show through where it was not written.
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                          | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        draw(context)
        context.flush()
    }

    /// From ScreenCaptureKit, asked for in sRGB.
    init?(_ sample: CMSampleBuffer) {
        guard let buffer = CMSampleBufferGetImageBuffer(sample),
              CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA,
              let surface = CVPixelBufferGetIOSurface(buffer)?.takeUnretainedValue() else { return nil }
        self.surface = surface
        width = CVPixelBufferGetWidth(buffer)
        height = CVPixelBufferGetHeight(buffer)
        owner = buffer
        setColorSpace()
    }

    /// Opens a PNG without keeping a decoded copy anywhere else.
    convenience init?(png: Data) {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(png as CFData, options),
              let image = CGImageSourceCreateImageAtIndex(source, 0, options) else { return nil }
        self.init(image)
    }

    convenience init?(_ image: CGImage) {
        self.init(width: image.width, height: image.height) {
            $0.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
    }

    private func setColorSpace() {
        if let list = Self.space.copyPropertyList() { IOSurfaceSetValue(surface, kIOSurfaceColorSpace, list) }
    }

    /// The same memory, not a copy. The picture lives as long as the image does.
    func image() -> CGImage? {
        IOSurfaceLock(surface, .readOnly, nil)
        let info = Unmanaged.passRetained(self)
        let bytesPerRow = IOSurfaceGetBytesPerRow(surface)
        guard let provider = CGDataProvider(dataInfo: info.toOpaque(), data: IOSurfaceGetBaseAddress(surface),
                                            size: bytesPerRow * height, releaseData: { info, _, _ in
            guard let info else { return }
            let picture = Unmanaged<ScreenPicture>.fromOpaque(info).takeRetainedValue()
            IOSurfaceUnlock(picture.surface, .readOnly, nil)
        }) else {
            IOSurfaceUnlock(surface, .readOnly, nil)
            info.release()
            return nil
        }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bytesPerRow,
                       space: Self.space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue
                                                                        | CGBitmapInfo.byteOrder32Little.rawValue), provider: provider,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

/// Shows a picture behind `content`, straight from its own memory.
final class PictureView: NSView {
    let content: NSView
    var picture: ScreenPicture? { didSet { layer?.contents = picture?.surface } }

    init(_ picture: ScreenPicture, content: NSView) {
        self.picture = picture
        self.content = content
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layerContentsPlacement = .scaleAxesIndependently
        content.autoresizingMask = [.width, .height]
        addSubview(content)
        needsDisplay = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.contents = picture?.surface }
}
