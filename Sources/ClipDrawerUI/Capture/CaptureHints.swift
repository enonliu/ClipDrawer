import ClipDrawerCore
import SwiftUI

/// A key and what it does, or without a key what the mouse does.
struct KeyHint: Equatable {
    var key: String?
    var text: String

    init(_ key: String? = nil, _ text: String) {
        self.key = key
        self.text = text
    }
}

extension CaptureSession {
    /// What can be done right now.
    var hints: [KeyHint] {
        let undo = annotation.canUndo ? [KeyHint("⌘Z", L("撤销", "undo"))] : []
        let finish = KeyHint("↩", isForBoard ? L("放进拼图", "add to canvas") : L("完成并复制", "done and copy"))
        let cancel = KeyHint("Esc", L("取消", "cancel"))
        if isReading { return [cancel] }
        if annotation.typing != nil { return [KeyHint("↩", L("写好了", "done")), KeyHint("Esc", L("不要这段文字", "drop this text"))] }
        if tool == nil, annotation.selected != nil {
            return [KeyHint(nil, L("拖动可移动标注", "Drag to move the mark")), KeyHint("↑↓←→", L("微移", "nudge")), KeyHint("Delete", L("删除", "remove"))] + undo + [finish]
        }
        guard let tool else {
            let start = annotation.marks.isEmpty
                ? [KeyHint("↑↓←→", L("微移", "nudge")), KeyHint("⌘ ↑↓←→", L("改大小", "resize")), KeyHint("A", L("贴合边框", "fit to edges"))]
                : [KeyHint(nil, L("点一下标注可移动或删除", "Click a mark to move or remove it"))] + undo
            return start + [KeyHint("T", L("识别文字", "copy text"))] + (isForBoard ? [] : [KeyHint("G", L("放进拼图", "canvas"))]) + [finish, cancel]
        }
        let back = KeyHint("V", L("回到选择", "select"))
        switch tool {
        case .ruler:
            return [KeyHint("←→", L("量横向", "across")), KeyHint("↑↓", L("量纵向", "up and down")),
                    KeyHint(nil, L("点一下留在图上，拖动可自己量", "Click to keep it, or drag to measure by hand")), KeyHint("C", L("复制颜色", "copy color")), back]
        case .counter: return [KeyHint(nil, L("点一下放一个序号", "Click to put a number"))] + undo + [back, finish]
        case .text: return [KeyHint(nil, L("点一下开始输入", "Click to start typing"))] + undo + [back, finish]
        case .mosaic: return [KeyHint(nil, L("拖动选择要遮住的地方", "Drag over what to hide"))] + undo + [back, finish]
        case .spotlight: return [KeyHint(nil, L("拖动框住要突出的地方，其余变暗", "Drag over what should stand out. The rest is dimmed"))] + undo + [back, finish]
        case .magnifier:
            return [KeyHint(nil, L("拖动框住要放大的地方", "Drag over what to enlarge"))] + undo + [KeyHint("V", L("再移开放大图", "then move the enlarged part")), finish]
        case .arrow, .rect, .oval, .pen, .highlighter: return [KeyHint(nil, L("拖动来画", "Drag to draw"))] + undo + [back, finish]
        }
    }
}

/// The hints for the current step in one line, below the toolbar. The last ones go when there is no room.
struct KeyHints: View {
    @ObservedObject var session: CaptureSession
    @ObservedObject var annotation: AnnotationSession
    /// Lies on the selection, where nothing else was free, so it makes way while something is drawn.
    let isOnPicture: Bool

    var body: some View {
        let hints = session.hints
        ViewThatFits(in: .horizontal) {
            line(hints)
            line(Array(hints.dropLast()))
            line(Array(hints.dropLast(2)))
        }
        .opacity(isOnPicture && annotation.drawing != nil ? 0 : 1)
        .allowsHitTesting(false)
    }

    private func line(_ hints: [KeyHint]) -> some View {
        let said = session.saysInSelection ? nil : session.message
        return HStack(spacing: DS.Space.m) {
            if let said { Text(said).fontWeight(.semibold) }
            ForEach(hints.indices, id: \.self) { index in
                HStack(spacing: DS.Space.xs) {
                    if let key = hints[index].key {
                        Text(verbatim: key).font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 16)
                            .background(DS.Palette.chip, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    Text(hints[index].text).foregroundStyle(DS.Palette.secondaryText)
                }
            }
        }
        .font(DS.Typeface.caption).foregroundStyle(DS.Palette.text).lineLimit(1).fixedSize()
        .padding(.horizontal, DS.Space.m).frame(height: 30)
        .captureSurface()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("提示：", "Hints: ") + ([said].compactMap { $0 } + hints.map { [$0.key, $0.text].compactMap { $0 }.joined(separator: " ") }).joined(separator: L("，", ", ")))
    }
}

/// Over the selection while its text is looked for: a line that goes down it again and again, and what is happening.
struct ReadingView: View {
    let isReading: Bool
    let message: String?
    let size: CGSize
    @State private var began = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if isReading {
                CaptureView.frameColor.opacity(reduceMotion ? 0.14 : 0.07)
                if !reduceMotion { scan }
            }
            if let message {
                Label(message, systemImage: "text.viewfinder")
                    .font(DS.Typeface.bodyStrong).foregroundStyle(DS.Palette.text).multilineTextAlignment(.center).lineLimit(2)
                    .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.s)
                    .captureSurface()
                    .padding(.horizontal, DS.Space.s)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .allowsHitTesting(false)
    }

    private var scan: some View {
        // Calm, also when it has far to go.
        let duration = min(max(size.height / 320, 1.2), 2.2), trail = min(max(size.height * 0.4, 24), 140)
        return TimelineView(.animation) { context in
            let part = (context.date.timeIntervalSince(began) / duration).truncatingRemainder(dividingBy: 1)
            let eased = part * part * (3 - 2 * part)
            VStack(spacing: 0) {
                LinearGradient(colors: [CaptureView.frameColor.opacity(0), CaptureView.frameColor.opacity(0.35)], startPoint: .top, endPoint: .bottom)
                    .frame(height: trail)
                CaptureView.frameColor.frame(height: 2)
            }
            .frame(width: size.width)
            // Comes in and goes out softly at both ends.
            .opacity(min(min(part, 1 - part) * 8, 1))
            .position(x: size.width / 2, y: eased * size.height - trail / 2)
        }
    }
}
