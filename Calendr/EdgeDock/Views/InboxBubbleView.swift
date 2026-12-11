//
//  InboxBubbleView.swift
//  Calendr
//
//  Created for Margin Edge Dock (Phase 4).
//  Public macOS APIs only.
//

import AppKit

/// Self-contained display model for `InboxBubbleView` rows.
struct InboxRowModel: Equatable, Identifiable {
    let id: UUID
    let text: String
    let detectedURLs: [URL]
    let tags: [String]
    let createdAt: Date
    let isArchived: Bool
}

typealias InboxDisplayItem = InboxRowModel

/// Non-activating `NSSearchField` that requests panel key focus on mouse down.
private final class EdgeDockBubbleSearchField: NSSearchField {

    var onMouseDownFocusRequest: ((NSResponder) -> Void)?

    override var needsPanelToBecomeKey: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        onMouseDownFocusRequest?(self)
        super.mouseDown(with: event)
    }

    func applyBubbleAppearance(isDark: Bool) {
        textColor = .labelColor
        backgroundColor = isDark
            ? NSColor.white.withAlphaComponent(0.08)
            : NSColor.black.withAlphaComponent(0.05)
    }
}

/// Edge Dock `.inbox` module bubble view displaying local Quick Capture items,
/// search filtering, inline editing, URL/tag chips, and conversion actions.
final class InboxBubbleView: EdgeDockFlippedView, NSTextFieldDelegate, NSSearchFieldDelegate {

    var onFocusRequest: ((NSResponder) -> Void)?
    var onEscape: (() -> Void)?
    var onSearchQueryChange: ((String) -> Void)?
    var onAddItem: ((String) -> Void)?
    var onUpdateItem: ((UUID, String) -> Void)?
    var onConvertToReminder: ((UUID) -> Void)?
    var onConvertToEvent: ((UUID) -> Void)?
    var onArchiveItem: ((UUID) -> Void)?
    var onDeleteItem: ((UUID) -> Void)?

    var textInputResponder: NSResponder? { quickAddField }

    private var items: [InboxRowModel] = []
    private var editingItemID: UUID?

    private let rootStack = NSStackView(.vertical)
    private let titleLabel = NSTextField(labelWithString: "Inbox")
    private let pendingBadge = EdgeDockBubbleUI.makeHeaderBadge(text: "0")
    private let searchField = EdgeDockBubbleSearchField()
    private let separator = EdgeDockBubbleUI.makeSeparator()

    private let listDocumentView = EdgeDockFlippedView()
    private let itemsStack = NSStackView(.vertical)
    private lazy var scrollContainer = EdgeDockBubbleUI.makeScrollContainer(documentView: listDocumentView, maxHeight: 236)
    private let quickAddField = EdgeDockBubbleTextField()

    private let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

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

    func configure(items: [InboxRowModel], totalPendingCount: Int) {
        self.items = items
        if let editingItemID, !items.contains(where: { $0.id == editingItemID }) {
            self.editingItemID = nil
        }

        pendingBadge.stringValue = "\(max(0, totalPendingCount))"
        rebuildRows()
        applyAppearance()
        invalidateIntrinsicContentSize()
    }

    // MARK: - NSTextFieldDelegate & NSSearchFieldDelegate

    func controlTextDidBeginEditing(_ obj: Notification) {
        guard let control = obj.object as? NSResponder else { return }
        onFocusRequest?(control)
    }

    func controlTextDidChange(_ obj: Notification) {
        guard let control = obj.object as? NSControl else { return }
        if control === searchField {
            onSearchQueryChange?(searchField.stringValue)
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if control === quickAddField {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                let trimmed = quickAddField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return true }
                quickAddField.stringValue = ""
                onAddItem?(trimmed)
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                onEscape?()
                return true
            }
            return false
        }

        if control === searchField {
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                if !searchField.stringValue.isEmpty {
                    searchField.stringValue = ""
                    onSearchQueryChange?("")
                } else {
                    onEscape?()
                }
                return true
            }
            return false
        }

        if let editingID = editingItemID, let field = control as? EdgeDockBubbleTextField, field.tag == editingID.hashValue {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                let trimmed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                editingItemID = nil
                if !trimmed.isEmpty {
                    onUpdateItem?(editingID, trimmed)
                }
                rebuildRows()
                applyAppearance()
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                editingItemID = nil
                rebuildRows()
                applyAppearance()
                return true
            }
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
            .with(spacing: 8)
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
        let headerRow = NSStackView(views: [titleLabel, NSView(), pendingBadge])
            .with(alignment: .centerY)

        searchField.delegate = self
        searchField.controlSize = .small
        searchField.font = .systemFont(ofSize: 12)
        searchField.placeholderString = "Search Inbox..."
        searchField.focusRingType = .default
        searchField.sendsSearchStringImmediately = true
        searchField.onMouseDownFocusRequest = { [weak self] responder in
            self?.onFocusRequest?(responder)
        }

        _ = itemsStack
            .with(alignment: .leading)
            .with(distribution: .fill)
            .with(spacing: 6)

        listDocumentView.translatesAutoresizingMaskIntoConstraints = false
        listDocumentView.addSubview(itemsStack)
        itemsStack.edges(equalTo: listDocumentView)

        quickAddField.delegate = self
        quickAddField.bezelStyle = .roundedBezel
        quickAddField.font = .systemFont(ofSize: 12)
        quickAddField.focusRingType = .default
        quickAddField.drawsBackground = true
        quickAddField.placeholderString = "Quick capture to Inbox..."
        quickAddField.onMouseDownFocusRequest = { [weak self] responder in
            self?.onFocusRequest?(responder)
        }

        rootStack.addArrangedSubview(headerRow)
        rootStack.addArrangedSubview(searchField)
        rootStack.addArrangedSubview(separator)
        rootStack.addArrangedSubview(scrollContainer.scrollView)
        rootStack.addArrangedSubview(quickAddField)

        headerRow.width(equalTo: rootStack.widthAnchor, constant: -32)
        searchField.width(equalTo: rootStack.widthAnchor, constant: -32)
        separator.width(equalTo: rootStack.widthAnchor, constant: -32)
        scrollContainer.scrollView.width(equalTo: rootStack.widthAnchor, constant: -32)
        listDocumentView.width(equalTo: scrollContainer.scrollView.widthAnchor)
        quickAddField.width(equalTo: rootStack.widthAnchor, constant: -32)

        rebuildRows()
        applyAppearance()
    }

    private func rebuildRows() {
        itemsStack.arrangedSubviews.forEach {
            itemsStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        if items.isEmpty {
            let emptyLabel = NSTextField(wrappingLabelWithString: "No captures yet — press shortcut or type below")
            emptyLabel.font = .systemFont(ofSize: 11.5)
            emptyLabel.textColor = .tertiaryLabelColor
            emptyLabel.alignment = .center
            itemsStack.addArrangedSubview(emptyLabel)
            emptyLabel.width(equalTo: itemsStack.widthAnchor)
            scrollContainer.heightConstraint.constant = 48
            return
        }

        for (index, item) in items.enumerated() {
            let row = makeItemRow(for: item, index: index)
            itemsStack.addArrangedSubview(row)
            row.width(equalTo: itemsStack.widthAnchor)
        }

        itemsStack.layoutSubtreeIfNeeded()
        let contentHeight = ceil(itemsStack.fittingSize.height)
        scrollContainer.heightConstraint.constant = min(max(contentHeight, 44), 236)
    }

    private func makeItemRow(for item: InboxRowModel, index: Int) -> NSView {
        let card = EdgeDockFlippedView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 8

        let rowStack = NSStackView(.vertical)
            .with(alignment: .leading)
            .with(spacing: 5)
            .with(insets: NSEdgeInsets(top: 7, left: 9, bottom: 7, right: 9))

        card.addSubview(rowStack)
        rowStack.edges(equalTo: card)

        if editingItemID == item.id {
            let editField = EdgeDockBubbleTextField()
            editField.delegate = self
            editField.bezelStyle = .roundedBezel
            editField.font = .systemFont(ofSize: 12)
            editField.drawsBackground = true
            editField.stringValue = item.text
            editField.tag = item.id.hashValue
            editField.onMouseDownFocusRequest = { [weak self] responder in
                self?.onFocusRequest?(responder)
            }
            rowStack.addArrangedSubview(editField)
            editField.width(equalTo: rowStack.widthAnchor, constant: -18)

            DispatchQueue.main.async { [weak self, weak editField] in
                guard let self, let editField else { return }
                self.onFocusRequest?(editField)
            }
        } else {
            let textLabel = NSTextField(wrappingLabelWithString: item.text)
            textLabel.font = .systemFont(ofSize: 12, weight: .regular)
            textLabel.textColor = item.isArchived ? .secondaryLabelColor : .labelColor
            textLabel.setContentCompressionResistancePriority(.required, for: .vertical)

            let doubleClick = NSClickGestureRecognizer(target: self, action: #selector(handleDoubleClickRow(_:)))
            doubleClick.numberOfClicksRequired = 2
            textLabel.addGestureRecognizer(doubleClick)
            textLabel.tag = index

            rowStack.addArrangedSubview(textLabel)
            textLabel.width(equalTo: rowStack.widthAnchor, constant: -18)
        }

        if !item.detectedURLs.isEmpty || !item.tags.isEmpty {
            let metaRow = NSStackView(.horizontal)
                .with(alignment: .centerY)
                .with(spacing: 4)

            for url in item.detectedURLs.prefix(2) {
                let linkButton = EdgeDockBubbleUI.makePillButton(
                    title: url.host ?? url.absoluteString,
                    fontSize: 10,
                    weight: .medium
                )
                linkButton.image = NSImage(systemSymbolName: "link", accessibilityDescription: url.absoluteString)?
                    .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 9.5, weight: .medium))
                linkButton.imagePosition = .imageLeading
                linkButton.toolTip = url.absoluteString
                linkButton.identifier = NSUserInterfaceItemIdentifier(url.absoluteString)
                linkButton.target = self
                linkButton.action = #selector(handleOpenURL(_:))
                metaRow.addArrangedSubview(linkButton)
            }

            for tag in item.tags.prefix(3) {
                let badge = NSTextField(labelWithString: "#\(tag)")
                badge.font = .systemFont(ofSize: 10, weight: .medium)
                badge.textColor = .systemPurple
                metaRow.addArrangedSubview(badge)
            }

            metaRow.addArrangedSubview(NSView())
            rowStack.addArrangedSubview(metaRow)
            metaRow.width(equalTo: rowStack.widthAnchor, constant: -18)
        }

        let timeLabel = NSTextField(labelWithString: relativeFormatter.localizedString(for: item.createdAt, relativeTo: Date()))
        timeLabel.font = .systemFont(ofSize: 10)
        timeLabel.textColor = .tertiaryLabelColor

        let editButton = EdgeDockBubbleUI.makeSymbolButton(
            symbolName: "pencil",
            accessibilityDescription: "Edit",
            pointSize: 10.5
        )
        editButton.tag = index
        editButton.target = self
        editButton.action = #selector(handleEditButton(_:))

        let reminderButton = EdgeDockBubbleUI.makePillButton(title: "-> Task", fontSize: 10, weight: .medium)
        reminderButton.tag = index
        reminderButton.target = self
        reminderButton.action = #selector(handleConvertToReminder(_:))

        let eventButton = EdgeDockBubbleUI.makePillButton(title: "-> Event", fontSize: 10, weight: .medium)
        eventButton.tag = index
        eventButton.target = self
        eventButton.action = #selector(handleConvertToEvent(_:))

        let archiveButton = EdgeDockBubbleUI.makeSymbolButton(
            symbolName: item.isArchived ? "tray.and.arrow.up" : "archivebox",
            accessibilityDescription: "Archive",
            pointSize: 10.5
        )
        archiveButton.tag = index
        archiveButton.target = self
        archiveButton.action = #selector(handleArchiveItem(_:))

        let deleteButton = EdgeDockBubbleUI.makeSymbolButton(
            symbolName: "trash",
            accessibilityDescription: "Delete",
            pointSize: 10.5,
            tintColor: .systemRed.withAlphaComponent(0.85)
        )
        deleteButton.tag = index
        deleteButton.target = self
        deleteButton.action = #selector(handleDeleteItem(_:))

        let actionRow = NSStackView(views: [
            timeLabel,
            NSView(),
            editButton,
            reminderButton,
            eventButton,
            archiveButton,
            deleteButton
        ])
        .with(alignment: .centerY)
        .with(spacing: 4)

        rowStack.addArrangedSubview(actionRow)
        actionRow.width(equalTo: rowStack.widthAnchor, constant: -18)

        return card
    }

    private func applyAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            EdgeDockBubbleUI.applySeparatorColor(separator, isDark: isDark)
            searchField.applyBubbleAppearance(isDark: isDark)
            quickAddField.applyBubbleAppearance(isDark: isDark)

            let cardBackground = isDark
                ? NSColor.white.withAlphaComponent(0.06)
                : NSColor.black.withAlphaComponent(0.04)

            for view in itemsStack.arrangedSubviews {
                if view is EdgeDockFlippedView {
                    view.layer?.backgroundColor = cardBackground.cgColor
                }
                for subview in view.subviews {
                    if let stack = subview as? NSStackView {
                        for arranged in stack.arrangedSubviews {
                            if let field = arranged as? EdgeDockBubbleTextField {
                                field.applyBubbleAppearance(isDark: isDark)
                            }
                        }
                    }
                }
            }
        }
    }

    private func item(forTag tag: Int) -> InboxRowModel? {
        guard items.indices.contains(tag) else { return nil }
        return items[tag]
    }

    // MARK: - Actions

    @objc private func handleDoubleClickRow(_ gesture: NSClickGestureRecognizer) {
        guard let view = gesture.view, let item = item(forTag: view.tag) else { return }
        editingItemID = item.id
        rebuildRows()
        applyAppearance()
    }

    @objc private func handleEditButton(_ sender: NSButton) {
        guard let item = item(forTag: sender.tag) else { return }
        editingItemID = item.id
        rebuildRows()
        applyAppearance()
    }

    @objc private func handleOpenURL(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue, let url = URL(string: raw) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func handleConvertToReminder(_ sender: NSButton) {
        guard let item = item(forTag: sender.tag) else { return }
        onConvertToReminder?(item.id)
    }

    @objc private func handleConvertToEvent(_ sender: NSButton) {
        guard let item = item(forTag: sender.tag) else { return }
        onConvertToEvent?(item.id)
    }

    @objc private func handleArchiveItem(_ sender: NSButton) {
        guard let item = item(forTag: sender.tag) else { return }
        onArchiveItem?(item.id)
    }

    @objc private func handleDeleteItem(_ sender: NSButton) {
        guard let item = item(forTag: sender.tag) else { return }
        onDeleteItem?(item.id)
    }
}
