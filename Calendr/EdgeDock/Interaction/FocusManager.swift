import AppKit

/// Manages the keyboard session independently of panel visibility and pointer hover.
final class FocusManager {
    private let workspace = NSWorkspace.shared
    private var previousApplication: NSRunningApplication?
    private var isRequestingFocus = false

    func requestBubbleFocus(panel: BubblePanel, responder: NSResponder) {
        guard panel.isVisible, !isRequestingFocus else { return }
        isRequestingFocus = true
        defer { isRequestingFocus = false }

        if panel.isKeyWindow {
            let editor = (responder as? NSControl)?.currentEditor()
            if responder !== panel.firstResponder, editor !== panel.firstResponder {
                panel.makeFirstResponder(responder)
            }
            return
        }

        let frontmost = workspace.frontmostApplication
        previousApplication = frontmost.flatMap { isOwnApplication($0) ? nil : $0 }
        panel.activateForTextInput(responder: responder)
        if !panel.isKeyWindow {
            bubbleDidResignKey(panel: panel)
        }
    }

    func resignBubbleFocus(panel: BubblePanel, restorePreviousApp: Bool) {
        let wasKey = panel.isKeyWindow
        let previous = previousApplication
        bubbleDidResignKey(panel: panel)
        if wasKey {
            // Ordering a key window out releases AppKit's non-activating keyboard focus.
            panel.orderOut(nil)
        }

        if restorePreviousApp, wasKey,
           let previous, !previous.isTerminated,
           let frontmost = workspace.frontmostApplication, isOwnApplication(frontmost) {
            previous.activate(options: [])
        }
    }

    func bubbleDidResignKey(panel: BubblePanel) {
        previousApplication = nil
        panel.resignKeyFocus()
    }

    private func isOwnApplication(_ app: NSRunningApplication) -> Bool {
        if let identifier = Bundle.main.bundleIdentifier {
            return app.bundleIdentifier == identifier
        }
        return app.processIdentifier == ProcessInfo.processInfo.processIdentifier
    }
}
