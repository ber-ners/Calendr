//
//  EdgeDockCellViews.swift
//  Calendr
//
//  Created for Margin Edge Dock (Phase 1).
//  Public macOS APIs only.
//

import AppKit
import QuartzCore

/// Layout constants for `EdgeDockModuleCellView` matching Phase 1 Rail metrics.
enum EdgeDockCellMetrics {
    static let railWidth: CGFloat = 64
    static let standardHeight: CGFloat = 70
    static let compactHeight: CGFloat = 54
    static let horizontalInset: CGFloat = 4
    static let cornerRadius: CGFloat = 12
}

/// Individual module cell rendered inside `RailView` (`64pt` wide, `70pt` standard or `54pt` compact).
final class EdgeDockModuleCellView: EdgeDockFlippedView {

    var onSelect: (() -> Void)?
    var onHoverChanged: ((Bool) -> Void)?

    private var module: EdgeDockMockModule
    private var isHovered = false
    private var isSelected = false
    private var isCompact = false

    private let highlightView = EdgeDockFlippedView()
    private let contentStack = NSStackView(.vertical)
    private let indicatorContainer = EdgeDockFlippedView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")

    private var ringView: EdgeDockProgressRingView?
    private var trackingArea: NSTrackingArea?
    private var heightConstraint: NSLayoutConstraint?
    private var highlightTopConstraint: NSLayoutConstraint?
    private var highlightBottomConstraint: NSLayoutConstraint?
    private var indicatorWidthConstraint: NSLayoutConstraint?
    private var indicatorHeightConstraint: NSLayoutConstraint?

    init(module: EdgeDockMockModule, isCompact: Bool = false) {
        self.module = module
        self.isCompact = isCompact
        super.init(frame: .zero)
        setupView()
        apply(module: module, isHovered: false, isSelected: false, isCompact: isCompact)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHoverChanged?(false)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // The labels and badges belong to the same click target as the cell.
        super.hitTest(point) == nil ? nil : self
    }

    override func mouseDown(with event: NSEvent) {
        onSelect?()
    }

    override func accessibilityPerformPress() -> Bool {
        onSelect?()
        return true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateHighlightAppearance(animated: false)
    }

    /// Updates cell content, density, and hover/selection state.
    func apply(
        module: EdgeDockMockModule,
        isHovered: Bool,
        isSelected: Bool,
        isCompact: Bool
    ) {
        let kindChanged = self.module.kind != module.kind
        let moduleChanged = self.module != module
        let densityChanged = self.isCompact != isCompact
        let stateChanged = self.isHovered != isHovered || self.isSelected != isSelected
        self.module = module
        self.isHovered = isHovered
        self.isSelected = isSelected
        self.isCompact = isCompact

        heightConstraint?.constant = isCompact
            ? EdgeDockCellMetrics.compactHeight
            : EdgeDockCellMetrics.standardHeight

        applyDensityLayout(isCompact: isCompact)

        titleLabel.stringValue = module.title
        subtitleLabel.stringValue = module.subtitle
        subtitleLabel.isHidden = isCompact || module.subtitle.isEmpty

        if kindChanged || densityChanged || indicatorContainer.subviews.isEmpty {
            rebuildIndicator(for: module)
        } else if moduleChanged {
            updateIndicator(for: module)
        }

        updateHighlightAppearance(animated: stateChanged)
        updateAccessibility(for: module, isSelected: isSelected)
    }

    private func updateAccessibility(for module: EdgeDockMockModule, isSelected: Bool) {
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityIdentifier("edgeDock.cell.\(module.kind.rawValue)")
        setAccessibilitySelected(isSelected)
        setAccessibilityHelp("Opens \(module.title) panel")

        let label: String
        switch module.kind {
        case .date:
            let parts = [module.title, module.badgeText, module.subtitle]
                .filter { !$0.isEmpty }
            label = parts.joined(separator: ", ")
        case .tasks:
            let components = module.badgeText.split(separator: "/")
            if components.count == 2 {
                label = "\(module.title), \(components[0]) of \(components[1]) completed"
            } else {
                let parts = [module.title, module.badgeText, module.subtitle]
                    .filter { !$0.isEmpty }
                label = parts.joined(separator: ", ")
            }
        case .events:
            if let count = Int(module.badgeText), count > 0 {
                let detail = module.subtitle.isEmpty ? "\(count) remaining" : "\(count) remaining, \(module.subtitle)"
                label = "\(module.title), \(detail)"
            } else {
                let parts = [module.title, module.subtitle].filter { !$0.isEmpty }
                label = parts.joined(separator: ", ")
            }
        case .inbox:
            if let count = Int(module.badgeText) {
                label = "\(module.title), \(count) pending"
            } else {
                label = module.title
            }
        case .quickAdd:
            label = module.title
        }

        setAccessibilityLabel(label)
        setAccessibilityValue(isSelected ? "Selected" : nil)
    }

    private func setupView() {
        translatesAutoresizingMaskIntoConstraints = false
        heightConstraint = heightAnchor.constraint(equalToConstant: EdgeDockCellMetrics.standardHeight)
        heightConstraint?.isActive = true

        highlightView.wantsLayer = true
        highlightView.layer?.cornerRadius = EdgeDockCellMetrics.cornerRadius
        highlightView.layer?.borderWidth = 1
        addSubview(highlightView)
        highlightTopConstraint = highlightView.topAnchor.constraint(equalTo: topAnchor, constant: 2)
        highlightBottomConstraint = highlightView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2)
        highlightTopConstraint?.isActive = true
        highlightBottomConstraint?.isActive = true
        highlightView.leading(equalTo: leadingAnchor, constant: EdgeDockCellMetrics.horizontalInset)
        highlightView.trailing(equalTo: trailingAnchor, constant: -EdgeDockCellMetrics.horizontalInset)

        _ = contentStack
            .with(alignment: .centerX)
            .with(distribution: .fill)
            .with(spacing: 3)

        addSubview(contentStack)
        contentStack.center(in: self)
        contentStack.leading(greaterThanOrEqualTo: leadingAnchor, constant: 6)
        contentStack.trailing(lessThanOrEqualTo: trailingAnchor, constant: -6)

        indicatorContainer.translatesAutoresizingMaskIntoConstraints = false
        indicatorWidthConstraint = indicatorContainer.widthAnchor.constraint(equalToConstant: 28)
        indicatorHeightConstraint = indicatorContainer.heightAnchor.constraint(equalToConstant: 28)
        indicatorWidthConstraint?.isActive = true
        indicatorHeightConstraint?.isActive = true

        titleLabel.font = .systemFont(ofSize: 10, weight: .medium)
        titleLabel.textColor = .labelColor
        titleLabel.alignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.usesSingleLineMode = true
        titleLabel.setContentCompressionResistancePriority(.required, for: .vertical)

        subtitleLabel.font = .systemFont(ofSize: 9, weight: .regular)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.alignment = .center
        subtitleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.maximumNumberOfLines = 1
        subtitleLabel.usesSingleLineMode = true
        subtitleLabel.setContentCompressionResistancePriority(.required, for: .vertical)

        contentStack.addArrangedSubview(indicatorContainer)
        contentStack.addArrangedSubview(titleLabel)
        contentStack.addArrangedSubview(subtitleLabel)

        highlightView.setAccessibilityElement(false)
        contentStack.setAccessibilityElement(false)
        indicatorContainer.setAccessibilityElement(false)
        titleLabel.setAccessibilityElement(false)
        subtitleLabel.setAccessibilityElement(false)
    }

    private func applyDensityLayout(isCompact: Bool) {
        let indicatorSize: CGFloat = isCompact ? 24 : 28
        indicatorWidthConstraint?.constant = indicatorSize
        indicatorHeightConstraint?.constant = indicatorSize

        highlightTopConstraint?.constant = isCompact ? 1.5 : 2
        highlightBottomConstraint?.constant = isCompact ? -1.5 : -2
        highlightView.layer?.cornerRadius = isCompact ? 10 : EdgeDockCellMetrics.cornerRadius

        contentStack.spacing = isCompact ? 2 : 3
        titleLabel.font = .systemFont(ofSize: isCompact ? 9.5 : 10, weight: .medium)
    }

    private func rebuildIndicator(for module: EdgeDockMockModule) {
        indicatorContainer.subviews.forEach { $0.removeFromSuperview() }
        ringView = nil

        let badgeCornerRadius: CGFloat = isCompact ? 7 : 8
        let symbolCornerRadius: CGFloat = isCompact ? 12 : 14
        let symbolPointSize: CGFloat = isCompact ? 11.5 : 13

        switch module.kind {
        case .date:
            let badge = makeRoundedBadge(
                text: module.badgeText,
                font: .monospacedDigitSystemFont(ofSize: isCompact ? 11.5 : 13, weight: .bold),
                textColor: .white,
                backgroundColor: module.accentColor,
                cornerRadius: badgeCornerRadius
            )
            indicatorContainer.addSubview(badge)
            badge.edges(equalTo: indicatorContainer)

        case .tasks:
            let ring = EdgeDockProgressRingView(
                progress: module.progress ?? 0,
                text: module.badgeText,
                accentColor: module.accentColor,
                isCompact: isCompact
            )
            ringView = ring
            indicatorContainer.addSubview(ring)
            ring.edges(equalTo: indicatorContainer)

        case .events:
            let badge = makeRoundedBadge(
                text: module.badgeText,
                font: .monospacedDigitSystemFont(ofSize: isCompact ? 11 : 12, weight: .semibold),
                textColor: module.accentColor,
                backgroundColor: module.accentColor.withAlphaComponent(0.16),
                cornerRadius: badgeCornerRadius
            )
            indicatorContainer.addSubview(badge)
            badge.edges(equalTo: indicatorContainer)

        case .inbox:
            let iconView = makeSymbolBadge(
                symbolName: "tray.fill",
                accessibilityDescription: module.title,
                tintColor: module.accentColor,
                badgeText: module.badgeText,
                cornerRadius: symbolCornerRadius,
                symbolPointSize: symbolPointSize
            )
            indicatorContainer.addSubview(iconView)
            iconView.edges(equalTo: indicatorContainer)

        case .quickAdd:
            let plusView = makeSymbolBadge(
                symbolName: "plus",
                accessibilityDescription: module.title,
                tintColor: module.accentColor,
                badgeText: nil,
                cornerRadius: symbolCornerRadius,
                symbolPointSize: symbolPointSize
            )
            indicatorContainer.addSubview(plusView)
            plusView.edges(equalTo: indicatorContainer)
        }
    }

    private func updateIndicator(for module: EdgeDockMockModule) {
        if module.kind == .tasks, let ringView {
            ringView.update(
                progress: module.progress ?? 0,
                text: module.badgeText,
                accentColor: module.accentColor,
                isCompact: isCompact
            )
        } else {
            rebuildIndicator(for: module)
        }
    }

    private func updateHighlightAppearance(animated: Bool) {
        let shouldAnimate = animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        effectiveAppearance.performAsCurrentDrawingAppearance {
            let backgroundColor: NSColor
            let borderColor: NSColor
            if isSelected {
                backgroundColor = module.accentColor.withAlphaComponent(0.22)
                borderColor = module.accentColor.withAlphaComponent(0.35)
            } else if isHovered {
                backgroundColor = NSColor.labelColor.withAlphaComponent(0.10)
                borderColor = NSColor.labelColor.withAlphaComponent(0.08)
            } else {
                backgroundColor = .clear
                borderColor = .clear
            }

            let targetBG = backgroundColor.cgColor
            let targetBorder = borderColor.cgColor

            if shouldAnimate, let layer = highlightView.layer {
                let bgAnimation = CABasicAnimation(keyPath: "backgroundColor")
                bgAnimation.fromValue = layer.presentation()?.backgroundColor ?? layer.backgroundColor
                bgAnimation.toValue = targetBG
                bgAnimation.duration = 0.14
                bgAnimation.timingFunction = CAMediaTimingFunction(name: .easeOut)

                let borderAnimation = CABasicAnimation(keyPath: "borderColor")
                borderAnimation.fromValue = layer.presentation()?.borderColor ?? layer.borderColor
                borderAnimation.toValue = targetBorder
                borderAnimation.duration = 0.14
                borderAnimation.timingFunction = CAMediaTimingFunction(name: .easeOut)

                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.backgroundColor = targetBG
                layer.borderColor = targetBorder
                layer.add(bgAnimation, forKey: "hoverBackground")
                layer.add(borderAnimation, forKey: "hoverBorder")
                CATransaction.commit()
            } else {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                highlightView.layer?.backgroundColor = targetBG
                highlightView.layer?.borderColor = targetBorder
                CATransaction.commit()
            }
        }
    }

    private func makeRoundedBadge(
        text: String,
        font: NSFont,
        textColor: NSColor,
        backgroundColor: NSColor,
        cornerRadius: CGFloat
    ) -> NSView {
        let container = EdgeDockFlippedView()
        container.wantsLayer = true
        container.layer?.cornerRadius = cornerRadius
        container.layer?.backgroundColor = backgroundColor.cgColor

        let label = NSTextField(labelWithString: text)
        label.font = font
        label.textColor = textColor
        label.alignment = .center
        container.addSubview(label)
        label.center(in: container)

        return container
    }

    private func makeSymbolBadge(
        symbolName: String,
        accessibilityDescription: String,
        tintColor: NSColor,
        badgeText: String?,
        cornerRadius: CGFloat,
        symbolPointSize: CGFloat
    ) -> NSView {
        let container = EdgeDockFlippedView()
        container.wantsLayer = true
        container.layer?.cornerRadius = cornerRadius
        container.layer?.backgroundColor = tintColor.withAlphaComponent(0.16).cgColor

        let imageView = NSImageView()
        let config = NSImage.SymbolConfiguration(pointSize: symbolPointSize, weight: .semibold)
        imageView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityDescription)?
            .withSymbolConfiguration(config)
        imageView.contentTintColor = tintColor
        container.addSubview(imageView)
        imageView.center(in: container)

        if let badgeText, !badgeText.isEmpty {
            let pill = NSTextField(labelWithString: badgeText)
            pill.font = .monospacedDigitSystemFont(ofSize: isCompact ? 7.5 : 8, weight: .bold)
            pill.textColor = .white
            pill.alignment = .center
            pill.wantsLayer = true
            pill.layer?.backgroundColor = tintColor.cgColor
            pill.layer?.cornerRadius = 5
            container.addSubview(pill)
            pill.top(equalTo: container.topAnchor, constant: -2)
            pill.trailing(equalTo: container.trailingAnchor, constant: 2)
            pill.width(greaterThanOrEqualTo: 12)
        }

        return container
    }
}

/// Circular progress ring indicator for the Tasks module cell.
private final class EdgeDockProgressRingView: EdgeDockFlippedView {

    private let trackLayer = CAShapeLayer()
    private let progressLayer = CAShapeLayer()
    private let label = NSTextField(labelWithString: "")

    private var progress: Double
    private var previousProgress: Double?
    private var accentColor: NSColor
    private var isCompact: Bool

    init(progress: Double, text: String, accentColor: NSColor, isCompact: Bool) {
        self.progress = progress
        self.accentColor = accentColor
        self.isCompact = isCompact
        super.init(frame: .zero)

        wantsLayer = true

        trackLayer.fillColor = nil
        layer?.addSublayer(trackLayer)

        progressLayer.fillColor = nil
        progressLayer.lineCap = .round
        layer?.addSublayer(progressLayer)

        label.textColor = .labelColor
        label.alignment = .center
        addSubview(label)
        label.center(in: self)

        updateBackingScale()
        update(progress: progress, text: text, accentColor: accentColor, isCompact: isCompact)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateBackingScale()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateBackingScale()
    }

    override func layout() {
        super.layout()
        let insetBounds = bounds.insetBy(dx: 2, dy: 2)
        let center = CGPoint(x: insetBounds.midX, y: insetBounds.midY)
        let radius = max(1, min(insetBounds.width, insetBounds.height) / 2)

        let path = CGMutablePath()
        path.addArc(
            center: center,
            radius: radius,
            startAngle: -.pi / 2,
            endAngle: .pi * 1.5,
            clockwise: false
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        trackLayer.frame = bounds
        trackLayer.path = path
        progressLayer.frame = bounds
        progressLayer.path = path
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    func update(progress: Double, text: String, accentColor: NSColor, isCompact: Bool) {
        self.progress = min(max(progress, 0), 1)
        self.accentColor = accentColor
        self.isCompact = isCompact

        let lineWidth: CGFloat = isCompact ? 2.2 : 2.5
        trackLayer.lineWidth = lineWidth
        progressLayer.lineWidth = lineWidth
        label.font = .monospacedDigitSystemFont(ofSize: isCompact ? 7.5 : 8, weight: .semibold)
        label.stringValue = text

        let newStrokeEnd = CGFloat(self.progress)
        let shouldAnimate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            && previousProgress != nil
            && previousProgress != self.progress
        previousProgress = self.progress

        if shouldAnimate {
            let animation = CABasicAnimation(keyPath: "strokeEnd")
            animation.fromValue = progressLayer.presentation()?.strokeEnd ?? progressLayer.strokeEnd
            animation.toValue = newStrokeEnd
            animation.duration = 0.22
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            progressLayer.strokeEnd = newStrokeEnd
            progressLayer.add(animation, forKey: "strokeEnd")
            CATransaction.commit()
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            progressLayer.strokeEnd = newStrokeEnd
            CATransaction.commit()
        }

        applyColors()
    }

    private func updateBackingScale() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        trackLayer.contentsScale = scale
        progressLayer.contentsScale = scale
        CATransaction.commit()
    }

    private func applyColors() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            trackLayer.strokeColor = NSColor.labelColor.withAlphaComponent(0.14).cgColor
            progressLayer.strokeColor = accentColor.cgColor
        }
        CATransaction.commit()
    }
}

typealias EdgeDockModuleCellModel = EdgeDockMockModule

extension EdgeDockMockModule {

    /// Projects a live `EdgeDockDashboardSnapshot` into Rail cell models for `enabledModules`.
    static func modules(
        from snapshot: EdgeDockDashboardSnapshot,
        enabledModules: [EdgeDockModuleKind],
        calendar: Calendar = .current
    ) -> [EdgeDockMockModule] {
        enabledModules.map { kind in
            module(for: kind, snapshot: snapshot, calendar: calendar)
        }
    }

    private static func module(
        for kind: EdgeDockModuleKind,
        snapshot: EdgeDockDashboardSnapshot,
        calendar: Calendar
    ) -> EdgeDockMockModule {
        switch kind {
        case .date:
            let day = calendar.component(.day, from: snapshot.date.today)
            let subtitle: String
            if let lunar = snapshot.date.lunarDate {
                subtitle = lunar.text
            } else {
                subtitle = DateFormatter(template: "EEE", calendar: calendar).string(from: snapshot.date.today)
            }
            return EdgeDockMockModule(
                id: kind.rawValue,
                kind: kind,
                title: "Date",
                badgeText: "\(day)",
                subtitle: subtitle,
                progress: nil,
                accentColor: .systemRed,
                sampleItems: [],
                supportsInput: false
            )

        case .tasks:
            let tasks = snapshot.tasks
            let overdueCount = tasks.overdueReminders.count
            let remainingCount = max(0, tasks.totalTodayCount - tasks.doneTodayCount)
            let subtitle: String
            if overdueCount > 0 {
                subtitle = "\(overdueCount) overdue"
            } else if remainingCount == 0 {
                subtitle = tasks.totalTodayCount == 0 ? "Clear" : "All done"
            } else {
                subtitle = "\(remainingCount) left"
            }
            return EdgeDockMockModule(
                id: kind.rawValue,
                kind: kind,
                title: "Tasks",
                badgeText: "\(tasks.doneTodayCount)/\(tasks.totalTodayCount)",
                subtitle: subtitle,
                progress: tasks.progress,
                accentColor: .systemBlue,
                sampleItems: [],
                supportsInput: true
            )

        case .events:
            let events = snapshot.events
            return EdgeDockMockModule(
                id: kind.rawValue,
                kind: kind,
                title: "Events",
                badgeText: "\(events.remainingTodayCount)",
                subtitle: events.nextEventCountdownText ?? "Free",
                progress: nil,
                accentColor: .systemOrange,
                sampleItems: [],
                supportsInput: false
            )

        case .inbox:
            let count = snapshot.inbox.pendingCount
            let subtitle = switch count {
            case 0: Strings.Inbox.empty
            case 1: Strings.Inbox.oneItem
            default: Strings.Inbox.itemCount(count)
            }
            return EdgeDockMockModule(
                id: kind.rawValue,
                kind: kind,
                title: Strings.Inbox.title,
                badgeText: "\(count)",
                subtitle: subtitle,
                progress: nil,
                accentColor: .systemPurple,
                sampleItems: [],
                supportsInput: true
            )

        case .quickAdd:
            return EdgeDockMockModule(
                id: kind.rawValue,
                kind: kind,
                title: "Quick Add",
                badgeText: "+",
                subtitle: "Quick",
                progress: nil,
                accentColor: .systemGreen,
                sampleItems: [],
                supportsInput: true
            )
        }
    }
}
