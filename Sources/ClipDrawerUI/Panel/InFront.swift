import AppKit

// ClipDrawer has no icon in the Dock. Asked politely with `activate()`, macOS may refuse to bring such an app forward
// while another one is in use, and its window would open behind that one.

extension NSApplication {
    func comeForward() { activate(ignoringOtherApps: true) }
}

extension NSWindow {
    func showInFront() {
        NSApp.comeForward()
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
    }
}

extension NSAlert {
    @discardableResult
    func runInFront() -> NSApplication.ModalResponse {
        NSApp.comeForward()
        return runModal()
    }
}

extension NSSavePanel {
    func runInFront() -> NSApplication.ModalResponse {
        NSApp.comeForward()
        return runModal()
    }
}
