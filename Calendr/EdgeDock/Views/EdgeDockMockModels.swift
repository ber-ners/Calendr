//
//  EdgeDockMockModels.swift
//  Calendr
//
//  Created for Margin Edge Dock (Phase 1).
//  Public macOS APIs only.
//

import AppKit

/// Phase 1 module kinds displayed in the Edge Dock Rail.
enum EdgeDockModuleKind: String, CaseIterable, Equatable, Sendable {
    case date
    case tasks
    case events
    case inbox
    case quickAdd
}

/// Mock module model used in Phase 1 before Phase 3 EventKit / RxSwift integration.
struct EdgeDockMockModule: Identifiable, Equatable {
    let id: String
    let kind: EdgeDockModuleKind
    let title: String
    let badgeText: String
    let subtitle: String
    let progress: Double?
    let accentColor: NSColor
    let sampleItems: [String]
    let supportsInput: Bool

    static let phase1MockModules: [EdgeDockMockModule] = [
        EdgeDockMockModule(
            id: "date",
            kind: .date,
            title: "Date",
            badgeText: "12",
            subtitle: "Sat · Dec",
            progress: nil,
            accentColor: .systemRed,
            sampleItems: [
                "All-day · Design Review",
                "Lunar · Nov 3",
                "Week 50 · Q4"
            ],
            supportsInput: false
        ),
        EdgeDockMockModule(
            id: "tasks",
            kind: .tasks,
            title: "Tasks",
            badgeText: "3/5",
            subtitle: "2 due today",
            progress: 0.6,
            accentColor: .systemBlue,
            sampleItems: [
                "[ ] Verify EdgeDock passthrough",
                "[ ] Test non-activating Bubble focus",
                "[x] Audit public macOS APIs",
                "[x] Rasterize Retina maskImage",
                "[x] Build Rail cell layout"
            ],
            supportsInput: true
        ),
        EdgeDockMockModule(
            id: "events",
            kind: .events,
            title: "Events",
            badgeText: "3",
            subtitle: "in 25m",
            progress: nil,
            accentColor: .systemOrange,
            sampleItems: [
                "10:30 AM · Edge Dock Sync (in 25m)",
                "02:00 PM · AppKit Architecture Review",
                "04:30 PM · Phase 1 Device Check"
            ],
            supportsInput: false
        ),
        EdgeDockMockModule(
            id: "inbox",
            kind: .inbox,
            title: "Inbox",
            badgeText: "4",
            subtitle: "4 notes",
            progress: nil,
            accentColor: .systemPurple,
            sampleItems: [
                "Check multi-display negative coordinates",
                "Test Escape key focus restoration",
                "Measure idle CPU in Activity Monitor",
                "Prepare Phase 2 spring curve notes"
            ],
            supportsInput: true
        ),
        EdgeDockMockModule(
            id: "quickAdd",
            kind: .quickAdd,
            title: "Quick Add",
            badgeText: "+",
            subtitle: "Capture",
            progress: nil,
            accentColor: .systemGreen,
            sampleItems: [
                "Type below to test non-activating input",
                "Press Return to submit mock item",
                "Press Esc to close bubble cleanly"
            ],
            supportsInput: true
        )
    ]
}
