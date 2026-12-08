import Foundation

/// How the 20-20-20 card presents the rest.
public enum EyeBreakStyle: String, Codable, CaseIterable, Equatable, Sendable {
    /// Today's single "look away" card.
    case simple
    /// A short guided sequence (look away, blink slowly, relax).
    case guided

    /// Tolerant decode: an unknown or hand-edited value falls back to guided
    /// instead of making the whole settings document unreadable.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? EyeBreakStyle.guided.rawValue
        self = EyeBreakStyle(rawValue: raw) ?? .guided
    }
}

public enum BreakStepKind: String, Codable, Equatable, Sendable {
    case lookAway
    case blinkSlowly
    case relax
}

/// One pre-planned step inside an eye break. Purely descriptive: the presenter
/// schedules the transitions from these offsets and the monitor's rest deadline
/// remains the only thing that ends the card.
public struct BreakStep: Equatable, Sendable {
    public let kind: BreakStepKind
    public let startOffset: TimeInterval
    public let duration: TimeInterval

    public init(kind: BreakStepKind, startOffset: TimeInterval, duration: TimeInterval) {
        self.kind = kind
        self.startOffset = startOffset
        self.duration = duration
    }

    public var endOffset: TimeInterval { startOffset + duration }
}

/// Pure planner for the guided eye-break routine (GB-01…04).
///
/// The rest is split 40/30/30 across three steps. Short rests collapse to two
/// steps, then to today's single step, so no step is shorter than
/// `minStepSeconds` and the durations always sum to the requested rest.
public struct BreakRoutine: Equatable, Sendable {
    /// Below this a guided routine is not worth splitting.
    public static let minGuidedRestSeconds: TimeInterval = 10
    /// No multi-step plan produces a step shorter than this.
    public static let minStepSeconds: TimeInterval = 4

    private static let threeStepKinds: [BreakStepKind] = [.lookAway, .blinkSlowly, .relax]
    private static let threeStepWeights: [Double] = [0.4, 0.3, 0.3]
    private static let twoStepKinds: [BreakStepKind] = [.lookAway, .blinkSlowly]
    private static let twoStepWeights: [Double] = [0.6, 0.4]

    public init() {}

    /// Returns the steps in display order, or a single `lookAway` step when the
    /// rest is too short to divide usefully.
    public func plan(restSeconds: TimeInterval) -> [BreakStep] {
        guard restSeconds.isFinite, restSeconds > 0 else { return [] }

        if restSeconds < Self.minGuidedRestSeconds {
            return [BreakStep(kind: .lookAway, startOffset: 0, duration: restSeconds)]
        }

        // Three 30 % steps need at least 4 / 0.3 seconds. Below that, two
        // 60/40 steps still fit (10 s gives 6 s and 4 s).
        let threeStepMinimum = Self.minStepSeconds / 0.3
        if restSeconds >= threeStepMinimum - 1e-9 {
            return steps(
                kinds: Self.threeStepKinds,
                weights: Self.threeStepWeights,
                restSeconds: restSeconds
            )
        }
        return steps(
            kinds: Self.twoStepKinds,
            weights: Self.twoStepWeights,
            restSeconds: restSeconds
        )
    }

    private func steps(
        kinds: [BreakStepKind],
        weights: [Double],
        restSeconds: TimeInterval
    ) -> [BreakStep] {
        var result: [BreakStep] = []
        result.reserveCapacity(kinds.count)

        let weightTotal = weights.reduce(0, +)
        var offset: TimeInterval = 0

        for index in kinds.indices {
            let isLast = index == kinds.count - 1
            // The last step takes the remainder so floating-point rounding can
            // never make the durations disagree with the requested rest.
            let duration = isLast
                ? max(0, restSeconds - offset)
                : restSeconds * weights[index] / weightTotal
            result.append(BreakStep(
                kind: kinds[index],
                startOffset: offset,
                duration: duration
            ))
            offset += duration
        }

        return result
    }
}
