import ClipDrawerCore
import SwiftUI

extension Mark.Tool {
    var title: String {
        switch self {
        case .arrow: return L("箭头", "Arrow")
        case .rect: return L("方框", "Box")
        case .oval: return L("圆圈", "Oval")
        case .pen: return L("画笔", "Pen")
        case .highlighter: return L("荧光笔", "Highlighter")
        case .counter: return L("序号", "Number")
        case .text: return L("文字", "Text")
        case .mosaic: return L("马赛克", "Mosaic")
        case .spotlight: return L("聚光：其余部分变暗", "Spotlight: Dim the Rest")
        case .magnifier: return L("局部放大", "Magnifier")
        case .ruler: return L("测量", "Ruler")
        }
    }

    var symbol: String {
        switch self {
        case .arrow: return "arrow.up.right"
        case .rect: return "rectangle"
        case .oval: return "circle"
        case .pen: return "pencil"
        case .highlighter: return "highlighter"
        case .counter: return "1.circle"
        case .text: return "t.square"
        case .mosaic: return "checkerboard.rectangle"
        case .spotlight: return "rectangle.inset.filled"
        case .magnifier: return "plus.magnifyingglass"
        case .ruler: return "ruler"
        }
    }
}

/// Draws on a copied image, using the whole drawer.
struct AnnotationView: View {
    let model: AppModel
    @ObservedObject var session: AnnotationSession

    var body: some View {
        GeometryReader { geometry in
            content.frame(width: contentWidth(in: geometry.size)).frame(maxWidth: .infinity)
        }
    }

    /// Just wide enough for the image, so the tools stay next to it on a wide screen.
    private func contentWidth(in available: CGSize) -> CGFloat {
        let sides = 132 + 104 + 4 * DS.Space.l
        let height = max(available.height - DS.Size.toolbar - 6 - DS.Space.s - DS.Space.l, 1)
        let imageWidth = session.size.width * min(height / session.size.height, 2)
        return min(max(imageWidth + sides, 640), available.width)
    }

    private var content: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                IconButton("chevron.left", help: L("返回，不保存", "Back without saving")) { model.cancelAnnotation() }
                Text(L("标注图片", "Annotate Image")).font(DS.Typeface.toolbar).accessibilityAddTraits(.isHeader)
                Spacer()
                QuietButton(title: L("撤销一步", "Undo Last Step")) { session.undo() }
                    // While typing, ⌘Z belongs to the text field.
                    .keyboardShortcut(session.typing == nil ? KeyboardShortcut("z") : nil)
                    .disabled(!session.canUndo)
                QuietButton(title: L("重做", "Redo")) { session.redo() }
                    .keyboardShortcut(session.typing == nil ? KeyboardShortcut("z", modifiers: [.command, .shift]) : nil)
                    .disabled(!session.canRedo)
                PrimaryButton(title: L("完成", "Done")) { model.finishAnnotation() }
                    .tip(Self.doneHint).accessibilityHint(Self.doneHint)
            }
            .frame(height: DS.Size.toolbar)
            HStack(alignment: .top, spacing: DS.Space.l) {
                // A low drawer has no room for all of them.
                ViewThatFits(in: .vertical) {
                    tools
                    ScrollView { tools }.scrollIndicators(.never)
                }
                .frame(width: 132)
                GeometryReader { canvas(in: $0.size) }
                options.frame(width: 104)
            }
        }
        .padding(.horizontal, DS.Space.l).padding(.top, DS.Space.s).padding(.bottom, DS.Space.l)
    }

    private static var doneHint: String { L("存为新记录并复制，原图保留", "Save as a new entry and copy it. The original is kept") }

    private var tools: some View {
        VStack(spacing: DS.Space.xs) {
            choice(L("选择", "Select"), "cursorarrow", isOn: session.isPicking) { session.isPicking = true }
                .tip(L("点一个标注选中它，拖动移动，按 Delete 删除", "Click a mark to select it, drag to move it, press Delete to remove it"))
            ForEach(Mark.Tool.allCases) { tool in
                choice(tool == .spotlight ? L("聚光", "Spotlight") : tool.title, tool.symbol, isOn: !session.isPicking && session.tool == tool) {
                    session.isPicking = false
                    session.tool = tool
                }
            }
        }
    }

    private func choice(_ title: String, _ symbol: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 17)
                Text(title).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, DS.Space.m).frame(height: 32)
            .background(isOn ? DS.Palette.popover : .clear, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                Text(L("颜色", "Color")).font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 6), count: 3), spacing: 6) {
                    ForEach(AnnotationSession.colors.indices, id: \.self) { index in
                        let option = AnnotationSession.colors[index], on = session.colorIndex == index
                        Button { session.colorIndex = index } label: {
                            Circle().fill(Color(nsColor: option.color))
                                .overlay(Circle().strokeBorder(DS.Palette.secondaryText.opacity(0.8)))
                                .padding(4)
                                .overlay(Circle().strokeBorder(on ? DS.Palette.text : .clear, lineWidth: 2))
                                .frame(width: 28, height: 28).contentShape(Circle())
                        }
                        .buttonStyle(.plain).tip(option.name).accessibilityLabel(option.name)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            if session.tool == .text {
                TextFillButton(session: session)
            } else if ![.mosaic, .ruler, .spotlight].contains(session.tool) {
                widths
            }
        }
        .padding(.leading, 4)
    }

    private var widths: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(session.tool == .counter ? L("大小", "Size") : session.tool == .magnifier ? L("倍数", "Magnification") : L("粗细", "Thickness")).font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText)
            ForEach(AnnotationSession.widths.indices, id: \.self) { index in
                let option = AnnotationSession.widths[index], on = session.widthIndex == index
                Button { session.widthIndex = index } label: {
                    Capsule().fill(DS.Palette.text)
                        .frame(width: session.tool == .counter ? 8 + option.points * 1.5 : nil,
                               height: session.tool == .counter ? 8 + option.points * 1.5 : option.points)
                        .padding(.horizontal, DS.Space.m).frame(width: 96, height: 28)
                        .background(on ? DS.Palette.popover : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).tip(session.widthName(index)).accessibilityLabel(session.widthName(index))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func canvas(in available: CGSize) -> some View {
        let image = session.size
        // Small images may grow to twice their size, so there is room to draw.
        let fit = max(min(available.width / image.width, available.height / image.height, 2), 0.0001)
        let shown = CGSize(width: max(image.width * fit, 1), height: max(image.height * fit, 1))
        return ZStack(alignment: .topLeading) {
            if let image = session.image { Image(decorative: image, scale: 1).resizable().interpolation(.high) }
            AnnotationCanvas(session: session, fit: fit, area: CGRect(origin: .zero, size: shown))
        }
        .frame(width: shown.width, height: shown.height)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(DS.Palette.line))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Turns the background behind new text on and off.
struct TextFillButton: View {
    @ObservedObject var session: AnnotationSession

    private static var hint: String { L("给文字加底色，在相近的背景上也看得清", "Put a color behind the text, so it stands out from the image") }

    var body: some View {
        let on = session.fillsText
        Button { session.fillsText.toggle() } label: {
            HStack(spacing: 6) {
                Text("A").font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color(nsColor: session.color))
                    .frame(width: 18, height: 18)
                    .background(Color(nsColor: AnnotationSession.fill(behind: session.color)),
                                in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                Text(L("底色", "Fill")).font(DS.Typeface.body)
            }
            .foregroundStyle(on ? DS.Palette.text : DS.Palette.secondaryText)
            .padding(.horizontal, 7).frame(height: 26)
            .background(on ? DS.Palette.strongHover : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(on ? DS.Palette.text.opacity(0.5) : DS.Palette.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).fixedSize()
        .tip(Self.hint).accessibilityHint(Self.hint)
        .accessibilityLabel(L("底色", "Fill")).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Shows the marks over an image and turns drags into new ones.
struct AnnotationCanvas: View {
    @ObservedObject var session: AnnotationSession
    /// Points on screen per image pixel.
    let fit: CGFloat
    /// The part of the image that shows marks and can be drawn on, in points.
    let area: CGRect
    /// What spotlights dim, if that is less than `area`.
    var shaded: CGRect?
    /// Leaves a margin inside `area` for something else to be dragged there.
    var margin: CGFloat = 0
    @FocusState private var textFocused: Bool
    @State private var typingID = UUID()
    @State private var hasPressed = false
    /// On screen, around what is looked for.
    static let reach: CGFloat = 6

    var body: some View {
        let scale = 1 / fit
        return ZStack(alignment: .topLeading) {
            Color.clear
            // While a line is drawn with the ruler, that one counts.
            let marks = session.marks + [session.unfinished].compactMap { $0 }
            // One canvas over everything would take 45 MB or more on a large Retina screen, even for a single arrow.
            let ordered = AnnotationSession.inDrawingOrder(marks)
            ForEach(ordered.filter(\.element.isBelowShade), id: \.offset) { drawn($0.element) }
            shade
            ForEach(ordered.filter { !$0.element.isBelowShade }, id: \.offset) { drawn($0.element) }
            if let index = session.selected, session.marks.indices.contains(index) { outline(session.marks[index]) }
            if let typing = session.typing { textField(typing) }
        }
        .contentShape(Path(area.insetBy(dx: margin, dy: margin)))
        .pointerStyle(session.isPicking ? .default : .rectSelection)
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { drag in
                func pixels(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * scale, y: point.y * scale) }
                if session.isPicking {
                    if !hasPressed {
                        hasPressed = true
                        session.select(session.mark(at: pixels(drag.startLocation), reach: Self.reach * scale))
                        session.startMoving(at: pixels(drag.startLocation))
                    }
                    session.move(to: pixels(drag.location))
                    return
                }
                if session.tool == .text { return }
                if session.drawing == nil { session.press(at: pixels(drag.startLocation), scale: scale) }
                session.drag(to: pixels(drag.location), isEven: NSEvent.modifierFlags.contains(.shift))
            }
            .onEnded { drag in
                if session.isPicking {
                    hasPressed = false
                    session.endMoving()
                } else if session.tool == .text {
                    session.press(at: CGPoint(x: drag.location.x * scale, y: drag.location.y * scale), scale: scale)
                    textFocused = true
                } else {
                    session.release(scale: scale)
                }
            })
        .accessibilityLabel(L("图片画布", "Image canvas"))
    }

    /// Plain rectangles need no bitmap, however large they are.
    private var shade: some View {
        let shaded = shaded ?? area
        let parts = session.shade(in: shaded.applying(CGAffineTransform(scaleX: 1 / fit, y: 1 / fit)))
        return ForEach(parts.indices, id: \.self) { index in
            let part = parts[index].applying(CGAffineTransform(scaleX: fit, y: fit))
            Color.black.opacity(AnnotationSession.shadeAlpha).frame(width: part.width, height: part.height).offset(x: part.minX, y: part.minY)
        }
        .allowsHitTesting(false)
    }

    /// A canvas just large enough for one mark.
    @ViewBuilder
    private func drawn(_ mark: Mark) -> some View {
        let extent = session.extent(of: mark).applying(CGAffineTransform(scaleX: fit, y: fit)).integral
        let part = extent.intersection(area)
        if !part.isEmpty {
            Canvas { context, _ in
                context.withCGContext { cg in
                    cg.translateBy(x: -part.minX, y: -part.minY)
                    cg.scaleBy(x: fit, y: fit)
                    session.draw(mark, in: cg)
                }
            }
            .frame(width: part.width, height: part.height)
            .offset(x: part.minX, y: part.minY)
        }
    }

    /// Around the mark that is chosen.
    private func outline(_ mark: Mark) -> some View {
        let extent = session.extent(of: mark).applying(CGAffineTransform(scaleX: fit, y: fit)).insetBy(dx: -2, dy: -2)
        return RoundedRectangle(cornerRadius: 3)
            .strokeBorder(.white, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .background(RoundedRectangle(cornerRadius: 3).strokeBorder(.black.opacity(0.7), lineWidth: 1))
            .frame(width: max(extent.width, 1), height: max(extent.height, 1))
            .offset(x: extent.minX, y: extent.minY)
            .allowsHitTesting(false)
    }

    private func textField(_ typing: Mark) -> some View {
        TextField(L("输入后按回车", "Type, then press Return"), text: $session.typed)
            .textFieldStyle(.plain)
            .font(.system(size: typing.size * fit, weight: .bold))
            .foregroundStyle(Color(nsColor: session.color))
            .focused($textFocused)
            .onAppear {
                DispatchQueue.main.async { textFocused = true }
                InlineEditing.begin(typingID) { session.undo() }
            }
            .onDisappear { InlineEditing.end(typingID) }
            .onSubmit { session.commitText() }
            .frame(width: 220)
            .background(session.textFill.map { Color(nsColor: $0) } ?? .black.opacity(0.25), in: RoundedRectangle(cornerRadius: 4))
            .offset(x: min(typing.start.x * fit, max(area.maxX - 60, 0)), y: typing.start.y * fit)
    }
}
