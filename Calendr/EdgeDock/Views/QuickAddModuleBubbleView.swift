//
//  QuickAddModuleBubbleView.swift
//  Calendr
//
//  Created for Margin Edge Dock (Phase 3).
//  Public macOS APIs only.
//

import AppKit

/// Compact non-activating Quick Add surface supporting Reminder / Event switching,
/// Today / Tomorrow quick date selection, inline submission, and opening the full editor.
final class QuickAddModuleBubbleView: EdgeDockFlippedView, NSTextFieldDelegate {

    var onFocusRequest: ((NSResponder) -> Void)?
    var onEscape: (() -> Void)?
    var onQuickCreateReminder: ((String, Date) -> Void)?
    var onQuickCreateEvent: ((String, Date) -> Void)?
    var onOpenFullEditor: ((CalendarEntityType, Date, String) -> Void)?
    var onOpenQuickCapture: (() -> Void)?

    private var referenceDate: Date = Date()
    private var calendar: Calendar = .current

    private let rootStack = NSStackView(.vertical)
    private let titleLabel = NSTextField(labelWithString: "Quick Add")
    private let kindSwitch = NSSegmentedControl(labels: ["Reminder", "Event"], trackingMode: .selectOne, target: nil, action: nil)
    private let separator = EdgeDockBubbleUI.makeSeparator()
    private let inputField = EdgeDockBubbleTextField()
    private let dateChipSwitch = NSSegmentedControl(labels: [Strings.Formatter.Date.today, "Tomorrow"], trackingMode: .selectOne, target: nil, action: nil)
    private let addButton = EdgeDockBubbleUI.makePillButton(title: "Add", fontSize: 11.5, weight: .semibold)
    private let fullEditorButton = EdgeDockBubbleUI.makePillButton(title: "Open Full Editor…", fontSize: 11, weight: .regular)
    private let quickCaptureButton = EdgeDockBubbleUI.makePillButton(title: Strings.Inbox.quickCapture, fontSize: 11, weight: .regular)

    var textInputResponder: NSResponder? { inputField }

    private var isReminderSelected: Bool {
        kindSwitch.selectedSegment == 0
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupView()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyAppearance()
    }

    func preferredContentHeight(maxHeight: CGFloat) -> CGFloat {
        EdgeDockBubbleUI.preferredContentHeight(for: self, maxHeight: maxHeight)
    }

    func configure(referenceDate: Date = Date(), calendar: Calendar = .current) {
        self.referenceDate = referenceDate
        self.calendar = calendar
        applyAppearance()
        invalidateIntrinsicContentSize()
    }

    // MARK: - NSTextFieldDelegate

    func controlTextDidBeginEditing(_ obj: Notification) {
        onFocusRequest?(inputField)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            submitCurrentInput()
            return true
        }

        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            onEscape?()
            return true
        }

        return false
    }

    // MARK: - Setup

    private func setupView() {
        wantsLayer = true
        clipsToBounds = true

        _ = rootStack
            .with(alignment: .leading)
            .with(distribution: .fill)
            .with(spacing: 10)
            .with(insets: NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16))

        addSubview(rootStack)
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        let bottomConstraint = rootStack.bottomAnchor.constraint(equalTo: bottomAnchor)
        bottomConstraint.priority = .defaultHigh
        NSLayoutConstraint.activate([
            rootStack.topAnchor.constraint(equalTo: topAnchor),
            rootStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            rootStack.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomConstraint
        ])

        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        titleLabel.textColor = .labelColor

        kindSwitch.selectedSegment = 0
        kindSwitch.controlSize = .small
        kindSwitch.refusesFirstResponder = true
        kindSwitch.target = self
        kindSwitch.action = #selector(handleKindChanged)

        let headerRow = NSStackView(views: [titleLabel, NSView(), kindSwitch])
            .with(alignment: .centerY)

        inputField.delegate = self
        inputField.bezelStyle = .roundedBezel
        inputField.font = .systemFont(ofSize: 12)
        inputField.focusRingType = .default
        inputField.drawsBackground = true
        inputField.onMouseDownFocusRequest = { [weak self] responder in
            self?.onFocusRequest?(responder)
        }

        dateChipSwitch.selectedSegment = 0
        dateChipSwitch.controlSize = .small
        dateChipSwitch.refusesFirstResponder = true

        addButton.target = self
        addButton.action = #selector(handleAdd)

        let controlsRow = NSStackView(views: [dateChipSwitch, NSView(), addButton])
            .with(alignment: .centerY)

        fullEditorButton.isBordered = false
        fullEditorButton.target = self
        fullEditorButton.action = #selector(handleOpenFullEditor)

        quickCaptureButton.target = self
        quickCaptureButton.action = #selector(handleOpenQuickCapture)
        let footerRow = NSStackView(views: [fullEditorButton, quickCaptureButton])
            .with(alignment: .centerY)

        rootStack.addArrangedSubview(headerRow)
        rootStack.addArrangedSubview(separator)
        rootStack.addArrangedSubview(inputField)
        rootStack.addArrangedSubview(controlsRow)
        rootStack.addArrangedSubview(footerRow)

        headerRow.width(equalTo: rootStack.widthAnchor, constant: -32)
        separator.width(equalTo: rootStack.widthAnchor, constant: -32)
        inputField.width(equalTo: rootStack.widthAnchor, constant: -32)
        controlsRow.width(equalTo: rootStack.widthAnchor, constant: -32)

        updatePlaceholder()
        applyAppearance()
    }

    private func updatePlaceholder() {
        inputField.placeholderString = isReminderSelected ? "New reminder title…" : "New event title…"
        applyAppearance()
    }

    private func targetDate() -> Date {
        let dayStart = calendar.startOfDay(for: referenceDate)
        if dateChipSwitch.selectedSegment == 1 {
            return calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
        }
        return referenceDate
    }

    private func submitCurrentInput() {
        let trimmed = inputField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        inputField.stringValue = ""
        let date = targetDate()
        if isReminderSelected {
            onQuickCreateReminder?(trimmed, date)
        } else {
            onQuickCreateEvent?(trimmed, date)
        }
    }

    private func applyAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            EdgeDockBubbleUI.applySeparatorColor(separator, isDark: isDark)
            inputField.applyBubbleAppearance(isDark: isDark)
        }
    }

    // MARK: - Actions

    @objc private func handleKindChanged() {
        updatePlaceholder()
    }

    @objc private func handleAdd() {
        submitCurrentInput()
    }

    @objc private func handleOpenFullEditor() {
        let title = inputField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        onOpenFullEditor?(isReminderSelected ? .reminder : .event, targetDate(), title)
    }

    @objc private func handleOpenQuickCapture() {
        onOpenQuickCapture?()
    }
}
