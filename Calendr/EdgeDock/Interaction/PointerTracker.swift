import AppKit

/// Samples AppKit's global pointer and keeps transparent portions of the dock click-through.
final class PointerTracker {
    typealias Sample = (globalPoint: CGPoint, localTopLeftPoint: CGPoint, isPrimaryMouseDown: Bool)

    struct Layout {
        let rail: EdgeDockRailBounds
        let railPath: CGPath
        let peek: CGRect
        let peekPath: CGPath
        let wake: CGRect
        let approach: CGRect
        let trigger: CGRect
        let overshoot: CGRect
    }

    struct Bubble {
        let frame: CGRect
        let path: CGPath
        let corridor: CGRect
    }

    var screenFrame: ((CGPoint, Bool) -> CGRect?)?
    var onSample: ((Sample) -> Void)?
    var onPeekClick: (() -> Void)?

    private let peekPanel: PeekPanel
    private let railPanel: RailPanel
    private let bubblePanel: BubblePanel
    private let eventMask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged]
    private let idleInterval: TimeInterval = 0.09
    private let nearInterval: TimeInterval = 0.04

    private var isRunning = false
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var pollTimer: Timer?

    init(peekPanel: PeekPanel, railPanel: RailPanel, bubblePanel: BubblePanel) {
        self.peekPanel = peekPanel
        self.railPanel = railPanel
        self.bubblePanel = bubblePanel
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: eventMask) { [weak self] _ in
            self?.sample()
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: eventMask) { [weak self] event in
            guard let self else { return event }
            self.sample()
            if event.type == .leftMouseDown, event.window === self.peekPanel, !self.peekPanel.ignoresMouseEvents {
                self.onPeekClick?()
                return nil
            }
            return event
        }
        schedulePolling(interval: idleInterval)
        sample()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        pollTimer?.invalidate()
        pollTimer = nil
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
        peekPanel.setMousePassthrough(true)
        railPanel.setMousePassthrough(true)
        bubblePanel.setMousePassthrough(true)
    }

    func sample() {
        guard isRunning else { return }
        let point = NSEvent.mouseLocation
        let isPrimaryMouseDown = NSEvent.pressedMouseButtons & 1 != 0
        guard let frame = screenFrame?(point, isPrimaryMouseDown) else { return }
        onSample?((point, ScreenPlacement.convertToTopLeft(point, relativeTo: frame), isPrimaryMouseDown))
    }

    func evaluate(
        _ sample: Sample, layout: Layout, bubble: Bubble?, revealed: Bool, metrics: EdgeDockMetrics
    ) -> EdgeDockState.Input {
        let point = sample.localTopLeftPoint
        let peekPoint = pointInWindow(point, frame: layout.peek)
        let inPeek = peekPanel.handleRectInWindow.contains(peekPoint) && layout.peekPath.contains(peekPoint)
        let inTrigger = (revealed ? layout.overshoot : layout.trigger).contains(point)
        let inRail = revealed && layout.rail.frame.contains(point)
            && layout.railPath.contains(pointInWindow(point, frame: layout.rail.frame))
        let hitsBubble = bubble.map {
            $0.frame.contains(point) && $0.path.contains(pointInWindow(point, frame: $0.frame))
        } ?? false

        updatePassthrough(of: peekPanel, to: revealed || !inPeek || !peekPanel.isVisible)
        updatePassthrough(of: railPanel, to: !inRail || !railPanel.isVisible)
        updatePassthrough(of: bubblePanel, to: !hitsBubble || !bubblePanel.isVisible)
        schedulePolling(interval: revealed || inTrigger || layout.approach.contains(point) ? nearInterval : idleInterval)

        return EdgeDockState.Input(
            dragging: sample.isPrimaryMouseDown,
            inTrigger: inTrigger,
            inPeek: inPeek,
            inWake: layout.wake.contains(point),
            inRail: inRail,
            inBubble: bubble?.frame.contains(point) ?? false,
            inCorridor: bubble?.corridor.contains(point) ?? false,
            cellIndex: inRail ? EdgeDockGeometry.cellAt(
                point: point, railBounds: layout.rail, cellCount: layout.rail.cells.kinds.count, metrics: metrics
            ) : nil
        )
    }

    private func schedulePolling(interval: TimeInterval) {
        guard isRunning, pollTimer?.timeInterval != interval else { return }
        pollTimer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.sample()
        }
        timer.tolerance = interval / 10
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }
}

private func pointInWindow(_ point: CGPoint, frame: CGRect) -> CGPoint {
    CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)
}

private func updatePassthrough(of panel: EdgeDockPanel, to passthrough: Bool) {
    if panel.ignoresMouseEvents != passthrough {
        panel.setMousePassthrough(passthrough)
    }
}
