import CoreGraphics
import Foundation
import Testing
@testable import Calendr

struct EdgeDockPlacementStoreTests {
    private func isolatedStore() -> (store: EdgeDockPlacementStore, defaults: UserDefaults, suite: String) {
        let suite = "EdgeDockPlacementStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (EdgeDockPlacementStore(defaults: defaults), defaults, suite)
    }

    @Test func freshStoreUsesAutoHideRightEdgeDefaultOffsetAndMediumSize() {
        let (store, defaults, suite) = isolatedStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = store.settings
        #expect(settings.mode == .autoHide)
        #expect(settings.placement == .init(side: .right, offset: 0.3, floatingX: nil))
        #expect(settings.size == .medium)
        #expect(settings.customScale == 1)
        #expect(settings.scale == 1)
        #expect(store.preferredDisplayID == nil)
        #expect(store.placement(for: nil) == settings.placement)
        #expect(store.placement(for: 42) == settings.placement)
    }

    @Test func placementClampsOffsetAndFloatingXAndRejectsNonFiniteValues() {
        #expect(EdgeDockPlacementStore.Placement(offset: -0.5).offset == 0)
        #expect(EdgeDockPlacementStore.Placement(offset: 1.4).offset == 1)
        #expect(EdgeDockPlacementStore.Placement(offset: 0.3).offset == 0.3)
        #expect(EdgeDockPlacementStore.Placement(offset: .nan).offset == EdgeDockGeometry.defaultOffset)
        #expect(EdgeDockPlacementStore.Placement(offset: .infinity).offset == EdgeDockGeometry.defaultOffset)

        #expect(EdgeDockPlacementStore.Placement(floatingX: -0.1).floatingX == 0)
        #expect(EdgeDockPlacementStore.Placement(floatingX: 1.2).floatingX == 1)
        #expect(EdgeDockPlacementStore.Placement(floatingX: .nan).floatingX == nil)
        #expect(EdgeDockPlacementStore.Placement(floatingX: .infinity).floatingX == nil)
        #expect(EdgeDockPlacementStore.Placement(floatingX: 0).floatingX == 0)
        #expect(EdgeDockPlacementStore.Placement(floatingX: 0.42).floatingX == 0.42)
    }

    @Test func customScaleClampsToRangeAndRoundsToFivePercentSteps() {
        #expect(EdgeDockPlacementStore.Settings(customScale: 0).customScale == 0.75)
        #expect(EdgeDockPlacementStore.Settings(customScale: 9).customScale == 1.5)
        #expect(EdgeDockPlacementStore.Settings(customScale: .nan).customScale == 1)
        #expect(EdgeDockPlacementStore.Settings(customScale: .infinity).customScale == 1)
        #expect(EdgeDockPlacementStore.Settings(customScale: 1.27).customScale == 1.25)
        #expect(EdgeDockPlacementStore.Settings(customScale: 1.28).customScale == 1.3)

        #expect(EdgeDockPlacementStore.Settings(size: .small).scale == 0.85)
        #expect(EdgeDockPlacementStore.Settings(size: .medium).scale == 1)
        #expect(EdgeDockPlacementStore.Settings(size: .large).scale == 1.25)
        #expect(EdgeDockPlacementStore.Settings(size: .custom).scale == 1)
        #expect(EdgeDockPlacementStore.Settings(size: .custom, customScale: 1.28).scale == 1.3)
    }

    @Test func floatingXIsPersistedAndClearsWhenTheRailSnapsBackToTheEdge() {
        let (store, defaults, suite) = isolatedStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        store.savePlacement(.init(side: .left, offset: 0.7, floatingX: 0.42), for: 7)
        let reopened = EdgeDockPlacementStore(defaults: defaults)
        #expect(reopened.placement(for: 7) == .init(side: .left, offset: 0.7, floatingX: 0.42))
        #expect(reopened.preferredDisplayID == 7)

        reopened.savePlacement(.init(side: .right, offset: 0.3, floatingX: nil), for: 7)
        let snapped = EdgeDockPlacementStore(defaults: defaults)
        #expect(snapped.placement(for: 7) == .init(side: .right, offset: 0.3, floatingX: nil))
        #expect(snapped.placement(for: 7).floatingX == nil)
    }

    @Test func displayOverridesAreKeyedByDisplayIDAndIndependentOfGlobalPlacement() {
        let (store, defaults, suite) = isolatedStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        store.settings = .init(
            mode: .always,
            placement: .init(side: .left, offset: 0.8, floatingX: 0.6),
            size: .large,
            customScale: 1.1
        )
        store.savePlacement(.init(side: .right, offset: 0.2, floatingX: 0.1), for: 101)
        store.savePlacement(.init(side: .left, offset: 0.9, floatingX: nil), for: 202)

        let reopened = EdgeDockPlacementStore(defaults: defaults)
        #expect(reopened.settings.mode == .always)
        #expect(reopened.settings.placement == .init(side: .left, offset: 0.8, floatingX: 0.6))
        #expect(reopened.settings.size == .large)
        #expect(reopened.settings.customScale == 1.1)
        #expect(reopened.preferredDisplayID == 202)
        #expect(reopened.placement(for: 101) == .init(side: .right, offset: 0.2, floatingX: 0.1))
        #expect(reopened.placement(for: 202) == .init(side: .left, offset: 0.9, floatingX: nil))
        #expect(reopened.placement(for: 303) == reopened.settings.placement)

        // Updating the global placement only changes displays without an explicit override.
        reopened.settings = .init(placement: .init(side: .right, offset: 0.5, floatingX: nil))
        #expect(reopened.placement(for: 101).side == .right)
        #expect(reopened.placement(for: 101).offset == 0.2)
        #expect(reopened.placement(for: 101).floatingX == 0.1)
        #expect(reopened.placement(for: 202).side == .left)
        #expect(reopened.placement(for: 202).offset == 0.9)
        #expect(reopened.placement(for: 303) == .init(side: .right, offset: 0.5, floatingX: nil))
        #expect(reopened.preferredDisplayID == 202)
    }

    @Test func choosingScreenEdgeDocksSavedPlacementsAndPreservesTheirOffsets() {
        let (store, defaults, suite) = isolatedStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        store.settings = .init(placement: .init(side: .left, offset: 0.8, floatingX: 0.6))
        store.savePlacement(.init(side: .right, offset: 0.2, floatingX: 0.1), for: 101)
        store.savePlacement(.init(side: .right, offset: 0.9), for: 202)

        store.dockSavedPlacements(on: .left)

        let reopened = EdgeDockPlacementStore(defaults: defaults)
        #expect(reopened.placement(for: 101) == .init(side: .left, offset: 0.2))
        #expect(reopened.placement(for: 202) == .init(side: .left, offset: 0.9))
        #expect(reopened.placement(for: 303) == .init(side: .left, offset: 0.8))
        #expect(reopened.preferredDisplayID == 202)
    }
}
