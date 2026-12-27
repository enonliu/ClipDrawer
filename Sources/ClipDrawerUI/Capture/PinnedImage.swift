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
        guard let image = NSImage(data: png) else { return }
        let pin = PinnedImage(image, frame: frame, copy: copy, save: save)
        open.append(pin)
        pin.panel.orderFrontRegardless()
    }

    private init(_ image: NSImage, frame: NSRect, copy: @escaping () -> Void, save: @escaping () -> Void) {
        panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.contentView = NSHostingView(rootView: PinnedImageView(image: image, copy: copy, save: save) { [weak self] in self?.close() })
        panel.setFrame(frame, display: true)
    }

    private func close() {
        panel.orderOut(nil)
        Self.open.removeAll { $0 === self }
    }
}

private struct PinnedImageView: View {
    let image: NSImage
    let copy: () -> Void
    let save: () -> Void
    let close: () -> Void
    @State private var hovering = false

    var body: some View {
        Image(nsImage: image).resizable()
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
                    .buttonStyle(.plain).padding(5).help("关闭").accessibilityLabel("关闭")
                }
            }
            .onHover { hovering = $0 }
            .contextMenu {
                Button("复制", action: copy)
                Button("保存为文件…", action: save)
                Divider()
                Button("关闭", action: close)
            }
            .accessibilityLabel("钉住的截图")
    }
}
