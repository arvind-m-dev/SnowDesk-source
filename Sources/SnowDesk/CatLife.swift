import Foundation

/// Stable preferences from the profile, with short-lived moods driven by experience.
struct CatLife {
    enum Mood { case curious, frisky, affectionate, wary, sleepy }
    enum Activity { case climbing, hunting, company, exploring, digging }
    let favourite: Activity
    let confidence: CGFloat
    let sociability: CGFloat
    let curiosity: CGFloat
    private(set) var mood: Mood = .curious
    private var reconsider: CGFloat = 0

    init(_ profile: PetProfile) {
        var seed = profile.id.utf8.reduce(UInt32(53)) { $0 &* 131 &+ UInt32($1) }
        func trait(_ name: String) -> CGFloat {
            if profile.personality?[name] != nil { return profile.trait(name) }
            seed = seed &* 1664525 &+ 1013904223
            return 0.25 + 0.65 * CGFloat(seed >> 16)/65535
        }
        confidence = trait("confidence")
        sociability = trait("sociability")
        curiosity = trait("curiosity")
        let choices: [(Activity,CGFloat)] = [(.climbing,trait("climbing")),(.hunting,trait("hunting")),
            (.company,trait("company")),(.exploring,trait("exploring")),(.digging,trait("digging"))]
        favourite = choices.max { $0.1 < $1.1 }!.0
    }

    mutating func react(_ state: Mood, at time: CGFloat, duration: CGFloat) {
        mood = state
        reconsider = time + duration
    }

    mutating func update(time: CGFloat, fatigue: CGFloat, energy: CGFloat) {
        guard time >= reconsider else { return }
        let next: Mood
        if fatigue > 0.72 { next = .sleepy }
        else if CGFloat.random(in:0...1) < sociability * 0.45 { next = .affectionate }
        else if CGFloat.random(in:0...1) < energy*0.38 { next = .frisky }
        else { next = .curious }
        react(next,at:time,duration:.random(in:10...33))
    }

    func weight(_ action: Activity) -> CGFloat {
        var value: CGFloat = favourite == action ? 1.85 : 1
        switch action {
        case .company: value *= (0.65+sociability) * (mood == .affectionate ? 2.4 : 1)
        case .climbing: value *= (0.56+confidence) * (mood == .wary ? 0.22 : 1)
        case .exploring: value *= (0.6+curiosity) * (mood == .curious ? 1.35 : 1)
        case .hunting,.digging: value *= mood == .frisky ? 1.85 : 1
        }
        return mood == .sleepy && action != .company ? value*0.42 : value
    }
}

/// A shared clock keeps both participants in phase even if they update at different rates.
/// Neither participant is retained by the other.
final class CatVisit {
    enum Kind: CaseIterable { case wrestle, wash, cuddle, doze }
    let kind: Kind
    let midpoint: CGFloat
    let duration: CGFloat
    var started = false
    var time: CGFloat = 0

    init(_ kind: Kind, midpoint: CGFloat) {
        self.kind = kind
        self.midpoint = midpoint
        switch kind {
        case .wrestle: duration = .random(in:2.6...5.1)
        case .wash: duration = .random(in:4.6...8.4)
        case .cuddle: duration = .random(in:5...12)
        case .doze: duration = .random(in:14...36)
        }
    }
}
