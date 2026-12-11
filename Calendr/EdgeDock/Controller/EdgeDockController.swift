import AppKit

/// Runs the Phase 1 mock dock alongside Calendr's menu bar UI.
final class EdgeDockController: NSObject {
    private let side: EdgeDockSide = .right
    private let metrics = EdgeDockMetrics()
    private let modules = EdgeDockMockModule.phase1MockModules
    private let peekPanel = PeekPanel()
    private let railPanel = RailPanel()
    private let bubblePanel = BubblePanel(allowsKeyFocus: false)
    private let bubbleView = MockBubbleView()
    private let focusManager = FocusManager()
    private let animator = EdgeDockAnimator()
    private lazy var pointerTracker = PointerTracker(peekPanel: peekPanel, railPanel: railPanel, bubblePanel: bubblePanel)

    private var state = EdgeDockState()
    private var isRunning = false
    private var screens: [NSScreen] = []
    private var activeScreen: NSScreen?
    private var layout: PointerTracker.Layout?
    private var bubble: PointerTracker.Bubble?
    private var dismissedCell: Int?

    override init() {
        super.init()

        railPanel.railView.modules = modules
        railPanel.railView.shoulderPadding = metrics.shoulder + metrics.padding
        railPanel.railView.cellGap = metrics.cellGap
        bubblePanel.becomesKeyOnlyIfNeeded = true

        let container = bubblePanel.contentContainerView
        container.addSubview(bubbleView)
        bubbleView.forAutoLayout()
        NSLayoutConstraint.activate([
            bubbleView.topAnchor.constraint(equalTo: container.topAnchor),
            bubbleView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            bubbleView.leftAnchor.constraint(equalTo: container.leftAnchor, constant: side == .left ? metrics.bubbleTail : 0),
            bubbleView.widthAnchor.constraint(equalToConstant: metrics.bubbleWidth)
        ])

        for panel in [peekPanel, railPanel, bubblePanel] as [EdgeDockPanel] {
            panel.acceptsMouseMovedEvents = true
            panel.setMousePassthrough(true)
        }

        pointerTracker.screenFrame = { [weak self] point, isPrimaryMouseDown in
            self?.screenFrame(for: point, isPrimaryMouseDown: isPrimaryMouseDown)
        }
        pointerTracker.onSample = { [weak self] sample in self?.pointerDidMove(sample) }
        pointerTracker.onPeekClick = { [weak self] in self?.revealFromPeek() }
        railPanel.railView.onHoverModule = { [weak self] index in
            guard let self, index != self.railPanel.railView.hoveredIndex else { return }
            self.pointerTracker.sample()
        }
        railPanel.railView.onSelectModule = { [weak self] index in self?.selectCell(index) }
        bubbleView.onFocusRequest = { [weak self] responder in
            guard let self, self.bubble != nil else { return }
            self.focusManager.requestBubbleFocus(panel: self.bubblePanel, responder: responder)
        }
        bubbleView.onSubmit = { [weak self] _ in self?.refreshBubble() }
        bubbleView.onEscape = { [weak self] in self?.dismissBubble() }
        bubblePanel.onEscapePressed = { [weak self] in self?.dismissBubble() }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensDidChange),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(bubbleDidResignKey), name: NSWindow.didResignKeyNotification, object: bubblePanel
        )
        screensDidChange()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        NotificationCenter.default.removeObserver(self)
        pointerTracker.stop()
        resetDock(restorePreviousApp: false)
        screens = []
    }

    @objc private func screensDidChange() {
        screens = NSScreen.screens
        resetDock(restorePreviousApp: true)
        guard !screens.isEmpty else {
            pointerTracker.stop()
            return
        }
        pointerTracker.start()
        pointerTracker.sample()
    }

    @objc private func bubbleDidResignKey() {
        focusManager.bubbleDidResignKey(panel: bubblePanel)
    }

    private func resetDock(restorePreviousApp: Bool) {
        bubble = nil
        railPanel.railView.selectedIndex = nil
        focusManager.resignBubbleFocus(panel: bubblePanel, restorePreviousApp: restorePreviousApp)
        animator.reset(peekPanel)
        animator.reset(railPanel)
        animator.reset(bubblePanel)
        state = EdgeDockState()
        setHoveredCell(nil)
        dismissedCell = nil
        activeScreen = nil
        layout = nil
    }

    private func screenFrame(for point: CGPoint, isPrimaryMouseDown: Bool) -> CGRect? {
        if let activeScreen, state.snapshot.revealed || isPrimaryMouseDown || contains(point, on: activeScreen) {
            return activeScreen.frame
        }
        if let screen = screens.first(where: { contains(point, on: $0) }) ?? activeScreen ?? screens.first,
           screen !== activeScreen {
            state = EdgeDockState()
            placeDock(on: screen)
        }
        return activeScreen?.frame
    }

    private func placeDock(on screen: NSScreen) {
        activeScreen = screen
        let display = screen.edgeDockGeometry
        let workArea = display.localWorkArea
        let cellKinds = Array(repeating: EdgeDockCellKind.module, count: modules.count)
        let rail = EdgeDockGeometry.railBounds(workArea: workArea, side: side, cellKinds: cellKinds, metrics: metrics)
        let peek = EdgeDockGeometry.peekBounds(workArea: workArea, side: side, railBounds: rail, metrics: metrics)
        let zones = EdgeDockGeometry.handleZones(side: side, peekBounds: peek, metrics: metrics)
        let trigger = EdgeDockGeometry.triggerBounds(
            workArea: workArea, displayBounds: display.localBounds, side: side, railBounds: rail, metrics: metrics
        )

        let railPath = EdgeDockShapes.railPath(
            width: rail.frame.width, height: rail.frame.height, side: side,
            shoulder: metrics.shoulder, radius: metrics.railRadius
        )
        railPanel.railView.isCompact = rail.cells.compact
        railPanel.applyShape(
            path: railPath,
            strokePath: EdgeDockShapes.railPath(
                width: rail.frame.width, height: rail.frame.height, side: side,
                shoulder: metrics.shoulder, radius: metrics.railRadius, open: true
            ),
            size: rail.frame.size, scale: screen.backingScaleFactor
        )

        let handle = EdgeDockGeometry.handleBounds(side: side, peekBounds: peek, metrics: metrics)
        let peekPath = EdgeDockShapes.peekPath(
            width: peek.width, height: peek.height, side: side,
            handleWidth: handle.width, handleLength: handle.height
        )
        peekPanel.updateHandleShape(
            path: peekPath,
            strokePath: EdgeDockShapes.peekPath(
                width: peek.width, height: peek.height, side: side, open: true,
                handleWidth: handle.width, handleLength: handle.height
            ),
            handleRectInWindow: handle.offsetBy(dx: -peek.minX, dy: -peek.minY),
            size: peek.size, scale: screen.backingScaleFactor
        )

        layout = PointerTracker.Layout(
            rail: rail, railPath: railPath, peek: peek, peekPath: peekPath, wake: zones.wake, approach: zones.approach,
            trigger: trigger, overshoot: EdgeDockGeometry.overshootBounds(side: side, triggerBounds: trigger, metrics: metrics)
        )
        animator.show(peekPanel, at: ScreenPlacement.convertFromTopLeft(peek, relativeTo: screen.frame), animated: false)
    }

    private func pointerDidMove(_ sample: PointerTracker.Sample) {
        guard let layout else { return }
        var input = pointerTracker.evaluate(sample, layout: layout, bubble: bubble, revealed: state.snapshot.revealed, metrics: metrics)
        setHoveredCell(input.cellIndex)
        if dismissedCell == input.cellIndex {
            input.cellIndex = nil
        } else {
            dismissedCell = nil
        }

        if bubblePanel.isKeyWindow {
            // Typing keeps the selected bubble open even if the pointer leaves or crosses another cell.
            input.inBubble = true
            input.cellIndex = nil
        }

        let now = ProcessInfo.processInfo.systemUptime
        if input.dragging, !state.snapshot.revealed, state.snapshot.dwellSince != nil {
            // Time spent over a hotspot during an external drag must not count as dwell.
            _ = state.tick(input: .init(), now: now)
        }
        let effects = state.tick(input: input, now: now)
        guard !effects.isEmpty else { return }
        apply(effects)
        let updated = pointerTracker.evaluate(sample, layout: layout, bubble: bubble, revealed: state.snapshot.revealed, metrics: metrics)
        setHoveredCell(updated.cellIndex)
    }

    private func apply(_ effects: [EdgeDockState.Effect]) {
        guard let screen = activeScreen, let layout else { return }
        for effect in effects {
            switch effect {
            case .reveal:
                animator.hide(peekPanel)
                animator.show(railPanel, at: ScreenPlacement.convertFromTopLeft(layout.rail.frame, relativeTo: screen.frame))
            case .retract:
                animator.hide(railPanel)
                animator.show(peekPanel, at: ScreenPlacement.convertFromTopLeft(layout.peek, relativeTo: screen.frame))
            case .bubble(let index):
                if let index { showBubble(for: index) } else { closeBubble(restorePreviousApp: true) }
            }
        }
    }

    private func revealFromPeek() {
        let effects = state.reveal()
        apply(effects)
        pointerTracker.sample()
    }

    private func setHoveredCell(_ index: Int?) {
        if index != railPanel.railView.hoveredIndex {
            railPanel.railView.hoveredIndex = index
        }
    }

    private func selectCell(_ index: Int) {
        guard state.snapshot.revealed, modules.indices.contains(index) else { return }
        dismissedCell = nil
        state.focusCell(index)
        showBubble(for: index)
        pointerTracker.sample()
    }

    private func showBubble(for index: Int) {
        let module = modules[index]
        if module != bubbleView.module {
            focusManager.resignBubbleFocus(panel: bubblePanel, restorePreviousApp: true)
            bubbleView.configure(with: module)
        }
        railPanel.railView.selectedIndex = index
        refreshBubble()
    }

    private func refreshBubble() {
        guard let screen = activeScreen, let layout, let index = state.snapshot.cell else { return }
        let workArea = screen.edgeDockGeometry.localWorkArea
        let height = min(bubbleView.fittingSize.height, workArea.height - 2 * metrics.screenMargin)
        let (frame, tailY) = EdgeDockGeometry.bubbleBounds(
            railBounds: layout.rail, cellIndex: index, height: height, workArea: workArea, side: side, metrics: metrics
        )
        let path = EdgeDockShapes.bubblePath(
            width: frame.width, height: frame.height, side: side,
            tail: metrics.bubbleTail, tailY: tailY, neck: metrics.bubbleNeck, radius: metrics.bubbleRadius
        )

        bubble = PointerTracker.Bubble(
            frame: frame, path: path, corridor: EdgeDockGeometry.corridorBounds(railBounds: layout.rail, bubbleBounds: frame)
        )
        bubblePanel.applyShape(path: path, size: frame.size, scale: screen.backingScaleFactor)
        animator.show(bubblePanel, at: ScreenPlacement.convertFromTopLeft(frame, relativeTo: screen.frame))
    }

    private func dismissBubble() {
        dismissedCell = railPanel.railView.hoveredIndex
        state.focusCell(nil)
        closeBubble(restorePreviousApp: true)
    }

    private func closeBubble(restorePreviousApp: Bool) {
        bubble = nil
        railPanel.railView.selectedIndex = nil
        focusManager.resignBubbleFocus(panel: bubblePanel, restorePreviousApp: restorePreviousApp)
        animator.hide(bubblePanel)
    }
}

private func contains(_ point: CGPoint, on screen: NSScreen) -> Bool {
    let local = ScreenPlacement.convertToTopLeft(point, relativeTo: screen.frame)
    return CGRect(origin: .zero, size: screen.frame.size).contains(local)
}
