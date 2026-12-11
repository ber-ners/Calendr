//
//  CalendarServiceProvider.swift
//  Calendr
//
//  Created by Paker on 31/12/20.
//

import RxSwift
import EventKit
import Sentry

enum CalendarEntityType {
    case event
    case reminder
}

enum EventDeletionScope: Equatable {
    case thisEvent
    case futureEvents
}

protocol CalendarServiceProviding {

    var changeObservable: Observable<Void> { get }

    func calendars() -> Single<[CalendarModel]>
    func calendars(forNew type: CalendarEntityType, includeAccountEmail: Bool) -> Single<[CalendarModel]>
    func defaultCalendar(forNew type: CalendarEntityType, includeAccountEmail: Bool) -> CalendarModel?
    func hasAccess(to entityType: CalendarEntityType) -> Bool
    func events(from start: Date, to end: Date, calendars: [String]) -> Single<[EventModel]>
    func calendarEvents(from start: Date, to end: Date, calendars: [String]) -> Single<[EventModel]>
    func dueAndOverdueReminders(on date: Date, calendars: [String]) -> Single<[EventModel]>
    func undatedIncompleteReminders(calendars: [String]) -> Single<[EventModel]>

    func createReminder(title: String, calendar: String, date: Date, isAllDay: Bool, notes: String?) -> Completable
    func updateReminder(
        id: String, title: String, calendar: String, date: Date?, isAllDay: Bool, notes: String?, updateDueDate: Bool
    ) -> Completable
    func createEvent(
        title: String,
        calendar: String,
        start: Date,
        end: Date,
        isAllDay: Bool,
        location: String?,
        url: URL?,
        notes: String?,
        alertOffset: TimeInterval?,
        timeZone: TimeZone
    ) -> Completable
    func updateEvent(
        id: String,
        eventIdentifier: String?,
        occurrenceDate: Date,
        originalStart: Date,
        title: String,
        calendar: String,
        start: Date,
        end: Date,
        isAllDay: Bool,
        location: String?,
        url: URL?,
        notes: String?,
        alertOffset: TimeInterval?,
        timeZone: TimeZone?,
        fields: Set<EventEditField>
    ) -> Completable
    func completeReminder(id: String, complete: Bool, allowLegacyRecovery: Bool) -> Completable
    func rescheduleReminder(
        id: String, to: Date, isAllDay: Bool, preserveCompletion: Bool, preserveAlarms: Bool
    ) -> Completable

    func changeEventStatus(id: String, date: Date, to: EventStatus) -> Completable
    func deleteEvent(id: String, date: Date, scope: EventDeletionScope) -> Completable

    @MainActor func requestAccess()
}

extension CalendarServiceProviding {
    func calendars(forNew type: CalendarEntityType) -> Single<[CalendarModel]> {
        calendars(forNew: type, includeAccountEmail: true)
    }

    func defaultCalendar(forNew type: CalendarEntityType) -> CalendarModel? {
        defaultCalendar(forNew: type, includeAccountEmail: true)
    }

    func completeReminder(id: String, complete: Bool) -> Completable {
        completeReminder(id: id, complete: complete, allowLegacyRecovery: true)
    }

    func rescheduleReminder(id: String, to date: Date, isAllDay: Bool) -> Completable {
        rescheduleReminder(id: id, to: date, isAllDay: isAllDay, preserveCompletion: false, preserveAlarms: false)
    }
}

// NOTE: make sure every public method responds on MainScheduler
class CalendarServiceProvider: CalendarServiceProviding {

    private let dateProvider: DateProviding
    private let workspace: WorkspaceServiceProviding
    private let localStorage: LocalStorageProvider
    private let notificationCenter: NotificationCenter

    private let store = EventStore()

    private let disposeBag = DisposeBag()
    private let writeScheduler = SerialDispatchQueueScheduler(qos: .userInteractive)

    private let changeObserver: AnyObserver<Void>
    let changeObservable: Observable<Void>

    init(
        dateProvider: DateProviding,
        workspace: WorkspaceServiceProviding,
        localStorage: LocalStorageProvider,
        notificationCenter: NotificationCenter
    ) {
        self.dateProvider = dateProvider
        self.workspace = workspace
        self.localStorage = localStorage
        self.notificationCenter = notificationCenter

        (changeObservable, changeObserver) = PublishSubject.pipe(on: MainScheduler.instance)
    }

    private func listenToStoreChanges() {

        let interval = Observable<Int>.interval(.seconds(60), scheduler: MainScheduler.instance).void()
        let eventStoreChanged = notificationCenter.rx.notification(.EKEventStoreChanged, object: store).void()

        Observable.merge(interval, eventStoreChanged)
            .bind(to: changeObserver)
            .disposed(by: disposeBag)
    }

    @discardableResult
    private func openPrivacySettings(for entity: PrivacyEntity) -> Bool {

        guard !localStorage.permissionSuppressed.contains(entity.rawValue) else {
            return false
        }

        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = Strings.AccessRequired.message(for: entity)
        alert.addButton(withTitle: Strings.AccessRequired.openSettings)
        alert.addButton(withTitle: Strings.AccessRequired.cancel)
        alert.showsSuppressionButton = true
        let result = alert.runModal()

        if result == .alertFirstButtonReturn {
            return workspace.open(.privacySettings(for: entity))
        }

        if alert.suppressionButton?.state == .on {
            localStorage.permissionSuppressed.append(entity.rawValue)
        }

        return false
    }

    func requestAccess() {
        Task {
            listenToStoreChanges()

            let events = await requestAccess(to: .event)
            changeObserver.onNext(())
            let reminders = await requestAccess(to: .reminder)
            changeObserver.onNext(())

            if !events {
                if self.openPrivacySettings(for: .calendars) {
                    return
                }
            }
            if !reminders {
                self.openPrivacySettings(for: .reminders)
            }
        }
    }

    private func requestAccess(to type: EKEntityType) async -> Bool {
        do {
            let granted = try await store.requestAccess(to: type)

            if granted {
                print("Access granted for \(type)!")
            } else {
                print("Access denied for \(type)!")
            }

            return granted
        } catch {
            if !BuildConfig.isTesting {
                print(error.localizedDescription)
            }
            SentrySDK.capture(error: error)
            return false
        }
    }

    private func storeCalendars(
        with ids: [String]? = nil,
        entityTypes: [EKEntityType] = [.event, .reminder]
    ) -> Single<[EKCalendar]> {

        Single.create { [store] observer in

            var calendars: [EKCalendar] = []

            for type in entityTypes where store.hasAccess(to: type) {
                calendars.append(contentsOf: store.calendars(for: type))
            }

            if let ids {
                calendars = calendars.filter { ids.contains($0.calendarIdentifier) }
            }

            observer(.success(calendars))

            return Disposables.create()
        }
        .subscribe(on: ConcurrentDispatchQueueScheduler(qos: .userInteractive))
    }

    func calendars() -> Single<[CalendarModel]> {

        storeCalendars()
            .map { $0.map { CalendarModel(from: $0) } }
            .observe(on: MainScheduler.instance)
    }

    func calendars(forNew type: CalendarEntityType, includeAccountEmail: Bool) -> Single<[CalendarModel]> {

        Single.create { [store] observer in
            do {
                guard store.hasAccess(to: type.entityType) else {
                    throw .unexpected("Missing access for \(type.description)")
                }

                let calendars = store.calendars(for: type.entityType)
                    .filter(\.allowsContentModifications)
                    .map { CalendarModel(from: $0, includeAccountEmail: includeAccountEmail) }

                guard !calendars.isEmpty else {
                    throw .unexpected("No \(type.description) calendar with write access")
                }

                observer(.success(calendars))
            } catch {
                observer(.failure(error))
            }

            return Disposables.create()
        }
        .subscribe(on: ConcurrentDispatchQueueScheduler(qos: .userInteractive))
        .observe(on: MainScheduler.instance)
    }

    func defaultCalendar(forNew type: CalendarEntityType, includeAccountEmail: Bool) -> CalendarModel? {
        let cal = switch type {
            case .event: store.defaultCalendarForNewEvents
            case .reminder: store.defaultCalendarForNewReminders()
        }
        return cal.map { CalendarModel(from: $0, includeAccountEmail: includeAccountEmail) }
    }

    func hasAccess(to entityType: CalendarEntityType) -> Bool {
        store.hasAccess(to: entityType.entityType)
    }

    func events(from start: Date, to end: Date, calendars ids: [String]) -> Single<[EventModel]> {
        let calendarSnapshot = dateProvider.calendar

        return storeCalendars(with: ids)
            .flatMap { [weak self] calendars -> Single<[EventModel]> in
                guard let self, !calendars.isEmpty else { return .just([]) }

                return Single.zip(
                    fetchEvents(from: start, to: end, calendars: calendars, calendarSnapshot: calendarSnapshot, includeLegacyMetadata: true),
                    fetchReminders(from: start, to: end, calendars: calendars, calendarSnapshot: calendarSnapshot)
                )
                .map(+)
            }
            .observe(on: MainScheduler.instance)
    }

    func calendarEvents(from start: Date, to end: Date, calendars ids: [String]) -> Single<[EventModel]> {
        guard !ids.isEmpty, hasAccess(to: .event) else { return .just([]) }
        let calendarSnapshot = dateProvider.calendar

        return storeCalendars(with: ids, entityTypes: [.event])
            .flatMap { [weak self] calendars -> Single<[EventModel]> in
                guard let self, !calendars.isEmpty else { return .just([]) }
                return fetchEvents(
                    from: start, to: end, calendars: calendars, calendarSnapshot: calendarSnapshot, includeLegacyMetadata: false
                )
            }
            .observe(on: MainScheduler.instance)
    }

    private func fetchEvents(
        from start: Date, to end: Date, calendars: [EKCalendar], calendarSnapshot: Calendar, includeLegacyMetadata: Bool
    ) -> Single<[EventModel]> {
        Single.create { [store] observer in
            guard store.hasAccess(to: .event) else {
                observer(.success([]))
                return Disposables.create()
            }
            let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)

            let events = store.events(matching: predicate).compactMap {
                EventModel(from: $0, calendarSnapshot: calendarSnapshot, includeLegacyMetadata: includeLegacyMetadata)
            }

            observer(.success(events))

            return Disposables.create()
        }
        .subscribe(on: ConcurrentDispatchQueueScheduler(qos: .userInteractive))
    }

    private func fetchReminders(
        from start: Date, to end: Date, calendars: [EKCalendar], calendarSnapshot: Calendar
    ) -> Single<[EventModel]> {

        guard store.hasAccess(to: .reminder) else { return .just([]) }

        let incomplete = Single.create { [store] observer in

            let predicate = store.predicateForIncompleteReminders(
                withDueDateStarting: start, ending: end, calendars: calendars
            )

            store.fetchReminders(matching: predicate) {
                observer(.success($0 ?? []))
            }

            return Disposables.create()
        }
        .subscribe(on: ConcurrentDispatchQueueScheduler(qos: .userInteractive))

        let completed = Single.create { [store] observer in

            let predicate = store.predicateForCompletedReminders(
                withCompletionDateStarting: start, ending: end, calendars: calendars
            )

            store.fetchReminders(matching: predicate) {
                observer(.success($0 ?? []))
            }

            return Disposables.create()
        }
        .subscribe(on: ConcurrentDispatchQueueScheduler(qos: .userInteractive))

        return Single.zip(incomplete, completed).map {
            Array(
                Dictionary(grouping: $0 + $1, by: \.calendarItemIdentifier)
                    .compactMapValues {
                        $0.first.flatMap { EventModel(from: $0, calendarSnapshot: calendarSnapshot) }
                    }
                    .values
            )
        }
    }

    func dueAndOverdueReminders(on date: Date, calendars: [String]) -> Single<[EventModel]> {
        guard !calendars.isEmpty, hasAccess(to: .reminder) else { return .just([]) }
        let calendarSnapshot = dateProvider.calendar
        let day = calendarSnapshot.dateInterval(of: .day, for: date)!

        // EventKit's completed predicate filters by completion date. Use the due date
        // instead so reminders completed early or without a completion timestamp count.
        return dashboardReminders(calendars: calendars, calendarSnapshot: calendarSnapshot, matching: { store, calendars in
            store.predicateForReminders(in: calendars)
        }) { reminder in
            guard let due = reminder.dueDateComponents.flatMap(calendarSnapshot.date(from:)) else { return nil }
            guard due < day.end, !reminder.isCompleted || due >= day.start else { return nil }
            return due
        }
    }

    func undatedIncompleteReminders(calendars: [String]) -> Single<[EventModel]> {
        guard !calendars.isEmpty, hasAccess(to: .reminder) else { return .just([]) }
        let calendarSnapshot = dateProvider.calendar
        let referenceDate = calendarSnapshot.startOfDay(for: dateProvider.now)
        return dashboardReminders(calendars: calendars, calendarSnapshot: calendarSnapshot, matching: { store, calendars in
            store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: calendars)
        }) { reminder in
            reminder.dueDateComponents == nil && !reminder.isCompleted ? referenceDate : nil
        }
    }

    private func dashboardReminders(
        calendars: [String],
        calendarSnapshot: Calendar,
        matching makePredicate: @escaping (EKEventStore, [EKCalendar]) -> NSPredicate,
        displayDate: @escaping (EKReminder) -> Date?
    ) -> Single<[EventModel]> {
        Single.create { [store] observer in
            guard store.hasAccess(to: .reminder) else {
                observer(.success([]))
                return Disposables.create()
            }
            let lists = store.calendars(for: .reminder).filter { calendars.contains($0.calendarIdentifier) }
            guard !lists.isEmpty else {
                observer(.success([]))
                return Disposables.create()
            }

            let request = store.fetchReminders(matching: makePredicate(store, lists)) { reminders in
                let models = (reminders ?? []).compactMap { reminder in
                    displayDate(reminder).flatMap {
                        EventModel(from: reminder, displayDate: $0, calendar: calendarSnapshot)
                    }
                }
                observer(.success(models))
            }
            return Disposables.create { store.cancelFetchRequest(request) }
        }
        .subscribe(on: ConcurrentDispatchQueueScheduler(qos: .userInteractive))
        .observe(on: MainScheduler.instance)
    }

    func createReminder(title: String, calendar calendarId: String, date: Date, isAllDay: Bool, notes: String?) -> Completable {

        let dateComponents = dueDateComponents(for: date, isAllDay: isAllDay)

        return Completable.create { [store] observer in
            do {
                guard let calendar = store.calendar(withIdentifier: calendarId) else {
                    throw .unexpected("Missing calendar for reminders")
                }
                let reminder = EKReminder(eventStore: store)
                reminder.calendar = calendar
                reminder.title = title
                reminder.dueDateComponents = dateComponents
                reminder.notes = notes
                if !isAllDay {
                    reminder.addAlarm(EKAlarm(absoluteDate: date))
                }
                try store.save(reminder, commit: true)
                observer(.completed)
            } catch {
                observer(.error(error))
            }

            return Disposables.create()
        }
        .subscribe(on: writeScheduler)
        .observe(on: MainScheduler.instance)
    }

    func createEvent(
        title: String,
        calendar calendarId: String,
        start: Date,
        end: Date,
        isAllDay: Bool,
        location: String?,
        url: URL?,
        notes: String?,
        alertOffset: TimeInterval?,
        timeZone: TimeZone
    ) -> Completable {

        let calendar = dateProvider.calendar.with(timeZone: timeZone)
        let dates = eventDates(start: start, end: end, isAllDay: isAllDay, calendar: calendar)

        return Completable.create { [store] observer in
            do {
                guard let calendar = store.calendar(withIdentifier: calendarId) else {
                    throw .unexpected("Missing calendar for events")
                }
                let event = EKEvent(eventStore: store)
                event.calendar = calendar
                event.title = title
                event.startDate = dates.start
                event.endDate = dates.end
                event.isAllDay = isAllDay
                event.timeZone = timeZone
                event.location = location
                event.url = url
                event.notes = notes
                if let alertOffset {
                    event.addAlarm(EKAlarm(relativeOffset: alertOffset))
                }
                try store.save(event, span: .thisEvent, commit: true)
                observer(.completed)
            } catch {
                observer(.error(error))
            }

            return Disposables.create()
        }
        .subscribe(on: writeScheduler)
        .observe(on: MainScheduler.instance)
    }

    func updateReminder(
        id: String,
        title: String,
        calendar calendarId: String,
        date: Date?,
        isAllDay: Bool,
        notes: String?,
        updateDueDate: Bool
    ) -> Completable {
        let components = date.map { dueDateComponents(for: $0, isAllDay: isAllDay) }
        let calendar = dateProvider.calendar

        return write { store in
            guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder,
                  reminder.calendar?.allowsContentModifications == true else {
                throw .unexpected("Reminder is unavailable or read-only")
            }
            let destination = try writableCalendar(id: calendarId, type: .reminder, in: store)
            let oldDue = reminder.dueDateComponents
            if updateDueDate, oldDue != components {
                let oldDate = oldDue.flatMap(calendar.date(from:))
                let dueAlarm = reminder.alarms?.first { $0.absoluteDate == oldDate && oldDate != nil && $0.structuredLocation == nil }
                if let dueAlarm {
                    if let date, !isAllDay {
                        dueAlarm.absoluteDate = date
                    } else {
                        reminder.removeAlarm(dueAlarm)
                    }
                } else if let date, !isAllDay, oldDue?.hour == nil {
                    reminder.addAlarm(EKAlarm(absoluteDate: date))
                }
                reminder.dueDateComponents = components
            }
            if reminder.calendar.calendarIdentifier != calendarId {
                reminder.calendar = destination
            }
            reminder.title = title
            reminder.notes = notes
            try store.save(reminder, commit: true)
        }
    }

    func updateEvent(
        id: String,
        eventIdentifier: String?,
        occurrenceDate: Date,
        originalStart: Date,
        title: String,
        calendar calendarId: String,
        start: Date,
        end: Date,
        isAllDay: Bool,
        location: String?,
        url: URL?,
        notes: String?,
        alertOffset: TimeInterval?,
        timeZone: TimeZone?,
        fields: Set<EventEditField>
    ) -> Completable {
        guard !fields.isEmpty else { return .empty() }
        let calendarSnapshot = dateProvider.calendar

        return write { store in
            let event = try findEventForEdit(
                id: id, eventIdentifier: eventIdentifier, occurrenceDate: occurrenceDate, originalStart: originalStart, in: store
            )
            guard event.calendar?.allowsContentModifications == true else {
                throw .unexpected("Calendar does not allow event editing")
            }
            if fields.contains(.calendar), event.calendar.calendarIdentifier != calendarId {
                event.calendar = try writableCalendar(id: calendarId, type: .event, in: store)
            }
            if fields.contains(.title) { event.title = title }
            if fields.contains(.isAllDay) { event.isAllDay = isAllDay }
            if fields.contains(.timeZone) { event.timeZone = timeZone }

            if fields.contains(.start) || fields.contains(.end) {
                let calendar = calendarSnapshot.with(timeZone: event.timeZone ?? calendarSnapshot.timeZone)
                let dates = eventDates(start: start, end: end, isAllDay: event.isAllDay, calendar: calendar)
                let newStart = fields.contains(.start) ? dates.start : event.startDate!
                let newEnd = fields.contains(.end) ? dates.end : event.endDate!
                guard newStart < newEnd else { throw .unexpected("Event end must be after its start") }
                if fields.contains(.start) { event.startDate = newStart }
                if fields.contains(.end) { event.endDate = newEnd }
            }
            if fields.contains(.location), event.location != location { event.location = location }
            if fields.contains(.url) { event.url = url }
            if fields.contains(.notes) { event.notes = notes }
            if fields.contains(.alert) {
                if let alarm = event.editorAlarm {
                    if let alertOffset {
                        alarm.relativeOffset = alertOffset
                    } else {
                        event.removeAlarm(alarm)
                    }
                } else if let alertOffset {
                    event.addAlarm(EKAlarm(relativeOffset: alertOffset))
                }
            }
            try store.save(event, span: .thisEvent, commit: true)
        }
    }

    private func write(_ operation: @escaping (EKEventStore) throws -> Void) -> Completable {
        Completable.create { [store] observer in
            do {
                try operation(store)
                observer(.completed)
            } catch {
                observer(.error(error))
            }
            return Disposables.create()
        }
        .subscribe(on: writeScheduler)
        .observe(on: MainScheduler.instance)
    }

    func completeReminder(id: String, complete: Bool, allowLegacyRecovery: Bool) -> Completable {

        Completable.create { [store] observer in

            guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else {
                observer(.error(.unexpected("🔥 Not a reminder")))
                return Disposables.create()
            }

            do {
                reminder.isCompleted = complete
                try store.save(reminder, commit: true)
                observer(.completed)
            } catch {
                observer(.error(error))

                if allowLegacyRecovery {
                    Task { @MainActor in
                        self.tryRecoverFromReminderCompletionError(error as NSError, reminder)
                    }
                }
            }

            return Disposables.create()
        }
        .subscribe(on: writeScheduler)
        .observe(on: MainScheduler.instance)
    }

    @MainActor
    func tryRecoverFromReminderCompletionError(_ error: NSError, _ reminder: EKReminder) {
        guard
            error.domain == "com.apple.reminderkit", error.code == -1000,
            let remReminder = try? REMReminder(from: reminder),
            let attachment = remReminder.attachments.first
        else { return }

        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Due to a weird limitation we need access to this reminder's attachments."
        alert.informativeText = "Please authorize it and try to complete the reminder again."
        alert.runModal()

        workspace.open(attachment)
    }

    func rescheduleReminder(
        id: String, to date: Date, isAllDay: Bool, preserveCompletion: Bool, preserveAlarms: Bool
    ) -> Completable {

        let dateComponents = dueDateComponents(for: date, isAllDay: isAllDay)

        return write { store in
            guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else {
                throw .unexpected("🔥 Not a reminder")
            }
            if !preserveCompletion {
                reminder.isCompleted = false
            }
            reminder.dueDateComponents = dateComponents
            if !preserveAlarms {
                reminder.alarms?.forEach(reminder.removeAlarm)
                if !isAllDay {
                    reminder.addAlarm(EKAlarm(absoluteDate: date))
                }
            }
            try store.save(reminder, commit: true)
        }
    }

    func changeEventStatus(id: String, date: Date, to status: EventStatus) -> Completable {

        Completable.create { [store] observer in

            let disposable = Disposables.create()

            do {
                let event = try findEvent(id: id, date: date, in: store)

                guard let user = event.currentUser else {
                    throw .unexpected("🔥 User not found")
                }

                let new_status: EKParticipantStatus

                switch status {
                case .accepted:
                    new_status = .accepted
                case .maybe:
                    new_status = .tentative
                case .declined:
                    new_status = .declined
                default:
                    return disposable
                }

                guard user.participantStatus != new_status else {
                    observer(.completed)
                    return disposable
                }

                user.setParticipantStatus(new_status)

                // Alarms prevent recurrent events from saving; we get an error saying "Access Denied".
                // To fix that, we have to remove and re-add them after the event is detached ¯\_(ツ)_/¯

                guard event.hasRecurrenceRules, !event.isDetached, let alarms = event.alarms, !alarms.isEmpty else {
                    try store.save(event, span: .thisEvent)
                    observer(.completed)
                    return disposable
                }

                event.alarms?.forEach(event.removeAlarm)
                try store.save(event, span: .thisEvent)

                alarms.forEach {
                    event.addAlarm(EKAlarm(relativeOffset: $0.relativeOffset))
                }
                try store.save(event, span: .thisEvent)

                observer(.completed)
            } catch {
                observer(.error(error))
            }

            return disposable
        }
        .subscribe(on: writeScheduler)
        .observe(on: MainScheduler.instance)
    }

    func deleteEvent(id: String, date: Date, scope: EventDeletionScope) -> Completable {

        Completable.create { [store] observer in
            do {
                let event = try findEvent(id: id, date: date, in: store)

                guard event.calendar.allowsContentModifications else {
                    throw .unexpected("Calendar does not allow event deletion")
                }

                try store.remove(event, span: scope.eventKitSpan, commit: true)
                observer(.completed)
            } catch {
                observer(.error(error))
            }

            return Disposables.create()
        }
        .subscribe(on: writeScheduler)
        .observe(on: MainScheduler.instance)
    }

    private func dueDateComponents(for date: Date, isAllDay: Bool) -> DateComponents {
        // The components calendar must be Gregorian, otherwise an exception is raised.
        var components = date.components(using: dateProvider, calendar: .gregorian)
        if isAllDay {
            components.hour = nil
            components.minute = nil
            components.second = nil
            components.nanosecond = nil
        }
        return components
    }

}

private func eventDates(start: Date, end: Date, isAllDay: Bool, calendar: Calendar) -> (start: Date, end: Date) {
    guard isAllDay else { return (start, end) }
    return (calendar.startOfDay(for: start), calendar.dateInterval(of: .day, for: end)!.end)
}

private extension EventDeletionScope {

    var eventKitSpan: EKSpan {
        switch self {
        case .thisEvent: .thisEvent
        case .futureEvents: .futureEvents
        }
    }
}

private func findEvent(id: String, date: Date, in store: EKEventStore) throws -> EKEvent {
    let predicate = store.predicateForEvents(withStart: date, end: date + 1, calendars: nil)

    guard let event = store.events(matching: predicate).first(where: {
        $0.calendarItemIdentifier == id && $0.startDate == date
    }) else {
        throw .unexpected("🔥 Event not found")
    }
    return event
}

private func findEventForEdit(
    id: String, eventIdentifier: String?, occurrenceDate: Date, originalStart: Date, in store: EKEventStore
) throws -> EKEvent {
    if let eventIdentifier, let event = store.event(withIdentifier: eventIdentifier),
       event.calendarItemIdentifier == id, event.occurrenceDate == occurrenceDate ||
        (!event.hasRecurrenceRules && !event.isDetached) {
        return event
    }

    for date in Set([originalStart, occurrenceDate]) {
        let predicate = store.predicateForEvents(withStart: date, end: date + 1, calendars: nil)
        if let event = store.events(matching: predicate).first(where: {
            $0.calendarItemIdentifier == id && ($0.occurrenceDate ?? $0.startDate) == occurrenceDate
        }) {
            return event
        }
    }
    throw .unexpected("🔥 Event not found")
}

private func writableCalendar(id: String, type: EKEntityType, in store: EKEventStore) throws -> EKCalendar {
    guard let calendar = store.calendar(withIdentifier: id),
          calendar.allowedEntityTypes.contains(type == .event ? .event : .reminder),
          calendar.allowsContentModifications else {
        throw .unexpected("Destination calendar is unavailable or read-only")
    }
    return calendar
}

private class EventStore: EKEventStore {

    override func requestAccess(to entityType: EKEntityType) async throws -> Bool {

        switch entityType {
        case .event:
            return try await requestFullAccessToEvents()
        case .reminder:
            return try await requestFullAccessToReminders()
        @unknown default:
            throw .unexpected("🔥 Unknown entity type: \(entityType)")
        }
    }

    func hasAccess(to entityType: EKEntityType) -> Bool {
        EventStore.authorizationStatus(for: entityType) == .fullAccess
    }
}

enum PrivacyEntity: String {
    case calendars
    case reminders
}

extension URL {

    static func privacySettings(for entity: PrivacyEntity) -> URL {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(entity.rawValue.ucfirst)")!
    }
}

private extension Strings.AccessRequired {

    static func message(for entity: PrivacyEntity) -> String {
        switch entity {
        case .calendars:
            return Strings.AccessRequired.calendars
        case .reminders:
            return Strings.AccessRequired.reminders
        }
    }
}

private extension EKParticipant {

    func setParticipantStatus(_ status: EKParticipantStatus) {
        setValue(status.rawValue, forKey: "participantStatus")
    }
}

private extension EKEvent {

    var editorAlarm: EKAlarm? {
        alarms?.first { $0.absoluteDate == nil && $0.structuredLocation == nil && $0.type == .display }
    }

    var currentUser: EKParticipant? {
        attendees?.first(where: \.isCurrentUser)
    }

    // Fix events that should be all-day but are not correctly reported as such (ex. Google's "Out of office")
    func shouldBeAllDay(_ calendarSnapshot: Calendar) -> Bool {
        guard !isAllDay else { return true }
        let calendar = calendarSnapshot.with(timeZone: timeZone ?? calendarSnapshot.timeZone)
        let endsAtDayBoundary = calendar.date(endDate, matchesComponents: .init(hour: 0, minute: 0))
            || calendar.date(endDate, matchesComponents: .init(hour: 23, minute: 59))
        guard endsAtDayBoundary, calendar.date(startDate, matchesComponents: .init(hour: 0, minute: 0)) else { return false }
        let lastIncludedInstant = endDate == startDate ? endDate! : endDate.addingTimeInterval(-1)
        return !calendar.isDate(startDate, inSameDayAs: lastIncludedInstant)
    }
}

private extension EventStatus {

    init(from status: EKParticipantStatus?) {
        switch status {
        case .accepted:
            self = .accepted
        case .tentative:
            self = .maybe
        case .declined:
            self = .declined
        case .pending:
            self = .pending
        default:
            self = .unknown
        }
    }
}

private extension EKCalendar {

    var isDelegate: Bool {
        source?.isDelegate ?? false
    }

    var accountTitle: String {
        {
            guard let source else {
                return nil
            }
            switch source.sourceType {
                case .local, .subscribed, .birthdays:
                    return nil
                default:
                    return source.title
            }
        }() ?? Strings.Calendars.Source.others
    }

    var accountEmail: String? {
        // do not proceed for reminders, it will cause a memory leak
        guard allowedEntityTypes == .event else {
            return nil
        }
        return try? safeValue(forKey: "selfIdentityEmail")
    }
}

private extension CalendarModel {

    init(from calendar: EKCalendar, includeAccountEmail: Bool = true) {
        self.init(
            id: calendar.calendarIdentifier,
            account: .init(title: calendar.accountTitle, email: includeAccountEmail ? calendar.accountEmail : nil),
            title: calendar.title,
            color: calendar.color ?? .controlAccentColor,
            isSubscribed: calendar.isSubscribed || calendar.isDelegate,
            allowsContentModifications: calendar.allowsContentModifications
        )
    }
}

private extension CalendarEntityType {

    var entityType: EKEntityType {
        switch self {
            case .event: .event
            case .reminder: .reminder
        }
    }

    var description: String {
        switch self {
            case .event: "events"
            case .reminder: "reminders"
        }
    }
}

private extension EventType {

    init(from event: EKEvent) {
        self = event.birthdayContactIdentifier.isNotNil ? .birthday : .event(.init(from: event.currentUser?.participantStatus))
    }
}

private extension Array where Element == Participant {

    init(from event: EKEvent) {
        var participants = event.attendees ?? []
        if let organizer = event.organizer, !participants.contains(where: { $0.url == organizer.url }) {
            participants.append(organizer)
        }
        self.init(
            participants.map {
                .init(
                    name: $0.name ?? $0.url.absoluteString.replacingOccurrences(of: "mailto:", with: ""),
                    status: .init(from: $0.participantStatus),
                    isOrganizer: $0.url == event.organizer?.url,
                    isCurrentUser: $0.isCurrentUser && !event.calendar.isDelegate
                )
            }
        )
    }
}

private extension Priority {

    /// 1-4 are considered "high," a priority of 5 is "medium," and priorities of 6-9 are "low"
    init?(from p: Int) {
        switch p {
        case 1...4:
            self = .high
        case 5:
            self = .medium
        case 6...9:
            self = .low
        default:
            return nil
        }
    }
}

private extension EventModel {

    init?(from event: EKEvent, calendarSnapshot: Calendar, includeLegacyMetadata: Bool) {
        guard
            let calendar = event.calendar
        else { return nil }

        self.init(
            id: event.calendarItemIdentifier,
            externalId: event.calendarItemExternalIdentifier,
            start: event.startDate,
            end: event.endDate,
            title: event.title,
            location: event.location,
            coordinates: (event.structuredLocation?.geoLocation?.coordinate).map(Coordinates.init),
            notes: event.notes,
            url: event.url,
            isAllDay: event.shouldBeAllDay(calendarSnapshot),
            type: .init(from: event),
            calendar: .init(from: calendar, includeAccountEmail: includeLegacyMetadata),
            participants: .init(from: event),
            timeZone: calendar.isSubscribed || calendar.isDelegate ? nil : event.timeZone,
            hasRecurrenceRules: event.hasRecurrenceRules || event.isDetached,
            priority: nil,
            attachments: includeLegacyMetadata ? event.attachments : [],
            flagged: false,
            tags: [],
            alertOffset: event.editorAlarm?.relativeOffset,
            rawIsAllDay: event.isAllDay,
            rawTimeZone: event.timeZone,
            eventIdentifier: event.eventIdentifier,
            occurrenceDate: event.occurrenceDate
        )
    }

    init?(from reminder: EKReminder, calendarSnapshot: Calendar) {
        guard
            let dueDateComponents = reminder.dueDateComponents,
            let date = calendarSnapshot.date(from: dueDateComponents)
        else { return nil }

        self.init(
            from: reminder,
            displayDate: date,
            calendar: calendarSnapshot,
            legacyMetadata: try? REMReminder(from: reminder)
        )
    }

    init?(from reminder: EKReminder, displayDate: Date, calendar: Calendar, legacyMetadata: REMReminder? = nil) {
        guard let list = reminder.calendar else { return nil }

        self.init(
            id: reminder.calendarItemIdentifier,
            externalId: reminder.calendarItemExternalIdentifier,
            start: displayDate,
            end: calendar.endOfDay(for: displayDate),
            title: reminder.title,
            location: reminder.location, // doesn't work
            coordinates: nil,
            notes: reminder.notes,
            url: legacyMetadata?.url ?? reminder.url,
            isAllDay: reminder.dueDateComponents?.hour == nil,
            type: .reminder(completed: reminder.isCompleted),
            calendar: .init(from: list),
            participants: [],
            timeZone: list.isSubscribed || list.isDelegate ? nil : reminder.timeZone,
            hasRecurrenceRules: reminder.hasRecurrenceRules,
            priority: .init(from: reminder.priority),
            attachments: legacyMetadata?.attachments ?? [],
            flagged: legacyMetadata?.flagged ?? false,
            tags: legacyMetadata?.tags ?? [],
            isUndated: reminder.dueDateComponents == nil
        )
    }
}

/**
 * This is a reverse-engineered subset of the reminder class from `ReminderKit.framework`, which is a private api.
 */
private struct REMReminder {

    let url: URL?
    let flagged: Bool
    let tags: [String]
    let attachments: [Attachment]

    init(from ekrem: EKReminder) throws {
        let object = try ekrem.safeValue(forKey: "persistentObject") as NSObject
        let reminder = try object.safeValue(forKey: "reminder") as NSObject

        self.flagged = (try? reminder.safeValue(forKey: "flagged")) ?? false

        let hashtags = try? reminder.safeValue(forKey: "hashtags") as Set<NSObject>

        self.tags = hashtags?.compactMap { try? $0.safeValue(forKey: "name") as String }.sorted() ?? []

        let attachments = try? reminder.safeValue(forKey: "attachments") as [NSObject]

        self.url = try? attachments?.first { $0.className == "REMURLAttachment" }?.safeValue(forKey: "url")

        self.attachments = attachments?
            .filter { ["REMFileAttachment", "REMImageAttachment"].contains($0.className) }
            .compactMap(Attachment.init(fromReminder:)) ?? []
    }
}

extension EKEntityType: @retroactive CustomStringConvertible {

    public var description: String {
        switch self {
        case .event:
            return "events"
        case .reminder:
            return "reminders"
        @unknown default:
            return "unknown"
        }
    }
}
