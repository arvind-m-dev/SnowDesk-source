import SpriteKit

/// Skaters, skiers and sledders that ride across the snowy ground and along window tops, jumping off the ends.
final class RidersEffect: SceneEffect, Finishable {
    enum Kind: CaseIterable { case skier, sledder, skater }

    private final class Rider {
        let kind: Kind
        let node = SKNode()
        let figure = SKNode()
        let model: RiderRig
        let cruise: CGFloat
        let rhythm = CGFloat.random(in: 5.2...8.2)
        var target: CGFloat
        var nextMove = CGFloat.random(in: 0.45...1.55)
        var drive: CGFloat = 1
        var effort: CGFloat = 1
        var tuck: CGFloat = 0
        var landing: CGFloat = 0
        var windup: CGFloat = 0
        var spin: CGFloat = 0
        var turnDuration: CGFloat = 0
        var airTime: CGFloat = 0
        var pos: CGPoint
        var vx: CGFloat
        var vy: CGFloat = 0
        var airborne = false
        var phase = CGFloat.random(in: 0...6.28)
        init(kind: Kind, pos: CGPoint, vx: CGFloat) {
            self.kind = kind
            self.pos = pos
            self.vx = vx
            cruise = vx
            target = vx
            model = RiderRig(kind)
            figure.addChild(model.stage.anchor)
            node.addChild(figure)
        }
    }

    var skaters: Bool
    var skiers: Bool
    var sledders: Bool
    private let root = SKNode()
    private var riders: [Rider] = []
    private var next: TimeInterval = 0
    private var finishing = false
    var isFinishing: Bool { finishing }

    init(skiers: Bool, sledders: Bool, skaters: Bool = false, scene: SnowScene) {
        self.skaters = skaters
        self.skiers = skiers
        self.sledders = sledders
        root.zPosition = 95
        scene.addChild(root)
    }

    func finish() { finishing = true }

    /// Send one right now (from the menu).
    func send(_ kind: Kind, scene: SnowScene) { spawn(kind, scene: scene) }

    func update(dt: CGFloat, t: TimeInterval, in scene: SnowScene) -> Bool {
        if !finishing && (skiers || sledders || skaters) {
            if next == 0 { next = t + .random(in: 3...8) }
            if t > next {
                next = t + .random(in: 5...16)
                let kinds = (skiers ? [Kind.skier] : []) + (sledders ? [Kind.sledder] : []) + (skaters ? [Kind.skater] : [])
                if riders.count < 4, let k = kinds.randomElement() { spawn(k, scene: scene) }
            }
        }
        riders.removeAll { !step($0, dt: dt, scene: scene) }
        if finishing && riders.isEmpty { root.removeFromParent(); return false }
        return true
    }

    private func spawn(_ kind: Kind, scene: SnowScene) {
        let dir: CGFloat = Bool.random() ? 1 : -1
        var start = CGPoint(x: dir > 0 ? -30 : scene.size.width + 30, y: 0)
        // Half the time, start on top of a window so it can ski off the end.
        let ledges = scene.visibleWindows.filter {
            $0.rect.width > 240 && $0.rect.maxY < scene.size.height - scene.safeTop - 60 && $0.rect.minX >= 0 && $0.rect.maxX <= scene.size.width
        }
        if Bool.random(), let w = ledges.randomElement() {
            start = CGPoint(x: dir > 0 ? w.rect.minX + 12 : w.rect.maxX - 12, y: w.rect.maxY + 14)
        } else {
            start.y = scene.surface(under: max(0, min(start.x, scene.size.width - 1)), atOrBelow: scene.size.height - scene.safeTop - 56).top
        }
        let speed: CGFloat = kind == .skier ? .random(in: 120...190) : .random(in: 95...150)
        let r = Rider(kind: kind, pos: start, vx: dir * speed)
        r.airborne = true
        r.node.xScale = dir
        r.node.position = start
        r.node.alpha = 0
        r.node.run(.fadeIn(withDuration: 0.3))
        root.addChild(r.node)
        riders.append(r)
    }

    private func step(_ r: Rider, dt: CGFloat, scene: SnowScene) -> Bool {
        guard dt > 0 else { return true }
        r.phase += dt * r.rhythm * abs(r.vx/r.cruise)
        r.vx += (r.target-r.vx) * min(1,dt*2.3)
        r.effort += (r.drive-r.effort)*min(1,dt*5)
        r.landing = max(0,r.landing-dt*3.4)
        if !r.airborne {
            r.nextMove -= dt
            if r.windup > 0 {
                r.windup -= dt
                if r.windup <= 0 { jump(r, edge:false) }
            } else if r.nextMove <= 0 {
                r.nextMove = .random(in: 1.1...3.6)
                let move = Int.random(in: 0..<7)
                r.target = r.cruise * (move < 2 ? .random(in: 0.62...0.94) : .random(in: 1...1.34))
                r.drive = move < 2 ? 0.08 : .random(in: 0.56...1)
                if move >= 5 && r.kind != .sledder && r.pos.y < scene.size.height-80 {
                    r.windup = .random(in: 0.17...0.29)
                }
            }
        }
        let nx = r.pos.x + r.vx * dt
        let clampedX = min(max(nx, 0), scene.size.width - 1)
        let s = scene.surface(under: clampedX, atOrBelow: r.pos.y + 3)
        if r.airborne {
            r.airTime += dt
            r.vy -= 950 * dt
            var ny = r.pos.y + r.vy * dt
            if ny <= s.top && r.vy <= 0 {
                ny = s.top
                r.airborne = false
                r.landing = min(1,abs(r.vy)/280)
                if r.vy < -250 { puff(at: CGPoint(x: nx, y: ny), n: 10, scene: scene) }
                r.vy = 0
            }
            r.pos = CGPoint(x: nx, y: ny)
            r.figure.zRotation += ((r.vy > 0 ? 0.25 : -0.15) - r.figure.zRotation) * min(1, dt * 4)
        } else if s.top < r.pos.y - 5 {
            // Ran off a ledge: a little hop, then fly.
            jump(r, edge:true)
            r.pos = CGPoint(x: nx, y: r.pos.y)
            Sound.shared.play(.pop, volume: 0.25)
        } else {
            // Ride the surface, tilting with the slope.
            let ahead = scene.surface(under: min(max(nx + 6 * (r.vx > 0 ? 1 : -1), 0), scene.size.width - 1), atOrBelow: s.top + 4).top
            let slope = atan2(ahead - s.top, 6)     // nose up going uphill (the node is mirrored when heading left)
            r.figure.zRotation += (max(-0.5, min(0.5, slope)) - r.figure.zRotation) * min(1, dt * 8)
            r.pos = CGPoint(x: nx, y: s.top)
            if Int.random(in: 0..<4) == 0 && s.top - s.baseY > 1.5 {
                scene.spawnChunk(at: CGPoint(x: nx - r.vx * 0.06, y: s.top + 2), vx: -r.vx * .random(in: 0.2...0.5), vy: -.random(in: 60...160))
            }
        }
        r.node.position = r.pos
        let crouch = r.windup > 0 ? 1 : max(r.landing,r.effort < 0.2 ? 0.42 : 0)
        r.tuck += (crouch-r.tuck) * min(1,dt*12)
        let turn = r.turnDuration > 0 && r.airborne ? min(1,r.airTime/r.turnDuration) : 0
        let spin = r.spin * turn * turn * (3-2*turn)
        r.model.pose(phase:Float(r.phase),effort:Float(r.effort),tuck:Float(r.tuck),
                     air:r.airborne ? 1 : 0,spin:Float(spin))
        let out = r.pos.x < -60 || r.pos.x > scene.size.width + 60 || r.pos.y < -40
        if out { r.node.removeFromParent() } else { r.model.stage.display(dt:dt) }
        return !out
    }

    private func puff(at p: CGPoint, n: Int, scene: SnowScene) {
        for _ in 0..<n { scene.spawnChunk(at: p, vx: .random(in: -120...120), vy: -.random(in: 80...220)) }
    }

    private func jump(_ r: Rider, edge: Bool) {
        r.airborne = true
        r.airTime = 0
        r.windup = 0
        r.vy = r.kind == .sledder ? .random(in:70...112) : .random(in:165...258)
        let canSpin = r.kind == .skater && !edge && r.vy > 205
        r.spin = canSpin && Bool.random() ? 2 * .pi : 0
        r.turnDuration = 1.78*r.vy/950
    }
}
