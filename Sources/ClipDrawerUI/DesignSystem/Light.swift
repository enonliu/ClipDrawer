import AppKit
import ClipDrawerCore
import SwiftUI

// MARK: Things that move on

/// Where a light can go when something moves from one part of the drawer to another.
enum LightTarget: Hashable {
    case group(TodoGroup), done, favorites, focusTab
}

/// Small lights that fly from where somebody clicked to where the thing they clicked has gone.
@MainActor @Observable
final class LightShow {
    struct Flight: Identifiable {
        let id = UUID()
        let from: CGPoint
        let to: CGPoint
        let color: Color
    }

    static let duration = 0.42
    nonisolated static let space = "drawer"

    private(set) var flights: [Flight] = []
    @ObservationIgnored var places: [LightTarget: CGPoint] = [:]

    /// Starts at the click being handled. Without one, or without a place to go to, nothing flies.
    func fly(to target: LightTarget, color: Color) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, let to = places[target], let event = NSApp.currentEvent,
              [.leftMouseDown, .leftMouseUp].contains(event.type), let height = event.window?.contentView?.bounds.height else { return }
        let flight = Flight(from: CGPoint(x: event.locationInWindow.x, y: height - event.locationInWindow.y), to: to, color: color)
        flights.append(flight)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.duration) { [weak self] in self?.flights.removeAll { $0.id == flight.id } }
    }
}

extension EnvironmentValues {
    @Entry var lights: LightShow?
}

private struct LightPlace: ViewModifier {
    let target: LightTarget
    @Environment(\.lights) private var lights

    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGPoint.self) {
            let frame = $0.frame(in: .named(LightShow.space))
            return CGPoint(x: frame.midX, y: frame.midY)
        } action: { lights?.places[target] = $0 }
    }
}

extension View {
    /// Lights for `target` end here.
    func lightTarget(_ target: LightTarget) -> some View { modifier(LightPlace(target: target)) }
}

struct LightFlights: View {
    let show: LightShow

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(show.flights) { FlyingLight(flight: $0) }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct FlyingLight: View {
    let flight: LightShow.Flight
    @State private var progress = 0.0

    var body: some View {
        Circle().fill(flight.color).frame(width: 8, height: 8)
            .shadow(color: flight.color.opacity(0.8), radius: 8)
            .modifier(AlongArc(from: flight.from, to: flight.to, progress: progress))
            .onAppear { withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: LightShow.duration)) { progress = 1 } }
    }
}

/// A little above the straight line.
private struct AlongArc: ViewModifier, Animatable {
    let from: CGPoint
    let to: CGPoint
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let rise = 4 * progress * (1 - progress)
        content
            .opacity(min(1, (1 - progress) * 6 + 0.2)).scaleEffect(1 + rise * 0.3)
            .position(x: from.x + (to.x - from.x) * progress, y: from.y + (to.y - from.y) * progress - 32 * rise)
    }
}

/// A band of light that crosses something once, each time `count` grows.
private struct Sweep: ViewModifier {
    let count: Int
    let color: Color
    let radius: CGFloat
    @State private var progress = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { geometry in
                    LinearGradient(colors: [color.opacity(0), color.opacity(0.32), color.opacity(0)], startPoint: .leading, endPoint: .trailing)
                        .frame(width: geometry.size.width * 0.6)
                        .offset(x: geometry.size.width * (progress * 1.6 - 0.6))
                        .opacity(progress < 1 ? 1 : 0)
                }
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .allowsHitTesting(false).accessibilityHidden(true)
            }
            .onChange(of: count) {
                guard !reduceMotion else { return }
                progress = 0
                withAnimation(.easeOut(duration: 0.36)) { progress = 1 }
            }
    }
}

extension View {
    func sweep(_ count: Int, color: Color = DS.Palette.text, radius: CGFloat = DS.Radius.row) -> some View {
        modifier(Sweep(count: count, color: color, radius: radius))
    }

    /// A thin ring of light that opens around a button under the pointer.
    func halo(_ isOn: Bool, width: CGFloat = 4, color: Color = DS.Palette.text) -> some View {
        overlay {
            Capsule().strokeBorder(color.opacity(0.16), lineWidth: width)
                .padding(isOn ? -width : 0).opacity(isOn ? 1 : 0)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

// MARK: The light between the parts of the Focus page

/// Where the ends of the light are. Only the light itself watches this.
@MainActor @Observable
final class FocusLight {
    nonisolated static let space = "focusPage"

    /// The to-do being worked on, and the list that may have scrolled it out of sight.
    var row: CGRect?
    var list = CGRect.zero
    var disc = CGRect.zero
    var tiles = CGRect.zero
    /// Light starts where the click was: at the to-do or at the timer.
    @ObservationIgnored var beganInRow = false
    /// Light that was already there when the page came up is simply there.
    @ObservationIgnored var isSettled = false
    @ObservationIgnored private var working: UUID?

    func place(_ id: UUID, at frame: CGRect) {
        working = id
        row = frame
    }

    func leave(_ id: UUID) {
        guard working == id else { return }
        working = nil
        row = nil
    }

    /// From the middle of the ring to its outer edge, as `FocusDial` draws it.
    var radius: CGFloat { disc.width * 0.463 }

    /// Where the light from the to-do meets the ring. None while the row is not in full view.
    var rowEnd: CGPoint? {
        guard let row, radius > 0, row.minY >= list.minY - 8, row.maxY <= list.maxY + 2 else { return nil }
        let reach = min(max(row.midY - disc.midY, -radius * 0.63), radius * 0.63)
        let end = CGPoint(x: disc.midX - (radius * radius - reach * reach).squareRoot(), y: disc.midY + reach)
        return end.x > row.maxX ? end : nil
    }
}

struct FocusBeams: View {
    @ObservedObject var focus: FocusModel
    let light: FocusLight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let middle = CGPoint(x: light.disc.midX, y: light.disc.midY), radius = light.radius
        ZStack(alignment: .topLeading) {
            Color.clear
            if focus.isWorking, radius > 0 {
                if let row = light.row, let end = light.rowEnd {
                    Beam(from: CGPoint(x: row.maxX, y: row.midY), half: row.height / 2, to: end, startsAtRing: !light.beganInRow,
                         delay: light.beganInRow ? 0.2 : 0.12, isJoined: true, opens: light.isSettled)
                }
                if focus.isPlaying, light.tiles.minX > middle.x + radius {
                    Beam(from: CGPoint(x: light.tiles.minX, y: middle.y), half: 11, to: CGPoint(x: middle.x + radius, y: middle.y),
                         startsAtRing: false, delay: 0, isJoined: false, opens: light.isSettled)
                }
            }
        }
        .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: focus.isWorking)
        .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: focus.isPlaying)
        .allowsHitTesting(false).accessibilityHidden(true)
        .task {
            try? await Task.sleep(for: .seconds(0.5))
            light.isSettled = true
        }
    }
}

/// Wide where it begins and as thin as a line where it reaches the ring.
private struct Beam: View {
    let from: CGPoint
    let half: CGFloat
    let to: CGPoint
    let startsAtRing: Bool
    let delay: Double
    /// Goes on from the light on a row, or comes out of nothing.
    let isJoined: Bool
    let opens: Bool
    @State private var isOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let color = DS.Palette.ring, ring = UnitPoint(x: to.x > from.x ? 1 : 0, y: 0.5), start = UnitPoint(x: to.x > from.x ? 0 : 1, y: 0.5)
        let area = CGRect(x: min(from.x, to.x), y: 0, width: abs(to.x - from.x), height: 1)
        ZStack(alignment: .topLeading) {
            shape.fill(LinearGradient(stops: [.init(color: color.opacity(isJoined ? 0.27 : 0), location: 0), .init(color: color.opacity(0.16), location: 0.55),
                                              .init(color: color.opacity(0.6), location: 1)], startPoint: start, endPoint: ring))
            FlowLine(path: line, isMoving: !reduceMotion)
        }
        .mask(alignment: .topLeading) {
            GeometryReader { room in
                Rectangle().scaleEffect(x: isOpen || reduceMotion || !opens ? 1 : 0, anchor: startsAtRing ? ring : start)
                    .frame(width: area.width, height: room.size.height).offset(x: area.minX)
            }
        }
        .onAppear { withAnimation(DS.Motion.move.delay(delay)) { isOpen = true } }
        .transition(.opacity)
    }

    private func edge(_ path: inout Path, y: CGFloat, toY: CGFloat) {
        let width = to.x - from.x
        path.addCurve(to: CGPoint(x: to.x, y: toY), control1: CGPoint(x: from.x + width * 0.42, y: y), control2: CGPoint(x: from.x + width * 0.5, y: toY))
    }

    private var shape: Path {
        Path { path in
            let width = to.x - from.x
            path.move(to: CGPoint(x: from.x, y: from.y - half))
            edge(&path, y: from.y - half, toY: to.y - 2)
            path.addLine(to: CGPoint(x: to.x, y: to.y + 2))
            path.addCurve(to: CGPoint(x: from.x, y: from.y + half), control1: CGPoint(x: from.x + width * 0.5, y: to.y + 2),
                          control2: CGPoint(x: from.x + width * 0.42, y: from.y + half))
            path.closeSubpath()
        }
    }

    private var line: Path {
        Path { path in
            path.move(to: from)
            edge(&path, y: from.y, toY: to.y)
        }
    }
}

// MARK: Drawn and moved by Core Animation, so that ClipDrawer itself has nothing to do meanwhile

class LayerView: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Changes layers at once, in the colors of the theme in use.
    func draw(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectiveAppearance.performAsCurrentDrawingAppearance(change)
        CATransaction.commit()
    }

    var density: CGFloat { window?.backingScaleFactor ?? 2 }

    static func forever(_ key: String, _ from: Any, _ to: Any, _ duration: Double, back: Bool = false, linear: Bool = false, offset: Double = 0) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration
        animation.autoreverses = back
        animation.repeatCount = .infinity
        animation.timingFunction = CAMediaTimingFunction(name: linear ? .linear : .easeInEaseOut)
        animation.timeOffset = offset
        animation.preferredFrameRateRange = .ambient
        // Otherwise it is gone once the drawer has been off screen.
        animation.isRemovedOnCompletion = false
        return animation
    }
}

/// Short strokes that run along a line, again and again.
private struct FlowLine: NSViewRepresentable {
    let path: Path
    let isMoving: Bool

    func makeNSView(context: Context) -> FlowLineView { FlowLineView() }
    func updateNSView(_ view: FlowLineView, context: Context) { view.show(path.cgPath, isMoving: isMoving) }
}

private final class FlowLineView: LayerView {
    private let line = CAShapeLayer()

    override init() {
        super.init()
        line.fillColor = nil
        line.lineWidth = 1.5
        line.lineCap = .round
        line.lineDashPattern = [12, 76]
        layer?.addSublayer(line)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ path: CGPath, isMoving: Bool) {
        draw {
            line.path = path
            line.contentsScale = density
            line.strokeColor = NSColor(DS.Palette.ring).cgColor
        }
        if isMoving, line.animation(forKey: "flow") == nil { line.add(Self.forever("lineDashPhase", 88, 0, 2.6, linear: true), forKey: "flow") }
        if !isMoving { line.removeAllAnimations() }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        draw { line.strokeColor = NSColor(DS.Palette.ring).cgColor }
    }
}

/// The part of a tile that is filled, with an edge like water. The edge rises and falls while there is something to hear.
struct WaterFill: NSViewRepresentable {
    let level: Double
    let color: Color
    let opacity: Double
    let isMoving: Bool
    /// Follows a drag at once and glides otherwise.
    let glides: Bool

    func makeNSView(context: Context) -> WaterFillView { WaterFillView() }
    func updateNSView(_ view: WaterFillView, context: Context) { view.show(self) }
}

final class WaterFillView: LayerView {
    private static let wave: CGFloat = 50, depth: CGFloat = 4, length: CGFloat = 2400, height: CGFloat = 900
    private let shape = CAShapeLayer()
    private var shown: WaterFill?

    override init() {
        super.init()
        layer?.masksToBounds = true
        layer?.cornerRadius = DS.Radius.tile
        layer?.cornerCurve = .continuous
        layer?.addSublayer(shape)
        // Its edge is at 0, and it is far longer than any tile is wide.
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -Self.length, y: 0))
        path.addLine(to: .zero)
        for y in stride(from: 0, to: Self.height, by: Self.wave) {
            path.addCurve(to: CGPoint(x: 0, y: y + Self.wave / 2), control1: CGPoint(x: Self.depth, y: y + Self.wave * 0.17), control2: CGPoint(x: Self.depth, y: y + Self.wave * 0.33))
            path.addCurve(to: CGPoint(x: 0, y: y + Self.wave), control1: CGPoint(x: -Self.depth, y: y + Self.wave * 0.67), control2: CGPoint(x: -Self.depth, y: y + Self.wave * 0.83))
        }
        path.addLine(to: CGPoint(x: -Self.length, y: Self.height))
        path.closeSubpath()
        shape.path = path
        shape.opacity = 0
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ fill: WaterFill) {
        let before = shown
        shown = fill
        if fill.isMoving {
            if shape.animation(forKey: "wave") == nil { shape.add(Self.forever("transform.translation.y", 0, -Self.wave, 2.6, linear: true), forKey: "wave") }
        } else {
            shape.removeAnimation(forKey: "wave")
        }
        place(over: before != nil && fill.glides && window != nil ? 0.24 : 0)
    }

    private func place(over duration: Double) {
        guard let shown, bounds.width > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(duration == 0)
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1))
        effectiveAppearance.performAsCurrentDrawingAppearance { shape.fillColor = NSColor(shown.color).cgColor }
        // All of it out of sight at the ends, wave included.
        shape.position = CGPoint(x: bounds.width * shown.level + (shown.level >= 1 ? Self.depth : 0), y: 0)
        shape.opacity = shown.level > 0 ? Float(shown.opacity) : 0
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        place(over: 0)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        place(over: 0)
    }
}

/// A symbol that grows and shrinks a little. `symbolEffect` looks the same, but took 70 MB for nine of them.
struct BreathingSymbol: View {
    let name: String
    let size: CGFloat
    let color: Color
    let isMoving: Bool

    var body: some View {
        // The image itself only makes room.
        Image(systemName: name).font(.system(size: size)).hidden()
            .overlay { SymbolLayer(name: name, size: size, color: color, isMoving: isMoving) }
            .accessibilityHidden(true)
    }
}

private struct SymbolLayer: NSViewRepresentable {
    let name: String
    let size: CGFloat
    let color: Color
    let isMoving: Bool

    func makeNSView(context: Context) -> SymbolLayerView { SymbolLayerView() }
    func updateNSView(_ view: SymbolLayerView, context: Context) {
        view.show(name, size: size, color: color.resolve(in: context.environment).cgColor, isMoving: isMoving)
    }
}

private final class SymbolLayerView: LayerView {
    private let symbol = CALayer(), ink = CALayer()
    private var shown: (name: String, size: CGFloat, density: CGFloat)?

    override init() {
        super.init()
        // The symbol cuts its shape out of the color.
        ink.mask = symbol
        layer?.addSublayer(ink)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ name: String, size: CGFloat, color: CGColor, isMoving: Bool) {
        draw { ink.backgroundColor = color }
        if shown?.name != name || shown?.size != size {
            shown = (name, size, 0)
            drawSymbol()
        }
        if isMoving, ink.animation(forKey: "breath") == nil { ink.add(Self.forever("transform.scale", 1, 1.12, 1.5, back: true), forKey: "breath") }
        if !isMoving { ink.removeAnimation(forKey: "breath") }
    }

    private func drawSymbol() {
        guard let shown, shown.density != density,
              let image = NSImage(systemSymbolName: shown.name, accessibilityDescription: nil)?
                  .withSymbolConfiguration(.init(pointSize: shown.size, weight: .regular)) else { return }
        self.shown?.density = density
        draw {
            // Sharp also when it is largest.
            symbol.contentsScale = density * 1.5
            symbol.contents = image.layerContents(forContentsScale: density * 1.5)
            ink.bounds = CGRect(origin: .zero, size: image.size)
            symbol.frame = ink.bounds
        }
    }

    override func layout() {
        super.layout()
        draw { ink.position = CGPoint(x: bounds.midX, y: bounds.midY) }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        drawSymbol()
    }
}

/// A time whose digits roll on when they change. `numericText` looks much the same, but takes about 10 % of a core.
struct RollingDigits: NSViewRepresentable {
    let text: String
    let font: NSFont
    let color: Color
    let colon: Color
    let rolls: Bool

    func makeNSView(context: Context) -> RollingDigitsView { RollingDigitsView() }
    func updateNSView(_ view: RollingDigitsView, context: Context) {
        view.show(text, font: font, color: color.resolve(in: context.environment).cgColor, colon: colon.resolve(in: context.environment).cgColor, rolls: rolls)
    }
}

final class RollingDigitsView: LayerView {
    /// One place in the time: what is shown there, and what rolls away.
    private struct Place {
        let now = CALayer(), before = CALayer()
        var character: Character?
    }

    private var places: [Place] = []
    private var shown: (text: String, font: NSFont, color: CGColor, colon: CGColor)?
    private var drawn: (scale: CGFloat, density: CGFloat) = (0, 0)

    func show(_ text: String, font: NSFont, color: CGColor, colon: CGColor, rolls: Bool) {
        let before = shown
        shown = (text, font, color, colon)
        let isSameLook = before?.font == font && before?.color == color && before?.colon == colon
        guard !isSameLook || before?.text != text else { return }
        drawDigits(onlyNew: isSameLook && before?.text.count == text.count, rolls: rolls && window != nil)
    }

    /// As large as the font says, unless the room is too narrow for that.
    private var scale: CGFloat {
        guard let shown, bounds.width > 0 else { return 1 }
        let width = ceil(CTLineGetTypographicBounds(line(shown.text), nil, nil, nil))
        return width > bounds.width + 0.5 ? bounds.width / width : 1
    }

    private func line(_ text: String, scale: CGFloat = 1) -> CTLine {
        let string = NSMutableAttributedString(string: text)
        if let shown {
            let font = scale == 1 ? shown.font : NSFont(descriptor: shown.font.fontDescriptor, size: shown.font.pointSize * scale) ?? shown.font
            string.addAttribute(.font, value: font, range: NSRange(location: 0, length: string.length))
            for (index, character) in text.enumerated() {
                string.addAttribute(NSAttributedString.Key(kCTForegroundColorAttributeName as String), value: character.isNumber ? shown.color : shown.colon,
                                    range: NSRange(location: index, length: 1))
            }
        }
        return CTLineCreateWithAttributedString(string)
    }

    private func drawDigits(onlyNew: Bool, rolls: Bool) {
        guard let shown, bounds.width > 0 else { return }
        let scale = scale, density = density, characters = Array(shown.text), line = line(shown.text, scale: scale)
        drawn = (scale, density)
        while places.count < characters.count {
            let place = Place()
            for layer in [place.before, place.now] { self.layer?.addSublayer(layer) }
            places.append(place)
        }
        while places.count > characters.count { places.removeLast(); layer?.sublayers?.suffix(2).forEach { $0.removeFromSuperlayer() } }
        var ascent: CGFloat = 0, descent: CGFloat = 0
        CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        let height = ceil(ascent + descent), left = (bounds.width - CTLineGetOffsetForStringIndex(line, characters.count, nil)) / 2
        draw {
            for index in characters.indices {
                let from = CTLineGetOffsetForStringIndex(line, index, nil), to = CTLineGetOffsetForStringIndex(line, index + 1, nil)
                // Some digits reach a little beyond their own place.
                let spare = ceil(height * 0.08)
                let frame = CGRect(x: left + from - spare, y: (bounds.height - height) / 2, width: to - from + 2 * spare, height: height)
                let changes = places[index].character != characters[index]
                if changes || !onlyNew {
                    let old = places[index].now.contents
                    places[index].now.contents = glyph(index, of: line, at: CGPoint(x: spare - from, y: descent), size: frame.size, density: density)
                    if changes, rolls, onlyNew {
                        places[index].before.contents = old
                        roll(places[index], by: height * 0.3)
                    } else {
                        places[index].before.contents = nil
                    }
                    places[index].character = characters[index]
                }
                for layer in [places[index].before, places[index].now] {
                    layer.contentsScale = density
                    layer.bounds.size = frame.size
                    layer.position = CGPoint(x: frame.midX, y: frame.midY)
                }
                places[index].before.opacity = 0
            }
        }
    }

    /// One character of the line. Drawn as part of the whole, as its neighbours decide how it looks.
    private func glyph(_ index: Int, of line: CTLine, at origin: CGPoint, size: CGSize, density: CGFloat) -> CGImage? {
        guard let context = Images.context(width: Int(ceil(size.width * density)), height: Int(ceil(size.height * density))) else { return nil }
        context.scaleBy(x: density, y: density)
        context.setShouldSmoothFonts(false)
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let count = CTRunGetGlyphCount(run)
            var indices = [CFIndex](repeating: 0, count: count)
            CTRunGetStringIndices(run, CFRange(location: 0, length: count), &indices)
            for place in 0..<count where indices[place] == index {
                context.textPosition = origin
                CTRunDraw(run, context, CFRange(location: place, length: 1))
            }
        }
        return context.makeImage()
    }

    /// Counting down, the next digit comes from above.
    private func roll(_ place: Place, by distance: CGFloat) {
        for (layer, isLeaving) in [(place.now, false), (place.before, true)] {
            let move = CABasicAnimation(keyPath: "transform.translation.y"), fade = CABasicAnimation(keyPath: "opacity"), both = CAAnimationGroup()
            move.fromValue = isLeaving ? 0 : -distance
            move.toValue = isLeaving ? distance : 0
            fade.fromValue = isLeaving ? 1 : 0
            fade.toValue = isLeaving ? 0 : 1
            both.animations = [move, fade]
            both.duration = 0.24
            both.timingFunction = CAMediaTimingFunction(controlPoints: Float(DS.Motion.curve.x1), Float(DS.Motion.curve.y1), Float(DS.Motion.curve.x2), Float(DS.Motion.curve.y2))
            layer.add(both, forKey: "roll")
        }
    }

    override func layout() {
        super.layout()
        drawDigits(onlyNew: drawn == (scale, density), rolls: false)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if drawn.density != density { drawDigits(onlyNew: false, rolls: false) }
    }
}

/// Part of a circle, from the top.
struct RingLayer: NSViewRepresentable {
    let part: Double
    let color: Color
    let line: CGFloat
    /// Takes a second to get from one length to the next.
    let glides: Bool

    func makeNSView(context: Context) -> RingLayerView { RingLayerView() }
    func updateNSView(_ view: RingLayerView, context: Context) {
        view.show(part, color: color.resolve(in: context.environment).cgColor, line: line, glides: glides)
    }
}

final class RingLayerView: LayerView {
    let ring = CAShapeLayer()

    override init() {
        super.init()
        ring.fillColor = nil
        ring.lineCap = .round
        layer?.addSublayer(ring)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ part: Double, color: CGColor, line: CGFloat, glides: Bool) {
        let isNew = ring.strokeColor == nil || window == nil
        CATransaction.begin()
        CATransaction.setDisableActions(isNew || !glides)
        CATransaction.setAnimationDuration(0.32)
        ring.strokeColor = color
        ring.lineWidth = line
        CATransaction.commit()
        guard ring.strokeEnd != part else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(isNew || !glides)
        CATransaction.setAnimationDuration(1)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
        ring.strokeEnd = part
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        let path = CGMutablePath()
        path.addArc(center: CGPoint(x: bounds.midX, y: bounds.midY), radius: min(bounds.width, bounds.height) / 2,
                    startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: false)
        draw {
            ring.path = path
            ring.contentsScale = density
        }
    }
}

/// Runs empty while there is still time.
struct CountdownRing: NSViewRepresentable {
    let seconds: Double

    func makeNSView(context: Context) -> CountdownRingView { CountdownRingView(seconds: seconds) }
    func updateNSView(_ view: CountdownRingView, context: Context) {}
}

final class CountdownRingView: LayerView {
    private let track = CAShapeLayer(), ring = CAShapeLayer()

    init(seconds: Double) {
        super.init()
        for shape in [track, ring] {
            shape.fillColor = nil
            shape.lineWidth = 2
            shape.lineCap = .round
            layer?.addSublayer(shape)
        }
        let running = CABasicAnimation(keyPath: "strokeEnd")
        running.fromValue = 1
        running.toValue = 0
        running.duration = seconds
        running.fillMode = .forwards
        running.isRemovedOnCompletion = false
        ring.add(running, forKey: "running")
        paint()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func paint() {
        draw {
            track.strokeColor = NSColor(DS.Palette.strongHover).cgColor
            ring.strokeColor = NSColor(DS.Palette.text).cgColor
        }
    }

    override func layout() {
        super.layout()
        let path = CGMutablePath()
        path.addArc(center: CGPoint(x: bounds.midX, y: bounds.midY), radius: max(min(bounds.width, bounds.height) / 2 - 1, 0),
                    startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: false)
        draw {
            track.path = path
            ring.path = path
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }
}
