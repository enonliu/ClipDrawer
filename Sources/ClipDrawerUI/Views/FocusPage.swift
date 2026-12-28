import ClipDrawerCore
import SwiftUI

/// The to-dos, the timer that is set to work on one of them, and the sounds that play meanwhile.
/// The timer stands in the middle between two panes of the same width, right above the tabs.
struct FocusPage: View {
    let model: AppModel
    @ObservedObject var focus: FocusModel
    let drawer: DrawerState

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: DS.Space.gap) {
                TodoColumn(model: model, drawer: drawer, focused: focus.todo, isWorking: focus.isWorking).pane()
                FocusDial(model: model, focus: focus)
                    .frame(width: min(max(geometry.size.width * 0.29, DS.Size.tabs.width + 24), 430))
                SoundMixer(focus: focus).pane()
            }
        }
        .padding([.horizontal, .top], DS.Space.margin)
    }
}

// MARK: Timer

private struct FocusDial: View {
    @ObservedObject var model: AppModel
    @ObservedObject var focus: FocusModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isFocus: Bool { focus.timer.phase == .focus }

    private let button: CGFloat = 46, inset: CGFloat = 6

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: DS.Space.margin) {
                disc(min(geometry.size.width, geometry.size.height - button - 2 * inset - DS.Space.margin, 356))
                controls
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func disc(_ size: CGFloat) -> some View {
        let size = max(size, 60), line = size * 0.02
        return ZStack {
            Circle().stroke(DS.Palette.strongHover, lineWidth: line).padding(size * 0.047)
            Circle().trim(from: 0, to: min(Double(focus.secondsLeft) / focus.timer.total, 1))
                .stroke(isFocus ? DS.Palette.ring : DS.Palette.rest, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90)).padding(size * 0.047)
                .animation(reduceMotion ? nil : .linear(duration: 1), value: focus.secondsLeft)
            VStack(spacing: size * 0.034) {
                if size > 200 { Text(status).foregroundStyle(DS.Palette.secondaryText) }
                time.font(.system(size: size * 0.247, weight: .thin, design: .rounded).monospacedDigit())
                if size > 150 { rounds }
                if size > 200 {
                    VStack(spacing: 2) {
                        Text(subject).font(DS.Typeface.entryStrong)
                        Text(L("今天完成 \(focus.roundsToday) 轮", "Rounds today: \(focus.roundsToday)"))
                            .font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText)
                    }
                    .frame(width: size * 0.62)
                }
            }
            .lineLimit(1)
        }
        .frame(width: size, height: size)
        .background(Glass(radius: size / 2))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(status)
        .accessibilityValue(FocusModel.clock(focus.secondsLeft))
    }

    /// The colon steps back behind the digits.
    private var time: Text {
        let parts = FocusModel.clock(focus.secondsLeft).split(separator: ":")
        return Text("\(Text(parts[0]))\(Text(":").foregroundStyle(DS.Palette.faintText))\(Text(parts[1]))")
    }

    /// The rounds until the long break. The one that is on now is wider.
    private var rounds: some View {
        let count = FocusTimer.roundsBeforeLongBreak
        let done = focus.timer.phase == .longBreak ? count : focus.roundsToday % count
        return HStack(spacing: 7) {
            ForEach(0..<count, id: \.self) { round in
                let isCurrent = isFocus && round == done
                Capsule().fill(round < done ? DS.Palette.accent : isCurrent ? DS.Palette.accent.opacity(0.55) : DS.Palette.strongHover)
                    .frame(width: isCurrent ? 20 : 6, height: 6)
            }
        }
    }

    /// Exactly as wide as the tabs below.
    private var controls: some View {
        HStack(spacing: inset) {
            step("−5", L("减 5 分钟", "5 minutes less")) { focus.add(minutes: -5) }
            Button { focus.timer.isRunning ? focus.pause() : focus.start() } label: {
                HStack(spacing: 7) {
                    Image(systemName: focus.timer.isRunning ? "pause.fill" : "play.fill")
                    Text(focus.timer.isRunning ? startLabel : focus.timer.isUntouched ? L("开始", "Start") : startLabel)
                }
                .font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                .foregroundStyle(DS.Palette.onAccent)
                .frame(maxWidth: .infinity).frame(height: button)
                .background(DS.Palette.accent, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .tip(startLabel)
            .accessibilityLabel(startLabel)
            step("+5", L("加 5 分钟", "5 minutes more")) { focus.add(minutes: 5) }
            IconButton("forward.end", help: isFocus ? L("跳到休息", "Skip to the break") : L("结束休息", "End the break"),
                       tint: DS.Palette.text, size: button, radius: button / 2) { focus.skip() }
        }
        .padding(inset)
        .frame(width: DS.Size.tabs.width)
        .background(Glass(radius: button / 2 + inset))
    }

    private func step(_ title: String, _ help: String, action: @escaping () -> Void) -> some View {
        StepButton(title: title, help: help, size: button, action: action)
    }

    private var startLabel: String {
        if focus.timer.isRunning { return L("暂停", "Pause") }
        return focus.timer.isUntouched ? L("开始计时", "Start") : L("继续", "Resume")
    }

    private var phase: String {
        switch focus.timer.phase {
        case .focus:
            if focus.timer.isRunning { return L("专注中", "Focusing") }
            return focus.timer.isUntouched ? L("准备专注", "Ready") : L("已暂停", "Paused")
        case .shortBreak: return L("短休息", "Short break")
        case .longBreak: return L("长休息", "Long break")
        }
    }

    private var subject: String {
        guard isFocus else { return L("起来走一走，喝口水", "Take a walk, have some water") }
        return model.todos.first { $0.id == focus.todo && $0.doneAt == nil }?.title ?? L("还没选待办", "No to-do chosen")
    }

    /// What is going on, and until when.
    private var status: String {
        guard focus.timer.isRunning else { return phase }
        let clock = Calendar.current.dateComponents([.hour, .minute], from: focus.endsAt)
        let time = String(format: "%02d:%02d", clock.hour ?? 0, clock.minute ?? 0)
        return L("\(phase)，\(time) 结束", "\(phase) until \(time)")
    }
}

private struct StepButton: View {
    let title: String
    let help: String
    let size: CGFloat
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 13.5).monospacedDigit())
                .frame(width: size, height: size)
                .background(hovering ? DS.Palette.strongHover : .clear, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .tip(help)
        .accessibilityLabel(help)
    }
}

// MARK: Sounds

extension Sound {
    var title: String {
        switch self {
        case .rain: return L("雨", "Rain")
        case .waves: return L("海浪", "Waves")
        case .stream: return L("溪流", "Stream")
        case .wind: return L("风", "Wind")
        case .fire: return L("篝火", "Fire")
        case .crickets: return L("虫鸣", "Crickets")
        case .white: return L("白噪音", "White")
        case .pink: return L("粉红噪音", "Pink")
        case .brown: return L("棕色噪音", "Brown")
        }
    }

    var symbol: String {
        switch self {
        case .rain: return "cloud.rain"
        case .waves: return "water.waves"
        case .stream: return "drop"
        case .wind: return "wind"
        case .fire: return "flame"
        case .crickets: return "moon.stars"
        case .white: return "waveform"
        case .pink: return "waveform.path"
        case .brown: return "waveform.path.ecg"
        }
    }
}

private extension Sound {
    /// Fills the tile as far as the sound is turned up.
    var tint: Color {
        switch self {
        case .rain: return Color(red: 0.36, green: 0.56, blue: 0.88)
        case .waves: return Color(red: 0.18, green: 0.66, blue: 0.63)
        case .stream: return Color(red: 0.23, green: 0.64, blue: 0.79)
        case .wind: return Color(red: 0.54, green: 0.61, blue: 0.71)
        case .fire: return Color(red: 0.90, green: 0.48, blue: 0.21)
        case .crickets: return Color(red: 0.50, green: 0.61, blue: 0.24)
        case .white: return Color(red: 0.60, green: 0.61, blue: 0.66)
        case .pink: return Color(red: 0.82, green: 0.44, blue: 0.56)
        case .brown: return Color(red: 0.66, green: 0.45, blue: 0.29)
        }
    }
}

extension SoundScene {
    var title: String {
        switch self {
        case .focus: return "Focus"
        case .cozy: return "Cozy"
        case .sleep: return "Sleep"
        }
    }
}

private struct SoundMixer: View {
    @ObservedObject var focus: FocusModel

    private var volume: Binding<Double> { Binding(get: { focus.sounds.volume }, set: { focus.setVolume($0) }) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(SoundScene.allCases, id: \.self) { scene in
                    Button { focus.choose(scene) } label: { PillLabel(isSelected: focus.sounds.scene == scene) { Text(scene.title) } }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L("场景 \(scene.title)", "\(scene.title) scene"))
                        .accessibilityAddTraits(focus.sounds.scene == scene ? .isSelected : [])
                }
                .fixedSize()
                if focus.sounds.isChanged {
                    IconButton("arrow.counterclockwise", help: L("恢复这个场景的默认音量", "Reset the volumes of this scene")) { focus.resetScene() }
                }
                Spacer(minLength: DS.Space.xs)
                IconButton(focus.sounds.isMuted ? "speaker.slash" : "speaker.wave.2",
                           help: focus.sounds.isMuted ? L("打开声音", "Unmute") : L("静音", "Mute")) { focus.toggleMute() }
                Slider(value: volume, in: 0...1).controlSize(.small).tint(DS.Palette.accent)
                    .frame(minWidth: 40, maxWidth: 96)
                    .accessibilityLabel(L("总音量", "Volume"))
            }
            .frame(height: DS.Size.header)
            .padding(.leading, DS.Space.m).padding(.trailing, DS.Space.l)
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                ForEach(0..<3, id: \.self) { row in
                    GridRow {
                        ForEach(Sound.allCases[row * 3..<row * 3 + 3], id: \.self) { sound in
                            SoundTile(sound: sound, level: focus.sounds.level(sound), isMissing: focus.missing == sound,
                                      set: { focus.set(sound, to: $0) }, toggle: { focus.toggle(sound) })
                        }
                    }
                }
            }
            .opacity(focus.sounds.isMuted ? 0.45 : 1)
            .padding([.horizontal, .bottom], DS.Space.l)
        }
    }
}

/// Dragging sideways sets the volume, a click switches the sound on or off.
private struct SoundTile: View {
    let sound: Sound
    let level: Double
    let isMissing: Bool
    let set: (Double) -> Void
    let toggle: () -> Void
    @State private var isDragging = false
    @State private var hovering = false

    var body: some View {
        GeometryReader { geometry in
            let shape = RoundedRectangle(cornerRadius: min(20, geometry.size.height / 3), style: .continuous)
            ZStack(alignment: .leading) {
                DS.Palette.field
                sound.tint.opacity(0.58).frame(width: geometry.size.width * level)
                // A low drawer leaves room for one line only.
                if geometry.size.height < 66 {
                    HStack(spacing: 6) {
                        icon.font(.system(size: 13))
                        name
                        Spacer(minLength: 0)
                        value
                    }
                    .padding(.horizontal, 10)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .top) {
                            icon.font(.system(size: 21))
                            Spacer(minLength: 0)
                            value
                        }
                        Spacer(minLength: 0)
                        name
                    }
                    .padding(geometry.size.width < 120 ? 11 : 15)
                }
            }
            .foregroundStyle(level > 0 ? DS.Palette.text : DS.Palette.secondaryText)
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipShape(shape)
            .overlay { if hovering { shape.strokeBorder(DS.Palette.strongHover) } }
            .contentShape(shape)
            .onHover { hovering = $0 }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    if abs(drag.translation.width) > 3 { isDragging = true }
                    if isDragging { set(drag.location.x / geometry.size.width) }
                }
                .onEnded { _ in
                    if !isDragging { toggle() }
                    isDragging = false
                })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sound.title)
        .accessibilityValue(Text(level, format: .percent.precision(.fractionLength(0))))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { toggle() }
        .accessibilityAdjustableAction { set(level + ($0 == .increment ? 0.1 : -0.1)) }
    }

    private var icon: some View { Image(systemName: sound.symbol) }

    private var name: some View { Text(sound.title).font(DS.Typeface.entryStrong).lineLimit(1).minimumScaleFactor(0.7) }

    @ViewBuilder private var value: some View {
        if isMissing {
            Image(systemName: "exclamationmark.triangle").font(DS.Typeface.caption)
                .tip(L("放不出来", "Can’t play")).accessibilityLabel(L("放不出来", "Can’t play"))
        } else if level > 0 {
            Text(level, format: .percent.precision(.fractionLength(0))).font(DS.Typeface.caption.monospacedDigit()).lineLimit(1)
        }
    }
}
