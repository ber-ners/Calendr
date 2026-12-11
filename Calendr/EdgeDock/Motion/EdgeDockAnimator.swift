import AppKit

/// Drives all dock motion from one common-mode timer, scheduled only while a transition is active.
final class EdgeDockAnimator {
    private enum Channel: Hashable {
        case fade, geometry
    }

    private struct Key: Hashable {
        let panel: ObjectIdentifier
        let channel: Channel

        init(_ panel: EdgeDockPanel, _ channel: Channel) {
            self.panel = ObjectIdentifier(panel)
            self.channel = channel
        }
    }

    private struct Animation {
        let id = UUID()
        let startedAt: TimeInterval
        let update: (TimeInterval, Bool) -> Bool
    }

    private struct BubbleMotion {
        let spring: EdgeDockSpring
        let startedAt: TimeInterval
    }

    private let needsParking = !ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0)
    )
    private var visiblePanels: Set<ObjectIdentifier> = []
    private var animations: [Key: Animation] = [:]
    private var timer: Timer?
    private var bubbleTarget: EdgeDockSpring.Frame?
    private var bubbleMotion: BubbleMotion?
    private var peekProgress: CGFloat = 0
    private var peekTarget: CGFloat = 0
    private var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    deinit { timer?.invalidate() }

    func setReduceMotion(_ enabled: Bool) {
        reduceMotion = enabled
        if enabled { step() }
    }

    func show(_ panel: EdgeDockPanel, at frame: CGRect, animated: Bool = true) {
        if panel.frame != frame {
            panel.setFrame(frame, display: false)
        }
        let entering = visiblePanels.insert(ObjectIdentifier(panel)).inserted
        let wasVisible = panel.isVisible
        if !wasVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }
        if entering || !wasVisible || !animated {
            fade(panel, to: 1, duration: animated ? 0.15 : 0)
        }
    }

    func hide(_ panel: EdgeDockPanel) {
        cancelGeometry(panel)
        panel.setMousePassthrough(true)
        guard visiblePanels.remove(ObjectIdentifier(panel)) != nil else { return }
        fade(panel, to: 0, duration: panel.isVisible ? 0.12 : 0)
    }

    func reset(_ panel: EdgeDockPanel) {
        cancelGeometry(panel)
        animations.removeValue(forKey: Key(panel, .fade))
        visiblePanels.remove(ObjectIdentifier(panel))
        panel.setMousePassthrough(true)
        panel.alphaValue = 0
        panel.orderOut(nil)
        stopTimerIfIdle()
    }

    func animateBubble(
        _ panel: BubblePanel, to target: EdgeDockSpring.Frame,
        render: @escaping (EdgeDockSpring.Sample) -> Void
    ) {
        guard target != bubbleTarget else { return }
        let previous = bubbleTarget
        bubbleTarget = target
        guard let previous, !reduceMotion else {
            bubbleMotion = nil
            render(.init(frame: target, velocity: .init(), settled: true))
            return
        }

        let now = ProcessInfo.processInfo.systemUptime
        let sample = bubbleMotion.map { $0.spring.sample(elapsed: now - $0.startedAt) }
        let spring = EdgeDockSpring(from: sample?.frame ?? previous, target: target, initialVelocity: sample?.velocity ?? .init())
        bubbleMotion = BubbleMotion(spring: spring, startedAt: now)
        start(Key(panel, .geometry), at: now) { [weak self] elapsed, reduceMotion in
            let sample = spring.sample(elapsed: elapsed, reduceMotion: reduceMotion)
            if sample.settled { self?.bubbleMotion = nil }
            render(sample)
            return sample.settled
        }
    }

    func invalidateBubbleGeometry(_ panel: BubblePanel) {
        cancelGeometry(panel)
    }

    func animatePeek(_ panel: PeekPanel, near: Bool, render: @escaping (CGFloat) -> Void) {
        let target: CGFloat = near ? 1 : 0
        guard target != peekTarget else { return }
        let from = peekProgress
        peekTarget = target
        start(Key(panel, .geometry)) { [weak self] elapsed, reduceMotion in
            let progress = easedProgress(elapsed, duration: 0.16, reduceMotion: reduceMotion)
            let value = from + (target - from) * progress
            self?.peekProgress = value
            render(value)
            return progress == 1
        }
    }

    func unfurl(_ panel: RailPanel, at frame: CGRect, render: @escaping (CGFloat) -> Void) {
        start(Key(panel, .geometry)) { elapsed, reduceMotion in
            let progress = easedProgress(elapsed, duration: 0.6, reduceMotion: reduceMotion)
            render(progress)
            return progress == 1
        }
        show(panel, at: frame, animated: false)
    }

    func finishUnfurl(_ panel: RailPanel) {
        if let animation = animations.removeValue(forKey: Key(panel, .geometry)) {
            _ = animation.update(0, true)
        }
        stopTimerIfIdle()
    }

    private func cancelGeometry(_ panel: EdgeDockPanel) {
        animations.removeValue(forKey: Key(panel, .geometry))
        if panel is BubblePanel {
            bubbleTarget = nil
            bubbleMotion = nil
        }
        if panel is PeekPanel {
            peekProgress = 0
            peekTarget = 0
        }
        stopTimerIfIdle()
    }

    private func fade(_ panel: EdgeDockPanel, to alpha: CGFloat, duration: TimeInterval) {
        let from = panel.alphaValue
        start(Key(panel, .fade)) { [weak self, weak panel] elapsed, reduceMotion in
            guard let self, let panel else { return true }
            let progress = easedProgress(elapsed, duration: duration, reduceMotion: reduceMotion)
            panel.alphaValue = from + (alpha - from) * progress
            if progress == 1, alpha == 0 {
                self.parkOrOrderOut(panel)
            }
            return progress == 1
        }
    }

    private func start(
        _ key: Key, at now: TimeInterval = ProcessInfo.processInfo.systemUptime,
        update: @escaping (TimeInterval, Bool) -> Bool
    ) {
        animations.removeValue(forKey: key)
        if update(0, reduceMotion) {
            stopTimerIfIdle()
            return
        }
        animations[key] = Animation(startedAt: now, update: update)
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            self?.step()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func step() {
        let now = ProcessInfo.processInfo.systemUptime
        for (key, animation) in animations {
            if animation.update(now - animation.startedAt, reduceMotion), animations[key]?.id == animation.id {
                animations.removeValue(forKey: key)
            }
        }
        stopTimerIfIdle()
    }

    private func stopTimerIfIdle() {
        guard animations.isEmpty else { return }
        timer?.invalidate()
        timer = nil
    }

    private func parkOrOrderOut(_ panel: EdgeDockPanel) {
        if needsParking, let leftmost = NSScreen.screens.map(\.frame.minX).min() {
            panel.setFrameOrigin(CGPoint(x: leftmost - panel.frame.width - 1, y: panel.frame.minY))
        } else {
            panel.orderOut(nil)
        }
    }
}

private func easedProgress(_ elapsed: TimeInterval, duration: TimeInterval, reduceMotion: Bool) -> CGFloat {
    guard !reduceMotion, elapsed < duration else { return 1 }
    let remaining = 1 - max(0, elapsed) / duration
    return CGFloat(1 - remaining * remaining * remaining)
}
