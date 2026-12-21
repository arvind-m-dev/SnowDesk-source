import SceneKit
import simd

typealias V3 = SIMD3<Float>

/// Procedural meshes in cat-local units. X runs along the spine, Y up, Z toward the viewer.
enum FelineMesh {
    static func paint(_ hex: Int, gloss: CGFloat = 0.05) -> SCNMaterial {
        let m = SCNMaterial()
        let color = NSColor(srgbRed: CGFloat((hex >> 16) & 255)/255,
                            green: CGFloat((hex >> 8) & 255)/255, blue: CGFloat(hex & 255)/255, alpha: 1)
        m.diffuse.contents = color
        m.lightingModel = .blinn
        m.specular.contents = NSColor(white: gloss, alpha: 1)
        m.shininess = 0.42
        m.isDoubleSided = true
        return m
    }

    struct Mesh {
        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var triangles: [Int32] = []

        mutating func vertex(_ p: V3, _ n: V3) {
            vertices.append(SCNVector3(p))
            normals.append(SCNVector3(n))
        }

        func geometry(_ material: SCNMaterial) -> SCNGeometry {
            let g = SCNGeometry(sources: [.init(vertices: vertices), .init(normals: normals)],
                                elements: [SCNGeometryElement(indices: triangles, primitiveType: .triangles)])
            g.materials = [material]
            return g
        }
    }

    /// A swept tube with tapered, elliptical sections. The cross section follows the bend.
    static func sweep(_ sections: [(V3, Float, Float)], _ material: SCNMaterial, sides: Int = 14) -> SCNGeometry {
        var m = Mesh()
        var axis = V3(0, 0, 1)
        for (k, section) in sections.enumerated() {
            let d = simd_normalize(sections[min(k+1,sections.count-1)].0 - sections[max(0,k-1)].0)
            if abs(simd_dot(axis, d)) > 0.98 { axis = V3(0,1,0) }
            let u = simd_normalize(simd_cross(d, axis))
            axis = simd_cross(u, d)
            for j in 0..<sides {
                let a = Float(j) * 2 * .pi / Float(sides)
                let x = u * cos(a), z = axis * sin(a)
                m.vertex(section.0 + x * section.1 + z * section.2, simd_normalize(x / section.1 + z / section.2))
                if k > 0 {
                    let v = Int32(k * sides + j), w = Int32(k * sides + (j+1)%sides), n = Int32(sides)
                    m.triangles += [v-n, v, w, v-n, w, w-n]
                }
            }
        }
        return m.geometry(material)
    }

    /// Short tapered guard hairs grow from a dense dark undercoat. A fixed seed keeps them stable.
    static func fur(_ radii: V3, count: Int, length: Float, color: SCNMaterial, flow: V3) -> SCNGeometry {
        var mesh = Mesh()
        var seed: UInt32 = 731
        func rand() -> Float {
            seed = seed &* 1664525 &+ 1013904223
            return Float(seed >> 8) / 16777216
        }
        for i in 0..<count {
            let y = 2 * rand() - 1, phi = 2 * Float.pi * rand()
            let r = sqrt(1-y*y)
            let v = V3(r*cos(phi), y, r*sin(phi))
            let n = simd_normalize(v / radii)
            let tangent = flow - simd_dot(flow, n) * n
            let jitter = V3(rand()-0.5, rand()-0.5, rand()-0.5)
            let side = simd_normalize(simd_cross(n, jitter)) * (0.002 + rand() * 0.006)
            let base = v * radii - n * 0.003
            let tip = base + (n * 0.63 + tangent + jitter * 0.55) * length * (0.45 + rand())
            let normal = simd_normalize(n + jitter * 0.12)
            mesh.vertex(base-side, normal)
            mesh.vertex(base+side, normal)
            mesh.vertex(tip, n)
            let j = Int32(i * 3)
            let front = simd_dot(simd_cross(side,tip-base),n) >= 0
            mesh.triangles += front ? [j,j+1,j+2] : [j,j+2,j+1]
        }
        return mesh.geometry(color)
    }

    /// One continuous tapered skin follows the 17 caudal joints. Rings and
    /// guard hairs share skin weights so the markings bend with the tail.
    static func tail(on body: SCNNode, bones: [SCNNode], base: SCNMaterial, fur: SCNMaterial,
                     stripe: SCNMaterial?, tip: SCNMaterial?) {
        let step: Float = 0.082
        var shell = Mesh(), hairs = Mesh()
        var groups = [[Int32]](repeating:[],count:3)
        let sides = 12, rings = bones.count*3
        for i in 0...rings {
            let u = Float(i)/Float(rings)
            let x = -Float(bones.count)*step*u
            let r = (0.102-0.043*u) * sqrt(max(0.001,1-pow(u,38)))
            let group = u > 0.88 && tip != nil ? 2 : (stripe != nil && (i/3)%4 == 2 ? 1 : 0)
            for j in 0..<sides {
                let angle = Float(j)*2 * .pi/Float(sides)
                let n = V3(0,cos(angle),sin(angle))
                let p = V3(x,0,0) + n*r
                shell.vertex(p,simd_normalize(n + V3(-pow(u,36),0,0)))
                if i > 0 {
                    let v = Int32(i*sides+j), w = Int32(i*sides+(j+1)%sides), k = Int32(sides)
                    groups[group] += [v-k,v,w,w,w-k,v-k]
                }
                let side = V3(0,-n.z,n.y)*0.009
                let a = Int32(hairs.vertices.count)
                hairs.vertex(p-side,n)
                hairs.vertex(p+side,n)
                hairs.vertex(p + n*0.021 + V3(-0.042,0,0),n)
                hairs.triangles += [a,a+1,a+2]
            }
        }
        let used = groups.indices.filter { !groups[$0].isEmpty }
        let geo = SCNGeometry(sources:[.init(vertices:shell.vertices),.init(normals:shell.normals)],
                              elements:used.map { SCNGeometryElement(indices:groups[$0],primitiveType:.triangles) })
        geo.materials = used.map { [base,stripe ?? base,tip ?? base][$0] }
        let inverse = bones.indices.map { index in
            NSValue(scnMatrix4:SCNMatrix4MakeTranslation(CGFloat(index)*CGFloat(step),0,0))
        }
        for node in [body.part(geo),body.part(hairs.geometry(fur))] {
            bind(node,spine:bones,start:0,length:-Float(bones.count-1)*step,inverse:inverse)
        }
    }

    /// Smooth adjacent-bone weights bind the coat and torso to the same pelvis and rib cage.
    static func bind(_ node: SCNNode, spine: [SCNNode], start: Float = -0.43, length: Float = 0.89, inverse: [NSValue]? = nil) {
        guard let geometry = node.geometry, let source = geometry.sources(for: .vertex).first else { return }
        let xs: [Float] = source.data.withUnsafeBytes { data in
            (0..<source.vectorCount).map { i in
                let offset = source.dataOffset + source.dataStride*i
                if source.bytesPerComponent == 8 { return Float(data.loadUnaligned(fromByteOffset: offset, as: Double.self)) }
                return data.loadUnaligned(fromByteOffset: offset, as: Float.self)
            }
        }
        var weights: [Float] = []
        var indices: [UInt16] = []
        for x in xs {
            let scaled = max(0, min(1, (x-start)/length))*Float(spine.count-1)
            let lower = min(spine.count-2,Int(scaled))
            let u = scaled-Float(lower)
            let t = u*u*(3-2*u)
            weights += [1-t,t]
            indices += [UInt16(lower),UInt16(lower+1)]
        }
        let w = SCNGeometrySource(data: weights.withUnsafeBytes { Data($0) }, semantic: .boneWeights,
                                  vectorCount: xs.count, usesFloatComponents: true, componentsPerVector: 2,
                                  bytesPerComponent: 4, dataOffset: 0, dataStride: 8)
        let b = SCNGeometrySource(data: indices.withUnsafeBytes { Data($0) }, semantic: .boneIndices,
                                  vectorCount: xs.count, usesFloatComponents: false, componentsPerVector: 2,
                                  bytesPerComponent: 2, dataOffset: 0, dataStride: 4)
        let identity = NSValue(scnMatrix4: SCNMatrix4Identity)
        node.skinner = SCNSkinner(baseGeometry: geometry, bones: spine,
                                  boneInverseBindTransforms: inverse ?? Array(repeating: identity,count:spine.count), boneWeights: w, boneIndices: b)
    }
}

extension SCNNode {
    @discardableResult
    func part(_ geometry: SCNGeometry? = nil, at position: V3 = .zero) -> SCNNode {
        let child = SCNNode(geometry: geometry)
        child.simdPosition = position
        addChildNode(child)
        return child
    }

    @discardableResult
    func oval(_ p: V3, _ radii: V3, _ material: SCNMaterial, detail: Int = 16) -> SCNNode {
        let shape = SCNSphere(radius: 1)
        shape.segmentCount = detail
        shape.firstMaterial = material
        let n = part(shape, at: p)
        n.simdScale = radii
        return n
    }
}

extension FelineMesh {
    /// Submit rigid ellipsoids of the same material together. The vertices use
    /// the local coordinates of their own joint, so even individual toes can
    /// articulate without issuing a draw call per toe. Hidden facial features
    /// and the smoothly weighted spine and tail stay separate.
    static func packVolumes(on body: SCNNode, joints: [SCNNode], toes: [SCNNode]) {
        struct Group {
            let material: SCNMaterial
            var mesh = Mesh()
            var indices: [UInt16] = []
            var bones: [SCNNode] = []

            mutating func append(_ volume: SCNNode, sphere: SCNSphere, joint: SCNNode) {
                if bones.last !== joint { bones.append(joint) }
                let index = UInt16(bones.count-1)
                let local = volume !== joint
                let radii = (local ? volume.simdScale : V3(repeating:1)) * Float(sphere.radius)
                let turn = local ? volume.simdOrientation : simd_quatf(angle:0,axis:V3(0,1,0))
                let center = local ? volume.simdPosition : .zero
                let n = min(24,max(8,sphere.segmentCount))
                for i in 0...n/2 {
                    let a = Float(i)*2*Float.pi/Float(n) - .pi/2
                    let base = Int32(mesh.vertices.count)
                    for j in 0..<n {
                        let b = Float(j)*2*Float.pi/Float(n)
                        let v = V3(sin(a),cos(a)*cos(b),cos(a)*sin(b))
                        mesh.vertex(center+turn.act(radii*v),simd_normalize(turn.act(v/radii)))
                        indices += [index,index]
                        if i > 0 {
                            let k = base+Int32(j), l = base+Int32((j+1)%n), step = Int32(n)
                            if i > 1 { mesh.triangles += [k-step,l-step,k] }
                            if i < n/2 { mesh.triangles += [k,l-step,l] }
                        }
                    }
                }
            }
        }
        var groups = [Group]()
        func add(_ volume: SCNNode, to joint: SCNNode) {
            guard let sphere = volume.geometry as? SCNSphere,
                  let material = sphere.firstMaterial else { return }
            if !groups.contains(where:{ $0.material === material }) { groups.append(Group(material:material)) }
            guard let index = groups.firstIndex(where:{ $0.material === material }) else { return }
            groups[index].append(volume,sphere:sphere,joint:joint)
            if volume === joint { volume.geometry = nil } else { volume.removeFromParentNode() }
        }
        for joint in joints {
            for volume in joint.childNodes where !toes.contains(volume) { add(volume,to:joint) }
        }
        for toe in toes { add(toe,to:toe) }
        for group in groups {
            let geometry = group.mesh.geometry(group.material)
            let count = group.mesh.vertices.count
            let weights = Array(repeating:SIMD2<Float>(1,0),count:count)
            let w = SCNGeometrySource(data:weights.withUnsafeBytes { Data($0) },semantic:.boneWeights,
                                      vectorCount:count,usesFloatComponents:true,componentsPerVector:2,
                                      bytesPerComponent:4,dataOffset:0,dataStride:8)
            let b = SCNGeometrySource(data:group.indices.withUnsafeBytes { Data($0) },semantic:.boneIndices,
                                      vectorCount:count,usesFloatComponents:false,componentsPerVector:2,
                                      bytesPerComponent:2,dataOffset:0,dataStride:4)
            let inverse = Array(repeating:NSValue(scnMatrix4:SCNMatrix4Identity),count:group.bones.count)
            let node = body.part(geometry)
            node.name = "joint volumes"
            node.skinner = SCNSkinner(baseGeometry:geometry,bones:group.bones,
                                      boneInverseBindTransforms:inverse,boneWeights:w,boneIndices:b)
        }
    }
}
