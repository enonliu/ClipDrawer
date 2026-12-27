import ClipDrawerCore
import SwiftUI

extension TodoGroup {
    var title: String {
        switch self {
        case .inbox: return "收集箱"
        case .today: return "今天"
        case .waiting: return "等待"
        case .later: return "以后"
        }
    }

    var symbol: String {
        switch self {
        case .inbox: return "tray"
        case .today: return "sun.max"
        case .waiting: return "hourglass"
        case .later: return "moon.zzz"
        }
    }
}

struct TodoColumn: View {
    @ObservedObject var model: AppModel
    @ObservedObject var drawer: DrawerState
    @State private var query = ""
    @State private var draft = ""
    @State private var showsDone = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func filter(_ todos: [Todo]) -> [Todo] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return q.isEmpty ? todos : todos.filter { $0.title.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        let now = Date()
        VStack(spacing: 0) {
            ColumnHeader(title: "待办", count: model.todos.filter { $0.doneAt == nil }.count) {
                ExpandingSearch(prompt: "搜索待办", text: $query)
            }
            .padding(.leading, 20).padding(.trailing, DS.Space.m)
            HStack(spacing: 10) {
                Image(systemName: "plus").font(.system(size: 13, weight: .medium))
                    .foregroundStyle(DS.Palette.secondaryText).accessibilityHidden(true)
                TextField("记一件事，按回车", text: $draft)
                    .textFieldStyle(.plain)
                    .onSubmit {
                        // Kept when it could not be stored, so nothing has to be typed again.
                        animate { if model.addTodo(draft) != nil { draft = "" } }
                    }
            }
            .padding(.horizontal, 10).frame(height: 36)
            .background(DS.Palette.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.leading, DS.Space.m).padding(.trailing, 10).padding(.bottom, DS.Space.xs)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(TodoGroup.allCases, id: \.self) { group($0, now: now) }
                    done(now: now)
                }
                .padding(.leading, DS.Space.m).padding(.trailing, 10).padding(.bottom, 10)
            }
            .scrollIndicators(.never)
        }
        .onChange(of: drawer.openings) { query = "" }
        .onAppear { draft = drawer.todoDraft }
        .onChange(of: draft) { drawer.todoDraft = draft }
    }

    private func animate(_ action: () -> Void) {
        withAnimation(DS.Motion.resolve(DS.Motion.land, reduceMotion: reduceMotion), action)
    }

    private func group(_ group: TodoGroup, now: Date) -> some View {
        let todos = filter(model.todos(in: group))
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(group.title).font(DS.Typeface.section)
                    .foregroundStyle(group == .today ? DS.Palette.text : DS.Palette.secondaryText)
                if !todos.isEmpty { Text("\(todos.count)").font(.system(size: 12)).foregroundStyle(DS.Palette.secondaryText) }
                Spacer()
            }
            .padding(.horizontal, 10).frame(height: 30)
            ForEach(todos) { todo in
                TodoRow(model: model, todo: todo, now: now)
                    .draggable(todo.id.uuidString)
                    .dropDestination(for: String.self) { ids, _ in drop(ids, group, onto: todo.id) }
            }
        }
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { ids, _ in drop(ids, group, onto: nil) }
    }

    private func drop(_ ids: [String], _ group: TodoGroup, onto target: UUID?) -> Bool {
        guard let id = ids.first.flatMap(UUID.init(uuidString:)),
              model.todos.contains(where: { $0.id == id }) else { return false }
        animate { model.moveTodo(id, to: group, onto: target) }
        return true
    }

    @ViewBuilder private func done(now: Date) -> some View {
        let todos = filter(model.doneTodos)
        if !todos.isEmpty {
            HStack {
                Button { animate { showsDone.toggle() } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                            .rotationEffect(.degrees(showsDone ? 90 : 0))
                        Text("已完成").font(DS.Typeface.section)
                        Text("\(todos.count)")
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer()
                if showsDone {
                    Menu("清空") { Button("确认清空已完成", role: .destructive) { model.clearDoneTodos() } }
                        .menuStyle(.borderlessButton).fixedSize()
                }
            }
            .font(.system(size: 12)).foregroundStyle(DS.Palette.secondaryText)
            .padding(.horizontal, 10).frame(height: 30)
            if showsDone { ForEach(todos) { TodoRow(model: model, todo: $0, now: now) } }
        }
    }
}

private struct TodoRow: View {
    let model: AppModel
    let todo: Todo
    let now: Date
    @State private var editing = false
    @State private var pickingDate = false
    @State private var pickedDate = Date()

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isDone: Bool { todo.doneAt != nil }

    private func animate(_ action: () -> Void) {
        withAnimation(DS.Motion.resolve(DS.Motion.land, reduceMotion: reduceMotion), action)
    }

    private func pickDate() {
        pickedDate = todo.due.flatMap { Day.date($0) } ?? Date()
        pickingDate = true
    }

    var body: some View {
        HoverRow(minHeight: DS.Size.todoRow, radius: 9) { hovering in
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                CheckCircle(isDone: isDone, label: isDone ? "恢复" : "完成") { animate { model.setDone(todo, !isDone) } }
                if editing {
                    InlineField(text: todo.title, prompt: "待办") { title in
                        if let title { model.rename(todo, to: title) }
                        editing = false
                    }
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        title(hovering: hovering)
                        Text(DateLabel.edited(todo.lastEdited, now: now))
                            .font(DS.Typeface.timestamp).foregroundStyle(DS.Palette.faintText).lineLimit(1)
                            .padding(.trailing, hovering ? actionsWidth : 0)
                    }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { if !isDone { editing = true } }
                }
                if let due = todo.due, !isDone {
                    Text(dueLabel(due)).font(DS.Typeface.caption).foregroundStyle(dueColor(due)).opacity(hovering ? 0 : 1)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .overlay(alignment: .trailing) {
                if hovering && !editing { actions.padding(.trailing, 3) }
            }
        }
        .popover(isPresented: $pickingDate) {
            VStack {
                DatePicker("", selection: $pickedDate, displayedComponents: .date)
                    .datePickerStyle(.graphical).labelsHidden()
                Button("确定") { model.setDue(todo, Day.string(pickedDate)); pickingDate = false }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(10)
        }
        .contextMenu {
            if isDone {
                Button("恢复") { model.setDone(todo, false) }
            } else {
                Button("编辑") { editing = true }
                Menu("移到") {
                    ForEach(TodoGroup.allCases.filter { $0 != todo.group }, id: \.self) { group in
                        Button(group.title) { model.moveTodo(todo.id, to: group) }
                    }
                }
                Menu("日期") {
                    Button("今天") { model.setDue(todo, model.today) }
                    Button("明天") { model.setDue(todo, Day.adding(1, to: Date())) }
                    Button("一周后") { model.setDue(todo, Day.adding(7, to: Date())) }
                    Button("选择日期…") { pickDate() }
                    if todo.due != nil { Button("清除日期") { model.setDue(todo, nil) } }
                }
            }
            Divider()
            Button("删除", role: .destructive) { model.delete(todo) }
        }
    }

    /// Shortens the title to leave room for the actions. The full title still sets the height,
    /// so rows do not move when the pointer passes over them.
    private func title(hovering: Bool) -> some View {
        let text = Text(todo.title).strikethrough(isDone)
        let color = isDone ? DS.Palette.secondaryText : DS.Palette.text
        return text.lineLimit(3)
            .foregroundStyle(hovering ? Color.clear : color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topLeading) {
                if hovering {
                    text.lineLimit(3).foregroundStyle(color)
                        .padding(.trailing, actionsWidth)
                        .accessibilityHidden(true)
                }
            }
    }

    /// What `actions` covers: buttons 24 points wide and 1 apart, with a small gap before them.
    private var actionsWidth: CGFloat { (isDone ? 1 : CGFloat(TodoGroup.allCases.count) + 1) * 25 + 3 }

    private var actions: some View {
        ActionCluster {
            if !isDone {
                ForEach(TodoGroup.allCases.filter { $0 != todo.group }, id: \.self) { group in
                    IconButton(group.symbol, help: group.title, size: 24) {
                        animate { model.moveTodo(todo.id, to: group) }
                    }
                }
                IconButton("calendar", help: "日期", size: 24) { pickDate() }
            }
            IconButton("trash", help: "删除", size: 24) { animate { model.delete(todo) } }
        }
    }

    private func dueLabel(_ due: String) -> String {
        if due == model.today { return "今天" }
        if due == Day.adding(1, to: Date()) { return "明天" }
        let parts = due.split(separator: "-").compactMap { Int($0) }
        return parts.count == 3 ? "\(parts[1])月\(parts[2])日" : due
    }

    private func dueColor(_ due: String) -> Color { due < model.today ? .red : DS.Palette.secondaryText }
}
