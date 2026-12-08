import Foundation

/// How close a face must get to its calibrated height before a posture nudge
/// is considered. Higher sensitivity reacts to a smaller change.
public enum PostureSensitivity: String, Codable, CaseIterable, Equatable, Sendable {
    case low
    case medium
    case high

    /// Face height relative to the calibrated baseline. A closer face produces
    /// a larger normalized bounding box.
    public var heightRatio: Double {
        switch self {
        case .low: return 1.30
        case .medium: return 1.20
        case .high: return 1.12
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? PostureSensitivity.medium.rawValue
        self = PostureSensitivity(rawValue: raw) ?? .medium
    }
}

public struct PosturePolicyConfig: Equatable {
    /// Face height captured during calibration for the active camera.
    public var baselineHeight: Double?
    public var sensitivity: PostureSensitivity
    /// Consecutive valid bursts above the threshold before a nudge.
    public var burstsRequired: Int
    /// Minimum time between posture nudges.
    public var cooldown: TimeInterval
    /// Maximum posture nudges inside `hourWindow`.
    public var maxNudgesPerHour: Int
    public var hourWindow: TimeInterval

    public init(
        baselineHeight: Double? = nil,
        sensitivity: PostureSensitivity = .medium,
        burstsRequired: Int = 3,
        cooldown: TimeInterval = 10 * 60,
        maxNudgesPerHour: Int = 2,
        hourWindow: TimeInterval = 60 * 60
    ) {
        precondition(burstsRequired > 0)
        precondition(cooldown >= 0)
        precondition(maxNudgesPerHour > 0)
        precondition(hourWindow > 0)
        self.baselineHeight = baselineHeight
        self.sensitivity = sensitivity
        self.burstsRequired = burstsRequired
        self.cooldown = cooldown
        self.maxNudgesPerHour = maxNudgesPerHour
        self.hourWindow = hourWindow
    }

    /// Ratio at which a burst counts as "too close" for the current sensitivity.
    public var thresholdRatio: Double { sensitivity.heightRatio }
}

/// Pure distance policy for posture nudges (PD-01…07).
///
/// v1 uses the median face-box height of a burst relative to a calibrated
/// baseline. It deliberately ignores head turns (the metrics reject extreme
/// yaw/roll) and never fires from a single noisy burst: a short consecutive
/// streak, a cooldown and an hourly cap keep it from nagging.
public final class PosturePolicy {
    public private(set) var config: PosturePolicyConfig

    public private(set) var closeStreak = 0
    public private(set) var nudgeCount = 0
    public private(set) var lastNudgeAt: TimeInterval?

    private var nudgeTimestamps: [TimeInterval] = []

    public init(config: PosturePolicyConfig = PosturePolicyConfig()) {
        self.config = config
    }

    /// Applies a new baseline or sensitivity. Any in-flight streak is discarded
    /// so a calibration change cannot combine with pre-calibration bursts.
    public func configure(baselineHeight: Double?, sensitivity: PostureSensitivity) {
        guard config.baselineHeight != baselineHeight
            || config.sensitivity != sensitivity else { return }
        config.baselineHeight = baselineHeight
        config.sensitivity = sensitivity
        closeStreak = 0
    }

    /// Evaluates one completed burst. `faceHeight` is the median normalized
    /// bounding-box height, or nil when the burst had no usable face frames.
    @discardableResult
    public func evaluate(
        faceHeight: Double?,
        now: TimeInterval,
        suppression: NudgeSuppression = []
    ) -> NudgeDecision {
        guard suppression.isEmpty else {
            closeStreak = 0
            return .suppressed(suppression)
        }

        guard let baseline = config.baselineHeight,
              baseline.isFinite, baseline > 0,
              let faceHeight, faceHeight.isFinite, faceHeight > 0 else {
            closeStreak = 0
            return .noRate
        }

        let ratio = faceHeight / baseline
        guard ratio >= config.thresholdRatio else {
            closeStreak = 0
            return .none
        }

        closeStreak += 1
        guard closeStreak >= config.burstsRequired else { return .none }

        nudgeTimestamps.removeAll { now - $0 >= config.hourWindow }

        if let lastNudgeAt, now - lastNudgeAt < config.cooldown {
            return .cooldown
        }
        guard nudgeTimestamps.count < config.maxNudgesPerHour else {
            return .hourlyLimit
        }

        lastNudgeAt = now
        nudgeTimestamps.append(now)
        nudgeCount += 1
        return .nudge(.posture)
    }

    public func resetStreak() {
        closeStreak = 0
    }

    public func reset() {
        closeStreak = 0
        nudgeCount = 0
        lastNudgeAt = nil
        nudgeTimestamps.removeAll()
    }
}
