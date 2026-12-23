import CoreGraphics

/// Attention is local to a cat. Motion briefly remains interesting after the
/// mouse stops, so a short flick can be noticed even at the idle frame rate.
struct CursorPlay {
    private let random: () -> CGFloat

    init(random: @escaping () -> CGFloat = { .random(in:0..<1) }) {
        self.random = random
    }

    private var movedAt: CGFloat = -.infinity
    private var nextDecision: CGFloat = 0
    private(set) var reaction: CGFloat = 0

    mutating func sample(at now: CGFloat, inside: Bool, speed: CGFloat) {
        if !inside {
            movedAt = -.infinity
            nextDecision = 0
        } else if speed > 5 {
            movedAt = now
        }
    }

    func interested(at now: CGFloat) -> Bool {
        now-movedAt < 1.6
    }

    /// Follow across the display without a random veto or a distance limit.
    /// A short response delay keeps the cat from twitching on every sample.
    mutating func invite(at now: CGFloat) -> Bool {
        guard now >= nextDecision, now-movedAt < 0.4 else { return false }
        reaction = 0.08 + random()*0.10
        nextDecision = now + 0.4
        return true
    }

    /// Aim slightly ahead of the pointer, limiting overshoot on fast flicks.
    static func aim(_ point: CGPoint, velocity: CGVector, unit: CGFloat) -> CGFloat {
        point.x + max(-unit,min(unit,velocity.dx * 0.075))
    }
}
