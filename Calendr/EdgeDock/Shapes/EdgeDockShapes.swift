import CoreGraphics

// Adapted from Token Monitor. See the MIT notice in EdgeDockMetrics.swift.

/// Silhouettes in flipped view coordinates, with the origin at the top left.
public enum EdgeDockShapes {
    public static func railPath(
        width: CGFloat, height: CGFloat, side: EdgeDockSide = .right, shoulder: CGFloat, radius: CGFloat,
        open: Bool = false, floatingProgress: CGFloat = 0
    ) -> CGPath {
        let w = max(0, width)
        let h = max(0, height)
        let s = max(0, min(shoulder, h / 2))
        let spread = max(0, min(w * 0.53, w - radius))
        let bodyHalfHeight = (h - 2 * s) / 2
        let r = max(0, min(radius, bodyHalfHeight, w - spread))
        let cap = min(w / 2, bodyHalfHeight)
        let progress = max(0, min(1, floatingProgress))

        func morph(_ attached: CGFloat, _ floating: CGFloat) -> CGFloat {
            attached + (floating - attached) * progress
        }

        // Preserve the cell column while the shoulders recede into the capsule.
        let corner = morph(r, cap)
        let innerX = morph(w - spread, w - cap)
        let shoulderControlX = morph(w * 0.75, w - cap * arc)
        let shoulderControlY = morph(s * 0.76, s + cap * arc)
        let edgeY = morph(0, s + cap)
        let path = ShapePath(width: w, side: side)
        path.move(w, edgeY)
        path.curve(innerX, s, w, shoulderControlY, shoulderControlX, s)
        path.line(corner, s)
        path.curve(0, s + corner, corner * arc, s, 0, s + corner * arc)
        path.line(0, h - s - corner)
        path.curve(corner, h - s, 0, h - s - corner * arc, corner * arc, h - s)
        path.line(innerX, h - s)
        path.curve(w, h - edgeY, shoulderControlX, h - s, w, h - shoulderControlY)
        if !open || progress > 0 { path.path.closeSubpath() }
        return path.path
    }

    public static func peekPath(
        width: CGFloat, height: CGFloat, side: EdgeDockSide = .right, open: Bool = false,
        handleWidth: CGFloat? = nil, handleLength: CGFloat? = nil
    ) -> CGPath {
        let w = max(0, width)
        let h = max(0, height)
        let x = w - max(0, min(w, handleWidth ?? w))
        let top = (h - max(0, min(h, handleLength ?? h))) / 2
        let bottom = h - top
        let r = min(w - x, (bottom - top) / 2, 5)
        let path = ShapePath(width: w, side: side)
        path.move(w, top)
        path.line(x + r, top)
        path.curve(x, top + r, x + r * arc, top, x, top + r * arc)
        path.line(x, bottom - r)
        path.curve(x + r, bottom, x, bottom - r * arc, x + r * arc, bottom)
        path.line(w, bottom)
        if !open { path.path.closeSubpath() }
        return path.path
    }

    public static func bubblePath(
        width: CGFloat, height: CGFloat, side: EdgeDockSide = .right, tail: CGFloat, tailY: CGFloat,
        neck: CGFloat, radius: CGFloat
    ) -> CGPath {
        let w = max(0, width)
        let h = max(0, height)
        let tailLength = max(0, min(w, tail))
        let bodyWidth = w - tailLength
        // Keep the antialiased outline inside the window at the tail tip.
        let tipX = max(bodyWidth, w - 1)
        let r = max(0, min(radius, h / 2, bodyWidth / 2))
        let n = max(0, min(neck, (h - 2 * r) / 2))
        let tipY = max(r + n, min(h - r - n, tailY.isFinite ? tailY : h / 2))

        let path = ShapePath(width: w, side: side)
        path.move(r, 0)
        path.line(bodyWidth - r, 0)
        path.curve(bodyWidth, r, bodyWidth - r * arc, 0, bodyWidth, r * arc)
        path.line(bodyWidth, tipY - n)
        path.curve(tipX, tipY, bodyWidth, tipY - n * 0.4, bodyWidth + tailLength * 0.5, tipY - 1.5)
        path.curve(bodyWidth, tipY + n, bodyWidth + tailLength * 0.5, tipY + 1.5, bodyWidth, tipY + n * 0.4)
        path.line(bodyWidth, h - r)
        path.curve(bodyWidth - r, h, bodyWidth, h - r * arc, bodyWidth - r * arc, h)
        path.line(r, h)
        path.curve(0, h - r, r * arc, h, 0, h - r * arc)
        path.line(0, r)
        path.curve(r, 0, 0, r * arc, r * arc, 0)
        path.path.closeSubpath()
        return path.path
    }

    public static func cardPath(width: CGFloat, height: CGFloat, y: CGFloat = 0, radius: CGFloat = 14) -> CGPath {
        let w = max(0, width)
        let h = max(0, height)
        let r = max(0, min(radius, w / 2, h / 2))
        let bottom = y + h
        let path = ShapePath(width: w, side: .right)
        path.move(r, y)
        path.line(w - r, y)
        path.curve(w, y + r, w - r * arc, y, w, y + r * arc)
        path.line(w, bottom - r)
        path.curve(w - r, bottom, w, bottom - r * arc, w - r * arc, bottom)
        path.line(r, bottom)
        path.curve(0, bottom - r, r * arc, bottom, 0, bottom - r * arc)
        path.line(0, y + r)
        path.curve(r, y, 0, y + r * arc, r * arc, y)
        path.path.closeSubpath()
        return path.path
    }
}

private let arc: CGFloat = 0.448

private struct ShapePath {
    let path = CGMutablePath()
    private let transform: CGAffineTransform

    init(width: CGFloat, side: EdgeDockSide) {
        transform = side == .left ? CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: width, ty: 0) : .identity
    }

    func move(_ x: CGFloat, _ y: CGFloat) {
        path.move(to: CGPoint(x: x, y: y), transform: transform)
    }

    func line(_ x: CGFloat, _ y: CGFloat) {
        path.addLine(to: CGPoint(x: x, y: y), transform: transform)
    }

    func curve(_ x: CGFloat, _ y: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
        path.addCurve(
            to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2), transform: transform
        )
    }
}
