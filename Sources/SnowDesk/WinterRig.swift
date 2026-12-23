import SceneKit
import SpriteKit

/// One draw surface for a rider, a visitor or an entire distant flock.
/// SpriteKit owns the clock, including sleep and pause.
final class WinterStage {
    let scene = SCNScene()
    let camera = SCNNode()
    let anchor = SKNode()
    let world = SCNNode()
    private let side: CGFloat
    private let placement = SCNNode()
    private var age: CGFloat = 1

    init(side: CGFloat, centerY: Float = 0) {
        self.side = side
        scene.rootNode.addChildNode(world)
        scene.background.contents = NSColor.clear
        scene.rootNode.addChildNode(camera)
        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.orthographicScale = Double(side / 2)
        camera.camera?.zFar = 1000
        camera.simdPosition = V3(0, centerY, 500)
        for (position, intensity, color) in [(V3.zero, 510, 0xd5e1ff), (V3(3,5,4), 920, 0xffedd7),
                                              (V3(-4,3,-3), 840, 0xc5e1ff)] {
            let light = scene.rootNode.part(at: position)
            light.light = SCNLight()
            light.light?.type = position == .zero ? .ambient : .directional
            light.light?.intensity = CGFloat(intensity)
            light.light?.color = FelineMesh.paint(color).diffuse.contents!
            if position != .zero { light.simdLook(at: .zero) }
        }
    }

    deinit { placement.removeFromParentNode() }

    func display(dt: CGFloat, fps: CGFloat = 25) {
        guard let owner = anchor.scene as? SnowScene else { return }
        age += dt
        guard age >= 1/fps-0.001 else { return }
        age = 0
        var parent = anchor.parent
        var scale: CGFloat = 1, alpha: CGFloat = 1
        var rotation: CGFloat = 0
        while let n = parent, !(n is SKScene) {
            rotation = n.zRotation + (n.xScale < 0 ? -rotation : rotation)
            scale *= n.xScale
            alpha *= n.isHidden ? 0 : n.alpha
            parent = n.parent
        }
        let point = anchor.convert(.zero,to:owner)
        let margin = side * abs(scale)/2
        let visible = alpha > 0 && owner.frame.insetBy(dx:-margin,dy:-margin).contains(point)
        if !visible {
            placement.isHidden = true
            return
        }
        if placement.parent == nil {
            placement.addChildNode(world)
            owner.animalStage.actors.addChildNode(placement)
        }
        placement.isHidden = false
        placement.opacity = alpha
        placement.simdPosition = V3(Float(point.x),Float(point.y),-100)
        placement.simdScale = V3(repeating:Float(abs(scale)))
        world.simdOrientation = simd_quatf(angle:Float(rotation),axis:V3(0,0,1))
            * simd_quatf(angle:scale < 0 ? .pi : 0,axis:V3(0,1,0))
    }
}

/// Build one vertex-coloured skin per character. Joints are authored in the
/// parent's coordinates and the vertices are bound in the rig's rest space.
final class WinterRig {
    let root = SCNNode()
    let skeleton = SCNNode()
    let skin = SCNNode()
    private(set) var bones: [SCNNode] = []
    private var vertices: [SCNVector3] = [], normals: [SCNVector3] = []
    private var colors: [SIMD4<Float>] = [], triangles: [Int32] = []
    private var indices: [UInt16] = [], weights: [Float] = []

    init() {
        root.addChildNode(skeleton)
        root.addChildNode(skin)
    }

    func bone(_ name: String, _ parent: SCNNode? = nil, _ p: V3 = .zero) -> SCNNode {
        let joint = (parent ?? skeleton).part(at: p)
        joint.name = name
        bones.append(joint)
        return joint
    }

    /// Elliptical volumes with optional taper, rotation and soft attachment
    /// to a second joint toward the positive end of an axis.
    func volume(_ joint: SCNNode, _ p: V3, _ radius: V3, _ hex: Int,
                tilt: Float = 0, taper: Float = 0, detail: Int = 10,
                blend: (bone: SCNNode, axis: V3)? = nil) {
        let rot = simd_quatf(angle: tilt, axis: V3(0,0,1))
        let offset = joint.simdConvertPosition(p, to: root)
        let bone = UInt16(bones.firstIndex(of: joint)!)
        let other = blend.map { UInt16(bones.firstIndex(of: $0.bone)!) } ?? bone
        func linear(_ shift: Int) -> Float {
            let c = Float((hex >> shift) & 255) / 255
            return pow((c + 0.055) / 1.055, 2.4)
        }
        let color = SIMD4<Float>(linear(16),linear(8),linear(0),1)
        let rings = detail / 2
        for i in 0...rings {
            let a = Float.pi * (Float(i) / Float(rings) - 0.5)
            let x = sin(a), scale = 1 - taper * x
            let base = Int32(vertices.count), count = Int32(detail)
            for j in 0..<detail {
                let b = Float(j) * 2 * .pi / Float(detail)
                let v = V3(x,cos(a)*cos(b),cos(a)*sin(b))
                let point = rot.act(v * V3(1,scale,scale) * radius)
                let normal = V3(x * scale + taper * (1-x*x),v.y,v.z)
                vertices.append(SCNVector3(offset + point))
                normals.append(SCNVector3(simd_normalize(rot.act(normal / radius))))
                colors.append(color)
                let t = blend.map { min(1, max(0, simd_dot(v,$0.axis) + 0.5)) } ?? 0
                weights.append(1-t)
                weights.append(t)
                indices.append(bone)
                indices.append(other)
                if i > 0 {
                    let k = base + Int32(j), l = base + Int32((j+1)%detail)
                    if i > 1 { triangles += [k-count,l-count,k] }
                    if i < rings { triangles += [k,l-count,l] }
                }
            }
        }
    }

    func bind() {
        func source<T>(_ data: [T], _ kind: SCNGeometrySource.Semantic, _ count: Int,
                       _ floating: Bool, _ width: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: data.withUnsafeBytes { Data($0) }, semantic: kind,
                              vectorCount: vertices.count, usesFloatComponents: floating,
                              componentsPerVector: count, bytesPerComponent: width,
                              dataOffset: 0, dataStride: width * count)
        }
        let mesh = SCNGeometry(sources: [.init(vertices: vertices), .init(normals: normals),
                                         source(colors,.color,4,true,4)],
                               elements: [SCNGeometryElement(indices: triangles, primitiveType: .triangles)])
        let material = FelineMesh.paint(0xffffff, gloss: 0.035)
        material.isDoubleSided = false
        mesh.firstMaterial = material
        skin.geometry = mesh
        let inverse = bones.map { NSValue(scnMatrix4: SCNMatrix4(simd_inverse($0.simdWorldTransform))) }
        skin.skinner = SCNSkinner(baseGeometry: mesh, bones: bones, boneInverseBindTransforms: inverse,
                                  boneWeights: source(weights,.boneWeights,2,true,4),
                                  boneIndices: source(indices,.boneIndices,2,false,2))
        skin.skinner?.skeleton = skeleton
        vertices = []; normals = []; colors = []; triangles = []; indices = []; weights = []
    }
}
