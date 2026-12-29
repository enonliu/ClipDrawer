import AppKit
import ClipDrawerCore
import SwiftUI

/// A picture that stays above other windows until it is closed. Drag it anywhere.
@MainActor
final class PinnedImage {
    private static var open: [PinnedImage] = []
    private let panel: PinPanel

    static func closeAll() { for pin in open { pin.close() } }

    /// `frame` is in screen coordinates.
    static func show(_ png: Data, frame: NSRect, copy: @escaping () -> Void, save: @escaping () -> Void) {
        guard let picture = autoreleasepool(invoking: { ScreenPicture(png: png) }) else { return }
        let pin = PinnedImage(picture, frame: frame, copy: copy, save: save)
        open.append(pin)
        pin.panel.orderFrontRegardless()
    }

    private init(_ picture: ScreenPicture, frame: NSRect, copy: @escaping () -> Void, save: @escaping () -> Void) {
        panel = PinPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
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
        _ = panel.original
    }

    private func close() {
        panel.orderOut(nil)
        Self.open.removeAll { $0 === self }
        // Later, because this may be called from its button.
        DispatchQueue.main.async { [panel] in panel.contentView = nil }
        FreedMemory.returnSoon()
    }
}

/// Scrolling or pinching over the picture makes it larger or smaller around the pointer.
final class PinPanel: NSPanel {
    /// Its size on screen when it was taken.
    private(set) lazy var original = frame.size

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        // The momentum after a flick would go on far too long.
        case .scrollWheel where event.momentumPhase == []:
            let step = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 10
            zoom(by: exp(step * 0.004), around: NSEvent.mouseLocation)
        case .magnify: zoom(by: 1 + event.magnification, around: NSEvent.mouseLocation)
        case .scrollWheel: break
        default: super.sendEvent(event)
        }
    }

    func zoom(by factor: CGFloat, around point: NSPoint) {
        let shorter = min(original.width, original.height), smallest = min(max(0.2, 40 / shorter), 1)
        let now = frame.width / original.width, wanted = min(max(now * factor, smallest), 5)
        guard abs(wanted - now) > 0.0001 else { return }
        let change = wanted / now
        setFrame(NSRect(x: point.x - (point.x - frame.minX) * change, y: point.y - (point.y - frame.minY) * change,
                        width: original.width * wanted, height: original.height * wanted), display: true)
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
