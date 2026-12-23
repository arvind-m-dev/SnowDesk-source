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
    // Independent active-time clocks. A bird cannot reset the portal deadline.
    static func mouseInterval() -> CGFloat { .random(in:300...1800) }
    private(set) var mouseWait = CatVisitors.mouseInterval()
    private var birdWait = CGFloat.random(in:19...33)
    private var retry: CGFloat = 0
    private var age: CGFloat = 0
    private var fleeing = false
    private var escapeAge: CGFloat = 0
    private var bird: SongBird?
    private var mouse: FieldMouse?
    // Keep the mouse, both pursuers and the rim on the same timeline.
    // Repay a missed frame gradually instead of teleporting on the next tick.
    struct ChaseClock {
        private var debt: CGFloat = 0
        private var typical: CGFloat = 1.0/30
        mutating func advance(_ dt: CGFloat) -> CGFloat {
            guard dt > 0 else { return 0 }
            let cap = max(1.0/30, typical*1.5)
            // Adapt to sustained lower refresh rates (including battery saver).
            typical += (min(dt,0.2)-typical)*0.35
            let step = min(dt+debt,dt*1.12,cap)
            debt = min(0.25,max(0,debt+dt-step))
            return step
        }
    }
    private var chaseClock = ChaseClock()
    private(set) var chaseDelta: CGFloat = 0

    func pursuingMouse(_ cat: CatTraversal, target: SKNode?) -> Bool {
        mouse != nil && mouse?.node === target && (cat === hunter || cat === partner)
    }
    private weak var hunter: CatTraversal?
    private weak var partner: CatTraversal?
    private var portal: MousePortal?
    private var escapeAt: CGFloat = 0
    private var turnAt: CGFloat = 0
    private var velocity: CGFloat = 0
    private var exitX: CGFloat = 0
    private var exitStart: CGFloat = 0
    private var exitSpeed: CGFloat = 0
    private var hasExit = false
    private var recruitAt: CGFloat = 0

    enum Style: CaseIterable {
        case sprinter, stalker, ambusher, tracker, burst, shadow, feint, counter

        // Reaction delay, run threshold (body units), anticipation, paw recovery.
        var timing: (reaction: CGFloat, run: CGFloat, lead: CGFloat, recovery: CGFloat) {
            switch self {
            case .sprinter: return (0.62,1.35,0.30,0.78)
            case .stalker:  return (1.12,3.75,0.44,1.18)
            case .ambusher: return (0.93,2.15,0.68,1.05)
            case .tracker:  return (0.79,2.80,0.20,0.90)
            case .burst:    return (0.67,1.10,0.40,0.92)
            case .shadow:   return (0.86,3.20,0.25,1.02)
            case .feint:    return (0.91,1.60,0.52,0.80)
            case .counter:  return (1.02,2.50,0.60,0.98)
            }
        }
    }

    // Keep choices tied to the cat even when the other one starts the visit.
    private var history: [String:[Style]] = [:]
    private var recentPairings: [Set<Style>] = []
    private var previousLeader: String?
    private var hunterCutsOff = false
    private var swapAt: CGFloat = 0

    private func enlist(_ cat: CatTraversal, alongside other: CatTraversal? = nil) {
        guard let mouse else { return }
        let id = cat.profile.id
        let teammate = other.flatMap { history[$0.profile.id]?.last }
        let past = history[id] ?? []
        // Eight styles leave at least two choices after the five-visit
        // cooldown and the teammate's current selection.
        let choices = Style.allCases.filter { !past.contains($0) && $0 != teammate }
        let fresh = choices.filter { style in
            !recentPairings.contains { $0.contains(style) }
        }
        let style = (fresh.isEmpty ? choices : fresh).randomElement()!
        history[id] = Array((past + [style]).suffix(5))
        if let teammate {
            recentPairings = Array((recentPairings + [Set([style,teammate])]).suffix(2))
        }
        cat.chaseVisitor(mouse.node)
    }

    struct Pursuit {
        let style: Style
        let intercept: Bool
        let speed: CGFloat
        let entering: Bool
        let leaving: Bool
        let other: CGPoint?
    }

    func pursuit(for cat: CatTraversal, target: SKNode) -> Pursuit? {
        guard mouse?.node === target, cat === hunter || cat === partner,
              let style = history[cat.profile.id]?.last else { return nil }
        let other = cat === hunter ? partner : hunter
        let paired = other?.mode == .stalk
        return Pursuit(style:style,intercept:paired && ((cat === hunter) == hunterCutsOff),
                       speed:velocity,entering:age < 0.36+style.timing.reaction*0.43+(cat === partner ? 0.78:0),
                       leaving:age > escapeAt+1.25,
                       other:paired ? other?.position : nil)
    }
    private var start: CGFloat = 0, side: CGFloat = 1, speed: CGFloat = 0
    private var node: SKNode? { bird?.node ?? mouse?.node }

    func stop() {
        node?.removeFromParent()
        portal?.root.removeFromParent()
        partner = nil
        mouse = nil
        bird = nil
        hunter = nil
        kind = nil
        birdWait = .random(in:24...54)
    }

    func escape(_ target: SKNode) -> Bool {
        guard node === target else { return false }
        fleeing = true
        return true
    }

    func appear(_ visitor: Kind, near candidate: CatTraversal, in scene: SnowScene) {
        guard kind == nil, !scene.playBall.active, candidate.canChaseBall else { return }
        var cat = candidate
        if visitor == .mouse {
            let second = scene.pets.compactMap { $0 as? CatTraversal }.first {
                $0 !== candidate && $0.canChaseBall && !$0.annoyed
            }
            if let second, previousLeader == candidate.profile.id {
                cat = second
                partner = candidate
            } else { partner = second }
            previousLeader = cat.profile.id
        }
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
            chaseClock = ChaseClock()
            chaseDelta = 0
            mouse = FieldMouse()
            mouseWait = Self.mouseInterval()
            hunterCutsOff = false
            swapAt = .random(in:2.8...5.2)
            escapeAt = .random(in:14...22)
            turnAt = .random(in:2.1...3.8)
            velocity = 0
            hasExit = false
            recruitAt = 0.8
            start = min(scene.size.width-42,max(42,start))
            if portal == nil { portal = MousePortal() }
            portal?.show(at:CGPoint(x:start,y:floorY(start,scene)),scene:scene)
        }
        guard let node else { return }
        node.position = CGPoint(x:start,y:floorY(start,scene)+(bird.map { 120+$0.footOffset } ?? 0))
        node.xScale = -side*abs(node.xScale)
        scene.addChild(node)
        if mouse != nil {
            node.alpha = 0
            node.zPosition = 56
            enlist(cat)
            if let partner { enlist(partner,alongside:cat) }
        } else { cat.chaseVisitor(node) }
    }

    private func floorY(_ x: CGFloat, _ scene: SnowScene) -> CGFloat {
        scene.ground.height(at:scene.ground.column(forLocalX:x) ?? 0)
    }

    func tick(_ dt: CGFloat, in scene: SnowScene) {
        mouseWait = max(0,mouseWait-dt)
        guard let kind, let node, let hunter else {
            if self.kind != nil { stop(); return }
            birdWait -= dt
            retry = max(0,retry-dt)
            guard retry == 0, mouseWait == 0 || birdWait <= 0 else { return }
            retry = 1.5
            guard !scene.playBall.active, scene.playBall.remaining == 0 else { return }
            let cats = scene.pets.compactMap { $0 as? CatTraversal }
            let ready = cats.filter { $0.canChaseBall && !$0.annoyed }
            if mouseWait == 0 {
                if Kind.mouse.enabled {
                    // Hold a single due visit until both cats are free. Never
                    // pull a cat off a wall or out of a pointer interaction.
                    guard ready.count >= min(2,cats.count), let cat = ready.randomElement() else { return }
                    appear(.mouse,near:cat,in:scene)
                    return
                }
                mouseWait = Self.mouseInterval()
            }
            guard birdWait <= 0 else { return }
            // Preserve the old bird share when both visitors are enabled.
            // A skipped slot stays quiet instead of spawning an early mouse.
            guard let cat = ready.randomElement() else { return }
            if Kind.bird.enabled && (!Kind.mouse.enabled || Bool.random()) {
                appear(.bird,near:cat,in:scene)
            } else { birdWait = .random(in:24...54) }
            return
        }
        if let mouse {
            guard kind.enabled, scene.effects.contains(where:{ $0 === hunter }) else { stop(); return }
            chaseDelta = chaseClock.advance(dt)
            age += chaseDelta
            runMouse(mouse,dt:chaseDelta,in:scene)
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
        }
    }

    private func runMouse(_ mouse: FieldMouse, dt: CGFloat, in scene: SnowScene) {
        let node = mouse.node
        let width = scene.size.width
        // Give a second cat time to finish an existing activity. Never
        // interrupt a climb, a drag or a user-initiated cursor chase.
        if partner == nil && age >= recruitAt && age < escapeAt-3 {
            recruitAt = age+0.8
            partner = scene.pets.compactMap { $0 as? CatTraversal }.first {
                $0 !== hunter && $0.canChaseBall && !$0.annoyed
            }
            if let partner { enlist(partner,alongside:hunter) }
        }
        if age >= swapAt && age < escapeAt-1 {
            hunterCutsOff.toggle()
            swapAt = age + .random(in:2.6...5.3)
        }
        if age < MousePortal.entryClose + MousePortal.tail {
            portal?.draw(time:age,closing:MousePortal.entryClose)
        } else if !hasExit && portal?.root.parent != nil {
            portal?.root.removeFromParent()
        }
        guard age > MousePortal.openTime else { return }
        if age < escapeAt {
            let old = node.position.x
            if old < 66 && side < 0 { side = 1; turnAt = age+1.9 }
            else if old > width-66 && side > 0 { side = -1; turnAt = age+1.9 }
            else if age >= turnAt { side *= -1; turnAt = age + .random(in:1.6...3.5) }
            let rush = 183 + 44*sin(age*4.7) + 28*sin(age*2.2)
            let travel = min(dt,age-MousePortal.openTime)
            velocity += (side*rush-velocity)*(1-exp(-travel*9))
            node.position.x = max(26,min(width-26,old+velocity*travel))
            node.alpha = MousePortal.ease((age-MousePortal.openTime)/0.23)
        } else {
            let time = age-escapeAt
            if !hasExit {
                hasExit = true
                exitStart = node.position.x
                exitSpeed = velocity
                let ahead = exitStart+side*215
                exitX = ahead > 45 && ahead < width-45 ? ahead : exitStart-side*205
                // Limit residual drift near the screen boundary on a reversal.
                if (exitX-exitStart)*exitSpeed < 0 {
                    exitSpeed = max(-90,min(90,exitSpeed))
                }
                exitX = min(width-40,max(40,exitX))
                portal?.show(at:CGPoint(x:exitX,y:floorY(exitX,scene)),scene:scene)
            }
            portal?.draw(time:time,closing:MousePortal.exitClose)
            let u = min(1,time/1.32)
            // Carry velocity into the last turn, then disappear into the rim.
            let old = node.position.x
            node.position.x = exitStart + (exitX-exitStart)*u*u*(3-2*u)
                + 1.32*exitSpeed*u*(1-u)*(1-u)
            velocity = (node.position.x-old)/max(0.001,dt)
            node.alpha = MousePortal.ease((1-u)*5)
            if time >= MousePortal.exitClose + MousePortal.tail { stop(); return }
        }
        if abs(velocity) > 10 { node.xScale = velocity > 0 ? 1 : -1 }
        node.position.y = floorY(node.position.x,scene)
        mouse.pose(t:Float(age-MousePortal.openTime),speed:Float(abs(velocity)))
    }
}

/// Bake the fine filaments once. Rotate two layers at different speeds and
/// release sparks in world space so they fall away from the spinning rim.
private final class MousePortal {
    let root = SKNode()
    private let iris = SKNode()
    private let fire = SKSpriteNode(texture:MousePortal.filaments)
    private let fringe = SKSpriteNode(texture:MousePortal.filaments)
    private let reflection = glowSprite(rgb(1,0.36,0.04),size:96)
    static let openTime: CGFloat = 0.68
    static let entryClose: CGFloat = 1.19
    static let exitClose: CGFloat = 1.43
    static let closeTime: CGFloat = 0.74
    static let tail: CGFloat = closeTime+0.23

    // One reusable pool per scene. Only the launch angle and elapsed time
    // change during flight. Avoid rebuilding the sprites on the exit frame.
    private final class Spark {
        var cycle: CGFloat = -1
        var origin = CGPoint.zero
        var velocity = CGVector.zero
        var active = false
        init(node: SKSpriteNode, life: CGFloat, phase: CGFloat, angle: CGFloat,
             outward: CGFloat, tangent: CGFloat, length: CGFloat) {
            self.node = node
            self.life = life
            self.phase = phase
            self.angle = angle
            self.outward = outward
            self.tangent = tangent
            self.length = length
        }
        let node: SKSpriteNode
        let life, phase, angle, outward, tangent, length: CGFloat
    }
    private var sparks = [Spark]()

    private static let opening = Tex.make(288,288) { ctx,r in
        Tex.radial(ctx,r,[rgb(0.09,0.04,0.035,0.52),rgb(0.18,0.055,0.01,0.67),
                          rgb(0.97,0.24,0.01,0.88),rgb(1,0.67,0.09,1),
                          rgb(1,0.28,0.01,0.54),rgb(1,0.12,0,0)],
                   [0,0.51,0.63,0.666,0.72,1])
    }

    private static let filaments = Tex.make(288,288) { ctx,r in
        ctx.translateBy(x:r.midX,y:r.midY)
        ctx.scaleBy(x:3,y:3)
        ctx.setLineCap(.round)
        for i in 0..<185 {
            let n = CGFloat(i)
            let angle = n*2.39996
            let radius = 32 + sin(n*67.1)*(i%4 == 0 ? 4.2:1.8)
            let length = 0.05+0.58*pow(cos(n*1.72),2)
            let heat = (cos(n*0.81)+1)*0.5
            ctx.setStrokeColor(rgb(1,0.27+0.71*heat,0.02+0.60*heat*heat,0.86).cgColor)
            ctx.setLineWidth(0.24+0.71*heat)
            ctx.addArc(center:.zero,radius:radius,startAngle:angle,endAngle:angle+length,clockwise:false)
            ctx.strokePath()
        }
    }

    private static let streak = Tex.make(48,8) { ctx,r in
        ctx.move(to:CGPoint(x:0,y:r.midY))
        ctx.addLine(to:CGPoint(x:r.width-4,y:0))
        ctx.addArc(center:CGPoint(x:r.width-4,y:r.midY),radius:4,startAngle:-.pi/2,endAngle:.pi/2,clockwise:false)
        ctx.closePath()
        ctx.clip()
        Tex.linear(ctx,[rgb(1,0.18,0,0),rgb(1,0.30,0.01,0.95),rgb(1,0.94,0.54)],
                   [0,0.62,1],from:.zero,to:CGPoint(x:r.width,y:0))
    }

    func show(at point: CGPoint, scene: SnowScene) {
        for seed in sparks { seed.cycle = -1 }
        root.position = point
        root.alpha = 0
        scene.addChild(root)
    }

    init() {
        root.name = "Mouse portal"
        root.zPosition = 53
        iris.name = "Portal iris"
        reflection.size.height = 15
        root.addChild(reflection)
        root.addChild(iris)
        let center = SKSpriteNode(texture:Self.opening)
        for layer in [center,fringe,fire] {
            layer.size = CGSize(width:96,height:96)
            iris.addChild(layer)
        }
        fringe.alpha = 0.62
        fringe.setScale(1.055)
        fire.zPosition = 1
        for i in 0..<128 {
            let spark = SKSpriteNode(texture:Self.streak)
            spark.anchorPoint = CGPoint(x:1,y:0.5)
            spark.zPosition = 2
            spark.size.height = i%7 == 0 ? 1.5:0.88
            root.addChild(spark)
            let n = CGFloat(i)
            sparks.append(Spark(node:spark,life:0.18+0.19*abs(sin(n*13.1)),
                                phase:n*0.618,angle:n*2.39996,
                                outward:18+95*pow(sin(n*2.8),4),tangent:67+108*abs(cos(n*1.35)),
                                length:i%3 == 0 ? 0 : CGFloat(4+i%11)))
        }
    }

    static func ease(_ value: CGFloat) -> CGFloat {
        let u = min(1,max(0,value))
        return u*u*u*(10+u*(6*u-15))
    }

    private func aperture(_ time:CGFloat, _ closing:CGFloat) -> CGFloat {
        Self.ease(min(time/Self.openTime,1-(time-closing)/Self.closeTime))
    }

    func draw(time: CGFloat, closing: CGFloat) {
        let amount = aperture(time,closing)
        root.alpha = Self.ease(time/0.28)*Self.ease((closing+Self.tail-time)/0.37)
        iris.position.y = 32*amount
        iris.xScale = 0.93*amount
        iris.yScale = amount
        fire.zRotation = -time*5.6
        fringe.zRotation = -time*3.2
        reflection.alpha = amount*(0.75+0.10*sin(17*time))
        for seed in sparks {
            let spark = seed.node
            let phase = seed.phase+time/seed.life
            let cycle = floor(phase)
            let fraction = phase-cycle
            let t = seed.life*fraction
            if cycle != seed.cycle {
                seed.cycle = cycle
                let born = time-t
                let radius = 32*aperture(born,closing)
                let a = seed.angle-born*5.6
                let c = cos(a), s = sin(a)
                seed.origin = CGPoint(x:radius*0.93*c,y:radius*(1+s))
                seed.velocity = CGVector(dx:seed.outward*c+seed.tangent*s,dy:seed.outward*s-seed.tangent*c)
                seed.active = radius > 2
                spark.isHidden = !seed.active
            }
            guard seed.active else { continue }
            let y = seed.origin.y+seed.velocity.dy*t-320*t*t
            if y < 0 { seed.active = false; spark.isHidden = true; continue }
            spark.position = CGPoint(x:seed.origin.x+seed.velocity.dx*t,y:y)
            spark.zRotation = atan2(seed.velocity.dy-640*t,seed.velocity.dx)
            spark.size.width = seed.length == 0 ? 1.8 : 1.5+(1-fraction)*seed.length
            spark.alpha = Self.ease(fraction*9)*Self.ease((1-fraction)*1.8)*min(1,y/4)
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
        stage.display(dt:CGFloat(dt),fps:60)
    }
}
