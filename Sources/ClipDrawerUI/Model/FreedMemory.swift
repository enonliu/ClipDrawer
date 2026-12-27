import Foundation

/// Large blocks that were freed can stay ready for reuse, and then still count as the app's memory. After work
/// on pictures they are given back, because the next picture may be hours away.
@MainActor
enum FreedMemory {
    private static var pending: DispatchWorkItem?

    /// Soon, once what is running has let go of its data, and once more for what the system's own frameworks
    /// let go later. Asking again before that waits a little longer.
    static func returnSoon() {
        schedule(after: 0.5) { schedule(after: 5) {} }
    }

    private static func schedule(after delay: TimeInterval, then next: @escaping @MainActor () -> Void) {
        pending?.cancel()
        let work = DispatchWorkItem {
            malloc_zone_pressure_relief(nil, 0)
            MainActor.assumeIsolated(next)
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
}
