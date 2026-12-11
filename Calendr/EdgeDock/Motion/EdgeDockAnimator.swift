import AppKit

/// Fades resident panels and parks hidden windows on systems that can flash them during Space changes.
final class EdgeDockAnimator {
    private struct Transition {
        let visible: Bool
        let id = UUID()
    }

    private let needsParking = !ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0)
    )
    private var transitions: [ObjectIdentifier: Transition] = [:]

    func show(_ panel: EdgeDockPanel, at frame: CGRect, animated: Bool = true) {
        if panel.frame != frame {
            panel.setFrame(frame, display: false)
        }
        let key = ObjectIdentifier(panel)
        guard transitions[key]?.visible != true || !panel.isVisible else { return }

        transitions[key] = Transition(visible: true)
        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }
        setAlpha(1, for: panel, duration: animated ? 0.15 : 0)
    }

    func hide(_ panel: EdgeDockPanel) {
        panel.setMousePassthrough(true)
        let key = ObjectIdentifier(panel)
        if transitions[key]?.visible == false, panel.isVisible { return }

        let transition = Transition(visible: false)
        transitions[key] = transition
        setAlpha(0, for: panel, duration: panel.isVisible ? 0.12 : 0) { [weak self, weak panel] in
            guard let self, let panel, self.transitions[key]?.id == transition.id else { return }
            self.parkIfNeeded(panel)
        }
    }

    func reset(_ panel: EdgeDockPanel) {
        transitions.removeValue(forKey: ObjectIdentifier(panel))
        panel.setMousePassthrough(true)
        panel.orderOut(nil)
        setAlpha(0, for: panel, duration: 0)
    }

    private func parkIfNeeded(_ panel: EdgeDockPanel) {
        guard needsParking, let leftmost = NSScreen.screens.map(\.frame.minX).min() else { return }
        panel.setFrameOrigin(CGPoint(x: leftmost - panel.frame.width - 1, y: panel.frame.minY))
    }

    private func setAlpha(
        _ alpha: CGFloat, for panel: EdgeDockPanel, duration: TimeInterval, completion: (() -> Void)? = nil
    ) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : duration
            panel.animator().alphaValue = alpha
        }, completionHandler: completion)
    }
}
