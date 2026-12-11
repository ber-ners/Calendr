import Testing
@testable import Calendr

struct EdgeDockSpringTests {
    private static let epsilon = 0.000_001

    @Test func springConstantsMatchTheDampedMotionBaseline() {
        #expect(EdgeDockSpring.durationMs == 650)
        #expect(EdgeDockSpring.response == 0.5)
        #expect(EdgeDockSpring.damping == 0.86)
    }

    @Test func nonPositiveElapsedStartsAtFromWithTheSuppliedVelocity() {
        let from = EdgeDockSpring.Frame(y: 100, height: 240, tailY: 90)
        let target = EdgeDockSpring.Frame(y: 300, height: 180, tailY: 50)
        let velocity = EdgeDockSpring.Frame(y: 40, height: -15, tailY: -8)
        let spring = EdgeDockSpring(from: from, target: target, initialVelocity: velocity)

        for elapsed in [-1.0, 0.0] {
            let sample = spring.sample(elapsed: elapsed)
            #expect(sample.frame == from)
            #expect(!sample.settled)
            #expect(abs(sample.velocity.y - velocity.y) < Self.epsilon)
            #expect(abs(sample.velocity.height - velocity.height) < Self.epsilon)
            #expect(abs(sample.velocity.tailY - velocity.tailY) < Self.epsilon)
        }
    }

    @Test func springSettlesAtTargetWithZeroVelocityAtSixHundredFiftyMilliseconds() {
        let from = EdgeDockSpring.Frame(y: 100, height: 240, tailY: 90)
        let target = EdgeDockSpring.Frame(y: 300, height: 180, tailY: 50)
        let spring = EdgeDockSpring(from: from, target: target, initialVelocity: .init(y: 120, height: -60, tailY: 30))

        for elapsed in [0.649, 0.6499] {
            let sample = spring.sample(elapsed: elapsed)
            #expect(!sample.settled)
            #expect(sample.frame != target)
        }

        for elapsed in [0.65, 0.7, 1.0] {
            let sample = spring.sample(elapsed: elapsed)
            #expect(sample.settled)
            #expect(sample.frame == target)
            #expect(sample.velocity == .init())
        }
    }

    @Test func reduceMotionSnapsImmediatelyAtTenMilliseconds() {
        let from = EdgeDockSpring.Frame(y: 100, height: 240, tailY: 90)
        let target = EdgeDockSpring.Frame(y: 300, height: 180, tailY: 50)
        let spring = EdgeDockSpring(from: from, target: target, initialVelocity: .init(y: 120, height: -60, tailY: 30))

        for elapsed in [0.0, 0.01] {
            let sample = spring.sample(elapsed: elapsed, reduceMotion: true)
            #expect(sample.settled)
            #expect(sample.frame == target)
            #expect(sample.velocity == .init())
        }

        let normal = spring.sample(elapsed: 0.01)
        #expect(!normal.settled)
        #expect(normal.frame != target)
    }

    @Test func midFlightRedirectionCarriesVelocityWithoutJumpingBackward() {
        let start = EdgeDockSpring.Frame(y: 200, height: 280, tailY: 110)
        let firstTarget = EdgeDockSpring.Frame(y: 350, height: 190, tailY: 65)
        let spring = EdgeDockSpring(from: start, target: firstTarget, initialVelocity: .init())
        let middle = spring.sample(elapsed: 0.12)
        #expect(middle.frame.y > start.y)
        #expect(middle.frame.height < start.height)
        #expect(middle.frame.tailY < start.tailY)
        #expect(middle.velocity.y > 0)
        #expect(middle.velocity.height < 0)
        #expect(middle.velocity.tailY < 0)

        let reverse = EdgeDockSpring(from: middle.frame, target: start, initialVelocity: middle.velocity)
        let redirected = reverse.sample(elapsed: 0)
        #expect(redirected.frame == middle.frame)
        #expect(abs(redirected.velocity.y - middle.velocity.y) < Self.epsilon)
        #expect(abs(redirected.velocity.height - middle.velocity.height) < Self.epsilon)
        #expect(abs(redirected.velocity.tailY - middle.velocity.tailY) < Self.epsilon)

        // Each channel keeps moving in the direction of the carried velocity right after redirection.
        for elapsed in [0.001, 0.005, 0.01, 0.025, 0.05] {
            let sample = reverse.sample(elapsed: elapsed)
            #expect(sample.frame.y >= middle.frame.y - Self.epsilon)
            #expect(sample.frame.height <= middle.frame.height + Self.epsilon)
            #expect(sample.frame.tailY <= middle.frame.tailY + Self.epsilon)
        }

        #expect(!reverse.sample(elapsed: 0.649).settled)
        let settled = reverse.sample(elapsed: 0.65)
        #expect(settled.settled)
        #expect(settled.frame == start)
        #expect(settled.velocity == .init())
    }
}
