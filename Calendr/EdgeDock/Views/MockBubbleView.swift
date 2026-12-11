//
//  MockBubbleView.swift
//  Calendr
//
//  Created for Margin Edge Dock (Phase 1).
//  Public macOS APIs only.
//

import AppKit

/// Phase 1 Bubble content view displaying the active mock module's details
/// and an editable `NSTextField` when `supportsInput` is true to verify
/// non-activating panel keyboard focus.
final class MockBubbleView: EdgeDockFlippedView, NSTextFieldDelegate {

    var onFocusRequest: ((NSResponder) -> Void)?
    var onSubmit: ((String) -> Void)?
    var onEscape: (() -> Void)?

    private(set) var module: EdgeDockMockModule
    private var submittedItems: [String] = []

    private let rootStack = NSStackView(.vertical)
    private let headerStack = NSStackView(.horizontal)
    private let accentDot = EdgeDockFlippedView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let badgeLabel = NSTextField(labelWithString: "")
    private let separator = NSBox()
    private let itemsStack = NSStackView(.vertical)
    private let inputField = EdgeDockFocusableTextField()

    init(module: EdgeDockMockModule = EdgeDockMockModule.phase1MockModules[0]) {
        self.module = module
        super.init(frame: .zero)
        setupView()
        configure(with: module)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Exposes the input field so a caller can focus it directly when opening an input module.
    var textInputResponder: NSResponder? {
        module.supportsInput ? inputField : nil
    }

    /// Updates the bubble to display `module`.
    func configure(with module: EdgeDockMockModule) {
        if self.module.id != module.id {
            submittedItems.removeAll()
            inputField.stringValue = ""
        }
        self.module = module

        accentDot.layer?.backgroundColor = module.accentColor.cgColor
        titleLabel.stringValue = module.title
        subtitleLabel.stringValue = module.subtitle
        badgeLabel.stringValue = module.badgeText
        badgeLabel.isHidden = module.badgeText.isEmpty

        inputField.isHidden = !module.supportsInput
        inputField.placeholderString = module.kind == .tasks
            ? "Filter or add mock task..."
            : "Type to test non-activating focus..."

        rebuildItems()
    }

    // MARK: - NSTextFieldDelegate

    func controlTextDidBeginEditing(_ obj: Notification) {
        onFocusRequest?(inputField)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            let trimmed = inputField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return true }
            submittedItems.append(trimmed)
            inputField.stringValue = ""
            rebuildItems()
            onSubmit?(trimmed)
            return true
        }

        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            onEscape?()
            return true
        }

        return false
    }

    // MARK: - Layout

    private func setupView() {
        _ = rootStack
            .with(alignment: .leading)
            .with(distribution: .fill)
            .with(spacing: 10)
            .with(insets: NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16))

        addSubview(rootStack)
        rootStack.edges(equalTo: self)

        accentDot.wantsLayer = true
        accentDot.layer?.cornerRadius = 4
        accentDot.size(equalTo: CGSize(width: 8, height: 8))

        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        titleLabel.textColor = .labelColor

        subtitleLabel.font = .systemFont(ofSize: 11, weight: .regular)
        subtitleLabel.textColor = .secondaryLabelColor

        badgeLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        badgeLabel.textColor = .secondaryLabelColor
        badgeLabel.alignment = .right

        let titleColumn = NSStackView(.vertical)
            .with(alignment: .leading)
            .with(spacing: 1)
        titleColumn.addArrangedSubview(titleLabel)
        titleColumn.addArrangedSubview(subtitleLabel)

        _ = headerStack
            .with(alignment: .centerY)
            .with(spacing: 8)
        headerStack.addArrangedSubview(accentDot)
        headerStack.addArrangedSubview(titleColumn)
        headerStack.addArrangedSubview(NSView())
        headerStack.addArrangedSubview(badgeLabel)

        separator.boxType = .separator

        _ = itemsStack
            .with(alignment: .leading)
            .with(spacing: 6)

        inputField.delegate = self
        inputField.bezelStyle = .roundedBezel
        inputField.font = .systemFont(ofSize: 12)
        inputField.focusRingType = .default
        inputField.onMouseDownFocusRequest = { [weak self] responder in
            self?.onFocusRequest?(responder)
        }

        rootStack.addArrangedSubview(headerStack)
        rootStack.addArrangedSubview(separator)
        rootStack.addArrangedSubview(itemsStack)
        rootStack.addArrangedSubview(inputField)

        headerStack.width(equalTo: rootStack.widthAnchor, constant: -32)
        separator.width(equalTo: rootStack.widthAnchor, constant: -32)
        itemsStack.width(equalTo: rootStack.widthAnchor, constant: -32)
        inputField.width(equalTo: rootStack.widthAnchor, constant: -32)
    }

    private func rebuildItems() {
        itemsStack.arrangedSubviews.forEach {
            itemsStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        let allItems = module.sampleItems + submittedItems
        for item in allItems {
            let row = NSTextField(wrappingLabelWithString: item)
            row.font = .systemFont(ofSize: 12)
            row.textColor = .labelColor
            row.isSelectable = false
            itemsStack.addArrangedSubview(row)
        }
    }
}

/// `NSTextField` subclass that notifies `BubblePanel` before `mouseDown` so the
/// non-activating panel can become key and focus the field without activating `NSApp`.
private final class EdgeDockFocusableTextField: NSTextField {

    var onMouseDownFocusRequest: ((NSResponder) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        onMouseDownFocusRequest?(self)
        super.mouseDown(with: event)
    }
}
