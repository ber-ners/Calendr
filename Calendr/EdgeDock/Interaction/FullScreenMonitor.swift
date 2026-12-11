import AppKit

/// Samples the window list only while the display mode needs the full-screen heuristic.
final class FullScreenMonitor {
    struct Window {
        let bounds: CGRect
        let layer: Int
        let ownerPID: pid_t
    }

    var screen: (() -> NSScreen?)?
    var onSample: ((Bool) -> Void)?

    private var timer: Timer?

    var isPolling: Bool { timer?.isValid == true }

    deinit { timer?.invalidate() }

    func setMode(_ mode: EdgeDockMode) {
        guard mode == .alwaysExceptFullScreen else {
            stop()
            return
        }
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        guard isPolling else { return }
        onSample?(screen?().map(probe) ?? false)
    }

    /// Frames and window bounds must share the same coordinate space.
    static func isDisplayFullScreen(screenFrame: CGRect, visibleFrame: CGRect, windows: [Window], ownPID: pid_t) -> Bool {
        guard !screenFrame.isEmpty, visibleFrame == screenFrame else { return false }
        let tolerance: CGFloat = 1
        return windows.contains { window in
            window.ownerPID != ownPID && window.layer == 0
                && abs(window.bounds.minX - screenFrame.minX) <= tolerance
                && abs(window.bounds.minY - screenFrame.minY) <= tolerance
                && abs(window.bounds.maxX - screenFrame.maxX) <= tolerance
                && abs(window.bounds.maxY - screenFrame.maxY) <= tolerance
        }
    }
}

private func probe(_ screen: NSScreen) -> Bool {
    let frame = screen.frame
    let visibleFrame = screen.visibleFrame
    guard !frame.isEmpty, visibleFrame == frame, let primary = NSScreen.screens.first else { return false }
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]] ?? []
    let candidates = windows.compactMap { window -> FullScreenMonitor.Window? in
        guard let owner = window[kCGWindowOwnerPID as String] as? pid_t,
              let layer = window[kCGWindowLayer as String] as? Int,
              let dictionary = window[kCGWindowBounds as String] as? [String: Any],
              let bounds = CGRect(dictionaryRepresentation: dictionary as CFDictionary) else { return nil }
        return FullScreenMonitor.Window(bounds: bounds, layer: layer, ownerPID: owner)
    }
    // Window-list bounds are in global top-left coordinates, including displays above or left of the primary.
    return FullScreenMonitor.isDisplayFullScreen(
        screenFrame: ScreenPlacement.convertToTopLeft(frame, relativeTo: primary.frame),
        visibleFrame: ScreenPlacement.convertToTopLeft(visibleFrame, relativeTo: primary.frame),
        windows: candidates,
        ownPID: ProcessInfo.processInfo.processIdentifier
    )
}
