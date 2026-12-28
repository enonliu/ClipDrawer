import ClipDrawerCore
import SwiftUI

public struct RootView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: AppSettings
    @ObservedObject var drawer: DrawerState
    var onResize: () -> Void
    @State private var heightAtDragStart: Double?
    @State private var weightsAtDragStart: (Double, Double)?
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
                } else {
                    switch drawer.page {
                    case .clipboard: columns(width: geometry.size.width)
                    case .focus: FocusPage(model: model, focus: model.focus, drawer: drawer)
                    }
                }
                bottomBar(panelHeight: geometry.size.height)
            }
            .overlay(alignment: .bottom) {
                if let step = model.undoable {
                    UndoToast(model: model, step: step).id(step.id).padding(.bottom, barHeight + 6)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(DS.Motion.resolve(DS.Motion.land, reduceMotion: reduceMotion), value: model.undoable?.id)
            .font(DS.Typeface.body)
            .foregroundStyle(DS.Palette.text)
            .panelSurface()
        }
        .clipped()
        .ignoresSafeArea()
        .environment(\.locale, Language.current.locale)
        // The columns do not watch the settings, so they are made again.
        .id(Language.current)
    }

    private func columns(width: CGFloat) -> some View {
        let visible = settings.visibleColumns
        let total = visible.reduce(0) { $0 + settings.weight($1) }
        return HStack(spacing: 0) {
            ForEach(Array(visible.enumerated()), id: \.element) { index, column in
                content(column)
                    .padding(.top, DS.Space.s)
                    .frame(width: max(0, width * settings.weight(column) / total))
                    .overlay(alignment: .trailing) {
                        if index < visible.count - 1 {
                            divider(column, visible[index + 1], perPoint: total / width)
                        }
                    }
                    .zIndex(Double(visible.count - index))
            }
        }
    }

    @ViewBuilder private func content(_ column: Column) -> some View {
        switch column {
        case .history: HistoryColumn(model: model, drawer: drawer)
        case .favorites: FavoritesColumn(model: model, drawer: drawer)
        case .notes: NotesColumn(model: model, drawer: drawer)
        }
    }

    private func divider(_ left: Column, _ right: Column, perPoint: Double) -> some View {
        DS.Palette.line.frame(width: 1).padding(.top, DS.Space.s)
            .overlay {
                Color.clear.frame(width: 9).contentShape(Rectangle())
                    .pointerStyle(.columnResize)
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { drag in
                            let start = weightsAtDragStart ?? (settings.weight(left), settings.weight(right))
                            weightsAtDragStart = start
                            let sum = start.0 + start.1
                            let least = min(160 * perPoint, sum / 2)
                            let moved = min(max(start.0 + drag.translation.width * perPoint, least), sum - least)
                            settings.columnWeights.merge(
                                [left.rawValue: moved, right.rawValue: sum - moved]) { $1 }
                        }
                        .onEnded { _ in weightsAtDragStart = nil })
            }
    }

    /// An annotated picture takes the place of both pages, so there is nothing to switch then.
    private var barHeight: CGFloat { model.annotation == nil ? 44 : 26 }

    private func bottomBar(panelHeight: CGFloat) -> some View {
        ZStack {
            Color.clear
            VStack(spacing: 6) {
                if model.annotation == nil { PageSwitch(model: model, focus: model.focus, drawer: drawer) }
                Capsule().fill(DS.Palette.strongHover).frame(width: 44, height: 4)
            }
            HStack {
                Spacer()
                IconButton("gearshape", help: L("设置", "Settings"), size: 22) { model.closeDrawer(); model.openSettings() }
            }
            .padding(.trailing, DS.Space.l)
        }
        .frame(height: barHeight)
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
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(.yellow.opacity(0.15))
    }
}

private struct UndoToast: View {
    let model: AppModel
    let step: AppModel.Undoable

    var body: some View {
        Toast(message: step.message) { model.undo() }
            .task {
                try? await Task.sleep(for: .seconds(4))
                if !Task.isCancelled { model.dismissUndo(step.id) }
            }
    }
}
