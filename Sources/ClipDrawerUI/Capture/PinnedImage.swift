import AppKit
import ClipDrawerCore
import SwiftUI

/// A picture that stays above other windows until it is closed. Drag it anywhere.
@MainActor
final class PinnedImage {
    private static var open: [PinnedImage] = []
    private let panel: NSPanel

    static func closeAll() { for pin in open { pin.close() } }

    /// `frame` is in screen coordinates.
    static func show(_ png: Data, frame: NSRect, copy: @escaping () -> Void, save: @escaping () -> Void) {
        guard let picture = autoreleasepool(invoking: { ScreenPicture(png: png) }) else { return }
        let pin = PinnedImage(picture, frame: frame, copy: copy, save: save)
        open.append(pin)
        pin.panel.orderFrontRegardless()
    }

    private init(_ picture: ScreenPicture, frame: NSRect, copy: @escaping () -> Void, save: @escaping () -> Void) {
        panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        let host = NSHostingView(rootView: PinnedImageView(copy: copy, save: save) { [weak self] in self?.close() })
        host.sizingOptions = []
        panel.contentView = PictureView(picture, content: host)
        panel.setFrame(frame, display: true)
    }

    private func close() {
        panel.orderOut(nil)
        Self.open.removeAll { $0 === self }
        // Later, because this may be called from its button.
        DispatchQueue.main.async { [panel] in panel.contentView = nil }
        FreedMemory.returnSoon()
    }
}

private struct PinnedImageView: View {
    let copy: () -> Void
    let save: () -> Void
    let close: () -> Void
    @State private var hovering = false

    var body: some View {
        Color.clear.contentShape(Rectangle())
            .gesture(WindowDragGesture())
            // The first drag moves it too, whichever app is in use.
            .allowsWindowActivationEvents(true)
            .overlay(Rectangle().strokeBorder(.gray.opacity(0.5)))
            .overlay(alignment: .topTrailing) {
                if hovering {
                    Button(action: close) {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 22, height: 22).background(.black.opacity(0.6), in: Circle())
                    }
                    .buttonStyle(.plain).tip(L("关闭", "Close")).padding(5).accessibilityLabel(L("关闭", "Close"))
                }
            }
            .onHover { hovering = $0 }
            .contextMenu {
                Button(L("复制", "Copy"), action: copy)
                Button(L("保存为文件…", "Save to File…"), action: save)
                Divider()
                Button(L("关闭", "Close"), action: close)
            }
            .accessibilityLabel(L("钉住的截图", "Pinned screenshot"))
    }
}
