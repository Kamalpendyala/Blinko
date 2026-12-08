import Testing
import Foundation
@testable import BlinkoCore

@Suite("Guided break routine")
struct BreakRoutineTests {
    private let routine = BreakRoutine()
    private let tolerance = 1e-9

    @Test("GB-01 a 20 s guided rest splits into three steps")
    func twentySeconds() {
        let steps = routine.plan(restSeconds: 20)

        #expect(steps.count == 3)
        #expect(steps.map(\.kind) == [.lookAway, .blinkSlowly, .relax])
        #expect(abs(steps[0].startOffset) < tolerance)
        #expect(abs(steps[1].startOffset - 8) < tolerance)
        #expect(abs(steps[2].startOffset - 14) < tolerance)
        #expect(abs(steps.reduce(0.0) { $0 + $1.duration } - 20) < tolerance)
    }

    @Test("GB-02 a rest under 10 s collapses to today's single step")
    func shortRestCollapses() {
        for rest in [0.5, 5, 9.9] {
            let steps = routine.plan(restSeconds: rest)
            #expect(steps.count == 1)
            #expect(steps[0].kind == .lookAway)
            #expect(abs(steps[0].startOffset) < tolerance)
            #expect(abs(steps[0].duration - rest) < tolerance)
        }
    }

    @Test("GB-03 the 10 to 13.3 s range uses two steps of at least 4 s")
    func twoStepRange() {
        for rest in [10.0, 11.0, 13.0, 13.3] {
            let steps = routine.plan(restSeconds: rest)
            #expect(steps.count == 2)
            #expect(steps.map(\.kind) == [.lookAway, .blinkSlowly])
            #expect(steps.allSatisfy { $0.duration >= BreakRoutine.minStepSeconds })
            #expect(abs(steps.reduce(0.0) { $0 + $1.duration } - rest) < tolerance)
        }
    }

    @Test("GB-04 plans stay positive and sum to the rest across 5 to 120 s")
    func scalesAcrossSettingsRange() {
        for rest in stride(from: 5.0, through: 120.0, by: 0.5) {
            let steps = routine.plan(restSeconds: rest)
            #expect(!steps.isEmpty)
            #expect(abs(steps.reduce(0.0) { $0 + $1.duration } - rest) < 1e-8)
            #expect(steps.allSatisfy { $0.duration > 0 })
            #expect(steps.allSatisfy { $0.startOffset >= 0 })
            if steps.count > 1 {
                #expect(steps.allSatisfy { $0.duration >= BreakRoutine.minStepSeconds })
            }
            for (index, step) in steps.enumerated() {
                let expectedOffset = steps.prefix(index).reduce(0.0) { $0 + $1.duration }
                #expect(abs(step.startOffset - expectedOffset) < 1e-8)
            }
        }
    }

    @Test("GB-05 non-finite and non-positive rests produce no steps")
    func invalidRest() {
        #expect(routine.plan(restSeconds: 0).isEmpty)
        #expect(routine.plan(restSeconds: -5).isEmpty)
        #expect(routine.plan(restSeconds: .infinity).isEmpty)
        #expect(routine.plan(restSeconds: .nan).isEmpty)
    }
}
