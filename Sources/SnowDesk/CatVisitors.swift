import SpriteKit
import SceneKit

/// One passing visitor shares the desktop with the cat. The regular flock
/// remains independent, so occasional visits do not turn on a whole season.
final class CatVisitors {
    enum Kind: String {
        case bird, mouse
        var enabled: Bool { UserDefaults.standard.object(forKey:"catVisit."+rawValue) as? Bool ?? true }
    }
    private(set) var kind: Kind?
    private var delay = CGFloat.random(in:19...33)
    private var age: CGFloat = 0
    private var fleeing = false
    private var escapeAge: CGFloat = 0
    private var bird: SongBird?
    private var mouse: FieldMouse?
    private weak var hunter: CatTraversal?
    private var hole: SKNode?
    private var start: CGFloat = 0, side: CGFloat = 1, speed: CGFloat = 0
    private var node: SKNode? { bird?.node ?? mouse?.node }

    func stop() {
        node?.removeFromParent()
        hole?.removeFromParent()
        hole = nil
        mouse = nil
        bird = nil
        hunter = nil
        kind = nil
        delay = .random(in:24...54)
    }

    func escape(_ target: SKNode) -> Bool {
        guard node === target else { return false }
        fleeing = true
        return true
    }

    func appear(_ visitor: Kind, near cat: CatTraversal, in scene: SnowScene) {
        guard kind == nil, !scene.playBall.active, cat.canChaseBall else { return }
        kind = visitor
        hunter = cat
        age = 0
        fleeing = false
        escapeAge = 0
        side = cat.position.x < scene.size.width/2 ? 1 : -1
        let x = cat.position.x+side*CGFloat.random(in:170...315)
        start = max(22,min(scene.size.width-22,x))
        speed = .random(in:90...144)
        if visitor == .bird {
            bird = SongBird(size:1.05)
        } else {
            mouse = FieldMouse()
            let door = SKNode()
            let arch = CGMutablePath()
            arch.move(to:CGPoint(x:-16,y:0))
            arch.addLine(to:CGPoint(x:-16,y:13))
            arch.addArc(center:CGPoint(x:0,y:13),radius:16,startAngle:.pi,endAngle:0,clockwise:true)
            arch.addLine(to:CGPoint(x:16,y:0))
            arch.closeSubpath()
            let rim = SKShapeNode(path:arch)
            rim.fillColor = NSColor(calibratedWhite:0.07,alpha:0.94)
            rim.strokeColor = NSColor(calibratedRed:0.69,green:0.51,blue:0.34,alpha:1)
            rim.lineWidth = 3
            door.addChild(rim)
            door.position = CGPoint(x:start,y:floorY(start,scene))
            door.zPosition = 52
            scene.addChild(door)
            hole = door
        }
        guard let node else { return }
        node.position = CGPoint(x:start,y:floorY(start,scene)+(bird.map { 120+$0.footOffset } ?? 0))
        node.xScale = -side*abs(node.xScale)
        scene.addChild(node)
        cat.chaseVisitor(node)
    }

    private func floorY(_ x: CGFloat, _ scene: SnowScene) -> CGFloat {
        scene.ground.height(at:scene.ground.column(forLocalX:x) ?? 0)
    }

    func tick(_ dt: CGFloat, in scene: SnowScene) {
        guard let kind, let node, let hunter else {
            if self.kind != nil { stop(); return }
            delay -= dt
            guard delay <= 0, !scene.playBall.active else { return }
            delay = 1.5
            let options = [Kind.bird,.mouse].filter { $0.enabled }
            if let choice = options.randomElement(),
               let cat = scene.pets.compactMap({$0 as? CatTraversal}).filter({$0.canChaseBall}).randomElement() {
                appear(choice,near:cat,in:scene)
            }
            return
        }
        age += dt
        guard kind.enabled, age < 9, scene.effects.contains(where:{ $0 === hunter }) else { stop(); return }
        let dx = abs(hunter.position.x-node.position.x)
        if hunter.mode != .stalk || age > 4.5 || dx < 53 { fleeing = true }
        if fleeing { escapeAge += dt }
        if let bird {
            if fleeing {
                node.position.x += side*dt*240*min(1,escapeAge/0.32)
                node.position.y += dt*(230+55*sin(age*4))
                node.xScale = side*bird.scale
                bird.flap(age*14)
                if node.position.y > min(480,scene.size.height) || node.position.x < -30 ||
                   node.position.x > scene.size.width+30 { stop(); return }
                node.alpha = max(0,1-(node.position.y-260)/220)
            } else {
                // Ease both axes to zero velocity as the feet meet the floor.
                let remaining = max(0,1-age/1.1)
                node.position.x = start-side*57.2*(1-remaining*remaining)
                node.position.y = floorY(node.position.x,scene)+bird.footOffset+120*remaining*remaining
                if age < 1.1 { bird.flare(age*13) } else { bird.fold() }
            }
            bird.animate(dt)
        } else if let mouse {
            let travel = fleeing ? speed*2.1*min(1,escapeAge/0.18) : -speed*(0.54+0.46*sin(age*10))
            node.position.x += side*travel*dt
            let distance = (start-node.position.x)*side
            if fleeing && distance <= 0 { stop(); return }
            node.xScale = fleeing ? side : -side
            node.position.y = floorY(node.position.x,scene)
            mouse.pose(t:Float(age),speed:Float(abs(travel)))
        }
    }
}

private final class FieldMouse {
    let node = SKNode()
    private let stage = WinterStage(side:64)
    private let rig = WinterRig()
    private let body: SCNNode
    private var tail: [SCNNode] = [], feet: [SCNNode] = []
    private var time: Float = 0
    private var stride: Float = 0
    init() {
        node.addChild(stage.anchor)
        stage.world.addChildNode(rig.root)
        body = rig.bone("body",nil,V3(0,6,0))
        rig.volume(body,.zero,V3(10,5.6,5),0x9b8178,taper:0.23)
        let head = rig.bone("head",body,V3(8,1,0))
        rig.volume(head,.zero,V3(6,5,4.4),0xb39b90,taper:0.4)
        rig.volume(head,V3(6,-0.5,0),V3(repeating:1.3),0xff969b)
        for side: Float in [-1,1] {
            rig.volume(head,V3(-2,4,side*3),V3(3.8,4,1.5),0xe9a69a)
            rig.volume(head,V3(2,1.25,side*3.9),V3(repeating:1.55),0x22172a)
            rig.volume(head,V3(2.5,1.8,side*5),V3(repeating:0.44),0xffffff)
            for x: Float in [-5,5] {
                let foot = rig.bone("foot",body,V3(x,-5,side*2.7))
                rig.volume(foot,.zero,V3(2.6,1,1),0xf0b0a1)
                feet.append(foot)
            }
        }
        for i in 0..<7 {
            let bone = rig.bone("tail",tail.last ?? body,i == 0 ? V3(-8,-1,0) : V3(-2.6,0,0))
            rig.volume(bone,V3(-1.3,0,0),V3(1.7,0.86,0.86),0xe8a79e,detail:6)
            tail.append(bone)
        }
        rig.bind()
    }
    func pose(t: Float,speed: Float) {
        let dt = t-time
        time = t
        stride += speed*dt*(2 * .pi/26)
        let bounce = abs(sin(stride))*min(1.2,speed*0.009)
        body.simdPosition.y = 6+bounce
        for (i,bone) in tail.enumerated() { bone.simdEulerAngles.z = 0.14*sin(t*7-Float(i)*0.6) }
        for (i,foot) in feet.enumerated() {
            let phase = stride + (i == 0 || i == 3 ? 0 : Float.pi)
            foot.simdPosition.x = (i.isMultiple(of:2) ? -5 : 5) - 4*cos(phase)
            foot.simdPosition.y = -5-bounce+max(0,sin(phase))*2
            foot.simdEulerAngles.z = max(0,sin(phase))*0.4
        }
        stage.display(dt:CGFloat(dt))
    }
}
