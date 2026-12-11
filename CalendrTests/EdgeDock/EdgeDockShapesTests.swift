//
//  EdgeDockShapesTests.swift
//  Calendr
//

import CoreGraphics
import Testing
@testable import Calendr

private struct PathElement {
    let type: Int32
    let points: [CGPoint]
}

/// CGPathElementType is exposed as a raw value: 0 move, 1 line, 2 quad curve, 3 curve, 4 close.
private func pathElements(_ path: CGPath) -> [PathElement] {
    var result: [PathElement] = []
    path.applyWithBlock { pointer in
        let element = pointer.pointee
        let count: Int
        switch element.type.rawValue {
        case 0, 1: count = 1
        case 2: count = 2
        case 3: count = 3
        default: count = 0
        }
        var points: [CGPoint] = []
        for index in 0..<count { points.append(element.points[index]) }
        result.append(PathElement(type: element.type.rawValue, points: points))
    }
    return result
}

private func closeSubpathCount(_ path: CGPath) -> Int {
    pathElements(path).filter { $0.type == 4 }.count
}

class EdgeDockShapesTests {

    // MARK: - railPath

    @Test func testRailPath_boundingBoxMatchesWidthAndHeightOnBothSides() {
        for side in [EdgeDockSide.right, .left] {
            let closed = EdgeDockShapes.railPath(
                width: 64, height: 264, side: side, shoulder: 28, radius: 20, open: false
            )
            #expect(closed.boundingBox == CGRect(x: 0, y: 0, width: 64, height: 264))

            let open = EdgeDockShapes.railPath(
                width: 64, height: 264, side: side, shoulder: 28, radius: 20, open: true
            )
            #expect(open.boundingBox == CGRect(x: 0, y: 0, width: 64, height: 264))
        }
    }

    @Test func testRailPath_openFlagControlsSubpathClosure() {
        for side in [EdgeDockSide.right, .left] {
            let closed = EdgeDockShapes.railPath(
                width: 64, height: 264, side: side, shoulder: 28, radius: 20, open: false
            )
            let open = EdgeDockShapes.railPath(
                width: 64, height: 264, side: side, shoulder: 28, radius: 20, open: true
            )
            #expect(closeSubpathCount(closed) == 1)
            #expect(closeSubpathCount(open) == 0)
        }
    }

    @Test func testRailPath_floatingProgressMorphsShouldersIntoCapsule() {
        var startY: [CGFloat] = []
        var innerX: [CGFloat] = []
        var cornerX: [CGFloat] = []

        for progress: CGFloat in [0, 0.5, 1] {
            let path = EdgeDockShapes.railPath(
                width: 64, height: 264, side: .right, shoulder: 28, radius: 20,
                open: false, floatingProgress: progress
            )
            let elements = pathElements(path)
            #expect(path.boundingBox.width == 64)

            // move endpoint (edgeY), first curve endpoint (innerX, shoulder), then corner line.
            // For curve elements, points[2] is the endpoint; points[0] and [1] are control points.
            startY.append(elements[0].points[0].y)
            innerX.append(elements[1].points[2].x)
            cornerX.append(elements[2].points[0].x)
        }

        #expect(abs(startY[0] - 0) < 0.01)
        #expect(abs(startY[1] - 30) < 0.01)
        #expect(abs(startY[2] - 60) < 0.01)

        #expect(abs(innerX[0] - 30.08) < 0.01)
        #expect(abs(innerX[1] - 31.04) < 0.01)
        #expect(abs(innerX[2] - 32) < 0.01)

        #expect(abs(cornerX[0] - 20) < 0.01)
        #expect(abs(cornerX[1] - 26) < 0.01)
        #expect(abs(cornerX[2] - 32) < 0.01)
    }

    @Test func testRailPath_floatingCapsuleRecedesShouldersOnBothSides() {
        for side in [EdgeDockSide.right, .left] {
            let path = EdgeDockShapes.railPath(
                width: 64, height: 264, side: side, shoulder: 28, radius: 20,
                open: false, floatingProgress: 1
            )
            #expect(path.boundingBox == CGRect(x: 0, y: 28, width: 64, height: 208))
        }
    }

    // MARK: - peekPath

    @Test func testPeekPath_defaultHandleBoundsAreMirroredAcrossSides() {
        let right = EdgeDockShapes.peekPath(width: 10, height: 88, side: .right, handleWidth: 6, handleLength: 72)
        let left = EdgeDockShapes.peekPath(width: 10, height: 88, side: .left, handleWidth: 6, handleLength: 72)

        #expect(right.boundingBox == CGRect(x: 4, y: 8, width: 6, height: 72))
        #expect(left.boundingBox == CGRect(x: 0, y: 8, width: 6, height: 72))
        #expect(closeSubpathCount(right) == 1)
        #expect(closeSubpathCount(left) == 1)
    }

    @Test func testPeekPath_openFlagControlsSubpathClosure() {
        let open = EdgeDockShapes.peekPath(width: 10, height: 88, side: .right, open: true)
        let closed = EdgeDockShapes.peekPath(width: 10, height: 88, side: .right, open: false)

        #expect(closeSubpathCount(open) == 0)
        #expect(closeSubpathCount(closed) == 1)
        #expect(open.boundingBox == closed.boundingBox)
    }

    @Test func testPeekPath_smallerHandleCenteredInsideFrame() {
        let right = EdgeDockShapes.peekPath(
            width: 10, height: 88, side: .right, handleWidth: 4, handleLength: 40
        )
        let left = EdgeDockShapes.peekPath(
            width: 10, height: 88, side: .left, handleWidth: 4, handleLength: 40
        )

        #expect(right.boundingBox == CGRect(x: 6, y: 24, width: 4, height: 40))
        #expect(left.boundingBox == CGRect(x: 0, y: 24, width: 4, height: 40))
        #expect(right.boundingBox.midY == 44)
        #expect(left.boundingBox.midY == 44)
    }

    // MARK: - bubblePath

    @Test func testBubblePath_tipStaysInsetOnePointFromWindowEdge() {
        let right = EdgeDockShapes.bubblePath(
            width: 320, height: 200, side: .right, tail: 12, tailY: 100, neck: 18, radius: 18
        )
        #expect(right.boundingBox.maxX <= 320 - 1 + 0.01)
        #expect(right.boundingBox.minX == 0)
        #expect(right.boundingBox.minY == 0)
        #expect(right.boundingBox.maxY == 200)

        let left = EdgeDockShapes.bubblePath(
            width: 320, height: 200, side: .left, tail: 12, tailY: 100, neck: 18, radius: 18
        )
        #expect(left.boundingBox.minX >= 1 - 0.01)
        #expect(left.boundingBox.width == right.boundingBox.width)
        #expect(left.boundingBox.height == right.boundingBox.height)
    }

    @Test func testBubblePath_tailYClampsAtTopAndBottomScreenEdges() {
        func tipY(side: EdgeDockSide, tailY: CGFloat) -> CGFloat {
            let path = EdgeDockShapes.bubblePath(
                width: 320, height: 200, side: side, tail: 12, tailY: tailY, neck: 18, radius: 18
            )
            // The fifth element is a curve; points[2] is its endpoint, the tail tip at (tipX, tipY).
            return pathElements(path)[4].points[2].y
        }

        #expect(abs(tipY(side: .right, tailY: 0) - 36) < 0.01)
        #expect(abs(tipY(side: .right, tailY: 100) - 100) < 0.01)
        #expect(abs(tipY(side: .right, tailY: 200) - 164) < 0.01)
        #expect(abs(tipY(side: .left, tailY: 0) - 36) < 0.01)
        #expect(abs(tipY(side: .left, tailY: 200) - 164) < 0.01)
        #expect(abs(tipY(side: .right, tailY: .nan) - 100) < 0.01)
    }

    // MARK: - cardPath

    @Test func testCardPath_dimensionsAndNonEmptyBounds() {
        let path = EdgeDockShapes.cardPath(width: 200, height: 100, radius: 14)

        #expect(path.boundingBox == CGRect(x: 0, y: 0, width: 200, height: 100))
        #expect(path.boundingBox.width > 0)
        #expect(path.boundingBox.height > 0)
        #expect(closeSubpathCount(path) == 1)
    }

    @Test func testCardPath_respectsVerticalOffsetAndClampsRadius() {
        let offset = EdgeDockShapes.cardPath(width: 200, height: 100, y: 50, radius: 14)
        #expect(offset.boundingBox == CGRect(x: 0, y: 50, width: 200, height: 100))

        let largeRadius = EdgeDockShapes.cardPath(width: 200, height: 100, radius: 1000)
        #expect(largeRadius.boundingBox == CGRect(x: 0, y: 0, width: 200, height: 100))
    }
}
