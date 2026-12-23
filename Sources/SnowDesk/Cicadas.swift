import SpriteKit

/// Small, silent insects rest on trunks and take short flights between branches.
final class Cicadas: SceneEffect {
    static var count: Int {
        min(12,max(1,UserDefaults.standard.object(forKey:"cicadasCount") as? Int ?? 4))
    }
    private final class Insect {
        let node = SKNode()
        var wings = [SKNode]()
        var start = CGPoint.zero, end = CGPoint.zero
        var clock: CGFloat = 0
        var duration: CGFloat = 0
        var rest = CGFloat.random(in:0.5...6)
        let phase = CGFloat.random(in:0...6)
        init() {
            node.addChild(Shape.ellipse(CGRect(x:-2.7,y:-6,width:5.4,height:12),fill:rgb(0.16,0.22,0.18)))
            for side: CGFloat in [-1,1] {
                node.addChild(Shape.ellipse(CGRect(x:side*2-1,y:3,width:2,height:2),fill:.systemOrange))
                let wing = SKNode()
                wing.position.y = 3
                wing.addChild(Shape.ellipse(CGRect(x:-2.7,y:-12,width:5.4,height:12),fill:rgb(0.8,0.92,0.78,0.73)))
                for x: CGFloat in [-1.4,1.4] {
                    wing.addChild(Shape.line([.zero,CGPoint(x:x,y:-8),CGPoint(x:0,y:-11)],color:rgb(0.45,0.34,0.14),width:0.45))
                }
                wings.append(wing)
                node.addChild(wing)
            }
        }
    }
    let root = SKNode()
    private var insects = [Insect]()
    private var elapsed: CGFloat = 0

    func resize(in scene: SnowScene) {
        while insects.count > Self.count { insects.removeLast().node.removeFromParent() }
        while insects.count < Self.count {
            let insect = Insect()
            insect.node.position = target(scene)
            insect.node.setScale(.random(in:0.75...1.15))
            insects.append(insect)
            root.addChild(insect.node)
        }
    }

    private func target(_ scene: SnowScene) -> CGPoint {
        if var point = scene.treeTargets.randomElement(), Bool.random() {
            point.y *= .random(in:0.3...1.25)
            return point
        }
        return CGPoint(x:scene.size.width * .random(in:0.03...0.97),y:scene.size.height * .random(in:0.04...0.34))
    }

    func update(dt: CGFloat,t: TimeInterval,in scene: SnowScene) -> Bool {
        elapsed += dt
        guard elapsed >= 1/24.0 else { return true }
        defer { elapsed = 0 }
        for bug in insects {
            bug.rest -= elapsed
            if bug.rest <= 0 {
                if bug.duration == 0 {
                    bug.start = bug.node.position
                    bug.end = target(scene)
                    let dx = bug.end.x-bug.start.x
                    bug.duration = max(0.65,hypot(dx,bug.end.y-bug.start.y)/210)
                    bug.node.zRotation = atan2(-dx,bug.end.y-bug.start.y)
                    bug.clock = 0
                }
                bug.clock += elapsed
                let f = min(1,bug.clock/bug.duration)
                let u = f*f*(3-2*f)
                let lift = sin(.pi*u)*(42+12*sin(bug.clock*9))
                bug.node.position = CGPoint(x:bug.start.x+(bug.end.x-bug.start.x)*u,
                    y:bug.start.y+(bug.end.y-bug.start.y)*u+lift)
                if f >= 1 {
                    bug.duration = 0
                    bug.rest = .random(in:3...12)
                    bug.node.zRotation = .random(in:-0.42...0.42)
                }
            }
            let angle: CGFloat = bug.duration > 0 ? 1.1+0.49*sin(bug.clock*49+bug.phase) : 0.24
            bug.wings[0].zRotation = angle
            bug.wings[1].zRotation = -angle
        }
        return true
    }
}

extension SnowScene {
    func syncCicadas() {
        let current = effect(of:Cicadas.self)
        guard UserDefaults.standard.bool(forKey:"cicadasShown") else {
            current?.root.removeFromParent()
            remove { $0 is Cicadas }
            return
        }
        let bugs = current ?? Cicadas()
        if current == nil {
            bugs.root.zPosition = 59
            addChild(bugs.root)
            add(bugs)
        }
        bugs.resize(in:self)
    }
}
