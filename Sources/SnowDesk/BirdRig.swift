import SceneKit
import SpriteKit

/// Flight feathers slide under one another as the wrist folds back.
final class BirdRig {
    let rig = WinterRig()
    let body: SCNNode, neck: SCNNode, head: SCNNode, tail: SCNNode
    struct Wing {
        let side: Float
        let shoulder, wrist, foot: SCNNode
    }
    private var wings: [Wing] = []
    private let phaseOffset = Float.random(in: 0...6.28)
    private var extensionAmount: Float = 0
    private var bank: Float = 0
    private static let plumage = [
        (0x704538,0xff682b,0x422e32), (0x2862a5,0xffbe75,0x193562),
        (0x897461,0xf9e7be,0x503a31), (0xdd2633,0xff5943,0x781b35),
        (0xf6b123,0xffdf48,0x302b3c), (0x35364b,0xfff5db,0x182038)
    ]

    init(distant: Bool = false, variety: Int? = nil) {
        let (back,bib,dark) = distant ? (0x35445a,0x64788a,0x25344a) :
            Self.plumage[variety ?? Int.random(in: Self.plumage.indices)]
        body = rig.bone("breast")
        neck = rig.bone("neck",body,V3(3,2,0))
        head = rig.bone("head",neck,V3(3,2,0))
        tail = rig.bone("tail",body,V3(-5,0,0))
        let detail = distant ? 6 : 12
        rig.volume(body,.zero,V3(8,5,4.5),back,tilt:0.2,taper:-0.18,detail:detail,
                   blend:(neck,V3(0.78,0.65,0)))
        rig.volume(head,.zero,V3(4.5,4.5,4.3),back,detail:detail)
        rig.volume(tail,V3(-5,0,0),V3(6,1.1,2.7),dark,taper:0.46,detail:8)
        rig.volume(head,V3(5,-0.5,0),V3(2.9,1.2,1.4),0xffac24,taper:0.78,detail:8)
        if !distant {
            rig.volume(body,V3(3,-1,0),V3(5.5,4.4,4.38),bib,tilt:0.35,detail:14,
                       blend:(neck,V3(0.4,0.75,0)))
            rig.volume(body,V3(-1,-3.2,0),V3(5,2,3.5),0xffedcf)
        }
        for side: Float in [-1,1] {
            let shoulder = rig.bone("shoulder.\(side)",body,V3(2,1,side*3.4))
            let wrist = rig.bone("wrist.\(side)",shoulder,V3(-6,0,0))
            let foot = rig.bone("ankle.\(side)",body,V3(0,-3.6,side*1.7))
            wings.append(Wing(side:side,shoulder:shoulder,wrist:wrist,foot:foot))
            rig.volume(shoulder,V3(-3,0,0),V3(5,1.45,3.55),dark,detail:detail,
                       blend:(wrist,V3(-0.64,0,0)))
            if distant {
                rig.volume(wrist,V3(-4,0,0),V3(6,0.8,2.4),dark,taper:0.55,detail:6)
                continue
            }
            for i in 0..<5 {
                let n = Float(i)
                rig.volume(wrist,V3(-3+n*0.37,0.3-n*0.12,side*(n-2)*0.94),
                           V3(5-n*0.53,0.6,0.94),i % 2 == 0 ? dark : back,taper:-0.33,detail:8)
            }
            rig.volume(shoulder,V3(-2,0.25,side*0.8),V3(3.8,1.4,3.1),back)
            rig.volume(shoulder,V3(-4,0.32,side*1.8),V3(0.62,1.25,2.3),0xffebc5,detail:8)
            rig.volume(head,V3(1.4,0.85,side*3.86),V3(1.42,1.45,0.62),0x160f1c)
            rig.volume(head,V3(1.86,1.36,side*4.33),V3(repeating:0.44),0xffffff,detail:8)
            rig.volume(head,V3(-0.65,-0.65,side*3.92),V3(1.8,0.94,0.45),bib,tilt:0.16)
            rig.volume(foot,V3(0,-2,0),V3(0.49,2.4,0.49),0xad6226,detail:8)
            rig.volume(foot,V3(0.62,-4,0),V3(2.1,0.46,0.66),0xfaa437,detail:8)
        }
        rig.bind()
    }

    func pose(dt: Float, time: Float, beat: Float, spread: Float, flare: Bool = false,
              roll: Float = 0, peck: Float = 0, flick: Float = 0, ruffle: Float = 0) {
        let k = min(1,dt*13)
        extensionAmount += (spread-extensionAmount)*k
        bank += (roll-bank)*min(1,dt*6)
        let open = extensionAmount, rest = 1-open
        let look = sin(time*2.6+phaseOffset) * sin(time*1.14)
        body.simdEulerAngles = V3(bank, -0.26 + 0.13*look, -0.57*peck + (flare ? 0.25 : 0))
        body.simdPosition.y = 4 - 1.6*peck + rest*0.24*sin(time*4+phaseOffset)
        neck.simdEulerAngles.z = -0.53*peck + rest*0.08*look
        head.simdEulerAngles = V3(0,rest*look*0.64,-0.66*peck - 0.07*look)
        tail.simdEulerAngles.z = 0.18*open - 0.63*flick - 0.08*beat
        tail.simdScale.z = flare ? 1.74 : 1
        for wing in wings {
            let s = wing.side
            // Roll about the body, then sweep the wing out of the folded pose.
            let stroke = beat * open + ruffle*0.4
            wing.shoulder.simdOrientation = simd_quatf(angle:-s*(stroke+0.14),axis:V3(1,0,0))
                * simd_quatf(angle:s*(open*1.36+ruffle*0.4),axis:V3(0,1,0))
                * simd_quatf(angle:rest*0.23,axis:V3(0,0,1))
                * simd_quatf(angle:s*rest*1.3,axis:V3(1,0,0))
            wing.wrist.simdEulerAngles = V3(0,-s*open*(0.3+max(0,beat)*0.46),-stroke*0.21)
            wing.foot.simdEulerAngles.z = flare ? 0.36 : -open*1.34
        }
    }
}

final class SongBird {
    let node = SKNode()
    let stage = WinterStage(side: 48, centerY: 4)
    let model = BirdRig()
    private var beat: Float = 0, spread: Float = 0, roll: Float = 0
    private var flareOut = false
    private var peckLeft: Float = 0, flickLeft: Float = 0, ruffleLeft: Float = 0
    private var clock: CGFloat = 0
    private var time = Float.random(in: 0...10)
    let scale: CGFloat
    var footOffset: CGFloat { 3.95 * scale }

    init(size: CGFloat) {
        scale = size
        node.setScale(size)
        stage.world.addChildNode(model.rig.root)
        node.addChild(stage.anchor)
    }

    func flap(_ phase: CGFloat) { beat = Float(sin(phase))*1.12; spread = 1; flareOut = false }
    func glide() { beat = 0.07; spread = 0.92; flareOut = false }
    func flare(_ phase: CGFloat) { beat = 0.55 + Float(sin(phase))*0.38; spread = 1; flareOut = true }
    func fold() { beat = 0; spread = 0; flareOut = false; roll = 0 }
    func peck() { peckLeft = Float.random(in: 0.34...0.46) }
    func tailFlick() { flickLeft = 0.27 }
    func ruffle() { ruffleLeft = 0.45 }
    func bank(_ amount: CGFloat) { roll = Float(max(-0.52,min(amount,0.52))) }

    func animate(_ delta: CGFloat) {
        let fps: CGFloat = spread == 0 && peckLeft+flickLeft+ruffleLeft == 0 ? 10 : 25
        defer { stage.display(dt:delta,fps:fps) }
        clock += delta
        guard clock >= 1/fps-0.001 else { return }
        let dt = Float(clock)
        clock = 0
        time += dt
        peckLeft = max(0,peckLeft-dt)
        flickLeft = max(0,flickLeft-dt)
        ruffleLeft = max(0,ruffleLeft-dt)
        model.pose(dt:dt,time:time,beat:beat,spread:spread,flare:flareOut,roll:roll,
                   peck:abs(sin(peckLeft*14)),flick:sin(flickLeft*11.63),ruffle:abs(sin(ruffleLeft*28)))
    }
}
