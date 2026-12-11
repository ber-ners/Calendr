//
//  EdgeDockStateTests.swift
//  Calendr
//

import Testing
@testable import Calendr

class EdgeDockStateTests {

    // MARK: - Dwell reveal

    @Test func testTick_hiddenRevealsAfterEdgeTriggerDwell() {
        var state = EdgeDockState()
        let trigger = EdgeDockState.Input(inTrigger: true)

        #expect(state.tick(input: trigger, now: 0) == [])
        #expect(state.snapshot.dwellSince == 0)
        #expect(state.snapshot.revealed == false)
        #expect(state.tick(input: trigger, now: 0.139) == [])
        #expect(state.tick(input: trigger, now: 0.14) == [.reveal])
        #expect(state.snapshot.revealed == true)
    }

    @Test func testTick_hiddenRevealsAfterPeekHandleDwell() {
        var state = EdgeDockState()
        let peek = EdgeDockState.Input(inPeek: true)

        #expect(state.tick(input: peek, now: 10) == [])
        #expect(state.tick(input: peek, now: 10.059) == [])
        #expect(state.tick(input: peek, now: 10.06) == [.reveal])
    }

    @Test func testTick_hiddenUsesShorterPeekDelayWhenBothZonesActive() {
        var state = EdgeDockState()
        let both = EdgeDockState.Input(inTrigger: true, inPeek: true)

        #expect(state.tick(input: both, now: 0) == [])
        #expect(state.tick(input: both, now: 0.059) == [])
        #expect(state.tick(input: both, now: 0.06) == [.reveal])
    }

    @Test func testTick_hiddenUsesFullDelayForWakeZone() {
        var state = EdgeDockState()
        let wake = EdgeDockState.Input(inWake: true)

        #expect(state.tick(input: wake, now: 0) == [])
        #expect(state.tick(input: wake, now: 0.139) == [])
        #expect(state.tick(input: wake, now: 0.14) == [.reveal])
    }

    @Test func testTick_abortsDwellWhenPointerLeavesEarly() {
        var state = EdgeDockState()

        #expect(state.tick(input: .init(inTrigger: true), now: 0) == [])
        #expect(state.snapshot.dwellSince == 0)
        #expect(state.tick(input: .init(), now: 0.05) == [])
        #expect(state.snapshot.dwellSince == nil)

        #expect(state.tick(input: .init(inTrigger: true), now: 0.2) == [])
        #expect(state.snapshot.dwellSince == 0.2)
        #expect(state.tick(input: .init(inTrigger: true), now: 0.339) == [])
        #expect(state.tick(input: .init(inTrigger: true), now: 0.34) == [.reveal])
    }

    @Test func testTick_hiddenClearsDwellWhenNoEdgeZoneActive() {
        var state = EdgeDockState()

        #expect(state.tick(input: .init(inTrigger: true), now: 0) == [])
        #expect(state.tick(input: .init(inRail: true), now: 0.05) == [])
        #expect(state.snapshot.dwellSince == nil)
        #expect(state.tick(input: .init(inTrigger: true), now: 1) == [])
        #expect(state.tick(input: .init(inTrigger: true), now: 1.14) == [.reveal])
    }

    // MARK: - Dragging

    @Test func testTick_draggingSuppressesReveal() {
        var state = EdgeDockState()
        let dragging = EdgeDockState.Input(dragging: true, inTrigger: true, inPeek: true)

        #expect(state.tick(input: dragging, now: 0) == [])
        #expect(state.tick(input: dragging, now: 5) == [])
        #expect(state.snapshot.revealed == false)
        #expect(state.snapshot.dwellSince == nil)
    }

    @Test func testTick_draggingSuppressesRetractAndClearsLeaveTimer() {
        var state = EdgeDockState()
        #expect(state.reveal() == [.reveal])
        #expect(state.tick(input: .init(), now: 0) == [])
        #expect(state.snapshot.leaveSince == 0)

        let dragging = EdgeDockState.Input(dragging: true)
        #expect(state.tick(input: dragging, now: 1) == [])
        #expect(state.snapshot.leaveSince == nil)
        #expect(state.tick(input: dragging, now: 3) == [])
        #expect(state.snapshot.revealed == true)
    }

    // MARK: - Retract / corridor

    @Test func testTick_retractsAfterHideDelayWhenPointerLeaves() {
        var state = EdgeDockState()
        #expect(state.reveal() == [.reveal])
        #expect(state.tick(input: .init(), now: 0) == [])
        #expect(state.snapshot.leaveSince == 0)
        #expect(state.tick(input: .init(), now: 0.319) == [])
        #expect(state.snapshot.revealed == true)
        #expect(state.tick(input: .init(), now: 0.32) == [.retract])
        #expect(state.snapshot.revealed == false)
    }

    @Test func testTick_corridorResetsLeaveTimerAndKeepsRailOpen() {
        var state = EdgeDockState()
        #expect(state.reveal() == [.reveal])
        #expect(state.tick(input: .init(), now: 0) == [])
        #expect(state.snapshot.leaveSince == 0)

        #expect(state.tick(input: .init(inCorridor: true), now: 0.2) == [])
        #expect(state.snapshot.leaveSince == nil)
        #expect(state.snapshot.revealed == true)

        #expect(state.tick(input: .init(), now: 0.21) == [])
        #expect(state.snapshot.leaveSince == 0.21)
        #expect(state.tick(input: .init(), now: 0.529) == [])
        #expect(state.tick(input: .init(), now: 0.53) == [.retract])
    }

    @Test func testTick_stayingInCorridorKeepsRailOpenPastHideDelay() {
        var state = EdgeDockState()
        #expect(state.reveal() == [.reveal])

        #expect(state.tick(input: .init(inCorridor: true), now: 0) == [])
        #expect(state.tick(input: .init(inCorridor: true), now: 1) == [])
        #expect(state.snapshot.revealed == true)
        #expect(state.snapshot.leaveSince == nil)
    }

    @Test func testTick_insideDockZonesAndTriggerResetLeaveTimer() {
        let inputs: [EdgeDockState.Input] = [
            .init(inRail: true), .init(inBubble: true), .init(inCorridor: true), .init(inTrigger: true)
        ]

        for input in inputs {
            var state = EdgeDockState()
            #expect(state.reveal() == [.reveal])
            #expect(state.tick(input: .init(), now: 0) == [])
            #expect(state.snapshot.leaveSince == 0)

            #expect(state.tick(input: input, now: 0.2) == [])
            #expect(state.snapshot.leaveSince == nil)
        }
    }

    // MARK: - Bubble intent

    @Test func testTick_bubbleOpensAfterIntentDelay() {
        var state = EdgeDockState()
        #expect(state.reveal() == [.reveal])
        let hover = EdgeDockState.Input(inRail: true, cellIndex: 1)

        #expect(state.tick(input: hover, now: 0) == [])
        #expect(state.snapshot.candidate == 1)
        #expect(state.snapshot.candidateSince == 0)
        #expect(state.tick(input: hover, now: 0.069) == [])
        #expect(state.snapshot.cell == nil)
        #expect(state.tick(input: hover, now: 0.07) == [.bubble(1)])
        #expect(state.snapshot.cell == 1)
        #expect(state.snapshot.candidate == nil)
    }

    @Test func testTick_bubbleDelayRestartsForDifferentCandidate() {
        var state = EdgeDockState()
        #expect(state.reveal() == [.reveal])

        #expect(state.tick(input: .init(inRail: true, cellIndex: 1), now: 0) == [])
        #expect(state.tick(input: .init(inRail: true, cellIndex: 2), now: 0.05) == [])
        #expect(state.snapshot.candidate == 2)
        #expect(state.snapshot.candidateSince == 0.05)
        #expect(state.tick(input: .init(inRail: true, cellIndex: 2), now: 0.119) == [])
        #expect(state.tick(input: .init(inRail: true, cellIndex: 2), now: 0.12) == [.bubble(2)])
    }

    @Test func testTick_bubbleSwitchesImmediatelyWhenAlreadyOpen() {
        var state = EdgeDockState()
        #expect(state.reveal() == [.reveal])
        #expect(state.tick(input: .init(inRail: true, cellIndex: 1), now: 0) == [])
        #expect(state.tick(input: .init(inRail: true, cellIndex: 1), now: 0.07) == [.bubble(1)])

        #expect(state.tick(input: .init(inRail: true, cellIndex: 2), now: 0.071) == [.bubble(2)])
        #expect(state.snapshot.cell == 2)
        #expect(state.snapshot.candidate == nil)

        #expect(state.tick(input: .init(inRail: true, cellIndex: 2), now: 0.5) == [])
        #expect(state.snapshot.cell == 2)
    }

    // MARK: - Explicit control

    @Test func testReveal_setsPinnedAndIsIdempotent() {
        var state = EdgeDockState()

        #expect(state.reveal(pinned: true) == [.reveal])
        #expect(state.snapshot.revealed == true)
        #expect(state.snapshot.pinned == true)

        #expect(state.reveal(pinned: false) == [])
        #expect(state.snapshot.pinned == false)
        #expect(state.snapshot.revealed == true)
    }

    @Test func testTogglePin_revealsWhenHiddenAndTogglesWhenOpen() {
        var state = EdgeDockState()

        #expect(state.togglePin() == [.reveal])
        #expect(state.snapshot.revealed == true)
        #expect(state.snapshot.pinned == true)

        #expect(state.togglePin() == [])
        #expect(state.snapshot.pinned == false)

        #expect(state.togglePin() == [])
        #expect(state.snapshot.pinned == true)
    }

    @Test func testRetract_closesBubbleAndEmitsRetract() {
        var state = EdgeDockState()
        #expect(state.reveal() == [.reveal])
        state.focusCell(3)
        #expect(state.snapshot.cell == 3)

        #expect(state.retract() == [.bubble(nil), .retract])
        #expect(state.snapshot.revealed == false)
        #expect(state.snapshot.pinned == false)
        #expect(state.snapshot.cell == nil)
        #expect(state.retract() == [])
    }

    @Test func testRetract_clearsPinnedFlag() {
        var state = EdgeDockState()
        #expect(state.reveal(pinned: true) == [.reveal])

        #expect(state.retract() == [.retract])
        #expect(state.snapshot.pinned == false)
    }

    @Test func testSetAlways_revealsWhenHiddenAndIsIdempotentWhenOpen() {
        var state = EdgeDockState()

        #expect(state.setAlways(true) == [.reveal])
        #expect(state.snapshot.always == true)
        #expect(state.snapshot.revealed == true)
        #expect(state.snapshot.pinned == false)

        #expect(state.setAlways(false) == [])
        #expect(state.snapshot.always == false)
    }

    @Test func testSetAlways_doesNotRevealWhenAlreadyOpen() {
        var state = EdgeDockState()
        #expect(state.reveal() == [.reveal])

        #expect(state.setAlways(true) == [])
        #expect(state.snapshot.always == true)
    }

    @Test func testRetract_withAlwaysKeepsRailOpenAndOnlyClosesBubble() {
        var state = EdgeDockState()
        #expect(state.setAlways(true) == [.reveal])
        state.focusCell(2)

        #expect(state.retract() == [.bubble(nil)])
        #expect(state.snapshot.revealed == true)
        #expect(state.snapshot.cell == nil)
        #expect(state.snapshot.always == true)
    }

    @Test func testTick_withAlwaysDismissesBubbleAfterHideDelayWithoutRetractingRail() {
        var state = EdgeDockState()
        #expect(state.reveal() == [.reveal])
        #expect(state.setAlways(true) == [])
        state.focusCell(1)

        #expect(state.tick(input: .init(), now: 0) == [])
        #expect(state.tick(input: .init(), now: 0.319) == [])
        #expect(state.tick(input: .init(), now: 0.32) == [.bubble(nil)])
        #expect(state.snapshot.revealed == true)
        #expect(state.snapshot.cell == nil)
    }

    @Test func testTick_withPinnedRailDismissesBubbleButStaysOpen() {
        var state = EdgeDockState()
        #expect(state.reveal(pinned: true) == [.reveal])
        state.focusCell(1)

        #expect(state.tick(input: .init(), now: 0) == [])
        #expect(state.tick(input: .init(), now: 0.32) == [.bubble(nil)])
        #expect(state.snapshot.revealed == true)
        #expect(state.snapshot.cell == nil)
    }

    @Test func testFocusCell_setsCellAndClearsCandidate() {
        var state = EdgeDockState()
        #expect(state.reveal() == [.reveal])
        #expect(state.tick(input: .init(inRail: true, cellIndex: 2), now: 0) == [])
        #expect(state.snapshot.candidate == 2)

        state.focusCell(4)
        #expect(state.snapshot.cell == 4)
        #expect(state.snapshot.candidate == nil)
        #expect(state.snapshot.candidateSince == nil)

        state.focusCell(nil)
        #expect(state.snapshot.cell == nil)
    }

    @Test func testFocusCell_clearsLeaveTimer() {
        var state = EdgeDockState()
        #expect(state.reveal() == [.reveal])
        #expect(state.tick(input: .init(), now: 5) == [])
        #expect(state.snapshot.leaveSince == 5)

        state.focusCell(0)
        #expect(state.snapshot.leaveSince == nil)
    }

    @Test func testClampCell_closesBubbleForOutOfRangeCell() {
        var state = EdgeDockState()
        #expect(state.reveal() == [.reveal])
        state.focusCell(5)

        #expect(state.clampCell(count: 5) == [.bubble(nil)])
        #expect(state.snapshot.cell == nil)
        #expect(state.clampCell(count: 5) == [])
    }

    @Test func testClampCell_clearsOutOfRangeCandidateAndKeepsValidCell() {
        var state = EdgeDockState()
        #expect(state.reveal() == [.reveal])
        #expect(state.tick(input: .init(inRail: true, cellIndex: 7), now: 0) == [])
        #expect(state.snapshot.candidate == 7)

        #expect(state.clampCell(count: 3) == [])
        #expect(state.snapshot.candidate == nil)

        state.focusCell(2)
        #expect(state.clampCell(count: 3) == [])
        #expect(state.snapshot.cell == 2)
    }
}
