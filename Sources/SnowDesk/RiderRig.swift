import SceneKit

/// The pelvis moves over two independently planted boots. Ski and skate
/// blades are bound to the feet so they stay level during knee flexion.
final class RiderRig {
    let stage = WinterStage(side: 64, centerY: 18)
    let rig = WinterRig()
    let pelvis, spine, head, scarf: SCNNode
    private let kind: RidersEffect.Kind
    private struct Side {
        let sign: Float
        let thigh, shin, foot, arm, elbow, hand: SCNNode
    }
    private var sides: [Side] = []
    private static let colors = [0xe53847,0x2286e0,0x129a84,0xff8d22,0x994ecb,0xed377e]

    init(_ kind: RidersEffect.Kind) {
        self.kind = kind
        let coat = Self.colors.randomElement()!
        let trim = Self.colors.filter { $0 != coat }.randomElement()!
        let skin = [0xffcca0,0xc78051,0x8f5139,0xf8b280].randomElement()!
        let ink = 0x1c223c, wool = 0xfff4db
        pelvis = rig.bone("hips",nil,V3(0,16,0))
        spine = rig.bone("spine",pelvis,V3(0,2,0))
        head = rig.bone("head",spine,V3(0,11.8,0))
        scarf = rig.bone("scarf",spine,V3(-2.8,8.3,0))
        rig.volume(pelvis,.zero,V3(3.4,2.9,4.1),ink)
        rig.volume(pelvis,V3(0,4.8,0),V3(7,4.7,5.1),coat,tilt:.pi/2,taper:0.09,detail:14,
                   blend:(spine,V3(0.78,0,0)))
        rig.volume(spine,V3(0,8,0),V3(5,1.96,5.1),trim)
        rig.volume(scarf,V3(-6,0,0),V3(7,1.44,1.6),trim,taper:0.21)
        rig.volume(scarf,V3(-10.8,0,0),V3(0.65,1.4,1.54),wool)
        rig.volume(head,V3(0,1,0),V3(5.3,5.35,5.24),skin,detail:14)
        rig.volume(head,V3(4.94,0.48,0),V3(1.12,0.91,1.02),skin)
        rig.volume(head,V3(-0.5,4.38,0),V3(5.78,4.22,5.86),coat,detail:14)
        rig.volume(head,V3(0,3.3,0),V3(5.99,1.52,6),wool,detail:14)
        rig.volume(head,V3(-1.5,8.6,0),V3(repeating:2.45),wool)
        if kind == .skier {
            rig.volume(head,V3(1.4,1.28,0),V3(4.96,2,5.5),ink)
            rig.volume(head,V3(3,1.4,0),V3(3.7,1.49,4.9),0xffbf40)
        }
        if kind == .sledder {
            rig.volume(pelvis,V3(3,-3.32,0),V3(14,1.55,5.8),0xac562d)
        }
        for s: Float in [-1,1] {
            if kind != .skier {
                rig.volume(head,V3(3.61,1.1,s*3.6),V3(0.73,1.04,0.77),ink)
                rig.volume(head,V3(2.82,-0.66,s*4.05),V3(1.17,0.68,0.62),0xea7266)
            }
            let thigh = rig.bone("hip.\(s)",pelvis,V3(0,0,s*2.35))
            let shin = rig.bone("knee.\(s)",thigh,V3(0,-8,0))
            let foot = rig.bone("boot.\(s)",shin,V3(0,-8,0))
            let arm = rig.bone("arm.\(s)",spine,V3(0,6.1,s*4.7))
            let elbow = rig.bone("elbow.\(s)",arm,V3(0,-6,0))
            let hand = rig.bone("mitten.\(s)",elbow,V3(0,-5.3,0))
            sides.append(Side(sign:s,thigh:thigh,shin:shin,foot:foot,arm:arm,elbow:elbow,hand:hand))
            rig.volume(thigh,V3(0,-4,0),V3(2.43,5.9,2.35),ink,blend:(shin,V3(0,-0.69,0)))
            rig.volume(shin,V3(0,-3.6,0),V3(2.05,5.4,1.99),0x293452)
            rig.volume(foot,V3(1,0.21,0),V3(4,2.16,2.13),kind == .skater ? wool : ink)
            rig.volume(arm,V3(0,-3,0),V3(2.12,4.78,2.12),coat,blend:(elbow,V3(0,-0.67,0)))
            rig.volume(elbow,V3(0,-2.34,0),V3(1.96,4.06,1.96),coat)
            rig.volume(hand,.zero,V3(2.18,2.38,2.16),trim)
            switch kind {
            case .skater:
                rig.volume(foot,V3(0.6,-2.43,0),V3(5.8,0.86,0.64),0x9bcbea)
            case .skier:
                rig.volume(foot,V3(0,-2.5,0),V3(18,0.82,1.7),ink)
                rig.volume(foot,V3(16.5,-1.56,0),V3(3.55,0.76,1.56),coat,tilt:0.5)
                rig.volume(hand,V3(0,-8,0),V3(0.57,12,0.57),0xcdd5ee)
                rig.volume(hand,V3(0,-18,0),V3(1.61,0.51,1.61),ink)
            case .sledder:
                let z = s*4.3
                rig.volume(pelvis,V3(4,-9,z),V3(15,0.97,0.94),0x50617b)
                rig.volume(pelvis,V3(17,-6.98,z),V3(4,0.92,0.93),0x50617b,tilt:0.86)
                for x: Float in [-5,12] {
                    rig.volume(pelvis,V3(x,-6,z),V3(1.14,3.52,1.12),0x884122)
                }
            }
        }
        rig.bind()
        stage.world.addChildNode(rig.root)
        pose(phase:0,effort:0,tuck:0,air:0,spin:0)
    }

    func pose(phase: Float, effort: Float, tuck: Float, air: Float, spin: Float) {
        let seated = kind == .sledder, skating = kind == .skater
        let stride = sin(phase) * effort * (1-air)
        let height: Float = seated ? 10 : (skating ? 17.7 : 16.4) - tuck*3.6 - air*2.8 - abs(stride)
        pelvis.simdPosition = V3(seated ? -3 : 0,height,skating ? stride*2 : 0)
        rig.root.simdEulerAngles.y = -0.32 + spin + stride*0.19
        let lean: Float = (seated ? 0.02 : skating ? -0.18 : -0.33) - 0.42*tuck - 0.12*air
        spine.simdEulerAngles = V3(-0.15*stride,0,lean)
        head.simdEulerAngles = V3(0,0.19*sin(phase*0.45),-lean*0.83)
        scarf.simdEulerAngles.z = -lean + 0.2*sin(phase*1.82)
        for limb in sides {
            let swing = limb.sign * stride
            let push = max(0,-swing)
            let lift = skating ? push*push*5.8 : air*1.3
            let dx: Float = seated ? 14.3 : skating ? swing*8.6 : swing*2.7
            let dy: Float = seated ? 0.34 : height - 3.3 - lift
            let bend = acos(min(1,hypot(dx,dy)/16))
            let upper = atan2(dx,dy) + bend
            limb.thigh.simdEulerAngles.z = upper
            limb.shin.simdEulerAngles.z = -2*bend
            limb.foot.simdEulerAngles = V3(0,skating ? limb.sign*push*0.54 : 0,
                                          2*bend-upper + (seated ? 0.86 : skating ? -push*0.67 : 0))
            let arm: Float = seated ? 0.92 : -swing*0.97 + air*0.68
            let elbow: Float = seated ? 0.4 : skating ? 0.48 : 0.88
            limb.arm.simdEulerAngles = V3(-limb.sign*(0.15 + air*0.87),0,arm)
            limb.elbow.simdEulerAngles.z = elbow
            limb.hand.simdEulerAngles.z = -lean-arm-elbow-0.47-swing*0.31
        }
    }
}
