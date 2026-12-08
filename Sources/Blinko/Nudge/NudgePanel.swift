import AppKit
import QuartzCore
import BlinkoCore

/// Prominent, non-activating reminder overlay.
///
/// The card is centered on the active screen, large enough to catch the eye
/// from any window, but it never becomes key or main and ignores mouse events
/// so clicks pass through. `NudgePresenter` dismisses it automatically.
final class NudgePanel: NSPanel {
    private let card = NSVisualEffectView()
    private let iconBackground = NSView()
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "Time to blink")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private var showGeneration = 0
    private var currentEyeBreakStyle: EyeBreakStyle = .guided

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 210),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hasShadow = true
        isOpaque = false
        backgroundColor = .clear
        animationBehavior = .none

        card.material = .hudWindow
        card.blendingMode = .behindWindow
        card.state = .active
        card.wantsLayer = true
        card.layer?.cornerRadius = 26
        card.layer?.masksToBounds = true
        card.layer?.borderWidth = 2
        contentView = card

        iconBackground.wantsLayer = true
        iconBackground.layer?.cornerRadius = 46
        iconBackground.translatesAutoresizingMaskIntoConstraints = false

        iconView.image = BlinkoLogo.template(pointSize: 52)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconBackground.addSubview(iconView)

        titleLabel.font = .systemFont(ofSize: 32, weight: .bold)
        titleLabel.textColor = .labelColor

        subtitleLabel.font = .systemFont(ofSize: 16, weight: .medium)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.lineBreakMode = .byWordWrapping
        subtitleLabel.maximumNumberOfLines = 2
        subtitleLabel.preferredMaxLayoutWidth = 350

        let textStack = NSStackView(views: [titleLabel, subtitleLabel])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 6
        textStack.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(iconBackground)
        card.addSubview(textStack)

        NSLayoutConstraint.activate([
            iconBackground.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 30),
            iconBackground.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            iconBackground.widthAnchor.constraint(equalToConstant: 92),
            iconBackground.heightAnchor.constraint(equalToConstant: 92),

            iconView.centerXAnchor.constraint(equalTo: iconBackground.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconBackground.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 52),
            iconView.heightAnchor.constraint(equalToConstant: 52),

            textStack.leadingAnchor.constraint(equalTo: iconBackground.trailingAnchor, constant: 26),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor, constant: -30),
            textStack.centerYAnchor.constraint(equalTo: card.centerYAnchor),
        ])

        apply(accent: .systemOrange)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func update(
        reason: NudgeReason,
        restSeconds: TimeInterval = 20,
        eyeBreakStyle: EyeBreakStyle = .guided
    ) {
        currentEyeBreakStyle = eyeBreakStyle
        stopBreathingPulse()

        switch reason {
        case .noBlink:
            titleLabel.stringValue = "Time to blink"
            subtitleLabel.stringValue = "No blink detected. Blink now and look away for a moment."
            apply(accent: .systemOrange)
        case .lowRate:
            titleLabel.stringValue = "Blink"
            subtitleLabel.stringValue = "You have blinked less than usual."
            apply(accent: .systemBlue)
        case .posture:
            titleLabel.stringValue = "Sit up"
            subtitleLabel.stringValue = "You're leaning in. Sit back and relax your shoulders."
            apply(accent: .systemGreen)
        case .eyeBreak:
            let plan = BreakRoutine().plan(restSeconds: restSeconds)
            if eyeBreakStyle == .guided, plan.count > 1, let first = plan.first {
                apply(step: first)
                apply(accent: .systemTeal)
                startBreathingPulse()
            } else {
                titleLabel.stringValue = "Look away"
                subtitleLabel.stringValue =
                    "20-20-20: focus on something ~20 feet away for \(Self.secondsText(restSeconds))."
                apply(accent: .systemTeal)
            }
        }
    }

    /// Moves a guided eye-break card to the next pre-planned step. The panel
    /// does not own the schedule; `NudgePresenter` calls this.
    func showStep(_ step: BreakStep) {
        guard currentEyeBreakStyle == .guided else { return }
        apply(step: step)
    }

    private func apply(step: BreakStep) {
        switch step.kind {
        case .lookAway:
            titleLabel.stringValue = "Look far away"
            subtitleLabel.stringValue = "Focus on something about 20 feet away."
        case .blinkSlowly:
            titleLabel.stringValue = "Blink slowly"
            subtitleLabel.stringValue = "Close your eyes gently, then open. Repeat a few times."
        case .relax:
            titleLabel.stringValue = "Relax"
            subtitleLabel.stringValue = "Drop your shoulders and unclench your jaw."
        }
    }

    /// A slow scale pulse on the icon disc, driven by Core Animation so it does
    /// not run on the app's main thread. Reduce Motion keeps the card static.
    private func startBreathingPulse() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        guard let layer = iconBackground.layer else { return }

        let pulse = CABasicAnimation(keyPath: "transform.scale")
        pulse.fromValue = 1.0
        pulse.toValue = 1.06
        pulse.duration = 2.5
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(pulse, forKey: "blinko.breath")
    }

    private func stopBreathingPulse() {
        iconBackground.layer?.removeAnimation(forKey: "blinko.breath")
    }

    /// Matches the card's lifetime when the rest duration is not the default.
    private static func secondsText(_ seconds: TimeInterval) -> String {
        let value = seconds == seconds.rounded()
            ? String(Int(seconds))
            : String(format: "%.1f", seconds)
        return value == "1" ? "1 second" : "\(value) seconds"
    }

    /// Centers the card on the screen under the pointer.
    func positionOnActiveScreen() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }

        let size = frame.size
        let origin = NSPoint(
            x: visible.midX - size.width / 2,
            y: visible.midY - size.height / 2
        )
        setFrameOrigin(origin)
    }

    func show() {
        showGeneration += 1
        if !isVisible {
            alphaValue = 0
        }
        orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
        }
    }

    func hide() {
        guard isVisible else { return }

        stopBreathingPulse()
        let generation = showGeneration
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.35
            animator().alphaValue = 0
        } completionHandler: { [weak self] in
            guard let self, self.showGeneration == generation else { return }
            self.orderOut(nil)
        }
    }

    private func apply(accent: NSColor) {
        card.layer?.borderColor = accent.withAlphaComponent(0.5).cgColor
        iconBackground.layer?.backgroundColor = accent.withAlphaComponent(0.18).cgColor
        iconView.contentTintColor = accent
    }
}
