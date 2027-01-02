import AppKit
import ClipDrawerCore
import SwiftUI

/// All state shown in the drawer. Views call its methods and never touch files themselves.
@MainActor
public final class AppModel: ObservableObject {
    @Published public private(set) var history: [ClipItem] = []
    @Published public private(set) var favorites: [Favorite] = [] { didSet { starred = Set(favorites.compactMap(\.fingerprint)) } }
    @Published public private(set) var tags: [FavoriteTag] = []
    @Published public private(set) var todos: [Todo] = []
    @Published public private(set) var notes: [Note] = []
    @Published public private(set) var editor: NoteEditor?
    /// Set while a history entry is being edited; it takes the place of the history list.
    @Published public private(set) var textEdit: TextEditSession?
    /// Set while an image is being annotated; it takes the place of the columns.
    @Published public private(set) var annotation: AnnotationSession?
    @Published public var errorMessage: String?
    /// The last step that can be taken back. The view decides how long to offer it.
    @Published public private(set) var undoable: Undoable?

    public let settings: AppSettings
    public let focus: FocusModel
    public var closeDrawer: () -> Void = {}
    public var openSettings: () -> Void = {}
    /// Puts a picture on the canvas. Returns false when it is none.
    var addToCanvas: (Data, UUID) -> Bool = { _, _ in false }
    /// What was last dragged from the drawer, to find it again when it is dropped inside.
    var dragged: UUID?
    var dragBegan: () -> Void = {}
    /// Texts that could not go along with a drag are on the clipboard.
    var textsWaitToBePasted: () -> Void = {}

    /// Of the favorites. Every row of the history asks for it.
    private var starred: Set<String> = []
    private let pasteboard: NSPasteboard
    private let historyStore: HistoryStore
    public private(set) var folder: DataFolder
    private var monitor: PasteboardMonitor?
    private var watcher: FolderWatcher?
    private let scanner = DispatchQueue(label: "clipdrawer.scan", qos: .userInitiated)
    private var generation = 0
    private var longTextQuery = ""
    private var longTextMatches: [String: Bool] = [:]
    private var scanning = false
    private var rescan = false

    public struct Undoable: Identifiable {
        public let id = UUID()
        public let message: String
        fileprivate let action: () -> Void
    }

    public struct NoteEditor: Equatable {
        public var filename: String
        public var text: String
        public var format: NoteFormat
        /// What the file held when last read or written by us.
        var saved: String
        var savedFormat: NoteFormat
        var isSaved: Bool { text == saved && format == savedFormat }

        init(_ note: Note) {
            filename = note.filename
            text = note.text
            format = note.format
            saved = note.text
            savedFormat = note.format
        }
    }

    public init(settings: AppSettings, supportDirectory: URL, pasteboard: NSPasteboard = .general, trash: Trash? = nil) throws {
        self.trash = trash ?? Trash(spare: supportDirectory.appendingPathComponent("Deleted", isDirectory: true))
        self.settings = settings
        focus = FocusModel(defaults: settings.defaults)
        self.pasteboard = pasteboard
        historyStore = try HistoryStore(directory: supportDirectory.appendingPathComponent("History", isDirectory: true),
                                        limit: settings.historyLimit)
        canvases = CanvasStore(directory: supportDirectory.appendingPathComponent("Canvases", isDirectory: true))
        localFolder = supportDirectory.appendingPathComponent("Data", isDirectory: true)
        let root = settings.dataFolderPath.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? localFolder
        do {
            folder = try DataFolder(root: root)
        } catch {
            // For example an external disk that is not connected: stay usable and say so.
            folder = try DataFolder(root: localFolder)
            errorMessage = L("打不开存储文件夹 \(root.path)，暂时使用本机文件夹。", "Couldn’t open the storage folder \(root.path). Using the folder on this Mac for now.")
        }
        history = historyStore.items
        switch historyStore.damage {
        case .repaired: warn(L("剪贴板历史的索引文件坏了，已用备份恢复，最近的一两条可能缺失。", "The index of the clipboard history was damaged. It was restored from its backup, and the latest one or two entries may be missing."))
        case .lost: warn(L("剪贴板历史的索引文件坏了，也没有可用的备份，历史从头开始记录。", "The index of the clipboard history was damaged and there was no usable backup, so the history starts anew."))
        case nil: break
        }
        // A synced folder may first have to download its files, so `start` reads that one in the background.
        if folder.root == localFolder { loadNow() }
        focus.soundsFailed = { [weak self] in
            self?.errorMessage = L("声音没能播放。请检查这台 Mac 的声音输出，再点一次播放。", "The sounds could not be played. Check the sound output of this Mac and press Play again.")
        }
        focus.roundFinished = { [weak self] todo in self?.updateTodo(todo) { $0.rounds = ($0.rounds ?? 0) + 1 } }
    }

    public let localFolder: URL
    let trash: Trash
    let canvases: CanvasStore

    public func start() {
        let monitor = PasteboardMonitor(pasteboard: pasteboard) { [weak self] payload in self?.record(payload) }
        monitor.start()
        self.monitor = monitor
        watch()
        reload()
    }

    private func watch() {
        watcher = FolderWatcher(url: folder.root) { [weak self] in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    /// Keeps what there is to say already.
    private func warn(_ message: String) { errorMessage = errorMessage.map { "\($0) \(message)" } ?? message }

    private func attempt(_ what: String, _ action: () throws -> Void) {
        do { try action() } catch { errorMessage = L("\(what)失败：\(error.localizedDescription)", "Couldn’t \(what): \(error.localizedDescription)") }
    }

    public func undo() {
        let step = undoable
        undoable = nil
        step?.action()
    }

    /// `id` guards against dismissing a newer step than the one whose time ran out.
    public func dismissUndo(_ id: UUID) {
        if undoable?.id == id { undoable = nil }
    }

    private func offerUndo(_ message: String, _ action: @escaping () -> Void) {
        undoable = Undoable(message: message, action: action)
    }

    // MARK: Loading the synced folder

    private struct Contents: Sendable {
        var favorites: [Favorite]
        var tags: [FavoriteTag]
        var todos: [Todo]
        var notes: [Note]

        static func scan(_ folder: DataFolder) -> Contents {
            for url in [folder.notes.url, folder.todos.url, folder.favorites.url, folder.tags.url] { SyncConflicts.resolve(in: url) }
            _ = try? folder.todos.adoptStrays()
            _ = try? folder.favorites.adoptStrays()
            try? folder.tags.mergeDuplicates()
            return Contents(favorites: folder.favorites.loadAll(), tags: folder.tags.loadAll(),
                            todos: folder.todos.loadAll(), notes: folder.notes.loadAll())
        }
    }

    private func loadNow() { apply(Contents.scan(folder)) }

    /// Reads in the background, because opening a file that iCloud has offloaded waits for the download.
    public func reload() {
        if scanning { rescan = true; return }
        scanning = true
        let folder = folder, started = generation
        scanner.async { [weak self] in
            let contents = Contents.scan(folder)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.finishScan(contents, started: started) }
            }
        }
    }

    private func finishScan(_ contents: Contents, started: Int) {
        scanning = false
        // Something was written meanwhile, so what was read may be out of date.
        let stale = started != generation
        if !stale { apply(contents) }
        if stale || rescan { rescan = false; reload() }
    }

    private func apply(_ contents: Contents) {
        if favorites != contents.favorites { favorites = contents.favorites }
        if tags != contents.tags { tags = contents.tags }
        if todos != contents.todos { todos = contents.todos }
        if notes != contents.notes { notes = contents.notes }
        // An open note without unsaved typing follows changes from the other Mac.
        if let editor, editor.isSaved,
           let note = notes.first(where: { $0.filename == editor.filename }),
           note.text != editor.text || note.format != editor.format {
            self.editor = NoteEditor(note)
        }
        promoteDueTodos()
    }

    // MARK: History

    public func record(_ payload: ClipPayload) {
        attempt(L("记录剪贴板", "record the clipboard")) { try historyStore.add(payload) }
        history = historyStore.items
        if payload.kind == .image || (payload.text?.utf8.count ?? 0) > 100_000 { FreedMemory.returnSoon() }
    }

    /// Keeps a screenshot like any copied picture, and copies it.
    func addScreenshot(_ payload: ClipPayload) {
        guard let png = payload.png else { return }
        keepScreenshot(payload)
        copyNewest(or: png)
    }

    /// Only keeps it. What was copied before stays on the clipboard.
    func keepScreenshot(_ payload: ClipPayload) {
        var payload = payload
        payload.sourceBundleID = "com.enonliu.clipdrawer"
        payload.sourceName = L("截图", "Screenshot")
        record(payload)
    }

    /// Keeps what was read from a screenshot like any copied text, and copies it.
    func addText(_ text: String) {
        var payload = ClipPayload(text: text)
        payload.sourceBundleID = "com.enonliu.clipdrawer"
        payload.sourceName = L("截图", "Screenshot")
        record(payload)
        PasteboardWriter.write(text: text, rtf: nil, html: nil, to: pasteboard)
    }

    /// A picture that was copied, or a file with one. nil when there is none.
    func copiedPicture() -> Data? {
        guard case .ready(let payload)? = RawClip.read(pasteboard) else { return RawClip.picture(on: pasteboard) }
        return payload.paths.first { Images.isImageFile($0) && !PrivateFolders.contain($0) }.flatMap { try? Data(contentsOf: URL(fileURLWithPath: $0)) }
    }

    /// Copies the picture just recorded from its file, so that it need not stay in memory.
    private func copyNewest(or png: Data) {
        let stored = history.first.flatMap { $0.kind == .image ? historyStore.data($0.id, ext: "png") : nil }
        PasteboardWriter.write(png: stored ?? png, to: pasteboard)
    }

    /// Entries of a category, or of all, that contain the query. Long texts are looked up in their files, once per query.
    func history(matching query: String, in category: ClipCategory? = nil) -> [ClipItem] {
        if query != longTextQuery {
            longTextQuery = query
            longTextMatches = [:]
        }
        return history.filter { item in
            if let category, item.category != category { return false }
            if item.matches(query) { return true }
            guard item.isCut == true else { return false }
            if let known = longTextMatches[item.fingerprint] { return known }
            let found = autoreleasepool {
                var whole = item
                whole.text = historyStore.text(of: item)
                return whole.matches(query)
            }
            longTextMatches[item.fingerprint] = found
            return found
        }
    }

    /// `plain` leaves out fonts, colors and links.
    public func copy(_ item: ClipItem, plain: Bool = false) {
        switch item.kind {
        case .text:
            guard let text = historyStore.text(of: item) else {
                errorMessage = L("找不到这段文字的文件。", "The file with this text is missing.")
                return
            }
            PasteboardWriter.write(text: text, rtf: plain ? nil : historyStore.data(item.id, ext: "rtf"),
                                   html: plain ? nil : historyStore.data(item.id, ext: "html"), to: pasteboard)
        case .image:
            guard let png = historyStore.data(item.id, ext: "png") else {
                errorMessage = L("找不到这张图片的文件。", "The file with this image is missing.")
                return
            }
            PasteboardWriter.write(png: png, to: pasteboard)
        case .files:
            guard item.paths.contains(where: { PrivateFolders.contain($0) || FileManager.default.fileExists(atPath: $0) }) else {
                errorMessage = item.paths.count > 1 ? L("这些文件已被移走或删除。", "These files have been moved or deleted.") : L("这个文件已被移走或删除。", "This file has been moved or deleted.")
                return
            }
            PasteboardWriter.write(paths: item.paths, to: pasteboard)
        }
        attempt(L("更新历史", "update the history")) { try historyStore.touch(item.id) }
        history = historyStore.items
        closeDrawer()
    }

    public func delete(_ item: ClipItem) {
        attempt(L("删除", "delete it")) {
            let removed = historyStore.snapshot(item.id)
            try historyStore.remove(item.id)
            guard let removed else { return }
            offerUndo(L("已删除", "Deleted")) { [weak self] in
                guard let self else { return }
                self.attempt(L("撤销", "undo that")) { try self.historyStore.restore(removed) }
                self.history = self.historyStore.items
            }
        }
        history = historyStore.items
    }

    public func clearHistory() {
        attempt(L("清空历史", "clear the history")) { try historyStore.removeAll() }
        history = historyStore.items
    }

    public func applyHistoryLimit() {
        attempt(L("调整历史条数", "change the history size")) { try historyStore.setLimit(settings.historyLimit) }
        history = historyStore.items
    }

    /// nil for a picture in another app's private folder, which macOS keeps others from reading.
    public func imageURL(_ item: ClipItem) -> URL? {
        switch item.kind {
        case .image: return historyStore.file(item.id, ext: "png")
        case .files: return item.paths.count == 1 && Images.isImageFile(item.paths[0]) && !PrivateFolders.contain(item.paths[0])
            ? URL(fileURLWithPath: item.paths[0]) : nil
        case .text: return nil
        }
    }

    /// Several texts become one without a format.
    func content(of texts: [ClipItem]) -> (text: String, rtf: Data?, html: Data?) {
        let only = texts.count == 1 ? texts.first : nil
        return (texts.map { historyStore.text(of: $0) ?? $0.text ?? "" }.joined(separator: "\n"),
                only.flatMap { historyStore.data($0.id, ext: "rtf") }, only.flatMap { historyStore.data($0.id, ext: "html") })
    }

    /// Puts texts on the clipboard after the pictures picked with them were dropped.
    func copyToPaste(_ texts: [ClipItem]) {
        let content = content(of: texts)
        PasteboardWriter.write(text: content.text, rtf: content.rtf, html: content.html, to: pasteboard)
        textsWaitToBePasted()
    }

    func storedText(of item: ClipItem) -> String? { historyStore.text(of: item) }
    func storedData(of item: ClipItem, ext: String) -> Data? { historyStore.data(item.id, ext: ext) }

    // MARK: Editing history entries

    public func edit(_ item: ClipItem) {
        finishTextEdit()
        guard item.kind == .text else { return }
        guard let text = historyStore.text(of: item) else {
            errorMessage = L("找不到这段文字的文件。", "The file with this text is missing.")
            return
        }
        textEdit = TextEditSession(item: item, content: RichText.load(
            text: text, rtf: historyStore.data(item.id, ext: "rtf"),
            html: historyStore.data(item.id, ext: "html")))
    }

    /// Saves and returns to the list. Nothing is written when nothing changed or no text is left.
    public func finishTextEdit() {
        guard let session = textEdit else { return }
        textEdit = nil
        guard session.isDirty else { return }
        let content = session.content
        guard !content.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        store(content, for: session.itemID)
    }

    public func finishTextEditAndCopy() {
        guard let id = textEdit?.itemID else { return }
        finishTextEdit()
        if let item = history.first(where: { $0.id == id }) { copy(item) }
    }

    public func restoreOriginalText() {
        guard let session = textEdit else { return }
        let edited = session.content, id = session.itemID
        attempt(L("恢复原文", "restore the original")) { try historyStore.restoreOriginal(id) }
        history = historyStore.items
        textEdit = nil
        guard let item = history.first(where: { $0.id == id }) else { return }
        edit(item)
        offerUndo(L("已恢复原文", "Original restored")) { [weak self] in
            guard let self else { return }
            self.store(edited, for: id)
            guard self.textEdit?.itemID == id, let item = self.history.first(where: { $0.id == id }) else { return }
            self.textEdit = nil
            self.edit(item)
        }
    }

    private func store(_ content: RichText.Content, for id: UUID) {
        attempt(L("保存编辑", "save the edit")) { try historyStore.edit(id, text: content.text, rtf: content.rtf, html: content.html) }
        history = historyStore.items
    }

    /// The newest entries with a picture, to choose from.
    var recentPictures: [ClipItem] { Array(history.lazy.filter { self.imageURL($0) != nil }.prefix(60)) }

    func picture(_ item: ClipItem) -> Data? { imageURL(item).flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) } }

    func combine(_ item: ClipItem) {
        guard let data = picture(item), addToCanvas(data, item.id) else {
            errorMessage = L("打不开这张图片。", "Couldn’t open this image.")
            return
        }
        closeDrawer()
    }

    public func annotate(_ item: ClipItem) {
        guard let url = imageURL(item), let session = AnnotationSession(
            item: item, url: url, maxHeight: max(settings.panelHeight, 480) * 2) else {
            errorMessage = L("打不开这张图片。", "Couldn’t open this image.")
            return
        }
        annotation = session
    }

    public func cancelAnnotation() {
        guard let session = annotation else { return }
        annotation = nil
        if !session.marks.isEmpty {
            offerUndo(L("已放弃标注", "Annotations discarded")) { [weak self] in self?.annotation = session }
        }
    }

    /// Adds the annotated picture as a new entry and copies it. The original entry stays.
    public func finishAnnotation() {
        guard let session = annotation else { return }
        session.commitText()
        guard !session.marks.isEmpty else { annotation = nil; return }
        guard var payload = session.export() else {
            errorMessage = L("生成标注图片失败。", "Couldn’t create the annotated image.")
            return
        }
        payload.sourceBundleID = session.item?.sourceBundleID
        payload.sourceName = session.item?.sourceName
        record(payload)
        copyNewest(or: payload.png!)
        annotation = nil
        guard let added = history.first else { return }
        offerUndo(L("已存为新记录，并已复制", "Saved as a new entry and copied")) { [weak self] in
            guard let self else { return }
            self.attempt(L("撤销", "undo that")) { try self.historyStore.remove(added.id) }
            self.history = self.historyStore.items
            self.annotation = session
        }
    }

    /// Typing is saved when the drawer closes. An unfinished annotation waits for the next opening.
    public func drawerWillClose() {
        saveNote()
        finishTextEdit()
    }

    /// The offer to undo holds on to what was deleted, and nobody can see it any more.
    func drawerWasUnloaded() { undoable = nil }

    // MARK: Favorites

    public func canFavorite(_ item: ClipItem) -> Bool { item.kind == .text || imageURL(item) != nil }

    public func isFavorite(_ item: ClipItem) -> Bool { starred.contains(item.fingerprint) }

    public func toggleFavorite(_ item: ClipItem) {
        let existing = favorites.filter { $0.fingerprint == item.fingerprint }
        if !existing.isEmpty {
            deleteFavorites(existing)
            return
        }
        attempt(L("收藏", "add it to Favorites")) {
            // The newest comes first, as in the history.
            let order = Ordering.position(before: favorites.first?.id, in: favorites, moving: nil)
            var blobs: [String: Data] = [:]
            var favorite = Favorite(kind: .text, text: historyStore.text(of: item), order: order, fingerprint: item.fingerprint)
            if let url = imageURL(item) {
                guard let payload = Images.payload(from: try Data(contentsOf: url, options: .mappedIfSafe)) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                favorite.kind = .image
                favorite.text = nil
                favorite.width = payload.width
                favorite.height = payload.height
                blobs["png"] = payload.png
            } else {
                blobs["rtf"] = historyStore.data(item.id, ext: "rtf")
                blobs["html"] = historyStore.data(item.id, ext: "html")
            }
            try folder.favorites.write(favorite, blobs: blobs)
            changed { favorites.insert(favorite, at: 0) }
            offerUndo(L("已收藏", "Added to Favorites")) { [weak self] in self?.remove(favorite) }
        }
    }

    public func copy(_ favorite: Favorite, plain: Bool = false) {
        func blob(_ ext: String) -> Data? { try? Data(contentsOf: folder.favorites.file(favorite.id, ext: ext), options: .mappedIfSafe) }
        switch favorite.kind {
        case .text:
            PasteboardWriter.write(text: favorite.text ?? "", rtf: plain ? nil : blob("rtf"), html: plain ? nil : blob("html"), to: pasteboard)
        case .image:
            guard let png = blob("png") else {
                errorMessage = L("这张图片还没有从 iCloud 下载完成，请稍后再试。", "This image is still downloading from iCloud. Try again later.")
                return
            }
            PasteboardWriter.write(png: png, to: pasteboard)
        }
        closeDrawer()
    }

    public func imageURL(_ favorite: Favorite) -> URL { folder.favorites.file(favorite.id, ext: "png") }

    public func rename(_ favorite: Favorite, to name: String) {
        updateFavorite(favorite.id) { $0.name = name.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    public func moveFavorite(_ id: UUID, onto target: UUID) {
        guard id != target, let moving = favorites.first(where: { $0.id == id }),
              favorites.contains(where: { $0.id == target && $0.kind == moving.kind }) else { return }
        let list = favorites.filter { $0.kind == moving.kind }
        for (id, order) in Ordering.changes(moving: id, onto: target, in: list) {
            updateFavorite(id) { $0.order = order }
        }
    }

    public func delete(_ favorite: Favorite) { deleteFavorites([favorite]) }

    /// One step, because syncing can leave several favorites of the same content.
    private func deleteFavorites(_ list: [Favorite]) {
        var removed: [(favorite: Favorite, blobs: [String: Data])] = []
        for favorite in list {
            var blobs: [String: Data] = [:]
            for ext in ["png", "rtf", "html"] {
                blobs[ext] = try? Data(contentsOf: folder.favorites.file(favorite.id, ext: ext), options: .mappedIfSafe)
            }
            if remove(favorite) { removed.append((favorite, blobs)) }
        }
        guard !removed.isEmpty else { return }
        offerUndo(L("已取消收藏", "Removed from Favorites")) { [weak self] in
            guard let self else { return }
            self.attempt(L("撤销", "undo that")) {
                for (favorite, blobs) in removed {
                    try self.folder.favorites.write(favorite, blobs: blobs)
                    self.changed { self.favorites = (self.favorites + [favorite]).sorted(by: Ordering.precedes) }
                }
            }
        }
    }

    @discardableResult
    private func remove(_ favorite: Favorite) -> Bool {
        var removed = false
        attempt(L("移除收藏", "remove the favorite")) {
            try folder.favorites.delete(favorite.id, using: { try trash.take($0) })
            changed { favorites.removeAll { $0.id == favorite.id } }
            removed = true
        }
        return removed
    }

    private func updateFavorite(_ id: UUID, _ change: (inout Favorite) -> Void) {
        update(id, in: \.favorites, of: folder.favorites, L("保存收藏", "save the favorite"), change)
    }

    // MARK: Tags of favorites

    /// The tags of every favorite that has any, in the order of the tags.
    var tagsByFavorite: [UUID: [FavoriteTag]] {
        var found: [UUID: [FavoriteTag]] = [:]
        for tag in tags { for id in tag.favorites { found[id, default: []].append(tag) } }
        return found
    }

    /// How many favorites have the tag. It may also list some that are gone.
    func count(of tag: FavoriteTag) -> Int { favorites.filter { tag.favorites.contains($0.id) }.count }

    public func tag(named name: String) -> FavoriteTag? {
        let name = FavoriteTag.cleanName(name)
        return tags.first { $0.isNamed(name) }
    }

    /// Adds the tag to the favorite too, when there is one. A tag that already has this name is used again.
    @discardableResult
    public func addTag(_ typed: String, to favorite: Favorite? = nil) -> FavoriteTag? {
        let name = FavoriteTag.cleanName(typed)
        guard !name.isEmpty else { return nil }
        if let known = tag(named: name) {
            if let favorite { setTag(known, on: favorite, true) }
            return tags.first { $0.id == known.id }
        }
        var added: FavoriteTag?
        attempt(L("添加标签", "add the tag")) {
            let tag = FavoriteTag(name: name, order: Ordering.position(before: nil, in: tags, moving: nil),
                                  favorites: favorite.map { [$0.id] } ?? [])
            try folder.tags.write(tag)
            changed { tags.append(tag) }
            added = tag
        }
        return added
    }

    public func setTag(_ tag: FavoriteTag, on favorite: Favorite, _ isTagged: Bool) {
        updateTag(tag.id) { $0.set(favorite.id, isTagged) }
    }

    public func rename(_ tag: FavoriteTag, to typed: String) {
        let name = FavoriteTag.cleanName(typed)
        guard !name.isEmpty else { return }
        if let other = tags.first(where: { $0.id != tag.id && $0.isNamed(name) }) {
            errorMessage = L("已经有标签“\(other.name)”了。", "There already is a tag “\(other.name)”.")
            return
        }
        updateTag(tag.id) { $0.name = name }
    }

    /// The favorites themselves stay.
    public func delete(_ tag: FavoriteTag) {
        guard let tag = tags.first(where: { $0.id == tag.id }) else { return }
        attempt(L("删除标签", "delete the tag")) {
            try folder.tags.delete(tag.id) { try FileManager.default.removeItem(at: $0) }
            changed { tags.removeAll { $0.id == tag.id } }
            offerUndo(L("已删除标签“\(tag.name)”", "Tag “\(tag.name)” deleted")) { [weak self] in
                guard let self else { return }
                self.attempt(L("撤销", "undo that")) {
                    try self.folder.tags.write(tag)
                    self.changed { self.tags = (self.tags + [tag]).sorted(by: Ordering.precedes) }
                }
            }
        }
    }

    private func updateTag(_ id: UUID, _ change: (inout FavoriteTag) -> Void) {
        update(id, in: \.tags, of: folder.tags, L("保存标签", "save the tag"), change)
    }

    // MARK: To-dos

    public var today: String { Day.string(Date()) }

    public func todos(in group: TodoGroup) -> [Todo] {
        todos.filter { $0.doneAt == nil && $0.group == group }
    }

    /// What is waiting to be done now: neither put off nor waiting for someone else.
    var openTodoCount: Int { todos.filter { $0.doneAt == nil && ($0.group == .inbox || $0.group == .today) }.count }

    public var doneTodos: [Todo] {
        todos.filter { $0.doneAt != nil }.sorted { $0.doneAt! > $1.doneAt! }
    }

    @discardableResult
    public func addTodo(_ text: String, to group: TodoGroup = .inbox) -> Todo? {
        let title = Todo.title(from: text)
        guard !title.isEmpty else { return nil }
        var added: Todo?
        attempt(L("添加待办", "add the to-do")) {
            let todo = Todo(title: title, group: group, order: Ordering.position(before: nil, in: todos, moving: nil))
            try folder.todos.write(todo)
            changed { todos.append(todo) }
            added = todo
        }
        return added
    }

    public func addTodo(from item: ClipItem) {
        guard let text = item.text, let todo = addTodo(text) else { return }
        offerUndo(L("已转为待办", "To-do added")) { [weak self] in self?.remove([todo]) }
    }

    public func setDone(_ todo: Todo, _ done: Bool) {
        updateTodo(todo.id) { $0.doneAt = done ? Date() : nil }
        if done { offerUndo(L("已完成", "Done")) { [weak self] in self?.updateTodo(todo.id) { $0.doneAt = nil } } }
    }

    public func rename(_ todo: Todo, to text: String) {
        let title = Todo.title(from: text)
        guard !title.isEmpty else { return }
        updateTodo(todo.id) { $0.edit { $0.title = title } }
    }

    public func setDue(_ todo: Todo, _ day: String?) {
        let today = today
        updateTodo(todo.id) { $0.edit { $0.setDue(day, today: today) } }
    }

    public func moveTodo(_ id: UUID, to group: TodoGroup, onto target: UUID? = nil) {
        guard id != target, todos.contains(where: { $0.id == id }) else { return }
        let changes = Ordering.changes(moving: id, onto: target, in: todos(in: group))
        let today = today
        updateTodo(id) { $0.edit { $0.move(to: group, today: today) } }
        for (id, order) in changes { updateTodo(id) { $0.order = order } }
    }

    public func delete(_ todo: Todo) { deleteTodos([todo]) }

    public func clearDoneTodos() { deleteTodos(doneTodos) }

    private func deleteTodos(_ list: [Todo]) {
        let removed = remove(list)
        guard !removed.isEmpty else { return }
        offerUndo(L("已删除", "Deleted")) { [weak self] in
            guard let self else { return }
            self.attempt(L("撤销", "undo that")) {
                for todo in removed {
                    try self.folder.todos.write(todo)
                    self.changed { self.todos = (self.todos + [todo]).sorted(by: Ordering.precedes) }
                }
            }
        }
    }

    @discardableResult
    private func remove(_ list: [Todo]) -> [Todo] {
        var removed: [Todo] = []
        attempt(L("删除待办", "delete the to-do")) {
            for todo in list {
                try folder.todos.delete(todo.id) { try FileManager.default.removeItem(at: $0) }
                changed { todos.removeAll { $0.id == todo.id } }
                removed.append(todo)
            }
        }
        return removed
    }

    private func updateTodo(_ id: UUID, _ change: (inout Todo) -> Void) {
        update(id, in: \.todos, of: folder.todos, L("保存待办", "save the to-do"), change)
    }

    public func promoteDueTodos() {
        let today = today
        for todo in todos where todo.shouldMoveToToday(today) {
            updateTodo(todo.id) { $0.move(to: .today, today: today) }
        }
    }

    // MARK: Notes

    public func newNote() {
        closeNote()
        // Still open when it could not be saved: opening another would lose what was typed.
        guard editor == nil else { return }
        attempt(L("新建笔记", "create a note")) {
            let note = try folder.notes.create()
            changed { add(note) }
            open(note)
        }
    }

    public func open(_ note: Note) { editor = NoteEditor(note) }

    /// Without a format, the present one moves along with the text.
    public func editNote(_ text: String, format: NoteFormat? = nil) {
        guard let current = editor else { return }
        let format = format ?? current.format.adapted(from: current.text, to: text)
        guard current.text != text || current.format != format else { return }
        editor?.text = text
        editor?.format = format
        NSObject.cancelPreviousPerformRequests(withTarget: saver)
        saver.action = { [weak self] in self?.saveNote() }
        saver.perform(#selector(DelayedAction.run), with: nil, afterDelay: 0.6)
    }

    private let saver = DelayedAction()

    public func saveNote() {
        NSObject.cancelPreviousPerformRequests(withTarget: saver)
        guard let current = editor, !current.isSaved else { return }
        attempt(L("保存笔记", "save the note")) {
            var filename = current.filename
            if case .conflict(let copy) = try folder.notes.save(
                filename, text: current.text, format: current.format, base: current.saved) {
                filename = copy
                errorMessage = L("这条笔记同时在另一台 Mac 上改过，两个版本都已保留。", "This note was also changed on another Mac. Both versions were kept.")
            }
            let note = Note(filename: filename, text: current.text, format: current.format, modified: Date(),
                            isPinned: notes.first { $0.filename == filename }?.isPinned == true)
            editor = NoteEditor(note)
            changed {
                notes.removeAll { $0.filename == filename }
                add(note)
            }
        }
    }

    private func add(_ note: Note) { notes = (notes + [note]).sorted(by: Note.precedes) }

    public func isPinned(_ filename: String) -> Bool { notes.first { $0.filename == filename }?.isPinned == true }

    public func togglePin(_ filename: String) {
        var filename = filename
        if editor?.filename == filename {
            saveNote()
            // The text went to a new file if the note was changed on another Mac too.
            filename = editor?.filename ?? filename
        }
        guard let note = notes.first(where: { $0.filename == filename }) else { return }
        attempt(note.isPinned ? L("取消置顶", "unpin the note") : L("置顶笔记", "pin the note")) {
            try folder.notes.setPinned(!note.isPinned, filename)
            changed {
                notes = notes.map { other in
                    var other = other
                    if other.filename == filename { other.isPinned.toggle() }
                    return other
                }
                .sorted(by: Note.precedes)
            }
        }
    }

    public func closeNote() {
        saveNote()
        guard let current = editor, current.isSaved else { return }
        editor = nil
        if current.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let note = notes.first(where: { $0.filename == current.filename }) { delete(note) }
    }

    public func delete(_ note: Note) {
        attempt(L("删除笔记", "delete the note")) {
            let notesFolder = folder.notes
            let file = notesFolder.url.appendingPathComponent(note.filename)
            if note.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                try FileManager.default.removeItem(at: file)
            } else {
                let trashed = try trash.take(file)
                offerUndo(trash.isSpare(trashed) ? L("已删除", "Deleted") : L("已移到废纸篓", "Moved to Trash")) { [weak self] in
                    guard let self else { return }
                    self.attempt(L("撤销", "undo that")) {
                        // Taking it out of the Trash may not be allowed either. The text is still here.
                        let isBack = trashed.map { (try? FileManager.default.moveItem(at: $0, to: file)) != nil } ?? false
                        if !isBack { try notesFolder.restore(note) }
                        try notesFolder.write(note.format, of: note.filename, text: note.text, pinned: note.isPinned)
                        self.changed { self.add(note) }
                    }
                    self.reload()
                }
            }
            try notesFolder.removeFormat(of: note.filename)
            if editor?.filename == note.filename { editor = nil }
            changed { notes.removeAll { $0.filename == note.filename } }
        }
    }

    public func importNotes(from source: URL) -> NotesFolder.Imported? {
        var result: NotesFolder.Imported?
        attempt(L("导入笔记", "import the notes")) { result = try folder.notes.importNotes(from: source) }
        generation += 1
        reload()
        return result
    }

    // MARK: Storage folder

    public static var iCloudDrive: URL? {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public static func holdsData(_ root: URL) -> Bool {
        DataFolder.subfolders.contains { name in
            let files = try? FileManager.default.contentsOfDirectory(
                at: root.appendingPathComponent(name), includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            return files?.isEmpty == false
        }
    }

    /// Switches folders, copying the current data along when `merging`. The old folder stays
    /// as it was, since another Mac may still be using it.
    @discardableResult
    public func useFolder(_ root: URL, merging: Bool) -> Bool {
        saveNote()
        if let editor, !editor.isSaved { return false }
        guard root.standardizedFileURL != folder.root.standardizedFileURL else {
            settings.dataFolderPath = root.path
            return true
        }
        do {
            let target = try DataFolder(root: root)
            if merging { try target.merge(from: folder) }
            folder = target
            settings.dataFolderPath = root.path
            editor = nil
            generation += 1
            if watcher != nil { watch() }
            reload()
            return true
        } catch {
            errorMessage = L("切换存储文件夹失败：\(error.localizedDescription)", "Couldn’t switch the storage folder: \(error.localizedDescription)")
            return false
        }
    }

    // MARK: Helpers

    private func update<Record: FolderRecord>(_ id: UUID, in list: ReferenceWritableKeyPath<AppModel, [Record]>, of folder: RecordFolder<Record>,
                                              _ what: String, _ change: (inout Record) -> Void) {
        attempt(what) {
            guard let updated = try folder.update(id, change) else { return }
            changed { self[keyPath: list] = self[keyPath: list].map { $0.id == id ? updated : $0 }.sorted(by: Ordering.precedes) }
        }
    }

    private func changed(_ update: () -> Void) {
        generation += 1
        update()
    }
}

private final class DelayedAction: NSObject {
    var action: () -> Void = {}
    @objc func run() { action() }
}
