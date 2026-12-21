import Vision
import ImageIO
import AppKit

/// Three horizontal sections of an upright, clothed silhouette. All dimensions
/// are relative to standing height. The underlying skeleton stays in metres.
struct PortraitFit {
    typealias V = SIMD3<Float>
    var width = V(repeating:1)
    var depth = V(repeating:1)
    var count = 0
    var color: NSColor?
    var reconstruction: PortraitReconstruction?

    enum Failure: LocalizedError {
        case count, outline(String)
        var errorDescription: String? {
            switch self {
            case .count: return "Choose 1, 2, 3, 4 or 8 full-body images in the order shown."
            case .outline(let file): return "Check \(file). Include one standing person from head to shoes with margin."
            }
        }
    }

    static func angles(_ count:Int) throws -> [Float] {
        guard [1,2,3,4,8].contains(count) else { throw Failure.count }
        return (0..<count).map { Float($0) * .pi / Float(count == 8 ? 4 : 2) }
    }

    static func solve(_ measurements:[V]) throws -> Self {
        let theta = try angles(measurements.count)
        let standardW = V(0.379,0.315,0.346)
        let standardD = V(0.249,0.224,0.245)
        // Orthographic ellipse projection: observed² = width² cos² + depth² sin².
        // Downweight diagonals and refit with bounded residuals to resist arms.
        var w = standardW*standardW, d = standardD*standardD
        for pass in 0...2 {
            var xx = V.zero, yy = V.zero, xy = V.zero, xz = V.zero, yz = V.zero
            for (m,a) in zip(measurements,theta) {
                let x = cos(a)*cos(a), y = 1-x
                let z = m*m
                let residual = simd_abs(z-(w*x+d*y))
                let weight = V(repeating:x*y > 0.1 ? 0.45 : 1)
                let k = pass == 0 ? weight : weight*(0.015/simd_max(residual,V(repeating:0.015)))
                xx += k*x*x; yy += k*y*y; xy += k*x*y
                xz += k*z*x; yz += k*z*y
            }
            if measurements.count == 1 { w = xz; break }
            let determinant = xx*yy-xy*xy
            w = (xz*yy-yz*xy)/determinant
            d = (yz*xx-xz*xy)/determinant
        }
        func bounded(_ values:V,_ base:V) -> V {
            simd_clamp(simd_max(values,V.zero).squareRoot()/base,V(repeating:0.84),V(repeating:1.22))
        }
        return Self(width:bounded(w,standardW),depth:bounded(d,standardD),count:measurements.count)
    }

    static func measure(width:Int,height:Int,pixelAspect:Float = 1,mask:(Int,Int)->Bool) -> V? {
        guard width > 10, height > 20 else { return nil }
        func occupied(_ y:Int) -> Bool { (0..<width).contains { mask($0,y) } }
        guard let top = (0..<height).first(where:occupied),
              let bottom = (0..<height).last(where:occupied),top > 0,bottom < height-1,
              bottom-top > height/3 else { return nil }
        let h = bottom-top
        func sample(_ fraction:Double) -> Float {
            let y = top+Int(Double(h)*fraction)
            let radius = max(1,h/70)
            var samples = [Int]()
            for row in (y-radius)...(y+radius) {
                var best = 0, run = 0
                for x in 0..<width {
                    run = mask(x,row) ? run+1 : 0
                    best = max(best,run)
                }
                samples.append(best)
            }
            return 1.8*pixelAspect*Float(samples.sorted()[radius])/Float(h)
        }
        let sizes = V(sample(0.26),sample(0.37),sample(0.455))
        guard simd_reduce_min(sizes) > 0.105,simd_reduce_max(sizes) < 0.78 else { return nil }
        return sizes
    }

    static let viewLabels = ["Front", "Right-facing profile", "Back"]
    static func orderedViews(_ urls:[URL]) -> [URL] {
        urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    static func read(_ urls:[URL]) throws -> Self {
        _ = try angles(urls.count)
        let ordered = orderedViews(urls)
        var measurements = [V]()
        var shirt:NSColor?
        var views = [PortraitSection]()
        let selected = urls.count == 8 ? [0,2,4] : [0,1,2]
        for (index,url) in ordered.enumerated() {
            try autoreleasepool {
                let error = Failure.outline(url.lastPathComponent)
                let options:[CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                    kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:1200]
                guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
                      let image = CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary) else { throw error }
                let request = VNGeneratePersonSegmentationRequest()
                request.qualityLevel = .accurate
                request.outputPixelFormat = kCVPixelFormatType_OneComponent8
                try VNImageRequestHandler(cgImage:image).perform([request])
                guard let mask = request.results?.first?.pixelBuffer else { throw error }
                CVPixelBufferLockBaseAddress(mask,.readOnly)
                defer { CVPixelBufferUnlockBaseAddress(mask,.readOnly) }
                let w = CVPixelBufferGetWidth(mask), h = CVPixelBufferGetHeight(mask)
                let stride = CVPixelBufferGetBytesPerRow(mask)
                guard let bytes = CVPixelBufferGetBaseAddress(mask)?.assumingMemoryBound(to:UInt8.self) else { throw error }
                func inside(_ x:Int,_ y:Int) -> Bool { bytes[y*stride+x] > 140 }
                // Vision may return a fixed-aspect buffer for a portrait image.
                let aspect = Float(image.width*h)/Float(image.height*w)
                guard let m = measure(width:w,height:h,pixelAspect:aspect,mask:inside) else { throw error }
                measurements.append(m)
                if urls.count >= 3 && selected.contains(index) {
                    views.append(try PortraitSection(image:image,w:w,h:h,inside:inside))
                }
                if shirt == nil {
                    let rows = (0..<h).filter { y in (0..<w).contains { inside($0,y) } }
                    let row = rows[rows.count*3/10]
                    let xs = (0..<w).filter { inside($0,row) }
                    let x = xs[xs.count/2]*image.width/w
                    let y = row*image.height/h
                    let r = max(2,image.height/50)
                    if let patch = image.cropping(to:CGRect(x:x-r,y:y-r,width:2*r,height:2*r)),
                       let ctx = CGContext(data:nil,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,
                           space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
                       let rgb = ctx.data?.assumingMemoryBound(to:UInt8.self) {
                        ctx.interpolationQuality = .high
                        ctx.draw(patch,in:CGRect(x:0,y:0,width:1,height:1))
                        shirt = NSColor(srgbRed:CGFloat(rgb[0])/255,green:CGFloat(rgb[1])/255,blue:CGFloat(rgb[2])/255,alpha:1)
                    }
                }
            }
        }
        var fit = try solve(measurements)
        fit.color = shirt
        if views.count == 3 {
            fit.reconstruction = try PortraitReconstruction(views)
        }
        return fit
    }
}

/// Horizontal runs, in metres relative to a 1.8 m standing subject.
/// Keep only the foreground strips, never the surrounding room.
struct PortraitSection {
    var spans = [CGFloat]()
    let pixels: CGImage
    init(image:CGImage,w:Int,h:Int,inside:(Int,Int)->Bool) throws {
        func occupied(_ y:Int) -> Bool { (0..<w).contains { inside($0,y) } }
        let error = PortraitFit.Failure.outline("body outline")
        guard let top = (0..<h).first(where:occupied), let bottom = (0..<h).last(where:occupied),
              bottom > top, let ctx = CGContext(data:nil,width:256,height:256,bitsPerComponent:8,
              bytesPerRow:1024,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw error }
        let factor = CGFloat(image.width*h)/CGFloat(image.height*w)
        ctx.interpolationQuality = .low
        for i in 0..<256 {
            let y = top+max(1,(bottom-top)*i/512)
            var start = 0, left = 0, length = 0
            for x in 0..<w {
                if !inside(x,y) { start = x+1 }
                if x-start+1 > length { length = x-start+1; left = start }
            }
            let span = CGFloat(length)*factor*1.8/CGFloat(bottom-top)
            spans.append(span)
            let strip = CGRect(x:(left+length/20)*image.width/w,y:y*image.height/h,
                               width:max(1,length*9*image.width/(10*w)),height:1)
            if let patch = image.cropping(to:strip) {
                ctx.draw(patch,in:CGRect(x:0,y:255-i,width:256,height:1))
            }
        }
        guard let result = ctx.makeImage() else { throw error }
        pixels = result
    }
}

struct PortraitReconstruction {
    let rings: [(Float,Float,Float)]
    let profile: [CGFloat]
    let shirt, rearHair: CGImage

    init(_ views:[PortraitSection]) throws {
        // Sample the actual envelope at 49 levels. Arms and scarf outliers
        // are limited by the local median and rig clearance.
        func span(_ view:Int,_ row:Int) -> CGFloat {
            let k = min(253,max(2,row))
            return views[view].spans[(k-2)...(k+2)].sorted()[2]
        }
        profile = (0..<74).map { span(1,$0) }
        var cross = [(Float,Float,Float)]()
        for i in 0...48 {
            let y = -0.073+0.533*Double(i)/48
            let row = Int((0.745-y)*512/1.8)
            let radius = (span(0,row)+span(2,row))*0.25
            let taper = min(1,max(0,(y-0.384)/0.076))
            let width = min(0.237,max(0.133,radius))
            let depth = min(0.168,max(0.089,span(1,row)*0.5))
            cross.append((Float(y),Float(width+(0.074-width)*taper*taper),
                          Float(depth+(0.075-depth)*taper*taper)))
        }
        // Reject abrupt silhouette changes from sleeves merging with the
        // trunk. Keep the central rows measured and blend the ends into the rig.
        rings = cross.indices.map { i in
            let y = cross[i].0
            var width:Float = 0, depth:Float = 0
            for j in -3...3 {
                let sample = cross[min(48,max(0,i+j))]
                let weight = Float(4-abs(j))/16
                width += weight*sample.1
                depth += weight*sample.2
            }
            return (y,width,depth)
        }
        guard let ctx = CGContext(data:nil,width:512,height:256,bitsPerComponent:8,bytesPerRow:2048,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
            let back = views[2].pixels.cropping(to:CGRect(x:0,y:5,width:256,height:56))
        else { throw PortraitFit.Failure.outline("texture") }
        rearHair = back
        // Cylindrical atlas. Blend towards the profile on both flanks.
        for col in 0..<512 {
            let a = Double(col)*2*Double.pi/512
            let x = cos(a), z = sin(a)
            let row = CGRect(x:col,y:0,width:1,height:256)
            func draw(_ index:Int,_ u:Double,_ alpha:Double) {
                if let strip = views[index].pixels.cropping(to:CGRect(x:Int(127+124*u),y:0,width:1,height:256)) {
                    ctx.setAlpha(alpha)
                    ctx.draw(strip,in:row)
                }
            }
            draw(z >= 0 ? 0 : 2,z >= 0 ? x : -x,1)
            draw(1,z,pow(abs(x),4))
        }
        // Remove part of the broad lighting gradient already baked into
        // the shirt photograph before the scene lights illuminate it again.
        // A wrapped box filter keeps the cylindrical seam continuous.
        if let data = ctx.data?.assumingMemoryBound(to:UInt8.self) {
            let width = 512, height = 256, radius = 18
            var horizontal = [Float](repeating:0,count:width*height)
            func luma(_ x:Int,_ y:Int) -> Float {
                let i = (y*width+((x+width)%width))*4
                return (Float(data[i])*2+Float(data[i+1])*5+Float(data[i+2]))/8
            }
            var total:Float = 0
            for y in 0..<height {
                var sum:Float = 0
                for x in -radius...radius { sum += luma(x,y) }
                for x in 0..<width {
                    let mean = sum/Float(2*radius+1)
                    horizontal[y*width+x] = mean
                    if (110..<210).contains(y) { total += mean }
                    sum += luma(x+radius+1,y)-luma(x-radius,y)
                }
            }
            let target = total/Float(100*width)
            for x in 0..<width {
                var sum:Float = 0
                for y in 75...111 { sum += horizontal[y*width+x] }
                for y in 93...236 {
                    let mean = sum/Float(2*radius+1)
                    let gain = min(1.28,max(0.79,1+0.66*(target-mean)/max(28,mean)))
                    for c in 0..<3 {
                        let i = (y*width+x)*4+c
                        data[i] = UInt8(clamping:Int((Float(data[i])*gain).rounded()))
                    }
                    sum += horizontal[(y+radius+1)*width+x]-horizontal[(y-radius)*width+x]
                }
            }
        }
        guard let texture = ctx.makeImage() else { throw PortraitFit.Failure.outline("shirt") }
        shirt = texture
    }
}
