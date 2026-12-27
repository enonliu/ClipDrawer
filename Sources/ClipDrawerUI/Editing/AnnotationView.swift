import SwiftUI

extension Mark.Tool {
    var title: String {
        switch self {
        case .arrow: return "箭头"
        case .rect: return "方框"
        case .oval: return "圆圈"
        case .pen: return "画笔"
        case .text: return "文字"
        case .mosaic: return "马赛克"
        }
    }

    var symbol: String {
        switch self {
        case .arrow: return "arrow.up.right"
        case .rect: return "rectangle"
        case .oval: return "circle"
        case .pen: return "pencil"
        case .text: return "t.square"
        case .mosaic: return "checkerboard.rectangle"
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
        let sides = 2 * (104 + DS.Space.l) + 2 * DS.Space.l
        let height = max(available.height - DS.Size.header - 6 - DS.Space.s, 1)
        let imageWidth = session.size.width * min(height / session.size.height, 2)
        return min(max(imageWidth + sides, 640), available.width)
    }

    private var content: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                IconButton("chevron.left", help: "返回，不保存") { model.cancelAnnotation() }
                Text("标注图片").font(DS.Typeface.title).accessibilityAddTraits(.isHeader)
                Spacer()
                QuietButton(title: "撤销一步") { session.undo() }
                    // While typing, ⌘Z belongs to the text field.
                    .keyboardShortcut(session.typing == nil ? KeyboardShortcut("z") : nil)
                    .disabled(session.marks.isEmpty && session.typing == nil)
                PrimaryButton(title: "完成") { model.finishAnnotation() }
                    .tip("存为新记录并复制，原图保留").accessibilityHint("存为新记录并复制，原图保留")
            }
            .frame(height: DS.Size.header)
            HStack(alignment: .top, spacing: DS.Space.l) {
                tools.frame(width: 104)
                GeometryReader { canvas(in: $0.size) }
                options.frame(width: 104)
            }
        }
        .padding(.horizontal, DS.Space.l).padding(.top, DS.Space.s)
    }

    private var tools: some View {
        VStack(spacing: DS.Space.xs) {
            ForEach(Mark.Tool.allCases) { tool in
                Button { session.tool = tool } label: {
                    HStack(spacing: 10) {
                        Image(systemName: tool.symbol).frame(width: 17)
                        Text(tool.title)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, DS.Space.m).frame(height: 32)
                    .background(session.tool == tool ? DS.Palette.popover : .clear,
                                in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(session.tool == tool ? .isSelected : [])
            }
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                Text("颜色").font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText)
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
            } else if session.tool != .mosaic {
                widths
            }
        }
        .padding(.leading, 4)
    }

    private var widths: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("粗细").font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText)
            ForEach(AnnotationSession.widths.indices, id: \.self) { index in
                let option = AnnotationSession.widths[index], on = session.widthIndex == index
                Button { session.widthIndex = index } label: {
                    Capsule().fill(DS.Palette.text).frame(height: option.points)
                        .padding(.horizontal, DS.Space.m).frame(width: 96, height: 28)
                        .background(on ? DS.Palette.popover : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).tip(option.name).accessibilityLabel(option.name)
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

    var body: some View {
        let on = session.fillsText
        Button { session.fillsText.toggle() } label: {
            HStack(spacing: 6) {
                Text("A").font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color(nsColor: session.color))
                    .frame(width: 18, height: 18)
                    .background(Color(nsColor: AnnotationSession.fill(behind: session.color)),
                                in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                Text("底色").font(DS.Typeface.body)
            }
            .foregroundStyle(on ? DS.Palette.text : DS.Palette.secondaryText)
            .padding(.horizontal, 7).frame(height: 26)
            .background(on ? DS.Palette.strongHover : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(on ? DS.Palette.text.opacity(0.5) : DS.Palette.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).fixedSize()
        .tip("给文字加底色，在相近的背景上也看得清").accessibilityHint("给文字加底色，在相近的背景上也看得清")
        .accessibilityLabel("底色").accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Shows the marks over an image and turns drags into new ones.
struct AnnotationCanvas: View {
    @ObservedObject var session: AnnotationSession
    /// Points on screen per image pixel.
    let fit: CGFloat
    /// The part of the image that shows marks and can be drawn on, in points.
    let area: CGRect
    /// Leaves a margin inside `area` for something else to be dragged there.
    var margin: CGFloat = 0
    @FocusState private var textFocused: Bool
    @State private var typingID = UUID()

    var body: some View {
        let scale = 1 / fit
        return ZStack(alignment: .topLeading) {
            Color.clear
            let marks = session.marks + [session.drawing].compactMap { $0 }
            // One canvas over everything would take 45 MB or more on a large Retina screen, even for a single arrow.
            ForEach(AnnotationSession.inDrawingOrder(marks), id: \.offset) { drawn($0.element) }
            if let typing = session.typing { textField(typing) }
        }
        .contentShape(Path(area.insetBy(dx: margin, dy: margin)))
        .pointerStyle(.rectSelection)
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { drag in
                func pixels(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * scale, y: point.y * scale) }
                if session.tool == .text { return }
                if session.drawing == nil { session.press(at: pixels(drag.startLocation), scale: scale) }
                session.drag(to: pixels(drag.location))
            }
            .onEnded { drag in
                if session.tool == .text {
                    session.press(at: CGPoint(x: drag.location.x * scale, y: drag.location.y * scale), scale: scale)
                    textFocused = true
                } else {
                    session.release(scale: scale)
                }
            })
        .accessibilityLabel("图片画布")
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

    private func textField(_ typing: Mark) -> some View {
        TextField("输入后按回车", text: $session.typed)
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
