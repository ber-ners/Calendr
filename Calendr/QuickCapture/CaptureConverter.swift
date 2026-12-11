import Foundation
import RxSwift

protocol CaptureConverting: AnyObject {
    func convertToReminder(id: UUID, calendarId: String, date: Date, isAllDay: Bool, archive: Bool) -> Completable
    func convertToEvent(id: UUID, calendarId: String, start: Date, end: Date, isAllDay: Bool, archive: Bool) -> Completable
}

enum CaptureConversionError: LocalizedError, Equatable {
    case captureUnavailable
    case conversionInProgress
    case inboxUpdateFailed

    var errorDescription: String? {
        switch self {
        case .captureUnavailable: Strings.InboxConversion.captureUnavailable
        case .conversionInProgress: Strings.InboxConversion.inProgress
        case .inboxUpdateFailed: Strings.InboxConversion.updateFailed
        }
    }
}

final class CaptureConverter: CaptureConverting {
    private struct Conversion {
        let kind: CaptureConversionKind
        let archive: Bool
    }

    private let calendarService: CalendarServiceProviding
    private let store: CaptureStoring
    private let dateProvider: DateProviding
    private let lock = NSLock()
    private var inFlight = Set<UUID>()
    private var savedConversions: [UUID: Conversion] = [:]

    init(calendarService: CalendarServiceProviding, store: CaptureStoring, dateProvider: DateProviding) {
        self.calendarService = calendarService
        self.store = store
        self.dateProvider = dateProvider
    }

    func convertToReminder(id: UUID, calendarId: String, date: Date, isAllDay: Bool, archive: Bool = true) -> Completable {
        convert(id: id, conversion: .init(kind: .reminder, archive: archive)) { [calendarService] _, title, notes in
            calendarService.createReminder(title: title, calendar: calendarId, date: date, isAllDay: isAllDay, notes: notes)
        }
    }

    func convertToEvent(
        id: UUID, calendarId: String, start: Date, end: Date, isAllDay: Bool, archive: Bool = true
    ) -> Completable {
        convert(id: id, conversion: .init(kind: .event, archive: archive)) { [calendarService, dateProvider] item, title, notes in
            calendarService.createEvent(
                title: title,
                calendar: calendarId,
                start: start,
                end: end,
                isAllDay: isAllDay,
                location: nil,
                url: item.detectedURLs.first,
                notes: notes,
                alertOffset: nil,
                timeZone: dateProvider.calendar.timeZone
            )
        }
    }

    private func convert(
        id: UUID,
        conversion: Conversion,
        save: @escaping (CaptureItem, String, String?) -> Completable
    ) -> Completable {
        Completable.create { [self] observer in
            guard lock.withLock({ inFlight.insert(id).inserted }) else {
                observer(.error(CaptureConversionError.conversionInProgress))
                return Disposables.create()
            }

            func finish(_ event: CompletableEvent) {
                lock.withLock { _ = inFlight.remove(id) }
                observer(event)
            }

            func updateInbox(_ conversion: Conversion) {
                let updated = store.markConverted(id: id, kind: conversion.kind, archive: conversion.archive)
                lock.withLock { savedConversions[id] = updated ? nil : conversion }
                finish(updated ? .completed : .error(CaptureConversionError.inboxUpdateFailed))
            }

            if let previousConversion = lock.withLock({ savedConversions[id] }) {
                updateInbox(previousConversion)
                return Disposables.create()
            }

            _ = store.items.take(1).asSingle().flatMapCompletable { items in
                guard let item = items.first(where: { $0.id == id && $0.status == .pending }) else {
                    return .error(CaptureConversionError.captureUnavailable)
                }
                let (title, notes) = conversionContent(for: item)
                return save(item, title, notes)
            }
            .subscribe(onCompleted: { updateInbox(conversion) }, onError: { finish(.error($0)) })

            // The system save can commit after the caller has stopped observing.
            return Disposables.create()
        }
    }
}

private func conversionContent(for item: CaptureItem) -> (title: String, notes: String?) {
    let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
    let lines = text.split(maxSplits: 1, whereSeparator: \.isNewline)
    let title = lines.first.map { $0.trimmingCharacters(in: .whitespaces) } ?? text
    let body = lines.dropFirst().first.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
    let bodyURLs = Set(CaptureItem.extractURLs(from: body))
    let links = item.detectedURLs.filter { !bodyURLs.contains($0) }.map(\.absoluteString)
    let notes = ([body] + links).filter { !$0.isEmpty }.joined(separator: "\n")
    return (title, notes.isEmpty ? nil : notes)
}
