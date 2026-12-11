import AppKit
import QuartzCore

/// Runs the mock dock alongside Calendr’s menu bar UI.
final class EdgeDockController: NSObject {
    let viewModel: EdgeDockViewModel

    private struct Drag {
        let grabFraction: CGPoint
    }

    private struct RailAppearance: Equatable {
        let size: CGSize
        let side: EdgeDockSide
        let metrics: EdgeDockMetrics
        let backingScale: CGFloat
        let floatingProgress: CGFloat
        let revealProgress: CGFloat
    }

    private let modules = EdgeDockMockModule.phase1MockModules
    private let peekPanel = PeekPanel()
    private let railPanel = RailPanel()
    private let bubblePanel = BubblePanel(allowsKeyFocus: false)
    private let bubbleView = MockBubbleView()
    private let focusManager = FocusManager()
    private let animator = EdgeDockAnimator()
    private let fullScreenMonitor = FullScreenMonitor()
    private let placementStore: EdgeDockPlacementStore
    private let railContentMask = CAShapeLayer()
    private lazy var pointerTracker = PointerTracker(peekPanel: peekPanel, railPanel: railPanel, bubblePanel: bubblePanel)

    private var intent = HoverIntent()
    private var settings: EdgeDockPlacementStore.Settings
    private var placement = EdgeDockPlacementStore.Placement()
    private var metrics = EdgeDockMetrics()
    private var isRunning = false
    private var screens: [NSScreen] = []
    private var activeScreen: NSScreen?
    private var workArea = CGRect.zero
    private var layout: PointerTracker.Layout?
    private var railAppearance: RailAppearance?
    private var railPath = CGMutablePath() as CGPath
    private var bubble: PointerTracker.Bubble?
    private var bubbleInset: NSLayoutConstraint!
    private var bubbleWidth: NSLayoutConstraint!
    private var dismissedCell: Int?
    private var lastPointerPoint: CGPoint?
    private var drag: Drag?

    init(viewModel: EdgeDockViewModel, placementStore: EdgeDockPlacementStore = .init()) {
        self.viewModel = viewModel
        self.placementStore = placementStore
        settings = placementStore.settings
        super.init()

        railPanel.railView.modules = modules
        railPanel.contentContainerView.wantsLayer = true
        bubblePanel.becomesKeyOnlyIfNeeded = true

        let container = bubblePanel.contentContainerView
        container.clipsToBounds = true
        container.addSubview(bubbleView)
        bubbleView.forAutoLayout()
        bubbleInset = bubbleView.leftAnchor.constraint(equalTo: container.leftAnchor)
        bubbleWidth = bubbleView.widthAnchor.constraint(equalToConstant: metrics.bubbleWidth)
        NSLayoutConstraint.activate([
            bubbleView.topAnchor.constraint(equalTo: container.topAnchor),
            bubbleInset,
            bubbleWidth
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
        pointerTracker.onRailClick = { [weak self] point in self?.clickRail(at: point) }
        pointerTracker.onRailDrag = { [weak self] start, point, ended in self?.dragRail(from: start, to: point, ended: ended) }
        railPanel.railView.onSelectModule = { [weak self] index in self?.selectCell(index) }

        fullScreenMonitor.screen = { [weak self] in self?.activeScreen }
        fullScreenMonitor.onSample = { [weak self] isFullScreen in self?.fullScreenDidChange(isFullScreen) }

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
        settings = placementStore.settings
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensDidChange),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(settingsDidChange),
            name: UserDefaults.didChangeNotification, object: placementStore.defaults
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(bubbleDidResignKey), name: NSWindow.didResignKeyNotification, object: bubblePanel
        )
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        workspaceCenter.addObserver(
            self, selector: #selector(reduceMotionDidChange),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil
        )
        workspaceCenter.addObserver(
            self, selector: #selector(activeSpaceDidChange),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil
        )
        reduceMotionDidChange()
        screensDidChange()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        pointerTracker.stop()
        fullScreenMonitor.stop()
        resetDock(restorePreviousApp: false)
        screens = []
    }

    func setMode(_ mode: EdgeDockMode) {
        let current = placementStore.settings
        guard mode != current.mode else { return }
        placementStore.settings = .init(
            mode: mode, placement: current.placement, size: current.size, customScale: current.customScale
        )
        if isRunning { settingsDidChange() }
    }

    @objc private func screensDidChange() {
        let previousID = activeScreen.flatMap(displayID)
        screens = NSScreen.screens
        resetDock(restorePreviousApp: true)
        lastPointerPoint = NSEvent.mouseLocation
        let preferredID = placementStore.preferredDisplayID ?? previousID
        guard let screen = screens.first(where: { preferredID != nil && displayID($0) == preferredID })
            ?? screen(at: NSEvent.mouseLocation) ?? screens.first else {
            pointerTracker.stop()
            fullScreenMonitor.stop()
            return
        }
        placeDock(on: screen)
        pointerTracker.start()
        syncMode()
        pointerTracker.sample()
    }

    @objc private func settingsDidChange() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.settingsDidChange() }
            return
        }
        guard isRunning else { return }
        let updated = placementStore.settings
        guard settings != updated else { return }
        let needsLayout = settings.placement != updated.placement || settings.scale != updated.scale
        settings = updated
        if needsLayout || drag != nil {
            screensDidChange()
        } else {
            syncMode()
            pointerTracker.sample()
        }
    }

    @objc private func activeSpaceDidChange() {
        guard let screen = activeScreen, drag == nil else { return }
        if workArea != screen.edgeDockGeometry.localWorkArea {
            screensDidChange()
        } else {
            syncMode()
            pointerTracker.sample()
        }
    }

    @objc private func reduceMotionDidChange() {
        animator.setReduceMotion(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    @objc private func bubbleDidResignKey() {
        focusManager.bubbleDidResignKey(panel: bubblePanel)
        if bubble != nil {
            pointerTracker.scheduleSample(at: ProcessInfo.processInfo.systemUptime)
        }
    }

    private func resetDock(restorePreviousApp: Bool) {
        pointerTracker.scheduleSample(at: nil)
        pointerTracker.cancelRailPress()
        intent.reset()
        drag = nil
        bubble = nil
        layout = nil
        railAppearance = nil
        activeScreen = nil
        dismissedCell = nil
        railPanel.railView.selectedIndex = nil
        setHoveredCell(nil)
        focusManager.resignBubbleFocus(panel: bubblePanel, restorePreviousApp: restorePreviousApp)
        animator.reset(peekPanel)
        animator.reset(railPanel)
        animator.reset(bubblePanel)
    }

    private func screen(at point: CGPoint) -> NSScreen? {
        screens.first { $0.frame.contains(point) }
    }

    private func screenFrame(for point: CGPoint, isPrimaryMouseDown: Bool) -> CGRect? {
        let moved = point != lastPointerPoint
        lastPointerPoint = point
        if moved, !intent.snapshot.revealed, !isPrimaryMouseDown,
           let screen = screen(at: point), screen !== activeScreen {
            resetDock(restorePreviousApp: true)
            placeDock(on: screen)
            syncMode()
        }
        return activeScreen?.frame
    }

    private func placeDock(on screen: NSScreen) {
        let placement = placementStore.placement(for: displayID(screen))
        layoutDock(on: screen, placement: placement)
        if !intent.snapshot.revealed { showPeek(animated: false) }
    }

    private func syncMode() {
        guard activeScreen != nil else {
            fullScreenMonitor.stop()
            return
        }
        fullScreenMonitor.setMode(settings.mode)
        switch settings.mode {
        case .autoHide:
            // A floating rail has no physical edge to wake from.
            setAlways(placement.floatingX != nil)
        case .always:
            setAlways(true)
        case .alwaysExceptFullScreen:
            fullScreenMonitor.refresh()
        }
    }

    private func fullScreenDidChange(_ isFullScreen: Bool) {
        guard drag == nil, let screen = activeScreen else { return }
        if workArea != screen.edgeDockGeometry.localWorkArea {
            screensDidChange()
            return
        }
        setAlways(!isFullScreen)
        refreshHitTesting()
    }

    private func setAlways(_ always: Bool) {
        guard intent.snapshot.always != always else { return }
        apply(intent.setAlways(always))
        if !always {
            apply(intent.retract())
        }
    }

    private func layoutDock(
        on screen: NSScreen, placement: EdgeDockPlacementStore.Placement, previewX: CGFloat? = nil, floatingProgress: CGFloat? = nil
    ) {
        activeScreen = screen
        self.placement = placement
        let display = screen.edgeDockGeometry
        workArea = display.localWorkArea
        metrics = metrics(for: workArea)
        let side = placement.side
        let placedRail = EdgeDockGeometry.railBounds(
            workArea: workArea, side: side, offset: placement.offset, floatingX: placement.floatingX,
            cellKinds: cellKinds, metrics: metrics
        )
        let rail = EdgeDockRailBounds(
            frame: CGRect(x: previewX ?? placedRail.frame.minX, y: placedRail.frame.minY,
                          width: placedRail.frame.width, height: placedRail.frame.height),
            cells: placedRail.cells
        )
        let peek = EdgeDockGeometry.peekBounds(workArea: workArea, side: side, railBounds: rail, metrics: metrics)
        let zones = EdgeDockGeometry.handleZones(side: side, peekBounds: peek, metrics: metrics)
        let trigger = EdgeDockGeometry.triggerBounds(
            workArea: workArea, displayBounds: display.localBounds, side: side, railBounds: rail, metrics: metrics
        )

        bubbleInset.constant = side == .left ? metrics.bubbleTail : 0
        bubbleWidth.constant = metrics.bubbleWidth
        layout = PointerTracker.Layout(
            rail: rail, railPath: railPath, peek: peek, peekPath: CGMutablePath(), wake: zones.wake, approach: zones.approach,
            trigger: trigger, overshoot: EdgeDockGeometry.overshootBounds(side: side, triggerBounds: trigger, metrics: metrics)
        )
        renderRail(floatingProgress: floatingProgress ?? (placement.floatingX == nil ? 0 : 1))
    }

    private var cellKinds: [EdgeDockCellKind] {
        Array(repeating: .module, count: modules.count)
    }

    private func metrics(for workArea: CGRect) -> EdgeDockMetrics {
        let scale = EdgeDockGeometry.fittingScale(workArea: workArea, cellKinds: cellKinds, requestedScale: settings.scale)
        return EdgeDockMetrics().scaled(by: scale)
    }

    private func renderRail(floatingProgress: CGFloat, revealProgress: CGFloat = 1) {
        guard let screen = activeScreen, let layout else { return }
        let size = layout.rail.frame.size
        let appearance = RailAppearance(
            size: size, side: placement.side, metrics: metrics, backingScale: screen.backingScaleFactor,
            floatingProgress: floatingProgress, revealProgress: revealProgress
        )
        if railAppearance != appearance {
            railAppearance = appearance
            let seed = min(size.height, 2 * (metrics.shoulder + metrics.railRadius))
            let length = seed + (size.height - seed) * revealProgress
            let transform = CGAffineTransform(translationX: 0, y: (size.height - length) / 2)
            func path(open: Bool) -> CGPath {
                var transform = transform
                let path = EdgeDockShapes.railPath(
                    width: size.width, height: length, side: placement.side,
                    shoulder: metrics.shoulder, radius: metrics.railRadius,
                    open: open, floatingProgress: floatingProgress
                )
                return path.copy(using: &transform) ?? path
            }

            railPath = path(open: false)
            railPanel.applyShape(path: railPath, strokePath: path(open: true), size: size, scale: appearance.backingScale)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            railContentMask.frame = CGRect(origin: .zero, size: size)
            railContentMask.path = railPath
            railPanel.contentContainerView.layer?.mask = revealProgress < 1 || floatingProgress > 0 ? railContentMask : nil
            CATransaction.commit()
        }
        self.layout?.railPath = railPath
    }

    private func configureRailView() {
        guard let layout else { return }
        let railView = railPanel.railView
        let compact = layout.rail.cells.compact
        let base = EdgeDockMetrics()
        let verticalScale = compact ? metrics.minCellHeight / base.minCellHeight : metrics.cellHeight / base.cellHeight
        let horizontalScale = metrics.railWidth / base.railWidth
        let padding = (metrics.shoulder + metrics.padding) / verticalScale
        let gap = metrics.cellGap / verticalScale
        if railView.isCompact != compact { railView.isCompact = compact }
        if railView.shoulderPadding != padding { railView.shoulderPadding = padding }
        if railView.cellGap != gap { railView.cellGap = gap }
        let boundsSize = CGSize(
            width: layout.rail.frame.width / horizontalScale, height: layout.rail.frame.height / verticalScale
        )
        if railView.bounds.size != boundsSize {
            railPanel.contentView?.layoutSubtreeIfNeeded()
            railView.setBoundsSize(boundsSize)
        }
    }

    private func renderPeek(progress: CGFloat) {
        guard let screen = activeScreen, let layout else { return }
        let peek = layout.peek
        let handleSize = CGSize(
            width: metrics.handleWidth + (metrics.handleNearWidth - metrics.handleWidth) * progress,
            height: metrics.handleLength + (metrics.handleNearLength - metrics.handleLength) * progress
        )
        let handle = EdgeDockGeometry.handleBounds(side: placement.side, peekBounds: peek, handleSize: handleSize, metrics: metrics)
        func path(open: Bool) -> CGPath {
            EdgeDockShapes.peekPath(
                width: peek.width, height: peek.height, side: placement.side, open: open,
                handleWidth: handle.width, handleLength: handle.height
            )
        }
        let peekPath = path(open: false)
        self.layout?.peekPath = peekPath
        peekPanel.updateHandleShape(
            path: peekPath, strokePath: path(open: true),
            handleRectInWindow: handle.offsetBy(dx: -peek.minX, dy: -peek.minY),
            size: peek.size, scale: screen.backingScaleFactor
        )
        refreshHitTesting()
    }

    private func showPeek(animated: Bool) {
        guard let screen = activeScreen, let layout else { return }
        renderPeek(progress: 0)
        animator.show(peekPanel, at: globalFrame(layout.peek, on: screen), animated: animated)
    }

    private func pointerDidMove(_ sample: PointerTracker.Sample) {
        guard drag == nil, let layout else { return }
        var input = pointerTracker.evaluate(sample, layout: layout, bubble: bubble, revealed: intent.snapshot.revealed, metrics: metrics)
        setHoveredCell(input.cellIndex)
        if dismissedCell == input.cellIndex {
            input.cellIndex = nil
        } else {
            dismissedCell = nil
        }
        if bubblePanel.isKeyWindow {
            input.inBubble = true
            input.cellIndex = nil
        }

        let effects = intent.update(input, now: ProcessInfo.processInfo.systemUptime)
        if !effects.isEmpty {
            apply(effects)
            if effects.contains(.reveal) || effects.contains(.retract) {
                // A position that woke the dock can already be over a rail cell.
                pointerDidMove(sample)
                return
            }
        }

        if !intent.snapshot.revealed {
            animator.animatePeek(peekPanel, near: !input.dragging && layout.approach.contains(sample.localTopLeftPoint)) { [weak self] in
                self?.renderPeek(progress: $0)
            }
        }
        pointerTracker.scheduleSample(at: intent.nextDeadline(for: input))
    }

    private func apply(_ effects: [EdgeDockState.Effect]) {
        guard let screen = activeScreen, let layout else { return }
        for effect in effects {
            switch effect {
            case .reveal:
                pointerTracker.scheduleSample(at: nil)
                let frame = globalFrame(layout.rail.frame, on: screen)
                let floatingProgress: CGFloat = placement.floatingX == nil ? 0 : 1
                if intent.snapshot.always {
                    animator.reset(peekPanel)
                    animator.unfurl(railPanel, at: frame) { [weak self] progress in
                        guard let self else { return }
                        self.renderRail(floatingProgress: floatingProgress, revealProgress: progress)
                        self.refreshHitTesting()
                        if progress == 1 {
                            self.pointerTracker.scheduleSample(at: ProcessInfo.processInfo.systemUptime)
                        }
                    }
                } else {
                    animator.hide(peekPanel)
                    renderRail(floatingProgress: floatingProgress)
                    animator.show(railPanel, at: frame)
                }
                configureRailView()
            case .retract:
                pointerTracker.scheduleSample(at: nil)
                animator.hide(railPanel)
                showPeek(animated: true)
                setHoveredCell(nil)
                dismissedCell = nil
            case .bubble(let index):
                if let index { showBubble(for: index) } else { closeBubble(restorePreviousApp: true) }
            }
        }
        refreshHitTesting()
    }

    private func refreshHitTesting() {
        guard let screen = activeScreen, let layout else { return }
        let point = ScreenPlacement.convertToTopLeft(NSEvent.mouseLocation, relativeTo: screen.frame)
        pointerTracker.updateHitTesting(at: point, layout: layout, bubble: bubble, revealed: intent.snapshot.revealed)
    }

    private func revealFromPeek() {
        apply(intent.reveal())
    }

    private func clickRail(at point: CGPoint) {
        guard intent.snapshot.revealed, let screen = activeScreen, let layout else { return }
        let local = ScreenPlacement.convertToTopLeft(point, relativeTo: screen.frame)
        let relative = CGPoint(x: local.x - layout.rail.frame.minX, y: local.y - layout.rail.frame.minY)
        guard layout.railPath.contains(relative),
              let index = EdgeDockGeometry.cellAt(point: local, railBounds: layout.rail, cellCount: modules.count, metrics: metrics) else { return }
        selectCell(index)
    }

    private func dragRail(from start: CGPoint, to point: CGPoint, ended: Bool) {
        guard intent.snapshot.revealed, let screen = activeScreen, let layout else { return }
        if drag == nil {
            let rail = layout.rail.frame
            guard rail.width > 0, rail.height > 0 else { return }
            let local = ScreenPlacement.convertToTopLeft(start, relativeTo: screen.frame)
            drag = Drag(grabFraction: CGPoint(x: (local.x - rail.minX) / rail.width, y: (local.y - rail.minY) / rail.height))
            animator.finishUnfurl(railPanel)
            pointerTracker.scheduleSample(at: nil)
            intent.focusCell(nil)
            closeBubble(restorePreviousApp: true)
            setHoveredCell(nil)
        }
        guard let drag else { return }
        let destination = self.screen(at: point) ?? screen
        let area = destination.edgeDockGeometry.localWorkArea
        let metrics = metrics(for: area)
        let local = ScreenPlacement.convertToTopLeft(point, relativeTo: destination.frame)
        let railHeight = min(
            EdgeDockGeometry.cellLayout(workArea: area, cellKinds: cellKinds, metrics: metrics).length,
            max(0, area.height - 2 * metrics.screenMargin)
        )
        let grabX = drag.grabFraction.x * metrics.railWidth
        let dropped = EdgeDockGeometry.placementForDrop(
            workArea: area, pointer: local, metrics: metrics, grabOffsetX: grabX,
            grabOffsetY: drag.grabFraction.y * railHeight, cellKinds: cellKinds
        )
        let placement = EdgeDockPlacementStore.Placement(side: dropped.side, offset: dropped.offset, floatingX: dropped.floatingX)
        if ended {
            self.drag = nil
            if let id = displayID(destination) {
                placementStore.savePlacement(placement, for: id)
            }
            layoutDock(on: destination, placement: placement)
        } else {
            let maxX = max(area.minX, area.maxX - metrics.railWidth)
            let x = min(maxX, max(area.minX, local.x - grabX))
            let distanceFromEdge = min(x - area.minX, maxX - x)
            layoutDock(on: destination, placement: placement, previewX: x, floatingProgress: min(1, distanceFromEdge / 24))
        }
        if let layout = self.layout {
            animator.show(railPanel, at: globalFrame(layout.rail.frame, on: destination), animated: false)
            configureRailView()
        }
        if ended { syncMode() }
        refreshHitTesting()
    }

    private func setHoveredCell(_ index: Int?) {
        if index != railPanel.railView.hoveredIndex {
            railPanel.railView.hoveredIndex = index
        }
    }

    private func selectCell(_ index: Int) {
        guard drag == nil, intent.snapshot.revealed, modules.indices.contains(index) else { return }
        dismissedCell = nil
        intent.focusCell(index)
        showBubble(for: index)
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
        guard let screen = activeScreen, let layout, let index = intent.snapshot.cell else { return }
        let width = metrics.bubbleWidth + metrics.bubbleTail + metrics.bubbleGap
        let side = placement.side == .left
            ? (layout.rail.frame.maxX + width <= workArea.maxX ? EdgeDockSide.left : .right)
            : (layout.rail.frame.minX - width >= workArea.minX ? EdgeDockSide.right : .left)
        bubbleInset.constant = side == .left ? metrics.bubbleTail : 0
        let height = min(bubbleView.fittingSize.height, workArea.height - 2 * metrics.screenMargin)
        let (frame, tailY) = EdgeDockGeometry.bubbleBounds(
            railBounds: layout.rail, cellIndex: index, height: height, workArea: workArea, side: side, metrics: metrics
        )
        let backingScale = screen.backingScaleFactor
        animator.animateBubble(bubblePanel, to: .init(y: frame.minY, height: frame.height, tailY: tailY)) { [weak self] sample in
            guard let self else { return }
            self.renderBubble(sample.frame, x: frame.minX, width: frame.width, side: side, scale: backingScale)
            if sample.settled {
                self.pointerTracker.scheduleSample(at: ProcessInfo.processInfo.systemUptime)
            }
        }
        if let bubble {
            animator.show(bubblePanel, at: globalFrame(bubble.frame, on: screen))
            refreshHitTesting()
        }
    }

    private func renderBubble(_ sample: EdgeDockSpring.Frame, x: CGFloat, width: CGFloat, side: EdgeDockSide, scale: CGFloat) {
        guard let screen = activeScreen, let layout else { return }
        // Quantize mask dimensions to backing pixels while keeping the spring state continuous.
        let height = max(40, (sample.height * scale).rounded() / scale)
        let tailY = (sample.tailY * scale).rounded() / scale
        let frame = CGRect(x: x, y: sample.y, width: width, height: height)
        let path: CGPath
        if let bubble, bubble.frame.size == frame.size, bubble.tailY == tailY {
            path = bubble.path
        } else {
            path = EdgeDockShapes.bubblePath(
                width: width, height: height, side: side,
                tail: metrics.bubbleTail, tailY: tailY, neck: metrics.bubbleNeck, radius: metrics.bubbleRadius
            )
            bubblePanel.applyShape(path: path, size: frame.size, scale: scale)
        }
        bubble = PointerTracker.Bubble(
            frame: frame, path: path, corridor: EdgeDockGeometry.corridorBounds(railBounds: layout.rail, bubbleBounds: frame), tailY: tailY
        )
        bubblePanel.setFrame(globalFrame(frame, on: screen), display: false)
        refreshHitTesting()
    }

    private func dismissBubble() {
        dismissedCell = railPanel.railView.hoveredIndex
        intent.focusCell(nil)
        pointerTracker.scheduleSample(at: nil)
        closeBubble(restorePreviousApp: true)
    }

    private func closeBubble(restorePreviousApp: Bool) {
        bubble = nil
        railPanel.railView.selectedIndex = nil
        focusManager.resignBubbleFocus(panel: bubblePanel, restorePreviousApp: restorePreviousApp)
        animator.hide(bubblePanel)
    }
}

private func displayID(_ screen: NSScreen) -> CGDirectDisplayID? {
    (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
}

private func globalFrame(_ frame: CGRect, on screen: NSScreen) -> CGRect {
    ScreenPlacement.convertFromTopLeft(frame, relativeTo: screen.frame)
}
