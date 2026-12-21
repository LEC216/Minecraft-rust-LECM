/// DisplayLink's target interval and delivered callback cadence can differ.
/// Count actual calls, including when the Rust event queue coalesces ticks.
struct DisplayLinkSample {
    private var start: Double?
    private var count = 0
    private(set) var callbacks: Int32 = 0
    private(set) var target: Int32 = 0

    mutating func record(timestamp: Double, targetTimestamp: Double) {
        let interval = targetTimestamp - timestamp
        target = interval.isFinite && interval >= 0.001 && interval <= 1
            ? Int32((1 / interval).rounded()) : 0
        guard let start, timestamp > start, timestamp - start < 2 else {
            self.start = timestamp
            count = 0
            callbacks = 0
            return
        }
        count += 1
        let elapsed = timestamp - start
        if elapsed >= 1 {
            callbacks = Int32((Double(count) / elapsed).rounded())
            self.start = timestamp
            count = 0
        }
    }
}
