import AppKit

/// Gives memory back to the system after work on pictures. By itself an app in the background keeps it: AppKit
/// empties its autorelease pool only when an event arrives, and large freed blocks stay ready for reuse.
/// After a few pictures that is over 100 MB, while the next event may be hours away.
@MainActor
enum FreedMemory {
    private static var pending: DispatchWorkItem?

    /// Soon, once what is running has let go of its data. Asking again before that waits a little longer.
    static func returnSoon() {
        pending?.cancel()
        let work = DispatchWorkItem {
            if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                              windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
                NSApplication.shared.postEvent(event, atStart: false)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { malloc_zone_pressure_relief(nil, 0) }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }
}
