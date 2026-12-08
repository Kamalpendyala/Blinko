import Foundation

/// Accumulates one sampling burst from per-frame samples.
///
/// Valid-face seconds are measured from consecutive valid timestamps. Gaps are
/// capped at `maxGap` so a stalled camera or a dropped-face stretch cannot
/// inflate the denominator. Invalid frames break continuity and are never
/// counted as valid time.
public final class BurstAccumulator {
    public let maxGap: TimeInterval
    /// A 30 s burst at 15 fps produces at most 450 valid samples, so this cap is
    /// only a guard against pathological input.
    public static let maxFaceSamples = 1024

    public private(set) var startedAt: TimeInterval?
    public private(set) var lastValidAt: TimeInterval?
    public private(set) var validSeconds: Double = 0
    public private(set) var blinkCount: Int = 0

    private var faceHeights: [Double] = []
    private var faceCenterYs: [Double] = []

    public init(maxGap: TimeInterval = 0.1) {
        precondition(maxGap > 0, "maxGap must be positive")
        self.maxGap = maxGap
        faceHeights.reserveCapacity(256)
        faceCenterYs.reserveCapacity(256)
    }

    public func begin(at timestamp: TimeInterval) {
        startedAt = timestamp
        lastValidAt = nil
        validSeconds = 0
        blinkCount = 0
        faceHeights.removeAll(keepingCapacity: true)
        faceCenterYs.removeAll(keepingCapacity: true)
    }

    public func record(_ sample: EyeSample) {
        guard sample.valid, sample.openness != nil else {
            lastValidAt = nil
            return
        }

        guard startedAt != nil else {
            begin(at: sample.timestamp)
            lastValidAt = sample.timestamp
            appendFaceMetrics(from: sample)
            return
        }

        appendFaceMetrics(from: sample)
        if let last = lastValidAt {
            validSeconds += min(max(0, sample.timestamp - last), maxGap)
        }
        lastValidAt = sample.timestamp
    }

    private func appendFaceMetrics(from sample: EyeSample) {
        if let height = sample.faceHeight, height.isFinite, height > 0 {
            faceHeights.append(height)
            if faceHeights.count > Self.maxFaceSamples {
                faceHeights.removeFirst(faceHeights.count - Self.maxFaceSamples)
            }
        }
        if let centerY = sample.faceCenterY, centerY.isFinite {
            faceCenterYs.append(centerY)
            if faceCenterYs.count > Self.maxFaceSamples {
                faceCenterYs.removeFirst(faceCenterYs.count - Self.maxFaceSamples)
            }
        }
    }

    public func recordBlink() {
        blinkCount += 1
    }

    /// Ends the burst and resets the accumulator for the next one.
    public func finish(at timestamp: TimeInterval) -> BurstSummary? {
        guard let startedAt else { return nil }
        let summary = BurstSummary(
            startedAt: startedAt,
            endedAt: timestamp,
            validSeconds: validSeconds,
            blinkCount: blinkCount,
            faceHeightMedian: Self.median(faceHeights),
            faceCenterYMedian: Self.median(faceCenterYs)
        )
        reset()
        return summary
    }

    public func reset() {
        startedAt = nil
        lastValidAt = nil
        validSeconds = 0
        blinkCount = 0
        faceHeights.removeAll(keepingCapacity: true)
        faceCenterYs.removeAll(keepingCapacity: true)
    }

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[middle - 1] + sorted[middle]) / 2
        }
        return sorted[middle]
    }
}
