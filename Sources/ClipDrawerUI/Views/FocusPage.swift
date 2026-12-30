import ClipDrawerCore
import SwiftUI

/// The to-dos, the timer that is set to work on one of them, and the sounds that play meanwhile.
/// The timer stands in the middle between two columns of the same width, right above the tabs.
struct FocusPage: View {
    let model: AppModel
    @ObservedObject var focus: FocusModel
    let drawer: DrawerState
    let spotlight: Spotlight
    @State private var light = FocusLight()

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                // It brings a light of its own, in the color of the group that is shown.
                TodoColumn(model: model, drawer: drawer, focus: focus, light: light)
                    .lit(.todos, by: spotlight, hasLamp: false)
                ColumnGap()
                FocusDial(model: model, focus: focus, light: light)
                    .frame(width: min(max(geometry.size.width * 0.29, DS.Size.tabs.width + 24), 430))
                    .lit(.timer, by: spotlight, isFirst: true, isWarm: focus.isWorking)
                ColumnGap()
                SoundMixer(focus: focus, light: light).pane()
                    // The light answers the question beside the timer: this is where the sounds are.
                    .lit(.sounds, by: spotlight, isCalling: focus.offersSounds)
            }
        }
        .overlay { FocusBeams(focus: focus, light: light) }
        .coordinateSpace(.named(FocusLight.space))
        .padding([.horizontal, .top], DS.Space.margin)
    }
}

// MARK: Timer

private struct FocusDial: View {
    @ObservedObject var model: AppModel
    @ObservedObject var focus: FocusModel
    let light: FocusLight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var overButton = false
    /// Grows when a phase is over by itself, and when light sets out around the ring.
    @State private var ends = 0
    @State private var starts = 0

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
                // Dim until it runs.
                .opacity(focus.timer.isRunning ? 1 : 0.4)
                .animation(reduceMotion ? nil : .linear(duration: 1), value: focus.secondsLeft)
                .animation(DS.Motion.resolve(DS.Motion.page, reduceMotion: reduceMotion), value: focus.timer.isRunning)
                .animation(DS.Motion.resolve(DS.Motion.page, reduceMotion: reduceMotion), value: isFocus)
            RunningLight(count: starts, line: line).padding(size * 0.047)
            Ripples(count: ends, color: isFocus ? DS.Palette.ring : DS.Palette.rest).padding(size * 0.03)
            VStack(spacing: size * 0.034) {
                if size > 200 { Text(status).foregroundStyle(DS.Palette.secondaryText) }
                RollingTime(seconds: focus.secondsLeft, stepsBackColon: true)
                    .font(.system(size: size * 0.27, weight: .thin).monospacedDigit())
                    .minimumScaleFactor(0.6).frame(maxWidth: size * 0.82)
                if size > 150 { rounds.tip(roundsHelp) }
                if size > 200 {
                    VStack(spacing: DS.Space.line) {
                        Text(subject).font(DS.Typeface.entryStrong)
                        ZStack {
                            Text(L("今天完成 \(focus.roundsToday) 轮", "Rounds today: \(focus.roundsToday)"))
                                .font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText)
                                .opacity(focus.offersSounds ? 0 : 1)
                            if focus.offersSounds { SoundOffer(focus: focus).transition(.intoFocus()) }
                        }
                        // The same with and without the offer, so nothing moves when it comes and goes.
                        .frame(height: 28)
                        .animation(DS.Motion.resolve(DS.Motion.page, reduceMotion: reduceMotion), value: focus.offersSounds)
                    }
                    .frame(width: size * 0.62)
                }
            }
            .lineLimit(1)
        }
        .frame(width: size, height: size)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(FocusLight.space)) } action: { light.disc = $0 }
        .onChange(of: focus.isWorking) { if focus.isWorking { starts += 1 } }
        .onChange(of: focus.phasesEnded) { ends += 1 }
        .accessibilityElement(children: focus.offersSounds ? .contain : .ignore)
        .accessibilityLabel(status)
        .accessibilityValue(FocusModel.clock(focus.secondsLeft) + L("，\(roundsLabel)", ", \(roundsLabel)"))
        .accessibilityHint(roundsHelp)
    }

    /// In words, as dots look like pages to turn.
    private var rounds: some View {
        Text(roundsLabel).font(DS.Typeface.bodyStrong).foregroundStyle(DS.Palette.secondaryText)
    }

    private var roundsLabel: String {
        let count = FocusTimer.roundsBeforeLongBreak
        switch focus.timer.phase {
        case .focus: return L("第 \(focus.roundsToday % count + 1) 轮，共 \(count) 轮", "Round \(focus.roundsToday % count + 1) of \(count)")
        case .shortBreak: return L("已完成 \(focus.roundsToday % count) 轮，共 \(count) 轮", "\(focus.roundsToday % count) of \(count) rounds done")
        case .longBreak: return L("\(count) 轮全部完成", "All \(count) rounds done")
        }
    }

    private var roundsHelp: String {
        let count = FocusTimer.roundsBeforeLongBreak, minutes = Int(FocusTimer.Phase.longBreak.length / 60)
        return L("专注满 \(count) 轮，长休息 \(minutes) 分钟", "A long break of \(minutes) minutes follows after \(count) rounds")
    }

    /// Exactly as wide as the tabs below.
    private var controls: some View {
        HStack(spacing: inset) {
            step("−5", L("减 5 分钟", "5 minutes less")) { focus.add(minutes: -5) }
            Button {
                light.beganInRow = false
                focus.timer.isRunning ? focus.pause() : focus.start()
            } label: {
                HStack(spacing: DS.Space.s) {
                    Image(systemName: focus.timer.isRunning ? "pause.fill" : "play.fill")
                        .contentTransition(.symbolEffect(.replace)).scaleEffect(overButton && !reduceMotion ? 1.15 : 1)
                    Text(focus.timer.isRunning ? startLabel : focus.timer.isUntouched ? L("开始", "Start") : startLabel)
                }
                .font(DS.Typeface.entryStrong).lineLimit(1)
                .foregroundStyle(DS.Palette.onAccent)
                .frame(maxWidth: .infinity).frame(height: button)
                .background(DS.Palette.accent, in: Capsule())
                .halo(overButton, width: 5)
                .contentShape(Capsule())
            }
            .buttonStyle(PressFeedback())
            .onHover { overButton = $0 }
            .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: overButton)
            .tip(startLabel)
            .accessibilityLabel(startLabel)
            step("+5", L("加 5 分钟", "5 minutes more")) { focus.add(minutes: 5) }
            IconButton("forward.end", help: isFocus ? L("跳到休息", "Skip to the break") : L("结束休息", "End the break"),
                       tint: DS.Palette.text, size: button, radius: button / 2) { focus.skip() }
        }
        .padding(inset)
        .frame(width: DS.Size.tabs.width)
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
        let time = DateLabel.time(focus.endsAt)
        return L("\(phase)，\(time) 结束", "\(phase) until \(time)")
    }
}

/// Light that sets out from the to-do and runs around the ring once when a round begins.
private struct RunningLight: View {
    let count: Int
    let line: CGFloat
    @State private var progress = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // It starts at the left, where the light from the to-do arrives.
        Comet(progress: progress)
            .stroke(DS.Palette.ring.mix(with: .white, by: 0.55), style: StrokeStyle(lineWidth: line, lineCap: .round))
            .rotationEffect(.degrees(180)).opacity(progress < 1 ? 1 : 0)
            .allowsHitTesting(false)
            .onChange(of: count) {
                guard !reduceMotion else { return }
                progress = 0
                withAnimation(.easeInOut(duration: 0.9).delay(0.36)) { progress = 1 }
            }
    }
}

private struct Comet: Shape {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        // At the end its tail catches up.
        let head = min(progress * 1.18, 1), tail = max(progress * 1.18 - 0.18, 0)
        return Circle().path(in: rect).trimmedPath(from: tail, to: head)
    }
}

/// Three rings that open and fade when a phase is over.
private struct Ripples: View {
    let count: Int
    let color: Color
    @State private var progress = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Color.clear.modifier(Rings(color: color, progress: progress))
        .allowsHitTesting(false)
        .onChange(of: count) {
            guard !reduceMotion else { return }
            progress = 0
            withAnimation(.easeOut(duration: 1.8)) { progress = 1 }
        }
    }

    /// Drawn anew for every step on the way.
    private struct Rings: ViewModifier, Animatable {
        let color: Color
        var progress: Double
        var animatableData: Double {
            get { progress }
            set { progress = newValue }
        }

        func body(content: Content) -> some View {
            content.overlay {
                ForEach(0..<3, id: \.self) { index in
                    let part = min(max(progress * 1.5 - Double(index) * 0.25, 0), 1)
                    Circle().stroke(color, lineWidth: 2).scaleEffect(1 + 0.22 * part).opacity(part > 0 && part < 1 ? 0.7 * (1 - part) : 0)
                }
            }
        }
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
            Text(title).font(DS.Typeface.entry.monospacedDigit())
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

/// Asks whether to play the sounds, right where somebody looks who has just started a round. Nothing has to be answered: it leaves by itself.
private struct SoundOffer: View {
    let focus: FocusModel
    @State private var hovering = false

    var body: some View {
        Button { focus.play() } label: {
            HStack(spacing: DS.Space.s) {
                Image(systemName: "speaker.wave.2").font(.system(size: 11, weight: .medium))
                Text(L("来点白噪音？结束时自动停", "Play sounds until the end?")).font(DS.Typeface.caption)
            }
            .foregroundStyle(DS.Palette.text)
            .padding(.horizontal, DS.Space.m).frame(height: 28)
            .background(hovering ? DS.Palette.chip : DS.Palette.field, in: Capsule())
            .halo(hovering)
            .contentShape(Capsule())
        }
        .buttonStyle(PressFeedback()).fixedSize()
        .onHover { hovering = $0 }
        .animation(DS.Motion.move, value: hovering)
        .tip(L("播放右边选好的声音，这一轮结束时停", "Plays the sounds chosen on the right until this round ends"))
        .task {
            // Starts again each time the drawer opens, so it is also seen after a start from outside.
            try? await Task.sleep(for: .seconds(15))
            if !Task.isCancelled { focus.dismissOffer() }
        }
    }
}

/// Only the digits that change roll on.
struct RollingTime: View {
    let seconds: Int
    var stepsBackColon = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let parts = FocusModel.clock(seconds).split(separator: ":")
        let colon = stepsBackColon ? Text(":").foregroundStyle(DS.Palette.faintText) : Text(":")
        Text("\(Text(parts[0]))\(colon)\(Text(parts[1]))")
            .contentTransition(.numericText(countsDown: true))
            .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: seconds)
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
    var color: Color {
        switch self {
        case .focus: return DS.Palette.ring
        case .cozy: return DS.Palette.cozy
        case .rest: return DS.Palette.shot
        }
    }

    var title: String {
        switch self {
        case .focus: return L("专注", "Focus")
        case .cozy: return L("温馨", "Cozy")
        case .rest: return L("休息", "Rest")
        }
    }
}

/// Scenes always start with their own levels. What is worth keeping is saved as a mix of its own.
private struct SoundMixer: View {
    @ObservedObject var focus: FocusModel
    let light: FocusLight
    @State private var renaming: UUID?

    private var volume: Binding<Double> { Binding(get: { focus.sounds.volume }, set: { focus.setVolume($0) }) }

    var body: some View {
        GeometryReader { geometry in
            // A low drawer has room for one line above the tiles.
            let isLow = geometry.size.height < 250
            let isNarrow = geometry.size.width < (isLow ? 520 : 440)
            VStack(spacing: 0) {
                if !isLow {
                    ColumnHeader(title: L("声音", "Sounds")) {
                        // Far enough apart that neither is hit instead of the other.
                        HStack(spacing: DS.Space.pane) {
                            volumeSlider
                            playButton(showsTitle: true)
                        }
                    }
                    .padding(.leading, DS.Space.pane).padding(.trailing, DS.Space.l)
                }
                HStack(spacing: DS.Space.xs) {
                    ChoiceRow(chosen: focus.sounds.choice) { choices }.environment(\.choiceTint, choiceColor)
                    Spacer(minLength: 0)
                    actions(showsTitles: !isNarrow && !isLow)
                    if isLow {
                        HStack(spacing: DS.Space.pane) {
                            if !isNarrow { volumeSlider }
                            playButton(showsTitle: false)
                        }
                        .padding(.leading, DS.Space.s)
                    }
                }
                .frame(height: isLow ? DS.Size.toolbar : 28)
                .padding(.leading, DS.Space.list).padding(.trailing, DS.Space.l).padding(.bottom, isLow ? 0 : DS.Space.m)
                tiles
            }
        }
    }

    private var choiceColor: Color {
        if case .scene(let scene) = focus.sounds.choice { return scene.color }
        return DS.Palette.all
    }

    private var volumeSlider: some View {
        HStack(spacing: 6) {
            Image(systemName: "speaker.wave.2").font(.system(size: 12)).foregroundStyle(DS.Palette.secondaryText).accessibilityHidden(true)
            Slider(value: volume, in: 0...1).controlSize(.small).tint(DS.Palette.accent)
                .frame(minWidth: 40, maxWidth: 96)
                .accessibilityLabel(L("总音量", "Volume"))
        }
    }

    private func playButton(showsTitle: Bool) -> some View {
        let title = focus.isPlaying ? L("停止", "Stop") : L("播放", "Play")
        return MixButton(symbol: focus.isPlaying ? "stop.fill" : "play.fill", title: title, showsTitle: showsTitle, isProminent: true, help: playHelp) {
            focus.isPlaying ? focus.stop() : focus.play()
        }
        .disabled(focus.sounds.levels.isEmpty)
    }

    private var playHelp: String {
        if focus.sounds.levels.isEmpty { return L("先打开一种声音", "Turn a sound on first") }
        if focus.isPlaying { return L("停止声音", "Stop the sounds") }
        return focus.isWorking ? L("专注结束时自动停", "Stops by itself when the round ends") : L("播放声音，不用开始计时", "Play without the timer")
    }

    @ViewBuilder private var choices: some View {
        ForEach(SoundScene.allCases, id: \.self) { scene in
            choice(.scene(scene), scene.title)
        }
        if let mix = focus.sounds.mix, renaming == mix.id {
            InlineField(text: mix.name, prompt: L("名称", "Name")) { name in
                if let name { focus.renameMix(mix.id, to: name) }
                renaming = nil
            }
            .frame(width: 100)
        } else if !focus.sounds.mixes.isEmpty {
            // However many there are, they take one place.
            Menu {
                ForEach(focus.sounds.mixes) { mix in
                    Toggle(mix.name, isOn: Binding { focus.sounds.choice == .mix(mix.id) } set: { _ in focus.choose(.mix(mix.id)) })
                }
            } label: {
                PillLabel(isSelected: focus.sounds.mix != nil) {
                    Text(focus.sounds.mix?.name ?? L("自定义", "Mixes"))
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .frame(maxWidth: 130, alignment: .leading)
        }
    }

    private func choice(_ choice: Soundscape.Choice, _ title: String) -> some View {
        let isSelected = focus.sounds.choice == choice
        return Button { focus.choose(choice) } label: { PillLabel(isSelected: isSelected) { Text(title) } }
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityLabel(L("场景 \(title)", "\(title) scene"))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// What can be done with changed levels, or with a saved mix.
    @ViewBuilder private func actions(showsTitles: Bool) -> some View {
        if focus.sounds.isChanged {
            MixButton(symbol: "arrow.counterclockwise", title: L("还原", "Reset"), showsTitle: showsTitles, help: resetHelp) { focus.resetSounds() }
            if focus.sounds.mix != nil {
                MixButton(symbol: "checkmark", title: L("保存", "Save"), showsTitle: showsTitles,
                          help: L("保存到这个自定义", "Save the changes to this mix")) { focus.updateMix() }
            } else if !focus.sounds.levels.isEmpty {
                MixButton(symbol: "plus", title: L("存为自定义", "Save as Mix"), showsTitle: showsTitles,
                          help: L("把现在的组合和音量存为自定义", "Keep these sounds and levels as a mix")) {
                    renaming = focus.saveMix(as: newName)
                }
            }
        } else if let mix = focus.sounds.mix, renaming != mix.id {
            IconButton("pencil", help: L("重命名", "Rename")) { renaming = mix.id }
            IconButton("trash", help: L("删除", "Delete")) { focus.deleteMix(mix.id) }
        }
    }

    private var resetHelp: String {
        focus.sounds.mix == nil ? L("恢复这个场景的默认音量", "Back to the levels of this scene") : L("恢复保存时的音量", "Back to the levels that were saved")
    }

    /// The first name that is free.
    private var newName: String {
        let taken = Set(focus.sounds.mixes.map(\.name))
        for number in 1... {
            let name = L("自定义 \(number)", "Mix \(number)")
            if !taken.contains(name) { return name }
        }
        return ""
    }

    private var tiles: some View {
        Grid(horizontalSpacing: DS.Space.m, verticalSpacing: DS.Space.m) {
            ForEach(0..<3, id: \.self) { row in
                GridRow {
                    ForEach(Sound.allCases[row * 3..<row * 3 + 3], id: \.self) { sound in
                        SoundTile(sound: sound, level: focus.sounds.level(sound), isPlaying: focus.isPlaying, isWorking: focus.isWorking, isMissing: focus.missing == sound,
                                  set: { focus.set(sound, to: $0) }, toggle: { focus.toggle(sound) })
                    }
                }
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(FocusLight.space)) } action: { light.tiles = $0 }
        .padding([.horizontal, .bottom], DS.Space.list)
    }
}

/// A small button that says what it does, if there is room.
private struct MixButton: View {
    let symbol: String
    let title: String
    var showsTitle = true
    var isProminent = false
    let help: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace)).scaleEffect(isProminent && hovering && !reduceMotion ? 1.15 : 1)
                if showsTitle { Text(title).font(DS.Typeface.body) }
            }
            .lineLimit(1)
            .foregroundStyle(isProminent || hovering ? DS.Palette.text : DS.Palette.secondaryText)
            .padding(.horizontal, showsTitle ? DS.Space.m : 0)
            .frame(minWidth: 28).frame(height: 28)
            .background(hovering ? DS.Palette.strongHover : isProminent ? DS.Palette.chip : .clear, in: Capsule())
            .halo(isProminent && hovering)
            .contentShape(Capsule())
        }
        .buttonStyle(PressFeedback())
        .fixedSize()
        .opacity(isEnabled ? 1 : 0.4)
        .onHover { hovering = $0 }
        .animation(DS.Motion.move, value: hovering)
        .tip(help)
        .accessibilityLabel(title)
        .accessibilityHint(help)
    }
}

/// Keeps the icon of a sound moving while it is heard, in the way that suits it. Core Animation does the work.
private struct Swaying: ViewModifier {
    let isOn: Bool
    let sound: Sound

    func body(content: Content) -> some View {
        switch sound {
        case .white, .pink, .brown: content.symbolEffect(.variableColor.iterative, options: .speed(0.6), isActive: isOn)
        case .fire, .crickets: content.symbolEffect(.pulse, options: .speed(0.8), isActive: isOn)
        default: content.symbolEffect(.breathe, options: .speed(0.7), isActive: isOn)
        }
    }
}

/// Dragging sideways sets the volume, a click switches the sound on or off.
private struct SoundTile: View {
    let sound: Sound
    let level: Double
    let isPlaying: Bool
    let isWorking: Bool
    let isMissing: Bool
    let set: (Double) -> Void
    let toggle: () -> Void
    @State private var isDragging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    /// Its own color. Only while it is heard during a round it takes on the light of the ring.
    private var color: Color { isPlaying && isWorking ? DS.Palette.ring : sound.tint }
    private var isHeard: Bool { isPlaying && level > 0 }

    var body: some View {
        GeometryReader { geometry in
            let shape = RoundedRectangle(cornerRadius: DS.Radius.tile, style: .continuous)
            ZStack(alignment: .leading) {
                DS.Palette.field
                // Paler while it is only chosen and not heard.
                WaterFill(level: level, color: color, opacity: isPlaying && !isWorking ? 0.46 : 0.30, isMoving: isHeard && !reduceMotion, glides: !isDragging && !reduceMotion)
                    .accessibilityHidden(true)
                // A low drawer leaves room for one line only.
                if geometry.size.height < 66 {
                    HStack(spacing: 6) {
                        // The warning takes the place of the icon, as there is no room for both and the name.
                        if isMissing { value } else { icon.font(.system(size: 13)) }
                        name
                        Spacer(minLength: 0)
                        // The tile itself shows how loud it is.
                        if !isMissing, geometry.size.width > 140 { value }
                    }
                    .padding(.horizontal, DS.Space.s)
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
                    .padding(geometry.size.width < 120 ? DS.Space.s : DS.Space.m)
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

    private var icon: some View {
        Image(systemName: sound.symbol)
            .foregroundStyle(level > 0 ? DS.Palette.text.mix(with: color, by: 0.55) : DS.Palette.secondaryText)
            .modifier(Swaying(isOn: isHeard && !reduceMotion, sound: sound))
    }

    private var name: some View { Text(sound.title).font(DS.Typeface.entryStrong).lineLimit(1).minimumScaleFactor(0.7) }

    @ViewBuilder private var value: some View {
        if isMissing {
            Image(systemName: "exclamationmark.triangle").font(DS.Typeface.caption)
                .tip(L("放不出来", "Can’t play")).accessibilityLabel(L("放不出来", "Can’t play"))
        } else if level > 0 {
            Text(level, format: .percent.precision(.fractionLength(0))).font(DS.Typeface.caption.monospacedDigit()).fixedSize()
        }
    }
}
