import Foundation
import OSLog
import RxSwift

protocol CaptureConverting: AnyObject {
    func convertToReminder(id: UUID, calendarId: String, date: Date, isAllDay: Bool, archive: Bool) -> Completable
    func convertToEvent(id: UUID, calendarId: String, start: Date, end: Date, isAllDay: Bool, archive: Bool) -> Completable
}

enum CaptureConversionError: LocalizedError, Equatable {
    case captureUnavailable
    case conversionInProgress
    case inboxUpdateFailed
    case receiptUnavailable

    var errorDescription: String? {
        switch self {
        case .captureUnavailable: Strings.InboxConversion.captureUnavailable
        case .conversionInProgress: Strings.InboxConversion.inProgress
        case .inboxUpdateFailed: Strings.InboxConversion.updateFailed
        case .receiptUnavailable: Strings.Inbox.saveFailed
        }
    }
}

final class CaptureConverter: CaptureConverting {
    private struct Conversion: Codable {
        let kind: CaptureConversionKind
        let archive: Bool
        var saved = false
    }

    private static let receiptLock = NSLock()
    private let calendarService: CalendarServiceProviding
    private let store: CaptureStoring
    private let dateProvider: DateProviding
    private let receiptURL: URL
    private let lock = NSLock()
    private var inFlight = Set<UUID>()
    private var savedConversions: [UUID: Conversion] = [:]

    init(calendarService: CalendarServiceProviding, store: CaptureStoring, dateProvider: DateProviding) {
        self.calendarService = calendarService
        self.store = store
        self.dateProvider = dateProvider
        receiptURL = store.storageURL.deletingLastPathComponent().appending(path: "pending-conversions.json")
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
                if updated { _ = setReceipt(nil, for: id) }
                lock.withLock { savedConversions[id] = updated ? nil : conversion }
                finish(updated ? .completed : .error(CaptureConversionError.inboxUpdateFailed))
            }

            if let previousConversion = lock.withLock({ savedConversions[id] }) {
                updateInbox(previousConversion)
                return Disposables.create()
            }

            _ = store.items.take(1).asSingle().flatMapCompletable { items in
                let item = items.first { $0.id == id && $0.status == .pending }
                let previous: Conversion?
                do {
                    previous = try self.beginConversion(id: id, conversion: conversion, canSave: item != nil)
                } catch {
                    finish(.error(error))
                    return .empty()
                }

                if let previous {
                    if previous.saved {
                        updateInbox(previous)
                    } else {
                        // A previous process may have quit during the EventKit save.
                        finish(.error(CaptureConversionError.conversionInProgress))
                    }
                    return .empty()
                }
                guard let item else {
                    finish(.error(CaptureConversionError.captureUnavailable))
                    return .empty()
                }

                let (title, notes) = conversionContent(for: item)
                return save(item, title, notes)
                    .do(onError: { error in
                        _ = self.setReceipt(nil, for: id)
                        finish(.error(error))
                    }, onCompleted: {
                        var saved = conversion
                        saved.saved = true
                        _ = self.setReceipt(saved, for: id)
                        updateInbox(saved)
                    })
            }
            .subscribe(onError: { _ in })

            // The system save can commit after the caller has stopped observing.
            return Disposables.create()
        }
    }

    private func beginConversion(id: UUID, conversion: Conversion, canSave: Bool) throws -> Conversion? {
        try Self.receiptLock.withLock {
            do {
                var receipts = try loadReceipts()
                if let previous = receipts[id] { return previous }
                if canSave {
                    receipts[id] = conversion
                    try writeReceipts(receipts)
                }
                return nil
            } catch {
                receiptLogger.error("Could not prepare Inbox conversion receipt: \(error.localizedDescription, privacy: .private)")
                throw CaptureConversionError.receiptUnavailable
            }
        }
    }

    @discardableResult
    private func setReceipt(_ conversion: Conversion?, for id: UUID) -> Bool {
        Self.receiptLock.withLock {
            do {
                var receipts = try loadReceipts()
                receipts[id] = conversion
                try writeReceipts(receipts)
                return true
            } catch {
                receiptLogger.error("Could not update Inbox conversion receipt: \(error.localizedDescription, privacy: .private)")
                return false
            }
        }
    }

    private func loadReceipts() throws -> [UUID: Conversion] {
        do {
            return try JSONDecoder().decode([UUID: Conversion].self, from: Data(contentsOf: receiptURL))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return [:]
        }
    }

    private func writeReceipts(_ receipts: [UUID: Conversion]) throws {
        try FileManager.default.createDirectory(at: receiptURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(receipts).write(to: receiptURL, options: .atomic)
    }
}

private let receiptLogger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Margin", category: "InboxConversion")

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
