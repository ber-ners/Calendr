//
//  EdgeDockPanel.swift
//  Calendr
//
//  Created for Margin Edge Dock (Phase 1).
//  Public macOS APIs only.
//

import AppKit
import QuartzCore

/// Base `NSPanel` subclass for Margin's three-layer Edge Dock windows (`Peek`, `Rail`, `Bubble`).
///
/// Configured as a borderless, non-activating floating panel with transparent background,
/// Retina-sharp `CGPath` masking on `NSVisualEffectView`, and an appearance-adaptive
/// `CAShapeLayer` outline stroke.
class EdgeDockPanel: NSPanel {

    /// Controls whether this panel can become the key window (e.g., for text input in `BubblePanel`).
    var allowsKeyFocus: Bool

    /// Visual effect material applied to the panel's blurred backdrop.
    var effectMaterial: NSVisualEffectView.Material {
        get { visualEffectView.material }
        set { visualEffectView.material = newValue }
    }

    let visualEffectView: NSVisualEffectView
    let contentContainerView: NSView

    private let rootContainerView: EdgeDockRootContainerView

    override var canBecomeKey: Bool {
        allowsKeyFocus
    }

    override var canBecomeMain: Bool {
        false
    }

    init(
        contentRect: CGRect = .zero,
        material: NSVisualEffectView.Material = .hudWindow,
        hasShadow: Bool = true,
        allowsKeyFocus: Bool = false
    ) {
        self.allowsKeyFocus = allowsKeyFocus

        let effectView = NSVisualEffectView()
        effectView.state = .active
        effectView.material = material
        effectView.blendingMode = .behindWindow
        self.visualEffectView = effectView

        let container = EdgeDockFlippedView()
        self.contentContainerView = container

        let root = EdgeDockRootContainerView(
            visualEffectView: effectView,
            contentContainerView: container
        )
        self.rootContainerView = root

        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        self.hasShadow = hasShadow
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
        animationBehavior = .none
        hidesOnDeactivate = false
        isMovableByWindowBackground = false

        contentView = root
    }

    /// Applies a Top-Left coordinate `CGPath` mask and optional open/closed outline stroke at the given scale.
    func applyShape(path: CGPath, strokePath: CGPath? = nil, size: CGSize, scale: CGFloat) {
        let resolvedScale = scale > 0 ? scale : (screen?.backingScaleFactor ?? backingScaleFactor)
        visualEffectView.maskImage = flippedMaskImage(from: path, size: size, scale: resolvedScale)
        rootContainerView.updateStroke(path: strokePath ?? path)
        if hasShadow {
            invalidateShadow()
        }
    }

    /// Re-applies appearance-dependent stroke, inner rim, and shadow state.
    func refreshAppearance() {
        rootContainerView.refreshAppearance()
        visualEffectView.needsDisplay = true
        if hasShadow {
            invalidateShadow()
        }
    }

    /// Adjusts border/inner-rim contrast and shadow invalidation as the panel detaches into a floating capsule.
    func setFloatingAppearance(_ isFloating: Bool, floatingProgress: CGFloat) {
        let clampedProgress = max(0, min(1, floatingProgress.isFinite ? floatingProgress : 0))
        rootContainerView.setFloatingAppearance(isFloating, floatingProgress: clampedProgress)
        if hasShadow {
            invalidateShadow()
        }
    }

    /// Toggles mouse event passthrough for transparent margins and hidden/peek regions.
    func setMousePassthrough(_ passthrough: Bool) {
        ignoresMouseEvents = passthrough
    }

    /// Rasterizes a Top-Left coordinate `CGPath` into a Retina-sharp `NSImage` mask for `NSVisualEffectView`.
    func flippedMaskImage(from path: CGPath, size: CGSize, scale: CGFloat) -> NSImage {
        guard size.width > 0, size.height > 0 else {
            return NSImage(size: .zero)
        }

        let effectiveScale = max(scale, 1)
        let pixelWidth = max(1, Int(ceil(size.width * effectiveScale)))
        let pixelHeight = max(1, Int(ceil(size.height * effectiveScale)))

        guard let context = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return NSImage(size: size)
        }

        context.clear(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        context.translateBy(x: 0, y: CGFloat(pixelHeight))
        context.scaleBy(x: effectiveScale, y: -effectiveScale)
        context.addPath(path)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fillPath()

        guard let cgImage = context.makeImage() else {
            return NSImage(size: size)
        }

        return NSImage(cgImage: cgImage, size: size)
    }
}

/// Flipped `NSView` so subviews and `CAShapeLayer` paths share Top-Left coordinates.
class EdgeDockFlippedView: NSView {
    override var isFlipped: Bool { true }
}

private final class EdgeDockRootContainerView: EdgeDockFlippedView {

    private let visualEffectView: NSVisualEffectView
    private let contentContainerView: NSView
    private let strokeLayer = CAShapeLayer()
    private let innerRimLayer = CAShapeLayer()

    private var isFloatingAppearance = false
    private var floatingProgress: CGFloat = 0

    init(visualEffectView: NSVisualEffectView, contentContainerView: NSView) {
        self.visualEffectView = visualEffectView
        self.contentContainerView = contentContainerView
        super.init(frame: .zero)

        wantsLayer = true

        addSubview(visualEffectView)
        visualEffectView.edges(equalTo: self)

        addSubview(contentContainerView)
        contentContainerView.edges(equalTo: self)

        innerRimLayer.fillColor = nil
        innerRimLayer.lineWidth = 0.5
        innerRimLayer.lineCap = .round
        innerRimLayer.lineJoin = .round
        layer?.addSublayer(innerRimLayer)

        strokeLayer.fillColor = nil
        strokeLayer.lineWidth = 1
        strokeLayer.lineCap = .round
        strokeLayer.lineJoin = .round
        layer?.addSublayer(strokeLayer)

        updateBackingScale()
        updateStrokeAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        innerRimLayer.frame = bounds
        strokeLayer.frame = bounds
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateBackingScale()
        updateStrokeAppearance()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateBackingScale()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateStrokeAppearance()
        if window?.hasShadow == true {
            window?.invalidateShadow()
        }
    }

    func refreshAppearance() {
        updateBackingScale()
        updateStrokeAppearance()
    }

    func setFloatingAppearance(_ isFloating: Bool, floatingProgress: CGFloat) {
        self.isFloatingAppearance = isFloating
        self.floatingProgress = floatingProgress
        updateStrokeAppearance()
    }

    func updateStroke(path: CGPath?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        strokeLayer.path = path
        strokeLayer.isHidden = path == nil
        innerRimLayer.path = path
        innerRimLayer.isHidden = path == nil
        CATransaction.commit()
    }

    private func updateBackingScale() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        strokeLayer.contentsScale = scale
        innerRimLayer.contentsScale = scale
        CATransaction.commit()
    }

    private func updateStrokeAppearance() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let floatBoost = isFloatingAppearance ? max(0.25, floatingProgress) : floatingProgress
            let strokeColor = isDark
                ? NSColor.white.withAlphaComponent(0.16 + 0.06 * floatBoost)
                : NSColor.black.withAlphaComponent(0.12 + 0.05 * floatBoost)
            let rimColor = isDark
                ? NSColor.white.withAlphaComponent(0.06 + 0.04 * floatBoost)
                : NSColor.white.withAlphaComponent(0.28 + 0.08 * floatBoost)
            strokeLayer.strokeColor = strokeColor.cgColor
            strokeLayer.lineWidth = 1.0 + 0.25 * floatBoost
            innerRimLayer.strokeColor = rimColor.cgColor
        }
        CATransaction.commit()
    }
}
