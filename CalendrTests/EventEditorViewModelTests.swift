//
//  EventEditorViewModelTests.swift
//  Calendr
//
//  Created by Paker on 14/06/2026.
//

import Foundation
import RxSwift
import Testing
@testable import Calendr

class EventEditorViewModelTests {

    let dateProvider = MockDateProvider(
        now: .make(year: 2025, month: 10, day: 25, hour: 11, minute: 0)
    )

    @Test func testViewModel_initialState() {

        let calendarService = MockCalendarServiceProvider()
        let start = dateProvider.now

        let viewModel = makeViewModel(
            startDate: start,
            calendarService: calendarService
        )

        #expect(viewModel.title == "")
        #expect(viewModel.startDate == .make(year: 2025, month: 10, day: 25, hour: 11, minute: 0))
        #expect(viewModel.endDate == .make(year: 2025, month: 10, day: 25, hour: 12, minute: 0))
        #expect(viewModel.isAllDay == false)
        #expect(viewModel.location == "")
        #expect(viewModel.url == "")
        #expect(viewModel.notes == "")
        #expect(viewModel.error == nil)
        #expect(viewModel.isErrorVisible == false)
        #expect(viewModel.hasValidInput == false)
        #expect(viewModel.isCloseConfirmationVisible == false)
        #expect(viewModel.calendarSections.isEmpty)
        #expect(viewModel.selectedCalendarId == nil)
        #expect(viewModel.selectedCalendarColor == .clear)
    }

    @Test func testViewModel_validTitle() {

        let calendarService = MockCalendarServiceProvider()
        calendarService.m_calendars = [.make(id: "cal-1")]

        let viewModel = makeViewModel(calendarService: calendarService)

        #expect(viewModel.hasValidInput == false)

        viewModel.title = "   "
        #expect(viewModel.hasValidInput == false)

        viewModel.title = "Meeting"
        #expect(viewModel.hasValidInput)
    }

    @Test func testViewModel_dateRange_timed_endEqualStart_invalid() {

        let calendarService = MockCalendarServiceProvider()
        calendarService.m_calendars = [.make(id: "cal-1")]

        let viewModel = makeViewModel(calendarService: calendarService)

        viewModel.title = "Meeting"
        viewModel.endDate = viewModel.startDate

        #expect(viewModel.hasValidDateRange == false)
        #expect(viewModel.hasValidInput == false)
    }

    @Test func testViewModel_dateRange_timed_endAfterStart_valid() {

        let calendarService = MockCalendarServiceProvider()
        calendarService.m_calendars = [.make(id: "cal-1")]

        let viewModel = makeViewModel(
            startDate: .make(year: 2025, month: 10, day: 25, hour: 10, minute: 30),
            calendarService: calendarService
        )

        viewModel.title = "Meeting"
        viewModel.endDate = .make(year: 2025, month: 10, day: 25, hour: 13, minute: 0)

        #expect(viewModel.hasValidDateRange)
        #expect(viewModel.hasValidInput)
    }

    @Test func testViewModel_dateRange_allDay_sameDay_valid() {

        let calendarService = MockCalendarServiceProvider()
        calendarService.m_calendars = [.make(id: "cal-1")]

        let viewModel = makeViewModel(calendarService: calendarService)

        viewModel.title = "Holiday"
        viewModel.isAllDay = true
        viewModel.startDate = .make(year: 2025, month: 10, day: 25, at: .start)
        viewModel.endDate = .make(year: 2025, month: 10, day: 25, at: .start)

        #expect(viewModel.hasValidDateRange)
        #expect(viewModel.hasValidInput)
    }

    @Test func testViewModel_dateRange_allDay_endBeforeStart_invalid() {

        let calendarService = MockCalendarServiceProvider()
        calendarService.m_calendars = [.make(id: "cal-1")]

        let viewModel = makeViewModel(calendarService: calendarService)

        viewModel.title = "Holiday"
        viewModel.isAllDay = true
        viewModel.startDate = .make(year: 2025, month: 10, day: 25, at: .start)
        viewModel.endDate = .make(year: 2025, month: 10, day: 24, at: .start)

        #expect(viewModel.hasValidDateRange == false)
        #expect(viewModel.hasValidInput == false)
    }

    @Test func testViewModel_isAllDay_toggleOn_stripsTimeAndFixesEnd() {

        let viewModel = makeViewModel(
            startDate: .make(year: 2025, month: 10, day: 25, hour: 14, minute: 30)
        )

        viewModel.endDate = .make(year: 2025, month: 10, day: 24, hour: 16)

        viewModel.isAllDay = true

        #expect(viewModel.startDate == .make(year: 2025, month: 10, day: 25, at: .start))
        #expect(viewModel.endDate == .make(year: 2025, month: 10, day: 25, at: .start))
    }

    @Test func testViewModel_isAllDay_toggleOff_setsEndOneHourAfterStartWhenNeeded() {

        let viewModel = makeViewModel(
            startDate: .make(year: 2025, month: 10, day: 25, hour: 14)
        )

        viewModel.isAllDay = true
        viewModel.isAllDay = false

        #expect(viewModel.endDate == .make(year: 2025, month: 10, day: 25, hour: 1, minute: 0))
    }

    @Test func testViewModel_saveEvent_withInvalidInput_shouldNotCallService() {

        let calendarService = MockCalendarServiceProvider()
        calendarService.m_calendars = [.make(id: "cal-1")]

        let viewModel = makeViewModel(calendarService: calendarService)

        var lastValue: CreateEventArgs?
        _ = calendarService.spyCreateEventObservable.bind { lastValue = $0 }

        viewModel.saveEvent()
        #expect(lastValue == nil)

        viewModel.title = "Meeting"
        viewModel.endDate = viewModel.startDate
        viewModel.saveEvent()
        #expect(lastValue == nil)
    }

    @Test func testViewModel_saveEvent_withValidInput() {

        let calendarService = MockCalendarServiceProvider()
        calendarService.m_calendars = [.make(id: "cal-1")]

        let start: Date = .make(year: 2025, month: 10, day: 25, hour: 11, minute: 0)
        let end: Date = .make(year: 2025, month: 10, day: 25, hour: 12, minute: 30)

        let viewModel = makeViewModel(startDate: start, calendarService: calendarService)

        var lastValue: CreateEventArgs?
        _ = calendarService.spyCreateEventObservable.bind { lastValue = $0 }

        viewModel.title = "  Team sync  "
        viewModel.endDate = end
        viewModel.location = "  Office  "
        viewModel.url = "https://example.com"
        viewModel.notes = "  Agenda  "
        viewModel.selectedCalendarId = "cal-1"
        viewModel.saveEvent()

        #expect(lastValue?.title == "Team sync")
        #expect(lastValue?.calendar == "cal-1")
        #expect(lastValue?.start == start)
        #expect(lastValue?.end == end)
        #expect(lastValue?.isAllDay == false)
        #expect(lastValue?.location == "Office")
        #expect(lastValue?.url?.absoluteString == "https://example.com")
        #expect(lastValue?.notes == "Agenda")
        #expect(lastValue?.alertOffset == nil)
        #expect(lastValue?.timeZone == dateProvider.calendar.timeZone)
    }

    @Test func testViewModel_initialState_selectedTimeZoneIsDateProviderTimeZone() {

        let timeZone = TimeZone(secondsFromGMT: -5 * 3600)!
        dateProvider.m_calendar = Calendar.gregorian.with(timeZone: timeZone)

        let viewModel = makeViewModel()

        #expect(viewModel.selectedTimeZoneIdentifier == timeZone.identifier)
    }

    @Test func testViewModel_saveEvent_passesSelectedTimeZone() {

        let calendarService = MockCalendarServiceProvider()
        calendarService.m_calendars = [.make(id: "cal-1")]

        let viewModel = makeViewModel(calendarService: calendarService)

        var lastValue: CreateEventArgs?
        _ = calendarService.spyCreateEventObservable.bind { lastValue = $0 }

        viewModel.title = "Meeting"
        viewModel.selectedTimeZoneIdentifier = "America/Sao_Paulo"
        viewModel.saveEvent()

        #expect(lastValue?.timeZone.identifier == "America/Sao_Paulo")
    }

    @Test func testViewModel_changingTimeZone_preservesWallClockTime() {

        let oldTimeZone = TimeZone(secondsFromGMT: 3 * 3600)!
        dateProvider.m_calendar = Calendar.gregorian.with(timeZone: oldTimeZone)

        let start: Date = .make(year: 2025, month: 10, day: 25, hour: 15, minute: 00, timeZone: oldTimeZone)

        let viewModel = makeViewModel(startDate: start)

        #expect(viewModel.startDate == .make(year: 2025, month: 10, day: 25, hour: 15, minute: 0, timeZone: oldTimeZone))

        viewModel.selectedTimeZoneIdentifier = "UTC"

        #expect(viewModel.startDate == .make(year: 2025, month: 10, day: 25, hour: 15, minute: 0, timeZone: .utc))
        #expect(viewModel.endDate == .make(year: 2025, month: 10, day: 25, hour: 16, minute: 0, timeZone: .utc))
    }

    @Test func testViewModel_changingEndDate_tracksDuration() {

        let viewModel = makeViewModel(
            startDate: .make(year: 2025, month: 10, day: 25, hour: 10)
        )

        viewModel.endDate = .make(year: 2025, month: 10, day: 25, hour: 12, minute: 0)

        viewModel.startDate = .make(year: 2025, month: 10, day: 25, hour: 13, minute: 0)

        #expect(viewModel.endDate == .make(year: 2025, month: 10, day: 25, hour: 15, minute: 0))
    }

    @Test func testViewModel_changingEndDate_invalid_doesNotUpdateDuration() {

        let viewModel = makeViewModel(
            startDate: .make(year: 2025, month: 10, day: 25, hour: 10)
        )

        viewModel.endDate = .make(year: 2025, month: 10, day: 25, hour: 12, minute: 0)
        viewModel.endDate = viewModel.startDate

        viewModel.startDate = .make(year: 2025, month: 10, day: 25, hour: 13, minute: 0)

        #expect(viewModel.endDate == .make(year: 2025, month: 10, day: 25, hour: 15, minute: 0))
    }

    @Test func testViewModel_isAllDay_changingStartDate_fixesInvalidEnd() {

        let viewModel = makeViewModel(
            startDate: .make(year: 2025, month: 10, day: 25, hour: 10)
        )

        viewModel.isAllDay = true
        viewModel.startDate = .make(year: 2025, month: 10, day: 26, at: .start)

        #expect(viewModel.startDate == .make(year: 2025, month: 10, day: 26, at: .start))
        #expect(viewModel.endDate == .make(year: 2025, month: 10, day: 26, at: .start))
    }

    @Test func testViewModel_isAllDay_changingStartDate_keepsValidEnd() {

        let viewModel = makeViewModel(
            startDate: .make(year: 2025, month: 10, day: 25, hour: 10)
        )

        viewModel.isAllDay = true

        #expect(viewModel.endDate == .make(year: 2025, month: 10, day: 25, at: .start))

        viewModel.startDate = .make(year: 2025, month: 10, day: 26, at: .start)

        #expect(viewModel.endDate == .make(year: 2025, month: 10, day: 26, at: .start))
    }

    @Test func testViewModel_initialState_selectedAlertIsNone() {

        let viewModel = makeViewModel()

        #expect(viewModel.selectedAlert == .none)
    }

    @Test func testViewModel_saveEvent_withNoAlertSelected() {

        let calendarService = MockCalendarServiceProvider()
        calendarService.m_calendars = [.make(id: "cal-1")]

        let viewModel = makeViewModel(calendarService: calendarService)

        var lastValue: CreateEventArgs?
        _ = calendarService.spyCreateEventObservable.bind { lastValue = $0 }

        viewModel.title = "Meeting"
        viewModel.saveEvent()

        #expect(lastValue?.alertOffset == nil)
    }

    @Test func testViewModel_saveEvent_withAlertSelected() {

        let calendarService = MockCalendarServiceProvider()
        calendarService.m_calendars = [.make(id: "cal-1")]

        let viewModel = makeViewModel(calendarService: calendarService)

        var lastValue: CreateEventArgs?
        _ = calendarService.spyCreateEventObservable.bind { lastValue = $0 }

        viewModel.title = "Meeting"
        viewModel.selectedAlert = .tenMinutesBefore
        viewModel.saveEvent()

        #expect(lastValue?.alertOffset == -600)
    }

    @Test func testViewModel_saveEvent_withAtTimeOfEventAlert() {

        let calendarService = MockCalendarServiceProvider()
        calendarService.m_calendars = [.make(id: "cal-1")]

        let viewModel = makeViewModel(calendarService: calendarService)

        var lastValue: CreateEventArgs?
        _ = calendarService.spyCreateEventObservable.bind { lastValue = $0 }

        viewModel.title = "Meeting"
        viewModel.selectedAlert = .atTimeOfEvent
        viewModel.saveEvent()

        #expect(lastValue?.alertOffset == 0)
    }

    @Test func testViewModel_saveEvent_withError() {

        let calendarService = FailingEventCalendarService()
        calendarService.m_calendars = [.make()]

        let viewModel = makeViewModel(calendarService: calendarService)

        viewModel.title = "Meeting"
        viewModel.saveEvent()

        #expect(viewModel.isErrorVisible)
        #expect(viewModel.error?.localizedDescription == "Creation failed")

        viewModel.dismissError()
        #expect(viewModel.isErrorVisible == false)
        #expect(viewModel.error == nil)
    }

    @Test func testViewModel_saveEvent_withSuccess_shouldCloseWindow() async {

        let calendarService = MockCalendarServiceProvider()
        calendarService.m_calendars = [.make()]

        let expectation = expectation(description: "Should close window")

        let viewModel = makeViewModel(calendarService: calendarService)

        viewModel.onCloseConfirmed = expectation.fulfill
        viewModel.title = "Meeting"
        viewModel.saveEvent()

        await fulfillment(of: [expectation])
    }

    @Test func testViewModel_saveEvent_withError_shouldNotCloseWindow() async {

        let calendarService = FailingEventCalendarService()
        calendarService.m_calendars = [.make()]

        let expectation = expectation(description: "Should not close window")
        expectation.isInverted = true

        let viewModel = makeViewModel(calendarService: calendarService)

        viewModel.onCloseConfirmed = expectation.fulfill
        viewModel.title = "Meeting"
        viewModel.saveEvent()

        await fulfillment(of: [expectation])
    }

    @Test func testViewModel_withCloseRequested_withInvalidInput_shouldCloseWindow() async {

        let expectation = expectation(description: "Should not call confirmation callback")
        expectation.isInverted = true

        let viewModel = makeViewModel()

        viewModel.onCloseConfirmed = expectation.fulfill

        #expect(viewModel.requestWindowClose())
        #expect(viewModel.isCloseConfirmationVisible == false)

        await fulfillment(of: [expectation])
    }

    @Test func testViewModel_withCloseRequested_withValidInput_shouldAskForConfirmation() async {

        let notCloseExpectation = expectation(description: "Should not close window")
        notCloseExpectation.isInverted = true

        let closeExpectation = expectation(description: "Should close window")

        let calendarService = MockCalendarServiceProvider()
        calendarService.m_calendars = [.make(id: "cal-1")]

        let viewModel = makeViewModel(calendarService: calendarService)

        viewModel.onCloseConfirmed = notCloseExpectation.fulfill
        viewModel.title = "Meeting"

        #expect(viewModel.requestWindowClose() == false)
        #expect(viewModel.isCloseConfirmationVisible)

        await fulfillment(of: [notCloseExpectation])

        viewModel.onCloseConfirmed = closeExpectation.fulfill
        viewModel.confirmClose()

        await fulfillment(of: [closeExpectation])
        #expect(viewModel.isCloseConfirmationVisible == false)
    }

    @Test func testViewModel_withCloseRequested_withInvalidDateRange_shouldAskForConfirmation() async {

        let notCloseExpectation = expectation(description: "Should not close window")
        notCloseExpectation.isInverted = true

        let calendarService = MockCalendarServiceProvider()
        calendarService.m_calendars = [.make(id: "cal-1")]

        let viewModel = makeViewModel(calendarService: calendarService)

        viewModel.onCloseConfirmed = notCloseExpectation.fulfill
        viewModel.title = "Meeting"
        viewModel.notes = "Agenda"
        viewModel.endDate = viewModel.startDate

        #expect(viewModel.hasValidInput == false)
        #expect(viewModel.requestWindowClose() == false)
        #expect(viewModel.isCloseConfirmationVisible)

        await fulfillment(of: [notCloseExpectation])
    }

    @Test func testViewModel_withCloseRequested_withNotesOnly_shouldAskForConfirmation() async {

        let notCloseExpectation = expectation(description: "Should not close window")
        notCloseExpectation.isInverted = true

        let viewModel = makeViewModel()

        viewModel.onCloseConfirmed = notCloseExpectation.fulfill
        viewModel.notes = "Some notes"

        #expect(viewModel.requestWindowClose() == false)
        #expect(viewModel.isCloseConfirmationVisible)

        await fulfillment(of: [notCloseExpectation])
    }

    @Test func testViewModel_withCloseRequested_withLocationOnly_shouldAskForConfirmation() async {

        let notCloseExpectation = expectation(description: "Should not close window")
        notCloseExpectation.isInverted = true

        let viewModel = makeViewModel()

        viewModel.onCloseConfirmed = notCloseExpectation.fulfill
        viewModel.location = "Office"

        #expect(viewModel.requestWindowClose() == false)
        #expect(viewModel.isCloseConfirmationVisible)

        await fulfillment(of: [notCloseExpectation])
    }

    @Test func testViewModel_withCloseRequested_withWhitespaceOnly_shouldCloseWindow() async {

        let expectation = expectation(description: "Should not call confirmation callback")
        expectation.isInverted = true

        let viewModel = makeViewModel()

        viewModel.onCloseConfirmed = expectation.fulfill
        viewModel.title = "   "
        viewModel.notes = "   "

        #expect(viewModel.requestWindowClose())
        #expect(viewModel.isCloseConfirmationVisible == false)

        await fulfillment(of: [expectation])
    }

    @Test func testViewModel_calendars_withDefault_shouldSelectDefaultCalendar() {

        let calendarService = MockCalendarServiceProvider()
        calendarService.m_calendars = [
            .make(id: "cal-1", title: "Work"),
            .make(id: "cal-2", title: "Personal"),
        ]
        calendarService.m_defaultCalendarId = "cal-2"

        let viewModel = makeViewModel(calendarService: calendarService)

        #expect(viewModel.selectedCalendarId == "cal-2")
    }

    @Test func testViewModel_calendars_shouldGroupByAccount() {

        let calendarService = MockCalendarServiceProvider()
        calendarService.m_calendars = [
            .make(id: "cal-1", account: "iCloud", title: "Work"),
            .make(id: "cal-2", account: "iCloud", title: "Personal"),
            .make(id: "cal-3", account: "Google", title: "Tasks"),
        ]

        let viewModel = makeViewModel(calendarService: calendarService)

        #expect(viewModel.calendarSections.count == 2)
        #expect(viewModel.calendarSections[0].account.title == "Google")
        #expect(viewModel.calendarSections[1].account.title == "iCloud")
    }

    @Test func testViewModel_saveEvent_shouldPassSelectedCalendar() {

        let calendarService = MockCalendarServiceProvider()
        calendarService.m_calendars = [
            .make(id: "cal-1", title: "Work"),
            .make(id: "cal-2", title: "Personal"),
        ]
        calendarService.m_defaultCalendarId = "cal-1"

        let viewModel = makeViewModel(calendarService: calendarService)

        var lastValue: CreateEventArgs?
        _ = calendarService.spyCreateEventObservable.bind { lastValue = $0 }

        viewModel.title = "Meeting"
        viewModel.selectedCalendarId = "cal-2"
        viewModel.saveEvent()

        #expect(lastValue?.calendar == "cal-2")
    }

    @Test func editAllDayEventUsesOriginalOccurrenceAndInclusiveEnd() {
        let originalCalendar = CalendarModel.make(id: "original")
        let otherCalendar = CalendarModel.make(id: "default")
        let start: Date = .make(year: 2026, month: 12, day: 11)
        let exclusiveEnd: Date = .make(year: 2026, month: 12, day: 13)
        let inclusiveEnd: Date = .make(year: 2026, month: 12, day: 12)
        let event = EventModel.make(
            id: "recurring",
            start: start,
            end: exclusiveEnd,
            title: "Planning / Work",
            location: "Office",
            notes: "Bring agenda",
            url: URL(string: "https://example.com"),
            isAllDay: true,
            calendar: originalCalendar,
            timeZone: .utc,
            hasRecurrenceRules: true,
            alertOffset: -900
        )
        let service = MockCalendarServiceProvider(calendars: [otherCalendar, originalCalendar])
        service.m_defaultCalendarId = otherCalendar.id
        let dateProvider = MockDateProvider(calendar: .gregorian.with(timeZone: .utc), now: start)
        let viewModel = EventEditorViewModel(
            startDate: start,
            dateProvider: dateProvider,
            calendarService: service,
            settings: MockEventEditorSettings(naturalLanguage: true),
            scheduler: CurrentThreadScheduler.instance,
            editingEvent: event
        )

        #expect(viewModel.isEditing)
        #expect(viewModel.title == event.title)
        #expect(viewModel.location == "Office")
        #expect(viewModel.url == "https://example.com")
        #expect(viewModel.notes == "Bring agenda")
        #expect(viewModel.selectedCalendarId == "original")
        #expect(viewModel.selectedAlert == .fifteenMinutesBefore)
        #expect(viewModel.endDate == inclusiveEnd)
        #expect(viewModel.requestWindowClose())

        let movedStart: Date = .make(year: 2026, month: 12, day: 15)
        viewModel.startDate = movedStart
        #expect(!viewModel.requestWindowClose())

        let bag = DisposeBag()
        var args: UpdateEventArgs?
        var didCreate = false
        service.spyUpdateEventObservable.subscribe(onNext: { args = $0 }).disposed(by: bag)
        service.spyCreateEventObservable.subscribe(onNext: { _ in didCreate = true }).disposed(by: bag)
        viewModel.saveEvent()

        #expect(args?.id == "recurring")
        #expect(args?.occurrenceDate == start)
        #expect(args?.start == movedStart)
        #expect(args?.end == movedStart)
        #expect(args?.title == event.title)
        #expect(args?.alertOffset == -900)
        #expect(!didCreate)
    }

    @Test func editMidnightToMidnightTimedEventTitleOnlyPreservesRawSchedulingMetadata() {
        let calendar = CalendarModel.make(id: "work")
        let start: Date = .make(year: 2026, month: 12, day: 11, hour: 0, minute: 0, timeZone: .utc)
        let end: Date = .make(year: 2026, month: 12, day: 12, hour: 0, minute: 0, timeZone: .utc)
        let event = EventModel.make(
            id: "midnight-timed",
            start: start,
            end: end,
            title: "Out of office",
            isAllDay: true,
            calendar: calendar,
            timeZone: nil,
            rawIsAllDay: false,
            rawTimeZone: nil,
            eventIdentifier: "ek-event-id",
            occurrenceDate: start
        )
        let service = MockCalendarServiceProvider(calendars: [calendar])
        service.m_defaultCalendarId = calendar.id
        let dateProvider = MockDateProvider(calendar: .gregorian.with(timeZone: .utc), now: start)
        let viewModel = EventEditorViewModel(
            startDate: start,
            dateProvider: dateProvider,
            calendarService: service,
            settings: MockEventEditorSettings(naturalLanguage: false),
            scheduler: CurrentThreadScheduler.instance,
            editingEvent: event
        )

        #expect(!viewModel.isAllDay)

        let bag = DisposeBag()
        var args: UpdateEventArgs?
        service.spyUpdateEventObservable.subscribe(onNext: { args = $0 }).disposed(by: bag)

        viewModel.title = "Out of office (PM)"
        viewModel.saveEvent()

        #expect(args?.id == "midnight-timed")
        #expect(args?.eventIdentifier == "ek-event-id")
        #expect(args?.occurrenceDate == start)
        #expect(args?.title == "Out of office (PM)")
        #expect(args?.isAllDay == false)
        #expect(args?.timeZone == nil)
        #expect(args?.fields == [.title])
    }

    // MARK: - Factory

    func makeViewModel(
        startDate: Date? = nil,
        dateProvider: DateProviding? = nil,
        calendarService: CalendarServiceProviding = MockCalendarServiceProvider(),
    ) -> EventEditorViewModel {
        EventEditorViewModel(
            startDate: startDate ?? dateProvider?.now ?? self.dateProvider.now,
            dateProvider: dateProvider ?? self.dateProvider,
            calendarService: calendarService,
            settings: MockEventEditorSettings(naturalLanguage: false),
            scheduler: CurrentThreadScheduler.instance
        )
    }
}

private class FailingEventCalendarService: MockCalendarServiceProvider {

    override func createEvent(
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
    ) -> Completable {
        .error(.unexpected("Creation failed"))
    }
}
