import SpriteKit

/// Things on the desktop that pets can play with (snowmen today; trees, pumpkins, eggs… later).
/// A season or festival registers its props with the scene; pets look them up by kind.
protocol DeskProp: AnyObject {
    var propKind: String { get }
    /// Base of the prop in scene coordinates (nil while it's hidden).
    var base: CGPoint? { get }
    /// A detachable top piece pets can steal (a snowman's head), in scene coordinates.
    var topPiece: (center: CGPoint, radius: CGFloat)? { get }
    /// Take the top piece away; returns a node that looks like it (the pet carries it).
    func takeTopPiece() -> SKNode?
    /// Put it back (after a while, with a little pop).
    func restoreTopPiece()
}

private final class WeakProp { weak var prop: DeskProp?; init(_ p: DeskProp) { prop = p } }

private var propRegistry: [ObjectIdentifier: [WeakProp]] = [:]

extension SnowScene {
    func register(prop: DeskProp) {
        let k = ObjectIdentifier(self)
        propRegistry[k, default: []].removeAll { $0.prop == nil || $0.prop === prop }
        propRegistry[k, default: []].append(WeakProp(prop))
    }

    func unregister(prop: DeskProp) {
        propRegistry[ObjectIdentifier(self)]?.removeAll { $0.prop == nil || $0.prop === prop }
    }

    func props(kind: String? = nil) -> [DeskProp] {
        (propRegistry[ObjectIdentifier(self)] ?? []).compactMap(\.prop).filter { kind == nil || $0.propKind == kind }
    }
}
