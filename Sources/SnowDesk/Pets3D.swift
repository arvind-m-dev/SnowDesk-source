import SceneKit
import SpriteKit

// More live 3D animals for SnowDesk, plus your own 3D models.
//
// Species added to PetRegistry (via `Pet3D.factories`):
//   "penguin" — Waddles, a procedural 3D penguin (waddles, flaps, slides on its belly)
//   "bunny"   — Snowball, a procedural 3D bunny (hops, twitches its nose, flops its ears)
//   "model"   — any 3D file you make: put it in
//                 ~/Library/Application Support/SnowDesk/Pets/<pet-id>/model.usdz   (or .scn / .dae / .obj)
//               with an optional pet.json next to it:
//                 { "displayName": "Rex", "height": 1.0, "speed": 1.0, "facing": "+z",
//                   "clips": { "idle": "Idle", "walk": "Walk", "run": "Run", "sit": "Sit", "sleep": "Sleep", "jump": "Jump" } }
//               Clips are matched by name (case-insensitive, partial) if "clips" is missing.
//               A model without animations still gets a natural procedural bob, sway and hop.

/// Something that can be posed in 3D. Facing +Z (toward the camera) at yaw 0, feet at y = 0, about 1 unit tall.
protocol Body3D: AnyObject {
    var scene: SCNScene { get }
    var root: SCNNode { get }
    /// Called every frame. `phase` advances with distance walked; `look` is -1…1 (pointer to the left/right).
    func animate(_ a: Pet3D.Activity, phase: Float, t: Float, look: Float)
}

final class Pet3D: DesktopPet {
    enum Activity { case idle, walk, hop, sit, sleep, air }

    static let factories: [String: PetRegistry.Factory] = [
        "penguin": { Pet3D($0, profile: $1, body: PenguinBody()) },
        "bunny": { Pet3D($0, profile: $1, body: BunnyBody()) },
        "model": { s, p in Pet3D(s, profile: p, body: ModelBody(id: p.id) ?? PenguinBody()) },
    ]

    /// Built-in 3D animals plus every model folder found on disk.
    static func extraProfiles(excluding ids: [String]) -> [PetProfile] {
        var out = [PetProfile(id: "waddles", displayName: "Waddles", species: "penguin", personality: ["energy": 0.45]),
                   PetProfile(id: "snowball", displayName: "Snowball", species: "bunny", personality: ["energy": 0.6])]
        for (id, _, name) in ModelBody.discover() { out.append(PetProfile(id: id, displayName: name, species: "model", personality: nil)) }
        return out.filter { !ids.contains($0.id) }
    }

    let profile: PetProfile
    private let body: Body3D
    private let viewport: SK3DNode
    private let shadow: SKSpriteNode
    private let camera = SCNNode()
    private var unit: CGFloat = 60
    private var pos = CGPoint.zero
    private var dir: CGFloat = 1
    private var yaw: Float = 0
    private var activity = Activity.idle
    private var timer: CGFloat = 0, nextChange: CGFloat = 4
    private var phase: Float = 0
    private var walkTo: CGFloat?
    private var ledge: Ledge?
    private var vel = CGVector.zero
    private var dragging = false
    private var finished = false
    private static let span: CGFloat = 2.4        // world units the camera sees vertically

    init(_ scene: SnowScene, profile: PetProfile, body: Body3D) {
        self.profile = profile
        self.body = body
        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.orthographicScale = Double(Pet3D.span / 2)
        camera.simdPosition = SIMD3(0, Float(Pet3D.span / 2) - 0.15, 8)
        body.scene.rootNode.addChildNode(camera)
        body.scene.background.contents = NSColor.clear
        viewport = SK3DNode(viewportSize: .zero)
        viewport.scnScene = body.scene
        viewport.pointOfView = camera
        viewport.autoenablesDefaultLighting = false
        viewport.isPlaying = false
        viewport.zPosition = 69.5
        shadow = SKSpriteNode(texture: Tex.glow, size: .zero)
        shadow.color = .black
        shadow.colorBlendFactor = 1
        shadow.alpha = 0.3
        shadow.zPosition = 69
        scene.addChild(shadow)
        scene.addChild(viewport)
        resize()
        call(scene)
    }

    // MARK: DesktopPet

    func resize() {
        unit = 62 * profile.size
        let side = unit * Pet3D.span
        viewport.viewportSize = CGSize(width: side, height: side)
        shadow.size = CGSize(width: unit * 1.1, height: unit * 0.2)
    }

    func call(_ scene: SnowScene) {
        ledge = nil
        dir = Bool.random() ? 1 : -1
        pos = CGPoint(x: dir > 0 ? -unit : scene.size.width + unit, y: 0)
        pos.y = floorY(pos.x, scene)
        walkTo = dir > 0 ? .random(in: 160...(scene.size.width * 0.4)) : scene.size.width - .random(in: 160...(scene.size.width * 0.4))
        set(.walk)
    }

    func nap() { if activity != .air { set(.sleep) } }

    func hit(_ p: CGPoint) -> Bool { abs(p.x - pos.x) < unit * 0.55 && p.y >= pos.y && p.y < pos.y + unit * 1.15 }

    func drag(to point: CGPoint, in scene: SnowScene) {
        dragging = true
        ledge = nil
        pos = CGPoint(x: min(max(point.x, 20), scene.size.width - 20), y: max(0, point.y - unit * 0.5))
        set(.air)
    }

    func release(in scene: SnowScene) { dragging = false; vel = .zero; set(.air) }

    func detach() {
        finished = true
        viewport.removeFromParent()
        viewport.scnScene = nil
        shadow.removeFromParent()
    }

    // MARK: Frame

    func update(dt: CGFloat, t: TimeInterval, in scene: SnowScene) -> Bool {
        if finished { return false }
        timer += dt
        let cur = scene.cursor
        let near = scene.cursorInside && hypot(cur.x - pos.x, cur.y - (pos.y + unit * 0.6)) < unit * 5
        let look = near ? Float(max(-1, min(1, (cur.x - pos.x) / (unit * 3)))) : 0

        if !dragging {
            switch activity {
            case .walk, .hop:
                guard let target = walkTo else { set(.idle); break }
                let speed = (activity == .hop ? 95 : 42) * profile.energyFactor * unit / 62
                let dx = target - pos.x
                dir = dx >= 0 ? 1 : -1
                let step = min(abs(dx), speed * dt)
                if let l = ledge, var p = scene.point(of: l) {
                    var l2 = l
                    l2.localX = min(max(l.localX + dir * step, l.minLocalX), l.maxLocalX)
                    ledge = l2
                    p = scene.point(of: l2) ?? p
                    pos = p
                } else {
                    pos.x += dir * step
                    pos.y += (floorY(pos.x, scene) - pos.y) * min(1, dt * 12)
                }
                phase += Float(step / unit) * (activity == .hop ? 2.4 : 5.5)
                if abs(dx) < 2 || (ledge != nil && step < 0.01) { walkTo = nil; set(.idle) }
            case .air:
                vel.dy -= 1500 * dt * unit / 62
                pos.x += vel.dx * dt
                pos.y += vel.dy * dt
                if let l = ledge, let p = scene.point(of: l), vel.dy < 0, pos.y <= p.y {
                    pos = p; set(.idle)
                } else if ledge == nil, pos.y <= floorY(pos.x, scene) {
                    pos.y = floorY(pos.x, scene); set(.idle)
                } else if ledge != nil, scene.point(of: ledge!) == nil {
                    ledge = nil
                }
            case .idle, .sit, .sleep:
                if let l = ledge {
                    if let p = scene.point(of: l) { pos = p } else { ledge = nil; vel = .zero; set(.air) }
                } else {
                    pos.y += (floorY(pos.x, scene) - pos.y) * min(1, dt * 12)
                }
                if activity == .sleep && near && scene.cursorSpeed > 500 { set(.idle) }
                if timer > nextChange { decide(scene, near: near) }
            }
        }

        // Turn toward where it's going, or toward the pointer when standing.
        let walking = activity == .walk || activity == .hop || activity == .air
        let targetYaw: Float = walking ? Float(dir) * 1.25 : (activity == .sleep ? 0.5 : look * 0.7)
        yaw += (targetYaw - yaw) * Float(min(1, dt * 6))
        body.root.eulerAngles.y = CGFloat(yaw)
        body.animate(activity, phase: phase, t: Float(t), look: look)

        let side = unit * Pet3D.span
        viewport.position = CGPoint(x: pos.x, y: pos.y + side / 2 - unit * 0.15)
        shadow.position = CGPoint(x: pos.x, y: (activity == .air ? floorY(pos.x, scene) : pos.y) + 1)
        return true
    }

    private func decide(_ scene: SnowScene, near: Bool) {
        let r = CGFloat.random(in: 0...1)
        if ledge == nil, r < 0.18, let l = scene.randomLedge(hang: false), l.windowID != nil, let p = scene.point(of: l),
           p.y - pos.y > 30, p.y - pos.y < unit * 4.5, abs(p.x - pos.x) < unit * 9 {
            jump(to: p, ledge: l)
        } else if ledge != nil && r < 0.3 {
            let x = min(max(pos.x + dir * unit * 1.5, 30), scene.size.width - 30)
            ledge = nil
            jump(to: CGPoint(x: x, y: floorY(x, scene)), ledge: nil)
        } else if r < 0.6 {
            if let l = ledge { walkTo = pos.x + CGFloat.random(in: (l.minLocalX - l.localX)...(l.maxLocalX - l.localX)) * 0.8 }
            else { walkTo = .random(in: 80...(scene.size.width - 80)) }
            set(body is BunnyBody || r < 0.25 ? .hop : .walk)
        } else if r < 0.8 {
            set(.sit)
        } else {
            set(near ? .sit : .sleep)
        }
    }

    private func jump(to p: CGPoint, ledge l: Ledge?) {
        let g = 1500 * unit / 62
        let h = max(unit * 0.6, p.y - pos.y + unit * 0.5)
        let vy = sqrt(2 * g * h)
        let tUp = vy / g, tDown = sqrt(max(0.01, 2 * (h - (p.y - pos.y)) / g))
        vel = CGVector(dx: (p.x - pos.x) / (tUp + tDown), dy: vy)
        dir = vel.dx >= 0 ? 1 : -1
        ledge = l
        set(.air)
    }

    private func set(_ a: Activity) {
        activity = a
        timer = 0
        nextChange = .random(in: 3...9) / profile.energyFactor * (a == .sleep ? 4 : 1)
    }

    private func floorY(_ x: CGFloat, _ scene: SnowScene) -> CGFloat {
        if let g = DockInfo.iconRow() {
            let d = g.offsetBy(dx: -scene.screenFrame.minX, dy: -scene.screenFrame.minY)
            if x > d.minX + 8, x < d.maxX - 8 { return d.maxY - 3 }
        }
        let c = scene.ground.column(forLocalX: min(max(x, 0), scene.size.width - 1)) ?? 0
        return scene.ground.height(at: c)
    }
}

// MARK: - Shared 3D helpers

private func pbr(_ hex: Int, rough: CGFloat = 0.6, metal: CGFloat = 0, emit: Bool = false, coat: CGFloat = 0) -> SCNMaterial {
    let m = SCNMaterial()
    m.lightingModel = .physicallyBased
    let c = NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    m.diffuse.contents = c
    m.roughness.contents = rough
    m.metalness.contents = metal
    if coat > 0 { m.clearCoat.contents = coat; m.clearCoatRoughness.contents = 0.18 }
    if emit { m.emission.contents = c }
    return m
}

private func ball(_ r: CGFloat, _ m: SCNMaterial, at p: SCNVector3, scale s: SCNVector3 = SCNVector3(1, 1, 1)) -> SCNNode {
    let g = SCNSphere(radius: r)
    g.segmentCount = 48
    g.firstMaterial = m
    let n = SCNNode(geometry: g)
    n.position = p
    n.scale = s
    return n
}

/// A coat of short strands over an ellipsoid (same technique as the 3D cat's fur, so they look like one family).
private func furCoat(_ radii: V3, count: Int, length: Float, _ m: SCNMaterial, flow: V3, at p: SCNVector3) -> SCNNode {
    let n = SCNNode(geometry: FelineMesh.fur(radii, count: count, length: length, color: m, flow: flow))
    n.position = p
    return n
}

/// A glossy eye: dark iris, a ring, two catch-lights and an eyelid for blinking.
private func eye(_ r: CGFloat, iris: Int, at p: SCNVector3, lidColor: SCNMaterial, into parent: SCNNode) -> SCNNode {
    parent.addChildNode(ball(r, pbr(0x0a0a0e, rough: 0.05, coat: 1), at: p))
    parent.addChildNode(ball(r * 0.82, pbr(iris, rough: 0.2, coat: 1), at: SCNVector3(p.x, p.y, p.z + r * 0.22)))
    parent.addChildNode(ball(r * 0.5, pbr(0x050507, rough: 0.05, coat: 1), at: SCNVector3(p.x, p.y, p.z + r * 0.45)))
    parent.addChildNode(ball(r * 0.28, pbr(0xffffff, emit: true), at: SCNVector3(p.x + r * 0.32, p.y + r * 0.38, p.z + r * 0.78)))
    parent.addChildNode(ball(r * 0.13, pbr(0xffffff, emit: true), at: SCNVector3(p.x - r * 0.3, p.y - r * 0.3, p.z + r * 0.85)))
    let lid = ball(r * 1.12, lidColor, at: p, scale: SCNVector3(1, 0.01, 1))
    lid.pivot = SCNMatrix4MakeTranslation(0, -r, 0)
    lid.position = SCNVector3(p.x, p.y + r * 1.0, p.z + r * 0.05)
    parent.addChildNode(lid)
    return lid
}

private func lightRig(_ scene: SCNScene) {
    scene.lightingEnvironment.contents = NSColor(white: 0.55, alpha: 1)
    scene.lightingEnvironment.intensity = 0.7
    func add(_ type: SCNLight.LightType, _ intensity: CGFloat, _ color: NSColor, _ angles: SCNVector3) {
        let n = SCNNode(); n.light = SCNLight(); n.light?.type = type; n.light?.intensity = intensity; n.light?.color = color
        n.eulerAngles = angles
        scene.rootNode.addChildNode(n)
    }
    add(.directional, 1050, NSColor(calibratedRed: 1, green: 0.96, blue: 0.9, alpha: 1), SCNVector3(-0.75, 0.55, 0))      // warm key
    add(.directional, 320, NSColor(calibratedRed: 0.85, green: 0.9, blue: 1, alpha: 1), SCNVector3(-0.2, -0.9, 0))       // soft fill
    add(.directional, 700, NSColor(calibratedRed: 0.7, green: 0.82, blue: 1, alpha: 1), SCNVector3(-0.25, .pi * 0.92, 0)) // cool rim
    add(.ambient, 160, .white, SCNVector3(0, 0, 0))
}

// MARK: - Penguin

/// Waddles: a round little penguin with glossy feathers, a golden neck patch, three-toed feet and a knitted scarf.
final class PenguinBody: Body3D {
    let scene = SCNScene()
    let root = SCNNode()
    private let torso = SCNNode(), head = SCNNode()
    private let flippers: [SCNNode] = [SCNNode(), SCNNode()]
    private let feet: [SCNNode] = [SCNNode(), SCNNode()]
    private var lids: [SCNNode] = []
    private let scarfEnd = SCNNode()

    init() {
        lightRig(scene)
        scene.rootNode.addChildNode(root)
        let black = pbr(0x1a2130, rough: 0.5, coat: 0.18), white = pbr(0xf7f6f1, rough: 0.6)
        let gold = pbr(0xf2a93b, rough: 0.4, coat: 0.3), orange = pbr(0xe8823a, rough: 0.45)
        let red = pbr(0xc61f31, rough: 0.85), cream = pbr(0xf4e9d8, rough: 0.85)
        root.addChildNode(torso)
        // Egg-shaped body: wider at the bottom
        torso.addChildNode(ball(0.36, black, at: SCNVector3(0, 0.36, -0.02), scale: SCNVector3(1.02, 1.05, 0.95)))
        torso.addChildNode(ball(0.3, black, at: SCNVector3(0, 0.66, -0.02), scale: SCNVector3(0.86, 0.95, 0.86)))
        torso.addChildNode(ball(0.31, white, at: SCNVector3(0, 0.38, 0.07), scale: SCNVector3(0.9, 1.08, 0.86)))
        torso.addChildNode(ball(0.11, black, at: SCNVector3(0, 0.12, -0.33), scale: SCNVector3(0.8, 0.5, 1.1)))        // tail
        head.position = SCNVector3(0, 0.9, 0.03)
        torso.addChildNode(head)
        head.addChildNode(ball(0.215, black, at: SCNVector3(0, 0, 0), scale: SCNVector3(1, 0.96, 1)))
        head.addChildNode(ball(0.16, white, at: SCNVector3(0, -0.04, 0.085), scale: SCNVector3(1.1, 0.95, 0.85)))        // chin and face
        for sx in [-1.0, 1.0] as [CGFloat] {
            head.addChildNode(ball(0.06, gold, at: SCNVector3(sx * 0.17, -0.1, 0.04), scale: SCNVector3(0.55, 1.2, 0.7)))   // golden patches
            head.addChildNode(ball(0.03, pbr(0xf3a0a8, rough: 0.9), at: SCNVector3(sx * 0.1, -0.07, 0.18), scale: SCNVector3(1.2, 0.7, 0.5)))  // blush
            lids.append(eye(0.04, iris: 0x2b1e16, at: SCNVector3(sx * 0.075, 0.03, 0.18), lidColor: black, into: head))
        }
        let beak = SCNNode(geometry: SCNCone(topRadius: 0.004, bottomRadius: 0.045, height: 0.13))
        beak.geometry?.firstMaterial = pbr(0x1c1c22, rough: 0.3, coat: 0.5)
        beak.eulerAngles.x = .pi / 2 + 0.1
        beak.position = SCNVector3(0, -0.035, 0.24)
        head.addChildNode(beak)
        head.addChildNode(ball(0.022, orange, at: SCNVector3(0, -0.045, 0.2), scale: SCNVector3(1.4, 0.5, 1.2)))      // beak stripe
        // A little tuft on top
        head.addChildNode(furCoat(V3(0.05, 0.03, 0.05), count: 60, length: 0.05, black, flow: V3(0, 1, -0.4), at: SCNVector3(0, 0.2, -0.02)))
        // Knitted scarf with a hanging end
        let scarf = SCNNode(geometry: SCNTorus(ringRadius: 0.205, pipeRadius: 0.048))
        scarf.geometry?.firstMaterial = red
        scarf.position = SCNVector3(0, 0.76, 0.0)
        scarf.scale = SCNVector3(1, 0.85, 0.95)
        torso.addChildNode(scarf)
        scarfEnd.position = SCNVector3(0.12, 0.74, 0.2)
        for (i, m) in [red, cream, red, cream, red].enumerated() {
            let seg = SCNNode(geometry: SCNBox(width: 0.07, height: 0.04, length: 0.025, chamferRadius: 0.012))
            seg.geometry?.firstMaterial = m
            seg.position = SCNVector3(0, -0.02 - CGFloat(i) * 0.038, 0)
            scarfEnd.addChildNode(seg)
        }
        torso.addChildNode(scarfEnd)
        for (i, sx) in ([-1.0, 1.0] as [CGFloat]).enumerated() {
            let f = flippers[i]
            f.position = SCNVector3(sx * 0.31, 0.62, 0)
            f.addChildNode(ball(0.09, black, at: SCNVector3(sx * 0.03, -0.17, 0), scale: SCNVector3(0.42, 1.9, 0.78)))
            f.addChildNode(ball(0.075, white, at: SCNVector3(sx * 0.01, -0.17, 0.01), scale: SCNVector3(0.3, 1.8, 0.7)))
            torso.addChildNode(f)
            let foot = feet[i]
            foot.position = SCNVector3(sx * 0.13, 0.025, 0.08)
            for (k, a) in ([-0.45, 0, 0.45] as [CGFloat]).enumerated() {           // three toes
                let toe = ball(0.035, orange, at: SCNVector3(sin(a) * 0.05, 0, cos(a) * 0.05 + 0.02), scale: SCNVector3(0.8, 0.45, 1.7))
                toe.eulerAngles.y = a
                toe.name = "toe\(k)"
                foot.addChildNode(toe)
            }
            foot.addChildNode(ball(0.05, orange, at: SCNVector3(0, 0, -0.01), scale: SCNVector3(1.1, 0.45, 0.9)))
            root.addChildNode(foot)
        }
    }

    func animate(_ a: Pet3D.Activity, phase: Float, t: Float, look: Float) {
        torso.scale = SCNVector3(1, CGFloat(1 + sin(t * 2) * 0.012), 1)
        let blink: Float = fmod(t, 3.7) < 0.12 || a == .sleep ? 1 : 0
        lids.forEach { $0.scale = SCNVector3(1, CGFloat(max(0.01, blink)), 1) }
        scarfEnd.eulerAngles.z = CGFloat(sin(t * 2.6) * 0.08 + (a == .walk || a == .hop ? sin(phase) * 0.18 : 0))
        switch a {
        case .walk, .hop:
            torso.eulerAngles.z = CGFloat(sin(phase) * 0.2)              // the waddle
            torso.position.y = CGFloat(abs(sin(phase)) * 0.025)
            feet[0].position.y = CGFloat(0.025 + max(0, sin(phase)) * 0.06)
            feet[1].position.y = CGFloat(0.025 + max(0, -sin(phase)) * 0.06)
            flippers[0].eulerAngles.z = CGFloat(-0.35 - sin(phase) * 0.15)
            flippers[1].eulerAngles.z = CGFloat(0.35 - sin(phase) * 0.15)
            head.eulerAngles = SCNVector3(0.05, 0, CGFloat(-sin(phase) * 0.08))
        case .air:
            flippers[0].eulerAngles.z = CGFloat(-1.2 + sin(t * 30) * 0.4)   // flapping, a bit hopelessly
            flippers[1].eulerAngles.z = CGFloat(1.2 - sin(t * 30) * 0.4)
            torso.eulerAngles.z = 0
            head.eulerAngles = SCNVector3(-0.15, 0, 0)
        case .sleep:
            head.eulerAngles = SCNVector3(0.5, 0, 0.2)
            torso.eulerAngles.z = 0
            flippers.forEach { $0.eulerAngles.z = 0 }
        case .idle, .sit:
            torso.eulerAngles.z = CGFloat(sin(t * 0.8) * 0.03)
            head.eulerAngles = SCNVector3(CGFloat(-0.1 + sin(t * 0.6) * 0.05), CGFloat(look * 0.6), CGFloat(sin(t * 0.4) * 0.12))
            flippers[0].eulerAngles.z = CGFloat(-0.15 + sin(t * 1.3) * 0.05)
            flippers[1].eulerAngles.z = CGFloat(0.15 - sin(t * 1.3) * 0.05)
            feet[0].position.y = 0.025; feet[1].position.y = 0.025
        }
    }
}

// MARK: - Bunny

/// Snowball: a fluffy white bunny with soft fur, big glossy eyes, pink ears, whiskers and a cotton tail.
final class BunnyBody: Body3D {
    let scene = SCNScene()
    let root = SCNNode()
    private let torso = SCNNode(), head = SCNNode(), nose = SCNNode()
    private let ears: [SCNNode] = [SCNNode(), SCNNode()]
    private let hind = SCNNode()
    private var lids: [SCNNode] = []

    init() {
        lightRig(scene)
        scene.rootNode.addChildNode(root)
        let skin = pbr(0xefebe4, rough: 0.9), fur = pbr(0xf7f4ee, rough: 0.95), cream = pbr(0xf3e6d3, rough: 0.95)
        let inner = pbr(0xf0aebb, rough: 0.6), pinkNose = pbr(0xe98a9b, rough: 0.35, coat: 0.4)
        root.addChildNode(torso)
        // Body with a soft fur coat
        torso.addChildNode(ball(0.29, skin, at: SCNVector3(0, 0.3, -0.06), scale: SCNVector3(1, 0.95, 1.15)))
        torso.addChildNode(furCoat(V3(0.29, 0.275, 0.33), count: 3200, length: 0.045, fur, flow: V3(0, -0.35, -1), at: SCNVector3(0, 0.3, -0.06)))
        torso.addChildNode(furCoat(V3(0.16, 0.18, 0.12), count: 700, length: 0.04, cream, flow: V3(0, -1, 0.2), at: SCNVector3(0, 0.26, 0.17)))   // chest ruff
        hind.position = SCNVector3(0, 0.13, -0.12)
        for sx in [-1.0, 1.0] as [CGFloat] {
            hind.addChildNode(ball(0.15, skin, at: SCNVector3(sx * 0.2, 0, 0), scale: SCNVector3(0.75, 0.9, 1.2)))
            hind.addChildNode(furCoat(V3(0.12, 0.14, 0.18), count: 600, length: 0.035, fur, flow: V3(0, -0.6, -0.8), at: SCNVector3(sx * 0.2, 0, 0)))
            hind.addChildNode(ball(0.06, skin, at: SCNVector3(sx * 0.2, -0.11, 0.14), scale: SCNVector3(0.9, 0.45, 2.0)))   // long hind feet
        }
        torso.addChildNode(hind)
        let tail = SCNNode()
        tail.position = SCNVector3(0, 0.3, -0.39)
        tail.addChildNode(ball(0.07, skin, at: SCNVector3(0, 0, 0)))
        tail.addChildNode(furCoat(V3(0.07, 0.07, 0.07), count: 500, length: 0.06, pbr(0xffffff, rough: 1), flow: V3(0, 0.2, -1), at: SCNVector3(0, 0, 0)))
        torso.addChildNode(tail)
        for sx in [-1.0, 1.0] as [CGFloat] {
            torso.addChildNode(ball(0.055, skin, at: SCNVector3(sx * 0.11, 0.05, 0.2), scale: SCNVector3(0.9, 0.75, 1.4)))   // front paws
        }
        // Head
        head.position = SCNVector3(0, 0.6, 0.15)
        torso.addChildNode(head)
        head.addChildNode(ball(0.19, skin, at: SCNVector3(0, 0, 0), scale: SCNVector3(1, 0.95, 1.05)))
        head.addChildNode(furCoat(V3(0.19, 0.18, 0.2), count: 1600, length: 0.028, fur, flow: V3(0, -0.2, -1), at: SCNVector3(0, 0, 0)))
        for sx in [-1.0, 1.0] as [CGFloat] {
            head.addChildNode(ball(0.085, skin, at: SCNVector3(sx * 0.075, -0.075, 0.12)))                                 // cheeks
            head.addChildNode(furCoat(V3(0.08, 0.075, 0.08), count: 260, length: 0.022, fur, flow: V3(Float(sx), -0.4, 0), at: SCNVector3(sx * 0.075, -0.075, 0.12)))
            lids.append(eye(0.048, iris: 0x3a2418, at: SCNVector3(sx * 0.1, 0.04, 0.145), lidColor: skin, into: head))
            for k in 0..<3 {                                                                                              // whiskers
                let w = SCNNode(geometry: SCNCylinder(radius: 0.0025, height: 0.17))
                w.geometry?.firstMaterial = pbr(0xffffff, rough: 0.4)
                w.position = SCNVector3(sx * 0.13, -0.06 + CGFloat(k) * 0.016, 0.17)
                w.eulerAngles = SCNVector3(0, 0, sx * (CGFloat.pi / 2 - 0.12 + CGFloat(k) * 0.12))
                head.addChildNode(w)
            }
        }
        nose.position = SCNVector3(0, -0.035, 0.195)
        nose.addChildNode(ball(0.026, pinkNose, at: SCNVector3(0, 0, 0), scale: SCNVector3(1.2, 0.85, 0.8)))
        head.addChildNode(nose)
        for (i, sx) in ([-1.0, 1.0] as [CGFloat]).enumerated() {
            let e = ears[i]
            e.position = SCNVector3(sx * 0.075, 0.13, -0.03)
            e.addChildNode(ball(0.07, skin, at: SCNVector3(0, 0.2, 0), scale: SCNVector3(0.7, 3.0, 0.35)))
            e.addChildNode(furCoat(V3(0.05, 0.21, 0.025), count: 380, length: 0.014, fur, flow: V3(0, 1, 0), at: SCNVector3(0, 0.2, -0.004)))
            e.addChildNode(ball(0.052, inner, at: SCNVector3(0, 0.2, 0.014), scale: SCNVector3(0.55, 2.6, 0.3)))
            e.eulerAngles.z = CGFloat(-sx * 0.12)
            head.addChildNode(e)
        }
    }

    func animate(_ a: Pet3D.Activity, phase: Float, t: Float, look: Float) {
        let blink: Float = fmod(t, 4.3) < 0.12 || a == .sleep ? 1 : 0
        lids.forEach { $0.scale = SCNVector3(1, CGFloat(max(0.01, blink)), 1) }
        nose.scale = SCNVector3(1, CGFloat(1 + max(0, sin(t * 18)) * 0.18), 1)       // twitch
        switch a {
        case .hop, .walk, .air:
            let up = a == .air ? 0.5 : max(0, sin(phase))
            torso.position.y = CGFloat(up * 0.22)
            torso.scale = SCNVector3(1, CGFloat(0.92 + up * 0.16), CGFloat(1.08 - up * 0.1))   // squash and stretch
            hind.eulerAngles.x = CGFloat(-up * 0.6)
            ears.forEach { $0.eulerAngles.x = CGFloat(-0.35 * up) }
            head.eulerAngles = SCNVector3(0, 0, 0)
        case .sleep:
            torso.position.y = -0.04
            torso.scale = SCNVector3(1.05, CGFloat(0.85 + sin(t * 1.5) * 0.015), 1)
            ears.forEach { $0.eulerAngles.x = -1.25 }                                  // ears laid back
            head.eulerAngles = SCNVector3(0.3, 0, 0)
        case .idle, .sit:
            torso.position.y = 0
            torso.scale = SCNVector3(1, CGFloat(1 + sin(t * 2.4) * 0.012), 1)
            ears[0].eulerAngles = SCNVector3(CGFloat(sin(t * 0.7) * 0.15), 0, CGFloat(0.12 + sin(t * 1.1) * 0.08))
            ears[1].eulerAngles = SCNVector3(CGFloat(sin(t * 0.9 + 1) * 0.15), 0, CGFloat(-0.12 - sin(t * 1.3) * 0.08))
            head.eulerAngles = SCNVector3(0, CGFloat(look * 0.6), CGFloat(sin(t * 0.5) * 0.08))
            hind.eulerAngles.x = 0
        }
    }
}

// MARK: - Your own 3D model

final class ModelBody: Body3D {
    let scene: SCNScene
    let root = SCNNode()
    private let holder = SCNNode()
    private var players: [String: SCNAnimationPlayer] = [:]
    private var clipFor: [String: String] = [:]
    private var playing: String?

    private struct Config: Decodable {
        var displayName: String?
        var height: Double?
        var facing: String?
        var clips: [String: String]?
    }

    static var folders: [URL] {
        var out: [URL] = []
        let fm = FileManager.default
        if let app = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("SnowDesk/Pets") { out.append(app) }
        if let res = Bundle.main.resourceURL?.appendingPathComponent("Assets/Pets") { out.append(res) }
        return out
    }

    /// (id, model file, display name) for every pet folder that holds a 3D model.
    static func discover() -> [(String, URL, String)] {
        var found: [(String, URL, String)] = []
        let fm = FileManager.default
        for base in folders {
            guard let ids = try? fm.contentsOfDirectory(atPath: base.path) else { continue }
            for id in ids.sorted() where !found.contains(where: { $0.0 == id }) {
                let dir = base.appendingPathComponent(id)
                guard let file = ["usdz", "scn", "dae", "obj"].lazy.map({ dir.appendingPathComponent("model.\($0)") })
                        .first(where: { fm.fileExists(atPath: $0.path) }) else { continue }
                let cfg = (try? Data(contentsOf: dir.appendingPathComponent("pet.json"))).flatMap { try? JSONDecoder().decode(Config.self, from: $0) }
                found.append((id, file, cfg?.displayName ?? id.capitalized))
            }
        }
        return found
    }

    init?(id: String) {
        guard let (_, file, _) = ModelBody.discover().first(where: { $0.0 == id }),
              let loaded = try? SCNScene(url: file, options: [.checkConsistency: true]) else { return nil }
        scene = SCNScene()
        lightRig(scene)
        let cfg = (try? Data(contentsOf: file.deletingLastPathComponent().appendingPathComponent("pet.json")))
            .flatMap { try? JSONDecoder().decode(Config.self, from: $0) }
        for c in loaded.rootNode.childNodes { holder.addChildNode(c) }
        // Normalise: about `height` units tall, centred, feet on the ground, facing the camera.
        let (lo, hi) = holder.boundingBox
        let h = max(0.001, Float(hi.y - lo.y))
        let s = Float(cfg?.height ?? 1) / h
        holder.simdScale = SIMD3(repeating: s)
        holder.simdPosition = SIMD3(-Float(lo.x + hi.x) / 2 * s, -Float(lo.y) * s, -Float(lo.z + hi.z) / 2 * s)
        switch cfg?.facing?.lowercased() {
        case "+x": holder.eulerAngles.y = -.pi / 2
        case "-x": holder.eulerAngles.y = .pi / 2
        case "-z": holder.eulerAngles.y = .pi
        default: break
        }
        root.addChildNode(holder)
        scene.rootNode.addChildNode(root)
        // Collect the file's animation clips.
        holder.enumerateHierarchy { node, _ in
            for key in node.animationKeys {
                if let p = node.animationPlayer(forKey: key) { p.stop(); self.players[key] = p }
            }
        }
        let wanted = ["idle", "walk", "run", "hop", "sit", "sleep", "jump"]
        for w in wanted {
            if let named = cfg?.clips?[w], players[named] != nil { clipFor[w] = named; continue }
            clipFor[w] = players.keys.first { $0.lowercased().contains(w) }
        }
    }

    func animate(_ a: Pet3D.Activity, phase: Float, t: Float, look: Float) {
        let name: String
        switch a {
        case .walk: name = "walk"
        case .hop: name = clipFor["hop"] != nil ? "hop" : (clipFor["run"] != nil ? "run" : "walk")
        case .air: name = "jump"
        case .sit: name = clipFor["sit"] != nil ? "sit" : "idle"
        case .sleep: name = "sleep"
        case .idle: name = "idle"
        }
        if let key = clipFor[name] ?? clipFor["idle"] ?? players.keys.first {
            if key != playing {
                if let old = playing { players[old]?.stop(withBlendOutDuration: 0.25) }
                players[key]?.blendFactor = 1
                players[key]?.play()
                playing = key
            }
            return
        }
        // No clips in the file: a natural procedural bob, sway and hop.
        switch a {
        case .walk, .hop:
            holder.parent?.position.y = CGFloat(abs(sin(phase)) * (a == .hop ? 0.18 : 0.04))
            holder.parent?.eulerAngles.z = CGFloat(sin(phase) * 0.06)
        case .sleep:
            holder.parent?.position.y = 0
            holder.parent?.eulerAngles.z = 0.04
        default:
            holder.parent?.position.y = 0
            holder.parent?.eulerAngles.z = CGFloat(sin(t * 1.2) * 0.02)
        }
    }
}
