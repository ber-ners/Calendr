//
//  ScreenPlacementTests.swift
//  Calendr
//

import AppKit
import Testing
@testable import Calendr

private func assertRoundTrip(rect: CGRect, frame: CGRect) {
    let local = ScreenPlacement.convertToTopLeft(rect, relativeTo: frame)
    #expect(ScreenPlacement.convertFromTopLeft(local, relativeTo: frame) == rect)
}

class ScreenPlacementTests {

    // MARK: - Point conversion

    @Test func testConvertToTopLeft_points() {
        let primary = CGRect(x: 0, y: 0, width: 1440, height: 900)
        #expect(ScreenPlacement.convertToTopLeft(CGPoint(x: 0, y: 900), relativeTo: primary) == CGPoint(x: 0, y: 0))
        #expect(ScreenPlacement.convertToTopLeft(CGPoint(x: 1440, y: 0), relativeTo: primary) == CGPoint(x: 1440, y: 900))
        #expect(ScreenPlacement.convertToTopLeft(CGPoint(x: 100, y: 200), relativeTo: primary) == CGPoint(x: 100, y: 700))
        #expect(ScreenPlacement.convertToTopLeft(CGPoint(x: 720, y: 450), relativeTo: primary) == CGPoint(x: 720, y: 450))

        let leftDisplay = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        #expect(ScreenPlacement.convertToTopLeft(CGPoint(x: -1920, y: 1080), relativeTo: leftDisplay) == CGPoint(x: 0, y: 0))
        #expect(ScreenPlacement.convertToTopLeft(CGPoint(x: 0, y: 0), relativeTo: leftDisplay) == CGPoint(x: 1920, y: 1080))
        #expect(ScreenPlacement.convertToTopLeft(CGPoint(x: -1000, y: 500), relativeTo: leftDisplay) == CGPoint(x: 920, y: 580))

        let belowDisplay = CGRect(x: 0, y: -1080, width: 1920, height: 1080)
        #expect(ScreenPlacement.convertToTopLeft(CGPoint(x: 0, y: 0), relativeTo: belowDisplay) == CGPoint(x: 0, y: 0))
        #expect(ScreenPlacement.convertToTopLeft(CGPoint(x: 0, y: -1080), relativeTo: belowDisplay) == CGPoint(x: 0, y: 1080))
        #expect(ScreenPlacement.convertToTopLeft(CGPoint(x: 500, y: -500), relativeTo: belowDisplay) == CGPoint(x: 500, y: 500))
    }

    @Test func testConvertFromTopLeft_points() {
        let primary = CGRect(x: 0, y: 0, width: 1440, height: 900)
        #expect(ScreenPlacement.convertFromTopLeft(CGPoint(x: 0, y: 0), relativeTo: primary) == CGPoint(x: 0, y: 900))
        #expect(ScreenPlacement.convertFromTopLeft(CGPoint(x: 1440, y: 900), relativeTo: primary) == CGPoint(x: 1440, y: 0))
        #expect(ScreenPlacement.convertFromTopLeft(CGPoint(x: 720, y: 450), relativeTo: primary) == CGPoint(x: 720, y: 450))

        let leftDisplay = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        #expect(ScreenPlacement.convertFromTopLeft(CGPoint(x: 0, y: 0), relativeTo: leftDisplay) == CGPoint(x: -1920, y: 1080))

        let belowDisplay = CGRect(x: 0, y: -1080, width: 1920, height: 1080)
        #expect(ScreenPlacement.convertFromTopLeft(CGPoint(x: 0, y: 1080), relativeTo: belowDisplay) == CGPoint(x: 0, y: -1080))
    }

    @Test func testPointConversion_roundTripsAcrossDisplayOrigins() {
        let frames = [
            CGRect(x: 0, y: 0, width: 1440, height: 900),
            CGRect(x: -1920, y: 0, width: 1920, height: 1080),
            CGRect(x: 0, y: -1080, width: 1920, height: 1080)
        ]
        let points = [
            CGPoint(x: 0, y: 0), CGPoint(x: 1376, y: 194),
            CGPoint(x: -1800, y: 1055), CGPoint(x: 500, y: -500)
        ]

        for frame in frames {
            for point in points {
                let local = ScreenPlacement.convertToTopLeft(point, relativeTo: frame)
                #expect(ScreenPlacement.convertFromTopLeft(local, relativeTo: frame) == point)
            }
        }
    }

    // MARK: - Rect conversion

    @Test func testConvertToTopLeft_andFromTopLeft_rects() {
        let frame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let rect = CGRect(x: 100, y: 200, width: 300, height: 400)

        let local = ScreenPlacement.convertToTopLeft(rect, relativeTo: frame)
        #expect(local == CGRect(x: 100, y: 300, width: 300, height: 400))
        #expect(ScreenPlacement.convertFromTopLeft(local, relativeTo: frame) == rect)
    }

    @Test func testRectConversion_roundTripsAcrossDisplayOrigins() {
        let primary = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let leftDisplay = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let belowDisplay = CGRect(x: 0, y: -1080, width: 1920, height: 1080)

        for (rect, frame) in [
            (CGRect(x: 100, y: 200, width: 300, height: 400), primary),
            (CGRect(x: -1800, y: 100, width: 400, height: 300), leftDisplay),
            (CGRect(x: 100, y: -900, width: 300, height: 400), belowDisplay)
        ] {
            assertRoundTrip(rect: rect, frame: frame)
        }
    }

    // MARK: - DisplayGeometry

    @Test func testDisplayGeometry_primaryDisplayWithMenuBarAndDockInsets() {
        let display = DisplayGeometry(
            frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 25, width: 1440, height: 848)
        )
        let primary = display.frame

        #expect(display.localBounds == CGRect(x: 0, y: 0, width: 1440, height: 900))
        #expect(display.localWorkArea == CGRect(x: 0, y: 27, width: 1440, height: 848))
        #expect(display.globalBounds(relativeTo: primary) == CGRect(x: 0, y: 0, width: 1440, height: 900))
        #expect(display.globalWorkArea(relativeTo: primary) == CGRect(x: 0, y: 27, width: 1440, height: 848))
    }

    @Test func testDisplayGeometry_secondaryDisplayOnLeftWithNegativeX() {
        let display = DisplayGeometry(
            frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: -1920, y: 25, width: 1920, height: 1028)
        )
        let primary = CGRect(x: 0, y: 0, width: 1440, height: 900)

        #expect(display.localBounds == CGRect(x: 0, y: 0, width: 1920, height: 1080))
        #expect(display.localWorkArea == CGRect(x: 0, y: 27, width: 1920, height: 1028))
        #expect(display.globalBounds(relativeTo: primary) == CGRect(x: -1920, y: -180, width: 1920, height: 1080))
        #expect(display.globalWorkArea(relativeTo: primary) == CGRect(x: -1920, y: -153, width: 1920, height: 1028))
    }

    @Test func testDisplayGeometry_secondaryDisplayBelowWithNegativeY() {
        let display = DisplayGeometry(
            frame: CGRect(x: 0, y: -1080, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 0, y: -1055, width: 1920, height: 1028)
        )
        let primary = CGRect(x: 0, y: 0, width: 1440, height: 900)

        #expect(display.localBounds == CGRect(x: 0, y: 0, width: 1920, height: 1080))
        #expect(display.localWorkArea == CGRect(x: 0, y: 27, width: 1920, height: 1028))
        #expect(display.globalBounds(relativeTo: primary) == CGRect(x: 0, y: 900, width: 1920, height: 1080))
        #expect(display.globalWorkArea(relativeTo: primary) == CGRect(x: 0, y: 927, width: 1920, height: 1028))
    }

    @Test func testDisplayGeometry_allSpacesRoundTripToOriginalRect() {
        let displays = [
            DisplayGeometry(
                frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                visibleFrame: CGRect(x: 0, y: 25, width: 1440, height: 848)
            ),
            DisplayGeometry(
                frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080),
                visibleFrame: CGRect(x: -1920, y: 25, width: 1920, height: 1028)
            ),
            DisplayGeometry(
                frame: CGRect(x: 0, y: -1080, width: 1920, height: 1080),
                visibleFrame: CGRect(x: 0, y: -1055, width: 1920, height: 1028)
            )
        ]
        let primary = displays[0].frame

        for display in displays {
            assertRoundTrip(rect: display.frame, frame: display.frame)
            assertRoundTrip(rect: display.visibleFrame, frame: display.frame)
            assertRoundTrip(rect: display.frame, frame: primary)
            assertRoundTrip(rect: display.visibleFrame, frame: primary)

            #expect(display.localWorkArea.size == display.visibleFrame.size)
            #expect(display.globalWorkArea(relativeTo: primary).size == display.visibleFrame.size)
        }
    }
}
