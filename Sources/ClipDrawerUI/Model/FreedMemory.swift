import Foundation

/// Large blocks that were freed stay with the app for reuse and still count as its memory. After work on
/// pictures that is over 100 MB, while the next picture may be hours away.
@MainActor
enum FreedMemory {
    private static var pending: DispatchWorkItem?

    /// Soon, once what is running has let go of its data. Asking again before that waits a little longer.
    static func returnSoon() {
        pending?.cancel()
        let work = DispatchWorkItem { malloc_zone_pressure_relief(nil, 0) }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }
}
