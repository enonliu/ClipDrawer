import ClipDrawerCore
import SwiftUI

struct BoardView: View {
    @ObservedObject var board: Board
    /// Whose recent pictures are offered.
    var model: AppModel?
    let actions: Actions
    @State private var showsShelf = true

    struct Actions {
        var capture: () -> Void = {}
        var paste: () -> Void = {}
        var save: () -> Void = {}
        var finish: () -> Void = {}
        /// Another canvas, or a new one.
        var open: (SavedCanvas?) -> Void = { _ in }
        /// The canvas on screen.
        var delete: () -> Void = {}
        /// Brings back the last one deleted.
        var restore: () -> Void = {}
    }

    /// The width of the recent pictures.
    static let shelf: CGFloat = 164
    /// The toolbar has to fit.
    static let smallest = CGSize(width: 860, height: 460)

    var body: some View {
        VStack(spacing: 0) {
            BoardToolbar(board: board, annotation: board.annotation, showsShelf: model == nil ? nil : $showsShelf, actions: actions)
            HStack(spacing: 0) {
                if let model, showsShelf { BoardShelf(model: model, canvases: model.canvases, board: board, actions: actions).transition(.move(edge: .leading)) }
                GeometryReader { BoardCanvas(board: board, annotation: board.annotation, hasShelf: model != nil && showsShelf, available: $0.size) }
            }
            .clipped()
            .overlay(alignment: .bottom) { if let model { UndoDelete(canvases: model.canvases, restore: actions.restore) } }
            footer
        }
        .frame(minWidth: Self.smallest.width, minHeight: Self.smallest.height)
        .foregroundStyle(DS.Palette.text)
        .background(DS.Palette.base)
        .environment(\.locale, Language.current.locale)
    }

    private var footer: some View {
        let size = board.pictureSize
        return HStack(spacing: DS.Space.s) {
            Text(L("拖动会自动对齐，按住 ⌘ 不对齐。方向键微移，按 Delete 删除", "Pictures line up as you drag them; hold ⌘ to place them freely. Arrows nudge, Delete removes"))
            Spacer(minLength: DS.Space.s)
            if size != .zero { Text(verbatim: "\(Int(size.width)) × \(Int(size.height))").monospacedDigit() }
        }
        .font(DS.Typeface.caption).foregroundStyle(DS.Palette.faintText).lineLimit(1)
        .padding(.horizontal, DS.Space.pane).frame(height: 32)
    }
}

private struct BoardToolbar: View {
    @ObservedObject var board: Board
    @ObservedObject var annotation: AnnotationSession
    let showsShelf: Binding<Bool>?
    let actions: BoardView.Actions

    /// The ruler counts pixels of a screen, and pictures here may have another size.
    private static let tools: [Mark.Tool] = [.rect, .oval, .arrow, .pen, .highlighter, .counter, .mosaic, .text, .spotlight, .magnifier]

    /// While typing, the shortcuts belong to the text field.
    private func shortcut(_ key: KeyEquivalent, _ modifiers: EventModifiers = .command) -> KeyboardShortcut? {
        annotation.typing == nil ? KeyboardShortcut(key, modifiers: modifiers) : nil
    }

    var body: some View {
        let isEmpty = board.pieces.isEmpty
        VStack(spacing: DS.Space.xs) {
            HStack(spacing: 0) {
                if let showsShelf {
                    CaptureButton(symbol: "sidebar.left", help: L("草稿和最近的图片", "Drafts and Recent Pictures"), isOn: showsShelf.wrappedValue) {
                        withAnimation(DS.Motion.move) { showsShelf.wrappedValue.toggle() }
                    }
                    divider
                }
                CaptureButton(symbol: "cursorarrow", help: L("选择和移动", "Select and Move"), isOn: board.tool == nil) { board.putAwayTool() }
                ForEach(Self.tools) { tool in
                    CaptureButton(symbol: tool.symbol, help: tool.title, isOn: board.tool == tool) { board.choose(tool) }
                }
                .disabled(isEmpty)
                Spacer(minLength: DS.Space.s)
                CaptureButton(symbol: "camera.viewfinder", help: L("再截一张放进来", "Add Another Screenshot"), action: actions.capture)
                CaptureButton(symbol: "photo.badge.plus", help: L("粘贴图片（⌘V）", "Paste a Picture (⌘V)"), action: actions.paste)
                    .keyboardShortcut(shortcut("v"))
                divider
                Group {
                    CaptureButton(symbol: "rectangle.split.3x1", help: L("排成一行", "Arrange in a Row")) { board.line(down: false) }
                    CaptureButton(symbol: "rectangle.split.1x2", help: L("排成一列", "Arrange in a Column")) { board.line(down: true) }
                }
                .disabled(board.pieces.count < 2)
                CaptureButton(symbol: "square.3.layers.3d.top.filled", help: L("移到最上层", "Bring to Front")) { board.bringForward() }
                    .disabled(!board.canBringForward)
                CaptureButton(symbol: "trash", help: L("删除选中的（Delete）", "Remove the Selection (Delete)")) { board.remove() }
                    .disabled(board.selected == nil && annotation.selected == nil)
                CaptureButton(symbol: board.isWhite ? "square.fill" : "square.dashed",
                              help: board.isWhite ? L("白色背景，点一下改为透明", "White background. Click for a transparent one")
                                  : L("透明背景，点一下改为白色", "Transparent background. Click for a white one")) { board.isWhite.toggle() }
                divider
                CaptureButton(symbol: "arrow.uturn.backward", help: L("撤销一步", "Undo Last Step")) { board.undo() }
                    .keyboardShortcut(shortcut("z")).disabled(!board.canUndo && annotation.typing == nil)
                CaptureButton(symbol: "arrow.uturn.forward", help: L("重做", "Redo")) { board.redo() }
                    .keyboardShortcut(shortcut("z", [.command, .shift])).disabled(!board.canRedo)
                divider
                Group {
                    CaptureButton(symbol: "square.and.arrow.down", help: L("保存为文件（⌘S）", "Save to File (⌘S)"), action: actions.save)
                        .keyboardShortcut(shortcut("s"))
                    CaptureButton(symbol: "checkmark", help: L("完成并复制（回车）", "Done and Copy (Return)"), tint: CaptureView.frameColor, action: actions.finish)
                }
                .disabled(isEmpty)
            }
            .frame(height: DS.Size.toolbar)
            // Always there, so that the canvas does not jump.
            ZStack {
                if board.tool != nil { MarkOptions(annotation: annotation, tool: board.tool) }
            }
            .frame(height: 30)
        }
        .padding(.horizontal, DS.Space.m).padding(.top, DS.Space.xs)
    }

    private var divider: some View {
        Rectangle().fill(DS.Palette.line).frame(width: 1, height: 20).frame(width: 13)
    }
}

/// Says that a canvas was deleted, for as long as that can be taken back.
private struct UndoDelete: View {
    @ObservedObject var canvases: CanvasStore
    let restore: () -> Void

    var body: some View {
        ZStack {
            if let canvas = canvases.removed {
                Toast(message: L("拼图已删除", "Canvas deleted"), undo: restore).padding(.bottom, DS.Space.m)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: canvas.id) {
                        try? await Task.sleep(for: .seconds(10))
                        if !Task.isCancelled, canvases.removed?.id == canvas.id { canvases.forget() }
                    }
            }
        }
        .animation(DS.Motion.move, value: canvases.removed?.id)
    }
}

/// Canvases that were closed, and the pictures of the clipboard history. Every click on a picture puts it on the canvas.
private struct BoardShelf: View {
    @ObservedObject var model: AppModel
    @ObservedObject var canvases: CanvasStore
    @ObservedObject var board: Board
    let actions: BoardView.Actions
    @State private var showsAll = false
    /// How often each one was added here.
    @State private var added: [UUID: Int] = [:]

    private static let picture = CGSize(width: 140, height: 90)
    /// Lower, so that the recent pictures are in sight below them.
    private static let draft = CGSize(width: 140, height: 64)

    var body: some View {
        let items = model.recentPictures, others = canvases.canvases.filter { $0.id != board.id }
        VStack(spacing: 0) {
            VStack(spacing: DS.Space.xs) {
                button(L("新建拼图", "New Canvas"), "plus", isMain: true, help: L("现在这张会留在下面的草稿里", "This one stays in the drafts below")) { actions.open(nil) }
                button(L("删除这张拼图", "Delete Canvas"), "xmark", isMain: false, help: L("删除整张拼图，可以撤销", "Deletes all of this canvas. You can undo it")) { actions.delete() }
            }
            .disabled(board.pieces.isEmpty).opacity(board.pieces.isEmpty ? 0.45 : 1)
            .padding(.horizontal, DS.Space.m).padding(.vertical, DS.Space.s)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: DS.Space.s) {
                    drafts(others)
                    title(L("最近的图片", "Recent Pictures"))
                    ForEach(items) { row($0) }
                    if items.isEmpty {
                        Text(L("复制过的图片和截图会出现在这里", "Pictures you copy and screenshots show up here"))
                            .font(DS.Typeface.caption).foregroundStyle(DS.Palette.faintText)
                    }
                }
                .padding(.horizontal, DS.Space.m).padding(.bottom, DS.Space.m)
            }
        }
        .frame(width: BoardView.shelf, alignment: .leading)
        .overlay(alignment: .trailing) { Rectangle().fill(DS.Palette.line).frame(width: 1) }
        .onAppear { canvases.read() }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(DS.Typeface.section).foregroundStyle(DS.Palette.secondaryText)
    }

    /// In words, because the symbols alone also stand for a picture on the canvas.
    private func button(_ name: String, _ symbol: String, isMain: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(name, systemImage: symbol).font(isMain ? DS.Typeface.bodyStrong : DS.Typeface.body).lineLimit(1)
                .foregroundStyle(isMain ? DS.Palette.text : DS.Palette.secondaryText)
                .frame(maxWidth: .infinity).frame(height: isMain ? 30 : 26)
                .background(isMain ? DS.Palette.chip : DS.Palette.field, in: RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tip(help)
    }

    /// All but the one on the canvas.
    @ViewBuilder private func drafts(_ others: [SavedCanvas]) -> some View {
        title(others.isEmpty ? L("草稿", "Drafts") : L("草稿 \(others.count)", "Drafts \(others.count)"))
        if others.isEmpty {
            Text(L("关闭或换下的拼图会留在这里", "Canvases you close or leave are kept here"))
                .font(DS.Typeface.caption).foregroundStyle(DS.Palette.faintText)
        }
        ForEach(showsAll ? others : Array(others.prefix(2))) { canvas in
            Draft(url: canvases.preview(canvas), size: Self.draft, age: DateLabel.ago(canvas.changedAt ?? canvas.savedAt, now: Date())) { actions.open(canvas) } delete: {
                if !canvases.remove(canvas.id) { NSSound.beep() }
            }
        }
        if others.count > 2 {
            Button(showsAll ? L("收起", "Show Fewer") : L("显示全部 \(others.count) 张", "Show All \(others.count)")) { showsAll.toggle() }
                .buttonStyle(.plain).font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText)
        }
        if !others.isEmpty {
            let size = Int64(canvases.bytes).formatted(.byteCount(style: .file)).replacingOccurrences(of: " ", with: "\u{a0}")
            Text(L("草稿只存在这台 Mac 上，不会自动删除，共占 \(size)", "Drafts stay on this Mac until you delete them. \(size) in all"))
                .font(DS.Typeface.caption).foregroundStyle(DS.Palette.faintText)
        }
    }

    private func row(_ item: ClipItem) -> some View {
        ShelfPicture(url: model.imageURL(item), size: Self.picture, count: added[item.id] ?? 0,
                     label: L("放进拼图：", "Add to the canvas: ") + DateLabel.ago(item.copiedAt, now: Date())) {
            guard let data = model.picture(item), board.add(data) else { NSSound.beep(); return }
            added[item.id, default: 0] += 1
            FreedMemory.returnSoon()
        }
    }
}

private struct Draft: View {
    let url: URL
    let size: CGSize
    let age: String
    let open: () -> Void
    let delete: () -> Void
    @Environment(\.showsHover) private var showsHover
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            ShelfPicture(url: url, size: size, count: 0, addsOne: false, label: L("继续这张拼图：", "Go on with this canvas: ") + age, action: open)
                .overlay(alignment: .topTrailing) {
                    if hovering || showsHover {
                        ActionCluster(isOnPicture: true) { IconButton("trash", help: L("删除这张草稿", "Delete This Draft"), size: 24, action: delete) }.padding(DS.Space.xs)
                    }
                }
            Text(age).font(DS.Typeface.caption).foregroundStyle(DS.Palette.faintText)
        }
        .onHover { hovering = $0 }
        .contextMenu { Button(L("删除这张草稿", "Delete This Draft"), role: .destructive, action: delete) }
    }
}

private struct ShelfPicture: View {
    let url: URL?
    let size: CGSize
    let count: Int
    /// A click puts it on the canvas.
    var addsOne = true
    let label: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.row, style: .continuous)
        Button(action: action) {
            ZStack {
                if let url { Thumbnail(url: url, size: size, showsAll: true, radius: DS.Radius.control).padding(DS.Space.xs) }
            }
            .frame(width: size.width, height: size.height)
            .background(hovering ? DS.Palette.strongHover : DS.Palette.field, in: shape)
            .clipShape(shape)
            .overlay(alignment: .topTrailing) {
                if addsOne, count > 0 || hovering {
                    Group {
                        if count > 0, !hovering { Text(verbatim: count > 1 ? "\(count)" : "✓") } else { Image(systemName: "plus") }
                    }
                    .font(.system(size: 11, weight: .bold)).foregroundStyle(.black)
                    .frame(width: 20, height: 20).background(CaptureView.frameColor, in: Circle()).padding(DS.Space.xs)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(DS.Motion.hover, value: hovering)
        .tip(label)
        .peek(url)
        .accessibilityLabel(label)
    }
}

private struct BoardCanvas: View {
    @ObservedObject var board: Board
    @ObservedObject var annotation: AnnotationSession
    let hasShelf: Bool
    let available: CGSize
    /// The part of the canvas that was shown when a drag began. It stays until the end, or the picture would run from the mouse.
    @State private var held: CGRect?
    @State private var pointer: CGPoint?

    private static let margin: CGFloat = 32

    /// Everything, with room around it.
    private var shown: CGRect? {
        if let held { return held }
        guard let content = board.content, available.width > 3 * Self.margin, available.height > 3 * Self.margin else { return nil }
        // Never larger than on screen.
        let fit = min((available.width - 2 * Self.margin) / content.width, (available.height - 2 * Self.margin) / content.height, 1 / Board.scale)
        let size = CGSize(width: available.width / fit, height: available.height / fit)
        return CGRect(x: content.midX - size.width / 2, y: content.midY - size.height / 2, width: size.width, height: size.height)
    }

    var body: some View {
        if let shown {
            canvas(shown, fit: available.width / shown.width)
        } else {
            VStack(spacing: DS.Space.s) {
                Image(systemName: "rectangle.3.group").font(.system(size: 30, weight: .light)).foregroundStyle(DS.Palette.faintText)
                Text(hasShelf ? L("点左边的图片放进来，也可以截一张，或按 ⌘V 粘贴", "Click pictures on the left, take a screenshot, or press ⌘V to paste one")
                     : L("截一张图，或按 ⌘V 粘贴图片", "Take a screenshot, or press ⌘V to paste a picture"))
                    .font(DS.Typeface.body).foregroundStyle(DS.Palette.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func canvas(_ shown: CGRect, fit: CGFloat) -> some View {
        func place(_ rect: CGRect) -> CGRect {
            CGRect(x: (rect.minX - shown.minX) * fit, y: (rect.minY - shown.minY) * fit, width: rect.width * fit, height: rect.height * fit)
        }
        func pixels(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x / fit + shown.minX, y: point.y / fit + shown.minY) }
        return ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle())
                .pointerStyle(pointer.flatMap { style(board.hold(at: pixels($0), fit: fit)) } ?? .default)
                .onContinuousHover { phase in
                    if case .active(let point) = phase { pointer = point } else { pointer = nil }
                }
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged {
                        if held == nil { held = shown }
                        board.drag(from: pixels($0.startLocation), to: pixels($0.location), fit: fit,
                                   isFree: NSEvent.modifierFlags.contains(.command))
                    }
                    .onEnded { _ in
                        board.endDrag()
                        withAnimation(DS.Motion.move) { held = nil }
                    })
                .accessibilityLabel(L("拼图画布", "Canvas"))
            if let content = board.content {
                let area = place(content)
                Rectangle().fill(board.isWhite ? Color.white : .clear)
                    .overlay(Rectangle().strokeBorder(DS.Palette.line).padding(-1))
                    .frame(width: area.width, height: area.height).offset(x: area.minX, y: area.minY)
                    .allowsHitTesting(false)
            }
            ForEach(board.pieces) { piece in
                let area = place(piece.frame)
                PieceView(picture: piece.source.preview)
                    .frame(width: area.width, height: area.height).offset(x: area.minX, y: area.minY)
                    .allowsHitTesting(false)
            }
            marks(shown, fit)
            if let piece = board.pieces.first(where: { $0.id == board.selected }) { frame(place(piece.frame)) }
            ForEach(board.guides.indices, id: \.self) { index in
                let guide = board.guides[index]
                Rectangle().fill(CaptureView.frameColor)
                    .frame(width: guide.isUpright ? 1 : available.width, height: guide.isUpright ? available.height : 1)
                    .offset(x: guide.isUpright ? (guide.place - shown.minX) * fit - 0.5 : 0, y: guide.isUpright ? 0 : (guide.place - shown.minY) * fit - 0.5)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: available.width, height: available.height, alignment: .topLeading)
    }

    private func style(_ hold: Board.Hold?) -> PointerStyle? {
        switch hold {
        case .corner(let corner):
            switch corner {
            case .topLeft: return .frameResize(position: .topLeading)
            case .topRight: return .frameResize(position: .topTrailing)
            case .bottomLeft: return .frameResize(position: .bottomLeading)
            case .bottomRight: return .frameResize(position: .bottomTrailing)
            }
        case .mark, .piece: return .grabIdle
        case nil: return nil
        }
    }

    /// As large as the whole canvas, of which only the marks are drawn.
    private func marks(_ shown: CGRect, _ fit: CGFloat) -> some View {
        let all = CGSize(width: Board.size.width * fit, height: Board.size.height * fit)
        // Only the part in view takes clicks. Clipping alone does not see to that: the rest would lie over the toolbar and the shelf.
        let area = CGRect(x: shown.minX * fit, y: shown.minY * fit, width: available.width, height: available.height).intersection(CGRect(origin: .zero, size: all))
        return AnnotationCanvas(session: annotation, fit: fit, area: area,
                                shaded: board.content?.applying(CGAffineTransform(scaleX: fit, y: fit)))
            .frame(width: all.width, height: all.height, alignment: .topLeading)
            .offset(x: -shown.minX * fit, y: -shown.minY * fit)
            .frame(width: available.width, height: available.height, alignment: .topLeading)
            .allowsHitTesting(board.tool != nil)
    }

    private func frame(_ area: CGRect) -> some View {
        ZStack(alignment: .topLeading) {
            Rectangle().strokeBorder(CaptureView.frameColor, lineWidth: 2)
                .frame(width: area.width + 2, height: area.height + 2).offset(x: area.minX - 1, y: area.minY - 1)
            ForEach(BoardLayout.Corner.allCases, id: \.self) { corner in
                RoundedRectangle(cornerRadius: 2).fill(CaptureView.frameColor)
                    .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(.white, lineWidth: 1))
                    .frame(width: Board.handle, height: Board.handle).position(corner.point(of: area))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Shows a picture straight from its own memory. An `Image` would copy it.
private struct PieceView: NSViewRepresentable {
    let picture: ScreenPicture

    func makeNSView(context: Context) -> PieceLayerView { PieceLayerView() }
    func updateNSView(_ view: PieceLayerView, context: Context) { view.picture = picture }
    static func dismantleNSView(_ view: PieceLayerView, coordinator: ()) { view.picture = nil }
}

private final class PieceLayerView: NSView {
    var picture: ScreenPicture? { didSet { if picture !== oldValue { layer?.contents = picture?.surface } } }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layerContentsPlacement = .scaleAxesIndependently
        layer?.minificationFilter = .trilinear
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.contents = picture?.surface }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The canvas with some pictures on it, for the interface snapshots.
public enum BoardPreview {
    @MainActor
    public static func view(_ pictures: [(png: Data, scale: CGFloat)], drawing: Bool, model: AppModel? = nil) -> some View {
        let board = Board()
        for picture in pictures { board.add(picture.png, scale: picture.scale) }
        board.arrangeSample(drawing: drawing)
        return BoardView(board: board, model: model, actions: .init())
    }

    /// Puts one among the drafts.
    @MainActor public static func keep(_ pictures: [(png: Data, scale: CGFloat)], in model: AppModel) {
        let board = Board()
        for picture in pictures { board.add(picture.png, scale: picture.scale) }
        _ = board.store(in: model.canvases)
    }

    @MainActor public static func empty(_ model: AppModel) -> some View { BoardView(board: Board(), model: model, actions: .init()) }
}

extension Board {
    /// Overlapping, with marks across them.
    fileprivate func arrangeSample(drawing: Bool) {
        guard pieces.count > 1, let first = pieces.first?.frame, let last = pieces.last?.frame else { return }
        let middle = CGPoint(x: last.midX, y: last.midY)
        drag(from: middle, to: CGPoint(x: middle.x - first.width * 0.3, y: middle.y + first.height * 0.4), fit: 0.5, isFree: true)
        endDrag()
        guard drawing else { return }
        choose(.arrow)
        annotation.press(at: CGPoint(x: first.midX, y: first.midY), scale: 4)
        annotation.drag(to: CGPoint(x: pieces.last!.frame.midX, y: pieces.last!.frame.midY))
        annotation.release(scale: 4)
        annotation.tool = .mosaic
        annotation.press(at: CGPoint(x: first.minX + 40, y: first.minY + 40), scale: 4)
        annotation.drag(to: CGPoint(x: first.minX + first.width * 0.4, y: first.minY + first.height * 0.3))
        annotation.release(scale: 4)
        annotation.tool = .arrow
    }
}
