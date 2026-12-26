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
}

struct TodoColumn: View {
    @ObservedObject var model: AppModel
    @ObservedObject var drawer: DrawerState
    @State private var query: String?
    @State private var draft = ""
    @State private var showsDone = false

    private func filter(_ todos: [Todo]) -> [Todo] {
        guard let q = query?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty else { return todos }
        return todos.filter { $0.title.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            ColumnHeader(title: "待办", query: $query) {}
            TextField("记下一件事，按回车", text: $draft)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 12).padding(.bottom, 6)
                .onSubmit { model.addTodo(draft); draft = "" }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(TodoGroup.allCases, id: \.self) { group($0) }
                    done
                }
                .padding(.horizontal, 6).padding(.bottom, 10)
            }
        }
        .onChange(of: drawer.openings) { query = nil }
    }

    private func group(_ group: TodoGroup) -> some View {
        let todos = filter(model.todos(in: group))
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(group.title)
                if !todos.isEmpty { Text("\(todos.count)").foregroundStyle(.tertiary) }
                Spacer()
            }
            .font(.caption).foregroundStyle(.secondary)
            .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 2)
            ForEach(todos) { todo in
                TodoRow(model: model, todo: todo)
                    .draggable(todo.id.uuidString)
                    .dropDestination(for: String.self) { ids, _ in drop(ids, group, before: todo.id) }
            }
        }
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { ids, _ in drop(ids, group, before: nil) }
    }

    private func drop(_ ids: [String], _ group: TodoGroup, before target: UUID?) -> Bool {
        guard let id = ids.first.flatMap(UUID.init(uuidString:)),
              model.todos.contains(where: { $0.id == id }) else { return false }
        model.moveTodo(id, to: group, before: target)
        return true
    }

    @ViewBuilder private var done: some View {
        let todos = filter(model.doneTodos)
        if !todos.isEmpty {
            HStack {
                Button { showsDone.toggle() } label: {
                    Label("已完成 \(todos.count)", systemImage: showsDone ? "chevron.down" : "chevron.right")
                }
                .buttonStyle(.plain)
                Spacer()
                if showsDone {
                    Menu("清空") { Button("确认清空已完成", role: .destructive) { model.clearDoneTodos() } }
                        .menuStyle(.borderlessButton).fixedSize()
                }
            }
            .font(.caption).foregroundStyle(.secondary)
            .padding(.horizontal, 8).padding(.top, 10)
            if showsDone { ForEach(todos) { TodoRow(model: model, todo: $0) } }
        }
    }
}

private struct TodoRow: View {
    let model: AppModel
    let todo: Todo
    @State private var editing = false
    @State private var pickingDate = false
    @State private var pickedDate = Date()

    private var isDone: Bool { todo.doneAt != nil }

    var body: some View {
        HoverRow { hovering in
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                IconButton(isDone ? "checkmark.circle.fill" : "circle", help: isDone ? "恢复" : "完成") {
                    withAnimation(.easeOut(duration: 0.15)) { model.setDone(todo, !isDone) }
                }
                if editing {
                    InlineField(text: todo.title, prompt: "待办") { title in
                        if let title { model.rename(todo, to: title) }
                        editing = false
                    }
                } else {
                    Text(todo.title).lineLimit(3)
                        .strikethrough(isDone).foregroundStyle(isDone ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { if !isDone { editing = true } }
                }
                if let due = todo.due, !isDone { Text(dueLabel(due)).font(.caption).foregroundStyle(dueColor(due)) }
                if hovering && !editing { IconButton("xmark", help: "删除") { model.delete(todo) } }
            }
            .padding(.horizontal, 4).padding(.vertical, 2)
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
                    Button("选择日期…") {
                        pickedDate = todo.due.flatMap { Day.date($0) } ?? Date()
                        pickingDate = true
                    }
                    if todo.due != nil { Button("清除日期") { model.setDue(todo, nil) } }
                }
            }
            Divider()
            Button("删除", role: .destructive) { model.delete(todo) }
        }
    }

    private func dueLabel(_ due: String) -> String {
        if due == model.today { return "今天" }
        if due == Day.adding(1, to: Date()) { return "明天" }
        let parts = due.split(separator: "-").compactMap { Int($0) }
        return parts.count == 3 ? "\(parts[1])月\(parts[2])日" : due
    }

    private func dueColor(_ due: String) -> Color { due < model.today ? .red : .secondary }
}
