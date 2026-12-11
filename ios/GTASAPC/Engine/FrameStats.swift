import Foundation
import QuartzCore

/// Rolling frame-time statistics (CPU side, per presented frame).
final class FrameStats {
    private var samples = [Double](repeating: 0, count: 240)
    private var index = 0
    private var filled = 0
    private var last: CFTimeInterval = 0
    private(set) var totalFrames = 0
    private(set) var faults = 0

    func mark(_ now: CFTimeInterval = CACurrentMediaTime()) {
        defer { last = now }
        guard last > 0 else { return }
        samples[index] = (now - last) * 1000
        index = (index + 1) % samples.count
        filled = min(filled + 1, samples.count)
        totalFrames += 1
    }

    func noteFault() { faults += 1 }

    func reset() { index = 0; filled = 0; last = 0 }

    struct Snapshot { let fps: Double; let p50: Double; let p95: Double; let p99: Double; let frames: Int }

    func snapshot() -> Snapshot {
        guard filled > 0 else { return Snapshot(fps: 0, p50: 0, p95: 0, p99: 0, frames: totalFrames) }
        let s = samples.prefix(filled).sorted()
        func pct(_ p: Double) -> Double { s[min(s.count - 1, Int(Double(s.count - 1) * p))] }
        let mean = s.reduce(0, +) / Double(s.count)
        return Snapshot(fps: mean > 0 ? 1000 / mean : 0, p50: pct(0.5), p95: pct(0.95), p99: pct(0.99), frames: totalFrames)
    }
}
