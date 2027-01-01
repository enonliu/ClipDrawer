import AppKit
import ClipDrawerCore
import SwiftUI

/// A message at the top of the screen that needs neither the menu bar icon nor permission to send notifications.
/// It never takes the keyboard, and it waits for someone who is away.
@MainActor
final class Notice {
    struct Content {
        var symbol: String
        var title: String
        var detail: String
        var action: (title: String, run: () -> Void)?
        /// Until it is closed or replaced, for something that is still going on.
        var stays = false
        /// How long it stays while the Mac is being used.
        var seconds = Notice.duration
    }

    /// Seconds it stays while the Mac is being used.
    static let duration = 12

    private(set) var panel: NSPanel?
    private var timer: Timer?
    private var seen = 0
    private(set) var content: Content?

    /// Seconds since the last use of the mouse or the keyboard.
    var idle: () -> TimeInterval = {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    func show(_ content: Content, on screen: NSScreen? = nil) {
        hide()
        let mouse = NSEvent.mouseLocation
        guard let screen = screen ?? NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? .main else { return }
        let host = ClickableHost(rootView: NoticeView(content: content) { [weak self] in self?.hide() })
        let size = host.fittingSize
        let panel = NoticePanel(contentRect: NSRect(
            x: (screen.frame.midX - size.width / 2).rounded(),
            y: screen.frame.maxY - DrawerController.menuBarHeight(screen) - 10 - size.height, width: size.width, height: size.height),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = host
        panel.orderFrontRegardless()
        self.panel = panel
        self.content = content
        guard !content.stays else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func tick() {
        guard let panel else { return }
        // Nobody may be there to see it, or it is being read.
        guard idle() < 5, !NSMouseInRect(NSEvent.mouseLocation, panel.frame, false) else { return }
        seen += 1
        if seen >= content?.seconds ?? 0 { hide() }
    }

    func hide() {
        timer?.invalidate()
        timer = nil
        seen = 0
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        content = nil
    }
}

extension Notice.Content {
    /// What to say when a phase of the focus timer has ended by itself.
    @MainActor
    static func ended(_ phase: FocusTimer.Phase, focus: FocusModel, todo: String?) -> Self {
        guard phase == .focus else {
            return Self(symbol: "timer", title: L("休息结束", "The break is over"), detail: L("准备好了就开始下一轮", "Start the next round when you are ready"),
                        action: (L("开始下一轮", "Start"), { focus.start() }))
        }
        let minutes = Int(focus.timer.phase.length / 60)
        return Self(symbol: "cup.and.saucer", title: L("专注结束，休息 \(minutes) 分钟", "Well done. Take \(minutes) minutes off"),
                    detail: focus.soundsEnded ? L("白噪音已停", "The sounds have stopped") : todo ?? L("今天完成 \(focus.roundsToday) 轮", "Rounds today: \(focus.roundsToday)"),
                    action: (L("跳过休息", "Skip the Break"), { focus.skip() }))
    }

    /// Shown when pictures were dropped and the texts picked with them were not.
    static var textCopied: Self {
        Self(symbol: "doc.on.clipboard", title: L("文字已复制", "Text copied"),
             detail: L("点一下输入框，按 ⌘V 粘贴", "Click the text field and press ⌘V"), seconds: 6)
    }

    /// Shown when the icon was dragged out of the menu bar, as the way back is not obvious.
    static var iconRemoved: Self {
        Self(symbol: "menubar.rectangle", title: L("菜单栏图标已关闭", "The menu bar icon is off"),
             detail: L("重新打开 ClipDrawer，就能在设置里把它显示回来", "Open ClipDrawer again to bring it back in Settings"))
    }
}

private final class NoticePanel: NSPanel {
    override var canBecomeKey: Bool { false }
}

/// The app in use keeps the keyboard, so the first click has to count.
private final class ClickableHost: NSHostingView<NoticeView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct NoticeView: View {
    let content: Notice.Content
    let close: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.notice, style: .continuous)
        HStack(spacing: DS.Space.m) {
            Image(systemName: content.symbol).font(.system(size: 20)).foregroundStyle(DS.Palette.ring).frame(width: 28)
                // Read out as “error” or “timer”, which the title says better.
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DS.Space.line) {
                Text(content.title).font(DS.Typeface.entryStrong)
                Text(content.detail).font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText)
            }
            .lineLimit(1).frame(minWidth: 150, maxWidth: 300, alignment: .leading)
            if let action = content.action {
                Button { close(); action.run() } label: {
                    Text(action.title).font(DS.Typeface.bodyStrong).foregroundStyle(DS.Palette.onAccent)
                        .padding(.horizontal, DS.Space.margin).frame(height: 32)
                        .background(DS.Palette.accent, in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            IconButton("xmark", help: L("关闭", "Close"), radius: DS.Size.iconButton / 2, action: close)
        }
        .foregroundStyle(DS.Palette.text)
        .padding(.leading, DS.Space.l).padding(.trailing, DS.Space.m).padding(.vertical, DS.Space.m)
        .fixedSize()
        .background(DS.Palette.panel, in: shape)
        .overlay(shape.strokeBorder(DS.Palette.line))
        .environment(\.locale, Language.current.locale)
    }
}

/// For pictures of the interface.
@MainActor
public enum NoticePreview {
    public static func view(focus: FocusModel) -> some View { NoticeView(content: .ended(.focus, focus: focus, todo: nil)) {} }
}
