import SpriteKit

/// The desktop cat's brain: a small state machine on top of CatRig.
/// Peeks in from a screen edge, sits and watches you, follows and plays with the pointer, runs along the
/// Dock, jumps onto window tops, naps, and now and then pinches a snowman's head to play with.
/// Clicks always pass through to your apps; ⌘-click the cat to pet it.
final class CatEffect: SceneEffect, Finishable {
    enum State: String {
        case peek, enter, sit, watch, walk, follow, swipe, crouch, air, dockRun, sleep, groom, ledge, steal, play, leave, hiding
    }

    private let rig: CatRig
    private let shadow: SKSpriteNode
    private let hearts = SKNode()
    private var scale: CGFloat
    private var baseScale: CGFloat = 1
    func resize() { scale = baseScale * PetRegistry.shared.profiles[0].size }
    private(set) var state = State.peek
    private var timer: CGFloat = 0
    private var pos = CGPoint.zero
    private var dir: CGFloat = 1
    private var phase: CGFloat = 0
    private var walkTo: CGFloat = 0
    private var vel = CGVector.zero
    private var landing: Ledge?          // where a jump lands (nil = the ground)
    private var onLedge: Ledge?
    private var afterLanding = State.sit
    private var still: CGFloat = 0        // how long the pointer has been still
    private var away: CGFloat = 0         // how long since the pointer did anything near
    private var carried: SKNode?
    private var prop: DeskProp?
    private var lastSteal: CGFloat = -60
    private var finishing = false
    private var hideCheck: CGFloat = 0
    private var hiddenForFullScreen = false
    var isFinishing: Bool { finishing }
    var energy: CGFloat = 1               // 0.5 calm … 1.5 playful
    private var absorb: CGFloat = 0       // landing compression, seconds left

    init(scene: SnowScene, outfit: CatOutfit) {
        baseScale = max(1, scene.size.height / 1080) * 1.25
        scale = baseScale * PetRegistry.shared.profiles[0].size
        rig = CatRig(outfit: outfit)
        shadow = SKSpriteNode(texture: Tex.glow, size: CGSize(width: 70 * scale, height: 10 * scale))
        shadow.color = .black
        shadow.colorBlendFactor = 1
        shadow.alpha = 0.3
        shadow.zPosition = 63.9
        rig.root.zPosition = 64
        hearts.zPosition = 65
        scene.addChild(shadow)
        scene.addChild(rig.root)
        scene.addChild(hearts)
        startPeek(in: scene)
    }

    func finish() { finishing = true; state = .leave; walkTo = dir > 0 ? 99999 : -99999 }

    /// Peek in from a side again ("Call the cat").
    func call(in scene: SnowScene) { if state != .leave { startPeek(in: scene) } }
    func nap() { state = .sleep; timer = 0 }

    /// Test hook: hold one pose at a spot (used by --demo to snapshot the rig).
    func debugFreeze(_ p: CatPose, at point: CGPoint, facing: CGFloat = 1) {
        state = .hiding
        pos = point
        dir = facing
        rig.pose = p
        rig.target = p
    }

    /// Test hook: go and pinch the nearest snowman's head now.
    func debugSteal(in scene: SnowScene) {
        if let p = scene.props(kind: "snowman").first(where: { $0.topPiece != nil }) { prop = p; onLedge = nil; setState(.steal) }
    }

    // MARK: - Surfaces

    private func dockRect(_ scene: SnowScene) -> CGRect? {
        guard let g = DockInfo.iconRow() else { return nil }
        let r = g.offsetBy(dx: -scene.screenFrame.minX, dy: -scene.screenFrame.minY)
        return r.intersects(scene.frame) ? r : nil
    }

    /// Height of the floor under x: the top of the Dock where it is, otherwise the snow on the ground.
    private func floorY(_ x: CGFloat, _ scene: SnowScene) -> CGFloat {
        if let d = dockRect(scene), x > d.minX + 8, x < d.maxX - 8 { return d.maxY - 3 }
        let c = scene.ground.column(forLocalX: min(max(x, 0), scene.size.width - 1)) ?? 0
        return scene.ground.height(at: c)
    }

    private var headPoint: CGPoint { CGPoint(x: pos.x + dir * 30 * scale, y: pos.y + 52 * scale) }

    // MARK: - Frame

    func update(dt: CGFloat, t: TimeInterval, in scene: SnowScene) -> Bool {
        let tf = CGFloat(t)
        timer += dt

        // Step aside for full-screen apps (videos, presentations, games).
        hideCheck -= dt
        if hideCheck <= 0 {
            hideCheck = 1
            hiddenForFullScreen = scene.visibleWindows.contains { $0.rect.width >= scene.size.width - 2 && $0.rect.height >= scene.size.height - 2 }
        }
        let wantAlpha: CGFloat = hiddenForFullScreen ? 0 : 1
        rig.root.alpha += (wantAlpha - rig.root.alpha) * min(1, dt * 4)
        shadow.alpha = rig.root.alpha * 0.3
        if hiddenForFullScreen && rig.root.alpha < 0.02 { return true }

        // Pointer bookkeeping
        let cur = scene.cursor
        let inside = scene.cursorInside
        let moving = inside && scene.cursorSpeed > 25
        still = moving ? 0 : still + dt
        let dHead = hypot(cur.x - headPoint.x, cur.y - headPoint.y)
        let nearPointer = inside && dHead < 320 * scale
        away = (nearPointer && moving) ? 0 : away + dt
        rig.lookAt = (inside && dHead < 700) ? cur : nil

        think(dt: dt, tf: tf, scene: scene, cur: cur, inside: inside, moving: moving, dHead: dHead)
        if absorb > 0 {
            absorb = max(0, absorb - dt)
            var p = CatPose.land
            p.toe = 0.12 + absorb * 1.4
            p.tailTip = 0.2 + absorb
            rig.target = p
        }

        // Place the rig (lifted when it lies on its back)
        rig.root.xScale = dir * scale
        rig.root.yScale = scale
        rig.update(dt: dt, t: tf, in: scene, speed: state == .air ? 16 : 9)
        rig.root.position = CGPoint(x: pos.x, y: pos.y + rig.pose.lift * scale)
        shadow.position = CGPoint(x: pos.x, y: state == .air ? floorY(pos.x, scene) : pos.y + 1)
        shadow.xScale = state == .air ? 0.7 : 1
        if let c = carried { place(carried: c, scene: scene) }

        if state == .leave && (pos.x < -120 * scale || pos.x > scene.size.width + 120 * scale) {
            [rig.root, shadow, hearts].forEach { $0.removeFromParent() }
            carried?.removeFromParent()
            prop?.restoreTopPiece()
            return false
        }
        return true
    }

    // MARK: - Behaviour

    private func think(dt: CGFloat, tf: CGFloat, scene: SnowScene, cur: CGPoint, inside: Bool, moving: Bool, dHead: CGFloat) {
        let w = scene.size.width
        let pointerLow = cur.y < pos.y + 260 * scale
        let wantsToPlay = inside && moving && pointerLow && dHead < 360 * scale && carried == nil

        switch state {
        case .peek:
            // Only the head shows past the screen edge; it looks around, ears twitching.
            var p = CatPose.stand
            p.neck = 0.25; p.head = 0.15 + sin(tf * 0.9) * 0.15; p.ears = sin(tf * 2.3) * 0.1; p.pupil = 0.6
            rig.target = p
            if timer > 3.2 || wantsToPlay { setState(.enter); walkTo = dir > 0 ? .random(in: 140...360) : w - .random(in: 140...360) }
            stickToFloor(scene, dt: dt)

        case .enter, .walk, .leave:
            move(toward: walkTo, speed: state == .leave ? 120 : 50, run: state == .leave, dt: dt, scene: scene)
            if abs(walkTo - pos.x) < 4 && state != .leave { setState(.sit) }
            if wantsToPlay && state != .leave { setState(.follow) }

        case .sit, .watch:
            var p = CatPose.sit
            aimHead(&p, at: inside ? cur : nil)
            if state == .watch { p.ears = 0.05; p.pupil = 0.7; p.tailWave = 0.3; p.tailSpeed = 4 }
            // Being petted: the pointer rests on its head.
            if inside && still > 0.5 && dHead < 34 * scale {
                p.eyelid = 0.65; p.head -= 0.15; p.ears = 0.2
                if Int.random(in: 0..<14) == 0 { spawnHeart(scene) }
                timer = 0
            }
            rig.target = p
            stickToFloor(scene, dt: dt)
            if inside && dHead < 600 && state == .sit { state = .watch }
            if inside, (cur.x - pos.x) * dir < -60 * scale, timer > 0.8 { dir = -dir; timer = 0 }       // turn to face you
            if wantsToPlay && timer > 0.4 { setState(.follow); break }
            if onLedge != nil && timer > .random(in: 6...14) / energy { jumpDown(scene); break }
            if timer > CGFloat.random(in: 5...11) / energy { pickSomething(scene) }

        case .follow:
            let dx = cur.x - pos.x
            if !inside || !pointerLow || still > 2.5 { setState(.watch); break }
            if abs(dx) > 44 * scale {
                move(toward: cur.x - (dx > 0 ? 34 : -34) * scale, speed: abs(dx) > 220 ? 200 : 70, run: abs(dx) > 220, dt: dt, scene: scene)
            } else {
                dir = dx >= 0 ? 1 : -1
                let up = cur.y - pos.y
                if up > 30 * scale && up < 120 * scale { setState(.swipe) }
                else if up <= 30 * scale { setState(.crouch); walkTo = cur.x }
                else { var p = CatPose.sit; aimHead(&p, at: cur); p.pupil = 1; rig.target = p; stickToFloor(scene, dt: dt) }
            }

        case .swipe:
            // Bat at the pointer with the near front paw.
            var p = CatPose.sit
            aimHead(&p, at: cur)
            p.pupil = 1; p.ears = -0.1
            p.frontNear = .init(upper: -2.2 + sin(tf * 13) * 0.55, lower: 0.9 + sin(tf * 13 + 1) * 0.4, paw: -0.6)
            rig.target = p
            stickToFloor(scene, dt: dt)
            if timer > 1.3 { setState(wantsToPlay ? .follow : .watch) }

        case .crouch:
            var p = CatPose.crouch
            p.hipsAngle = sin(tf * 22) * 0.09                       // the butt wiggle
            p.tailTip = 0.35; p.earFar = -0.12; p.whisker = 0.12
            rig.target = p
            stickToFloor(scene, dt: dt)
            if timer > 0.55 {
                let tx = min(max(walkTo, 40), w - 40)
                jump(to: nil, x: tx, peak: 50 * scale, scene: scene, then: .sit)
            }

        case .air:
            vel.dy -= 1700 * scale * dt
            pos.x += vel.dx * dt
            pos.y += vel.dy * dt
            var p = CatPose.leap
            if vel.dy < 0 {
                p.frontNear.upper = -0.6; p.frontFar.upper = -0.5; p.backNear.upper = 0.5
                p.ears = 0.18; p.toe = 0.3; p.tailTip = 0.4
            } else {
                p.ears = -0.22; p.tailTip = -0.15
            }
            rig.target = p
            if let c = carried == nil ? prop : nil, let piece = c.topPiece, hypot(piece.center.x - headPoint.x, piece.center.y - headPoint.y) < piece.radius + 26 * scale {
                carried = c.takeTopPiece()
                if let n = carried { scene.addChild(n); n.zPosition = 64.5; Sound.shared.play(.pop, volume: 0.5) }
            }
            land(scene)

        case .dockRun:
            move(toward: walkTo, speed: 230, run: true, dt: dt, scene: scene)
            if abs(walkTo - pos.x) < 6 {
                setState(.sit)
                rig.jolt(CGVector(dx: -dir * 120, dy: 40))
            }

        case .sleep:
            rig.target = timer < 1.2 ? .loaf : .sleep
            stickToFloor(scene, dt: dt)
            if (inside && scene.cursorSpeed > 400 && dHead < 200 * scale) || timer > .random(in: 40...90) / energy {
                setState(.groom)       // wakes up, has a wash
            }

        case .groom:
            var p = CatPose.sit
            p.head = -0.55; p.neck = 0.0; p.eyelid = 0.5
            p.frontNear = .init(upper: -1.6, lower: 2.1 + sin(tf * 9) * 0.25, paw: 0.4)
            rig.target = p
            stickToFloor(scene, dt: dt)
            if timer > 2.6 { setState(.sit) }

        case .ledge:
            // Walk along a window's top edge, riding along when the window moves.
            guard var l = onLedge, let p = scene.point(of: l) else { fall(); break }
            if abs(walkTo - l.localX) > 3 {
                let step = (walkTo > l.localX ? 1 : -1) * 45 * scale * dt
                dir = step > 0 ? 1 : -1
                l.localX = min(max(l.localX + step, l.minLocalX), l.maxLocalX)
                onLedge = l
                phase += abs(step) * 0.11
                rig.target = .gait(phase: phase, run: false)
            } else {
                setState(.sit)
            }
            pos = p

        case .steal:
            guard let pr = prop, let b = pr.base, pr.topPiece != nil else { prop = nil; setState(.sit); break }
            let side: CGFloat = pos.x < b.x ? -1 : 1
            let spot = b.x + side * 40 * scale
            if abs(spot - pos.x) > 5 {
                move(toward: spot, speed: 90, run: false, dt: dt, scene: scene)
            } else {
                dir = -side
                setState(.crouch)
                walkTo = b.x - side * 30 * scale        // leap past the head, grabbing it on the way
                afterLanding = .play
            }

        case .play:
            // On its back, hugging the stolen snowball, kicking happily.
            var p = CatPose.onBack
            p.backNear.upper = 0.4 + sin(tf * 9) * 0.35
            p.backFar.upper = 0.5 + sin(tf * 9 + 1.6) * 0.35
            p.frontNear.upper = 0.95 + sin(tf * 4) * 0.12
            rig.target = p
            stickToFloor(scene, dt: dt)
            if timer > 7 { dropCarried(scene); setState(.sit) }

        case .hiding:
            break
        }
    }

    private func pickSomething(_ scene: SnowScene) {
        let w = scene.size.width
        let r = CGFloat.random(in: 0...1)
        if carried == nil, scene.now - Double(lastSteal) > 45, onLedge == nil,
           let p = scene.props(kind: "snowman").filter({ $0.topPiece != nil && $0.base != nil }).randomElement(), r < 0.55 {
            prop = p
            lastSteal = CGFloat(scene.now)
            setState(.steal)
        } else if onLedge == nil, let d = dockRect(scene), r < 0.35 {
            setState(.dockRun)
            walkTo = abs(pos.x - d.minX) > abs(pos.x - d.maxX) ? d.minX + 14 : d.maxX - 14
        } else if onLedge == nil, r < 0.55, let l = reachableLedge(scene) {
            let target = scene.point(of: l)!
            walkTo = target.x - dir * 40 * scale
            jump(to: l, x: target.x, peak: max(40, target.y - pos.y + 50 * scale), scene: scene, then: .sit)
        } else if away > 50 / energy && r < 0.8 {
            setState(.sleep)
        } else if r < 0.7 {
            setState(.groom)
        } else if let l = onLedge {
            setState(.ledge)
            walkTo = CGFloat.random(in: l.minLocalX...l.maxLocalX)
        } else {
            setState(.walk)
            walkTo = .random(in: 80...(w - 80))
        }
    }

    private func reachableLedge(_ scene: SnowScene) -> Ledge? {
        for _ in 0..<6 {
            guard let l = scene.randomLedge(hang: false), l.windowID != nil, let p = scene.point(of: l) else { continue }
            let up = p.y - pos.y
            if up > 40, up < 320 * scale, abs(p.x - pos.x) < 520 { return l }
        }
        return nil
    }

    // MARK: - Movement helpers

    private func setState(_ s: State) {
        state = s
        timer = 0
    }

    private func startPeek(in scene: SnowScene) {
        dropCarried(scene)
        onLedge = nil
        dir = Bool.random() ? 1 : -1
        pos.x = dir > 0 ? -24 * scale : scene.size.width + 24 * scale     // body off-screen, head peeking in
        pos.y = floorY(pos.x, scene)
        rig.pose = .stand
        setState(.peek)
    }

    private func move(toward x: CGFloat, speed: CGFloat, run: Bool, dt: CGFloat, scene: SnowScene) {
        let dx = x - pos.x
        guard abs(dx) > 0.5 else { return }
        dir = dx > 0 ? 1 : -1
        let size = max(0.5, PetRegistry.shared.profiles[0].size)
        let bodyRate = energy / sqrt(size)
        let step = min(abs(dx), speed * scale * bodyRate * dt)
        pos.x += dir * step
        phase += step / scale * (run ? 0.085 : 0.11)
        var gait = CatPose.gait(phase: phase, run: run)
        gait.tailWave *= 0.7 + energy * 0.35
        gait.tailTip *= 0.6 + energy * 0.5
        if run { gait.ears = -0.08 - 0.1 * energy }
        rig.target = gait
        stickToFloor(scene, dt: dt)
    }

    private func stickToFloor(_ scene: SnowScene, dt: CGFloat) {
        if let l = onLedge {
            if let p = scene.point(of: l) { pos = p } else { fall() }
            return
        }
        let f = floorY(pos.x, scene)
        if pos.y > f + 30 { vel = CGVector(dx: 0, dy: 0); landing = nil; afterLanding = .sit; state = .air; timer = 0; return }   // walked off the Dock
        pos.y += (f - pos.y) * min(1, dt * 14)
    }

    private func jump(to ledge: Ledge?, x: CGFloat, peak: CGFloat, scene: SnowScene, then: State) {
        let targetY = ledge.flatMap { scene.point(of: $0)?.y } ?? floorY(x, scene)
        let size = max(0.5, PetRegistry.shared.profiles[0].size)
        let g = 1700 * scale
        let needed = max(0, targetY - pos.y + 20)
        let flourish = max(0, peak - needed)
        let heft = (0.75 + 0.4 / size) * (0.85 + energy * 0.15)
        let h = needed + flourish * heft
        let vy = sqrt(2 * g * h)
        let tUp = vy / g
        let tDown = sqrt(max(0.01, 2 * (h - (targetY - pos.y)) / g))
        vel = CGVector(dx: (x - pos.x) / (tUp + tDown), dy: vy)
        dir = vel.dx >= 0 ? 1 : -1
        landing = ledge
        afterLanding = then == .sit && prop != nil && state == .crouch ? afterLanding : then
        onLedge = nil
        state = .air
        timer = 0
        rig.jolt(CGVector(dx: 0, dy: -80))
    }

    private func land(_ scene: SnowScene) {
        guard vel.dy < 0 else { return }
        if let l = landing, let p = scene.point(of: l) {
            if pos.y <= p.y && abs(pos.x - p.x) < 60 {
                pos = p; onLedge = l; landing = nil
                rig.jolt(CGVector(dx: 0, dy: 160))
                absorb = 0.1 + 0.07 * PetRegistry.shared.profiles[0].size
                setState(afterLanding)
            }
            return
        }
        let f = floorY(pos.x, scene)
        if pos.y <= f {
            pos.y = f; landing = nil; onLedge = nil
            rig.jolt(CGVector(dx: 0, dy: 160))
            absorb = 0.1 + 0.07 * PetRegistry.shared.profiles[0].size
            let next = afterLanding
            afterLanding = .sit
            setState(carried != nil ? .play : (next == .play ? .sit : next))
        }
    }

    private func fall() {
        onLedge = nil
        landing = nil
        vel = CGVector(dx: 0, dy: 0)
        afterLanding = .sit
        state = .air
        timer = 0
    }

    private func jumpDown(_ scene: SnowScene) {
        let x = min(max(pos.x + dir * 70 * scale, 40), scene.size.width - 40)
        jump(to: nil, x: x, peak: 20 * scale, scene: scene, then: .sit)
    }

    private func aimHead(_ p: inout CatPose, at target: CGPoint?) {
        guard let c = target else { return }
        let dx = (c.x - headPoint.x) * dir, dy = c.y - headPoint.y
        let a = atan2(dy, max(30, abs(dx)))
        p.head += min(0.75, max(-0.55, a * 0.8))
        p.ears = dx < 0 ? 0.15 : 0
    }

    // MARK: - Carried snowball

    private func place(carried c: SKNode, scene: SnowScene) {
        // Held between the front paws (works upright, mid-air and on its back).
        let local = state == .play ? CGPoint(x: 6, y: 16) : CGPoint(x: 24, y: 40)
        c.position = rig.root.convert(local, to: scene)
        c.setScale(scale * 0.8)
        c.zRotation = state == .play ? sin(CGFloat(scene.now) * 3) * 0.3 : 0
    }

    private func dropCarried(_ scene: SnowScene) {
        guard let c = carried else { return }
        carried = nil
        let roll = SKAction.group([.moveBy(x: dir * 90 * scale, y: 0, duration: 1.4), .rotate(byAngle: -dir * 4, duration: 1.4)])
        roll.timingMode = .easeOut
        c.run(.sequence([roll, .wait(forDuration: 2), .fadeOut(withDuration: 0.8), .removeFromParent()]))
        if let p = prop {
            prop = nil
            c.run(.wait(forDuration: 14)) { p.restoreTopPiece() }      // a new head appears later
        }
    }

    // MARK: - Petting

    func click(at p: CGPoint, count: Int, in scene: SnowScene) -> Bool {
        guard NSEvent.modifierFlags.contains(.command) else { return false }       // plain clicks are for your apps
        let f = rig.root.calculateAccumulatedFrame().insetBy(dx: -10, dy: -10)
        guard f.contains(p) else { return false }
        for _ in 0..<5 { spawnHeart(scene) }
        if state == .sleep { setState(.groom) } else { setState(.sit) }
        return true
    }

    private func spawnHeart(_ scene: SnowScene) {
        let h = Shape.node(heartPath(6 * scale), fill: rgb(0.95, 0.36, 0.48))
        h.position = CGPoint(x: headPoint.x + .random(in: -12...12), y: headPoint.y + 12 * scale)
        hearts.addChild(h)
        h.run(.sequence([.group([.moveBy(x: .random(in: -14...14), y: 46 * scale, duration: 1.4), .fadeOut(withDuration: 1.4)]), .removeFromParent()]))
    }

    private func heartPath(_ r: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: -r))
        p.addCurve(to: CGPoint(x: -r, y: r * 0.4), control1: CGPoint(x: -r * 0.6, y: -r * 0.5), control2: CGPoint(x: -r, y: -r * 0.1))
        p.addArc(center: CGPoint(x: -r * 0.5, y: r * 0.4), radius: r * 0.5, startAngle: .pi, endAngle: 0, clockwise: true)
        p.addArc(center: CGPoint(x: r * 0.5, y: r * 0.4), radius: r * 0.5, startAngle: .pi, endAngle: 0, clockwise: true)
        p.addCurve(to: CGPoint(x: 0, y: -r), control1: CGPoint(x: r, y: -r * 0.1), control2: CGPoint(x: r * 0.6, y: -r * 0.5))
        return p
    }
}
