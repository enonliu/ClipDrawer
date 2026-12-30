import AppKit
import ClipDrawerCore
import SwiftUI

/// Says in less than a second that a picture was copied, right where it was taken: a blink of light and a word. It takes neither clicks nor the keyboard.
@MainActor
enum CopiedFlash {
    static let duration = 0.75
    private(set) static var panel: NSPanel?

    /// `area` is on the screen, measured from its lower left corner like everything of AppKit.
    static func show(_ area: NSRect) {
        hide()
        // Room for the word, however small the picture is.
        let frame = area.insetBy(dx: min(0, (area.width - 180) / 2), dy: min(0, (area.height - 80) / 2)).integral
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.animationBehavior = .none
        let view = FlashView(light: area.offsetBy(dx: -frame.minX, dy: -frame.minY))
        panel.contentView = view
        panel.orderFrontRegardless()
        view.play()
        self.panel = panel
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { if self.panel === panel { hide() } }
    }

    static func hide() {
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
    }
}

private final class FlashView: NSView {
    private let light = CALayer()
    private let word: NSView

    init(light area: CGRect) {
        word = NSHostingView(rootView: Label { Text(L("已复制", "Copied")) } icon: { Image(systemName: "checkmark").foregroundStyle(DS.Palette.shot) }
            .font(DS.Typeface.entryStrong).foregroundStyle(DS.Palette.text).fixedSize()
            .padding(.horizontal, DS.Space.l).frame(height: 40)
            .background(DS.Palette.panel, in: Capsule()).overlay(Capsule().strokeBorder(DS.Palette.line))
            .environment(\.colorScheme, .dark))
        super.init(frame: .zero)
        wantsLayer = true
        light.frame = area
        light.cornerRadius = 4
        light.borderWidth = 2
        light.borderColor = NSColor(CaptureView.frameColor).cgColor
        light.backgroundColor = NSColor.white.withAlphaComponent(0.45).cgColor
        light.opacity = 0
        layer?.addSublayer(light)
        word.wantsLayer = true
        addSubview(word)
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let size = word.fittingSize
        word.frame = CGRect(x: (light.frame.midX - size.width / 2).rounded(), y: (light.frame.midY - size.height / 2).rounded(), width: size.width, height: size.height)
    }

    func play() {
        layoutSubtreeIfNeeded()
        let isCalm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        func fade(_ layer: CALayer?, _ values: [Double], _ times: [NSNumber], _ duration: Double) {
            let animation = CAKeyframeAnimation(keyPath: "opacity")
            animation.values = values
            animation.keyTimes = times
            animation.duration = duration
            animation.fillMode = .forwards
            animation.isRemovedOnCompletion = false
            layer?.add(animation, forKey: "fade")
        }
        if !isCalm {
            fade(light, [1, 0], [0, 1], 0.22)
            let rise = CABasicAnimation(keyPath: "transform.translation.y")
            rise.fromValue = -6
            rise.toValue = 0
            rise.duration = 0.18
            rise.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
            word.layer?.add(rise, forKey: "rise")
        }
        fade(word.layer, [0, 1, 1, 0], [0, 0.18, 0.75, 1], CopiedFlash.duration)
    }
}
