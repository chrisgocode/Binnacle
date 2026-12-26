import QuartzCore
import UIKit

/// Calls back before each screen frame, and no more often than there is something to show.
///
/// A tablet on a dashboard in the sun overheats easily, so it also halves its rate when the device is hot or
/// saving power. That's kinder than iOS dimming the screen.
@MainActor final class FrameLoop: NSObject {
    enum Pace {
        /// 60 a second, for driving.
        case smooth
        /// 30 a second, for slow movement.
        case gentle
        /// 10 a second, to notice when something starts moving again.
        case idle
        case paused
    }

    var pace = Pace.smooth { didSet { if pace != oldValue { applyPace() } } }

    /// Called with the seconds since the previous frame.
    private let onFrame: (Double) -> Void
    private var link: CADisplayLink?

    /// `onFrame` must not hold its owner strongly: the loop lives until `stop()`.
    init(onFrame: @escaping (Double) -> Void) {
        self.onFrame = onFrame
        super.init()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
        applyPace()
        for change in [ProcessInfo.thermalStateDidChangeNotification, .NSProcessInfoPowerStateDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(strainChanged), name: change, object: nil)
        }
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick(_ link: CADisplayLink) { onFrame(min(0.1, link.targetTimestamp - link.timestamp)) }

    @objc nonisolated private func strainChanged() { Task { @MainActor in applyPace() } }

    private func applyPace() {
        link?.isPaused = pace == .paused
        let rate = Self.rate(for: pace, strained: ProcessInfo.processInfo.isStrained)
        link?.preferredFrameRateRange = .init(minimum: min(rate, 24), maximum: rate, preferred: rate)
    }

    static func rate(for pace: Pace, strained: Bool) -> Float {
        switch pace {
        case .smooth: strained ? 30 : 60
        case .gentle: 30
        case .idle, .paused: 10
        }
    }
}

extension ProcessInfo {
    /// Too hot, or in Low Power Mode.
    nonisolated var isStrained: Bool { isLowPowerModeEnabled || thermalState.rawValue >= ThermalState.serious.rawValue }
}
