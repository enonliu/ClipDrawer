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

extension TodoGroup {
    var color: Color {
        switch self {
        case .inbox: return DS.Palette.inbox
        case .today: return DS.Palette.today
        case .waiting: return DS.Palette.waiting
        case .later: return DS.Palette.later
        }
    }

    var picture: Picture {
        switch self {
        case .inbox: return .inbox
        case .today: return .today
        case .waiting: return .waiting
        case .later: return .later
        }
    }
}

/// Four lamps, one for each group. The one that is lit shows its to-dos below, and without one all of them are listed.
struct TodoColumn: View {
    @ObservedObject var model: AppModel
    @ObservedObject var drawer: DrawerState
    @ObservedObject var focus: FocusModel
    let light: FocusLight
    @State private var query = ""
    @State private var draft = ""
    @State private var showsDone = false
    /// The group whose button is under the pointer in a row.
    @State private var hinted: TodoGroup?
    @FocusState private var isTyping: Bool
    @Environment(\.lights) private var lights
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var search: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// A search looks into all groups.
    private var lit: TodoGroup? { search.isEmpty ? drawer.todoGroup : nil }
    private var color: Color { lit?.color ?? DS.Palette.all }

    private func filter(_ todos: [Todo]) -> [Todo] {
        search.isEmpty ? todos : todos.filter { $0.title.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        GeometryReader { geometry in
            let isLow = geometry.size.height < 330
            let lamps = Lamps(width: geometry.size.width - 2 * DS.Space.list, lit: lit)
            VStack(spacing: 0) {
                ColumnHeader(title: L("待办", "To-Dos"), count: model.todos.filter { $0.doneAt == nil }.count) {
                    ExpandingSearch(prompt: L("搜索待办", "Search to-dos"), text: $query)
                }
                .padding(.leading, DS.Space.pane).padding(.trailing, DS.Space.l)
                HStack(spacing: Lamps.gap) {
                    ForEach(TodoGroup.allCases, id: \.self) { group in
                        GroupLamp(group: group, count: model.todos(in: group).count, isLit: group == lit, isLow: isLow,
                                  isHinted: hinted == group, isWorkedOn: focus.isWorking && workedOn?.group == group,
                                  choose: { animate(DS.Motion.page) { drawer.todoGroup = lit == group ? nil : group; query = "" } },
                                  drop: { drop(group, onto: nil) })
                            .frame(width: lamps.width(of: group))
                    }
                }
                .frame(height: isLow ? 44 : 100).padding(.horizontal, DS.Space.list)
                field(height: isLow ? 36 : 44).padding(.horizontal, DS.Space.list).padding(.vertical, isLow ? DS.Space.xs : DS.Space.l)
                // A low drawer has no room for a shelf below the list, so there it comes at the end of it.
                let found = found, shelf = DoneShelf(model: model, todos: filter(model.doneTodos), isOpen: $showsDone, height: min(136, geometry.size.height * 0.3), isLow: isLow)
                list(found) { if isLow, !found.isEmpty { shelf.padding(.horizontal, -DS.Space.list) } }.frame(maxHeight: .infinity)
                if !isLow || found.isEmpty { shelf }
            }
            .pane()
            .background { GroupLight(color: color, x: DS.Space.list + lamps.middle) }
        }
        .animation(DS.Motion.resolve(DS.Motion.page, reduceMotion: reduceMotion), value: lit)
        .onChange(of: drawer.openings) { query = "" }
        .onAppear { draft = drawer.todoDraft }
        .onChange(of: draft) { drawer.todoDraft = draft }
    }

    private var workedOn: Todo? { model.todos.first { $0.id == focus.todo && $0.doneAt == nil } }

    private func field(height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.row, style: .continuous)
        return HStack(spacing: DS.Space.m) {
            Image(systemName: "plus").font(.system(size: 14, weight: .medium)).frame(width: 20)
                .rotationEffect(.degrees(isTyping ? 90 : 0))
                .foregroundStyle(color).accessibilityHidden(true)
            TextField(L("记到\((lit ?? .inbox).title)，按回车", "Add to \((lit ?? .inbox).title), press Return"), text: $draft)
                .textFieldStyle(.plain).font(DS.Typeface.entry)
                .focused($isTyping)
                .onSubmit(add)
            if !draft.isEmpty {
                Button(action: add) {
                    Text(L("记下", "Add")).font(DS.Typeface.section).foregroundStyle(DS.Palette.onAccent)
                        .padding(.horizontal, DS.Space.m).frame(height: 26)
                        .background(color, in: RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous))
                }
                .buttonStyle(PressFeedback())
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .padding(.leading, DS.Space.rowInset).padding(.trailing, 9).frame(height: height)
        .background(isTyping ? DS.Palette.strongHover : DS.Palette.field, in: shape)
        .overlay { shape.strokeBorder(color.opacity(isTyping ? 0.6 : 0), lineWidth: 1.5) }
        .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: isTyping)
        .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: draft.isEmpty)
    }

    private func add() {
        // Kept when it could not be stored, so nothing has to be typed again.
        animate { if model.addTodo(draft, to: lit ?? .inbox) != nil { draft = "" } }
    }

    private func animate(_ animation: Animation = DS.Motion.move, _ action: () -> Void) {
        withAnimation(DS.Motion.resolve(animation, reduceMotion: reduceMotion), action)
    }

    // MARK: The list

    private var found: [(TodoGroup, [Todo])] {
        (lit.map { [$0] } ?? TodoGroup.allCases).map { ($0, filter(model.todos(in: $0))) }.filter { !$0.1.isEmpty }
    }

    private func list(_ found: [(TodoGroup, [Todo])], @ViewBuilder end: () -> some View) -> some View {
        let now = Date()
        return ZStack {
            if found.isEmpty { nothing(now: now).id(lit) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(found, id: \.0) { group, todos in
                        VStack(alignment: .leading, spacing: 0) {
                            if lit == nil { title(of: group, count: todos.count, isFirst: group == found.first?.0) }
                            rows(todos, in: group, now: now)
                        }
                        .contentShape(Rectangle())
                        .onDrop(of: [.clipDrawerItem], isTargeted: nil) { _ in drop(group, onto: nil) }
                        .transition(.intoFocus())
                    }
                    end()
                }
                .padding(.horizontal, DS.Space.list).padding(.bottom, DS.Space.pane)
            }
            .scrollIndicators(.never)
            .fadesOut()
            .allowsHitTesting(!found.isEmpty)
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(FocusLight.space)) } action: { light.list = $0 }
    }

    private func title(of group: TodoGroup, count: Int, isFirst: Bool) -> some View {
        HStack(spacing: DS.Space.m) {
            Image(systemName: group.symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(group.color).frame(width: 20)
            HStack(spacing: DS.Space.s) {
                Text(group.title).font(DS.Typeface.section).foregroundStyle(DS.Palette.secondaryText)
                Text("\(count)").font(DS.Typeface.caption.monospacedDigit()).foregroundStyle(DS.Palette.faintText)
            }
        }
        .padding(.horizontal, DS.Space.rowInset).padding(.top, isFirst ? 0 : DS.Space.groupAbove + DS.Space.s).padding(.bottom, DS.Space.s)
    }

    private func rows(_ todos: [Todo], in group: TodoGroup, now: Date) -> some View {
        let chosen = focus.todo, isWorking = focus.isWorking
        let isPaused = focus.timer.phase == .focus && !focus.timer.isRunning && !focus.timer.isUntouched
        return SeparatedRows(items: todos, leading: DS.Space.rowInset + 32) { todo in
            TodoRow(model: model, todo: todo, now: now, light: light, state: todo.id != chosen ? .none : isWorking ? .working : isPaused ? .paused : .chosen,
                    hint: { hinted = $0 })
                .onDrag { model.drag(todo) }
                .onDrop(of: [.clipDrawerItem], isTargeted: nil) { _ in drop(group, onto: todo.id) }
        }
    }

    @ViewBuilder private func nothing(now: Date) -> some View {
        if !search.isEmpty {
            EmptyHint(text: L("没有找到", "Nothing found"))
        } else {
            let words = nothingWords(now: now)
            EmptyPicture(picture: lit?.picture ?? .today, color: color, title: words.0, detail: words.1)
        }
    }

    private func nothingWords(now: Date) -> (String, String) {
        switch lit {
        case .inbox: return (L("收集箱是空的", "The inbox is empty"), L("想到什么，先记在这里", "Whatever comes to mind goes here first"))
        case .today:
            if model.doneTodos.contains(where: { $0.group == .today && Calendar.current.isDate($0.doneAt!, inSameDayAs: now) }) {
                return (L("今天清空了", "All done for today"), L("剩下的时间是自己的", "The rest of the day is yours"))
            }
            return (L("今天还没有安排", "Nothing planned for today"), L("记一件，或者从别的灯拖过来", "Add something, or drag it here from another lamp"))
        case .waiting: return (L("没有在等的事", "Nothing to wait for"), L("交给别人的、等回复的放这里", "For what others do, and answers to come"))
        case .later: return (L("以后的事放这里", "For some other time"), L("不急着做，也不会忘", "No hurry, and not forgotten"))
        case nil: return (L("都做完了", "Everything is done"), L("记一件新的，或者歇一会儿", "Add something new, or take a rest"))
        }
    }

    private func drop(_ group: TodoGroup, onto target: UUID?) -> Bool {
        guard let id = model.dragged, model.todos.contains(where: { $0.id == id }) else { return false }
        animate { model.moveTodo(id, to: group, onto: target) }
        return true
    }
}

/// How wide each lamp is, and where the middle of the lit one is.
private struct Lamps {
    static let gap: CGFloat = 12
    let width: CGFloat
    let lit: TodoGroup?
    private static let wide: CGFloat = 2.1

    private var unit: CGFloat { max(0, (width - 3 * Self.gap) / (lit == nil ? 4 : 3 + Self.wide)) }

    func width(of group: TodoGroup) -> CGFloat { group == lit ? unit * Self.wide : unit }

    var middle: CGFloat {
        guard let lit, let index = TodoGroup.allCases.firstIndex(of: lit) else { return width / 2 }
        return CGFloat(index) * (unit + Self.gap) + unit * Self.wide / 2
    }
}

private struct GroupLamp: View {
    let group: TodoGroup
    let count: Int
    let isLit: Bool
    let isLow: Bool
    let isHinted: Bool
    let isWorkedOn: Bool
    let choose: () -> Void
    let drop: () -> Bool
    @State private var hovering = false
    @State private var isTargeted = false
    @State private var arrivals = 0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.tile, style: .continuous), glows = isLit || isTargeted || isHinted
        Button(action: choose) {
            Group { if isLow { line } else { tile } }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    let strength = colorScheme == .dark ? 0.34 : 0.22
                    shape.fill(hovering && !isLit ? DS.Palette.strongHover : DS.Palette.hover)
                    shape.fill(EllipticalGradient(colors: [group.color.opacity(strength), group.color.opacity(strength * 0.35)], center: UnitPoint(x: 0.72, y: 0),
                                                  startRadiusFraction: 0, endRadiusFraction: 0.9)).opacity(glows ? 1 : 0)
                }
                .overlay { shape.strokeBorder(group.color, lineWidth: isTargeted ? 2 : 1.5).opacity(isTargeted || isHinted ? 1 : 0) }
                .sweep(arrivals, color: group.color, radius: DS.Radius.tile)
                .clipShape(shape).contentShape(shape)
        }
        .buttonStyle(PressFeedback())
        .onHover { hovering = $0 }
        .onDrop(of: [.clipDrawerItem], isTargeted: $isTargeted) { _ in drop() }
        .onChange(of: count) { before, now in if now > before { arrivals += 1 } }
        .lightTarget(.group(group))
        .animation(DS.Motion.hover, value: hovering)
        .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: isTargeted || isHinted)
        .accessibilityLabel(L("\(group.title)，\(count) 件", "\(group.title), \(count)"))
        .accessibilityAddTraits(isLit ? .isSelected : [])
    }

    private var symbol: some View {
        Image(systemName: group.symbol).foregroundStyle(group.color).offset(y: isHinted && !reduceMotion ? 3 : 0)
    }

    private var number: some View {
        Text("\(count)").contentTransition(.numericText(value: Double(count)))
            .foregroundStyle(count == 0 ? DS.Palette.faintText : isLit ? DS.Palette.text : DS.Palette.secondaryText)
            .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: count)
    }

    private var name: some View {
        Text(group.title).font(DS.Typeface.bodyStrong).foregroundStyle(isLit ? DS.Palette.text : DS.Palette.secondaryText).lineLimit(1).minimumScaleFactor(0.75)
    }

    private var tile: some View {
        GeometryReader { geometry in
            let isNarrow = geometry.size.width < 76, inset = isNarrow ? DS.Space.s : DS.Space.l, hasPicture = isLit && geometry.size.width > 140
            ZStack(alignment: .topLeading) {
                if hasPicture {
                    LinePicture(picture: group.picture, color: group.color).frame(width: 122, height: 84)
                        .position(x: geometry.size.width - 69, y: geometry.size.height - 50)
                        .transition(.scale(scale: 0.8, anchor: .bottomTrailing).combined(with: .opacity))
                }
                HStack(alignment: .top, spacing: isNarrow ? 2 : DS.Space.s) {
                    number.font(.system(size: !isNarrow ? 30 : count > 9 ? 17 : 24, weight: .light).monospacedDigit()).fixedSize().frame(height: 30)
                    if isWorkedOn { Circle().fill(DS.Palette.ring).frame(width: 6, height: 6).padding(.top, 3).transition(.scale) }
                    Spacer(minLength: 0)
                    // No room for both the symbol and the dot in a narrow one.
                    if !hasPicture, !(isNarrow && isWorkedOn) { symbol.font(.system(size: isNarrow ? 11 : 14, weight: .medium)).padding(.top, 7).transition(.opacity) }
                }
                .padding(.horizontal, inset).padding(.top, 14)
                name.padding(.horizontal, inset).padding(.bottom, 14).frame(maxHeight: .infinity, alignment: .bottomLeading)
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }
    }

    private var line: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DS.Space.s) { symbol.font(.system(size: 13, weight: .medium)); name.fixedSize(); number.font(DS.Typeface.body.monospacedDigit()) }
            HStack(spacing: DS.Space.s) { symbol.font(.system(size: 13, weight: .medium)); number.font(DS.Typeface.body.monospacedDigit()) }
        }
        .padding(.horizontal, DS.Space.s)
    }
}

/// What has been done stays at the bottom of the column, out of the way.
private struct DoneShelf: View {
    let model: AppModel
    let todos: [Todo]
    @Binding var isOpen: Bool
    let height: CGFloat
    let isLow: Bool
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !todos.isEmpty {
            VStack(spacing: 0) {
                DS.Palette.line.frame(height: 1).padding(.horizontal, DS.Space.rowInset)
                HStack(spacing: DS.Space.m) {
                    Button { withAnimation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion)) { isOpen.toggle() } } label: {
                        HStack(spacing: DS.Space.m) {
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                                .rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 20)
                            HStack(spacing: DS.Space.s) {
                                Text(L("已完成", "Done")).font(DS.Typeface.bodyStrong)
                                Text("\(todos.count)").font(DS.Typeface.caption.monospacedDigit()).foregroundStyle(DS.Palette.faintText)
                                    .contentTransition(.numericText(value: Double(todos.count)))
                            }
                            Spacer(minLength: DS.Space.s)
                            if !isOpen { beads }
                        }
                        .foregroundStyle(hovering ? DS.Palette.text : DS.Palette.secondaryText)
                        .frame(maxHeight: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering = $0 }
                    .accessibilityLabel(L("已完成，\(todos.count) 件", "Done, \(todos.count)"))
                    if isOpen {
                        Menu(L("清空", "Clear")) { Button(L("确认清空已完成", "Clear All Done"), role: .destructive) { model.clearDoneTodos() } }
                            .menuStyle(.borderlessButton).fixedSize().font(DS.Typeface.caption)
                    }
                }
                .frame(height: isLow ? 36 : 52).padding(.horizontal, DS.Space.rowInset)
                .lightTarget(.done)
                if isOpen {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            let now = Date()
                            SeparatedRows(items: todos, leading: DS.Space.rowInset + 32) { TodoRow(model: model, todo: $0, now: now) }
                        }
                    }
                    .scrollIndicators(.never).fadesOut()
                    .frame(height: height).transition(.opacity)
                }
            }
            .padding(.horizontal, DS.Space.list)
            .animation(DS.Motion.hover, value: hovering)
        }
    }

    /// One for each, in the light of its group.
    private var beads: some View {
        HStack(spacing: 6) {
            ForEach(todos.prefix(10)) { Circle().fill($0.group.color).frame(width: 8, height: 8).transition(.scale) }
        }
        .accessibilityHidden(true)
    }
}

/// Beside the to-do being worked on. A view of its own, so only this is drawn again every second.
private struct TimeLeft: View {
    @ObservedObject var focus: FocusModel

    var body: some View {
        HStack(spacing: DS.Space.s) {
            if !focus.isWorking { Text(L("已暂停", "Paused")).font(DS.Typeface.caption).foregroundStyle(DS.Palette.faintText) }
            RollingTime(seconds: focus.secondsLeft).font(DS.Typeface.entryStrong.monospacedDigit())
                .foregroundStyle(focus.isWorking ? DS.Palette.ringText : DS.Palette.secondaryText)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(focus.isWorking ? L("专注中", "Focusing") : L("已暂停", "Paused"))
        .accessibilityValue(FocusModel.clock(focus.secondsLeft))
    }
}

private struct TodoRow: View {
    let model: AppModel
    let todo: Todo
    let now: Date
    var light: FocusLight?
    var state = TimerState.none
    /// Tells which group the button under the pointer leads to.
    var hint: (TodoGroup?) -> Void = { _ in }

    /// What the timer has to do with it.
    enum TimerState { case none, chosen, working, paused }

    /// Checked off a moment ago, and about to leave the list.
    @State private var isLeaving = false
    @State private var editing = false
    @State private var pickingDate = false
    @State private var pickedDate = Date()

    @Environment(\.lights) private var lights
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isDone: Bool { todo.doneAt != nil }
    private var isWorking: Bool { state == .working && !isDone }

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
                CheckCircle(isDone: isDone || isLeaving, tint: isWorking ? DS.Palette.ring : todo.group.color,
                            label: isDone ? L("恢复", "Restore") : L("完成", "Complete"), action: check)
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
                if state != .none, !isDone {
                    Group {
                        if state == .chosen {
                            Text(L("已选", "Chosen")).font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText)
                        } else {
                            TimeLeft(focus: model.focus)
                        }
                    }
                    .fixedSize().opacity(hovering && !editing ? 0 : 1)
                }
                if let due = todo.due, !isDone {
                    Text(dueLabel(due)).font(DS.Typeface.caption).foregroundStyle(due < model.today ? DS.Palette.overdue : DS.Palette.secondaryText)
                        .padding(.horizontal, DS.Space.s).frame(height: 20).background(DS.Palette.field, in: Capsule()).fixedSize()
                        .opacity(hovering && !editing ? 0 : 1)
                }
            }
            .padding(.horizontal, DS.Space.rowInset).padding(.vertical, DS.Space.rowPadding)
            .frame(maxWidth: .infinity, minHeight: DS.Size.todoRow)
            .background { wash }
            .overlay(alignment: .trailing) {
                if hovering && !editing { actions.padding(.trailing, DS.Space.m) }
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

    private var focusLabel: String {
        switch state {
        case .working: return L("暂停", "Pause")
        case .paused: return L("继续", "Resume")
        default: return L("为它专注", "Focus on This")
        }
    }

    /// The same as the button below the time, once that is about this to-do.
    private func focus() {
        light?.beganInRow = true
        model.focus.toggle(for: todo.id)
    }

    /// The mark is drawn and the line goes through the title before the to-do leaves the list.
    private func check() {
        guard !isDone, !reduceMotion else { animate { model.setDone(todo, !isDone) }; return }
        guard !isLeaving else { return }
        lights?.fly(to: .done, color: todo.group.color)
        withAnimation(DS.Motion.page) { isLeaving = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) { animate { model.setDone(todo, true) } }
    }

    private func move(to group: TodoGroup) {
        hint(nil)
        lights?.fly(to: .group(group), color: group.color)
        animate { model.moveTodo(todo.id, to: group) }
    }

    /// Light that goes on to the ring of the timer. A row that is not joined to it has round corners on both sides.
    @ViewBuilder private var wash: some View {
        if isWorking {
            let end = light?.rowEnd == nil ? DS.Radius.row : 0
            UnevenRoundedRectangle(topLeadingRadius: DS.Radius.row, bottomLeadingRadius: DS.Radius.row, bottomTrailingRadius: end,
                                   topTrailingRadius: end, style: .continuous)
                .fill(LinearGradient(colors: [DS.Palette.ring.opacity(0.05), DS.Palette.ring.opacity(0.27)], startPoint: .leading, endPoint: .trailing))
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(FocusLight.space)) } action: { light?.place(todo.id, at: $0) }
                .onDisappear { light?.leave(todo.id) }
                .transition(.opacity)
        } else if state != .none, !isDone {
            RoundedRectangle(cornerRadius: DS.Radius.row, style: .continuous).fill(DS.Palette.hover)
        }
    }

    private var details: String {
        let edited = DateLabel.edited(todo.lastEdited, now: now)
        guard let rounds = todo.rounds else { return edited }
        return edited + L("，专注 \(rounds) 轮", ". Rounds: \(rounds)")
    }

    /// Shortens the title to leave room for the actions. The full title still sets the height,
    /// so rows do not move when the pointer passes over them.
    private func title(hovering: Bool) -> some View {
        let text = Text(todo.title).font(DS.Typeface.entry), isStruck = isDone || isLeaving
        let whole = ZStack(alignment: .topLeading) {
            text.lineLimit(3).foregroundStyle(DS.Palette.text).opacity(isStruck ? 0 : 1)
            text.strikethrough().lineLimit(3).foregroundStyle(DS.Palette.secondaryText)
                .mask(alignment: .leading) { Rectangle().scaleEffect(x: isStruck ? 1 : 0, anchor: .leading) }
                .accessibilityHidden(true)
        }
        return whole
            .opacity(hovering ? 0 : 1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topLeading) {
                if hovering {
                    whole.padding(.trailing, actionsWidth)
                        .accessibilityHidden(true)
                }
            }
    }

    /// What `actions` covers: buttons 24 points wide and 1 apart, with a small gap before them.
    private var actionsWidth: CGFloat { (isDone ? 1 : CGFloat(TodoGroup.allCases.count) + 2) * 25 + DS.Space.m }

    private var actions: some View {
        ActionCluster {
            if !isDone {
                IconButton(isWorking ? "pause.fill" : "play.fill", help: focusLabel, tint: isWorking ? DS.Palette.ringText : nil, size: 24) { focus() }
                ForEach(TodoGroup.allCases.filter { $0 != todo.group }, id: \.self) { group in
                    MoveButton(group: group, hint: hint) { move(to: group) }
                        .onDrag { hint(nil); return model.drag(todo) } preview: {
                            Text(todo.title).font(DS.Typeface.entry).lineLimit(1).frame(maxWidth: 260)
                                .padding(.horizontal, DS.Space.l).frame(height: 40).background(DS.Palette.popover, in: Capsule())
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
}

/// Moves a to-do with a click, and can be held and dragged to a lamp too. It is not a `Button`, which would keep the drag to itself.
private struct MoveButton: View {
    let group: TodoGroup
    let hint: (TodoGroup?) -> Void
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let label = L("移到\(group.title)", "Move to \(group.title)")
        Image(systemName: group.symbol).font(.system(size: 13, weight: .medium))
            .foregroundStyle(hovering ? group.color : DS.Palette.secondaryText)
            .frame(width: 24, height: 24)
            .background(hovering ? DS.Palette.strongHover : .clear, in: RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
            .onHover { hovering = $0; hint($0 ? group : nil) }
            .onDisappear { if hovering { hint(nil) } }
            .animation(DS.Motion.hover, value: hovering)
            .tip(label + L("：点一下，或按住拖到上面的灯", ": click, or drag it to its lamp above"))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
    }
}
