import SceneKit
import AppKit

/// Displacements are metres in the character's local frame. Integrate in
/// small steps so a late display frame doesn't destabilise a loose hem.
struct PortraitSpring {
    var offset = SIMD3<Float>.zero
    var velocity = SIMD3<Float>.zero

    mutating func follow(_ target: SIMD3<Float>, frequency: Float, dt: Float) {
        guard dt > 0 else { return }
        let count = max(1,Int(ceil(dt*120)))
        let h = dt/Float(count)
        for _ in 0..<count {
            velocity += (target-offset)*(frequency*frequency*h)
            velocity *= exp(-1.24*frequency*h)
            offset += velocity*h
        }
    }
}

struct PortraitJump {
    static let gravity = 9.81
    static let duration = 0.48
    let height, compression, tuck: Float

    init(seconds: Double) {
        let t = seconds.truncatingRemainder(dividingBy:2.1)
        let air = t-0.38
        height = Float(max(0,0.5*Self.gravity*air*(Self.duration-air)))
        tuck = Float(max(0,min(1,4*air*(Self.duration-air)/(Self.duration*Self.duration))))
        func pulse(_ progress:Double) -> Float {
            guard progress > 0 && progress < 1 else { return 0 }
            return Float(pow(sin(progress * .pi),2))
        }
        compression = 0.145*pulse(t/0.38)+0.128*pulse((air-Self.duration)/0.32)
    }
}

enum PortraitFabric {
    /// Generate targets once. The renderer blends them per vertex, with a
    /// fixed scalp or waistband and progressively more travel at the tips.
    static func bind(_ node: SCNNode, vertices:[SCNVector3], hair:Bool, columns:Int = 0) {
        guard let mesh = node.geometry else { return }
        let morph = SCNMorpher()
        morph.calculationMode = .additive
        morph.unifiesNormals = hair
        // Precompute the change in surface direction for each skirt shape.
        // Centre differences span adjacent pleats and wrap at the rear seam.
        func direction(_ positions:[SCNVector3],_ index:Int) -> SIMD3<Float> {
            let row = index/columns, col = index%columns
            let left = row*columns+(col+columns-1)%columns
            let right = row*columns+(col+1)%columns
            let above = max(0,row-1)*columns+col
            let below = min(positions.count/columns-1,row+1)*columns+col
            let vertical = SIMD3<Float>(positions[below])-SIMD3<Float>(positions[above])
            let across = SIMD3<Float>(positions[right])-SIMD3<Float>(positions[left])
            let n = simd_cross(vertical,across)
            return n/max(0.000001,simd_length(n))
        }
        let base = columns > 0 ? vertices.indices.map { direction(vertices,$0) } : []
        morph.targets = (0..<(hair ? 3 : 13)).map { channel in
            let points = vertices.map { v -> SCNVector3 in
                var p = SIMD3<Float>(v)
                let t = hair ? (0.062-p.y)/0.24 : (0.082-p.y)/0.40
                let free = min(1,max(0,t))
                // Let loose strands and alternating pleats trail with different amplitudes.
                let azimuth = atan2(p.x,p.z)
                let variation:Float = hair ? 0.16 : 0.09
                let weight = free*free*(1+variation*sin(azimuth*(hair ? 8 : 12)+free*1.8))
                switch channel {
                case 0: p.x += weight*0.045
                    p.z -= weight*p.x*(hair ? 0.16 : 0.095)
                case 1: p.z += weight*0.055
                    p.y -= weight*p.z*0.05
                case 2:
                    p.y += weight*0.04
                    p.x += weight*p.x*0.08
                case 11,12:
                    let side:Float = channel == 11 ? -1 : 1
                    let front = max(0,min(1,0.62+p.z*3))
                    let near = max(0,min(1,0.68+side*p.x*3.5))
                    let loose = free*free*free*front*near
                    p.y += loose*(0.052+0.009*sin(azimuth*12))
                    p.z += loose*0.022
                    p.x += loose*side*0.013
                case 9,10:
                    // A high or crossing thigh carries the hem up as well as out.
                    let side:Float = channel == 9 ? -1 : 1
                    let near = min(1,max(0,1.10+side*p.x*4.8))
                    let front = min(1,max(0,0.42+p.z*4))
                    let wrap = near*front
                    // Carry the middle rings above the thigh, then let the
                    // bottom edge fall down past the knee. Pin the waist.
                    let arc = sin(Float.pi*free)
                    let edge = free*free*free
                    let pleat = sin(azimuth*12+free*1.4)
                    p.y += wrap*(0.316*free+0.05*arc-0.123*pow(free,5)+0.012*edge*pleat)
                    p.z += wrap*(0.133*arc+0.032*free+0.015*edge*pleat)
                    p.x += side*wrap*free*0.014
                case 5,6,7,8:
                    let side:Float = channel.isMultiple(of:2) ? 1 : -1
                    let reach = channel < 7 ? -p.z : p.x*side
                    let near = min(1,max(0,0.5+side*p.x*5))
                    let contact = free*free*near*min(1,max(0,reach*7))
                    if channel < 7 { p.z -= 0.16*contact }
                    else { p.x += side*0.16*contact }
                    p.y += contact*0.035
                default:
                    let side: Float = channel == 3 ? -1 : 1
                    let nearLeg = min(1,max(0,0.5+side*p.x*4.5))
                    // The front drapes over the thigh. The back stays near
                    // the seat instead of translating through the legs.
                    let front = min(1,max(0,0.5+p.z*4))
                    p.z += nearLeg*free*free*0.16*front
                    p.x += side*nearLeg*weight*0.024*front
                    p.y += nearLeg*weight*0.042
                }
                // Additive targets store offsets. A pinned vertex is zero.
                return SCNVector3(p-SIMD3<Float>(v))
            }
            var sources = [SCNGeometrySource(vertices:points)]
            if !mesh.sources(for:.normal).isEmpty {
                var changes = Array(repeating:SCNVector3Zero,count:points.count)
                if !base.isEmpty && channel >= 3 {
                    let posed = vertices.indices.map { SCNVector3(SIMD3<Float>(vertices[$0])+SIMD3<Float>(points[$0])) }
                    for index in columns..<points.count {
                        changes[index] = SCNVector3((direction(posed,index)-base[index])*0.55)
                    }
                }
                sources.append(SCNGeometrySource(normals:changes))
            }
            if !mesh.sources(for:.texcoord).isEmpty {
                sources.append(SCNGeometrySource(textureCoordinates:Array(repeating:CGPoint.zero,count:points.count)))
            }
            return SCNGeometry(sources:sources,elements:mesh.elements)
        }
        node.morpher = morph
    }

    static func skirt(_ color:NSColor) -> SCNNode {
        let count = 72
        var vertices = [SCNVector3](), normals = [SCNVector3](), indices = [Int32]()
        for j in 0...24 {
            let t = CGFloat(j)/24
            for i in 0..<count {
                let a = 2*CGFloat.pi*CGFloat(i)/CGFloat(count)
                let folds = (0.013*sin(a*12)+0.004*cos(a*7))*t
                let x = (0.166+0.118*t+0.013*sin(.pi*t)+folds)*sin(a)
                let y = 0.082-0.40*t+0.006*t*t*sin(a*5)
                let z = (0.127+0.124*t+0.035*sin(.pi*t)+folds)*cos(a)
                vertices.append(SCNVector3(x,y,z))
                let slope = 0.32*t*cos(12*a)
                normals.append(SCNVector3(sin(a)-slope*cos(a),0.25,cos(a)+slope*sin(a)))
                if j > 0 {
                    let k = Int32(j*count+i), next = Int32(j*count+(i+1)%count), n = Int32(count)
                    indices += [k-n,k,next,k-n,next,next-n]
                }
            }
        }
        let geometry = SCNGeometry(sources:[.init(vertices:vertices),.init(normals:normals)],
                                  elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
        let material = SCNMaterial()
        material.diffuse.contents = color
        material.isDoubleSided = true
        geometry.materials = [material]
        let node = SCNNode(geometry:geometry)
        node.name = "Dress"
        bind(node,vertices:vertices,hair:false,columns:count)
        return node
    }

    static let shadowMap: CGImage? = {
        guard let context = CGContext(data:nil,width:128,height:128,bitsPerComponent:8,bytesPerRow:0,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
              let gradient = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),
                  colors:[CGColor(gray:0,alpha:0.88),CGColor(gray:0,alpha:0.45),CGColor(gray:0,alpha:0)] as CFArray,
                  locations:[0,0.52,1]) else { return nil }
        let center = CGPoint(x:64,y:64)
        context.drawRadialGradient(gradient,startCenter:center,startRadius:0,endCenter:center,endRadius:64,options:[])
        return context.makeImage()
    }()

    static func shadow() -> SCNNode {
        let plane = SCNPlane(width:0.22,height:0.43)
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = shadowMap
        material.writesToDepthBuffer = false
        plane.materials = [material]
        let node = SCNNode(geometry:plane)
        node.eulerAngles.x = -.pi/2
        node.name = "Contact shadow"
        node.castsShadow = false
        return node
    }
}

/// A single skinned mesh for fine flyaways. Every strip has its own
/// tip control, with a quadratic falloff back to a stationary root.
enum PortraitStrands {
    static func attach(to hair:SCNNode, shell:[SCNVector3], texture:[CGPoint], columns:Int, rows:Int) {
        var vertices = [SCNVector3](), normals = [SCNVector3](), triangles = [Int32]()
        var weights = [Float](), indices = [UInt16]()
        var uv = [CGPoint]()
        var bones = [hair]
        for i in 0..<28 {
            let bone = SCNNode()
            bone.name = "Hair tip"
            hair.addChildNode(bone)
            bones.append(bone)
            let col = columns/5 + i*(3*columns/5)/27
            let angle = Float(col)*2*Float.pi/Float(columns)
            let out = SIMD3<Float>(sin(angle),0,cos(angle))
            let tangent = SIMD3<Float>(out.z,0,-out.x)
            let length = 0.008+0.008*sin(Float(i)*2.31)
            for j in 0...12 {
                let t = Float(j)/12
                let row = rows/2 + j*(rows-rows/2)/12
                let center = SIMD3<Float>(shell[row*(columns+1)+col])
                let curl = 0.002*sin(5*t+Float(i))
                let p = center+out*(0.001+t*t*0.006)+tangent*curl-SIMD3<Float>(0,t*t*length,0)
                if j == 12 { bone.simdPosition = p }
                let halfWidth = 0.0016*(1-0.89*t)
                let k = Int32(vertices.count)
                for side:Float in [-1,1] {
                    vertices.append(SCNVector3(p+tangent*(side*halfWidth)))
                    normals.append(SCNVector3(out))
                    uv.append(texture[row*(columns+1)+col])
                    weights += [1-t*t,t*t,0,0]
                    indices += [0,UInt16(i+1),0,0]
                }
                if j > 0 { triangles += [k-2,k,k-1,k-1,k,k+1] }
            }
        }
        let geometry = SCNGeometry(sources:[SCNGeometrySource(vertices:vertices),SCNGeometrySource(normals:normals),
            SCNGeometrySource(textureCoordinates:uv)],elements:[SCNGeometryElement(indices:triangles,primitiveType:.triangles)])
        geometry.materials = hair.geometry?.materials ?? []
        let node = SCNNode(geometry:geometry)
        let w = SCNGeometrySource(data:weights.withUnsafeBytes { Data($0) },semantic:.boneWeights,
            vectorCount:vertices.count,usesFloatComponents:true,componentsPerVector:4,bytesPerComponent:4,dataOffset:0,dataStride:16)
        let ids = SCNGeometrySource(data:indices.withUnsafeBytes { Data($0) },semantic:.boneIndices,
            vectorCount:vertices.count,usesFloatComponents:false,componentsPerVector:4,bytesPerComponent:2,dataOffset:0,dataStride:8)
        node.skinner = SCNSkinner(baseGeometry:geometry,bones:bones,
            boneInverseBindTransforms:bones.map { NSValue(scnMatrix4:SCNMatrix4($0.simdTransform.inverse)) },
            boneWeights:w,boneIndices:ids)
        node.name = "Flyaways"
        hair.addChildNode(node)
    }
}
