import SwiftUI

extension Mark.Tool {
    var title: String {
        switch self {
        case .arrow: return "箭头"
        case .rect: return "方框"
        case .oval: return "圆圈"
        case .text: return "文字"
        case .mosaic: return "马赛克"
        }
    }

    var symbol: String {
        switch self {
        case .arrow: return "arrow.up.right"
        case .rect: return "rectangle"
        case .oval: return "circle"
        case .text: return "textformat"
        case .mosaic: return "checkerboard.rectangle"
        }
    }
}

/// Draws on a copied image, using the whole drawer.
struct AnnotationView: View {
    let model: AppModel
    @ObservedObject var session: AnnotationSession
    @FocusState private var textFocused: Bool
    @State private var typingID = UUID()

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
                    .help("存为新记录并复制，原图保留")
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
                    .padding(.horizontal, DS.Space.m).frame(height: 36)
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
                                .overlay(Circle().strokeBorder(DS.Palette.line))
                                .padding(4)
                                .overlay(Circle().strokeBorder(on ? DS.Palette.text : .clear, lineWidth: 2))
                                .frame(width: 28, height: 28).contentShape(Circle())
                        }
                        .buttonStyle(.plain).help(option.name).accessibilityLabel(option.name)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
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
                    .buttonStyle(.plain).help(option.name).accessibilityLabel(option.name)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .padding(.leading, 4)
    }

    private func canvas(in available: CGSize) -> some View {
        let image = session.size
        // Small images may grow to twice their size, so there is room to draw.
        let fit = min(available.width / image.width, available.height / image.height, 2)
        let shown = CGSize(width: max(image.width * fit, 1), height: max(image.height * fit, 1))
        let scale = 1 / max(fit, 0.0001)
        return ZStack(alignment: .topLeading) {
            Image(decorative: session.image, scale: 1).resizable().interpolation(.high)
            Canvas { context, _ in
                context.withCGContext { cg in
                    cg.scaleBy(x: fit, y: fit)
                    AnnotationSession.draw(session.marks + [session.drawing].compactMap { $0 },
                                           mosaic: session.mosaic, in: cg)
                }
            }
            if let typing = session.typing { textField(typing, fit: fit, shown: shown) }
        }
        .frame(width: shown.width, height: shown.height)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(DS.Palette.line))
        .contentShape(Rectangle())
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func textField(_ typing: Mark, fit: CGFloat, shown: CGSize) -> some View {
        let width: CGFloat = 220
        return TextField("输入后按回车", text: $session.typed)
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
            .frame(width: width)
            .background(.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 4))
            .offset(x: min(typing.start.x * fit, max(shown.width - 60, 0)), y: typing.start.y * fit)
    }
}
