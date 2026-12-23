import Foundation
#if os(iOS)
import QuartzCore
#endif

/// Keeps scrolling after a fling, slowing down like a native scroll view.
/// `step` receives the distance to move this frame and returns false to stop (e.g. at the data edge).
@MainActor
final class MomentumDriver: NSObject {
    /// Fraction of velocity kept per second (matches UIScrollView's normal deceleration).
    private let decayPerSecond = 0.135
    private var velocity: Double
    private let step: @MainActor (Double) -> Bool
    private var lastTimestamp: Double = 0

    #if os(iOS)
    private var link: CADisplayLink?
    #else
    private var timer: Timer?
    #endif

    init(velocity: Double, step: @escaping @MainActor (Double) -> Bool) {
        self.velocity = velocity
        self.step = step
        super.init()
    }

    func start() {
        #if os(iOS)
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
        #else
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.advance(to: ProcessInfo.processInfo.systemUptime) }
        }
        #endif
    }

    func stop() {
        #if os(iOS)
        link?.invalidate()
        link = nil
        #else
        timer?.invalidate()
        timer = nil
        #endif
    }

    #if os(iOS)
    @objc private func tick(_ link: CADisplayLink) {
        advance(to: link.timestamp)
    }
    #endif

    private func advance(to timestamp: Double) {
        guard lastTimestamp > 0 else {
            lastTimestamp = timestamp
            return
        }
        let dt = min(timestamp - lastTimestamp, 0.05)
        lastTimestamp = timestamp
        velocity *= pow(decayPerSecond, dt)
        if abs(velocity) < 15 || !step(velocity * dt) {
            stop()
        }
    }
}
