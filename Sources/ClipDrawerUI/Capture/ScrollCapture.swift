import AppKit
import ClipDrawerCore
import ScreenCaptureKit
import SwiftUI

/// Watches a region while the person scrolls it, and joins what goes by into one tall picture.
@MainActor
final class ScrollCapture: ObservableObject {
    /// Of the finished picture, in pixels.
    @Published private(set) var size = CGSize.zero
    @Published private(set) var message = L("请慢慢向下滚动页面", "Scroll down the page slowly")
    @Published private(set) var isFinishing = false

    private let joiner = Joiner()
    private let scale: CGFloat
    /// How many pixels of the screen become one in the picture.
    private let reduction: CGFloat
    private var loop: Task<Void, Never>?

    init(scale: CGFloat, reduction: CGFloat) {
        self.scale = scale
        self.reduction = reduction
    }

    /// `takePicture` returns the region as it is now.
    func start(_ takePicture: @escaping @MainActor () async throws -> CGImage) {
        loop = Task { [weak self, joiner] in
            while !Task.isCancelled {
                do {
                    let image = try await takePicture()
                    let (outcome, size) = try await joiner.add(image)
                    guard !Task.isCancelled else { return }
                    self?.show(outcome, size)
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.message = L("截取失败：\(error.localizedDescription)", "Capture failed: \(error.localizedDescription)")
                }
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
    }

    private func show(_ outcome: ScrollStitcher.Outcome, _ size: CGSize) {
        self.size = CGSize(width: (size.width / reduction).rounded(), height: (size.height / reduction).rounded(.down))
        switch outcome {
        case .extended: message = L("继续滚动，截够后点完成", "Keep scrolling, then click Done")
        case .lost: message = L("滚动太快，请往回滚一点", "Too fast. Scroll back a little")
        case .full: message = L("已到最大长度，请点完成", "Longest size reached. Click Done")
        case .unchanged: break
        }
    }

    func stop() { loop?.cancel() }

    func finish() async -> ClipPayload? {
        isFinishing = true
        stop()
        return await joiner.payload(reducedBy: reduction, dpi: 72 * scale / reduction)
    }

    /// Does the pixel work off the main thread.
    private actor Joiner {
        private var stitcher: ScrollStitcher?

        func add(_ image: CGImage) throws -> (ScrollStitcher.Outcome, CGSize) {
            var outcome = ScrollStitcher.Outcome.unchanged
            if let frame = ScrollFrame(image) {
                if stitcher == nil {
                    // Larger pictures, over 160 MB once opened, are more than many apps can handle.
                    stitcher = try ScrollStitcher(first: frame, maxHeight: min(24_000, 40_000_000 / frame.width))
                } else {
                    outcome = stitcher!.add(frame)
                }
            }
            return (outcome, stitcher.map { CGSize(width: $0.width, height: $0.height) } ?? .zero)
        }

        /// Joined with every pixel of the screen, because pages scroll by half points too, and reduced at the end.
        func payload(reducedBy reduction: CGFloat, dpi: Double) -> ClipPayload? {
            guard let stitcher, let pixels = try? stitcher.pixels(), let provider = CGDataProvider(data: pixels as CFData),
                  let image = CGImage(width: stitcher.width, height: stitcher.height, bitsPerComponent: 8, bitsPerPixel: 32,
                                      bytesPerRow: stitcher.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
            else { return nil }
            return Images.reduced(image, by: reduction).flatMap { Images.payload(from: $0, dpi: dpi) }
        }
    }
}

extension ScrollFrame {
    init?(_ image: CGImage) {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        self.init(width: width, height: height, pixels: pixels)
    }
}

struct ScrollCaptureBar: View {
    @ObservedObject var capture: ScrollCapture
    var isForBoard = false
    let perform: (CaptureSession.Action) -> Void
    static let size = CGSize(width: 440, height: 44)

    var body: some View {
        HStack(spacing: 0) {
            Text(capture.isFinishing ? L("正在生成图片…", "Creating the image…") : capture.message).font(DS.Typeface.body).lineLimit(1)
            Spacer(minLength: 8)
            Text(verbatim: "\(Int(capture.size.width)) × \(Int(capture.size.height))")
                .font(DS.Typeface.caption.monospacedDigit()).foregroundStyle(DS.Palette.secondaryText)
                .padding(.trailing, 6)
            CaptureButton(symbol: "square.and.arrow.down", help: L("保存为文件", "Save to File")) { perform(.save) }
            CaptureButton(symbol: "xmark", help: L("取消（Esc）", "Cancel (Esc)"), tint: Color(red: 0.94, green: 0.36, blue: 0.34)) { perform(.cancel) }
            CaptureButton(symbol: "checkmark", help: isForBoard ? L("放进拼图", "Add to the Canvas") : L("完成并复制", "Done and Copy"), tint: CaptureView.frameColor) { perform(.done) }
        }
        .disabled(capture.isFinishing)
        .foregroundStyle(DS.Palette.text)
        .padding(.leading, 18).padding(.trailing, 10)
        .frame(width: Self.size.width, height: Self.size.height)
        .captureSurface()
        // Room for the shadow.
        .padding(14)
        .environment(\.colorScheme, .dark)
    }
}
