//
//  PeekPanel.swift
//  Calendr
//
//  Created for Margin Edge Dock (Phase 1).
//  Public macOS APIs only.
//

import AppKit

/// Edge handle panel (`~10pt` wide) that sits at the screen edge in Auto-Hide mode
/// and wakes the Rail when the pointer enters the handle zone.
final class PeekPanel: EdgeDockPanel {

    /// Active handle bounds in the panel's Top-Left window coordinate space,
    /// used to keep transparent margins from visually leaking or intercepting events.
    private(set) var handleRectInWindow: CGRect = .zero

    init(contentRect: CGRect = .zero, hasShadow: Bool = false) {
        super.init(
            contentRect: contentRect,
            material: .hudWindow,
            hasShadow: hasShadow,
            allowsKeyFocus: false
        )
    }

    /// Updates the peek handle shape and its active hit/visual bounds inside the panel.
    func updateHandleShape(
        path: CGPath,
        strokePath: CGPath? = nil,
        handleRectInWindow: CGRect,
        size: CGSize,
        scale: CGFloat
    ) {
        self.handleRectInWindow = handleRectInWindow
        applyShape(path: path, strokePath: strokePath, size: size, scale: scale)
    }
}
