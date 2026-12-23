import AppKit
import ImageIO
import SceneKit
import Vision

/// All coordinates from Vision are converted to upright, bottom-left image pixels.
struct PortraitHead {
    var fit = PortraitFit()
    enum Failure: LocalizedError {
        case unreadable, face, angle
        var errorDescription: String? {
            switch self {
            case .unreadable: return "Try a readable JPEG, HEIC or PNG photo."
            case .face: return "Choose a sharp photo of one person with both eyes and the chin visible."
            case .angle: return "Look straight at the camera and keep your head upright."
            }
        }
    }

    let image: CGImage
    let eye: CGPoint
    let radius: CGFloat
    let chin: CGFloat
    let nose: CGPoint
    let lips: CGPoint
    let skin, hair, shirt: NSColor
    let contour: [CGPoint]
    let eyes: [CGPoint]
    let noseWidth, lipWidth: CGFloat

    init(url: URL) throws {
        let options: [CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:2400]
        guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
              var photo = CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary)
        else { throw Failure.unreadable }
        let request = VNDetectFaceLandmarksRequest()
        try VNImageRequestHandler(cgImage:photo).perform([request])
        guard let faces = request.results, faces.count == 1, let face = faces.first,
              let lm = face.landmarks else { throw Failure.face }
        let size = CGSize(width:photo.width,height:photo.height)
        var alignment = CGAffineTransform.identity
        func points(_ region: VNFaceLandmarkRegion2D?) -> [CGPoint] {
            (region?.pointsInImage(imageSize:size) ?? []).map { $0.applying(alignment) }
        }
        func center(_ region: VNFaceLandmarkRegion2D?) throws -> CGPoint {
            let p = points(region)
            guard !p.isEmpty else { throw Failure.face }
            return CGPoint(x:p.map(\.x).reduce(0,+)/CGFloat(p.count),y:p.map(\.y).reduce(0,+)/CGFloat(p.count))
        }
        let rawEyes = try [center(lm.leftEye),center(lm.rightEye)].sorted { $0.x < $1.x }
        let a = rawEyes[0], b = rawEyes[1]
        let mid = CGPoint(x:(a.x+b.x)/2,y:(a.y+b.y)/2)
        let roll = atan2(b.y-a.y,b.x-a.x)
        guard abs(roll) < 0.55, abs(face.yaw?.doubleValue ?? 0) < 0.36 else { throw Failure.angle }
        if abs(roll) > 0.005 {
            alignment = CGAffineTransform(translationX:mid.x,y:mid.y).rotated(by:-roll).translatedBy(x:-mid.x,y:-mid.y)
            guard let ctx = CGContext(data:nil,width:photo.width,height:photo.height,bitsPerComponent:8,bytesPerRow:0,
                                      space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw Failure.unreadable }
            ctx.interpolationQuality = .high
            ctx.concatenate(alignment)
            ctx.draw(photo,in:CGRect(origin:.zero,size:size))
            guard let aligned = ctx.makeImage() else { throw Failure.unreadable }
            photo = aligned
        }
        let jaw = points(lm.faceContour)
        guard let bottom = jaw.map(\.y).min(), let left = jaw.map(\.x).min(),
              let right = jaw.map(\.x).max(), right-left > 72, mid.y-bottom > 45 else { throw Failure.face }
        let r = (right-left)*0.49, h = mid.y-bottom
        func sample(_ dx:CGFloat,_ dy:CGFloat) -> NSColor {
            let side = max(3,r*0.12)
            let x = max(0,min(size.width-side,mid.x+dx*r-side/2))
            let y = max(0,min(size.height-side,size.height-mid.y-dy*h-side/2))
            guard let patch = photo.cropping(to:CGRect(x:x,y:y,width:side,height:side)),
                  let ctx = CGContext(data:nil,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,
                                      space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
                  let bytes = ctx.data?.assumingMemoryBound(to:UInt8.self) else { return .systemTeal }
            ctx.interpolationQuality = .high
            ctx.draw(patch,in:CGRect(x:0,y:0,width:1,height:1))
            return NSColor(srgbRed:CGFloat(bytes[0])/255,green:CGFloat(bytes[1])/255,blue:CGFloat(bytes[2])/255,alpha:1)
        }
        // Retain only the mapped area so an exported model excludes the rest of the picture.
        let rect = CGRect(x:mid.x-r,y:size.height-mid.y-h,width:2*r,height:2*h)
            .integral.intersection(CGRect(origin:.zero,size:size))
        guard let crop = photo.cropping(to:rect) else { throw Failure.unreadable }
        func local(_ p: CGPoint) -> CGPoint {
            CGPoint(x:p.x-rect.minX,y:p.y-(size.height-rect.maxY))
        }
        image = crop
        eye = local(mid)
        radius = r
        chin = bottom-(size.height-rect.maxY)
        nose = local(try center(lm.nose))
        lips = local(try center(lm.outerLips))
        contour = jaw.map(local)
        eyes = rawEyes.map { local($0.applying(alignment)) }
        func halfWidth(_ region:VNFaceLandmarkRegion2D?) -> CGFloat {
            let xs = points(region).map(\.x)
            return ((xs.max() ?? 0)-(xs.min() ?? 0))/2
        }
        noseWidth = max(r*0.15,halfWidth(lm.nose))
        lipWidth = max(r*0.24,halfWidth(lm.outerLips))
        // One cheek may be in shadow or covered. Use independent channel
        // medians from both cheeks, the bridge and the forehead.
        let samples = [sample(-0.5,-0.24),sample(0.5,-0.24),sample(0,0.32),
                       sample(-0.21,0.31),sample(0.21,0.31),sample(-0.35,-0.31),sample(0.35,-0.31)]
        func median(_ component:KeyPath<NSColor,CGFloat>) -> CGFloat {
            samples.map { $0[keyPath:component] }.sorted()[samples.count/2]
        }
        skin = NSColor(srgbRed:median(\.redComponent),green:median(\.greenComponent),blue:median(\.blueComponent),alpha:1)
        let locks = [-0.54,-0.3,0.0,0.3,0.54].map { sample($0,0.88) }
        hair = locks.sorted { $0.greenComponent < $1.greenComponent }[1]
        let fabric = sample(0.98,-1.7)
        let contrast = abs(fabric.redComponent-skin.redComponent)+abs(fabric.greenComponent-skin.greenComponent)
        shirt = contrast > 0.28 ? fabric : NSColor(srgbRed:0.14,green:0.32,blue:0.41,alpha:1)
    }

    // Optional symmetry repair for a hand or object beside the nose. Blend
    // the opposite cheek only, preserving the eyes, nose and mouth.
    func texture(repair:Int) -> CGImage {
        guard let ctx = CGContext(data:nil,width:image.width,height:image.height,
            bitsPerComponent:8,bytesPerRow:4*image.width,space:CGColorSpaceCreateDeviceRGB(),
            bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
            let data = ctx.data?.assumingMemoryBound(to:UInt8.self) else { return image }
        ctx.draw(image,in:CGRect(x:0,y:0,width:image.width,height:image.height))
        let h = eye.y-chin
        for row in 0..<image.height {
            let y = CGFloat(image.height-row)
            let height = (eye.y-y)/h
            guard repair != 0, height > 0.02, height < 0.8 else { continue }
            let center = eye.x+(lips.x-eye.x)*min(1,height/0.6)
            let limit = max(0.18,0.15+0.32*exp(-pow((height-0.59)/0.155,2)))
            let vertical = min(1,(height-0.02)/0.07,(0.8-height)/0.15)
            for col in 0..<image.width {
                let x = (CGFloat(col)-center)*(repair == 1 ? -1 : 1)/radius
                guard x > limit else { continue }
                let source = Int(2*center)-col
                guard (0..<image.width).contains(source) else { continue }
                let alpha = Int(255*min(1,(x-limit)/0.12)*vertical)
                let offset = (row*image.width+col)*4
                let other = (row*image.width+source)*4
                for c in 0..<3 {
                    data[offset+c] = UInt8((Int(data[offset+c])*(255-alpha)+Int(data[other+c])*alpha)/255)
                }
            }
        }
        // Bleed the sampled skin tone into the temple and jaw boundary.
        // This avoids stretching a strand of hair or the background across the cheek.
        let tone = [skin.redComponent,skin.greenComponent,skin.blueComponent].map { Int(255*$0) }
        for row in 0..<image.height {
            let y = CGFloat(image.height-row)
            let height = (eye.y-y)/h
            guard height > -0.15, height < 0.97 else { continue }
            var crossings = [CGFloat]()
            for (a,b) in zip(contour,contour.dropFirst()) where (a.y > y) != (b.y > y) {
                crossings.append(a.x+(y-a.y)*(b.x-a.x)/(b.y-a.y))
            }
            let blend = crossings.count >= 2 ? min(1,max(0,(height-0.04)/0.28)) : 0
            let left = eye.x-radius+blend*((crossings.min() ?? eye.x)-eye.x+radius)
            let right = eye.x+radius+blend*((crossings.max() ?? eye.x)-eye.x-radius)
            let weight = min(1,(height+0.15)*5,(0.97-height)*5)
            for col in 0..<image.width {
                let inset = min(CGFloat(col)-left,right-CGFloat(col))/radius
                if inset > 0.18 { continue }
                let fromEye = abs(CGFloat(col)-eye.x)/radius
                let eyeGuard = min(1,max(0,(fromEye-0.76)/0.16,(height-0.12)/0.12))
                let opacity = Int(255*weight*eyeGuard*min(1,(0.18-inset)/0.16))
                let offset = (row*image.width+col)*4
                for c in 0..<3 {
                    data[offset+c] = UInt8((Int(data[offset+c])*(255-opacity)+tone[c]*opacity)/255)
                }
            }
        }
        return ctx.makeImage() ?? image
    }

    func makeHead(style:Int = 1,repair:Int = 0) -> SCNNode {
        let root = SCNNode()
        let h = eye.y-chin
        let width = min(0.083,max(0.069,0.112*radius/h))
        var vertices = [SCNVector3](), uv = [CGPoint]()
        var groups = [[Int32](),[Int32](),[Int32]()]
        let rows = 92, cols = 120
        // Height relative to the eyes, temple radius, front and rear depth
        // in metres. The chin sits forward of the throat, under the mouth.
        let profile: [(CGFloat,CGFloat,CGFloat,CGFloat)] = [
            (-1,0,0.061,0.061),(-0.97,0.30,0.075,0.04),(-0.9,0.52,0.081,0.011),
            (-0.78,0.71,0.082,-0.024),(-0.62,0.84,0.086,-0.049),
            (-0.46,0.91,0.083,-0.077),(-0.27,0.98,0.084,-0.097),
            (0,1,0.083,-0.105),(0.26,1.01,0.085,-0.107),(0.48,0.99,0.083,-0.102),
            (0.66,0.93,0.078,-0.093),(0.8,0.83,0.068,-0.082),
            (0.94,0.62,0.05,-0.061),(1.03,0.38,0.028,-0.04),(1.08,0,-0.006,-0.006)]
        func section(_ y: CGFloat) -> (CGFloat,CGFloat,CGFloat) {
            let k = profile.firstIndex { $0.0 >= y } ?? profile.count-1
            let a = profile[max(0,k-1)], b = profile[k]
            var t = min(1,max(0,(y-a.0)/max(0.00001,b.0-a.0)))
            if k == 1 { t = sqrt(t) }
            if k == profile.count-1 { t = 1-sqrt(1-t) }
            return (a.1+(b.1-a.1)*t,a.2+(b.2-a.2)*t,a.3+(b.3-a.3)*t)
        }
        func measuredWidth(_ height:CGFloat, fallback:CGFloat) -> CGFloat {
            let line = eye.y+height*h
            var hits = [CGFloat]()
            for (a,b) in zip(contour,contour.dropFirst()) where (a.y > line) != (b.y > line) {
                hits.append(a.x+(line-a.y)*(b.x-a.x)/(b.y-a.y))
            }
            guard let lo = hits.min(), let hi = hits.max(), hi > lo else { return fallback }
            let observed = min(fallback*1.18,max(fallback*0.78,(hi-lo)/(2*radius)))
            let weight = min(0.88,max(0,-height*4))
            return fallback+(observed-fallback)*weight
        }
        for j in 0...rows {
            let y = 0.04-1.04*cos(.pi*CGFloat(j)/CGFloat(rows))
            let (base,frontDepth,posterior) = section(y)
            var anterior = frontDepth
            if let scan = fit.reconstruction {
                // Align profile depth to the eye line, removing the unknown
                // camera translation. Low-confidence chin and hair stay bounded.
                let row = min(72,max(1,Int((0.13-y*0.112)*512/1.8)))
                let observed = scan.profile[row]-scan.profile[37]
                let expected = frontDepth-posterior-0.188
                let weight = min(1,max(0,(y+0.96)*5),max(0,(0.65-y)*4))
                anterior += min(0.014,max(-0.014,observed-expected))*weight
            }
            let span = measuredWidth(y,fallback:base)
            for i in 0...cols {
                let angle = (CGFloat(i)/CGFloat(cols)*2-1)*CGFloat.pi
                let front = cos(angle)
                let x = sin(angle)*span
                let px = eye.x+x*radius
                let py = eye.y + min(y,0.96)*h
                func bump(_ point:CGPoint,_ sx:CGFloat,_ sy:CGFloat) -> CGFloat {
                    let dx = (px-point.x)/sx, dy = (py-point.y)/sy
                    return exp(-dx*dx-dy*dy)
                }
                let middle = (anterior+posterior)/2
                let curve = front > 0 ? front*(1+0.32*(1-front*front)) : front
                var z = middle+(anterior-posterior)*curve/2
                if front > 0 {
                    let tip = CGPoint(x:nose.x,y:nose.y-0.048*h)
                    var relief = 0.015*bump(tip,noseWidth*0.66,h*0.105)
                    relief += 0.010*bump(CGPoint(x:nose.x,y:(eye.y+nose.y)/2),noseWidth*0.48,h*0.23)
                    relief += 0.006*bump(lips,lipWidth*0.8,h*0.075)
                    relief += 0.003*bump(CGPoint(x:lips.x,y:lips.y-0.055*h),lipWidth*0.42,h*0.041)
                    relief -= 0.002*bump(CGPoint(x:lips.x,y:lips.y-0.128*h),lipWidth*0.55,h*0.04)
                    relief += 0.004*bump(CGPoint(x:lips.x,y:chin+0.12*h),radius*0.35,h*0.095)
                    for e in eyes {
                        relief -= 0.005*bump(e,0.29*radius,0.11*h)
                        relief += 0.004*bump(CGPoint(x:e.x,y:e.y+0.13*h),0.36*radius,0.08*h)
                        relief += 0.005*bump(CGPoint(x:e.x,y:e.y-0.21*h),0.35*radius,0.16*h)
                    }
                    z += relief*min(1,front*3)
                }
                vertices.append(SCNVector3(x*width,y*0.112,z))
                uv.append(CGPoint(x:px/CGFloat(image.width),y:1-py/CGFloat(image.height)))
                if i > 0 && j > 0 {
                    let k = Int32(vertices.count-1), below = k-Int32(cols+1)
                    let index = front > 0.02 ? 0 : (y > 0.16 || (front < -0.42 && y > -0.36) ? 2 : 1)
                    groups[index] += [below-1,below,k,k,k-1,below-1]
                }
            }
        }
        var normals = [SIMD3<Float>](repeating:.zero,count:vertices.count)
        for indices in groups {
            for i in stride(from:0,to:indices.count,by:3) {
                let a = Int(indices[i]), b = Int(indices[i+1]), c = Int(indices[i+2])
                let p = SIMD3<Float>(vertices[a])
                let n = simd_cross(SIMD3<Float>(vertices[b])-p,SIMD3<Float>(vertices[c])-p)
                normals[a] += n; normals[b] += n; normals[c] += n
            }
        }
        let ns = normals.map { SCNVector3(simd_length_squared($0) > 0 ? simd_normalize($0) : SIMD3<Float>(0,1,0)) }
        let geo = SCNGeometry(sources:[.init(vertices:vertices),.init(normals:ns),.init(textureCoordinates:uv)],
                              elements:groups.map { SCNGeometryElement(indices:$0,primitiveType:.triangles) })
        let face = SCNMaterial()
        face.diffuse.contents = NSImage(cgImage:texture(repair:repair),size:NSSize(width:image.width,height:image.height))
        // Share diffuse lighting across the photo boundary and rear jaw.
        face.lightingModel = .lambert
        // The original photo already contains shading. Keep a diffuse fill in shadow.
        face.emission.contents = face.diffuse.contents
        face.emission.intensity = 0.34
        face.diffuse.intensity = 0.68
        let flesh = SCNMaterial(), cap = SCNMaterial()
        flesh.diffuse.contents = skin
        flesh.lightingModel = .lambert
        cap.diffuse.contents = hair
        geo.materials = [face,flesh,cap]
        let faceNode = SCNNode(geometry:geo)
        faceNode.name = "Portrait Surface"
        // Additive targets are anchored to this portrait's actual landmarks.
        let expressions = SCNMorpher()
        expressions.calculationMode = .additive
        expressions.unifiesNormals = true
        let sortedEyes = eyes.sorted { $0.x < $1.x }
        expressions.targets = (0..<5).map { channel in
            var delta = [SCNVector3](repeating:SCNVector3Zero,count:vertices.count)
            for i in vertices.indices where vertices[i].z > 0.042 {
                let x = uv[i].x*CGFloat(image.width), y = (1-uv[i].y)*CGFloat(image.height)
                let dx = (x-lips.x)/lipWidth, dy = (y-lips.y)/h
                switch channel {
                case 0:
                    let drop = min(1,max(0,0.5-dy*9))*exp(-dx*dx*0.47)
                    delta[i] = SCNVector3(0,-0.012*drop,-0.003*drop)
                case 1:
                    let side = abs(dx)-0.86
                    let corner = exp(-side*side*3.2-dy*dy*44)
                    delta[i] = SCNVector3((dx < 0 ? -0.005 : 0.005)*corner,0.006*corner,0)
                case 2:
                    let brow = (y-eye.y)/h-0.16
                    delta[i] = SCNVector3(0,0.006*exp(-brow*brow*125)*max(0,1-abs(x-eye.x)/radius),0)
                default:
                    let point = sortedEyes[channel-3]
                    let horiz = (x-point.x)/radius, vert = (y-point.y)/h
                    let mask = exp(-pow(horiz/0.23,4)-pow(vert/0.12,4))
                    delta[i] = SCNVector3(0,-0.094*vert*mask,0.001*mask)
                }
            }
            return SCNGeometry(sources:[.init(vertices:delta)],elements:geo.elements)
        }
        faceNode.morpher = expressions
        root.addChildNode(faceNode)
        for side: CGFloat in [-1,1] {
            let ear = SCNNode(geometry:SCNSphere(radius:0.012))
            ear.geometry?.materials = [flesh]
            ear.position = SCNVector3(side*width,-0.016,0)
            ear.scale = SCNVector3(0.64,1.8,0.94)
            ear.eulerAngles.x = -0.22
            let inside = SCNNode(geometry:SCNSphere(radius:0.008))
            inside.scale = SCNVector3(0.43,1.19,0.72)
            inside.geometry?.firstMaterial?.diffuse.contents = skin.blended(withFraction:0.22,of:.brown)
            inside.position = SCNVector3(side*0.008,0,0.002)
            ear.addChildNode(inside)
            root.addChildNode(ear)
        }
        if style > 0 { root.addChildNode(hairMesh(width:width,long:style == 2)) }
        return root
    }

    /// A swept shell with separate temple, crown and nape contours.
    private func hairMesh(width:CGFloat,long:Bool) -> SCNNode {
        let n = 192, m = 60
        var hairUV = [CGPoint]()
        var v = [SCNVector3](), ns = [SCNVector3](), indices = [Int32]()
        for row in 0...m {
            let u = CGFloat(row)/CGFloat(m)
            for col in 0...n {
                let a = CGFloat(col)*2*CGFloat.pi/CGFloat(n)
                let front = cos(a)
                let fringe = min(1,max(0,(front-0.18)/0.64))
                let smooth = fringe*fringe*(3-2*fringe)
                let back = min(1,max(0,-front*2))
                let length: CGFloat = long ? 0.185+0.028*sin(5*a)+0.008*sin(17*a) : 0.006+0.057*back+0.005*sin(7*a)
                let end = (1-smooth)*(-length)+smooth*(0.089+0.005*sin(3*a))
                let theta = u*acos(max(-0.45,min(1,end/0.132)))
                let ridge = 0.0014*sin(41*a+theta*3)+0.0009*sin(27*a-theta*4)
                let volume = sin(theta)*(1+ridge*9)
                let drop = max(0,-end-0.0594)*pow(u,3)
                let flare = long ? drop*0.18 : 0
                let rim = pow(u,10)
                let tuck = long ? smooth : 1
                let x = (width+0.009+flare-0.009*rim*tuck)*sin(a)*volume
                let y = 0.132*cos(theta)-drop
                let depth = front > 0 ? 0.119-0.039*rim : 0.119-0.038*rim*tuck
                let z = depth*front*volume-0.004-drop*0.23
                // Continue the real parting and hair texture over the crown.
                // Fade into a narrow hair-only band behind the temples.
                let fade = max(0,min(1,(front-0.37)*3))*min(1,max(0,(y-0.048)/0.037))
                let stripe = 0.46*sin(a*3+0.19*u)+0.025*sin(26*a+u)
                let tx = fade*x/width+(1-fade)*stripe
                let ty = fade*min(0.99,0.78+(y-0.085)*4.6)+(1-fade)*(0.927+0.054*cos(u*3+a))
                hairUV.append(CGPoint(x:(eye.x+tx*radius)/CGFloat(image.width),
                                      y:1-(eye.y+ty*(eye.y-chin))/CGFloat(image.height)))
                if fit.reconstruction != nil {
                    // A rear view may show bare neck beneath a short cut.
                    // Extend the crown texture over user-selected longer locks.
                    let across = 0.41*sin(a)*volume+0.012*sin(27*a+u)
                    let along = min(1,max(0,(0.13-y)/(long ? 0.35 : 0.205)))
                    hairUV[hairUV.count-1] = CGPoint(x:0.5-across,y:0.06+0.44*along)
                }
                v.append(SCNVector3(x,y,z))
                ns.append(SCNVector3(sin(a)*sin(theta),cos(theta),front*sin(theta)))
                if col > 0 && row > 0 {
                    let k = Int32(v.count-1), p = k-Int32(n+1)
                    indices += [p-1,k-1,k,p-1,k,p]
                }
            }
        }
        let geometry = SCNGeometry(sources:[.init(vertices:v),.init(normals:ns),.init(textureCoordinates:hairUV)],
            elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
        let material = SCNMaterial()
        material.diffuse.contents = NSImage(cgImage:fit.reconstruction?.rearHair ?? image,size:.zero)
        material.isDoubleSided = true
        material.lightingModel = .blinn
        material.specular.contents = NSColor(white:0.045,alpha:1)
        material.shininess = 0.3
        geometry.materials = [material]
        let node = SCNNode(geometry:geometry)
        node.name = "Hair"
        PortraitFabric.bind(node,vertices:v,hair:true)
        if long { PortraitStrands.attach(to:node,shell:v,texture:hairUV,columns:n,rows:m) }
        return node
    }
}
