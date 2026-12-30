import ClipDrawerCore
import SwiftUI

enum DraftText {
    static func count(_ pictures: Int) -> String { pictures == 1 ? L("1 张图片", "1 picture") : L("\(pictures) 张图片", "\(pictures) pictures") }
}

/// Says that a canvas was deleted, for as long as that can be taken back.
struct UndoDelete: View {
    @ObservedObject var canvases: CanvasStore
    let restore: (UUID?) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let canvas = canvases.removed.last {
                Toast(message: L("拼图已删除", "Canvas deleted"), undo: { restore(canvas.id) }).padding(.bottom, DS.Space.m).id(canvas.id)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: canvases.removed.last?.id)
    }
}

/// Every canvas, with the one on the right marked, and below them the pictures of the clipboard history, to put on it.
struct BoardShelf: View {
    @ObservedObject var model: AppModel
    @ObservedObject var canvases: CanvasStore
    @ObservedObject var board: Board
    let actions: BoardView.Actions
    @Namespace private var marker
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Entry: Identifiable {
        /// The one on the right. It may not be on disk yet.
        case current(UUID), draft(SavedCanvas), removed(SavedCanvas)

        var id: UUID {
            switch self {
            case .current(let id): id
            case .draft(let canvas), .removed(let canvas): canvas.id
            }
        }
    }

    private static let picture = CGSize(width: BoardView.shelf - 2 * DS.Space.m, height: 100)
    private static let row: CGFloat = 56

    /// A deleted one keeps its place while it can be brought back.
    private var entries: [Entry] {
        let gone = Set(canvases.removed.map(\.id))
        var entries = (canvases.canvases + canvases.removed).sorted { $0.beganAt > $1.beganAt }.map { canvas -> Entry in
            gone.contains(canvas.id) ? .removed(canvas) : canvas.id == board.id ? .current(canvas.id) : .draft(canvas)
        }
        if !entries.contains(where: { $0.id == board.id }) { entries.insert(.current(board.id), at: 0) }
        return entries
    }

    var body: some View {
        let entries = entries
        // Begun, but not on disk yet.
        let isNew = !board.pieces.isEmpty && !canvases.canvases.contains { $0.id == board.id }
        GeometryReader { room in
            VStack(alignment: .leading, spacing: DS.Space.s) {
                NewCanvasButton(isEmpty: board.pieces.isEmpty) { actions.open(nil) }
                    .padding(.horizontal, DS.Space.m)
                title(L("草稿", "Drafts"), count: canvases.canvases.count + (isNew ? 1 : 0))
                drafts(entries)
                    .frame(height: min(CGFloat(entries.count) * (Self.row + DS.Space.xs) + 40, max(room.size.height * 0.38, 2 * (Self.row + DS.Space.xs))))
                Rectangle().fill(DS.Palette.divider).frame(height: 1).padding(.horizontal, DS.Space.m)
                title(L("最近的图片", "Recent Pictures"))
                pictures
            }
            .padding(.top, DS.Space.m)
        }
        .frame(width: BoardView.shelf)
        .overlay(alignment: .trailing) { Rectangle().fill(DS.Palette.divider).frame(width: 1) }
        .onAppear { canvases.read() }
    }

    private func title(_ text: String, count: Int? = nil) -> some View {
        HStack(spacing: DS.Space.xs) {
            Text(text).foregroundStyle(DS.Palette.secondaryText)
            if let count { Text(verbatim: "\(count)").monospacedDigit().foregroundStyle(DS.Palette.faintText) }
        }
        .font(DS.Typeface.section).padding(.horizontal, DS.Space.m)
    }

    private func drafts(_ entries: [Entry]) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    ForEach(entries) { entry in
                        Group {
                            switch entry {
                            case .current(let id): CurrentDraft(board: board, saved: canvases.canvases.first { $0.id == id }, store: canvases) { actions.delete(id) }
                            case .draft(let canvas):
                                DraftRow(name: DraftText.count(canvas.pieces.count), detail: DateLabel.ago(canvas.editedAt, now: Date()), isCurrent: false,
                                         url: canvases.preview(canvas), open: { actions.open(canvas) }, delete: { actions.delete(canvas.id) })
                            case .removed(let canvas): RemovedDraft { actions.restore(canvas.id) }
                            }
                        }
                        .frame(height: Self.row).id(entry.id).transition(.intoFocus())
                    }
                    let size = Int64(canvases.bytes).formatted(.byteCount(style: .file)).replacingOccurrences(of: " ", with: "\u{a0}")
                    Text(canvases.canvases.isEmpty ? L("拼图会自动保存在这里", "Canvases are kept here by themselves")
                        : L("只存在这台 Mac 上，不会自动删除，共占 \(size)", "Kept on this Mac until you delete them. \(size) in all"))
                        .font(DS.Typeface.caption).foregroundStyle(DS.Palette.faintText).padding(.horizontal, DS.Space.xs)
                }
                .padding(.horizontal, DS.Space.s)
                .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: entries.map(\.id))
                .environment(\.choices, marker)
                .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: board.id)
            }
            .onAppear { scroll.scrollTo(board.id) }
            .onChange(of: board.id) { withAnimation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion)) { scroll.scrollTo(board.id) } }
        }
    }

    private var pictures: some View {
        let items = model.recentPictures
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: DS.Space.s) {
                ForEach(items) { item in
                    RecentPicture(url: model.imageURL(item), size: Self.picture, count: board.count(of: item.id),
                                  label: L("放进拼图：", "Add to the canvas: ") + DateLabel.ago(item.copiedAt, now: Date())) {
                        guard let data = model.picture(item), board.add(data, item: item.id) else { NSSound.beep(); return }
                        FreedMemory.returnSoon()
                    }
                }
                if items.isEmpty {
                    Text(L("复制过的图片和截图会出现在这里", "Pictures you copy and screenshots show up here"))
                        .font(DS.Typeface.caption).foregroundStyle(DS.Palette.faintText)
                }
            }
            .padding(.horizontal, DS.Space.m).padding(.bottom, DS.Space.m)
        }
    }
}

private struct NewCanvasButton: View {
    let isEmpty: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Label(L("新建拼图", "New Canvas"), systemImage: "plus").font(DS.Typeface.bodyStrong).lineLimit(1)
                .frame(maxWidth: .infinity).frame(height: 32)
                .background(hovering && !isEmpty ? DS.Palette.strongHover : DS.Palette.field, in: RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous).strokeBorder(DS.Palette.line))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressFeedback())
        .disabled(isEmpty).opacity(isEmpty ? 0.45 : 1)
        .onHover { hovering = $0 }
        .animation(DS.Motion.hover, value: hovering)
        .tip(isEmpty ? L("右边已经是空白的拼图", "The canvas is empty already") : L("右边变成空白拼图，现在这张留在草稿里", "Starts an empty canvas. This one stays in the drafts"))
    }
}

/// The one on the right, as it looks right now.
private struct CurrentDraft: View {
    @ObservedObject var board: Board
    let saved: SavedCanvas?
    let store: CanvasStore
    let delete: () -> Void

    var body: some View {
        let isEmpty = board.pieces.isEmpty
        DraftRow(name: isEmpty ? L("空白拼图", "Empty canvas") : DraftText.count(board.pieces.count), detail: L("正在编辑", "Editing"), isCurrent: true,
                 url: isEmpty ? nil : saved.map(store.preview), live: isEmpty ? nil : board.thumbnail, open: {}, delete: isEmpty ? nil : delete)
            .task(id: board.version) {
                // Not for each of several changes in a row.
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled { board.drawThumbnail() }
            }
    }
}

private struct DraftRow: View {
    let name: String
    let detail: String
    let isCurrent: Bool
    let url: URL?
    /// Newer than what is on disk.
    var live: CGImage?
    let open: () -> Void
    let delete: (() -> Void)?

    private static let picture = CGSize(width: 64, height: 44)
    @Environment(\.choices) private var choices

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.row, style: .continuous)
        HoverRow(minHeight: 56) { hovering in
            Button(action: open) {
                HStack(spacing: DS.Space.s) {
                    thumbnail
                    VStack(alignment: .leading, spacing: DS.Space.line) {
                        Text(name).font(isCurrent ? DS.Typeface.bodyStrong : DS.Typeface.body).foregroundStyle(DS.Palette.text)
                        Text(detail).font(DS.Typeface.caption).foregroundStyle(isCurrent ? DS.Palette.text : DS.Palette.faintText)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6).frame(maxHeight: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(PressFeedback())
            .accessibilityLabel("\(name), \(detail)").accessibilityAddTraits(isCurrent ? .isSelected : [])
            .tip(isCurrent ? L("右边正在编辑的就是这张", "This is the one on the right") : L("在右边打开这张草稿", "Open This Draft"))
            .rowActions(isShown: delete != nil && (hovering || isCurrent), trailing: DS.Space.xs) {
                if let delete { IconButton("trash", help: L("删除这张草稿", "Delete This Draft"), action: delete) }
            }
        }
        .background {
            if isCurrent {
                let mark = shape.fill(DS.Palette.shot.opacity(0.13)).overlay(shape.strokeBorder(DS.Palette.shot, lineWidth: 1.5))
                if let choices { mark.matchedGeometryEffect(id: "draft", in: choices) } else { mark }
            }
        }
        .contextMenu {
            if !isCurrent { Button(L("打开", "Open"), action: open) }
            if let delete { Button(L("删除这张草稿", "Delete This Draft"), role: .destructive, action: delete) }
        }
    }

    @ViewBuilder private var thumbnail: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous)
        ZStack {
            if let live {
                Image(decorative: live, scale: 2).resizable().aspectRatio(contentMode: .fit)
            } else if let url {
                Thumbnail(url: url, size: Self.picture, showsAll: true)
            } else {
                Image(systemName: "rectangle.dashed").font(.system(size: 17)).foregroundStyle(DS.Palette.faintText)
            }
        }
        .frame(width: Self.picture.width, height: Self.picture.height)
        .background(DS.Palette.field).clipShape(shape).overlay(shape.strokeBorder(DS.Palette.line))
        // What is on the right is large enough already.
        .peek(isCurrent ? nil : url, radius: DS.Radius.control)
    }
}

/// In the place of one that was deleted, where the pointer still is.
private struct RemovedDraft: View {
    let restore: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: DS.Space.s) {
            Text(L("已删除", "Deleted")).font(DS.Typeface.body).foregroundStyle(DS.Palette.secondaryText)
            Spacer(minLength: 0)
            Button(action: restore) {
                Label { Text(L("撤销", "Undo")) } icon: { CountdownRing(seconds: Double(CanvasStore.undoTime)).frame(width: 14, height: 14) }
                    .font(DS.Typeface.bodyStrong).lineLimit(1).fixedSize()
                    .padding(.horizontal, DS.Space.m).frame(height: 28)
                    .background(hovering ? DS.Palette.strongHover : DS.Palette.chip, in: Capsule()).contentShape(Capsule())
            }
            .buttonStyle(PressFeedback())
            .onHover { hovering = $0 }
            .animation(DS.Motion.hover, value: hovering)
            .tip(L("把删除的拼图放回来", "Bring the Deleted Canvas Back"))
        }
        .padding(.leading, DS.Space.m).padding(.trailing, DS.Space.s)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.row, style: .continuous).strokeBorder(DS.Palette.divider, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
    }
}

private struct RecentPicture: View {
    let url: URL?
    let size: CGSize
    /// How often it is on the canvas on the right.
    let count: Int
    let label: String
    let action: () -> Void
    @State private var hasPointer = false
    @Environment(\.showsHover) private var showsHover

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.row, style: .continuous), hovering = hasPointer || showsHover
        Button(action: action) {
            ZStack {
                if let url { Thumbnail(url: url, size: size, showsAll: true, radius: DS.Radius.control).padding(DS.Space.xs) }
            }
            .frame(width: size.width, height: size.height)
            .background(DS.Palette.field, in: shape)
            .clipShape(shape)
            .overlay(alignment: .bottomLeading) {
                if count > 0 {
                    // In words: a number alone could be anything.
                    Label(count == 1 ? L("已在拼图里", "On the canvas") : L("已在拼图里，共 \(count) 份", "\(count) on the canvas"), systemImage: "checkmark")
                        .labelStyle(.titleAndIcon).font(DS.Typeface.caption).foregroundStyle(DS.Palette.text)
                        .padding(.horizontal, DS.Space.s).frame(height: 22)
                        .background(DS.Palette.popover, in: Capsule()).overlay(Capsule().strokeBorder(DS.Palette.line)).padding(DS.Space.xs)
                }
            }
            .overlay(alignment: .topTrailing) {
                if hovering {
                    Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(DS.Palette.text)
                        .frame(width: 24, height: 24).background(DS.Palette.popover, in: Circle()).padding(DS.Space.xs)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(PressFeedback())
        .onHover { hasPointer = $0 }
        .animation(DS.Motion.hover, value: hovering).animation(DS.Motion.hover, value: count)
        .tip(label)
        .peek(url, radius: DS.Radius.row)
        .accessibilityLabel(label).accessibilityValue(count > 0 ? L("已在拼图里", "On the canvas") : "")
    }
}
