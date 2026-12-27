import AppKit
import ClipDrawerCore
import UniformTypeIdentifiers

extension UTType {
    /// Marks what is dragged out of the drawer, so that the drawer knows its own things when they are dropped back into it.
    static let clipDrawerItem = UTType(exportedAs: "com.enonliu.clipdrawer.item")
}

/// What other apps get when something is dragged into them.
extension AppModel {
    func drag(_ favorite: Favorite) -> NSItemProvider {
        switch favorite.kind {
        case .image: return drag(favorite.id, picture: imageURL(favorite), name: favorite.name.isEmpty ? L("图片", "Image") : favorite.name)
        case .text:
            func blob(_ ext: String) -> Data? { try? Data(contentsOf: folder.favorites.file(favorite.id, ext: ext)) }
            return drag(favorite.id, text: favorite.text ?? "", rtf: blob("rtf"), html: blob("html"))
        }
    }

    /// Copied files other than pictures are not dragged: the app that gets one might move it away.
    func canDrag(_ item: ClipItem) -> Bool { item.kind == .text || imageURL(item) != nil }

    func drag(_ item: ClipItem) -> NSItemProvider {
        if let url = imageURL(item) {
            return drag(item.id, picture: url, name: item.kind == .image ? L("图片", "Image") : url.deletingPathExtension().lastPathComponent)
        }
        return drag(item.id, text: storedText(of: item) ?? item.text ?? "", rtf: storedData(of: item, ext: "rtf"),
                    html: storedData(of: item, ext: "html"))
    }

    func drag(_ todo: Todo) -> NSItemProvider { drag(todo.id, text: todo.title, rtf: nil, html: nil) }

    private func drag(_ id: UUID, text: String, rtf: Data?, html: Data?) -> NSItemProvider {
        let provider = NSItemProvider()
        // The richest first: that is the order apps go by.
        if let rtf { provider.register(rtf, as: .rtf) }
        if let html { provider.register(html, as: .html) }
        provider.register(Data(text.utf8), as: .utf8PlainText)
        return began(id, provider)
    }

    /// As a file and as the picture itself. Web pages and chat apps take files, some editors only pictures.
    private func drag(_ id: UUID, picture: URL, name: String) -> NSItemProvider {
        let copy = DraggedFiles.copy(picture, name: name)
        let provider = NSItemProvider()
        // Only as a file, like the Finder does. As an `NSURL` it is a link too, and plain text fields insert that.
        if let copy { provider.register(copy.dataRepresentation, as: .fileURL) }
        provider.suggestedName = name
        let type = UTType(filenameExtension: picture.pathExtension) ?? .png
        provider.registerDataRepresentation(for: type, visibility: .all) { finish in
            do { finish(try Data(contentsOf: copy ?? picture, options: .mappedIfSafe), nil) } catch { finish(nil, error) }
            return nil
        }
        return began(id, provider)
    }

    private func began(_ id: UUID, _ provider: NSItemProvider) -> NSItemProvider {
        provider.register(Data(id.uuidString.utf8), as: .clipDrawerItem)
        dragged = id
        dragBegan()
        return provider
    }
}

private extension NSItemProvider {
    func register(_ data: Data, as type: UTType) {
        registerDataRepresentation(for: type, visibility: .all) { finish in
            finish(data, nil)
            return nil
        }
    }
}

/// Apps get a copy with a readable name, never the file ClipDrawer keeps: one of them might move or change it.
enum DraggedFiles {
    static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ClipDrawer-Drag", isDirectory: true)

    static func copy(_ file: URL, name: String) -> URL? {
        removeOld()
        let place = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let safe = name.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.newlines)).joined(separator: "-")
        let short = String(safe.prefix(60)), ext = file.pathExtension.isEmpty ? "png" : file.pathExtension
        let copy = place.appendingPathComponent((short.hasPrefix(".") ? L("图片\(short)", "Image\(short)") : short) + ".\(ext)")
        do {
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            // On the same disk this takes neither time nor space.
            try FileManager.default.copyItem(at: file, to: copy)
            return copy
        } catch {
            NSLog("ClipDrawer: could not copy a picture for dragging: \(error)")
            return nil
        }
    }

    /// A draft may need its file until it is sent, so they stay for a day.
    static func removeOld(before limit: Date = Date().addingTimeInterval(-86_400)) {
        let manager = FileManager.default
        for place in (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? [] {
            if let made = (try? place.resourceValues(forKeys: [.creationDateKey]))?.creationDate, made < limit {
                try? manager.removeItem(at: place)
            }
        }
    }
}
