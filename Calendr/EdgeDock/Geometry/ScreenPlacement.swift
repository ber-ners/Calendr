import AppKit

/// Converts AppKit global coordinates to and from a top-left coordinate space.
/// Use the target display frame for local coordinates or the primary display frame for global coordinates.
public enum ScreenPlacement {
    public static func convertToTopLeft(_ point: CGPoint, relativeTo frame: CGRect) -> CGPoint {
        CGPoint(x: point.x - frame.minX, y: frame.maxY - point.y)
    }

    public static func convertFromTopLeft(_ point: CGPoint, relativeTo frame: CGRect) -> CGPoint {
        CGPoint(x: frame.minX + point.x, y: frame.maxY - point.y)
    }

    public static func convertToTopLeft(_ rect: CGRect, relativeTo frame: CGRect) -> CGRect {
        let topLeft = CGPoint(x: rect.minX, y: rect.maxY)
        return CGRect(origin: convertToTopLeft(topLeft, relativeTo: frame), size: rect.size)
    }

    public static func convertFromTopLeft(_ rect: CGRect, relativeTo frame: CGRect) -> CGRect {
        let bottomLeft = CGPoint(x: rect.minX, y: rect.maxY)
        return CGRect(origin: convertFromTopLeft(bottomLeft, relativeTo: frame), size: rect.size)
    }
}

/// A display and its usable work area captured in AppKit global coordinates.
public struct DisplayGeometry: Equatable {
    public let frame: CGRect
    public let visibleFrame: CGRect

    public init(frame: CGRect, visibleFrame: CGRect) {
        self.frame = frame
        self.visibleFrame = visibleFrame
    }

    public var localBounds: CGRect {
        CGRect(origin: .zero, size: frame.size)
    }

    public var localWorkArea: CGRect {
        ScreenPlacement.convertToTopLeft(visibleFrame, relativeTo: frame)
    }

    public func globalBounds(relativeTo primaryFrame: CGRect) -> CGRect {
        ScreenPlacement.convertToTopLeft(frame, relativeTo: primaryFrame)
    }

    public func globalWorkArea(relativeTo primaryFrame: CGRect) -> CGRect {
        ScreenPlacement.convertToTopLeft(visibleFrame, relativeTo: primaryFrame)
    }
}

public extension NSScreen {
    var edgeDockGeometry: DisplayGeometry {
        DisplayGeometry(frame: frame, visibleFrame: visibleFrame)
    }
}
