import ClipDrawerCore
import SwiftUI

/// Lies over the frozen picture of a screen, which `PictureView` shows, and dims it around the selection.
struct CaptureView: View {
    @ObservedObject var session: CaptureSession
    @State private var pointer: CGPoint?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let frameColor = Color(red: 0.33, green: 0.76, blue: 0.47)

    var body: some View {
        ZStack(alignment: .topLeading) {
            dimming
            if !session.isScrolling { selecting }
            if let selection = session.selection {
                if !session.isScrolling {
                    AnnotationCanvas(session: session.annotation, fit: 1 / session.scale, area: selection,
                                     margin: Selection.reach)
                        .allowsHitTesting(session.tool != nil)
                }
                if session.isReading || session.message != nil {
                    ReadingView(isReading: session.isReading, message: session.saysInSelection ? session.message : nil, size: selection.size)
                        .offset(x: selection.minX, y: selection.minY)
                }
                frame(selection)
                ZStack(alignment: .topLeading) {
                    if !session.isScrolling && !session.isDragging { toolbar(selection).transition(.scale(scale: 0.92).combined(with: .opacity)) }
                }
                .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: session.isDragging)
            } else if !session.isScrolling {
                if let window = session.highlighted {
                    Rectangle().strokeBorder(Self.frameColor, lineWidth: 3)
                        .frame(width: window.width, height: window.height).offset(x: window.minX, y: window.minY)
                        // From window to window it glides.
                        .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: window)
                        .allowsHitTesting(false)
                }
            }
            PointerOverlay(pointer: session.pointer, selection: session.selection, isActive: session.isAiming || session.tool == .ruler,
                           showsLines: session.isAiming)
                .allowsHitTesting(false).accessibilityHidden(true)
            if session.selection == nil { CaptureHint(session: session, pointer: session.pointer) }
        }
        .frame(width: session.bounds.width, height: session.bounds.height, alignment: .topLeading)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }

    /// Plain rectangles around the selection. One shape with a hole would need a bitmap of the whole screen.
    private var dimming: some View {
        let hole = session.selection ?? session.highlighted ?? .zero, all = session.bounds
        func part(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> some View {
            Color.black.opacity(0.45).frame(width: max(width, 0), height: max(height, 0)).offset(x: x, y: y)
        }
        return ZStack(alignment: .topLeading) {
            part(0, 0, all.width, hole.minY)
            part(0, hole.maxY, all.width, all.height - hole.maxY)
            part(0, hole.minY, hole.minX, hole.height)
            part(hole.maxX, hole.minY, all.width - hole.maxX, hole.height)
        }
        .animation(session.selection == nil ? DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion) : nil, value: session.highlighted)
        .allowsHitTesting(false)
    }

    private var selecting: some View {
        Color.clear.contentShape(Rectangle())
            .pointerStyle(pointerStyle)
            .onContinuousHover { phase in
                if case .active(let point) = phase { pointer = point } else { pointer = nil }
            }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { session.press(from: $0.startLocation, to: $0.location) }
                .onEnded { _ in session.release() })
            .accessibilityLabel(L("截图区域", "Screenshot area"))
    }

    private var pointerStyle: PointerStyle {
        guard let selection = session.selection, let pointer else { return .rectSelection }
        if session.isOverMark(pointer) { return .grabIdle }
        if let grip = Selection.grip(at: pointer, of: selection) { return .frameResize(position: grip.position) }
        return session.moves(at: pointer) ? .grabIdle : .rectSelection
    }

    private func frame(_ selection: CGRect) -> some View {
        let label = Selection.labelOrigin(for: selection, toolbar: toolbarFrame(selection))
        return ZStack(alignment: .topLeading) {
            Rectangle().strokeBorder(Self.frameColor, lineWidth: 2)
                .frame(width: selection.width + 4, height: selection.height + 4)
                .offset(x: selection.minX - 2, y: selection.minY - 2)
            RunningFrame(isSet: !session.isDragging && !session.isScrolling)
                .frame(width: selection.width + 2, height: selection.height + 2)
                .offset(x: selection.minX - 1, y: selection.minY - 1)
            if !session.isScrolling {
                ForEach(Selection.Grip.allCases, id: \.self) { grip in
                    RoundedRectangle(cornerRadius: 1.5).fill(Self.frameColor).frame(width: 7, height: 7)
                        .position(grip.point(in: selection.insetBy(dx: -1, dy: -1)))
                }
                Text(verbatim: "\(Int(session.pictureSize.width)) × \(Int(session.pictureSize.height))")
                    .font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(.white)
                    .fixedSize().padding(.horizontal, 6).frame(height: 18)
                    // Legible on a white page too.
                    .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .offset(x: label.x, y: label.y)
            }
        }
        .allowsHitTesting(false)
    }

    private func toolbarFrame(_ selection: CGRect) -> CGRect {
        let size = CGSize(width: CaptureToolbar.width(session), height: CaptureToolbar.height)
        return CGRect(origin: Selection.toolbarOrigin(for: selection, size: size, in: session.bounds), size: size)
    }

    private func toolbar(_ selection: CGRect) -> some View {
        let frame = toolbarFrame(selection)
        return CaptureToolbar(session: session, annotation: session.annotation, isOnPicture: frame.intersects(selection))
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
    }
}

/// Light that runs around the selection once it is made.
private struct RunningFrame: View {
    let isSet: Bool
    @State private var progress = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RunningPart(progress: progress).stroke(Color(red: 0.85, green: 1, blue: 0.9), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .opacity(progress < 1 ? 1 : 0)
            .onChange(of: isSet, initial: true) {
                guard isSet, !reduceMotion else { return }
                progress = 0
                withAnimation(.easeInOut(duration: 0.6)) { progress = 1 }
            }
    }
}

private struct RunningPart: Shape {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path { Path(rect).trimmedPath(from: max(progress * 1.2 - 0.2, 0), to: min(progress * 1.2, 1)) }
}

struct CaptureToolbar: View {
    @ObservedObject var session: CaptureSession
    @ObservedObject var annotation: AnnotationSession
    /// Nowhere else was room.
    let isOnPicture: Bool

    private static let tools: [Mark.Tool] = [.rect, .oval, .arrow, .pen, .highlighter, .counter, .mosaic, .text, .spotlight, .magnifier, .ruler]
    private static let button: CGFloat = 34, bar: CGFloat = 44, options: CGFloat = 38, gap: CGFloat = 6
    /// The switch to single scale only makes sense on a Retina screen.
    @MainActor static func width(_ session: CaptureSession) -> CGFloat {
        CGFloat(22 + (session.scale > 1 ? 1 : 0) + (session.isForBoard ? 0 : 1)) * button + 2 * 13 + 20
    }
    /// The same with every tool, so that the buttons stay where they are.
    static let height = bar + gap + options

    @Namespace private var tools
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .trailing, spacing: Self.gap) {
            buttons
            HStack(spacing: Self.gap) {
                Spacer(minLength: 0)
                KeyHints(session: session, annotation: annotation, isOnPicture: isOnPicture)
                if MarkOptions.areNeeded(for: session.tool) { options }
            }
            .frame(width: Self.width(session), height: Self.options)
        }
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            CaptureButton(symbol: "cursorarrow", help: L("选择：拖动标注可移动，按 Delete 删除（V）", "Select: drag a mark to move it, press Delete to remove it (V)"),
                          isOn: session.tool == nil, isTool: true) { session.putAwayTool() }
            ForEach(Self.tools) { tool in
                CaptureButton(symbol: tool.symbol, help: tool.title, isOn: session.tool == tool, isTool: true) { session.choose(tool) }
            }
            divider
            CaptureButton(symbol: "crop", help: L("贴合最近的边框或内容（A）。点一下边框只贴合那一边", "Fit to the nearest outline or content (A). Click an edge to fit only that one")) { session.fit() }
            CaptureButton(symbol: "arrow.up.and.down.square", help: L("长截图：滚动页面，拼成一张", "Scrolling screenshot: scroll the page to make one long image")) { session.perform(.scroll) }
            CaptureButton(symbol: "text.viewfinder", help: L("识别文字并复制（T）", "Copy the Text in It (T)")) { session.perform(.read) }
                .disabled(session.isReading)
            if session.scale > 1 {
                CaptureButton(label: "1×", help: L("按 1 倍输出：图片尺寸减半，清晰度降低", "Save at 1×: half the size, less sharp"), isOn: session.isSingleScale) {
                    session.isSingleScale.toggle()
                }
            }
            if !session.isForBoard {
                CaptureButton(symbol: "rectangle.3.group", help: L("放进拼图（G）：和其他截图自由摆放", "Add to a canvas (G), to arrange with other screenshots")) { session.perform(.combine) }
            }
            divider
            CaptureButton(symbol: "arrow.uturn.backward", help: L("撤销一步", "Undo Last Step")) { session.undo() }
                // While typing, ⌘Z belongs to the text field.
                .keyboardShortcut(annotation.typing == nil ? KeyboardShortcut("z") : nil)
                .disabled(!annotation.canUndo)
            CaptureButton(symbol: "arrow.uturn.forward", help: L("重做", "Redo")) { annotation.redo() }
                .keyboardShortcut(annotation.typing == nil ? KeyboardShortcut("z", modifiers: [.command, .shift]) : nil)
                .disabled(!annotation.canRedo)
            CaptureButton(symbol: "square.and.arrow.down", help: L("保存为文件", "Save to File")) { session.perform(.save) }
            CaptureButton(symbol: "pin", help: L("钉在屏幕上", "Pin to Screen")) { session.perform(.pin) }
            CaptureButton(symbol: "square.and.arrow.up", help: L("分享", "Share")) { session.perform(.share) }
            CaptureButton(symbol: "xmark", help: L("取消（Esc）", "Cancel (Esc)"), tint: Color(red: 0.94, green: 0.36, blue: 0.34)) { session.perform(.cancel) }
            CaptureButton(symbol: "checkmark", help: session.isForBoard ? L("放进拼图（回车）", "Add to the Canvas (Return)") : L("完成并复制（回车）", "Done and Copy (Return)"), isMain: true) { session.perform(.done) }
        }
        .environment(\.choices, tools)
        .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: session.tool)
        .padding(.horizontal, 10)
        .frame(width: Self.width(session), height: Self.bar)
        .captureSurface()
    }

    private var divider: some View {
        Rectangle().fill(DS.Palette.line).frame(width: 1, height: Self.bar).frame(width: 13)
    }

    private var options: some View {
        MarkOptions(annotation: annotation, tool: session.tool, showsHints: false).fixedSize().frame(height: Self.options).captureSurface()
    }
}

/// The colors and sizes for the tool in use, in a row.
struct MarkOptions: View {
    @ObservedObject var annotation: AnnotationSession
    let tool: Mark.Tool?
    /// Otherwise they are below the toolbar.
    var showsHints = true

    static func areNeeded(for tool: Mark.Tool?) -> Bool { tool != nil && tool != .spotlight && tool != .mosaic }

    var body: some View {
        HStack(spacing: 4) {
            if tool == .spotlight {
                hint(L("拖动框住要突出的地方，其余变暗", "Drag over what should stand out. The rest is dimmed"))
            } else if tool != .mosaic {
                if tool != .text, tool != .ruler {
                    ForEach(AnnotationSession.widths.indices, id: \.self) { index in
                        let option = AnnotationSession.widths[index], on = annotation.widthIndex == index
                        Button { annotation.widthIndex = index } label: {
                            Circle().fill(on ? DS.Palette.text : DS.Palette.secondaryText)
                                .frame(width: option.points + 4, height: option.points + 4)
                                .frame(width: 26, height: 26)
                                .background(on ? DS.Palette.strongHover : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).tip(annotation.widthName(index)).accessibilityLabel(annotation.widthName(index))
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                    Rectangle().fill(DS.Palette.line).frame(width: 1, height: 18).padding(.horizontal, 4)
                }
                ForEach(AnnotationSession.colors.indices, id: \.self) { index in
                    let option = AnnotationSession.colors[index], on = annotation.colorIndex == index
                    Button { annotation.colorIndex = index } label: {
                        Circle().fill(Color(nsColor: option.color))
                            .overlay(Circle().strokeBorder(.white.opacity(0.6)))
                            .padding(5)
                            .overlay(Circle().strokeBorder(on ? DS.Palette.text : .clear, lineWidth: 2).padding(1))
                            .frame(width: 26, height: 26).contentShape(Circle())
                    }
                    .buttonStyle(.plain).tip(option.name).accessibilityLabel(option.name)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
                if tool == .text {
                    Rectangle().fill(DS.Palette.line).frame(width: 1, height: 18).padding(.horizontal, 4)
                    TextFillButton(session: annotation)
                }
                if showsHints, tool == .ruler || tool == .magnifier {
                    Rectangle().fill(DS.Palette.line).frame(width: 1, height: 18).padding(.horizontal, 4)
                    hint(tool == .ruler ? L("←→ 量横向，↑↓ 量纵向。点一下留在图上，拖动可自己量", "←→ across, ↑↓ up and down. Click to keep it, or drag to measure by hand")
                         : L("框住要放大的地方，再用选择工具把放大图移开", "Drag over what to enlarge, then move the enlarged part with the select tool"))
                }
            } else {
                hint(L("拖动选择要遮住的地方", "Drag over what to hide"))
            }
        }
        .padding(.horizontal, 10)
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(DS.Typeface.body).foregroundStyle(DS.Palette.secondaryText).lineLimit(1).fixedSize()
    }
}

struct CaptureButton: View {
    var symbol = ""
    /// Shown instead of a symbol.
    var label: String?
    let help: String
    var isOn = false
    /// One of the tools, of which one is in hand at a time. The mark of that one slides to the next.
    var isTool = false
    /// What finishes the picture.
    var isMain = false
    var tint: Color?
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.choices) private var choices

    var body: some View {
        Button(action: action) {
            Group {
                if let label { Text(label) } else { Image(systemName: symbol) }
            }
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(isMain || isTool && isOn ? Color(red: 0.03, green: 0.07, blue: 0.05) : tint ?? (isOn ? CaptureView.frameColor : DS.Palette.text))
                .opacity(isEnabled ? 1 : 0.35)
                .frame(width: 30, height: 30)
                .background { ground }
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressFeedback())
        .onHover { hovering = $0 }
        .animation(DS.Motion.hover, value: hovering)
        .tip(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder private var ground: some View {
        if isMain {
            // Brighter under the pointer, never darker: that looks as if it could not be used.
            Circle().fill(hovering ? CaptureView.frameColor.mix(with: .white, by: 0.16) : CaptureView.frameColor)
                .background { Circle().fill(CaptureView.frameColor.opacity(0.28)).padding(hovering && isEnabled ? -4 : 0) }
                .opacity(isEnabled ? 1 : 0.35)
        } else if isTool, isOn {
            let marker = Circle().fill(CaptureView.frameColor).shadow(color: CaptureView.frameColor.opacity(0.5), radius: 7, y: 3)
            if let choices { marker.matchedGeometryEffect(id: "tool", in: choices) } else { marker }
        } else if isOn || hovering {
            RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous).fill(DS.Palette.strongHover)
        }
    }
}

extension View {
    /// The dark bar that holds the screenshot buttons, whatever the theme: it lies on arbitrary content.
    func captureSurface() -> some View {
        background(DS.Palette.panel, in: Capsule())
            .overlay(Capsule().strokeBorder(DS.Palette.line))
            .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
    }
}

/// What can be done before anything is selected. It makes way for the crosshair and what that shows.
private struct CaptureHint: View {
    @ObservedObject var session: CaptureSession
    @ObservedObject var pointer: CapturePointer

    private var isInTheWay: Bool {
        guard pointer.zoomed == nil else { return true }
        // The loupe is about 190 points wide and may be on either side.
        guard let point = pointer.point else { return false }
        return point.y < (pointer.showsLoupe ? 340 : 150) && abs(point.x - session.bounds.width / 2) < (pointer.showsLoupe ? 520 : 320)
    }

    var body: some View {
        VStack(spacing: DS.Space.xs) {
            Text(L("点一下选中窗口，拖动选择区域，按 Esc 取消", "Click to select a window, drag to select an area, press Esc to cancel"))
                .font(DS.Typeface.bodyStrong).foregroundStyle(.white)
            Text(L("WASD 或方向键微移 · 按住 ⌘ 减速 · 按住 Z 放大 · L 放大镜 · C 复制颜色", "WASD or arrows to nudge · Hold ⌘ to slow down · Hold Z to zoom · L for a loupe · C to copy the color")
                 + "\n" + L("按 3 延时 3 秒再截", "Press 3 to wait 3 seconds")
                 + (session.lastArea == nil ? "" : L(" · R 上次区域", " · R for the last area"))
                 + (session.canReopen ? L(" · E 继续改上一张", " · E to edit the last one") : ""))
                .font(DS.Typeface.caption).foregroundStyle(.white.opacity(0.8)).multilineTextAlignment(.center)
        }
        .fixedSize()
        .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.s)
        .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: DS.Radius.row, style: .continuous))
        .position(x: session.bounds.width / 2, y: 96)
        .opacity(isInTheWay ? 0 : 1)
        .animation(.easeOut(duration: 0.15), value: isInTheWay)
        .allowsHitTesting(false)
    }
}

/// The screenshot interface on a made-up screen, for the interface snapshots.
public enum CapturePreview {
    /// Before anything is selected, with the mouse at `pointer`.
    @MainActor
    public static func view(screen: CGImage, size: CGSize, windows: [CGRect], pointer: CGPoint) -> some View {
        let session = CaptureSession(image: screen, bounds: size, windows: windows)
        session.point(at: pointer)
        return over(screen, size, session)
    }

    @MainActor
    private static func over(_ screen: CGImage, _ size: CGSize, _ session: CaptureSession) -> some View {
        ZStack(alignment: .topLeading) {
            Image(decorative: screen, scale: 1).resizable().frame(width: size.width, height: size.height)
            CaptureView(session: session)
        }
    }

    /// The loupe, the enlarged screen, the ruler and a mark that is chosen.
    public enum Close: String, CaseIterable, Sendable { case loupe, zoom, ruler, picked, spotlight, reading }

    @MainActor
    public static func view(screen: CGImage, size: CGSize, showing: Close, at point: CGPoint, selection: CGRect) -> some View {
        let session = CaptureSession(image: screen, picture: ScreenPicture(screen), bounds: size)
        switch showing {
        case .loupe:
            session.pointer.showsLoupe = true
            session.point(at: point)
        case .zoom:
            session.point(at: point)
            session.pointer.setZoomed(true)
        case .ruler:
            session.select(selection)
            session.choose(.ruler)
            session.point(at: point)
            session.annotation.press(at: CGPoint(x: point.x * session.scale, y: point.y * session.scale), scale: session.scale)
            session.annotation.release(scale: session.scale)
            session.point(at: point)
            _ = session.handle(key: 125)
        case .reading:
            session.select(CGRect(x: 200, y: 90, width: 700, height: 380))
            session.startReading()
        case .picked:
            session.select(selection)
            session.choose(.rect)
            session.annotation.addSamples()
            session.putAwayTool()
            session.annotation.select(1)
        case .spotlight:
            session.select(selection)
            func box(_ tool: Mark.Tool, _ area: CGRect) {
                session.choose(tool)
                session.annotation.press(at: CGPoint(x: area.minX * session.scale, y: area.minY * session.scale), scale: session.scale)
                session.annotation.drag(to: CGPoint(x: area.maxX * session.scale, y: area.maxY * session.scale))
                session.annotation.release(scale: session.scale)
            }
            box(.spotlight, CGRect(x: 120, y: 90, width: 420, height: 280))
            box(.magnifier, CGRect(x: point.x, y: point.y, width: 130, height: 70))
            session.putAwayTool()
            session.annotation.select(1)
            session.annotation.startMoving(at: .zero)
            session.annotation.move(to: CGPoint(x: 200 * session.scale, y: -110 * session.scale))
            session.annotation.endMoving()
            session.choose(.magnifier)
        }
        return over(screen, size, session)
    }

    @MainActor
    public static func view(screen: CGImage, size: CGSize, selection: CGRect, drawing: Bool, text: Bool = false) -> some View {
        let session = CaptureSession(image: screen, bounds: size)
        session.select(selection)
        if drawing {
            session.choose(text ? .text : .rect)
            session.annotation.fillsText = text
            session.annotation.addSamples()
        }
        return over(screen, size, session)
    }
}
