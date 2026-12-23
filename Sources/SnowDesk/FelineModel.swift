import SceneKit

/// An original, long-tailed black kitten. All animation is applied to the joint hierarchy.
final class FelineModel {
    let scene = SCNScene()
    let kitten: Bool
    let camera = SCNNode()
    let body = SCNNode(), belly = SCNNode()
    let hips = SCNNode(), chest = SCNNode()
    let lumbar = SCNNode(), thorax = SCNNode(), neckJoint = SCNNode(), jaw = SCNNode()
    var spine: [SCNNode] { [hips,lumbar,thorax,chest] }
    var lids: [SCNNode] = []
    var whiskers: [SCNNode] = []
    let tongue = SCNNode()
    var shoulders: [SCNNode] = []
    let head = SCNNode(), scarf = SCNNode(), pom = SCNNode()
    var ears: [SCNNode] = [], eyes: [SCNNode] = [], pupils: [SCNNode] = []
    var tail: [SCNNode] = []
    struct Leg {
        let upper: SCNNode, muscle: SCNNode, lower: SCNNode, hock: SCNNode?, paw: SCNNode, toes: [SCNNode]
        let front: Bool, side: Float
    }
    var legs: [Leg] = []
    let black = FelineMesh.paint(0x1b1b24, gloss: 0.14)
    let coat = FelineMesh.paint(0x30313b, gloss: 0.19)
    let yarn = SCNNode()
    let stripe = FelineMesh.paint(0x984315)
    let red = FelineMesh.paint(0xc91430)
    let wool = FelineMesh.paint(0xfff1d5)
    let ink = FelineMesh.paint(0x080714, gloss: 0.01)
    let gold = FelineMesh.paint(0xe69c30, gloss: 0.65)
    let hat = SCNNode()
    static let span: Float = 4.6
    static let centerY: Float = 1.12

    init(festive: Bool, id: String = "midnight") {
        kitten = id.hasPrefix("kitten-")
        let tabby = ["ginger","kitten-pip","kitten-fig"].contains(id)
        let bib = tabby || ["mochi","kitten-bean","kitten-pepper"].contains(id)
        if tabby || id == "mochi" {
            black.diffuse.contents = FelineMesh.paint(id == "ginger" ? 0xee9136 : 0x353954).diffuse.contents
            coat.diffuse.contents = FelineMesh.paint(id == "ginger" ? 0xf8ac57 : 0x515878).diffuse.contents
        }
        scene.background.contents = NSColor.clear
        scene.rootNode.addChildNode(camera)
        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.orthographicScale = Double(Self.span / 2)
        camera.simdPosition = V3(0,Self.centerY,8)
        scene.rootNode.addChildNode(body)
        for (i,bone) in spine.enumerated() {
            bone.name = "spine.\(i)"
            body.addChildNode(bone)
        }
        body.addChildNode(neckJoint)
        neckJoint.addChildNode(head)
        head.addChildNode(jaw)
        jaw.addChildNode(tongue)
        tongue.isHidden = true
        tongue.simdPosition = V3(0,-0.193,0.415)
        tongue.oval(.zero,V3(0.053,0.035,0.09),FelineMesh.paint(0xed8690),detail:10)
        jaw.oval(V3(0,-0.206,0.331),V3(0.13,0.075,0.099),black)
        for material in [coat,black,red,wool] {
            material.lightingModel = .physicallyBased
            material.roughness.contents = 0.79
            material.metalness.contents = 0.0
        }
        Self.illuminate(scene)

        body.addChildNode(yarn)
        yarn.simdPosition = V3(0.475,1.21,0)
        yarn.isHidden = true
        let thread = FelineMesh.paint(0xc87a46)
        yarn.oval(.zero,V3(repeating:0.225),FelineMesh.paint(0x914528))
        for i in 0..<10 {
            let ring = SCNTorus(ringRadius:0.222,pipeRadius:0.012)
            ring.ringSegmentCount = 24
            ring.pipeSegmentCount = 5
            ring.firstMaterial = thread
            yarn.part(ring).simdEulerAngles = V3(Float(i)*0.3,0,Float(i%3)*0.64)
        }
        let strand = (0...16).map { i -> (V3,Float,Float) in
            let t = Float(i)/16
            return (V3(sin(t*5)*0.09,-0.2-t*1.05,0),0.012,0.012)
        }
        yarn.part(FelineMesh.sweep(strand,thread,sides:6))
        body.addChildNode(belly)
        belly.oval(.zero,V3(0.621,0.277,0.291),black,detail: 32)
        belly.part(FelineMesh.fur(V3(0.62,0.286,0.295),count: 2200,length: 0.043,color: coat,flow: V3(-0.85,-0.45,0)))
        let radii = V3(0.79,0.322,0.315)
        // Side sections from the Saffron study, in the classic cat's local scale.
        // The nearly level loin narrows at the tail rather than ending in a sphere.
        let back: [(Float,Float,Float,Float)] = [
            // x, dorsal edge, ventral edge, half width
            (-0.766,0.065,0.063,0.002),(-0.751,0.146,-0.026,0.086),
            (-0.719,0.207,-0.103,0.157),(-0.664,0.268,-0.181,0.219),
            (-0.604,0.305,-0.236,0.262),(-0.535,0.321,-0.267,0.285),
            (-0.46,0.325,-0.282,0.296),(-0.38,0.324,-0.277,0.301),
            (-0.29,0.318,-0.266,0.299),(-0.19,0.315,-0.276,0.301),
            (-0.1,0.318,-0.301,0.31),(0,0.322,-0.322,0.315)
        ]
        var rings = back.map { x,top,bottom,width in
            (V3(x,(top+bottom)*0.5,0),(top-bottom)*0.5,width)
        }
        for i in 1...12 {
            let a = Float(i) * .pi / 24
            let section = max(0.001,cos(a))
            rings.append((V3(radii.x*sin(a),0,0),radii.y*section,radii.z*section))
        }
        let torso = body.part(FelineMesh.sweep(rings,black,sides: 28))
        let fur = body.part(FelineMesh.fur(radii,count: 4200,length: 0.05,color: coat,flow: V3(-0.92,-0.4,0)))
        for part in [torso,fur] { FelineMesh.bind(part,spine: spine) }
        // The rear coat follows the pelvis instead of outlining a second round joint.
        hips.part(FelineMesh.fur(V3(0.322,0.283,0.279),count:680,length:0.038,
                                 color:coat,flow:V3(-0.78,-0.51,0)),at:V3(-0.41,0.025,0))
        chest.oval(V3(0.46,0.02,0),V3(0.31,0.36,0.32),black)
        chest.oval(V3(0.56,0.2,0),V3(0.25,0.29,0.24),black)
        if bib {
            chest.oval(V3(0.65,0.06,0),V3(0.18,0.34,0.217),wool)
            chest.oval(V3(0.665,0.25,0),V3(0.16,0.22,0.19),wool)
        }
        for side: Float in [-1,1] {
            let blade = chest.part()
            blade.oval(.zero,V3(0.198,0.265,0.132),black)
            blade.part(FelineMesh.fur(V3(0.196,0.263,0.13),count:240,length:0.045,
                                      color:coat,flow:V3(-0.68,-0.82,0)))
            shoulders.append(blade)
            for front in [false,true] {
                let upper = body.part()
                let lower = upper.part()
                let hock = front ? nil : lower.part()
                let paw = (hock ?? lower).part()
                let muscle = upper.part()
                let thigh = front ? V3(0.103,0.24,0.105) : V3(0.18,0.303,0.158)
                let thighCenter = front ? V3(0,-0.15,0) : V3(-0.044,-0.107,0)
                if let hock {
                    // A full upper haunch, tapering into the forward knee.
                    let sections: [(V3,Float,Float)] = [
                        (V3(-0.024,0.189,0),0.004,0.004),
                        (V3(-0.042,0.14,0),0.115,0.093),
                        (V3(-0.056,0.054,0),0.169,0.139),
                        (V3(-0.06,-0.057,0),0.187,0.164),
                        (V3(-0.04,-0.16,0),0.173,0.156),
                        (V3(-0.018,-0.253,0),0.143,0.135),
                        (V3(0,-0.326,0),0.098,0.099),
                        (V3(0,-0.391,0),0.045,0.051),
                        (V3(0,-0.4,0),0.002,0.002)
                    ]
                    muscle.part(FelineMesh.sweep(sections,black,sides:20))
                    lower.oval(V3(0,-0.135,0),V3(0.094,0.211,0.09),black)
                    hock.oval(V3(0,-0.073,0),V3(0.066,0.155,0.071),black)
                } else {
                    muscle.oval(thighCenter,thigh,black)
                    lower.oval(V3(0,-0.16,0),V3(0.082,0.25,0.084),black)
                }
                muscle.part(FelineMesh.fur(thigh,count:400,length:0.034,color:coat,flow:V3(0,-1,0)),at:thighCenter)
                paw.oval(V3(0.045,0,0),V3(0.132,0.082,0.1),bib ? wool : black)
                if tabby {
                    for y: Float in (front ? [-0.1,-0.23] : [-0.1,-0.206]) {
                        lower.oval(V3(0,y,0),front ? V3(0.085,0.036,0.087) : V3(0.096,0.032,0.093),stripe)
                    }
                    muscle.oval(V3(thighCenter.x,-0.16,0),V3(thigh.x+0.006,0.05,thigh.z+0.007),stripe)
                }
                let toes = [-Float(0.051),0,0.051].map { z in
                    paw.oval(V3(0.125,-0.018,z),V3(0.056,0.054,0.042),bib ? wool : coat,detail: 8)
                }
                legs.append(Leg(upper: upper, muscle: muscle, lower: lower, hock: hock, paw: paw, toes: toes, front: front, side: side))
            }
        }
        var parent = body
        for _ in 0..<17 {
            let joint = parent.part(at: V3(-0.082,0,0))
            tail.append(joint)
            parent = joint
        }
        FelineMesh.tail(on:body,bones:tail,base:black,fur:coat,
                        stripe:tabby ? stripe : nil,tip:bib ? wool : nil)
        makeFace(tabby:tabby,bib:bib)
        if festive { dress() }
        let limbs = legs.flatMap { [$0.muscle,$0.lower,$0.paw] }
        FelineMesh.packVolumes(on:body,joints:[hips,chest,belly,jaw]+limbs+legs.compactMap { $0.hock }+shoulders,
                               toes:legs.flatMap { $0.toes })
    }

    static func illuminate(_ scene: SCNScene) {
        scene.lightingEnvironment.contents = NSColor(white: 0.59,alpha:1)
        scene.lightingEnvironment.intensity = 0.75
        func light(_ type: SCNLight.LightType, _ color: Int, _ intensity: CGFloat, _ pos: V3) {
            let n = scene.rootNode.part(at: pos)
            n.light = SCNLight()
            n.light?.type = type
            n.light?.color = FelineMesh.paint(color).diffuse.contents!
            n.light?.intensity = intensity
            if type != .ambient { n.simdLook(at: V3(0,1,0)) }
        }
        light(.ambient,0xbac9ff,380,.zero)
        light(.directional,0xffedd8,950,V3(3,6,4))
        light(.directional,0x9cbfff,1400,V3(-3,4,-4))
        light(.directional,0xffc398,480,V3(-5,0,1))
    }

    private func makeFace(tabby: Bool, bib: Bool) {
        let size = V3(0.468,0.415,0.405)
        head.oval(.zero,size,black,detail: 44)
        head.part(FelineMesh.fur(size,count: 6800,length: 0.045,color: coat,flow: V3(0,-0.8,-0.35)))
        if tabby {
            for i: Float in [-1,0,1] {
                let mark = head.oval(V3(i*0.116,0.279,i == 0 ? 0.276 : 0.25),V3(0.031,0.161,0.034),stripe)
                mark.simdEulerAngles.x = -0.75
                mark.simdEulerAngles.z = -i*0.18
            }
        } else if bib {
            head.part(FelineMesh.sweep([(V3(0,-0.18,0.34),0.15,0.072),
                (V3(0,0.04,0.371),0.074,0.058),(V3(0,0.255,0.305),0.008,0.022)],wool))
        }
        let iris = FelineMesh.paint(tabby ? 0x83bb47 : 0xd6af4a,gloss: 0.22)
        let inner = FelineMesh.paint(0xb06570)
        let glint = FelineMesh.paint(0xffffff)
        glint.emission.contents = NSColor.white
        for side: Float in [-1,1] {
            let cheek = V3(side*0.314,-0.09,0.146)
            head.part(FelineMesh.fur(V3(0.134,0.18,0.148),count:420,length:0.071,
                                     color:coat,flow:V3(side*0.64,-0.53,-0.44)),at:cheek)
            let ear = head.part(at: V3(side*0.29,0.2,0))
            let shape = [(V3(0,0,0),Float(0.176),Float(0.116)),(V3(0,0.15,0),0.146,0.088),
                         (V3(0,0.33,0),0.064,0.045),(V3(0,0.409,0),0.008,0.008)]
            ear.part(FelineMesh.sweep(shape,black,sides: 18))
            ear.part(FelineMesh.sweep([(V3(0,0.065,0.096),0.113,0.029),(V3(0,0.18,0.08),0.087,0.024),
                                       (V3(0,0.35,0.038),0.004,0.007)],inner))
            ears.append(ear)
            let eye = head.part(at: V3(side*0.181,0.005,0.354))
            eye.simdEulerAngles.y = side*0.36
            eye.oval(.zero,V3(0.141,0.155,0.074),ink,detail: 28)
            eye.oval(V3(0,0,0.016),V3(0.125,0.137,0.074),iris,detail: 32)
            let pupil = eye.part(at: V3(0,0,0.076))
            pupil.oval(.zero,V3(0.08,0.116,0.035),ink,detail: 24)
            pupil.oval(V3(-0.027,0.055,0.032),V3(repeating: 0.026),glint,detail: 10)
            pupil.oval(V3(0.03,-0.041,0.033),V3(repeating: 0.012),glint,detail: 8)
            let lid = head.oval(V3(side*0.18,0.012,0.405),V3(0.123,0.012,0.012),ink)
            lids.append(lid)
            eyes.append(eye)
            pupils.append(pupil)
            head.oval(V3(side*0.085,-0.142,0.355),V3(0.126,0.095,0.09),bib ? wool : coat)
            let fan = head.part(at:V3(side*0.146,-0.14,0.415))
            whiskers.append(fan)
            for i in 0..<3 {
                let dy = Float(i-1)
                fan.part(FelineMesh.sweep([(V3(0,dy*0.026,0),0.006,0.006),
                    (V3(side*0.241,0.001+dy*0.078,-0.003),0.005,0.005),
                    (V3(side*0.504,-0.04+dy*0.122,-0.045),0.001,0.001)],FelineMesh.paint(0xafacbb),sides: 4))
            }
            head.part(FelineMesh.sweep([(V3(0,-0.155,0.435),0.009,0.009),
                (V3(side*0.05,-0.187,0.437),0.009,0.009),(V3(side*0.109,-0.168,0.44),0.003,0.003)],ink))
        }
        head.oval(V3(0,-0.111,0.446),V3(0.06,0.036,0.03),FelineMesh.paint(0xbc717e))
    }

    private func dress() {
        head.addChildNode(hat)
        hat.simdPosition = V3(-0.035,0.29,-0.036)
        hat.simdEulerAngles.z = 0.14
        hat.part(FelineMesh.sweep([(V3(0,0,0),0.38,0.347),(V3(-0.035,0.17,0),0.306,0.29),
            (V3(-0.115,0.32,0),0.213,0.18),(V3(-0.24,0.405,0),0.145,0.146),
            (V3(-0.387,0.398,0.04),0.102,0.092),(V3(-0.51,0.232,0.1),0.012,0.013)],red,sides: 28))
        let trim = SCNNode()
        for i in 0..<28 {
            let a = Float(i) * .pi/14
            trim.oval(V3(0.35*cos(a),0,0.305*sin(a)),V3(0.081,0.089,0.083),wool,detail: 10)
        }
        hat.addChildNode(trim.flattenedClone())
        hat.addChildNode(pom)
        pom.oval(.zero,V3(repeating: 0.117),wool)
        pom.part(FelineMesh.fur(V3(repeating: 0.117),count: 560,length: 0.048,color: wool,flow: V3(0,-0.35,0)))
        body.addChildNode(scarf)
        scarf.oval(.zero,V3(0.362,0.154,0.366),red)
        scarf.oval(V3(-0.07,0,0.295),V3(0.118,0.117,0.104),red)
        scarf.oval(V3(0.13,-0.098,0.317),V3(repeating: 0.073),gold)
        let flap = scarf.part(FelineMesh.sweep([(V3(0,0,0),0.042,0.077),
            (V3(-0.19,-0.12,0.03),0.046,0.085),(V3(-0.45,-0.19,0.06),0.047,0.086),
            (V3(-0.58,-0.26,0.068),0.042,0.082)],red),at: V3(-0.095,0,0.322))
        flap.name = "ribbon"
    }
}
