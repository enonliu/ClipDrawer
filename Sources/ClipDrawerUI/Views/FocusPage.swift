import ClipDrawerCore
import SwiftUI

/// The to-dos, the timer that is set to work on one of them, and the sounds that play meanwhile.
struct FocusPage: View {
    let model: AppModel
    @ObservedObject var focus: FocusModel
    let drawer: DrawerState

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: DS.Space.l) {
                TodoColumn(model: model, drawer: drawer, focused: focus.todo, isWorking: focus.isWorking)
                    .frame(width: min(max(geometry.size.width * 0.3, 320), 460))
                FocusDial(model: model, focus: focus)
                    .frame(width: 260)
                SoundMixer(focus: focus)
                    .padding(.trailing, DS.Space.l)
            }
        }
        .padding(.top, DS.Space.s)
    }
}

// MARK: Timer

private struct FocusDial: View {
    @ObservedObject var model: AppModel
    @ObservedObject var focus: FocusModel

    private var isFocus: Bool { focus.timer.phase == .focus }
    private var tint: Color { isFocus ? DS.Palette.amber : DS.Palette.rest }

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: DS.Space.m) {
                dial(min(geometry.size.width - 20, max(geometry.size.height - 116, 84)))
                controls
                VStack(spacing: 2) {
                    Text(subject).font(DS.Typeface.bodyStrong).lineLimit(1)
                    Text(summary).font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func dial(_ size: CGFloat) -> some View {
        let left = focus.timer.total > 0 ? Double(focus.secondsLeft) / focus.timer.total : 0
        return ZStack {
            Canvas { context, area in
                let ticks = 72, lit = Int((left * Double(ticks)).rounded(.up))
                context.translateBy(x: area.width / 2, y: area.height / 2)
                for tick in 0..<ticks {
                    let line = Path(roundedRect: CGRect(x: -1, y: -area.height / 2, width: 2, height: area.height * 0.05), cornerRadius: 1)
                    context.fill(line, with: .color(tick < lit ? tint : DS.Palette.strongHover))
                    context.rotate(by: .degrees(360 / Double(ticks)))
                }
            }
            .accessibilityHidden(true)
            VStack(spacing: size * 0.02) {
                if size > 150 { Text(phase).font(DS.Typeface.body).foregroundStyle(DS.Palette.secondaryText) }
                Text(FocusModel.clock(focus.secondsLeft))
                    .font(.system(size: size * 0.24, weight: .semibold).monospacedDigit())
                if size > 150 { rounds }
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(phase)
        .accessibilityValue(FocusModel.clock(focus.secondsLeft))
    }

    /// The rounds until the long break.
    private var rounds: some View {
        let count = FocusTimer.roundsBeforeLongBreak
        let isLongBreak = focus.timer.phase == .longBreak
        let done = isLongBreak ? count : focus.roundsToday % count
        return HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { round in
                Circle().fill(round < done ? DS.Palette.amber : DS.Palette.strongHover).frame(width: 7, height: 7)
            }
        }
    }

    private var controls: some View {
        HStack(spacing: DS.Space.m) {
            IconButton("minus", help: L("减 5 分钟", "5 minutes less")) { focus.add(minutes: -5) }
            Button { focus.timer.isRunning ? focus.pause() : focus.start() } label: {
                Image(systemName: focus.timer.isRunning ? "pause.fill" : "play.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(DS.Palette.onAmber)
                    .frame(width: 44, height: 44)
                    .background(tint, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .tip(startLabel)
            .accessibilityLabel(startLabel)
            IconButton("plus", help: L("加 5 分钟", "5 minutes more")) { focus.add(minutes: 5) }
            IconButton("forward.end", help: isFocus ? L("跳到休息", "Skip to the break") : L("结束休息", "End the break")) { focus.skip() }
        }
        // The large button stays in the middle.
        .padding(.leading, DS.Size.iconButton + DS.Space.m)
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

    private var summary: String {
        let done = L("今天完成 \(focus.roundsToday) 轮", "Rounds today: \(focus.roundsToday)")
        guard focus.timer.isRunning else { return done }
        let clock = Calendar.current.dateComponents([.hour, .minute], from: focus.endsAt)
        let time = String(format: "%02d:%02d", clock.hour ?? 0, clock.minute ?? 0)
        return L("\(time) 结束，\(done)", "Ends \(time). \(done)")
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
        VStack(spacing: DS.Space.s) {
            HStack(spacing: DS.Space.xs) {
                ForEach(SoundScene.allCases, id: \.self) { scene in
                    Button { focus.choose(scene) } label: { PillLabel(isSelected: focus.sounds.scene == scene) { Text(scene.title) } }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L("场景 \(scene.title)", "\(scene.title) scene"))
                        .accessibilityAddTraits(focus.sounds.scene == scene ? .isSelected : [])
                }
                if focus.sounds.isChanged {
                    IconButton("arrow.counterclockwise", help: L("恢复这个场景的默认音量", "Reset the volumes of this scene")) { focus.resetScene() }
                }
                Spacer(minLength: DS.Space.s)
                if let missing = focus.missing {
                    Text(L("“\(missing.title)”放不出来", "Couldn’t play \(missing.title)"))
                        .font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText).lineLimit(1)
                }
                IconButton(focus.sounds.isMuted ? "speaker.slash" : "speaker.wave.2",
                           help: focus.sounds.isMuted ? L("打开声音", "Unmute") : L("静音", "Mute")) { focus.toggleMute() }
                Slider(value: volume, in: 0...1).controlSize(.small).frame(width: 90)
                    .accessibilityLabel(L("总音量", "Volume"))
            }
            .frame(height: DS.Size.header)
            HStack(spacing: DS.Space.s) {
                ForEach(Sound.allCases, id: \.self) { sound in
                    Fader(sound: sound, level: focus.sounds.level(sound),
                          set: { focus.set(sound, to: $0) }, toggle: { focus.toggle(sound) })
                }
            }
            .opacity(focus.sounds.isMuted ? 0.45 : 1)
            .padding(.bottom, DS.Space.s)
        }
    }
}

/// Dragging sets the volume, a click switches the sound on or off.
private struct Fader: View {
    let sound: Sound
    let level: Double
    let set: (Double) -> Void
    let toggle: () -> Void
    @State private var isDragging = false

    var body: some View {
        GeometryReader { geometry in
            let shape = RoundedRectangle(cornerRadius: DS.Radius.row, style: .continuous)
            ZStack(alignment: .bottom) {
                DS.Palette.field
                DS.Palette.amber.opacity(0.32).frame(height: geometry.size.height * level)
                VStack(spacing: 6) {
                    if level > 0, geometry.size.height > 90 {
                        Text(level, format: .percent.precision(.fractionLength(0)))
                            .font(DS.Typeface.caption.monospacedDigit()).foregroundStyle(DS.Palette.secondaryText)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: sound.symbol).font(.system(size: 16)).frame(height: 20)
                    Text(sound.title).font(DS.Typeface.caption)
                }
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(level > 0 ? DS.Palette.text : DS.Palette.secondaryText)
                .padding(.horizontal, 2).padding(.vertical, 10)
            }
            .clipShape(shape)
            .contentShape(shape)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    if abs(drag.translation.height) > 3 { isDragging = true }
                    if isDragging { set(1 - drag.location.y / geometry.size.height) }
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
}
