import Testing
@testable import BlinkoCore

@Suite("Calibration")
struct CalibrationCollectorTests {
    @Test("Median of enough samples becomes the baseline")
    func medianBaseline() {
        let collector = CalibrationCollector(minSamples: 3, maxSamples: 10)
        for value in [0.28, 0.30, 0.32] {
            collector.add(openness: value)
        }

        let result = collector.finish()
        #expect(result.isValid)
        #expect(abs((result.baseline ?? 0) - 0.30) < 0.000_001)
        #expect(result.sampleCount == 3)
    }

    @Test("PD-10 calibration also captures the face-height median")
    func faceHeightBaseline() {
        let collector = CalibrationCollector(minSamples: 3, maxSamples: 10)
        for (openness, height, centerY) in [
            (0.30, 0.40, 0.45),
            (0.31, 0.50, 0.46),
            (0.29, 0.60, 0.47),
        ] {
            collector.add(openness: openness, faceHeight: height, faceCenterY: centerY)
        }

        let result = collector.finish()
        #expect(abs((result.faceHeightBaseline ?? 0) - 0.50) < 1e-9)
        #expect(abs((result.faceCenterYBaseline ?? 0) - 0.46) < 1e-9)
        #expect(result.faceSampleCount == 3)
    }

    @Test("Too few valid samples is rejected")
    func tooFewSamples() {
        let collector = CalibrationCollector(minSamples: 15)
        collector.add(openness: 0.30)
        collector.add(openness: 0.31)

        let result = collector.finish()
        #expect(!result.isValid)
        #expect(result.baseline == nil)
        #expect(result.sampleCount == 2)
    }

    @Test("Invalid samples are ignored and the window is bounded")
    func invalidSamples() {
        let collector = CalibrationCollector(minSamples: 1, maxSamples: 3)
        collector.add(openness: .nan)
        collector.add(openness: -1)
        collector.add(openness: 0)
        collector.add(openness: 1.4)
        collector.add(openness: .infinity)
        #expect(collector.sampleCount == 0)

        for value in [0.1, 0.2, 0.3, 0.4] {
            collector.add(openness: value)
        }
        #expect(collector.sampleCount == 3)
        #expect(collector.samples == [0.2, 0.3, 0.4])
    }
}
