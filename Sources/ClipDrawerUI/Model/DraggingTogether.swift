import AppKit
import ClipDrawerCore
import SwiftUI
import UniformTypeIdentifiers

/// Several entries of the history in one drag. SwiftUI's own drag carries a single one before macOS 26.
@MainActor
final class DragTogether: NSObject {
    /// Apps may ask for a picture after the drop, so the last drag stays. By then it only knows where its files are.
    private static var last: DragTogether?

    /// One for each picture, or a single one for all texts.
    private(set) var items: [NSPasteboardItem] = []
    /// The texts that were picked along with pictures. Chat apps take the files of a drop and drop its text,
    /// so these go on the clipboard instead.
    private(set) var textsToPaste: [ClipItem] = []
    /// The pictures, by the place of their item.
    private var pictures: [URL] = []
    private var providers: [PictureProvider] = []
    private var ended: (Bool) -> Void = { _ in }

    init(_ entries: [ClipItem], model: AppModel) {
        super.init()
        let withPictures = entries.compactMap { entry in model.imageURL(entry).map { (entry, $0) } }, texts = entries.filter { $0.kind == .text }
        for (index, (entry, url)) in withPictures.enumerated() {
            let name = entry.kind == .image ? L("图片", "Image") + (withPictures.count > 1 ? " \(index + 1)" : "") : url.deletingPathExtension().lastPathComponent
            // What is gone is left out, and the rest still arrives.
            guard let copy = DraggedFiles.copy(url, name: name) else { continue }
            let item = NSPasteboardItem(), type = NSPasteboard.PasteboardType((UTType(filenameExtension: url.pathExtension) ?? .png).identifier)
            // As with a single picture: the file first, and never as text.
            item.setData(copy.dataRepresentation, forType: .fileURL)
            let provider = PictureProvider(copy)
            providers.append(provider)
            item.setDataProvider(provider, forTypes: [type])
            pictures.append(copy)
            items.append(item)
        }
        if !items.isEmpty {
            textsToPaste = texts
        } else if !texts.isEmpty {
            // Web pages only take the first of several texts, so they go as one.
            let content = model.content(of: texts), item = NSPasteboardItem()
            if let rtf = content.rtf { item.setData(rtf, forType: .rtf) }
            if let html = content.html { item.setData(html, forType: .html) }
            item.setString(content.text, forType: .string)
            items.append(item)
        }
    }

    /// Returns false when nothing is left to drag. `ended` tells whether an app took it.
    @discardableResult
    static func begin(_ entries: [ClipItem], model: AppModel, from view: NSView, with event: NSEvent, ended: @escaping (Bool) -> Void) -> Bool {
        let drag = DragTogether(entries, model: model)
        guard !drag.items.isEmpty else { return false }
        let texts = drag.textsToPaste
        drag.ended = { wasTaken in
            if wasTaken, !texts.isEmpty { model.copyToPaste(texts) }
            ended(wasTaken)
        }
        last = drag
        // None of the drawer's own entries is being moved.
        model.dragged = nil
        let session = view.beginDraggingSession(with: drag.draggingItems(at: view.convert(event.locationInWindow, from: nil)), event: event, source: drag)
        session.draggingFormation = .pile
        session.animatesToStartingPositionsOnCancelOrFail = false
        model.dragBegan()
        return true
    }

    private func draggingItems(at point: NSPoint) -> [NSDraggingItem] {
        items.enumerated().map { index, item in
            let dragging = NSDraggingItem(pasteboardWriter: item)
            var image: NSImage?
            // Only the top of the pile is seen, and making a picture small takes a moment.
            if index < min(3, pictures.count) {
                let size = DS.Size.picture
                image = Images.thumbnail(pictures[index], filling: CGSize(width: size.width * 2, height: size.height * 2))
                    .map { Self.rounded($0, size: size) }
            }
            let shown = image ?? Self.symbol(pictures.isEmpty ? "text.alignleft" : "photo")
            dragging.setDraggingFrame(NSRect(x: point.x - shown.size.width / 2, y: point.y - shown.size.height / 2, width: shown.size.width,
                                             height: shown.size.height), contents: shown)
            return dragging
        }
    }

    private static func rounded(_ picture: CGImage, size: CGSize) -> NSImage {
        NSImage(size: size, flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: DS.Radius.control, yRadius: DS.Radius.control).addClip()
            let width = CGFloat(picture.width), height = CGFloat(picture.height), scale = max(rect.width / width, rect.height / height)
            NSGraphicsContext.current?.cgContext.draw(picture, in: CGRect(x: rect.midX - width * scale / 2, y: rect.midY - height * scale / 2,
                                                                          width: width * scale, height: height * scale))
            return true
        }
    }

    private static func symbol(_ name: String) -> NSImage {
        let icon = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 17, weight: .regular))
        return NSImage(size: NSSize(width: 44, height: 44), flipped: false) { rect in
            NSColor(DS.Palette.popover).setFill()
            NSBezierPath(roundedRect: rect, xRadius: DS.Radius.control, yRadius: DS.Radius.control).fill()
            guard let icon else { return true }
            icon.draw(in: NSRect(x: rect.midX - icon.size.width / 2, y: rect.midY - icon.size.height / 2, width: icon.size.width, height: icon.size.height))
            return true
        }
    }
}

extension DragTogether: NSDraggingSource {
    /// Apps get copies. None of them may take the files away.
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }

    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        ended(!operation.isEmpty)
        ended = { _ in }
        items = []
    }
}

/// Reads a picture only when an app asks for the picture itself. Most take the file.
private final class PictureProvider: NSObject, NSPasteboardItemDataProvider {
    let file: URL

    init(_ file: URL) { self.file = file }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        if let data = try? Data(contentsOf: file, options: .mappedIfSafe) { item.setData(data, forType: type) }
    }
}

/// Lies over a picked entry. A click still picks, and a drag takes everything that is picked.
struct PickHandle: NSViewRepresentable {
    let click: (NSEvent.ModifierFlags) -> Void
    let drag: (NSView, NSEvent) -> Void

    func makeNSView(context: Context) -> PickHandleView { PickHandleView() }

    func updateNSView(_ view: PickHandleView, context: Context) {
        view.click = click
        view.drag = drag
    }
}

final class PickHandleView: NSView {
    var click: (NSEvent.ModifierFlags) -> Void = { _ in }
    var drag: (NSView, NSEvent) -> Void = { _, _ in }
    /// Where the button went down, until that became a drag.
    private var pressed: NSEvent?

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The menu of the entry lies below.
    override func hitTest(_ point: NSPoint) -> NSView? {
        if let event = NSApp.currentEvent, event.type == .rightMouseDown || event.type == .leftMouseDown && event.modifierFlags.contains(.control) { return nil }
        return super.hitTest(point)
    }

    override func mouseDown(with event: NSEvent) { pressed = event }

    override func mouseDragged(with event: NSEvent) {
        guard let pressed, hypot(event.locationInWindow.x - pressed.locationInWindow.x, event.locationInWindow.y - pressed.locationInWindow.y) > 3 else { return }
        self.pressed = nil
        drag(self, pressed)
    }

    override func mouseUp(with event: NSEvent) {
        guard let pressed else { return }
        self.pressed = nil
        if bounds.contains(convert(event.locationInWindow, from: nil)) { click(pressed.modifierFlags) }
    }
}
