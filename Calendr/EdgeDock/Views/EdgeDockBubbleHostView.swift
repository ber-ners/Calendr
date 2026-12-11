//
//  EdgeDockBubbleHostView.swift
//  Calendr
//
//  Created for Margin Edge Dock (Phase 3).
//  Public macOS APIs only.
//

import AppKit

/// Unified container view for `BubblePanel` that switches between the Phase 3 module views
/// and forwards user intents without maintaining duplicate state caches.
final class EdgeDockBubbleHostView: EdgeDockFlippedView {

    var onFocusRequest: ((NSResponder) -> Void)?
    var onEscape: (() -> Void)?
    var onSelectDate: ((Date) -> Void)?
    var onOpenCalendarApp: (() -> Void)?
    var onToggleReminder: ((String, Bool) -> Void)?
    var onRescheduleReminder: ((String, Date, Bool) -> Void)?
    var onQuickCreateReminder: ((String, Date) -> Void)?
    var onQuickCreateEvent: ((String, Date) -> Void)?
    var onEditItem: ((EventModel) -> Void)?
    var onOpenEvent: ((EventModel) -> Void)?
    var onOpenPrivacySettings: ((CalendarEntityType) -> Void)?
    var onOpenFullEditor: ((CalendarEntityType, Date, String) -> Void)?

    private(set) var currentKind: EdgeDockModuleKind = .date
    private var latestSnapshot: EdgeDockDashboardSnapshot?

    private let dateView = DateModuleBubbleView()
    private let tasksView = TasksModuleBubbleView()
    private let eventsView = EventsModuleBubbleView()
    private let quickAddView = QuickAddModuleBubbleView()
    private let inboxPlaceholderView = EdgeDockBubblePlaceholderView(
        title: "Inbox",
        message: "Inbox unlocks in Phase 4"
    )

    var textInputResponder: NSResponder? {
        switch currentKind {
        case .tasks:
            return tasksView.textInputResponder
        case .quickAdd:
            return quickAddView.textInputResponder
        case .date, .events, .inbox:
            return nil
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupView()
        wireCallbacks()
        updateActiveSubview()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func preferredContentHeight(maxHeight: CGFloat) -> CGFloat {
        switch currentKind {
        case .date:
            return dateView.preferredContentHeight(maxHeight: maxHeight)
        case .tasks:
            return tasksView.preferredContentHeight(maxHeight: maxHeight)
        case .events:
            return eventsView.preferredContentHeight(maxHeight: maxHeight)
        case .quickAdd:
            return quickAddView.preferredContentHeight(maxHeight: maxHeight)
        case .inbox:
            return inboxPlaceholderView.preferredContentHeight(maxHeight: maxHeight)
        }
    }

    func configure(kind: EdgeDockModuleKind, snapshot: EdgeDockDashboardSnapshot?, calendar: Calendar = .current) {
        currentKind = kind
        latestSnapshot = snapshot

        updateActiveSubview()

        let referenceDate = snapshot?.date.today ?? Date()

        switch kind {
        case .date:
            if let snapshot {
                dateView.configure(with: snapshot.date, calendar: calendar)
            }
        case .tasks:
            if let snapshot {
                tasksView.configure(
                    with: snapshot.tasks,
                    hasReminderAccess: snapshot.authorization.hasReminderAccess,
                    referenceDate: referenceDate,
                    calendar: calendar
                )
            }
        case .events:
            if let snapshot {
                eventsView.configure(
                    with: snapshot.events,
                    hasCalendarAccess: snapshot.authorization.hasCalendarAccess,
                    calendar: calendar
                )
            }
        case .quickAdd:
            quickAddView.configure(referenceDate: referenceDate, calendar: calendar)
        case .inbox:
            break
        }

        invalidateIntrinsicContentSize()
    }

    // MARK: - Setup

    private func setupView() {
        wantsLayer = true
        clipsToBounds = true

        for child in [dateView, tasksView, eventsView, quickAddView, inboxPlaceholderView] {
            addSubview(child)
            child.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                child.topAnchor.constraint(equalTo: topAnchor),
                child.leadingAnchor.constraint(equalTo: leadingAnchor),
                child.trailingAnchor.constraint(equalTo: trailingAnchor),
                child.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor)
            ])
        }
    }

    private func wireCallbacks() {
        dateView.onSelectDate = { [weak self] date in
            self?.onSelectDate?(date)
        }
        dateView.onOpenCalendarApp = { [weak self] in
            self?.onOpenCalendarApp?()
        }

        tasksView.onFocusRequest = { [weak self] responder in
            self?.onFocusRequest?(responder)
        }
        tasksView.onEscape = { [weak self] in
            self?.onEscape?()
        }
        tasksView.onToggleReminder = { [weak self] id, complete in
            self?.onToggleReminder?(id, complete)
        }
        tasksView.onRescheduleReminder = { [weak self] id, date, isAllDay in
            self?.onRescheduleReminder?(id, date, isAllDay)
        }
        tasksView.onQuickCreateReminder = { [weak self] title in
            guard let self else { return }
            let targetDate = self.latestSnapshot?.date.today ?? Date()
            self.onQuickCreateReminder?(title, targetDate)
        }
        tasksView.onEditItem = { [weak self] event in
            self?.onEditItem?(event)
        }
        tasksView.onOpenPrivacySettings = { [weak self] entity in
            self?.onOpenPrivacySettings?(entity)
        }

        eventsView.onOpenEvent = { [weak self] event in
            self?.onOpenEvent?(event)
        }
        eventsView.onEditItem = { [weak self] event in
            self?.onEditItem?(event)
        }
        eventsView.onOpenPrivacySettings = { [weak self] entity in
            self?.onOpenPrivacySettings?(entity)
        }

        quickAddView.onFocusRequest = { [weak self] responder in
            self?.onFocusRequest?(responder)
        }
        quickAddView.onEscape = { [weak self] in
            self?.onEscape?()
        }
        quickAddView.onQuickCreateReminder = { [weak self] title, date in
            self?.onQuickCreateReminder?(title, date)
        }
        quickAddView.onQuickCreateEvent = { [weak self] title, date in
            self?.onQuickCreateEvent?(title, date)
        }
        quickAddView.onOpenFullEditor = { [weak self] entity, date, title in
            self?.onOpenFullEditor?(entity, date, title)
        }
    }

    private func updateActiveSubview() {
        dateView.isHidden = currentKind != .date
        tasksView.isHidden = currentKind != .tasks
        eventsView.isHidden = currentKind != .events
        quickAddView.isHidden = currentKind != .quickAdd
        inboxPlaceholderView.isHidden = currentKind != .inbox
    }
}

private final class EdgeDockBubblePlaceholderView: EdgeDockFlippedView {

    private let titleLabel = NSTextField(labelWithString: "")
    private let separator = EdgeDockBubbleUI.makeSeparator()
    private let messageLabel = NSTextField(wrappingLabelWithString: "")

    init(title: String, message: String) {
        super.init(frame: .zero)
        wantsLayer = true
        clipsToBounds = true

        titleLabel.stringValue = title
        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        titleLabel.textColor = .labelColor

        messageLabel.stringValue = message
        messageLabel.font = .systemFont(ofSize: 12)
        messageLabel.textColor = .secondaryLabelColor
        messageLabel.alignment = .center

        let stack = NSStackView(views: [titleLabel, separator, messageLabel])
            .with(orientation: .vertical)
            .with(alignment: .leading)
            .with(spacing: 10)
            .with(insets: NSEdgeInsets(top: 14, left: 16, bottom: 18, right: 16))

        addSubview(stack)
        stack.edges(equalTo: self)
        separator.width(equalTo: stack.widthAnchor, constant: -32)
        messageLabel.width(equalTo: stack.widthAnchor, constant: -32)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            EdgeDockBubbleUI.applySeparatorColor(separator, isDark: isDark)
        }
    }

    func preferredContentHeight(maxHeight: CGFloat) -> CGFloat {
        EdgeDockBubbleUI.preferredContentHeight(for: self, maxHeight: maxHeight)
    }
}
