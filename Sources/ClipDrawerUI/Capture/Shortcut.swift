import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A key combination that works in every app.
public struct Shortcut: Codable, Equatable, Sendable {
    var keyCode: UInt16
    var modifiers: UInt
    /// The name of the key on the keyboard it was recorded with.
    var key: String

    static let capture = Shortcut(keyCode: UInt16(kVK_ANSI_A), flags: [.command, .shift], key: "A")

    init(keyCode: UInt16, flags: NSEvent.ModifierFlags, key: String) {
        self.keyCode = keyCode
        self.modifiers = flags.intersection([.command, .shift, .option, .control]).rawValue
        self.key = key
    }

    /// nil when the keys pressed cannot serve: a letter needs ⌘ or ⌃, or it could not be typed any more.
    init?(_ event: NSEvent) {
        let isFunctionKey = Self.functionKeys[Int(event.keyCode)] != nil
        guard isFunctionKey || !event.modifierFlags.isDisjoint(with: [.command, .control]) else { return nil }
        let typed = event.characters(byApplyingModifiers: [])?.uppercased() ?? ""
        guard let key = Self.names[Int(event.keyCode)] ?? (typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : typed)
        else { return nil }
        self.init(keyCode: event.keyCode, flags: event.modifierFlags, key: key)
    }

    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    var title: String {
        [(NSEvent.ModifierFlags.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
            .filter { flags.contains($0.0) }.map(\.1).joined() + key
    }

    var carbonModifiers: UInt32 {
        [(NSEvent.ModifierFlags.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey)]
            .filter { flags.contains($0.0) }.reduce(0) { $0 | UInt32($1.1) }
    }

    /// Whether macOS itself has a shortcut with these keys, such as ⌘⇧4.
    var isUsedBySystem: Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr,
              let entries = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return entries.contains {
            $0[kHISymbolicHotKeyEnabled as String] as? Bool == true
                && $0[kHISymbolicHotKeyCode as String] as? Int == Int(keyCode)
                && $0[kHISymbolicHotKeyModifiers as String] as? Int == Int(carbonModifiers)
        }
    }

    private static let functionKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13",
        kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
    ]
    private static let names = functionKeys.merging([
        kVK_Space: "空格", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
    ]) { $1 }
}

/// Listens for a key combination while any app is in use. Needs no permission.
@MainActor
final class HotKey {
    private static var actions: [UInt32: () -> Void] = [:]
    private static var nextID: UInt32 = 1
    private static var isListening = false

    private let id: UInt32
    private var reference: EventHotKeyRef?

    /// nil when macOS refuses the keys, usually because another app holds them.
    init?(keyCode: UInt16, modifiers: UInt32, action: @escaping () -> Void) {
        Self.listen()
        id = Self.nextID
        Self.nextID += 1
        let name = EventHotKeyID(signature: 0x434C_4452, id: id)
        guard RegisterEventHotKey(UInt32(keyCode), modifiers, name, GetEventDispatcherTarget(), 0, &reference) == noErr
        else { return nil }
        Self.actions[id] = action
    }

    func cancel() {
        Self.actions[id] = nil
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
    }

    private static func listen() {
        guard !isListening else { return }
        isListening = true
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
            var name = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &name)
            let id = name.id
            MainActor.assumeIsolated { HotKey.actions[id]?() }
            return noErr
        }, 1, &pressed, nil, nil)
    }
}

/// Shows the screenshot shortcut in Settings and records a new one.
struct ShortcutPicker: View {
    @ObservedObject var settings: AppSettings
    @State private var monitor: Any?
    @State private var hint: String?

    var body: some View {
        LabeledContent("快捷键") {
            HStack(spacing: 6) {
                Button { settings.isRecordingShortcut ? stop() : record() } label: {
                    Text(settings.isRecordingShortcut ? "请按下新的组合键…" : settings.captureShortcut?.title ?? "未设置")
                        .frame(minWidth: 120)
                }
                .help("点一下，再按下新的组合键。按 Esc 取消")
                if settings.captureShortcut != nil { Button("清除") { stop(); settings.captureShortcut = nil } }
                if settings.captureShortcut != .capture { Button("恢复默认") { stop(); settings.captureShortcut = .capture } }
            }
        }
        .onDisappear(perform: stop)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
        if let hint { Text(hint).font(.caption).foregroundStyle(.secondary) }
    }

    private func record() {
        settings.isRecordingShortcut = true
        hint = nil
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated {
                if Int(event.keyCode) == kVK_Escape {
                    stop()
                } else if let shortcut = Shortcut(event) {
                    settings.captureShortcut = shortcut
                    stop()
                } else {
                    hint = "组合键里要有 ⌘ 或 ⌃，也可以单独用 F1 到 F19。"
                }
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if settings.isRecordingShortcut { settings.isRecordingShortcut = false }
    }
}
