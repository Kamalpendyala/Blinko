import AppKit
import BlinkoCore

/// Shows and auto-dismisses the nudge overlay. Re-presenting an already visible
/// nudge restarts the dismissal timer instead of stacking panels.
final class NudgePresenter {
    /// Used when auto-dismiss is off ("Never") for a card that a blink cannot
    /// clear, so the card cannot stay up indefinitely.
    private static let blinkImmuneFallbackSeconds: Double = 10

    private var panel: NudgePanel?
    private var dismissWorkItem: DispatchWorkItem?
    private var stepWorkItems: [DispatchWorkItem] = []
    private var autoDismissSeconds: Double = 2.5
    private(set) var isVisible = false
    private(set) var currentReason: NudgeReason?

    func present(
        reason: NudgeReason,
        soundEnabled: Bool = false,
        autoDismissSeconds: Double = 2.5,
        eyeBreakStyle: EyeBreakStyle = .guided
    ) {
        assert(Thread.isMainThread)

        // A new card supersedes any auto-dismiss or step transitions still
        // pending for the previous one. Without this, a blink card's timer
        // could hide a break card that replaced it mid-countdown.
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        cancelStepWorkItems()

        let panel = panel ?? NudgePanel()
        self.panel = panel
        self.autoDismissSeconds = autoDismissSeconds
        self.currentReason = reason
        panel.update(
            reason: reason,
            restSeconds: autoDismissSeconds,
            eyeBreakStyle: eyeBreakStyle
        )
        panel.positionOnActiveScreen()
        panel.show()
        isVisible = true

        if soundEnabled, let sound = NSSound(named: "Pop") {
            sound.play()
        }

        if reason == .eyeBreak, eyeBreakStyle == .guided {
            scheduleSteps(for: panel, restSeconds: autoDismissSeconds)
        }

        // Eye breaks are ended by the monitor's rest deadline (which reports
        // through BlinkMonitor.onEyeBreakCardEnded). Adding a second end timer
        // here would duplicate the countdown and could diverge if the rest
        // duration changes mid-break.
        guard !reason.usesMonitorDeadline else { return }
        scheduleAutoDismiss()
    }

    /// Pre-schedules at most two one-shot step changes. The monitor's rest
    /// deadline is still the only thing that ends the card.
    private func scheduleSteps(for panel: NudgePanel, restSeconds: TimeInterval) {
        let plan = BreakRoutine().plan(restSeconds: restSeconds)
        guard plan.count > 1 else { return }

        for step in plan.dropFirst() {
            let item = DispatchWorkItem { [weak self, weak panel] in
                guard let self, let panel,
                      self.isVisible, self.currentReason == .eyeBreak else { return }
                panel.showStep(step)
            }
            stepWorkItems.append(item)
            DispatchQueue.main.asyncAfter(deadline: .now() + step.startOffset, execute: item)
        }
    }

    private func cancelStepWorkItems() {
        for item in stepWorkItems {
            item.cancel()
        }
        stepWorkItems.removeAll()
    }

    /// Applies a new duration. If a card is visible, its pending dismissal is
    /// restarted with the new value; zero means "wait for a blink". An eye-break
    /// card keeps its own rest duration and is never shortened by this.
    func setAutoDismissSeconds(_ seconds: Double) {
        assert(Thread.isMainThread)
        autoDismissSeconds = seconds
        guard isVisible, currentReason?.usesMonitorDeadline != true else { return }
        scheduleAutoDismiss()
    }

    /// A blink dismisses a blink reminder but not a 20-20-20 break: only the
    /// rest timer (or the user) ends a break.
    func dismissOnBlink() {
        assert(Thread.isMainThread)
        guard currentReason?.dismissesOnBlink == true else { return }
        dismiss()
    }

    func dismiss() {
        assert(Thread.isMainThread)
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        cancelStepWorkItems()
        isVisible = false
        currentReason = nil
        panel?.hide()
    }

    private func scheduleAutoDismiss() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil

        // Zero (the "Never" menu option) leaves a blink reminder up until the
        // user blinks. A posture card ignores blinks, so give it a finite
        // fallback instead of leaving it up forever.
        var seconds = autoDismissSeconds
        if seconds <= 0 {
            guard currentReason?.dismissesOnBlink == false else { return }
            seconds = Self.blinkImmuneFallbackSeconds
        }

        let workItem = DispatchWorkItem { [weak self] in
            self?.dismiss()
        }
        dismissWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: workItem)
    }
}
