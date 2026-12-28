import Foundation

/// Dual-channel VU readout used by tests and as a display fallback.
public struct VuMeterReading: Equatable, Sendable {
    public var leftRms: Float
    public var rightRms: Float
    public var leftPeak: Float
    public var rightPeak: Float

    public init(leftRms: Float = 0, rightRms: Float = 0, leftPeak: Float = 0, rightPeak: Float = 0) {
        self.leftRms = leftRms
        self.rightRms = rightRms
        self.leftPeak = leftPeak
        self.rightPeak = rightPeak
    }

    public init(levels: [Float]) {
        leftRms = levels.indices.contains(0) ? levels[0] : 0
        rightRms = levels.indices.contains(1) ? levels[1] : leftRms
        leftPeak = levels.indices.contains(2) ? levels[2] : leftRms
        rightPeak = levels.indices.contains(3) ? levels[3] : rightRms
    }
}

/// RMS of a mono buffer.
public func vuRMS(_ samples: [Float]) -> Float {
    guard !samples.isEmpty else { return 0 }
    let sum = samples.reduce(Float(0)) { $0 + $1 * $1 }
    return (sum / Float(samples.count)).squareRoot()
}

/// One-pole ballistic follower. Attack and release are time constants in seconds.
public func vuFollow(current: Float, target: Float, dt: Float, attack: Float, release: Float) -> Float {
    let tau = max(target > current ? attack : release, 1.0e-6)
    let coeff = 1 - exp(-max(dt, 0) / tau)
    return current + (target - current) * min(max(coeff, 0), 1)
}

/// Apply VU ballistics to a pair of instantaneous RMS values.
public func vuBallistics(
    previous: VuMeterReading,
    leftRms: Float,
    rightRms: Float,
    leftPeak: Float,
    rightPeak: Float,
    dt: Float = 1.0 / 30.0
) -> VuMeterReading {
    VuMeterReading(
        leftRms: vuFollow(current: previous.leftRms, target: leftRms, dt: dt, attack: 0.010, release: 0.300),
        rightRms: vuFollow(current: previous.rightRms, target: rightRms, dt: dt, attack: 0.010, release: 0.300),
        leftPeak: leftPeak > previous.leftPeak
            ? leftPeak
            : vuFollow(current: previous.leftPeak, target: leftPeak, dt: dt, attack: 0.001, release: 0.450),
        rightPeak: rightPeak > previous.rightPeak
            ? rightPeak
            : vuFollow(current: previous.rightPeak, target: rightPeak, dt: dt, attack: 0.001, release: 0.450)
    )
}
