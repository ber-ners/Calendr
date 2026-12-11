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

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateHighlightAppearance()
    }

    /// Updates cell content, density, and hover/selection state.
    func apply(
        module: EdgeDockMockModule,
        isHovered: Bool,
        isSelected: Bool,
        isCompact: Bool
    ) {
        let kindChanged = self.module.kind != module.kind
        self.module = module
        self.isHovered = isHovered
        self.isSelected = isSelected
        self.isCompact = isCompact

        heightConstraint?.constant = isCompact
            ? EdgeDockCellMetrics.compactHeight
            : EdgeDockCellMetrics.standardHeight

        titleLabel.stringValue = module.title
        subtitleLabel.stringValue = module.subtitle
        subtitleLabel.isHidden = isCompact || module.kind == .tasks || module.kind == .quickAdd

        if kindChanged || indicatorContainer.subviews.isEmpty {
            rebuildIndicator(for: module)
        } else {
            updateIndicator(for: module)
        }

        updateHighlightAppearance()
    }

    private func setupView() {
        translatesAutoresizingMaskIntoConstraints = false
        heightConstraint = heightAnchor.constraint(equalToConstant: EdgeDockCellMetrics.standardHeight)
        heightConstraint?.isActive = true

        highlightView.wantsLayer = true
        highlightView.layer?.cornerRadius = EdgeDockCellMetrics.cornerRadius
        addSubview(highlightView)
        highlightView.top(equalTo: topAnchor, constant: 2)
        highlightView.bottom(equalTo: bottomAnchor, constant: -2)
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
        indicatorContainer.size(equalTo: CGSize(width: 28, height: 28))

        titleLabel.font = .systemFont(ofSize: 10, weight: .medium)
        titleLabel.textColor = .labelColor
        titleLabel.alignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail

        subtitleLabel.font = .systemFont(ofSize: 9, weight: .regular)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.alignment = .center
        subtitleLabel.lineBreakMode = .byTruncatingTail

        contentStack.addArrangedSubview(indicatorContainer)
        contentStack.addArrangedSubview(titleLabel)
        contentStack.addArrangedSubview(subtitleLabel)
    }

    private func rebuildIndicator(for module: EdgeDockMockModule) {
        indicatorContainer.subviews.forEach { $0.removeFromSuperview() }
        ringView = nil

        switch module.kind {
        case .date:
            let badge = makeRoundedBadge(
                text: module.badgeText,
                font: .monospacedDigitSystemFont(ofSize: 13, weight: .bold),
                textColor: .white,
                backgroundColor: module.accentColor
            )
            indicatorContainer.addSubview(badge)
            badge.edges(equalTo: indicatorContainer)

        case .tasks:
            let ring = EdgeDockProgressRingView(
                progress: module.progress ?? 0,
                text: module.badgeText,
                accentColor: module.accentColor
            )
            ringView = ring
            indicatorContainer.addSubview(ring)
            ring.edges(equalTo: indicatorContainer)

        case .events:
            let badge = makeRoundedBadge(
                text: module.badgeText,
                font: .monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
                textColor: module.accentColor,
                backgroundColor: module.accentColor.withAlphaComponent(0.16)
            )
            indicatorContainer.addSubview(badge)
            badge.edges(equalTo: indicatorContainer)

        case .inbox:
            let iconView = makeSymbolBadge(
                symbolName: "tray.fill",
                accessibilityDescription: module.title,
                tintColor: module.accentColor,
                badgeText: module.badgeText
            )
            indicatorContainer.addSubview(iconView)
            iconView.edges(equalTo: indicatorContainer)

        case .quickAdd:
            let plusView = makeSymbolBadge(
                symbolName: "plus",
                accessibilityDescription: module.title,
                tintColor: module.accentColor,
                badgeText: nil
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
                accentColor: module.accentColor
            )
        } else {
            rebuildIndicator(for: module)
        }
    }

    private func updateHighlightAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let color: NSColor
            if isSelected {
                color = module.accentColor.withAlphaComponent(0.22)
            } else if isHovered {
                color = NSColor.labelColor.withAlphaComponent(0.10)
            } else {
                color = .clear
            }
            highlightView.layer?.backgroundColor = color.cgColor
        }
    }

    private func makeRoundedBadge(
        text: String,
        font: NSFont,
        textColor: NSColor,
        backgroundColor: NSColor
    ) -> NSView {
        let container = EdgeDockFlippedView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 8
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
        badgeText: String?
    ) -> NSView {
        let container = EdgeDockFlippedView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 14
        container.layer?.backgroundColor = tintColor.withAlphaComponent(0.16).cgColor

        let imageView = NSImageView()
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        imageView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityDescription)?
            .withSymbolConfiguration(config)
        imageView.contentTintColor = tintColor
        container.addSubview(imageView)
        imageView.center(in: container)

        if let badgeText, !badgeText.isEmpty {
            let pill = NSTextField(labelWithString: badgeText)
            pill.font = .monospacedDigitSystemFont(ofSize: 8, weight: .bold)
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
    private var accentColor: NSColor

    init(progress: Double, text: String, accentColor: NSColor) {
        self.progress = progress
        self.accentColor = accentColor
        super.init(frame: .zero)

        wantsLayer = true

        trackLayer.fillColor = nil
        trackLayer.lineWidth = 2.5
        layer?.addSublayer(trackLayer)

        progressLayer.fillColor = nil
        progressLayer.lineWidth = 2.5
        progressLayer.lineCap = .round
        layer?.addSublayer(progressLayer)

        label.font = .monospacedDigitSystemFont(ofSize: 8, weight: .semibold)
        label.textColor = .labelColor
        label.alignment = .center
        addSubview(label)
        label.center(in: self)

        update(progress: progress, text: text, accentColor: accentColor)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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

        trackLayer.frame = bounds
        trackLayer.path = path
        progressLayer.frame = bounds
        progressLayer.path = path
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    func update(progress: Double, text: String, accentColor: NSColor) {
        self.progress = min(max(progress, 0), 1)
        self.accentColor = accentColor
        label.stringValue = text
        progressLayer.strokeEnd = CGFloat(self.progress)
        applyColors()
    }

    private func applyColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            trackLayer.strokeColor = NSColor.labelColor.withAlphaComponent(0.14).cgColor
            progressLayer.strokeColor = accentColor.cgColor
        }
    }
}
