import ClipDrawerCore
import SwiftUI

public struct RootView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: AppSettings
    @ObservedObject var drawer: DrawerState
    var onResize: () -> Void
    @State private var heightAtDragStart: Double?
    @State private var weightsAtDragStart: (Double, Double)?
    @State private var spotlight = Spotlight()
    @State private var lights = LightShow()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(model: AppModel, settings: AppSettings, drawer: DrawerState, onResize: @escaping () -> Void = {}) {
        self.model = model
        self.settings = settings
        self.drawer = drawer
        self.onResize = onResize
    }

    public var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                if let message = model.errorMessage { errorBar(message) }
                if let annotation = model.annotation {
                    AnnotationView(model: model, session: annotation).id(ObjectIdentifier(annotation))
                        .pane().padding([.horizontal, .top], DS.Space.margin)
                } else {
                    ZStack {
                        switch drawer.page {
                        case .clipboard: columns(width: geometry.size.width).transition(turning(from: -1))
                        case .focus: FocusPage(model: model, focus: model.focus, drawer: drawer, spotlight: spotlight).transition(turning(from: 1))
                        }
                    }
                    .animation(DS.Motion.resolve(DS.Motion.page, reduceMotion: reduceMotion), value: drawer.page)
                }
                bottomBar(panelHeight: geometry.size.height)
            }
            .overlay(alignment: .bottom) {
                if let step = model.undoable {
                    UndoToast(model: model, step: step).id(step.id).padding(.bottom, barHeight + 6)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: model.undoable?.id)
            .font(DS.Typeface.body)
            .foregroundStyle(DS.Palette.text)
            .environment(\.dismissals, drawer.openings + drawer.clicksAside)
            .contentShape(Rectangle())
            .onTapGesture { drawer.clickAside() }
            .overlay { LightFlights(show: lights) }
            .coordinateSpace(.named(LightShow.space))
            .environment(\.lights, lights)
            .drawerSurface()
        }
        .clipped()
        .ignoresSafeArea()
        .environment(\.locale, Language.current.locale)
        // The columns do not watch the settings, so they are made again.
        .id(Language.current)
    }

    /// A page glides in from its own side and leaves to it. With less motion it only fades.
    private func turning(from side: CGFloat) -> AnyTransition { reduceMotion ? .opacity : .offset(x: side * 72).combined(with: .opacity) }

    private func columns(width: CGFloat) -> some View {
        let visible = settings.visibleColumns
        let total = visible.reduce(0) { $0 + settings.weight($1) }
        // What is left for the panes themselves.
        let room = max(width - 2 * DS.Space.margin - CGFloat(visible.count - 1) * DS.Space.gap, 1)
        return HStack(spacing: 0) {
            ForEach(Array(visible.enumerated()), id: \.element) { index, column in
                let paneWidth = room * settings.weight(column) / total
                content(column, width: paneWidth).pane().frame(width: paneWidth)
                    .lit(.column(column), by: spotlight, isFirst: index == 0)
                if index < visible.count - 1 { divider(column, visible[index + 1], perPoint: total / room) }
            }
        }
        .padding([.horizontal, .top], DS.Space.margin)
    }

    @ViewBuilder private func content(_ column: Column, width: CGFloat) -> some View {
        switch column {
        case .history: HistoryColumn(model: model, drawer: drawer, width: width)
        case .favorites: FavoritesColumn(model: model, drawer: drawer, width: width)
        case .notes: NotesColumn(model: model, drawer: drawer)
        }
    }

    /// The gap between two panes. Dragging it makes one wider and the other narrower.
    private func divider(_ left: Column, _ right: Column, perPoint: Double) -> some View {
        ColumnGap().contentShape(Rectangle())
            .pointerStyle(.columnResize)
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { drag in
                    let start = weightsAtDragStart ?? (settings.weight(left), settings.weight(right))
                    weightsAtDragStart = start
                    let sum = start.0 + start.1
                    let least = min(180 * perPoint, sum / 2)
                    let moved = min(max(start.0 + drag.translation.width * perPoint, least), sum - least)
                    settings.columnWeights.merge([left.rawValue: moved, right.rawValue: sum - moved]) { $1 }
                }
                .onEnded { _ in weightsAtDragStart = nil })
    }

    /// An annotated picture takes the place of both pages, so there is nothing to switch then.
    private var barHeight: CGFloat { model.annotation == nil ? DS.Size.tabStrip : 26 }

    private func bottomBar(panelHeight: CGFloat) -> some View {
        ZStack {
            Color.clear
            if model.annotation == nil {
                PageSwitch(model: model, focus: model.focus, drawer: drawer)
                IconButton("gearshape", help: L("设置", "Settings"), tint: DS.Palette.text, size: 30, radius: 15) { model.closeDrawer(); model.openSettings() }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, DS.Space.margin)
            }
        }
        // Keeps clear of the handle at the lower edge.
        .padding(.bottom, model.annotation == nil ? 6 : 0)
        .frame(height: barHeight)
        .overlay(alignment: .bottom) {
            Capsule().fill(DS.Palette.text.opacity(0.35)).frame(width: 40, height: 3)
                .padding(.bottom, model.annotation == nil ? 2 : 11).allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .pointerStyle(.rowResize)
        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { drag in
                // The setting may be taller than this screen allows, so start from what is shown.
                let start = heightAtDragStart ?? panelHeight
                heightAtDragStart = start
                settings.panelHeight = max(start + drag.translation.height, DrawerController.minHeight)
                onResize()
            }
            .onEnded { _ in heightAtDragStart = nil })
    }

    private func errorBar(_ message: String) -> some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(message)
            Spacer()
            IconButton("xmark", help: L("关闭提示", "Dismiss")) { model.errorMessage = nil }
        }
        .padding(.leading, DS.Space.pane).padding(.trailing, DS.Space.s).padding(.vertical, DS.Space.xs)
        .background(DS.Palette.chip, in: Capsule())
        .padding([.horizontal, .top], DS.Space.margin)
    }
}

/// Leaves after four seconds. With the pointer on it, that time stands still.
private struct UndoToast: View {
    let model: AppModel
    let step: AppModel.Undoable
    @State private var hasPointer = false
    @State private var left = 4.0

    var body: some View {
        Toast(message: step.message, undoTip: L("撤销（⌘Z）", "Undo (⌘Z)")) { model.undo() }
            .onHover { hasPointer = $0 }
            .task(id: hasPointer) {
                guard !hasPointer else { return }
                let began = ProcessInfo.processInfo.systemUptime
                try? await Task.sleep(for: .seconds(left))
                if Task.isCancelled {
                    // Enough to come back to it.
                    left = max(left - (ProcessInfo.processInfo.systemUptime - began), 1)
                } else {
                    model.dismissUndo(step.id)
                }
            }
    }
}
