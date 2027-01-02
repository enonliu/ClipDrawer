import AppKit
import SwiftUI

/// Small drawings for lists with nothing in them and for the groups of to-dos. Lines on a field of 160 by 110 points.
enum Picture {
    case today, inbox, waiting, later, copy, star, note, canvas

    static let size = CGSize(width: 160, height: 110)

    struct Stroke {
        enum Paint { case line, fill, ground, shade, cut }
        enum Motion { case none, ray, rise, slip, turn, fall, twinkle, drift, write }
        let path: String
        let paint: Paint
        let opacity: Double
        let motion: Motion
        /// Seconds by which it is ahead of the others.
        let delay: Double

        init(_ path: String, _ paint: Paint = .line, opacity: Double = 1, motion: Motion = .none, delay: Double = 0) {
            self.path = path
            self.paint = paint
            self.opacity = opacity
            self.motion = motion
            self.delay = delay
        }

        /// Only M, L, C and Z, in absolute numbers.
        var cgPath: CGPath {
            let result = CGMutablePath(), parts = path.split(separator: " ")
            var index = 1
            func point() -> CGPoint {
                defer { index += 2 }
                return CGPoint(x: Double(parts[index]) ?? 0, y: Double(parts[index + 1]) ?? 0)
            }
            while index <= parts.count {
                let command = parts[index - 1]
                switch command {
                case "M": result.move(to: point())
                case "L": result.addLine(to: point())
                case "C":
                    let first = point(), second = point()
                    result.addCurve(to: point(), control1: first, control2: second)
                default: result.closeSubpath()
                }
                index += 1
            }
            return result
        }
    }

    var strokes: [Stroke] {
        switch self {
        case .today: return [
            Stroke("M 24 84 C 24 53.07 49.07 28 80 28 C 110.93 28 136 53.07 136 84", motion: .ray),
            Stroke("M 38 84 C 38 60.8 56.8 42 80 42 C 103.2 42 122 60.8 122 84", motion: .ray, delay: 0.6),
            Stroke("M 54 84 C 54 69.64 65.64 58 80 58 C 94.36 58 106 69.64 106 84 Z", .fill, motion: .rise),
            Stroke("M 10 84 L 150 84"),
            Stroke("M 52 93 L 108 93", opacity: 0.6),
            Stroke("M 64 101 L 96 101", opacity: 0.35),
        ]
        case .inbox: return [
            Stroke("M 65 24 L 95 24 C 97.76 24 100 26.24 100 29 L 100 65 C 100 67.76 97.76 70 95 70 L 65 70 C 62.24 70 60 67.76 60 65 L 60 29 C 60 26.24 62.24 24 65 24 Z", .fill, motion: .slip),
            Stroke("M 69 37 L 91 37 M 69 46 L 91 46 M 69 55 L 82 55", .cut, motion: .slip),
            Stroke("M 34 64 L 59 64 C 61 64 62 65 63 67 C 66 74 72 78 80 78 C 88 78 94 74 97 67 C 98 65 99 64 101 64 L 126 64 L 126 92 C 126 96.42 122.42 100 118 100 L 42 100 C 37.58 100 34 96.42 34 92 Z", .shade),
            Stroke("M 34 64 L 43 42 M 126 64 L 117 42", opacity: 0.45),
        ]
        case .waiting: return [
            Stroke("M 56 14 L 104 14 M 56 98 L 104 98", motion: .turn),
            Stroke("M 61 14 L 61 26 C 61 40 77 46 77 56 C 77 66 61 72 61 86 L 61 98 M 99 14 L 99 26 C 99 40 83 46 83 56 C 83 66 99 72 99 86 L 99 98", motion: .turn),
            Stroke("M 65 30 L 95 30 C 93 40 82 45 80 54 C 78 45 67 40 65 30 Z", .fill, motion: .turn),
            Stroke("M 64 97 C 65 88 73 84 80 82 C 87 84 95 88 96 97 Z", .fill, motion: .turn),
            Stroke("M 80 56 L 80 80", motion: .fall),
        ]
        case .later: return [
            Stroke("M 92 78 C 77.45 79.66 63.63 71.25 58.44 57.56 C 53.25 43.87 58.01 28.4 70 20 C 56.91 26.25 49.44 40.32 51.59 54.66 C 53.73 69.01 64.99 80.27 79.34 82.41 C 93.68 84.56 107.75 77.09 114 64 C 108.99 71.58 100.99 76.67 92 78 Z", .fill),
            Stroke("M 112 20 L 112 30 M 107 25 L 117 25", motion: .twinkle),
            Stroke("M 134 44 L 134 52 M 130 48 L 138 48", motion: .twinkle, delay: 1.2),
            Stroke("M 91.8 40 C 91.8 38.78 92.78 37.8 94 37.8 C 95.22 37.8 96.2 38.78 96.2 40 C 96.2 41.22 95.22 42.2 94 42.2 C 92.78 42.2 91.8 41.22 91.8 40 Z", .fill, motion: .twinkle, delay: 2.0),
            Stroke("M 28 30 C 28 28.9 28.9 28 30 28 C 31.1 28 32 28.9 32 30 C 32 31.1 31.1 32 30 32 C 28.9 32 28 31.1 28 30 Z", .fill, motion: .twinkle, delay: 0.7),
            Stroke("M 34 96 L 96 96 M 50 104 L 120 104", opacity: 0.6, motion: .drift),
        ]
        case .copy: return [
            Stroke("M 74 16 L 110 16 C 114.42 16 118 19.58 118 24 L 118 74 C 118 78.42 114.42 82 110 82 L 74 82 C 69.58 82 66 78.42 66 74 L 66 24 C 66 19.58 69.58 16 74 16 Z", opacity: 0.5, motion: .rise),
            Stroke("M 52 30 L 88 30 C 92.42 30 96 33.58 96 38 L 96 88 C 96 92.42 92.42 96 88 96 L 52 96 C 47.58 96 44 92.42 44 88 L 44 38 C 44 33.58 47.58 30 52 30 Z", .ground),
            Stroke("M 56 48 L 84 48 M 56 60 L 84 60", motion: .write),
            Stroke("M 56 72 L 70 72"),
        ]
        case .star: return [
            Stroke("M 80 18 L 91 41 L 116 44 L 98 61 L 103 86 L 80 74 L 57 86 L 62 61 L 44 44 L 69 41 Z", .fill, motion: .rise),
            Stroke("M 126 26 L 126 36 M 121 31 L 131 31", motion: .twinkle),
            Stroke("M 36 66 L 36 74 M 32 70 L 40 70", motion: .twinkle, delay: 1.3),
            Stroke("M 56 100 L 104 100", opacity: 0.4),
        ]
        case .note: return [
            Stroke("M 55 14 L 105 14 C 109.97 14 114 18.03 114 23 L 114 91 C 114 95.97 109.97 100 105 100 L 55 100 C 50.03 100 46 95.97 46 91 L 46 23 C 46 18.03 50.03 14 55 14 Z"),
            Stroke("M 60 36 L 100 36", motion: .write),
            Stroke("M 60 52 L 100 52", motion: .write, delay: 0.25),
            Stroke("M 60 68 L 84 68", motion: .write, delay: 0.5),
        ]
        case .canvas: return [
            Stroke("M 36 22 L 80 22 C 83.31 22 86 24.69 86 28 L 86 56 C 86 59.31 83.31 62 80 62 L 36 62 C 32.69 62 30 59.31 30 56 L 30 28 C 30 24.69 32.69 22 36 22 Z", .fill, opacity: 0.9, motion: .rise),
            Stroke("M 100 22 L 126 22 C 129.31 22 132 24.69 132 28 L 132 80 C 132 83.31 129.31 86 126 86 L 100 86 C 96.69 86 94 83.31 94 80 L 94 28 C 94 24.69 96.69 22 100 22 Z"),
            Stroke("M 48 70 L 80 70 C 83.31 70 86 72.69 86 76 L 86 92 C 86 95.31 83.31 98 80 98 L 48 98 C 44.69 98 42 95.31 42 92 L 42 76 C 42 72.69 44.69 70 48 70 Z", motion: .rise, delay: 1.5),
        ]
        }
    }
}

struct LinePicture: View {
    let picture: Picture
    let color: Color
    var isMoving = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        PictureLayers(picture: picture, color: color, isMoving: isMoving && !reduceMotion)
            .aspectRatio(Picture.size, contentMode: .fit).accessibilityHidden(true)
    }
}

private struct PictureLayers: NSViewRepresentable {
    let picture: Picture
    let color: Color
    let isMoving: Bool

    func makeNSView(context: Context) -> PictureLayersView { PictureLayersView() }
    func updateNSView(_ view: PictureLayersView, context: Context) { view.show(picture, color: color, isMoving: isMoving) }
}

private final class PictureLayersView: LayerView {
    private let root = CALayer()
    private var picture: Picture?
    private var color = Color.clear
    private var isMoving = false
    private var drawn: [(Picture.Stroke, CAShapeLayer)] = []

    override init() {
        super.init()
        root.bounds = CGRect(origin: .zero, size: Picture.size)
        root.anchorPoint = .zero
        layer?.addSublayer(root)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ picture: Picture, color: Color, isMoving: Bool) {
        self.color = color
        if picture != self.picture {
            self.picture = picture
            self.isMoving = false
            root.sublayers = nil
            drawn = picture.strokes.map { stroke in
                let shape = CAShapeLayer()
                // The hourglass turns around its middle.
                shape.bounds = root.bounds
                shape.anchorPoint = CGPoint(x: 0.5, y: 56 / Picture.size.height)
                shape.position = CGPoint(x: 80, y: 56)
                shape.path = stroke.cgPath
                shape.lineWidth = 2
                shape.lineCap = .round
                shape.lineJoin = .round
                if stroke.motion == .fall { shape.lineDashPattern = [2, 6] }
                root.addSublayer(shape)
                return (stroke, shape)
            }
        }
        paint()
        guard isMoving != self.isMoving else { return }
        self.isMoving = isMoving
        for (stroke, shape) in drawn {
            shape.removeAllAnimations()
            if isMoving { for (index, animation) in stroke.animations.enumerated() { shape.add(animation, forKey: "\(index)") } }
        }
    }

    private func paint() {
        draw {
            let ink = NSColor(color), ground = NSColor(DS.Palette.base)
            for (stroke, shape) in drawn {
                shape.opacity = Float(stroke.motion == .ray ? 0.4 : stroke.opacity)
                shape.contentsScale = density * max(root.affineTransform().a, 1)
                switch stroke.paint {
                case .fill: shape.fillColor = ink.cgColor
                case .shade: shape.fillColor = (ground.usingColorSpace(.sRGB)?.blended(withFraction: 0.22, of: ink.usingColorSpace(.sRGB) ?? ink) ?? ground).cgColor
                case .ground: shape.fillColor = ground.cgColor
                case .line, .cut: shape.fillColor = nil
                }
                switch stroke.paint {
                case .fill: shape.strokeColor = nil
                case .cut: shape.strokeColor = ground.cgColor
                default: shape.strokeColor = ink.cgColor
                }
            }
        }
    }

    override func layout() {
        super.layout()
        draw { root.setAffineTransform(CGAffineTransform(scaleX: bounds.width / Picture.size.width, y: bounds.width / Picture.size.width)) }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }
}

extension CAFrameRateRange {
    /// For what moves all the time. It is slow, so a 120 Hz screen need not work twice as hard for it.
    static let ambient = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
}

private extension Picture.Stroke {
    @MainActor var animations: [CAAnimation] {
        func frames(_ key: String, _ values: [Any], _ times: [NSNumber], _ duration: Double) -> CAAnimation {
            let animation = CAKeyframeAnimation(keyPath: key)
            animation.values = values
            animation.keyTimes = times
            animation.duration = duration
            animation.repeatCount = .infinity
            animation.calculationMode = .linear
            animation.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: values.count - 1)
            animation.timeOffset = delay
            animation.preferredFrameRateRange = .ambient
            animation.isRemovedOnCompletion = false
            return animation
        }
        switch motion {
        case .none: return []
        case .ray: return [LayerView.forever("opacity", 0.18, 0.6, 1.7, back: true, offset: delay)]
        case .rise: return [LayerView.forever("transform.translation.y", 5, -3, paint == .fill ? 5 : 3, back: true, offset: delay)]
        case .slip:
            return [frames("transform.translation.y", [-16, 0, 0, 30, 30], [0, 0.25, 0.55, 0.85, 1], 3.6),
                    frames("opacity", [0, 1, 1], [0, 0.25, 1], 3.6)]
        case .turn: return [frames("transform.rotation.z", [0, 0, Double.pi], [0, 0.88, 1], 9)]
        case .fall: return [LayerView.forever("lineDashPhase", 0, -8, 0.9, linear: true)]
        case .twinkle: return [LayerView.forever("opacity", 0.25, 1, 1.4, back: true, offset: delay)]
        case .drift: return [LayerView.forever("transform.translation.x", -5, 7, 8, back: true)]
        case .write: return [frames("strokeEnd", [0, 0, 1, 1], [0, 0.08, 0.55, 1], 4)]
        }
    }
}

/// Fills a list with nothing in it. In a low drawer only the words are left.
struct EmptyPicture: View {
    let picture: Picture
    var color = DS.Palette.all
    let title: String
    var detail: String?

    var body: some View {
        ViewThatFits(in: .vertical) {
            VStack(spacing: 0) {
                LinePicture(picture: picture, color: color).frame(width: 176, height: 121).padding(.bottom, DS.Space.s)
                words
            }
            words
        }
        .multilineTextAlignment(.center)
        .padding(DS.Space.l).frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.intoFocus())
    }

    private var words: some View {
        VStack(spacing: DS.Space.line) {
            Text(title).font(DS.Typeface.entryStrong)
            if let detail { Text(detail).font(DS.Typeface.body).foregroundStyle(DS.Palette.secondaryText) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
