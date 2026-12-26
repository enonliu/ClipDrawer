import SwiftUI

public struct RootView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: AppSettings
    @ObservedObject var drawer: DrawerState
    var onResize: () -> Void
    @State private var heightAtDragStart: Double?
    @State private var weightsAtDragStart: (Double, Double)?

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
                columns(width: geometry.size.width)
                bottomBar
            }
            .overlay(alignment: .bottom) {
                if let step = model.undoable { UndoBar(model: model, step: step).id(step.id).padding(.bottom, 34) }
            }
            .background(Color(nsColor: .windowBackgroundColor))
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12))
            .offset(y: drawer.isOpen ? 0 : -geometry.size.height)
        }
        .clipped()
        .ignoresSafeArea()
    }

    private func columns(width: CGFloat) -> some View {
        let visible = settings.visibleColumns
        let total = visible.reduce(0) { $0 + settings.weight($1) }
        return HStack(spacing: 0) {
            ForEach(Array(visible.enumerated()), id: \.element) { index, column in
                content(column)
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
        case .todos: TodoColumn(model: model, drawer: drawer)
        case .notes: NotesColumn(model: model, drawer: drawer)
        }
    }

    private func divider(_ left: Column, _ right: Column, perPoint: Double) -> some View {
        Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: 1)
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

    private var bottomBar: some View {
        ZStack {
            Color.primary.opacity(0.04)
            Capsule().fill(.tertiary).frame(width: 44, height: 4)
            HStack {
                Spacer()
                IconButton("gearshape", help: "设置") { model.closeDrawer(); model.openSettings() }
            }
            .padding(.trailing, 8)
        }
        .frame(height: 24)
        .contentShape(Rectangle())
        .pointerStyle(.rowResize)
        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { drag in
                let start = heightAtDragStart ?? settings.panelHeight
                heightAtDragStart = start
                settings.panelHeight = max(start + drag.translation.height, DrawerController.minHeight)
                onResize()
            }
            .onEnded { _ in heightAtDragStart = nil })
    }

    private func errorBar(_ message: String) -> some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(message).font(.callout)
            Spacer()
            IconButton("xmark", help: "关闭提示") { model.errorMessage = nil }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(.yellow.opacity(0.15))
    }
}

private struct UndoBar: View {
    let model: AppModel
    let step: AppModel.Undoable

    var body: some View {
        HStack(spacing: 12) {
            Text(step.message)
            Button("撤销") { model.undo() }.buttonStyle(.link)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { model.dismissUndo(step.id) }
        }
    }
}
