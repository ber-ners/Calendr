import Foundation

// Adapted from Token Monitor's cardSpring.js. See the MIT notice in EdgeDockMetrics.swift.
struct EdgeDockSpring {
    static let durationMs = 650
    static let response = 0.5
    static let damping = 0.86

    struct Frame: Equatable {
        var y: CGFloat = 0
        var height: CGFloat = 0
        var tailY: CGFloat = 0
    }

    struct Sample {
        let frame: Frame
        let velocity: Frame
        let settled: Bool
    }

    let from: Frame
    let target: Frame
    /// The velocity at the start of this motion, in points per second.
    let initialVelocity: Frame

    func sample(elapsed: TimeInterval, reduceMotion: Bool = false) -> Sample {
        if reduceMotion || elapsed >= Double(Self.durationMs) / 1_000 {
            return Sample(frame: target, velocity: Frame(), settled: true)
        }
        let seconds = max(0, elapsed)
        let omega = 2 * Double.pi / Self.response
        let decayRate = Self.damping * omega
        let frequency = omega * sqrt(1 - Self.damping * Self.damping)
        let decay = exp(-decayRate * seconds)
        let cosine = cos(frequency * seconds)
        let sine = sin(frequency * seconds)

        func channel(_ keyPath: KeyPath<Frame, CGFloat>) -> (position: CGFloat, velocity: CGFloat) {
            let destination = Double(target[keyPath: keyPath])
            let displacement = Double(from[keyPath: keyPath]) - destination
            let speed = Double(initialVelocity[keyPath: keyPath])
            let b = (speed + decayRate * displacement) / frequency
            let position = destination + decay * (displacement * cosine + b * sine)
            let velocity = decay * ((frequency * b - decayRate * displacement) * cosine
                - (frequency * displacement + decayRate * b) * sine)
            return (CGFloat(position), CGFloat(velocity))
        }

        let y = channel(\.y)
        let height = channel(\.height)
        let tailY = channel(\.tailY)
        return Sample(
            frame: Frame(y: y.position, height: height.position, tailY: tailY.position),
            velocity: Frame(y: y.velocity, height: height.velocity, tailY: tailY.velocity),
            settled: false
        )
    }
}
