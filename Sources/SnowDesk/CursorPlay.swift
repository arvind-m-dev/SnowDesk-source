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
    private var until: CGFloat = 0
    private var patience: CGFloat = 0
    private(set) var reaction: CGFloat = 0
    private(set) var pounce = false

    mutating func sample(at now: CGFloat, inside: Bool, speed: CGFloat) {
        if !inside {
            movedAt = -.infinity
            until = 0
        } else if speed > 28 {
            movedAt = now
        }
    }

    func interested(at now: CGFloat) -> Bool {
        now < until && now - movedAt <= patience
    }

    /// Roll on independent intervals, never once per display frame.
    mutating func invite(at now: CGFloat, distance: CGFloat, playfulness: CGFloat,
                         energy: CGFloat, fatigue: CGFloat, kitten: Bool) -> Bool {
        guard now >= nextDecision, now-movedAt < 0.38, distance < 33 else { return false }
        let eagerness = (0.55 + 0.5*playfulness) * energy * (1-0.5*fatigue)
        let chance = (distance < 6 ? 0.84 : distance < 15 ? 0.48 : 0.19) * eagerness
        nextDecision = now + 0.65 + random()*1.25
        guard random() < min(0.92,chance) else { return false }
        reaction = 0.13 + random()*0.44
        patience = 0.75 + random()*1.2
        until = now + 2.3 + random() * (kitten ? 5.6 : 3.9)
        pounce = random() < 0.2 + 0.46*playfulness
        nextDecision = until + 2 + random() * (kitten ? 5 : 9)
        return true
    }

    /// Aim slightly ahead of the pointer, limiting overshoot on fast flicks.
    static func aim(_ point: CGPoint, velocity: CGVector, unit: CGFloat) -> CGFloat {
        point.x + max(-unit,min(unit,velocity.dx * 0.075))
    }
}
