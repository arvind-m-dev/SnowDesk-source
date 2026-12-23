import AppKit
import SceneKit

/// Metres, Y up, forward along Z. Each rigid garment segment follows its
/// proximal joint. Rounded, overlapping cuffs close the seams during flexion.
final class PortraitRig {
    private typealias Point = SIMD3<Float>
    let root = SCNNode()
    private let pelvis = SCNNode(), spine = SCNNode(), neck = SCNNode()
    private struct Side {
        let cap = SCNNode(), socket = SCNNode()
        let knuckles = SCNNode()
        let shadow = PortraitFabric.shadow()
        let sign: Float
        let thigh = SCNNode(), knee = SCNNode(), ankle = SCNNode()
        let arm = SCNNode(), elbow = SCNNode(), hand = SCNNode()
    }
    private var plants = [Float:Point]()
    private var previousFeet = [Float:Point]()
    private let sides = [Side(sign:-1), Side(sign:1)]
    private var guides: [SCNNode] = []
    private var surfaces: [SCNMaterial] = []
    private let dress: SCNNode
    private var shirtMorph: SCNMorpher?
    private let hair: SCNNode?
    private let expression: SCNMorpher?
    private let strands:[SCNNode]
    private let rests:[Point]
    private var previousRootForward = Point(0,0,1)
    private var turnRate:Float = 0
    private var turnAcceleration:Float = 0
    private var hemLag = PortraitSpring()
    private var strandMotion = [PortraitSpring]()
    private var clearance = [Float](repeating:0,count:8)
    private var locks = PortraitSpring(), fabric = PortraitSpring()
    private var previousTime: Double?
    private var previousAnchor = SIMD3<Float>.zero
    private var previousFacing = SIMD3<Float>(0,0,1)
    private var previousVelocity = SIMD3<Float>.zero
    private var waveAmount:Float = 0
    var wearsDress: Bool {
        get { !dress.isHidden }
        set { dress.isHidden = !newValue }
    }
    private let leg: Float = 0.435
    private let axis = Point(0,1,0)

    init(head: SCNNode, skin: NSColor, shirt: NSColor, fit: PortraitFit = PortraitFit()) {
        expression = head.childNode(withName:"Portrait Surface",recursively:true)?.morpher
        hair = head.childNode(withName:"Hair",recursively:true)
        strands = hair?.childNodes.filter { $0.name == "Hair tip" } ?? []
        rests = strands.map { $0.simdPosition }
        strandMotion = Array(repeating:PortraitSpring(),count:strands.count)
        dress = PortraitFabric.skirt(shirt)
        dress.isHidden = true
        pelvis.addChildNode(dress)
        surfaces += dress.geometry?.materials ?? []
        let denim = NSColor(srgbRed:0.13,green:0.19,blue:0.28,alpha:1)
        let trim = shirt.blended(withFraction:0.2,of:.black) ?? shirt
        let white = NSColor(white:0.95,alpha:1)
        let ink = NSColor(white:0.12,alpha:1)
        pelvis.name = "Pelvis"
        root.addChildNode(pelvis)
        joint(spine,"Spine",pelvis,[0,0.115,0])
        joint(neck,"Neck",spine,[0,0.47,0])
        let skull = SCNNode()
        joint(skull,"Head",neck,[0,0.14,0.016])
        skull.addChildNode(head)
        head.enumerateHierarchy { node,_ in
            self.surfaces += node.geometry?.materials ?? []
        }
        let w = fit.width, d = fit.depth
        dress.simdScale = [w.z,1,d.z]
        let seat = SCNNode()
        pelvis.addChildNode(seat)
        seat.simdScale = [w.z,1,d.z]
        form(seat,denim,[( -0.073,0.108,0.075),(0,0.164,0.12),(0.103,0.149,0.106)])
        let torso:[(Float,Float,Float)] = [
            (0.125,0.153*w.y,0.109*d.y),(0.28,0.186*w.x,0.128*d.x)]
        // One continuous surface from the rolled hem to the base of the neck.
        // Constrain the ends where silhouette runs include arms or the collar.
        var garment:[(Float,Float,Float)] = [
            (-0.116,0.171*w.z,0.128*d.z),(-0.111,0.178*w.z,0.135*d.z),
            (-0.096,0.178*w.z,0.135*d.z),(-0.050,0.174*w.z,0.130*d.z),
            (0.005,0.170*w.z,0.126*d.z)]
        for (y,width,depth) in fit.reconstruction?.rings ?? torso where y > 0.015 && y < 0.34 {
            let t = max(0,min(1,(y-0.005)/0.095,(0.34-y)/0.08))
            let k = t*t*(3-2*t)
            let u = max(0,min(1,(y-0.10)/0.16))
            let baseW = (1-u)*0.170*w.z+u*0.194*w.x
            let baseD = (1-u)*0.126*d.z+u*0.121*d.x
            // Avoid a ledge where a sleeve joins the measured waist contour.
            let change = min(0.025,max(-0.035,width-baseW))
            garment.append((y,baseW+change*k,baseD+(depth-baseD)*k))
        }
        garment += [(0.34,0.194*w.x,0.121*d.x),(0.378,0.202*w.x,0.113*d.x),
                    (0.403,0.193*w.x,0.103*d.x),(0.421,0.159*w.x,0.092*d.x),
                    (0.436,0.108,0.077),(0.449,0.072,0.063),
                    (0.455,0.057,0.054),(0.457,0.05,0.049)]
        form(spine,shirt,garment,texture:fit.reconstruction?.shirt,flexibleHem:true)
        form(spine,skin,[(0.429,0.078,0.064),(0.452,0.054,0.051),
                         (0.476,0.046,0.046),(0.524,0.042,0.045),(0.575,0.044,0.045)])
        for s in sides {
            root.addChildNode(s.shadow)
            let x = s.sign
            let label = x < 0 ? "R" : "L"
            joint(s.thigh,label+" Hip",pelvis,[x*0.089,0,0])
            joint(s.knee,label+" Knee",s.thigh,[0,-leg,0])
            joint(s.ankle,label+" Ankle",s.knee,[0,-leg,0])
            joint(s.arm,label+" Shoulder",spine,[x*0.176*w.x,0.365,0])
            s.cap.name = label+" Shoulder cap"
            s.cap.simdPosition = s.arm.simdPosition
            spine.addChildNode(s.cap)
            // Fill the exposed underside of the sleeve on overhead reaches.
            spine.addChildNode(s.socket)
            form(s.socket,shirt,[(-0.061,0.008,0.009),(-0.048,0.043,0.05),
                (-0.02,0.061,0.068),(0.014,0.063,0.069),(0.04,0.048,0.052),
                (0.052,0.016,0.021)])
            joint(s.elbow,label+" Elbow",s.arm,[0,-0.305,0])
            joint(s.hand,label+" Wrist",s.elbow,[0,-0.264,0])
            form(s.thigh,denim,[(-0.48,0.047,0.048),(-0.43,0.064,0.07),
                                (-0.18,0.078,0.09),(-0.04,0.089,0.104),(0.052,0.072,0.08)])
            form(s.knee,denim,[(-0.411,0.055,0.06),(-0.32,0.05,0.056),
                               (-0.14,0.064,0.077),(0,0.062,0.068),(0.047,0.035,0.04)])
            form(s.knee,ink,[(-0.425,0.055,0.06),(-0.4,0.057,0.062)])
            box(s.ankle,[0,-0.072,0.06],[0.118,0.036,0.263],white)
            box(s.ankle,[0,-0.035,0.058],[0.11,0.074,0.252],ink)
            box(s.ankle,[0,0,0],[0.108,0.091,0.137],ink)
            for i in 0..<3 {
                box(s.ankle,[0,0.005,0.076+Float(i)*0.016],[0.072,0.008,0.007],white)
            }
            // One sleeve spans the elbow. Blend rotations over a band around
            // the joint so a flexed forearm cannot expose two intersecting caps.
            form(spine,shirt,[(-0.553,0.040,0.047),(-0.48,0.046,0.051),
                (-0.398,0.055,0.058),(-0.354,0.055,0.057),(-0.327,0.053,0.055),
                (-0.305,0.054,0.056),(-0.281,0.054,0.056),(-0.253,0.055,0.057),
                (-0.175,0.060,0.064),(-0.093,0.065,0.069),(-0.014,0.066,0.074),
                (0.012,0.061,0.067),(0.030,0.047,0.052),(0.039,0.031,0.036),
                (0.043,0.009,0.011)],sleeve:s)
            form(s.elbow,trim,[(-0.265,0.036,0.041),(-0.23,0.045,0.05)])
            form(s.hand,skin,[(-0.105,0.017,0.039),(-0.067,0.024,0.045),(0.013,0.026,0.032)])
            s.hand.addChildNode(s.knuckles)
            s.knuckles.simdPosition.y = -0.096
            for i in 0..<4 {
                let length: Float = [0.055,0.071,0.078,0.068][i]
                box(s.knuckles,[0,-length/2,Float(i)*0.02-0.03],[0.02,length,0.018],skin)
            }
            box(s.hand,[-x*0.018,-0.07,0.047],[0.022,0.079,0.025],skin).simdEulerAngles.x = -0.43
        }
        pose(time:0,walk:0,wave:false)
    }

    private func joint(_ node: SCNNode,_ name: String,_ parent: SCNNode,_ offset: Point) {
        node.name = name
        node.simdPosition = offset
        parent.addChildNode(node)
        let link = SCNCylinder(radius:0.006,height:CGFloat(simd_length(offset)))
        let line = SCNNode(geometry:link)
        line.simdPosition = offset/2
        line.simdOrientation = simd_quatf(from:axis,to:simd_normalize(offset))
        let pin = SCNNode(geometry:SCNSphere(radius:0.017))
        parent.addChildNode(line)
        node.addChildNode(pin)
        for item in [line,pin] {
            let material = SCNMaterial()
            material.lightingModel = .constant
            material.diffuse.contents = item === pin ? NSColor.systemOrange : NSColor.cyan
            material.readsFromDepthBuffer = false
            material.writesToDepthBuffer = false
            item.renderingOrder = item === pin ? 101 : 100
            item.geometry?.materials = [material]
            item.isHidden = true
            guides.append(item)
        }
    }

    private func attach(_ geometry: SCNGeometry,_ color: NSColor,_ parent: SCNNode) -> SCNNode {
        let surface = SCNMaterial()
        surface.diffuse.contents = color
        surface.lightingModel = .blinn
        surface.shininess = 0.11
        surface.specular.contents = NSColor(white:0.055,alpha:1)
        surfaces.append(surface)
        geometry.materials = [surface]
        let node = SCNNode(geometry:geometry)
        parent.addChildNode(node)
        return node
    }

    @discardableResult
    private func box(_ parent: SCNNode,_ center: Point,_ size: Point,_ color: NSColor) -> SCNNode {
        let geometry = SCNBox(width:CGFloat(size.x),height:CGFloat(size.y),length:CGFloat(size.z),
                              chamferRadius:CGFloat(simd_reduce_min(size))*0.46)
        geometry.chamferSegmentCount = 3
        let node = attach(geometry,color,parent)
        node.simdPosition = center
        return node
    }

    /// Loft elliptical cross sections, including both end caps.
    private func form(_ parent: SCNNode,_ color: NSColor,_ sections: [(Float,Float,Float)],texture:CGImage? = nil,flexibleHem:Bool = false,sleeve:Side? = nil) {
        // Round transitions between garment sections without overshooting cuffs.
        let n = texture == nil ? 24 : 64
        var uv = [CGPoint]()
        let stride = texture == nil ? n : n+1
        var rings = [(Float,Float,Float)]()
        for i in sections.indices {
            let b = sections[i]
            rings.append(b)
            guard sections.count > 2, i+1 < sections.count else { continue }
            let a = sections[max(0,i-1)], c = sections[i+1], d = sections[min(i+2,sections.count-1)]
            func mid(_ a:Float,_ b:Float,_ c:Float,_ d:Float) -> Float {
                min(max(b,c),max(min(b,c),(9*(b+c)-a-d)/16))
            }
            rings.append(((b.0+c.0)/2,mid(a.1,b.1,c.1,d.1),mid(a.2,b.2,c.2,d.2)))
        }
        var vertices: [SCNVector3] = [], normals: [SCNVector3] = [], indices: [Int32] = []
        for (row,(y,w,d)) in rings.enumerated() {
            // Average the tangent over a physical distance so closely spaced
            // silhouette samples cannot produce horizontal lighting stripes.
            var lower = max(0,row-1), upper = min(row+1,rings.count-1)
            if flexibleHem && y > -0.09 && y < 0.41 {
                while lower > 0 && y-rings[lower].0 < 0.036 { lower -= 1 }
                while upper+1 < rings.count && rings[upper].0-y < 0.036 { upper += 1 }
            }
            let lo = rings[lower], hi = rings[upper]
            for i in 0..<stride {
                if texture != nil {
                    uv.append(CGPoint(x:CGFloat(i)/CGFloat(n),y:CGFloat(0.718-0.81*y)/0.9))
                }
                let a = Float(i)*2*Float.pi/Float(n)
                let c = cos(a), s = sin(a)
                vertices.append(SCNVector3(w*c,y,d*s))
                let slope = ((hi.1-lo.1)*c*c/w+(hi.2-lo.2)*s*s/d)/(hi.0-lo.0)
                var normal = simd_normalize(Point(c/w,-slope,s/d))
                // Match the torso's tangent across the inward shoulder cap.
                // Keep the outer arm rounded as the sleeve rolls away.
                if let sleeve {
                    let inner = min(1,max(0,0.65-c*sleeve.sign))
                    let cap = min(1,max(0,(y+0.11)/0.14))
                    let shared = simd_normalize(Point(sleeve.sign*0.46,0.55+cap*0.6,s*1.5))
                    let blend = inner*cap*0.93
                    normal = simd_normalize(normal*(1-blend)+shared*blend)
                }
                normals.append(SCNVector3(normal))
                if row > 0 && i < n {
                    let v = Int32(row*stride+i), u = Int32(row*stride+(i+1)%stride), k = Int32(stride)
                    indices += [v-k,v,u,u,u-k,v-k]
                }
            }
        }
        if let sleeve {
            let origin = sleeve.arm.simdPosition
            for i in vertices.indices {
                vertices[i] = SCNVector3(SIMD3<Float>(vertices[i])+origin)
            }
        }
        let top = Int32((rings.count-1)*stride)
        for i in 1..<Int32(n-1) {
            indices += [0,i,i+1,top,top+i+1,top+i]
        }
        var sources = [SCNGeometrySource(vertices:vertices),SCNGeometrySource(normals:normals)]
        if texture != nil { sources.append(SCNGeometrySource(textureCoordinates:uv)) }
        let mesh = SCNGeometry(sources:sources,
                               elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
        let node = attach(mesh,color,parent)
        if flexibleHem || sleeve != nil || sides.contains(where: { $0.socket === parent }) {
            let material = mesh.firstMaterial
            material?.lightingModel = .lambert
            material?.diffuse.intensity = 0.83
            material?.emission.contents = color
            material?.emission.intensity = 0.16
        }
        if let sleeve {
            let arm = sleeve.arm, elbow = sleeve.elbow
            var weights = [Float](), bones = [UInt16]()
            for v in vertices {
                let y = Float(v.y)-arm.simdPosition.y
                let t = max(0,min(1,(elbow.simdPosition.y-y)/0.116+0.5))
                let lower = t*t*(3-2*t)
                let shoulder = max(0,min(1,(y+0.065)/0.105))
                let inner = max(0,min(1,0.5-(Float(v.x)-arm.simdPosition.x)*sleeve.sign*7))
                let anchor = shoulder*shoulder*(0.38+0.57*inner)
                let r = min(1,max(0,(y+0.115)/0.145))
                let cap = r*r*(3-2*r)
                let shared = (1-anchor-lower)*cap*0.78
                weights += [anchor,1-anchor-lower-shared,lower,shared]
                bones += [0,1,2,3]
            }
            let ws = SCNGeometrySource(data:weights.withUnsafeBytes { Data($0) },semantic:.boneWeights,
                vectorCount:vertices.count,usesFloatComponents:true,componentsPerVector:4,
                bytesPerComponent:4,dataOffset:0,dataStride:16)
            let ids = SCNGeometrySource(data:bones.withUnsafeBytes { Data($0) },semantic:.boneIndices,
                vectorCount:vertices.count,usesFloatComponents:false,componentsPerVector:4,
                bytesPerComponent:2,dataOffset:0,dataStride:8)
            let inverse = [matrix_identity_float4x4,arm.simdTransform.inverse,
                           (arm.simdTransform*elbow.simdTransform).inverse,sleeve.cap.simdTransform.inverse]
            node.name = "Continuous sleeve"
            node.skinner = SCNSkinner(baseGeometry:mesh,bones:[spine,arm,elbow,sleeve.cap],
                boneInverseBindTransforms:inverse.map { NSValue(scnMatrix4:SCNMatrix4($0)) },
                boneWeights:ws,boneIndices:ids)
        }
        if flexibleHem {
            let morph = SCNMorpher()
            morph.calculationMode = .additive
            morph.targets = (0..<5).map { channel in
                let offsets = vertices.map { vertex -> SCNVector3 in
                    if channel >= 3 {
                        // Carry the shirt yoke over the socket without moving
                        // the collar or the opposite shoulder.
                        let sign:Float = channel == 3 ? -1 : 1
                        let lateral = max(0,min(1,(Float(vertex.x)*sign-0.054)/0.112))
                        let height = max(0,min(1,(Float(vertex.y)-0.228)/0.158))
                        let w = lateral*lateral*(3-2*lateral)*height*height*(3-2*height)
                        return SCNVector3(Point(sign*0.026,0.041,Float(vertex.z)*0.11)*w)
                    }
                    let free = max(0,min(1,(0.025-vertex.y)/0.141))
                    var delta = Point.zero
                    let drape = Float(free*free)
                    delta[channel] = drape*0.012
                    if channel == 0 {
                        delta.y = -Float(vertex.x)*drape*0.046
                    } else if channel == 2 {
                        delta.x = Float(vertex.z)*drape*0.039
                    }
                    return SCNVector3(delta)
                }
                // Match the base source layout when SceneKit switches to
                // morphed buffers. Only position changes, never normals or UVs.
                var deltas = [SCNGeometrySource(vertices:offsets),
                              SCNGeometrySource(normals:Array(repeating:SCNVector3Zero,count:vertices.count))]
                if texture != nil {
                    deltas.append(SCNGeometrySource(textureCoordinates:Array(repeating:CGPoint.zero,count:uv.count)))
                }
                return SCNGeometry(sources:deltas,elements:mesh.elements)
            }
            node.morpher = morph
            shirtMorph = morph
        }
        if let texture {
            node.name = "Reconstructed torso"
            mesh.firstMaterial?.diffuse.contents = NSImage(cgImage:texture,size:.zero)
        }
    }

    func inspect(wireframe: Bool, bones: Bool) {
        surfaces.forEach { $0.fillMode = wireframe ? .lines : .fill }
        guides.forEach { $0.isHidden = !bones }
    }

    func pose(time: Double, walk: Double, wave: Bool, jump:Double? = nil, elapsed:Double? = nil,
              pivot:Float = 0, landing:Float = 0, capture:PortraitFrame? = nil) {
        let interval = elapsed ?? (time-(previousTime ?? time))
        let rewound = time < (previousTime ?? time)
        previousTime = time
        let dt = Float(min(0.2,max(0,interval)))
        let jumpPose = PortraitJump(seconds:jump ?? 0)
        let bend = jumpPose.compression+landing
        let air = jumpPose.tuck
        let rise = jumpPose.height
        let target: Float = wave ? 1 : 0
        waveAmount += (target-waveAmount)*min(1,Float(max(0,interval))*8)
        if time == 0 && wave { waveAmount = 1 }
        let t = Float(time.truncatingRemainder(dividingBy:1000))
        let amount = Float(max(0,min(1,walk)))
        let phase = t*2*Float.pi
        let breath = sin(t*2.2)
        let hipY = 0.94 - amount*(0.028 + 0.018*cos(phase*2-0.21)) - bend + rise
        let lean = bend*1.85 + air*0.063
        pelvis.simdPosition = [0.029*sin(phase-0.13)*amount,hipY,0]
        spine.simdEulerAngles = [lean+amount*0.049+breath*0.009,0.112*cos(phase-0.12)*amount,-0.039*amount*sin(phase-0.23)]
        neck.simdEulerAngles = [-lean*0.68-0.04*amount,-0.092*cos(phase-0.18)*amount+0.065*sin(t*0.76)+0.025*sin(t*1.71),0.015*sin(t)+0.012*amount*sin(phase)]
        for s in sides {
            let cycle = t + (s.sign > 0 ? 0 : 0.5)
            let f = cycle-floor(cycle)
            // Constant stance velocity cancels the 1.12 m/s forward motion.
            // A smoothstep return keeps swing and stance velocities continuous.
            let u = max(0,(f-0.56)/0.44)
            let z = amount*1.12*(0.28-f+u*u*(3-2*u))
            // Heel clears early, followed by a gentler descent onto the ground.
            let swingHeight = pow(sin(Float.pi*u),2)*(1+0.14*sin(2*Float.pi*u))
            let turnStep = max(0,s.sign*sin(2*Float.pi*pivot))
            let lift = amount*0.108*swingHeight + rise + 0.098*air + 0.052*turnStep*turnStep
            // Drop the toe just after push-off, lift it for heel strike.
            let roll = amount*(0.36*sin(2*Float.pi*u)+0.07)*swingHeight + air*0.24
            let drop = hipY-0.09-lift
            let lateral = -pelvis.simdPosition.x
            let vertical = hypot(drop,lateral)
            let flex = acos(min(1,hypot(vertical,z)/(2*leg)))
            let pitch = -atan2(z,vertical)-flex
            s.thigh.simdOrientation = simd_quatf(angle:atan2(lateral,drop),axis:[0,0,1]) *
                simd_quatf(angle:pitch,axis:[1,0,0])
            s.knee.simdEulerAngles.x = 2*flex
            s.ankle.simdOrientation = simd_inverse(s.thigh.simdOrientation*s.knee.simdOrientation)
            s.ankle.simdOrientation *= simd_quatf(angle:roll,axis:[1,0,0])
            s.shadow.simdPosition = [s.sign*0.089,0.001,z+0.055]
            s.shadow.opacity = CGFloat(0.12+0.76*exp(-lift*10))
            s.shadow.simdScale = SIMD3(repeating:1+lift*1.6)
            let swing = s.sign*amount*cos(phase-0.19)
            let trailing = s.sign*amount*cos(phase-0.52)
            s.arm.simdEulerAngles = [0.135+0.335*swing+0.013*breath+bend*3-air*1.1,0,s.sign*(0.103+0.028*amount)]
            s.elbow.simdEulerAngles = [-0.32+0.14*trailing-0.045*amount,0,0]
            let grip = capture?.grip[s.sign > 0 ? 0 : 1] ?? 0
            s.knuckles.simdEulerAngles.z = -s.sign*(0.14+grip*1.45)
            s.hand.simdEulerAngles = [0.07+0.085*trailing,0.07*s.sign,0.025*s.sign*sin(phase)*amount]
            if waveAmount > 0 && s.sign < 0 {
                let w = waveAmount*waveAmount*(3-2*waveAmount)
                func blend(_ node: SCNNode,_ target:Point) {
                    node.simdEulerAngles += (target-node.simdEulerAngles)*w
                }
                blend(s.arm,[-0.32,0,-1.26])
                blend(s.elbow,[-0.19,0,-1.76+0.19*sin(t*6)])
                blend(s.hand,[0,-1.36,0.27*sin(t*6+0.5)])
            }
        }
        let face = capture ?? PortraitFrame()
        let channels = [face.mouth.x,face.mouth.y,face.mouth.z,face.eyes.x,face.eyes.y]
        for (index,value) in channels.enumerated() {
            expression?.setWeight(CGFloat(value),forTargetAt:index)
        }
        if capture == nil || rewound || interval <= 0 || interval > 0.2 {
            plants.removeAll()
            previousFeet.removeAll()
        }
        if let capture { retarget(capture,dt:dt) }
        // A partial rotation across the deltoid avoids collapsing the
        // sleeve between two almost opposite bone orientations.
        for s in sides {
            let axis = s.arm.simdOrientation.act(Point(0,-1,0))
            let raise = max(0,min(1,(axis.y+0.48)/1.48))
            let lift = raise*raise*(3-2*raise)
            shirtMorph?.setWeight(CGFloat(lift),forTargetAt:s.sign < 0 ? 3 : 4)
            let shrug = Point(-s.sign*0.012,0.025,0)*raise
            s.arm.simdPosition = Point(s.arm.simdPosition.x,0.365+raise*0.025,0)
            s.cap.simdPosition = Point(s.arm.simdPosition.x,0.365,0)+shrug
            s.socket.simdPosition = s.arm.simdPosition+Point(-s.sign*0.009,0.010,0)
            s.socket.simdScale = Point(0.56,0.53,0.55)+Point(0.32,0.24,0.31)*sqrt(raise)
            s.cap.simdOrientation = simd_slerp(simd_quatf(real:1,imag:.zero),s.arm.simdOrientation,0.50+0.31*raise)
        }
        let anchor = neck.simdConvertPosition([0,0.14,0],to:root)
        let facing = neck.simdConvertVector([0,0,1],to:root)
        let forward = root.simdOrientation.act(Point(0,0,1))
        let yaw = atan2(simd_cross(previousRootForward,forward).y,simd_dot(previousRootForward,forward))
        previousRootForward = forward
        if rewound || interval <= 0 || interval > 0.2 {
            previousAnchor = anchor
            previousVelocity = .zero
            turnRate = 0
            turnAcceleration = 0
            hemLag = PortraitSpring()
            locks = PortraitSpring()
            fabric = PortraitSpring()
        } else {
            // Filter tracking noise before differentiating a second time.
            let raw = (anchor-previousAnchor)/max(0.001,dt)
            let velocity = previousVelocity+(raw-previousVelocity)*(1-exp(-32*dt))
            let accel = simd_clamp((velocity-previousVelocity)/max(dt,0.001),
                                   Point(repeating:-12),Point(repeating:12))
            previousAnchor = anchor
            previousVelocity = velocity
            // Gravity restores the free ends. Inertia makes them trail turns,
            // push-off and landings while the attachment points stay fixed.
            let drive = Point(-accel.x*0.004,-accel.y*0.0025,-accel.z*0.003)
            let spin = simd_clamp((facing-previousFacing)/dt,Point(repeating:-3),Point(repeating:3))
            let rate = min(7,max(-7,yaw/dt))
            let oldRate = turnRate
            turnRate += (rate-turnRate)*(1-exp(-21*dt))
            turnAcceleration += ((turnRate-oldRate)/dt-turnAcceleration)*(1-exp(-15*dt))
            let turn = Point(turnRate*0.004+spin.x*0.013-neck.simdEulerAngles.z*0.03,spin.y*0.006,-abs(spin.x)*0.003)
            locks.follow(drive+turn+Point(0,0,-0.012*amount),frequency:14,dt:dt)
            let sway = Point(-0.010*sin(phase-0.33),0,-0.015+0.007*cos(phase*2))
            fabric.follow(drive*0.58+sway*amount+Point(-turnRate*0.002,abs(turnRate)*0.001,0),frequency:19,dt:dt)
        }
        previousFacing = facing
        for i in 0..<3 {
            shirtMorph?.setWeight(CGFloat(fabric.offset[i]*18),forTargetAt:i)
        }
        // Keep long locks behind the collar during lateral motion.
        var tips = locks.offset
        tips.z = min(0.012,tips.z)
        tips.y = max(tips.y,-0.012+abs(tips.x)*0.4)
        let reset = rewound || interval <= 0 || interval > 0.2
        // Stay in head space. Approximate raised sleeves and the shoulder
        // line as capsules. The root scale on the desktop cancels out.
        var guards = [(Point,Point,Float)]()
        if let hair, !strands.isEmpty {
            for side in sides {
                let joint = side.arm.simdConvertPosition(.zero,to:hair)
                let arm = side.elbow.simdConvertPosition(.zero,to:hair)
                let collar = spine.simdConvertPosition([0.058*side.sign,0.406,0],to:hair)
                guards.append((collar,joint,0.068))
                guards.append((joint,arm,0.072))
            }
        }
        for (i,strand) in strands.enumerated() {
            // Independent inertia, length and damping response at each tip.
            let variation = sin(Float(i)*2.31)
            if reset { strandMotion[i] = PortraitSpring() }
            else {
                // Angular acceleration reverses before the spin finishes.
                // A lock lags at take-off, fans out, then overshoots at braking.
                let rest = rests[i]
                let radius = Point(rest.x,0,rest.z)
                let length = min(1.25,max(0.72,-rest.y/0.18))
                let lag = turnRate*0.022+max(-0.10,min(0.10,turnAcceleration*0.003))
                let tangent = Point(-rest.z,0,rest.x)*lag
                let outward = radius*(turnRate*turnRate*0.004)
                let swing = (outward+tangent)*length
                var target = tips*(1+variation*0.22)+locks.velocity*(0.009*variation)+swing
                target.y += min(0.024,simd_length_squared(target)/0.38)
                strandMotion[i].follow(target,frequency:(18+4*variation)/sqrt(length),dt:dt)
            }
            var offset = strandMotion[i].offset
            offset.z = min(0.012,offset.z)
            offset.y = max(-0.012+abs(offset.x)*0.4,offset.y)
            var end = rests[i]+offset
            for (a,b,radius) in guards {
                let axis = b-a
                let t = min(1,max(0,simd_dot(end-a,axis)/max(0.0001,simd_length_squared(axis))))
                let radial = end-(a+t*axis)
                let distance = simd_length(radial)
                if distance < radius {
                    let normal = distance > 0.0001 ? radial/distance : Point(0,0,-1)
                    end += normal*(radius-distance)
                    let inward = min(0,simd_dot(strandMotion[i].velocity,normal))
                    strandMotion[i].velocity -= inward*normal
                }
            }
            strand.simdPosition = end
        }
        if wearsDress {
            // Sample both leg segments after pose correction. Contacts follow
            // the panel actually occupied, even when the legs cross.
            var needed = [Float](repeating:0,count:8)
            for side in sides {
                let hip = side.thigh.simdConvertPosition(.zero,to:dress)
                let knee = side.knee.simdConvertPosition(.zero,to:dress)
                let ankle = side.ankle.simdConvertPosition(.zero,to:dress)
                for j in 1...12 {
                    let t = Float(j)/6
                    let legPoint = j <= 6 ? hip+(knee-hip)*t : knee+(ankle-knee)*(t-1)
                    if legPoint.y < -0.40 { continue }
                    let free = max(0,min(1,(0.082-legPoint.y)/0.4))
                    let p = legPoint-fabric.offset*free*free
                    let edge = 0.127+0.124*free+0.035*sin(.pi*free)
                    let outer = 0.166+0.118*free+0.013*sin(.pi*free)
                    let radius:Float = j <= 6 ? 0.084 : 0.065
                    for k in 0...1 {
                        let sign:Float = k == 0 ? -1 : 1
                        let overlap = min(1,max(0,0.72+sign*p.x*7))
                        let front = max(0,p.z+radius-edge,0.15*p.z)
                        needed[k] = max(needed[k],overlap*front/0.16)
                        needed[k+2] = max(needed[k+2],overlap*(radius-p.z-edge)/0.16)
                        needed[k+4] = max(needed[k+4],(sign*p.x+radius-outer)/0.16)
                        let high = min(1,max(0,(legPoint.y+0.32)/0.29))
                        needed[k+6] = max(needed[k+6],overlap*high*max(0,p.z-0.11)/0.21)
                    }
                }
            }
            // Neighbouring panels share their centre vertices. Limit the
            // combined displacement when a knee passes across the midline.
            let liftSum = max(1,needed[6]+needed[7])
            for k in 0...1 { needed[6+k] /= liftSum }
            // Keep thigh support immediate. Let only the free edge lag
            // behind and rebound when the knee drops.
            let support = Point(needed[6],needed[7],0)
            if reset { hemLag = PortraitSpring(offset:support) }
            else { hemLag.follow(support,frequency:17,dt:dt) }
            for k in 0...1 {
                let lag = min(0.65,max(-0.5,hemLag.offset[k]-support[k]))
                dress.morpher?.setWeight(CGFloat(lag),forTargetAt:11+k)
            }
            for i in needed.indices {
                let release = reset ? 0 : clearance[i]*exp(-(i >= 6 ? 10 : 14)*dt)
                clearance[i] = max(release,min(1.32,needed[i]))
                dress.morpher?.setWeight(CGFloat(clearance[i]),forTargetAt:i+3)
            }
        } else if clearance.contains(where:{ $0 > 0 }) {
            clearance = [Float](repeating:0,count:8)
            hemLag = PortraitSpring()
        }
        for (node,delta) in [(hair,tips),(Optional(dress),fabric.offset)] {
            node?.morpher?.setWeight(CGFloat(delta.x/0.045),forTargetAt:0)
            node?.morpher?.setWeight(CGFloat(delta.z/0.055),forTargetAt:1)
            node?.morpher?.setWeight(CGFloat(delta.y/0.04),forTargetAt:2)
        }
    }

    /// Map directions, never the source limb lengths. All joints stay in the
    /// portrait skeleton and the lowest shoe defines the support plane.
    private func retarget(_ frame:PortraitFrame,dt:Float) {
        typealias J = PortraitFrame.Joint
        let points = frame.joints
        func direction(_ a:J,_ b:J) -> Point? {
            guard let p = points[a], let q = points[b], simd_distance(p,q) > 0.025 else { return nil }
            return simd_normalize(q-p)
        }
        func aim(_ node:SCNNode,_ a:J,_ b:J) {
            guard let d = direction(a,b), let parent = node.parent else { return }
            let inverse = simd_inverse(parent.simdConvertTransform(matrix_identity_float4x4,to:root))
            let local = inverse*SIMD4<Float>(d,0)
            let target = simd_normalize(Point(local.x,local.y,local.z))
            node.simdOrientation = simd_quatf(from:Point(0,-1,0),to:target)
        }
        if let up = direction(.root,.centerShoulder), let across = direction(.rightShoulder,.leftShoulder) {
            let forward = simd_cross(across,up)
            if simd_length(forward) > 0.1 {
                let z = simd_normalize(forward)
                spine.simdOrientation = simd_quatf(simd_float3x3(columns:(simd_cross(up,z),up,z)))
            }
        }
        if frame.eyes.z > 0.1 {
            neck.simdOrientation = simd_inverse(spine.simdOrientation)
            let a = simd_clamp(frame.head,Point(repeating:-0.85),Point(repeating:0.85))
            neck.simdOrientation *= simd_quatf(angle:a.y,axis:[0,1,0])*simd_quatf(angle:a.x,axis:[1,0,0])*simd_quatf(angle:a.z,axis:[0,0,1])
        } else if let up = direction(.centerShoulder,.centerHead) {
            neck.simdOrientation = simd_inverse(spine.simdOrientation)*simd_quatf(from:axis,to:up)
        }
        for s in sides {
            let left = s.sign > 0
            let elbow:J = left ? .leftElbow : .rightElbow
            let knee:J = left ? .leftKnee : .rightKnee
            aim(s.arm,left ? .leftShoulder : .rightShoulder,elbow)
            aim(s.elbow,elbow,left ? .leftWrist : .rightWrist)
            aim(s.thigh,left ? .leftHip : .rightHip,knee)
            aim(s.knee,knee,left ? .leftAnkle : .rightAnkle)
            s.ankle.simdOrientation = simd_inverse(s.thigh.simdOrientation*s.knee.simdOrientation)
        }
        let lowest = sides.map { $0.ankle.simdConvertPosition(.zero,to:root).y }.min() ?? 0.09
        pelvis.simdPosition.y += 0.09-lowest+frame.travel.y
        pelvis.simdPosition.x = frame.travel.x
        for s in sides {
            var p = s.ankle.simdConvertPosition(.zero,to:root)
            let key:J = s.sign > 0 ? .leftAnkle : .rightAnkle
            let speed = simd_distance(p,previousFeet[s.sign] ?? p)/max(dt,0.001)
            if frame.joints[key] == nil || p.y > 0.125 || simd_distance(p,plants[s.sign] ?? p) > 0.075 {
                plants[s.sign] = nil
            } else if plants[s.sign] == nil && speed < 0.18 && p.y < 0.103 {
                plants[s.sign] = Point(p.x,0.09,p.z)
            }
            previousFeet[s.sign] = p
            if let target = plants[s.sign] {
                // Two equal bones intersect on a circle. Preserve the measured knee plane.
                let hip = s.thigh.simdConvertPosition(.zero,to:root)
                let delta = target-hip
                let length = simd_length(delta)
                if length > 0.1 && length <= leg*2 {
                    let line = delta/length
                    let knee = s.knee.simdConvertPosition(.zero,to:root)-hip
                    let bend = knee-line*simd_dot(knee,line)
                    let pole = simd_length(bend) > 0.01 ? bend : Point(0,0,1)-line*line.z
                    if simd_length(pole) > 0.001 {
                        let upper = delta*0.5+simd_normalize(pole)*sqrt(max(0,leg*leg-length*length*0.25))
                        s.thigh.simdOrientation = simd_quatf(from:-axis,to:simd_normalize(upper))
                        let lower = simd_quatf(from:-axis,to:simd_normalize(delta-upper))
                        s.knee.simdOrientation = s.thigh.simdOrientation.inverse*lower
                        s.ankle.simdOrientation = lower.inverse
                        p = target
                    }
                } else { plants[s.sign] = nil }
            }
            let lift = max(0,p.y-0.09)
            // Drop the shadow directly below the ankle. Fade it at the rim
            // of the studio floor instead of projecting into empty space.
            s.shadow.simdPosition = [p.x,0.001,p.z+0.055]
            let edge = max(0,min(1,(0.68-hypot(p.x,p.z+0.055))/0.12))
            s.shadow.opacity = CGFloat((0.09+0.77*exp(-lift*11))*edge)
            s.shadow.simdScale = [1+lift*1.8,1,1+lift*1.2]
        }
    }
}
