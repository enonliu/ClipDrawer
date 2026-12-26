import Foundation

/// Large blocks that were freed can stay ready for reuse, and then still count as the app's memory. After work
/// on pictures they are given back, because the next picture may be hours away.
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
