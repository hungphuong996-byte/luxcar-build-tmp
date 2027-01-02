import Foundation

public final class SpeedFilter {
    private let alpha: Double
    private let deadzoneKmh: Double
    private var hasFix = false
    public private(set) var smoothedKmh: Double = 0.0

    public var displayedKmh: Int {
        Int(smoothedKmh.rounded())
    }

    public init(alpha: Double = 0.35, deadzoneKmh: Double = 2.0) {
        self.alpha = min(max(alpha, 0.05), 1.0)
        self.deadzoneKmh = max(deadzoneKmh, 0.0)
    }

    @discardableResult
    public func ingest(speedMetersPerSecond: Double, horizontalAccuracy: Double) -> Int {
        guard horizontalAccuracy >= 0, horizontalAccuracy <= 40.0 else {
            return displayedKmh
        }
        guard speedMetersPerSecond >= 0 else {
            return displayedKmh
        }

        var rawKmh = speedMetersPerSecond * 3.6
        if rawKmh < deadzoneKmh {
            rawKmh = 0.0
        }

        if !hasFix {
            smoothedKmh = rawKmh
            hasFix = true
        } else {
            smoothedKmh = (alpha * rawKmh) + ((1.0 - alpha) * smoothedKmh)
            if rawKmh == 0.0 && smoothedKmh < deadzoneKmh {
                smoothedKmh = 0.0
            }
        }
        return displayedKmh
    }

    public func isOverspeed(limitKmh: Int) -> Bool {
        guard limitKmh > 0 else { return false }
        return displayedKmh > limitKmh
    }

    public func reset() {
        smoothedKmh = 0.0
        hasFix = false
    }
}
