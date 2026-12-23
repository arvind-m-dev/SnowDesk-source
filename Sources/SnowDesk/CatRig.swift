import SpriteKit

/// A natural-looking black cat built from jointed parts ("bones"), drawn in code (no image assets).
/// Side view facing +x; the origin is on the ground under the middle of the body.
///
/// Bones: hips and chest (a flexible spine with a belly between), 4 legs × (upper, lower, paw),
/// neck → head (ears that swivel independently, eyes with saccades, pupils and eyelids, nose, whiskers),
/// an 8-segment tail whose tip lashes on its own, and an optional Santa hat (with a springy pom) and scarf with a bell.
final class CatRig {
    let root = SKNode()

    // Spine
    private let hips = SKNode(), chest = SKNode()
    private let hipsSprite: SKSpriteNode, chestSprite: SKSpriteNode, belly: SKSpriteNode
    // Legs: front-far, back-far, front-near, back-near
    private(set) var legs: [Leg] = []
    // Head
    private let neck = SKNode(), head = SKNode()
    private let earNear = SKNode(), earFar = SKNode()
    private let whiskers = SKSpriteNode(texture: CatTex.whiskers)
    private var eyes: [(ball: SKSpriteNode, pupil: SKSpriteNode, lid: SKSpriteNode, shine: SKSpriteNode, centre: CGPoint)] = []
    // Tail
    private var tail: [SKNode] = []
    private let sheen = SKShapeNode()
    // Outfit
    private let hat = SKNode(), pom = SKNode(), scarfTail = SKNode()
    private var pomVel = CGVector.zero, pomPos = CGPoint.zero

    final class Leg {
        let shoulder = SKNode(), knee = SKNode(), paw: SKSpriteNode
        let front: Bool
        init(front: Bool, paw: SKSpriteNode) { self.front = front; self.paw = paw }
    }

    /// Current pose (smoothed toward `target` every frame).
    var pose = CatPose.stand
    var target = CatPose.stand
    /// Where the eyes look, in scene coordinates (nil = straight ahead).
    var lookAt: CGPoint?
    /// 0 = eyes open, 1 = shut.
    var blink: CGFloat = 0
    private var blinkTimer: CGFloat = 2
    private var blinkSpeed: CGFloat = 7
    private var twitchTimer: CGFloat = 3
    private var twitch: CGFloat = 0
    private var saccade = CGPoint.zero
    private var saccadeTimer: CGFloat = 0.6
    private var earAim: CGFloat = 0

    static let fur = rgb(0.10, 0.10, 0.12), furFar = rgb(0.06, 0.06, 0.075)

    init(outfit: CatOutfit) {
        hipsSprite = SKSpriteNode(texture: CatTex.hips)
        chestSprite = SKSpriteNode(texture: CatTex.chest)
        belly = SKSpriteNode(texture: CatTex.belly)

        // Far legs first (behind), then tail, body, near legs, head on top.
        addLeg(front: true, far: true)
        addLeg(front: false, far: true)

        // Tail: chained segments, each a child of the one before.
        var parent: SKNode = hips
        for i in 0..<12 {
            let seg = SKNode()
            seg.position = i == 0 ? CGPoint(x: -14, y: 6) : CGPoint(x: -4.1, y: 0)
            let r = 4.3 - CGFloat(i) * 0.18
            let s = SKSpriteNode(texture: CatTex.blob, size: CGSize(width: r * 2 + 2.5, height: r * 2))
            s.position = CGPoint(x: -2, y: 0)
            seg.addChild(s)
            parent.addChild(seg)
            tail.append(seg)
            parent = seg
        }

        hips.addChild(hipsSprite)
        root.addChild(hips)
        root.addChild(belly)
        chest.addChild(chestSprite)
        root.addChild(chest)
        sheen.strokeColor = NSColor(calibratedRed: 0.55, green: 0.6, blue: 0.75, alpha: 0.32)
        sheen.lineWidth = 1.8
        sheen.lineCap = .round
        root.addChild(sheen)

        addLeg(front: false, far: false)
        addLeg(front: true, far: false)

        // Neck and head
        neck.position = CGPoint(x: 10, y: 9)
        chest.addChild(neck)
        head.position = CGPoint(x: 9, y: 10)
        neck.addChild(head)
        earFar.position = CGPoint(x: -6, y: 10)
        let ef = SKSpriteNode(texture: CatTex.ear)
        ef.anchorPoint = CGPoint(x: 0.5, y: 0.1)
        ef.color = .black; ef.colorBlendFactor = 0.35
        earFar.addChild(ef)
        head.addChild(earFar)
        let skull = SKSpriteNode(texture: CatTex.head)
        head.addChild(skull)
        earNear.position = CGPoint(x: 5, y: 11)
        let en = SKSpriteNode(texture: CatTex.ear)
        en.anchorPoint = CGPoint(x: 0.5, y: 0.1)
        earNear.addChild(en)
        head.addChild(earNear)
        // 3/4 face: two eyes, the near one a little bigger
        for (c, s) in [(CGPoint(x: -1.5, y: 1.5), CGFloat(0.9)), (CGPoint(x: 9, y: 1.5), CGFloat(1))] {
            let ball = SKSpriteNode(texture: CatTex.eye, size: CGSize(width: 9.5 * s, height: 10 * s))
            ball.position = c
            let pupil = SKSpriteNode(texture: CatTex.pupil, size: CGSize(width: 3.4 * s, height: 8 * s))
            pupil.position = c
            let shine = SKSpriteNode(texture: Tex.glow, size: CGSize(width: 3 * s, height: 3 * s))
            shine.position = CGPoint(x: c.x + 1.6, y: c.y + 2.2)
            let lid = SKSpriteNode(color: CatRig.fur, size: CGSize(width: 11 * s, height: 11 * s))
            lid.anchorPoint = CGPoint(x: 0.5, y: 1)
            lid.position = CGPoint(x: c.x, y: c.y + 5.5 * s)
            lid.yScale = 0
            for n in [ball, pupil, shine, lid] as [SKNode] { head.addChild(n) }
            eyes.append((ball, pupil, lid, shine, c))
        }
        let nose = SKSpriteNode(texture: CatTex.nose)
        nose.position = CGPoint(x: 15.5, y: -3.5)
        head.addChild(nose)
        whiskers.position = CGPoint(x: 13, y: -5)
        head.addChild(whiskers)

        if outfit == .santa {
            // Scarf: a band round the neck and a swinging tail with a bell.
            let band = SKSpriteNode(texture: CatTex.scarfBand)
            band.position = CGPoint(x: 2, y: 2)
            neck.addChild(band)
            scarfTail.position = CGPoint(x: -2, y: 0)
            let st = SKSpriteNode(texture: CatTex.scarfTail)
            st.anchorPoint = CGPoint(x: 0.5, y: 1)
            scarfTail.addChild(st)
            neck.addChild(scarfTail)
            let bell = SKSpriteNode(texture: CatTex.bell)
            bell.position = CGPoint(x: 6, y: -2)
            neck.addChild(bell)
            // Hat, tilted back, with a pom on a spring.
            hat.position = CGPoint(x: -1, y: 11)
            hat.zRotation = 0.35
            let cone = SKSpriteNode(texture: CatTex.hat)
            cone.anchorPoint = CGPoint(x: 0.5, y: 0.08)
            hat.addChild(cone)
            pom.position = CGPoint(x: -10, y: 16)
            pom.addChild(SKSpriteNode(texture: CatTex.pom))
            hat.addChild(pom)
            head.addChild(hat)
        }
        layerInOrder(root)
        apply()
    }

    private func addLeg(front: Bool, far: Bool) {
        let paw = SKSpriteNode(texture: CatTex.paw)
        let leg = Leg(front: front, paw: paw)
        let upper = SKSpriteNode(texture: front ? CatTex.foreleg : CatTex.thigh)
        upper.anchorPoint = CGPoint(x: 0.5, y: 0.92)
        let lower = SKSpriteNode(texture: CatTex.shin)
        lower.anchorPoint = CGPoint(x: 0.5, y: 0.92)
        paw.anchorPoint = CGPoint(x: 0.35, y: 0.5)
        paw.position = CGPoint(x: 0, y: -12)
        if far { for s in [upper, lower, paw] { s.color = .black; s.colorBlendFactor = 0.4 } }
        leg.shoulder.position = front ? CGPoint(x: far ? 5 : 7, y: -4) : CGPoint(x: far ? -3 : -1, y: -3)
        leg.knee.position = CGPoint(x: 0, y: front ? -12 : -11)
        leg.shoulder.addChild(upper)
        leg.knee.addChild(lower)
        leg.knee.addChild(paw)
        leg.shoulder.addChild(leg.knee)
        (front ? chest : hips).addChild(leg.shoulder)
        legs.append(leg)
    }

    /// Advance timers, smooth the pose toward the target and apply it to the bones.
    func update(dt: CGFloat, t: CGFloat, in scene: SKScene, speed: CGFloat = 10) {
        pose.blend(toward: target, amount: 1 - exp(-speed * dt))

        // Blinks and ear twitches keep it alive.
        blinkTimer -= dt
        if blinkTimer <= 0 {
            let slow = pose.pupil < 0.45 && CGFloat.random(in: 0...1) < 0.35
            blinkTimer = slow ? .random(in: 1.4...2.4) : .random(in: 2.5...6)
            blink = slow ? 0.72 : 1
            blinkSpeed = slow ? 2.4 : 7
        }
        blink = max(0, blink - dt * blinkSpeed)
        twitchTimer -= dt
        if twitchTimer <= 0 { twitchTimer = .random(in: 1.4...5.5); twitch = 1 }
        twitch = max(0, twitch - dt * 6)
        saccadeTimer -= dt
        if saccadeTimer <= 0 {
            saccadeTimer = .random(in: 0.35...1.5)
            let reach: CGFloat = 0.35 + pose.pupil * 0.9
            saccade = CGPoint(x: .random(in: -reach...reach), y: .random(in: -reach * 0.6...reach * 0.6))
        }

        if let look = lookAt {
            let local = root.convert(look, from: scene)
            earAim += (max(-0.42, min(0.42, local.x / 160)) - earAim) * min(1, dt * 8)
        } else {
            earAim += (0 - earAim) * min(1, dt * 6)
        }

        apply(t: t)

        // Eyes: pupils follow the target; they widen in play and narrow in bright calm.
        let lid = max(pose.eyelid, blink)
        for e in eyes {
            var off = CGPoint.zero
            if let p = lookAt {
                let local = head.convert(p, from: scene)
                let v = CGVector(dx: local.x - e.centre.x, dy: local.y - e.centre.y)
                let d = max(1, hypot(v.dx, v.dy))
                off = CGPoint(x: v.dx / d * 2.2, y: v.dy / d * 2.0)
            } else {
                off = CGPoint(x: 1.2, y: 0)
            }
            let dart = CGPoint(x: saccade.x * (1 - lid), y: saccade.y * (1 - lid))
            e.pupil.position = CGPoint(x: e.centre.x + off.x + dart.x, y: e.centre.y + off.y + dart.y)
            e.pupil.xScale = 0.45 + pose.pupil * 1.5
            e.pupil.yScale = 0.85 + pose.pupil * 0.35
            e.shine.position = CGPoint(x: e.centre.x + off.x + dart.x + 1.4, y: e.centre.y + off.y + dart.y + 2)
            e.lid.yScale = lid
            e.shine.isHidden = lid > 0.6
        }

        // Springy pom and swinging scarf.
        if pom.parent != nil {
            let rest = CGPoint(x: -10, y: 16)
            let a = CGVector(dx: (rest.x - pomPos.x) * 120 - pomVel.dx * 9, dy: (rest.y - pomPos.y) * 120 - pomVel.dy * 9 - 30)
            pomVel.dx += a.dx * dt; pomVel.dy += a.dy * dt
            pomPos.x += pomVel.dx * dt; pomPos.y += pomVel.dy * dt
            pom.position = pomPos
        }
        scarfTail.zRotation = -0.15 - pose.bodyTilt * 0.6 + sin(t * 3) * 0.08 + pose.scarfSwing
    }

    /// Kick the pom (on landing or a sudden stop).
    func jolt(_ v: CGVector) { pomVel.dx += v.dx; pomVel.dy += v.dy }

    private func apply(t: CGFloat = 0) {
        let p = pose
        hips.position = CGPoint(x: -14 + p.weight, y: p.hipsY)
        hips.zRotation = p.hipsAngle
        chest.position = CGPoint(x: 12 + p.chestForward, y: p.chestY)
        chest.zRotation = p.chestAngle
        // Belly bridges the two halves of the spine.
        belly.position = CGPoint(x: (hips.position.x + chest.position.x) / 2 + 1, y: (p.hipsY + p.chestY) / 2 - 3)
        belly.zRotation = atan2(p.chestY - p.hipsY, chest.position.x - hips.position.x) * 0.8
        belly.xScale = max(0.6, (chest.position.x - hips.position.x) / 26)
        let breathe = 1 + sin(t * 2.2) * 0.018 * p.breath
        chestSprite.yScale = breathe
        belly.yScale = breathe

        let angles = [p.frontFar, p.backFar, p.backNear, p.frontNear]
        for (i, leg) in legs.enumerated() {
            leg.shoulder.zRotation = angles[i].upper - (leg.front ? p.chestAngle : p.hipsAngle)
            leg.knee.zRotation = angles[i].lower
            leg.paw.zRotation = angles[i].paw
            leg.paw.xScale = 1 + p.toe
            leg.shoulder.alpha = p.legsHidden > 0.5 ? 0 : 1
        }
        neck.zRotation = p.neck - p.chestAngle
        head.zRotation = p.head
        earNear.zRotation = p.ears + p.earNear + earAim - twitch * 0.5
        earFar.zRotation = p.ears * 0.8 + p.earFar - earAim * 0.35 + 0.08 + twitch * 0.15
        whiskers.zRotation = p.whisker + sin(t * (2.2 + p.pupil * 5)) * (0.03 + p.pupil * 0.06)
        for (i, seg) in tail.enumerated() {
            let fi = CGFloat(i)
            let wave = sin(t * p.tailSpeed - fi * 0.55) * p.tailWave * (0.4 + fi * 0.09)
            let tip = max(0, fi - 4) / 3 * (p.tailTip + sin(t * (p.tailSpeed + 3) - fi) * 0.12)
            seg.zRotation = (i == 0 ? p.tailBase - p.hipsAngle : p.tailCurl) + wave + tip
        }
        root.zRotation = p.roll
        // One soft highlight along the spine makes the two body halves read as one back.
        let a = hips.convert(CGPoint(x: -9, y: 8.5), to: root), b = chest.convert(CGPoint(x: -2, y: 10.5), to: root)
        let n = chest.convert(CGPoint(x: 8, y: 9.5), to: root)
        let path = CGMutablePath()
        path.move(to: a)
        path.addQuadCurve(to: b, control: CGPoint(x: (a.x + b.x) / 2, y: max(a.y, b.y) + 1.5))
        path.addLine(to: n)
        sheen.path = path
        sheen.isHidden = p.legsHidden > 0.5 && p.roll > 1
    }
}

enum CatOutfit: Int, CaseIterable {
    case plain = 0, santa
    var title: String { self == .santa ? "Santa Hat and Scarf" : "No Outfit" }
}

/// Joint angles (radians) and offsets for one moment of the cat.
struct CatPose {
    struct LegA { var upper: CGFloat; var lower: CGFloat; var paw: CGFloat }
    var hipsY: CGFloat, hipsAngle: CGFloat, chestY: CGFloat, chestAngle: CGFloat, chestForward: CGFloat
    var frontNear: LegA, frontFar: LegA, backNear: LegA, backFar: LegA
    var neck: CGFloat, head: CGFloat, ears: CGFloat
    var tailBase: CGFloat, tailCurl: CGFloat, tailWave: CGFloat, tailSpeed: CGFloat
    var eyelid: CGFloat, pupil: CGFloat, breath: CGFloat
    var bodyTilt: CGFloat, scarfSwing: CGFloat
    var legsHidden: CGFloat, roll: CGFloat, lift: CGFloat
    var earNear: CGFloat, earFar: CGFloat, whisker: CGFloat, tailTip: CGFloat, toe: CGFloat, weight: CGFloat

    static let stand = CatPose(
        hipsY: 26, hipsAngle: 0, chestY: 28, chestAngle: 0.02, chestForward: 0,
        frontNear: LegA(upper: 0, lower: 0, paw: 0), frontFar: LegA(upper: 0.04, lower: 0, paw: 0),
        backNear: LegA(upper: 0.12, lower: -0.25, paw: 0.1), backFar: LegA(upper: 0.08, lower: -0.22, paw: 0.1),
        neck: 0.55, head: -0.2, ears: 0, tailBase: 0.75, tailCurl: -0.12, tailWave: 0.22, tailSpeed: 2.2,
        eyelid: 0, pupil: 0.3, breath: 1, bodyTilt: 0, scarfSwing: 0, legsHidden: 0, roll: 0, lift: 0,
        earNear: 0, earFar: 0, whisker: 0, tailTip: 0.06, toe: 0, weight: 0)

    static var sit: CatPose {
        var p = stand
        p.hipsY = 13; p.hipsAngle = -0.55; p.chestY = 34; p.chestAngle = 0.75; p.chestForward = -6
        p.frontNear = LegA(upper: 0.05, lower: 0, paw: 0); p.frontFar = LegA(upper: 0.1, lower: 0, paw: 0)
        p.backNear = LegA(upper: 1.35, lower: -2.3, paw: 1.0); p.backFar = LegA(upper: 1.3, lower: -2.25, paw: 1.0)
        p.neck = 0.1; p.head = -0.05
        p.tailBase = 1.45; p.tailCurl = 0.16; p.tailWave = 0.06; p.tailSpeed = 1.4
        p.bodyTilt = 0.6
        return p
    }

    static var loaf: CatPose {
        var p = sit
        p.hipsY = 11; p.hipsAngle = -0.05; p.chestY = 12; p.chestAngle = 0.05; p.chestForward = 2
        p.neck = 0.25; p.head = -0.45; p.legsHidden = 1
        p.tailBase = 0.85; p.tailCurl = 0.22; p.tailWave = 0.03
        p.eyelid = 0.6; p.breath = 2; p.bodyTilt = 0
        return p
    }

    static var sleep: CatPose { var p = loaf; p.eyelid = 1; p.ears = 0.25; p.head = -0.65; p.neck = 0.05; return p }

    static var crouch: CatPose {
        var p = stand
        p.hipsY = 16; p.chestY = 14; p.chestAngle = -0.1; p.hipsAngle = 0.05
        p.frontNear = LegA(upper: -0.9, lower: 1.4, paw: -0.5); p.frontFar = p.frontNear
        p.backNear = LegA(upper: 0.9, lower: -1.6, paw: 0.7); p.backFar = p.backNear
        p.neck = 0.15; p.head = -0.05; p.ears = -0.15; p.pupil = 1; p.tailBase = 0.2; p.tailWave = 0.5; p.tailSpeed = 7
        return p
    }

    static var leap: CatPose {
        var p = stand
        p.hipsY = 26; p.chestY = 32; p.chestAngle = 0.25; p.hipsAngle = 0.1
        p.frontNear = LegA(upper: -1.1, lower: 0.2, paw: 0); p.frontFar = LegA(upper: -1.0, lower: 0.3, paw: 0)
        p.backNear = LegA(upper: 1.2, lower: -0.1, paw: 0.4); p.backFar = LegA(upper: 1.1, lower: -0.15, paw: 0.4)
        p.neck = 0.35; p.pupil = 1; p.tailBase = 0.3; p.tailWave = 0.05
        return p
    }

    /// Lying on its back, legs up (playing with something it's holding).
    static var onBack: CatPose {
        var p = loaf
        p.legsHidden = 0; p.roll = .pi * 0.9; p.lift = 46; p.eyelid = 0; p.pupil = 1
        p.frontNear = LegA(upper: 0.9, lower: -0.6, paw: 0); p.frontFar = LegA(upper: 1.0, lower: -0.5, paw: 0)
        p.backNear = LegA(upper: 0.4, lower: -0.9, paw: 0.4); p.backFar = LegA(upper: 0.5, lower: -0.8, paw: 0.4)
        p.head = 0.4; p.neck = 0.5; p.tailWave = 0.4; p.tailSpeed = 5; p.tailBase = 0.5; p.tailCurl = -0.1
        return p
    }

    mutating func blend(toward t: CatPose, amount k: CGFloat) {
        func m(_ a: inout CGFloat, _ b: CGFloat) { a += (b - a) * k }
        func l(_ a: inout LegA, _ b: LegA) { m(&a.upper, b.upper); m(&a.lower, b.lower); m(&a.paw, b.paw) }
        m(&hipsY, t.hipsY); m(&hipsAngle, t.hipsAngle); m(&chestY, t.chestY); m(&chestAngle, t.chestAngle); m(&chestForward, t.chestForward)
        l(&frontNear, t.frontNear); l(&frontFar, t.frontFar); l(&backNear, t.backNear); l(&backFar, t.backFar)
        m(&neck, t.neck); m(&head, t.head); m(&ears, t.ears)
        m(&tailBase, t.tailBase); m(&tailCurl, t.tailCurl); m(&tailWave, t.tailWave); m(&tailSpeed, t.tailSpeed)
        m(&eyelid, t.eyelid); m(&pupil, t.pupil); m(&breath, t.breath)
        m(&bodyTilt, t.bodyTilt); m(&scarfSwing, t.scarfSwing); m(&legsHidden, t.legsHidden); m(&roll, t.roll); m(&lift, t.lift)
        m(&earNear, t.earNear); m(&earFar, t.earFar); m(&whisker, t.whisker)
        m(&tailTip, t.tailTip); m(&toe, t.toe); m(&weight, t.weight)
    }

    /// Compression on landing: chest drops, toes spread, ears flick back, tail tip lashes.
    static var land: CatPose {
        var p = crouch
        p.hipsY = 12; p.chestY = 11; p.chestAngle = -0.18
        p.ears = -0.28; p.earFar = 0.12; p.toe = 0.45; p.tailTip = 0.55; p.whisker = 0.18
        p.weight = 1.2
        return p
    }

    /// Reaching up a vertical surface: forelegs high, hind legs driving, tail hanging as a counterweight.
    static var climb: CatPose {
        var p = stand
        p.hipsY = 20; p.hipsAngle = 0.35; p.chestY = 34; p.chestAngle = -0.45; p.chestForward = 4
        p.frontNear = LegA(upper: -1.5, lower: 0.4, paw: -0.2)
        p.frontFar = LegA(upper: -1.15, lower: 0.7, paw: -0.1)
        p.backNear = LegA(upper: 0.7, lower: -1.3, paw: 0.5)
        p.backFar = LegA(upper: 0.4, lower: -0.9, paw: 0.35)
        p.neck = 0.15; p.head = -0.35; p.ears = 0.2; p.pupil = 0.9
        p.tailBase = 0.15; p.tailCurl = 0.05; p.tailWave = 0.08; p.tailTip = -0.35
        return p
    }

    /// Procedural walk / run on top of a base pose. `phase` advances with distance travelled.
    static func gait(phase f: CGFloat, run: Bool) -> CatPose {
        var p = stand
        let a: CGFloat = run ? 0.95 : 0.5
        func swing(_ ph: CGFloat, front: Bool) -> LegA {
            let s = sin(ph)
            let lift = max(0, sin(ph + (front ? 1.1 : -0.9)))
            return front ? LegA(upper: s * a, lower: -lift * (run ? 1.3 : 0.75), paw: -lift * 0.4)
                         : LegA(upper: 0.1 + s * a, lower: -0.3 - lift * (run ? 1.2 : 0.7), paw: 0.1 + lift * 0.5)
        }
        if run {      // gallop: front pair together, back pair together, spine flexes
            p.frontNear = swing(f, front: true); p.frontFar = swing(f + 0.35, front: true)
            p.backNear = swing(f + .pi * 0.8, front: false); p.backFar = swing(f + .pi * 0.8 + 0.35, front: false)
            p.chestY = 27 + sin(f) * 3; p.hipsY = 26 + sin(f + .pi) * 3
            p.chestAngle = sin(f) * 0.12; p.hipsAngle = -sin(f) * 0.1; p.chestForward = sin(f + 0.5) * 3
            p.neck = 0.35; p.ears = -0.18; p.tailBase = 0.45; p.tailWave = 0.15; p.tailSpeed = 9; p.tailTip = 0.28
            p.pupil = 0.85; p.weight = sin(f) * 1.6; p.toe = max(0, sin(f)) * 0.12
        } else {      // walk: diagonal pairs, gentle bob, head steady
            p.frontNear = swing(f, front: true); p.backFar = swing(f + 0.2, front: false)
            p.frontFar = swing(f + .pi, front: true); p.backNear = swing(f + .pi + 0.2, front: false)
            let bob = abs(sin(f)) * 1.4
            p.chestY = 28 - bob; p.hipsY = 26 - bob * 0.8
            p.head = -0.2 + sin(f * 2) * 0.03; p.tailBase = 0.75; p.tailWave = 0.3; p.tailSpeed = 3
            p.tailTip = 0.1; p.weight = sin(f) * 0.9
        }
        return p
    }
}

/// Fur, eyes and outfit drawn once into textures (soft gradients so it reads as a real black cat).
enum CatTex {
    /// Solid fur so overlapping parts melt into one silhouette (shading comes from the back sheen).
    private static func fur(_ w: CGFloat, _ h: CGFloat) -> SKTexture {
        Tex.make(w + 2, h + 2) { ctx, r in
            let b = r.insetBy(dx: 1, dy: 1)
            ctx.addPath(CGPath(roundedRect: b, cornerWidth: min(b.width, b.height) / 2, cornerHeight: min(b.width, b.height) / 2, transform: nil))
            ctx.setFillColor(rgb(0.105, 0.105, 0.125).cgColor)
            ctx.fillPath()
        }
    }

    private static func capsule(_ w: CGFloat, _ h: CGFloat, top: NSColor, bottom: NSColor, rim: Bool = true) -> SKTexture {
        Tex.make(w + 4, h + 4) { ctx, r in
            let b = r.insetBy(dx: 2, dy: 2)
            let path = CGPath(roundedRect: b, cornerWidth: min(b.width, b.height) / 2, cornerHeight: min(b.width, b.height) / 2, transform: nil)
            ctx.addPath(path); ctx.clip()
            Tex.linear(ctx, [bottom, top], [0, 1], from: CGPoint(x: 0, y: b.minY), to: CGPoint(x: 0, y: b.maxY))
            if rim {      // faint cool rim light along the back
                ctx.setStrokeColor(NSColor(calibratedRed: 0.45, green: 0.5, blue: 0.62, alpha: 0.35).cgColor)
                ctx.setLineWidth(1.6)
                ctx.addArc(center: CGPoint(x: b.midX, y: b.midY - b.height * 0.1), radius: min(b.width, b.height) * 0.48,
                           startAngle: .pi * 0.15, endAngle: .pi * 0.85, clockwise: false)
                ctx.strokePath()
            }
        }
    }

    static let top = rgb(0.17, 0.17, 0.2), bottom = rgb(0.06, 0.06, 0.075)

    static let hips = fur(30, 26)
    static let chest = fur(30, 28)
    static let belly = fur(32, 20)
    static let thigh = fur(11, 16)
    static let foreleg = fur(7.5, 15)
    static let shin = fur(6, 14)
    static let paw = fur(9, 5.5)
    static let blob = fur(10, 9)

    static let head = Tex.make(34, 30) { ctx, r in
        // Rounded skull with cheeks and a short muzzle toward +x.
        let p = CGMutablePath()
        p.addEllipse(in: CGRect(x: 2, y: 4, width: 26, height: 23))
        p.addEllipse(in: CGRect(x: 14, y: 2, width: 18, height: 14))
        ctx.addPath(p); ctx.clip()
        ctx.setFillColor(rgb(0.105, 0.105, 0.125).cgColor); ctx.fill(r)
        ctx.setStrokeColor(NSColor(calibratedRed: 0.55, green: 0.6, blue: 0.75, alpha: 0.3).cgColor)
        ctx.setLineWidth(1.4)
        ctx.addArc(center: CGPoint(x: 15, y: 15), radius: 12.5, startAngle: .pi * 0.2, endAngle: .pi * 0.9, clockwise: false)
        ctx.strokePath()
    }

    static let ear = Tex.make(12, 14) { ctx, _ in
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 1, y: 1)); p.addQuadCurve(to: CGPoint(x: 6, y: 13.5), control: CGPoint(x: 2, y: 9))
        p.addQuadCurve(to: CGPoint(x: 11, y: 1), control: CGPoint(x: 10, y: 9)); p.closeSubpath()
        ctx.addPath(p); ctx.setFillColor(top.cgColor); ctx.fillPath()
        let q = CGMutablePath()
        q.move(to: CGPoint(x: 3.5, y: 2)); q.addQuadCurve(to: CGPoint(x: 6, y: 10.5), control: CGPoint(x: 4, y: 8))
        q.addQuadCurve(to: CGPoint(x: 8.5, y: 2), control: CGPoint(x: 8, y: 8)); q.closeSubpath()
        ctx.addPath(q); ctx.setFillColor(rgb(0.32, 0.2, 0.24).cgColor); ctx.fillPath()
    }

    static let eye = Tex.make(20, 20) { ctx, r in
        ctx.addEllipse(in: r.insetBy(dx: 1, dy: 1)); ctx.clip()
        Tex.radial(ctx, r, [rgb(1, 0.93, 0.45), rgb(0.95, 0.78, 0.15), rgb(0.62, 0.45, 0.05)], [0, 0.6, 1])
    }

    static let pupil = Tex.make(8, 18) { ctx, r in
        ctx.addEllipse(in: r.insetBy(dx: 0.5, dy: 0.5)); ctx.setFillColor(rgb(0.02, 0.02, 0.03).cgColor); ctx.fillPath()
    }

    static let nose = Tex.make(6, 5) { ctx, _ in
        let p = CGMutablePath(); p.move(to: CGPoint(x: 0.5, y: 4.5)); p.addLine(to: CGPoint(x: 5.5, y: 4.5)); p.addLine(to: CGPoint(x: 3, y: 0.5)); p.closeSubpath()
        ctx.addPath(p); ctx.setFillColor(rgb(0.3, 0.27, 0.3).cgColor); ctx.fillPath()
    }

    static let whiskers = Tex.make(26, 12) { ctx, _ in
        ctx.setStrokeColor(NSColor(calibratedWhite: 0.92, alpha: 0.75).cgColor); ctx.setLineWidth(0.7); ctx.setLineCap(.round)
        for (y0, y1) in [(7.0, 10.0), (6.0, 6.5), (5.0, 3.0)] {
            ctx.move(to: CGPoint(x: 8, y: y0)); ctx.addQuadCurve(to: CGPoint(x: 25, y: y1), control: CGPoint(x: 17, y: y0 + 1))
        }
        ctx.strokePath()
    }

    static let hat = Tex.make(26, 26) { ctx, _ in
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 1, y: 3)); p.addQuadCurve(to: CGPoint(x: 3, y: 22), control: CGPoint(x: 6, y: 18))
        p.addQuadCurve(to: CGPoint(x: 25, y: 3), control: CGPoint(x: 18, y: 14)); p.closeSubpath()
        ctx.addPath(p); ctx.clip()
        Tex.linear(ctx, [rgb(0.62, 0.05, 0.08), rgb(0.9, 0.15, 0.17)], [0, 1], from: .zero, to: CGPoint(x: 26, y: 26))
        ctx.resetClip()
        ctx.setFillColor(rgb(0.97, 0.97, 0.98).cgColor)
        ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: 26, height: 6), cornerWidth: 3, cornerHeight: 3, transform: nil)); ctx.fillPath()
    }

    static let pom = Tex.make(9, 9) { ctx, r in Tex.radial(ctx, r, [.white, rgb(0.88, 0.9, 0.95)], [0.4, 1]) }

    static let scarfBand = Tex.make(16, 8) { ctx, r in
        ctx.addPath(CGPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 4, cornerHeight: 4, transform: nil)); ctx.clip()
        Tex.linear(ctx, [rgb(0.62, 0.06, 0.1), rgb(0.88, 0.16, 0.2)], [0, 1], from: .zero, to: CGPoint(x: 0, y: 8))
    }

    static let scarfTail = Tex.make(7, 15) { ctx, r in
        ctx.addPath(CGPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)); ctx.clip()
        Tex.linear(ctx, [rgb(0.6, 0.05, 0.09), rgb(0.85, 0.14, 0.18)], [0, 1], from: .zero, to: CGPoint(x: 0, y: 15))
        ctx.setFillColor(rgb(0.97, 0.97, 0.98).cgColor); ctx.fill(CGRect(x: 0, y: 0, width: 7, height: 2.5))
    }

    static let bell = Tex.make(6, 6) { ctx, r in Tex.radial(ctx, r, [rgb(1, 0.92, 0.5), rgb(0.85, 0.62, 0.15)], [0.2, 1]) }
}
