import CoreGraphics
import Foundation

final class EdgeDockPlacementStore {
    struct Placement: Equatable {
        let side: EdgeDockSide
        let offset: Double
        let floatingX: Double?

        init(side: EdgeDockSide = .right, offset: Double = EdgeDockGeometry.defaultOffset, floatingX: Double? = nil) {
            self.side = side
            self.offset = fraction(offset) ?? EdgeDockGeometry.defaultOffset
            self.floatingX = floatingX.flatMap(fraction)
        }

        fileprivate init(_ values: [String: Any], fallback: Placement = .init()) {
            self.init(
                side: (values["side"] as? String).flatMap(EdgeDockSide.init(rawValue:)) ?? fallback.side,
                offset: (values["offset"] as? Double).flatMap(fraction) ?? fallback.offset,
                floatingX: values.isEmpty ? fallback.floatingX : values["floatingX"] as? Double
            )
        }

        fileprivate var values: [String: Any] {
            var values: [String: Any] = ["side": side.rawValue, "offset": offset]
            values["floatingX"] = floatingX
            return values
        }
    }

    struct Settings: Equatable {
        let mode: EdgeDockMode
        let placement: Placement
        let size: EdgeDockSize
        let customScale: Double

        init(mode: EdgeDockMode = .autoHide, placement: Placement = .init(), size: EdgeDockSize = .medium, customScale: Double = 1) {
            self.mode = mode
            self.placement = placement
            self.size = size
            let scale = customScale.isFinite ? max(0.75, min(1.5, customScale)) : 1
            self.customScale = (scale * 20).rounded() / 20
        }

        var scale: Double {
            switch size {
            case .small: 0.85
            case .medium: 1
            case .large: 1.25
            case .custom: customScale
            }
        }
    }

    static let storageKey = "Margin.EdgeDock"
    let defaults: UserDefaults
    private let localStorage: LocalStorageProvider

    init(defaults: UserDefaults = .standard, localStorage: LocalStorageProvider? = nil) {
        self.defaults = defaults
        self.localStorage = localStorage ?? LocalStorageProvider(storage: defaults)
    }

    var settings: Settings {
        get {
            let values = values
            return Settings(
                mode: EdgeDockMode(rawValue: localStorage.edgeDockMode) ?? .autoHide,
                placement: Placement(
                    side: EdgeDockSide(rawValue: localStorage.edgeDockSide) ?? .right,
                    offset: values["offset"] as? Double ?? EdgeDockGeometry.defaultOffset,
                    floatingX: values["floatingX"] as? Double
                ),
                size: EdgeDockSize(rawValue: localStorage.edgeDockSize) ?? .medium,
                customScale: values["customScale"] as? Double ?? 1
            )
        }
        set {
            var values = values
            values["offset"] = newValue.placement.offset
            values["floatingX"] = newValue.placement.floatingX
            values["customScale"] = newValue.customScale
            localStorage.edgeDockMode = newValue.mode.rawValue
            localStorage.edgeDockSide = newValue.placement.side.rawValue
            localStorage.edgeDockSize = newValue.size.rawValue
            save(values)
        }
    }

    var preferredDisplayID: CGDirectDisplayID? {
        (values["preferredDisplay"] as? String).flatMap(CGDirectDisplayID.init)
    }

    func placement(for displayID: CGDirectDisplayID?) -> Placement {
        let fallback = settings.placement
        guard let displayID, let overrides = values["displays"] as? [String: [String: Any]],
              let placement = overrides[String(displayID)] else { return fallback }
        return Placement(placement, fallback: fallback)
    }

    func savePlacement(_ placement: Placement, for displayID: CGDirectDisplayID) {
        var values = values
        var overrides = values["displays"] as? [String: [String: Any]] ?? [:]
        overrides[String(displayID)] = placement.values
        values["displays"] = overrides
        values["preferredDisplay"] = String(displayID)
        save(values)
    }

    /// An explicit Screen Edge preference docks each saved placement while preserving its offset.
    func dockSavedPlacements(on side: EdgeDockSide) {
        var values = values
        values.removeValue(forKey: "floatingX")
        if let placements = values["displays"] as? [String: [String: Any]] {
            values["displays"] = placements.mapValues { saved in
                let placement = Placement(saved)
                return Placement(side: side, offset: placement.offset).values
            }
        }
        save(values)
    }

    private var values: [String: Any] {
        defaults.dictionary(forKey: Self.storageKey) ?? [:]
    }

    private func save(_ values: [String: Any]) {
        defaults.set(values, forKey: Self.storageKey)
    }
}

private func fraction(_ value: Double) -> Double? {
    value.isFinite ? max(0, min(1, value)) : nil
}
