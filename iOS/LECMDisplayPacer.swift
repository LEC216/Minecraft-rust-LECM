#if LECM_ENGINE_DIRECT_START
import QuartzCore
import UIKit

@MainActor
private final class LECMDisplayPacer: NSObject {
    static let shared = LECMDisplayPacer()

    private(set) var sample = DisplayLinkSample()
    private var link: CADisplayLink?
    private var tickGame: (@convention(c) () -> Void)?

    func start(tick: @escaping @convention(c) () -> Void) {
        guard link == nil else { return }
        tickGame = tick
        let displayLink = CADisplayLink(target: self, selector: #selector(frame(_:)))
        // iOS may lower the rate for power, heat or accessibility. The
        // renderer runs at the actual cadence rather than assuming 120 Hz.
        displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        displayLink.add(to: .main, forMode: .common)
        link = displayLink
    }

    func stop() {
        link?.invalidate()
        link = nil
        tickGame = nil
        sample = DisplayLinkSample()
    }

    @objc private func frame(_ link: CADisplayLink) {
        guard UIApplication.shared.applicationState == .active else { return }
        sample.record(timestamp: link.timestamp, targetTimestamp: link.targetTimestamp)
        tickGame?()
    }
}

@MainActor
@_cdecl("lecm_swift_display_sample")
func lecmSwiftDisplaySample(_ target: UnsafeMutablePointer<Int32>, _ callbacks: UnsafeMutablePointer<Int32>) {
    let sample = LECMDisplayPacer.shared.sample
    target.pointee = sample.target
    callbacks.pointee = sample.callbacks
}

@MainActor
@_cdecl("lecm_swift_pace_display")
func lecmSwiftPaceDisplay(_ rawView: UnsafeMutableRawPointer?, _ tick: @escaping @convention(c) () -> Void) -> Int32 {
    guard let rawView, UIApplication.shared.applicationState == .active else {
        LECMDisplayPacer.shared.stop()
        return 0
    }
    let view = Unmanaged<UIView>.fromOpaque(rawView).takeUnretainedValue()
    // The pinned winit host can use a UIWindow without a UIWindowScene.
    guard let window = view.window,
          (window.windowScene?.screen ?? window.screen).maximumFramesPerSecond >= 120 else {
        LECMDisplayPacer.shared.stop()
        return 0
    }
    LECMDisplayPacer.shared.start(tick: tick)
    return 1
}
#endif
