import Testing
import Foundation
@testable import BlinkoCore

@Suite("Posture policy")
struct PosturePolicyTests {
    private func policy(
        sensitivity: PostureSensitivity = .medium,
        baseline: Double? = 0.4,
        cooldown: TimeInterval = 10 * 60,
        maxPerHour: Int = 2
    ) -> PosturePolicy {
        PosturePolicy(config: PosturePolicyConfig(
            baselineHeight: baseline,
            sensitivity: sensitivity,
            cooldown: cooldown,
            maxNudgesPerHour: maxPerHour
        ))
    }

    @Test("PD-01 three consecutive close bursts are required")
    func pd01StreakRequired() {
        let policy = policy()

        #expect(policy.evaluate(faceHeight: 0.49, now: 0) == .none)
        #expect(policy.evaluate(faceHeight: 0.49, now: 60) == .none)
        #expect(policy.closeStreak == 2)
        #expect(policy.evaluate(faceHeight: 0.49, now: 120) == .nudge(.posture))
        #expect(policy.nudgeCount == 1)
    }

    @Test("PD-02 a good burst resets the close streak")
    func pd02Recovery() {
        let policy = policy()

        #expect(policy.evaluate(faceHeight: 0.49, now: 0) == .none)
        #expect(policy.evaluate(faceHeight: 0.49, now: 60) == .none)
        #expect(policy.evaluate(faceHeight: 0.40, now: 120) == .none)
        #expect(policy.closeStreak == 0)

        #expect(policy.evaluate(faceHeight: 0.49, now: 180) == .none)
        #expect(policy.evaluate(faceHeight: 0.49, now: 240) == .none)
        #expect(policy.nudgeCount == 0)
        #expect(policy.evaluate(faceHeight: 0.49, now: 300) == .nudge(.posture))
    }

    @Test("PD-03 suppression never nudges and clears the streak")
    func pd03Suppression() {
        let policy = policy()
        policy.evaluate(faceHeight: 0.49, now: 0)
        policy.evaluate(faceHeight: 0.49, now: 60)

        #expect(
            policy.evaluate(faceHeight: 0.49, now: 120, suppression: [.paused, .quietHours])
                == .suppressed([.paused, .quietHours])
        )
        #expect(policy.nudgeCount == 0)
        #expect(policy.closeStreak == 0)
    }

    @Test("PD-04 the cooldown blocks a second card")
    func pd04Cooldown() {
        let policy = policy()

        policy.evaluate(faceHeight: 0.49, now: 0)
        policy.evaluate(faceHeight: 0.49, now: 60)
        #expect(policy.evaluate(faceHeight: 0.49, now: 120) == .nudge(.posture))

        #expect(policy.evaluate(faceHeight: 0.49, now: 180) == .cooldown)
        #expect(policy.evaluate(faceHeight: 0.49, now: 719) == .cooldown)
        #expect(policy.nudgeCount == 1)

        // Exactly ten minutes after the first card the cooldown is over.
        #expect(policy.evaluate(faceHeight: 0.49, now: 720) == .nudge(.posture))
        #expect(policy.nudgeCount == 2)
    }

    @Test("PD-05 the hourly cap blocks a third card")
    func pd05HourlyLimit() {
        let policy = policy(cooldown: 0, maxPerHour: 2)

        for now in [0.0, 60, 120, 180, 240, 300] {
            policy.evaluate(faceHeight: 0.49, now: now)
        }
        #expect(policy.nudgeCount == 2)
        #expect(policy.evaluate(faceHeight: 0.49, now: 360) == .hourlyLimit)
    }

    @Test("PD-06 sensitivity changes the threshold")
    func pd06Sensitivity() {
        let low = policy(sensitivity: .low)
        let medium = policy(sensitivity: .medium)
        let high = policy(sensitivity: .high)

        // 1.15x baseline: only high is triggered.
        for policy in [low, medium, high] {
            policy.evaluate(faceHeight: 0.46, now: 0)
            policy.evaluate(faceHeight: 0.46, now: 60)
        }
        #expect(low.evaluate(faceHeight: 0.46, now: 120) == .none)
        #expect(medium.evaluate(faceHeight: 0.46, now: 120) == .none)
        #expect(high.evaluate(faceHeight: 0.46, now: 120) == .nudge(.posture))

        // 1.35x baseline triggers even low sensitivity.
        let lowFar = policy(sensitivity: .low)
        for now in [0.0, 60, 120] {
            #expect(lowFar.evaluate(faceHeight: 0.54, now: now) == (now == 120 ? .nudge(.posture) : .none))
        }
    }

    @Test("PD-07 missing baseline or face data yields no signal and resets")
    func pd07NoSignal() {
        let noBaseline = policy(baseline: nil)
        #expect(noBaseline.evaluate(faceHeight: 0.49, now: 0) == .noRate)
        #expect(noBaseline.closeStreak == 0)

        let policy = policy()
        policy.evaluate(faceHeight: 0.49, now: 0)
        policy.evaluate(faceHeight: 0.49, now: 60)
        #expect(policy.evaluate(faceHeight: nil, now: 120) == .noRate)
        #expect(policy.closeStreak == 0)
    }

    @Test("PD-08 configuring a new baseline discards the in-flight streak")
    func pd08ConfigureResets() {
        let policy = policy()
        policy.evaluate(faceHeight: 0.49, now: 0)
        policy.evaluate(faceHeight: 0.49, now: 60)
        #expect(policy.closeStreak == 2)

        policy.configure(baselineHeight: 0.42, sensitivity: .medium)
        #expect(policy.closeStreak == 0)
        #expect(policy.evaluate(faceHeight: 0.49, now: 120) == .none)
    }
}
