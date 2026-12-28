import ClipDrawerCore
import SwiftUI

/// Lies over the frozen picture of a screen, which `PictureView` shows, and dims it around the selection.
struct CaptureView: View {
    @ObservedObject var session: CaptureSession
    @State private var pointer: CGPoint?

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
                frame(selection)
                if !session.isScrolling && !session.isDragging { toolbar(selection) }
            } else if !session.isScrolling {
                if let window = session.highlighted {
                    Rectangle().strokeBorder(Self.frameColor, lineWidth: 3)
                        .frame(width: window.width, height: window.height).offset(x: window.minX, y: window.minY)
                        .allowsHitTesting(false)
                }
                Text(L("点一下选中窗口，拖动选择区域，按 Esc 取消", "Click to select a window, drag to select an area, press Esc to cancel"))
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                    .padding(.horizontal, 14).frame(height: 32)
                    .background(.black.opacity(0.65), in: Capsule())
                    .position(x: session.bounds.width / 2, y: 90)
                    .allowsHitTesting(false)
            }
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
        .allowsHitTesting(false)
    }

    private var selecting: some View {
        Color.clear.contentShape(Rectangle())
            .pointerStyle(pointerStyle)
            .onContinuousHover { phase in
                if case .active(let point) = phase { pointer = point } else { pointer = nil }
            }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { session.drag(from: $0.startLocation, to: $0.location) }
                .onEnded { _ in session.endDrag() })
            .accessibilityLabel(L("截图区域", "Screenshot area"))
    }

    private var pointerStyle: PointerStyle {
        guard let selection = session.selection, let pointer else { return .rectSelection }
        if let grip = Selection.grip(at: pointer, of: selection) { return .frameResize(position: grip.position) }
        return selection.contains(pointer) ? .grabIdle : .rectSelection
    }

    private func frame(_ selection: CGRect) -> some View {
        let label = Selection.labelOrigin(for: selection, toolbar: toolbarFrame(selection))
        return ZStack(alignment: .topLeading) {
            Rectangle().strokeBorder(Self.frameColor, lineWidth: 2)
                .frame(width: selection.width + 4, height: selection.height + 4)
                .offset(x: selection.minX - 2, y: selection.minY - 2)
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
        let size = CGSize(width: CaptureToolbar.width(scale: session.scale), height: CaptureToolbar.height(options: session.tool != nil))
        return CGRect(origin: Selection.toolbarOrigin(for: selection, size: size, in: session.bounds), size: size)
    }

    private func toolbar(_ selection: CGRect) -> some View {
        let frame = toolbarFrame(selection)
        // Above the selection the options go on top, so that the buttons stay where they were.
        return CaptureToolbar(session: session, annotation: session.annotation, optionsOnTop: frame.minY < selection.minY)
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
    }
}

struct CaptureToolbar: View {
    @ObservedObject var session: CaptureSession
    @ObservedObject var annotation: AnnotationSession
    let optionsOnTop: Bool

    private static let tools: [Mark.Tool] = [.rect, .oval, .arrow, .pen, .highlighter, .counter, .mosaic, .text]
    private static let button: CGFloat = 34, bar: CGFloat = 44, options: CGFloat = 38, gap: CGFloat = 6
    /// The switch to single scale only makes sense on a Retina screen.
    static func width(scale: CGFloat) -> CGFloat { (scale > 1 ? 16 : 15) * button + 2 * 13 + 20 }
    static func height(options shown: Bool) -> CGFloat { shown ? bar + gap + options : bar }

    var body: some View {
        VStack(alignment: .trailing, spacing: Self.gap) {
            if session.tool != nil && optionsOnTop { options }
            buttons
            if session.tool != nil && !optionsOnTop { options }
        }
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            ForEach(Self.tools) { tool in
                CaptureButton(symbol: tool.symbol, help: tool.title, isOn: session.tool == tool) { session.choose(tool) }
            }
            divider
            CaptureButton(symbol: "arrow.up.and.down.square", help: L("长截图：滚动页面，拼成一张", "Scrolling screenshot: scroll the page to make one long image")) { session.perform(.scroll) }
            if session.scale > 1 {
                CaptureButton(label: "1×", help: L("按 1 倍输出：图片尺寸减半，清晰度降低", "Save at 1×: half the size, less sharp"), isOn: session.isSingleScale) {
                    session.isSingleScale.toggle()
                }
            }
            divider
            CaptureButton(symbol: "arrow.uturn.backward", help: L("撤销一步", "Undo Last Step")) { session.undo() }
                // While typing, ⌘Z belongs to the text field.
                .keyboardShortcut(annotation.typing == nil ? KeyboardShortcut("z") : nil)
                .disabled(annotation.marks.isEmpty && annotation.typing == nil)
            CaptureButton(symbol: "square.and.arrow.down", help: L("保存为文件", "Save to File")) { session.perform(.save) }
            CaptureButton(symbol: "pin", help: L("钉在屏幕上", "Pin to Screen")) { session.perform(.pin) }
            CaptureButton(symbol: "square.and.arrow.up", help: L("分享", "Share")) { session.perform(.share) }
            CaptureButton(symbol: "xmark", help: L("取消（Esc）", "Cancel (Esc)"), tint: Color(red: 0.94, green: 0.36, blue: 0.34)) { session.perform(.cancel) }
            CaptureButton(symbol: "checkmark", help: L("完成并复制（回车）", "Done and Copy (Return)"), tint: CaptureView.frameColor) { session.perform(.done) }
        }
        .padding(.horizontal, 10)
        .frame(width: Self.width(scale: session.scale), height: Self.bar)
        .captureSurface()
    }

    private var divider: some View {
        Rectangle().fill(DS.Palette.line).frame(width: 1, height: Self.bar).frame(width: 13)
    }

    private var options: some View {
        HStack(spacing: 4) {
            if session.tool != .mosaic {
                if session.tool != .text {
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
                if session.tool == .text {
                    Rectangle().fill(DS.Palette.line).frame(width: 1, height: 18).padding(.horizontal, 4)
                    TextFillButton(session: annotation)
                }
            } else {
                Text(L("拖动选择要遮住的地方", "Drag over what to hide")).font(DS.Typeface.body).foregroundStyle(DS.Palette.secondaryText)
            }
        }
        .padding(.horizontal, 10).frame(height: Self.options)
        .captureSurface()
    }
}

struct CaptureButton: View {
    var symbol = ""
    /// Shown instead of a symbol.
    var label: String?
    let help: String
    var isOn = false
    var tint: Color?
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Group {
                if let label { Text(label) } else { Image(systemName: symbol) }
            }
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(tint ?? (isOn ? CaptureView.frameColor : DS.Palette.text))
                .opacity(isEnabled ? 1 : 0.35)
                .frame(width: 30, height: 30)
                .background(isOn || hovering ? DS.Palette.strongHover : .clear,
                            in: RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous))
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .tip(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isOn ? .isSelected : [])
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
