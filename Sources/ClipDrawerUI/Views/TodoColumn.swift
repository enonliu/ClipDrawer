import ClipDrawerCore
import SwiftUI

extension TodoGroup {
    var title: String {
        switch self {
        case .inbox: return L("收集箱", "Inbox")
        case .today: return L("今天", "Today")
        case .waiting: return L("等待", "Waiting")
        case .later: return L("以后", "Later")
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
    /// The to-do chosen for the timer, and whether it is being worked on right now.
    let focused: UUID?
    let isWorking: Bool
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
            ColumnHeader(title: L("待办", "To-Dos"), count: model.todos.filter { $0.doneAt == nil }.count) {
                ExpandingSearch(prompt: L("搜索待办", "Search to-dos"), text: $query)
            }
            .padding(.leading, DS.Space.pane).padding(.trailing, DS.Space.l)
            HStack(spacing: DS.Space.s) {
                Image(systemName: "plus").font(.system(size: 13, weight: .medium))
                    .foregroundStyle(DS.Palette.secondaryText).accessibilityHidden(true)
                TextField(L("记一件事，按回车", "Add a to-do, press Return"), text: $draft)
                    .textFieldStyle(.plain)
                    .onSubmit {
                        // Kept when it could not be stored, so nothing has to be typed again.
                        animate { if model.addTodo(draft) != nil { draft = "" } }
                    }
            }
            .padding(.horizontal, DS.Space.rowInset).frame(height: 40)
            .background(DS.Palette.field, in: RoundedRectangle(cornerRadius: DS.Radius.row, style: .continuous))
            .padding(.horizontal, DS.Space.list).padding(.bottom, DS.Space.s)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(TodoGroup.allCases, id: \.self) { group($0, now: now) }
                    done(now: now)
                }
                .padding(.horizontal, DS.Space.list).padding(.bottom, DS.Space.pane)
            }
            .scrollIndicators(.never)
            .fadesOut()
        }
        .onChange(of: drawer.openings) { query = "" }
        .onAppear { draft = drawer.todoDraft }
        .onChange(of: draft) { drawer.todoDraft = draft }
    }

    private func animate(_ action: () -> Void) {
        withAnimation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), action)
    }

    private func group(_ group: TodoGroup, now: Date) -> some View {
        let todos = filter(model.todos(in: group))
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(group.title).font(DS.Typeface.section)
                    .foregroundStyle(DS.Palette.faintText)
                if !todos.isEmpty { Text("\(todos.count)").font(DS.Typeface.caption.monospacedDigit()).foregroundStyle(DS.Palette.faintText) }
                Spacer()
            }
            .padding(.horizontal, DS.Space.rowInset)
            .padding(.top, group == TodoGroup.allCases.first ? DS.Space.s : DS.Space.groupAbove).padding(.bottom, DS.Space.groupBelow)
            ForEach(todos) { todo in
                TodoRow(model: model, todo: todo, now: now, isFocused: todo.id == focused, isWorking: isWorking)
                    .onDrag { model.drag(todo) }
                    .onDrop(of: [.clipDrawerItem], isTargeted: nil) { _ in drop(group, onto: todo.id) }
            }
        }
        .contentShape(Rectangle())
        .onDrop(of: [.clipDrawerItem], isTargeted: nil) { _ in drop(group, onto: nil) }
    }

    private func drop(_ group: TodoGroup, onto target: UUID?) -> Bool {
        guard let id = model.dragged, model.todos.contains(where: { $0.id == id }) else { return false }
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
                        Text(L("已完成", "Done")).font(DS.Typeface.section)
                        Text("\(todos.count)")
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer()
                if showsDone {
                    Menu(L("清空", "Clear")) { Button(L("确认清空已完成", "Clear All Done"), role: .destructive) { model.clearDoneTodos() } }
                        .menuStyle(.borderlessButton).fixedSize()
                }
            }
            .font(DS.Typeface.caption).foregroundStyle(DS.Palette.faintText)
            .padding(.horizontal, DS.Space.rowInset).padding(.top, DS.Space.groupAbove).padding(.bottom, DS.Space.groupBelow)
            if showsDone { ForEach(todos) { TodoRow(model: model, todo: $0, now: now) } }
        }
    }
}

/// Beside the to-do being worked on. A view of its own, so only this is drawn again every second.
private struct TimeLeft: View {
    @ObservedObject var focus: FocusModel

    var body: some View {
        RollingTime(seconds: focus.secondsLeft).font(DS.Typeface.entryStrong.monospacedDigit()).foregroundStyle(DS.Palette.ringText)
            .accessibilityLabel(L("专注中", "Focusing"))
    }
}

private struct TodoRow: View {
    let model: AppModel
    let todo: Todo
    let now: Date
    var isFocused = false
    var isWorking = false
    @State private var editing = false
    @State private var pickingDate = false
    @State private var pickedDate = Date()

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isDone: Bool { todo.doneAt != nil }

    private func animate(_ action: () -> Void) {
        withAnimation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), action)
    }

    private func pickDate() {
        pickedDate = todo.due.flatMap { Day.date($0) } ?? Date()
        pickingDate = true
    }

    var body: some View {
        HoverRow(minHeight: DS.Size.todoRow) { hovering in
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.m) {
                CheckCircle(isDone: isDone, label: isDone ? L("恢复", "Restore") : L("完成", "Complete")) { animate { model.setDone(todo, !isDone) } }
                VStack(alignment: .leading, spacing: DS.Space.line) {
                    if editing {
                        InlineField(text: todo.title, prompt: L("待办", "To-Dos"), isPlain: true) { title in
                            if let title { model.rename(todo, to: title) }
                            editing = false
                        }
                        .font(DS.Typeface.entry)
                    } else {
                        title(hovering: hovering)
                    }
                    Text(details)
                        .font(DS.Typeface.caption).foregroundStyle(DS.Palette.faintText).lineLimit(1)
                        .padding(.trailing, hovering && !editing ? actionsWidth : 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { if !isDone { editing = true } }
                if isFocused, !isDone {
                    Group {
                        if isWorking { TimeLeft(focus: model.focus) } else {
                            Text(L("已选", "Chosen")).font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText)
                        }
                    }
                    .fixedSize().opacity(hovering && !editing ? 0 : 1)
                }
                if let due = todo.due, !isDone {
                    Text(dueLabel(due)).font(DS.Typeface.caption).foregroundStyle(dueColor(due)).opacity(hovering && !editing ? 0 : 1)
                }
            }
            .padding(.horizontal, DS.Space.rowInset).padding(.vertical, DS.Space.rowPadding)
            .frame(maxWidth: .infinity, minHeight: DS.Size.todoRow)
            .background(!isFocused || isDone ? .clear : isWorking ? DS.Palette.ringWash : DS.Palette.hover, in: RoundedRectangle(cornerRadius: DS.Radius.row, style: .continuous))
            .overlay(alignment: .trailing) {
                if hovering && !editing { actions.padding(.trailing, DS.Space.xs) }
            }
        }
        .popover(isPresented: $pickingDate) {
            VStack {
                DatePicker("", selection: $pickedDate, displayedComponents: .date)
                    .datePickerStyle(.graphical).labelsHidden()
                Button(L("确定", "OK")) { model.setDue(todo, Day.string(pickedDate)); pickingDate = false }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(10)
        }
        .contextMenu {
            if isDone {
                Button(L("恢复", "Restore")) { model.setDone(todo, false) }
            } else {
                Button(focusLabel) { focus() }
                Button(L("编辑", "Edit")) { editing = true }
                Menu(L("移到", "Move to")) {
                    ForEach(TodoGroup.allCases.filter { $0 != todo.group }, id: \.self) { group in
                        Button(group.title) { model.moveTodo(todo.id, to: group) }
                    }
                }
                Menu(L("日期", "Date")) {
                    Button(L("今天", "Today")) { model.setDue(todo, model.today) }
                    Button(L("明天", "Tomorrow")) { model.setDue(todo, Day.adding(1, to: Date())) }
                    Button(L("一周后", "In a Week")) { model.setDue(todo, Day.adding(7, to: Date())) }
                    Button(L("选择日期…", "Choose Date…")) { pickDate() }
                    if todo.due != nil { Button(L("清除日期", "Clear Date")) { model.setDue(todo, nil) } }
                }
            }
            Divider()
            Button(L("删除", "Delete"), role: .destructive) { model.delete(todo) }
        }
    }

    private var focusLabel: String { L("为它专注", "Focus on This") }

    private func focus() { model.focus.start(for: todo.id) }

    private var details: String {
        let edited = DateLabel.edited(todo.lastEdited, now: now)
        guard let rounds = todo.rounds else { return edited }
        return edited + L("，专注 \(rounds) 轮", ". Rounds: \(rounds)")
    }

    /// Shortens the title to leave room for the actions. The full title still sets the height,
    /// so rows do not move when the pointer passes over them.
    private func title(hovering: Bool) -> some View {
        let text = Text(todo.title).font(DS.Typeface.entry).strikethrough(isDone)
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
    private var actionsWidth: CGFloat { (isDone ? 1 : CGFloat(TodoGroup.allCases.count) + 2) * 25 + DS.Space.xs }

    private var actions: some View {
        ActionCluster(ground: .none) {
            if !isDone {
                IconButton("play.fill", help: focusLabel, size: 24) { focus() }
                ForEach(TodoGroup.allCases.filter { $0 != todo.group }, id: \.self) { group in
                    IconButton(group.symbol, help: group.title, size: 24) {
                        animate { model.moveTodo(todo.id, to: group) }
                    }
                }
                IconButton("calendar", help: L("日期", "Date"), size: 24) { pickDate() }
            }
            IconButton("trash", help: L("删除", "Delete"), size: 24) { animate { model.delete(todo) } }
        }
    }

    private func dueLabel(_ due: String) -> String {
        if due == model.today { return L("今天", "Today") }
        if due == Day.adding(1, to: Date()) { return L("明天", "Tomorrow") }
        let parts = due.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return due }
        return DateLabel.monthAndDay(date)
    }

    private func dueColor(_ due: String) -> Color { due < model.today ? .red : DS.Palette.secondaryText }
}
