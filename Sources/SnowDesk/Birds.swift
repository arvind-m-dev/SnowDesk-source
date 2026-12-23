import SpriteKit
import SceneKit

/// Smooth random wandering: a few slow sine waves with random phases (cheap value noise).
private struct Wander {
    private let f: [CGFloat] = (0..<3).map { _ in .random(in: 0.15...0.9) }
    private let p: [CGFloat] = (0..<3).map { _ in .random(in: 0...(2 * .pi)) }
    func value(_ t: CGFloat) -> CGFloat { (sin(t * f[0] + p[0]) + 0.6 * sin(t * f[1] * 2.3 + p[1]) + 0.35 * sin(t * f[2] * 4.1 + p[2])) / 1.95 }
}

/// Exact time integration keeps the last few wingbeats stable at low frame rates.
enum FlightMotion {
    static func approach(_ p: inout CGPoint, _ v: inout CGVector, goal: CGPoint, dt: CGFloat) {
        // Critically damped spring. Limit the incoming velocity so a dive
        // cannot overshoot a stationary perch on either axis.
        let rate: CGFloat = 7
        let decay = exp(-rate*dt)
        func axis(_ x: inout CGFloat, _ velocity: inout CGFloat, _ target: CGFloat) {
            let gap = target-x
            let incoming = min(max(velocity,min(0,rate*gap)),max(0,rate*gap))
            let slope = incoming-rate*gap
            x = target + (slope*dt-gap)*decay
            velocity = (incoming-rate*slope*dt)*decay
        }
        axis(&p.x,&v.dx,goal.x)
        axis(&p.y,&v.dy,goal.y)
    }

    static func steer(_ p: inout CGPoint, _ v: inout CGVector, toward target: CGVector,
                      response: CGFloat, dt: CGFloat) {
        let blend = 1-exp(-response*dt)
        let dx = (target.dx-v.dx)*blend, dy = (target.dy-v.dy)*blend
        p.x += target.dx*dt-dx/response
        p.y += target.dy*dt-dy/response
        v.dx += dx
        v.dy += dy
    }

    struct Hop {
        let start: CGFloat
        let end: CGFloat
        var elapsed: CGFloat = 0
        var progress: CGFloat { min(1,elapsed/0.28) }
        var x: CGFloat { start+(end-start)*progress }
        var lift: CGFloat { 24*progress*(1-progress) }
    }
}

// MARK: - Birds effect

/// Flocks drifting across the sky and songbirds that fly in on curving paths, land on window tops
/// (and on buttons, rows and dividers when Accessibility is allowed), hop about, and take off when you come near.
final class BirdsEffect: SceneEffect, Finishable {
    private final class Member {
        let bird: BirdRig
        var p: CGPoint
        var v: CGVector
        var phase = CGFloat.random(in: 0...6.28)
        let rate = CGFloat.random(in: 9...12)
        var gliding = false
        var switchAt: CGFloat = .random(in: 0.3...1.2)
        let slot: CGPoint
        init(bird: BirdRig, p: CGPoint, v: CGVector, slot: CGPoint) { self.bird = bird; self.p = p; self.v = v; self.slot = slot }
    }
    private final class Flock {
        let stage = WinterStage(side: 384)
        var members: [Member] = []
        var lead: CGPoint
        let dir: CGFloat
        let speed: CGFloat
        let wander = Wander()
        var t: CGFloat = 0
        var poseAge: CGFloat = 0
        init(lead: CGPoint, dir: CGFloat, speed: CGFloat) { self.lead = lead; self.dir = dir; self.speed = speed }
    }

    private enum Mode { case flying, landing, perched, leaving }
    private final class Visitor {
        let bird: SongBird
        var mode: Mode = .flying
        var p: CGPoint
        var v: CGVector
        var waypoints: [CGPoint] = []
        var landing: Ledge?
        var perch: Perched?
        var phase = CGFloat.random(in: 0...6.28)
        let tempo = CGFloat.random(in: 0.86...1.2)
        var flapping = true
        var cycleLeft: CGFloat = .random(in: 0.4...1.0)
        let maxSpeed = CGFloat.random(in: 170...260)
        let wander = Wander()
        var t: CGFloat = 0
        weak var pursuing: Visitor?
        var chaseUntil: TimeInterval = 0
        var stayUntil: TimeInterval = 0
        var nextAct: TimeInterval = 0
        var facing: CGFloat = 1
        var lastPerchAction = -1
        var hop: FlightMotion.Hop?
        init(bird: SongBird, p: CGPoint, v: CGVector) { self.bird = bird; self.p = p; self.v = v }
    }

    private let root = SKNode()
    private var flocks: [Flock] = []
    private var visitors: [Visitor] = []
    private var nextFlock: TimeInterval = 0
    private var nextVisitor: TimeInterval = 0
    private var nextChase: TimeInterval = 0
    private var finishing = false
    var isFinishing: Bool { finishing }

    init(scene: SnowScene) {
        root.zPosition = 90
        scene.addChild(root)
    }

    func finish() {
        finishing = true
        for v in visitors { takeOff(v, leave: true, scene: root.scene as? SnowScene) }
    }

    func update(dt: CGFloat, t: TimeInterval, in scene: SnowScene) -> Bool {
        guard dt > 0 else { return true }
        let w = scene.size.width, h = scene.size.height
        if !finishing {
            if nextFlock == 0 { nextFlock = t + .random(in: 3...8) }
            if t > nextFlock {
                nextFlock = t + .random(in: 20...55)
                spawnFlock(w: w, h: h)
            }
            if nextVisitor == 0 { nextVisitor = t + .random(in: 2...6) }
            if t > nextVisitor {
                nextVisitor = t + .random(in: 8...26)
                if visitors.count < WildlifeAmount.count(.birds, base:6) { spawnVisitor(scene: scene, t: t) }
            }
        }
        flocks.removeAll { !stepFlock($0, dt: dt, w: w, h: h) }
        if !finishing && visitors.count > 1 && t >= nextChase {
            nextChase = t + .random(in:7...24)
            if let leader = visitors.filter({ $0.mode == .flying && $0.pursuing == nil }).randomElement(),
               let follower = visitors.filter({ $0 !== leader && $0.mode != .leaving }).randomElement() {
                if follower.mode == .perched { takeOff(follower,leave:false,scene:scene) }
                follower.pursuing = leader
                follower.chaseUntil = t + .random(in:1.4...4.8)
            }
        }
        visitors.removeAll { !step($0, dt: dt, t: t, scene: scene) }
        if finishing && flocks.isEmpty && visitors.isEmpty { root.removeFromParent(); return false }
        return true
    }

    // MARK: Flocks (loose, boids-like)

    private func spawnFlock(w: CGFloat, h: CGFloat) {
        let dir: CGFloat = Bool.random() ? 1 : -1
        let size = CGFloat.random(in: 6...11)
        let f = Flock(lead: CGPoint(x: dir > 0 ? -120 : w + 120, y: .random(in: (h * 0.5)...(h * 0.88))), dir: dir, speed: .random(in: 70...130))
        f.stage.world.opacity = 0.88
        for i in 0..<WildlifeAmount.count(.birds,base:Int.random(in: 4...12)) {
            let row = CGFloat(((i % 11) + 1) / 2), side: CGFloat = i % 2 == 0 ? 1 : -1
            let slot = CGPoint(x: -dir * row * size * .random(in: 2.2...3.4), y: side * row * size * .random(in: 1.1...2) + CGFloat(i/11)*31)
            let b = BirdRig(distant: true)
            b.rig.root.simdScale = V3(repeating: Float(size) * .random(in: 0.029...0.045))
            b.rig.root.simdEulerAngles.y = dir > 0 ? -0.54 : .pi + 0.54
            let m = Member(bird: b, p: CGPoint(x: f.lead.x + slot.x + .random(in: -20...20), y: f.lead.y + slot.y + .random(in: -20...20)),
                           v: CGVector(dx: dir * f.speed, dy: 0), slot: slot)
            f.stage.world.addChildNode(b.rig.root)
            f.members.append(m)
        }
        root.addChild(f.stage.anchor)
        flocks.append(f)
    }

    private func stepFlock(_ f: Flock, dt delta: CGFloat, w: CGFloat, h: CGFloat) -> Bool {
        // Keep steering responsive while limiting the cost of distant skeletons.
        let dt = delta
        f.poseAge += dt
        let pose = f.poseAge >= 1.0/15-0.001
        f.t += dt
        // The leader drifts along a wandering line: gentle climbs, dips and speed changes.
        let sp = f.speed * (1 + 0.25 * f.wander.value(f.t * 0.7))
        f.lead.x += f.dir * sp * dt
        f.lead.y += f.wander.value(f.t * 0.5 + 10) * 40 * dt
        f.lead.y = min(max(f.lead.y, h * 0.4), h * 0.92)
        let center = f.members.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.p.x, y: $0.y + $1.p.y) }
        let n = CGFloat(max(1, f.members.count))
        let origin = CGPoint(x: center.x/n, y: center.y/n)
        f.stage.anchor.position = origin
        let drag = exp(-0.9*dt)
        for m in f.members {
            // Stretchy slots: the formation breathes and reshapes.
            let breathe = 1 + 0.25 * sin(f.t * 0.6 + m.slot.y * 0.1)
            let goal = CGPoint(x: f.lead.x + m.slot.x * breathe, y: f.lead.y + m.slot.y * breathe + sin(f.t * 1.1 + m.phase) * 6)
            var ax = (goal.x - m.p.x) * 1.6 + (center.x / n - m.p.x) * 0.05
            var ay = (goal.y - m.p.y) * 1.6 + (center.y / n - m.p.y) * 0.05
            for o in f.members where o !== m {        // keep a little space
                let dx = m.p.x - o.p.x, dy = m.p.y - o.p.y, d2 = dx * dx + dy * dy
                if d2 < 220 && d2 > 0.01 { ax += dx / d2 * 900; ay += dy / d2 * 900 }
            }
            ax += 24*sin(f.t*3+m.slot.x); ay += 24*cos(f.t*4+m.slot.y)
            m.v.dx += ax * dt; m.v.dy += ay * dt
            m.v.dx *= drag; m.v.dy *= drag
            m.p.x += m.v.dx * dt; m.p.y += m.v.dy * dt
            m.bird.rig.root.simdPosition = V3(Float(m.p.x-origin.x),Float(m.p.y-origin.y),0)
            // Flap a while, glide a while; flap harder when climbing.
            m.switchAt -= dt
            if m.switchAt <= 0 {
                m.gliding.toggle()
                m.switchAt = m.gliding ? .random(in: 0.3...1.1) : .random(in: 0.5...1.6)
            }
            let glide = m.gliding && m.v.dy < 25
            if !glide { m.phase += dt * m.rate * (m.v.dy > 20 ? 1.3 : 1) }
            if pose {
                m.bird.pose(dt:Float(f.poseAge),time:Float(f.t),beat:glide ? 0.1 : Float(sin(m.phase)),
                            spread:1,roll:Float(max(-0.4,min(0.4,m.v.dy/90))))
            }
        }
        if pose { f.poseAge = 0 }
        let gone = f.dir > 0 ? f.members.allSatisfy { $0.p.x > w + 60 } : f.members.allSatisfy { $0.p.x < -60 }
        if gone { f.stage.anchor.removeFromParent() } else { f.stage.display(dt:dt,fps:30) }
        return !gone
    }

    /// A cat tracks the same visitor throughout its approach. The bird springs
    /// away before contact and can find another perch.
    func quarry(near origin: CGPoint) -> SKNode? {
        guard !finishing else { return nil }
        return visitors.filter { $0.mode != .leaving && !$0.bird.node.isHidden }
            .map { $0.bird.node }.min {
                hypot($0.position.x-origin.x,$0.position.y-origin.y) < hypot($1.position.x-origin.x,$1.position.y-origin.y)
            }
    }

    func scatter(_ node: SKNode, in scene: SnowScene) {
        if let v = visitors.first(where:{ $0.bird.node === node }) {
            takeOff(v, leave: false, scene: scene, escaping: true)
        }
    }

    // MARK: Songbirds

    private func spawnVisitor(scene: SnowScene, t: TimeInterval) {
        guard let l = scene.randomLedge(hang: false) else { return }
        let b = SongBird(size: .random(in: 0.9...1.3))
        let fromLeft = Bool.random()
        let w = scene.size.width, h = scene.size.height
        let start = CGPoint(x: fromLeft ? -40 : w + 40, y: h * .random(in: 0.45...0.95))
        let v = Visitor(bird: b, p: start, v: CGVector(dx: (fromLeft ? 1 : -1) * 150, dy: .random(in: -30...30)))
        v.landing = l
        // A curving route: one or two random waypoints before heading in.
        for _ in 0..<Int.random(in: 1...2) {
            v.waypoints.append(CGPoint(x: .random(in: (w * 0.1)...(w * 0.9)), y: .random(in: (h * 0.35)...(h * 0.9))))
        }
        b.node.position = start
        root.addChild(b.node)
        visitors.append(v)
    }

    /// Steering flight: seek the next waypoint (or the landing), wander a little, flap and glide in bursts.
    private func fly(_ v: Visitor, toward goal: CGPoint, arriving: Bool, dt: CGFloat) -> CGFloat {
        v.t += dt
        let d = CGVector(dx: goal.x - v.p.x, dy: goal.y - v.p.y)
        let dist = max(0.001, hypot(d.dx, d.dy))
        var speed = v.maxSpeed * (1 + 0.2 * v.wander.value(v.t))
        if arriving { speed = min(speed, max(40, dist * 2.2)) }
        var want = CGVector(dx: d.dx / dist * speed, dy: d.dy / dist * speed)
        if !arriving || dist > 140 {               // meander
            let a = v.wander.value(v.t * 1.3 + 5) * 0.9
            want = CGVector(dx: want.dx * cos(a) - want.dy * sin(a), dy: want.dx * sin(a) + want.dy * cos(a))
        }
        let k: CGFloat = arriving && dist < 140 ? 6 : 2.4
        v.bird.bank((want.dx-v.v.dx)*v.facing/330)
        let final = arriving && dist < 56
        if final {
            FlightMotion.approach(&v.p,&v.v,goal:goal,dt:dt)
        } else {
            FlightMotion.steer(&v.p,&v.v,toward:want,response:k,dt:dt)
        }
        // Flap-glide rhythm (gliding sinks a little).
        v.cycleLeft -= dt
        if v.cycleLeft <= 0 {
            v.flapping.toggle()
            v.cycleLeft = v.flapping ? .random(in: 0.4...1.2) : .random(in: 0.25...0.7)
        }
        let near = arriving && dist < 90
        if near {
            v.phase += min(2.1,dt * 30 * v.tempo)
            v.bird.flare(v.phase)
        } else if v.flapping || v.v.dy > 40 {
            v.phase += min(2.1,dt * 24 * v.tempo)
            v.bird.flap(v.phase)
        } else {
            v.v.dy -= 35 * dt
            v.bird.glide()
        }
        if !near && v.flapping { v.p.y += sin(v.phase)*12*dt }
        // Face the way it's going (with a little hysteresis), tilt with climb/dive.
        if abs(v.v.dx) > 12 { v.facing = v.v.dx > 0 ? 1 : -1 }
        let n = v.bird.node
        n.position = v.p
        n.xScale = v.facing * abs(n.xScale)
        let pitch = max(-0.45, min(0.45, atan2(v.v.dy, abs(v.v.dx)) * 0.6)) * v.facing * (near ? -0.5 : 1)
        n.zRotation += (pitch*min(1,dist/24)-n.zRotation)*(1-exp(-12*dt))
        return hypot(goal.x-v.p.x,goal.y-v.p.y)
    }

    private func step(_ v: Visitor, dt: CGFloat, t: TimeInterval, scene: SnowScene) -> Bool {
        let n = v.bird.node
        defer { v.bird.animate(dt) }
        if let leader = v.pursuing {
            if t < v.chaseUntil && leader.mode == .flying && v.mode == .flying {
                let goal = CGPoint(x:leader.p.x-leader.facing*36,y:leader.p.y+18*sin(t*4))
                _ = fly(v,toward:goal,arriving:false,dt:dt)
                return true
            }
            v.pursuing = nil
        }
        switch v.mode {
        case .flying, .landing:
            guard let l = v.landing, let target = scene.point(of: l) else {
                // Ledge vanished: try another, or wander off.
                if !finishing, let l = scene.randomLedge(hang: false) { v.landing = l } else { takeOff(v, leave: true, scene: scene) }
                return true
            }
            let goal = v.waypoints.first ?? CGPoint(x: target.x, y: target.y + v.bird.footOffset)
            let dist = fly(v, toward: goal, arriving: v.waypoints.isEmpty, dt: dt)
            if !v.waypoints.isEmpty {
                if dist < 60 { v.waypoints.removeFirst() }
            } else if dist < 0.9 {
                land(v, on: l, at: target, scene: scene, t: t)
            }
        case .perched:
            guard let p = v.perch else { return true }
            let near = scene.cursorInside && hypot(scene.cursor.x - n.position.x, scene.cursor.y - n.position.y) < 95
            let ledgeGone = v.landing.flatMap { scene.point(of: $0) } == nil
            if near || ledgeGone || n.isHidden || t > v.stayUntil {
                takeOff(v, leave: near ? Bool.random() : Int.random(in: 0..<3) == 0, scene: scene)
                return true
            }
            guard var l = v.landing else { return true }
            if t > v.nextAct && v.hop == nil {
                v.nextAct = t + .random(in: 0.6...2.8)
                let action = [0,0,0,1,2,3,3,4,4,4].filter { $0 != v.lastPerchAction }.randomElement()!
                v.lastPerchAction = action
                switch action {
                case 0: v.bird.peck()
                case 1: v.bird.tailFlick()
                case 2: v.bird.ruffle()
                case 3:                                      // turn around
                    v.facing *= -1
                    n.xScale = v.facing * abs(n.xScale)
                default:                                     // hop along the ledge
                    let dx = CGFloat.random(in: 5...16) * (Bool.random() ? 1 : -1)
                    let nx = min(max(l.localX + dx, l.minLocalX), l.maxLocalX)
                    v.facing = nx >= l.localX ? 1 : -1
                    n.xScale = v.facing * abs(n.xScale)
                    if abs(nx-l.localX) > 1 {
                        v.hop = FlightMotion.Hop(start:l.localX,end:nx)
                    }
                }
            }
            // Keep the hop in ledge coordinates. An SKAction would fight
            // SnowScene's window tracking and snap sideways on the first tick.
            var lift: CGFloat = 0
            if var hop = v.hop {
                hop.elapsed += dt
                l.localX = hop.x
                v.landing = l
                lift = hop.lift
                v.hop = hop.progress < 1 ? hop : nil
            }
            guard let point = scene.point(of:l) else {
                takeOff(v,leave:false,scene:scene)
                return true
            }
            let y = point.y + v.bird.footOffset + lift
            p.localX = l.localX
            p.yOffset = y - (l.windowID.flatMap { scene.windows[$0]?.rect.maxY } ?? 0)
            n.position = CGPoint(x:point.x,y:y)
        case .leaving:
            let w = scene.size.width, h = scene.size.height
            let goal = v.waypoints.first ?? CGPoint(x: v.facing > 0 ? w + 80 : -80, y: h + 40)
            let dist = fly(v, toward: goal, arriving: false, dt: dt)
            if !v.waypoints.isEmpty && dist < 60 { v.waypoints.removeFirst() }
            if v.p.x < -70 || v.p.x > w + 70 || v.p.y > h + 70 {
                n.removeFromParent()
                return false
            }
        }
        return true
    }

    private func land(_ v: Visitor, on l: Ledge, at target: CGPoint, scene: SnowScene, t: TimeInterval) {
        let n = v.bird.node
        v.bird.fold()
        n.zRotation = 0
        let yOff: CGFloat
        if let wid = l.windowID, let w = scene.visibleWindows.first(where: { $0.id == wid }) { yOff = target.y + v.bird.footOffset - w.rect.maxY } else { yOff = target.y + v.bird.footOffset }
        let p = Perched(node: n, windowID: l.windowID, localX: l.localX, yOffset: yOff)
        p.draggable = false
        p.onDislodge = { [weak self, weak v, weak scene] in if let v { self?.takeOff(v, leave: true, scene: scene) } }
        scene.perch(p)
        v.perch = p
        v.mode = .perched
        v.v = .zero
        v.stayUntil = t + .random(in: 12...55)
        v.nextAct = t + .random(in: 0.3...1.2)
        n.run(.sequence([.scaleX(to: n.xScale * 1.08, y: n.yScale * 0.9, duration: 0.06), .scaleX(to: n.xScale, y: n.yScale, duration: 0.1)]))
    }

    /// Off the perch: either to another ledge (a short hop-flight) or away off screen.
    private func takeOff(_ v: Visitor, leave: Bool, scene: SnowScene?, escaping: Bool = false) {
        if case .leaving = v.mode { return }
        v.pursuing = nil
        if let p = v.perch { scene?.unperch(p) }
        v.perch = nil
        v.hop = nil
        let n = v.bird.node
        n.isHidden = false
        n.removeAllActions()
        n.yScale = v.bird.scale
        n.xScale = v.facing * v.bird.scale
        v.p = n.position
        v.v = CGVector(dx: v.facing * .random(in: 60...120), dy: .random(in: 120...200))   // spring up
        v.flapping = true
        v.cycleLeft = .random(in: 0.5...1)
        v.waypoints = []
        if !leave && !finishing, let scene, let l = scene.randomLedge(hang: false) {
            v.landing = l
            v.mode = .flying
            // A nearby landing can cancel the upward impulse. Clear the cat first.
            if escaping || Bool.random() {
                v.waypoints = [CGPoint(x: v.p.x + .random(in: -200...200), y: min(scene.size.height - 40, v.p.y + .random(in: 60...220)))]
            }
        } else {
            v.landing = nil
            v.mode = .leaving
            if let scene {
                v.waypoints = [CGPoint(x: v.p.x + v.facing * .random(in: 150...400), y: min(scene.size.height * 0.95, v.p.y + .random(in: 100...300)))]
            }
        }
    }
}

// MARK: - Butterflies

final class ButterfliesEffect: SceneEffect, Finishable {
    private final class Fly {
        let node = SKNode()
        let left: SKNode, right: SKNode
        var vel = CGVector.zero
        let phase = CGFloat.random(in: 0...6.28)
        init(color: NSColor, key: Int) {
            func wing(_ side: CGFloat) -> SKNode {
                let n = SKNode()
                n.addChild(Shape.ellipse(CGRect(x: side > 0 ? 0 : -10, y: -1, width: 10, height: 9), fill: color))
                n.addChild(Shape.ellipse(CGRect(x: side > 0 ? 0 : -7, y: -7, width: 7, height: 7), fill: color.blended(withFraction: 0.25, of: .white)))
                n.addChild(Shape.ellipse(CGRect(x: side > 0 ? 4 : -7, y: 3, width: 3, height: 3), fill: rgb(0.1, 0.1, 0.1, 0.6)))
                let holder = SKNode()
                holder.addChild(Bake.sprite(n, key: "butterfly\(key)\(side)"))
                return holder
            }
            left = wing(-1); right = wing(1)
            node.addChild(left); node.addChild(right)
            node.addChild(Bake.sprite(Shape.rect(CGRect(x: -1, y: -6, width: 2, height: 12), radius: 1, fill: rgb(0.15, 0.12, 0.1)), key: "butterfly-body"))
        }
    }

    private let root = SKNode()
    private var flies: [Fly] = []
    private var finishing = false
    var isFinishing: Bool { finishing }

    init(scene: SnowScene) {
        root.zPosition = 92
        scene.addChild(root)
        let colors = [rgb(0.98, 0.65, 0.15), rgb(0.35, 0.6, 1), rgb(1, 0.95, 0.4), rgb(0.95, 0.45, 0.75), rgb(1, 1, 1)]
        for _ in 0..<WildlifeAmount.count(.butterflies,base:Int.random(in: 4...7)) {
            let ci = Int.random(in: 0..<colors.count)
            let f = Fly(color: colors[ci], key: ci)
            f.node.position = CGPoint(x: .random(in: 0...scene.size.width), y: .random(in: 40...(scene.size.height * 0.5)))
            f.node.setScale(.random(in: 0.8...1.3))
            f.node.alpha = 0
            f.node.run(.fadeIn(withDuration: 1))
            root.addChild(f.node)
            flies.append(f)
        }
    }

    func finish() {
        finishing = true
        root.run(.sequence([.fadeOut(withDuration: 1), .removeFromParent()]))
    }

    func update(dt: CGFloat, t: TimeInterval, in scene: SnowScene) -> Bool {
        if finishing { return root.parent != nil }
        let tf = CGFloat(t), w = scene.size.width, h = scene.size.height
        for f in flies {
            let beat = abs(sin(tf * 14 + f.phase))
            f.left.xScale = 0.25 + beat * 0.75
            f.right.xScale = 0.25 + beat * 0.75
            f.vel.dx += 55*cos(tf*3+f.phase) * dt + sin(tf * 0.5 + f.phase) * 10 * dt
            f.vel.dy += 55*sin(tf*3.4+f.phase) * dt
            let p = f.node.position
            if scene.cursorInside {
                let dx = p.x - scene.cursor.x, dy = p.y - scene.cursor.y, d = max(1, hypot(dx, dy))
                if d < 120 { f.vel.dx += dx / d * 160 * dt; f.vel.dy += dy / d * 160 * dt }
            }
            if p.y > h * 0.6 { f.vel.dy -= 30 * dt }
            if p.y < 30 { f.vel.dy += 30 * dt }
            if p.x < 20 { f.vel.dx += 30 * dt }
            if p.x > w - 20 { f.vel.dx -= 30 * dt }
            let sp = hypot(f.vel.dx, f.vel.dy)
            if sp > 70 { f.vel.dx *= 70 / sp; f.vel.dy *= 70 / sp }
            f.node.position = CGPoint(x: p.x + f.vel.dx * dt, y: p.y + f.vel.dy * dt + sin(tf * 6 + f.phase) * 15 * dt)
            f.node.zRotation = -f.vel.dx / 250
        }
        return true
    }
}
