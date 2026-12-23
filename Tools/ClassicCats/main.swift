import SceneKit
import AppKit

// Bake actual SceneKit geometry and joint transforms for Blender inspection.
typealias V4 = SIMD4<Float>
struct Part {
    let node: SCNNode
    let positions: [V4]
    let joints: [SCNNode]
    let inverse: [simd_float4x4]
    let indices: [SIMD2<Int>]
    let weights: [Float]
    func collect(into points: inout [Float]) {
        let m = joints.isEmpty ? [node.simdWorldTransform] : zip(joints,inverse).map { $0.simdWorldTransform * $1 }
        for (i,p) in positions.enumerated() {
            var q:V4
            if joints.isEmpty { q=m[0]*p } else {
                let k=indices[i], t=weights[i]
                q=(m[k.x]*p)*(1-t)+(m[k.y]*p)*t
            }
            points.append(q.x); points.append(-q.z); points.append(q.y)
        }
    }
}
extension SCNGeometrySource {
    func values() -> [[Float]] {
        data.withUnsafeBytes { raw in
            (0..<vectorCount).map { i in
                (0..<componentsPerVector).map { j -> Float in
                    let n=dataOffset+i*dataStride+j*bytesPerComponent
                    if !usesFloatComponents {return Float(raw.loadUnaligned(fromByteOffset:n,as:UInt16.self))}
                    if bytesPerComponent==8 {return Float(raw.loadUnaligned(fromByteOffset:n,as:Double.self))}
                    return raw.loadUnaligned(fromByteOffset:n,as:Float.self)
                }
            }
        }
    }
}
let settings=UserDefaults(suiteName:"local.snowdesk.app")!
for id in ["midnight","ginger","mochi","biscuit","kitten-bean","kitten-peach","kitten-pip","kitten-pepper","kitten-cloud","kitten-fig"] {
    let prefix=id=="midnight" ? "cat" : "cp."+id
    guard settings.object(forKey:prefix+"Shown") as? Bool ?? (id=="midnight") else {continue}
    let santa=(settings.object(forKey:prefix+"Outfit") as? Int ?? (id=="midnight" ? 1 : 0))==1
    let model=FelineModel(festive:santa,id:id)
    // CatTraversal applies the saved palette after constructing FelineModel.
    let palette = ["ginger":0xee9136, "mochi":0x353954, "biscuit":0xe8b879,
        "kitten-pip":0xffab56, "kitten-bean":0x676476, "kitten-peach":0xfacbad,
        "kitten-pepper":0x222531, "kitten-cloud":0xf4f1e4, "kitten-fig":0x976042]
    let rgb = settings.object(forKey:prefix+"Fur") as? Int ?? palette[id] ?? 0x1b1b24
    let base = NSColor(srgbRed:CGFloat(rgb >> 16 & 255)/255, green:CGFloat(rgb >> 8 & 255)/255,
                       blue:CGFloat(rgb & 255)/255,alpha:1)
    model.black.diffuse.contents=base
    model.stripe.diffuse.contents=base.blended(withFraction:0.38,of:.black) ?? base
    model.coat.diffuse.contents=base.blended(withFraction:0.12,of:.white) ?? base
    model.pose(FelineMotion(activity:.walk))
    var parts=[Part](), faces=[[Int]](), colors=[[CGFloat]](), total=0
    func visit(_ n:SCNNode) {
        if n.isHidden {return}
        defer {for child in n.childNodes {visit(child)}}
        guard let original=n.geometry else {return}
        var g=original
        if let sphere=original as? SCNSphere {
            // SceneKit's procedural sphere can have no public vertex buffer.
            let N=sphere.segmentCount, L=N/2
            var vs=[SCNVector3](), tris=[Int32]()
            for j in 0...L {
                let a=Double.pi*Double(j)/Double(L)
                for i in 0..<N {
                    let t=2*Double.pi*Double(i)/Double(N)
                    vs.append(SCNVector3(cos(t)*sin(a),cos(a),sin(t)*sin(a)))
                    if j>0 {
                        let x=Int32(j*N+i), y=Int32(j*N+(i+1)%N), h=Int32(N)
                        if j>1 {tris += [x-h,y-h,x]}
                        if j<L {tris += [x,y-h,y]}
                    }
                }
            }
            g=SCNGeometry(sources:[SCNGeometrySource(vertices:vs)],elements:[SCNGeometryElement(indices:tris,primitiveType:.triangles)])
            g.materials=original.materials
        }
        guard let source=g.sources(for:.vertex).first else {return}
        let positions=source.values().map{ V4($0[0],$0[1],$0[2],1) }
        let skin=n.skinner
        let ix=skin?.boneIndices.values().map{SIMD2<Int>(Int($0[0]),Int($0[1]))} ?? []
        let w=skin?.boneWeights.values().map{$0[1]} ?? []
        let inverse=skin?.boneInverseBindTransforms?.map{simd_float4x4($0.scnMatrix4Value)} ?? []
        parts.append(Part(node:n,positions:positions,joints:skin?.bones ?? [],inverse:inverse,indices:ix,weights:w))
        for (j,e) in g.elements.enumerated() {
            let mat=g.materials[j%g.materials.count]
            let c=(mat.diffuse.contents as? NSColor)?.usingColorSpace(.sRGB) ?? .gray
            let rgb=[c.redComponent,c.greenComponent,c.blueComponent]
            if !colors.contains(rgb){colors.append(rgb)}
            let ci=colors.firstIndex(of:rgb)!
            e.data.withUnsafeBytes { raw in
                func idx(_ k:Int)->Int {
                    let o=k*e.bytesPerIndex
                    switch e.bytesPerIndex {
                    case 4:return total+Int(raw.loadUnaligned(fromByteOffset:o,as:UInt32.self))
                    case 2:return total+Int(raw.loadUnaligned(fromByteOffset:o,as:UInt16.self))
                    default:return total+Int(raw[o])
                    }
                }
                for i in 0..<e.primitiveCount {
                    let strip=e.primitiveType == .triangleStrip, k=strip ? i : 3*i
                    let a=idx(k),b=idx(k+1),c=idx(k+2)
                    if a != b && a != c && b != c {faces.append(strip && i%2==1 ? [b,a,c,ci] : [a,b,c,ci])}
                }
            }
        }
        total+=positions.count
    }
    visit(model.body)
    print(id,santa,parts.count,total,faces.count)
    try JSONSerialization.data(withJSONObject:["rgb":colors,"faces":faces,"vertices":total]).write(to:URL(fileURLWithPath:id+".json"))
    let file=URL(fileURLWithPath:id+".points")
    try Data().write(to:file)
    let handle=try FileHandle(forWritingTo:file)
    var stride:Float=0
    for i in 0..<96 {
        let pace:Float=2.05+8.35*min(1,max(0,Float(i-30)/14))
        let dt:Float=1/30
        let t=Float(i)*dt
        let m=FelineMotion(activity:pace>3.2 ? .run:.walk,age:t,stride:stride,gaze:[0.25,0],speed:pace/10.4,time:t,pace:pace)
        model.pose(m,smoothing:i==0 ? 1 : 1-exp(-dt*16))
        stride+=pace*dt*2 * .pi/(1.04+1.64*FelineMotion.runWeight(pace))
        var xyz=[Float](); xyz.reserveCapacity(3*total)
        for p in parts {p.collect(into:&xyz)}
        try xyz.withUnsafeBytes {try handle.write(contentsOf:Data($0))}
    }
    try handle.close()
}
