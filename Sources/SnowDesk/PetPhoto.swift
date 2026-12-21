import AppKit
import CoreImage
import Vision

struct RGB: Codable, Equatable, Hashable {
    var r: Double
    var g: Double
    var b: Double
}

enum FurPattern: String, Codable, CaseIterable {
    case solid, tabby, tuxedo, calico, tortoiseshell, bicolor, pointed, spotted
}

struct PetLook: Codable, Equatable {
    var species: String
    var base: RGB
    var secondary: RGB
    var belly: RGB
    var eyes: RGB
    var pattern: FurPattern
    var patternStrength: Double
    var confidence: Double
}

enum PetPhotoError: Error {
    case unreadableImage
    case noPetFound
}

enum PetPhoto {
    static func cutout(from imageURL: URL) async throws -> CGImage {
        try await Task.detached(priority: .userInitiated) {
            let image = try load(imageURL)
            return try maskedCutout(image)
        }.value
    }

    static func analyze(imageURL: URL) async throws -> PetLook {
        try await Task.detached(priority: .userInitiated) {
            let image = try load(imageURL)
            return try look(of: image)
        }.value
    }

    static func recolor(sprite: CGImage, look: PetLook, templateRoles: [RGB: String]) -> CGImage {
        if Thread.isMainThread {
            return DispatchQueue.global(qos: .userInitiated).sync {
                recolorOffMain(sprite, look: look, templateRoles: templateRoles)
            }
        }
        return recolorOffMain(sprite, look: look, templateRoles: templateRoles)
    }
}

private struct Sample {
    var rgb: RGB
    var lab: Lab
    var x: Int
    var y: Int
}

private struct Lab {
    var l, a, b: Double
}

private struct Cluster {
    var sum: Lab
    var count: Int
    var rgbSum: RGB
    var center: Lab { Lab(l: sum.l / Double(count), a: sum.a / Double(count), b: sum.b / Double(count)) }
    var rgb: RGB {
        RGB(r: rgbSum.r / Double(count), g: rgbSum.g / Double(count), b: rgbSum.b / Double(count))
    }
}

private func load(_ url: URL) throws -> CGImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        throw PetPhotoError.unreadableImage
    }
    return image
}

private func maskedCutout(_ image: CGImage) throws -> CGImage {
    let seen = try vision(image)
    guard seen.animal != nil || seen.masked != nil else { throw PetPhotoError.noPetFound }
    let extracted = seen.masked ?? boxCutout(image, box: seen.animalBox)
    guard let extracted else { throw PetPhotoError.noPetFound }
    return clearCorners(trim(extracted) ?? extracted)
}

private func look(of image: CGImage) throws -> PetLook {
    let seen = try vision(image)
    guard seen.animal != nil || seen.masked != nil else { throw PetPhotoError.noPetFound }
    let subject = seen.masked ?? boxCutout(image, box: seen.animalBox) ?? image
    let samples = furSamples(subject)
    guard samples.count >= 24 else { throw PetPhotoError.noPetFound }
    var clusters = kMeans(samples, k: 5)
    let total = clusters.reduce(0) { $0 + $1.count }
    clusters = clusters.filter { Double($0.count) / Double(total) >= 0.06 }
    guard let baseCluster = clusters.max(by: { $0.count < $1.count }) else { throw PetPhotoError.noPetFound }
    let sizeable = clusters.filter { Double($0.count) / Double(total) >= 0.1 }
    let bellyCluster = sizeable.max { $0.center.l < $1.center.l } ?? baseCluster
    let secondaryCluster = sizeable.max { contrast($0.center, baseCluster.center) < contrast($1.center, baseCluster.center) } ?? baseCluster
    let pattern = classify(clusters: sizeable.isEmpty ? [baseCluster] : sizeable, samples: samples, base: baseCluster, width: subject.width, height: subject.height)
    let species = seen.species
    let eyes = seen.eye ?? (species == "dog" ? RGB(r: 0.35, g: 0.22, b: 0.12) : RGB(r: 0.45, g: 0.62, b: 0.28))
    let same = contrast(secondaryCluster.center, baseCluster.center) < 8
    return PetLook(
        species: species,
        base: clamp(baseCluster.rgb),
        secondary: same ? clamp(baseCluster.rgb) : clamp(secondaryCluster.rgb),
        belly: clamp(bellyCluster.rgb),
        eyes: eyes,
        pattern: pattern.kind,
        patternStrength: pattern.strength,
        confidence: min(1, seen.confidence * (samples.count > 200 ? 1 : 0.7))
    )
}

private struct Seen {
    var species: String
    var confidence: Double
    var animal: VNRecognizedObjectObservation?
    var animalBox: CGRect?
    var masked: CGImage?
    var eye: RGB?
}

private func vision(_ image: CGImage) throws -> Seen {
    let animals = VNRecognizeAnimalsRequest()
    let mask = VNGenerateForegroundInstanceMaskRequest()
    let handler = VNImageRequestHandler(cgImage: image, options: [:])
    try handler.perform([animals, mask])
    let animal = (animals.results ?? []).max { $0.labels.first?.confidence ?? 0 < $1.labels.first?.confidence ?? 0 }
    let label = animal?.labels.first
    let name = label?.identifier.lowercased() ?? ""
    let species = name.contains("dog") ? "dog" : (name.contains("cat") ? "cat" : "unknown")
    var masked: CGImage?
    if let observation = mask.results?.first {
        let buffer = try observation.generateMaskedImage(
            ofInstances: observation.allInstances,
            from: handler,
            croppedToInstancesExtent: true
        )
        masked = cgImage(buffer)
    }
    let box = animal.map { VNImageRectForNormalizedRect($0.boundingBox, image.width, image.height) }
    return Seen(species: species, confidence: Double(label?.confidence ?? 0.4), animal: animal, animalBox: box, masked: masked, eye: nil)
}

private func furSamples(_ image: CGImage) -> [Sample] {
    guard let pixels = pixels(of: image) else { return [] }
    var out: [Sample] = []
    let step = max(1, Int(sqrt(Double(pixels.count) / 5000)))
    for (index, pixel) in pixels.enumerated() where index % step == 0 {
        guard pixel.a > 40 else { continue }
        let rgb = RGB(r: Double(pixel.r) / 255, g: Double(pixel.g) / 255, b: Double(pixel.b) / 255)
        let lab = toLab(rgb)
        let chroma = hypot(lab.a, lab.b)
        if lab.l > 94 && chroma < 10 { continue }
        if lab.l < 8 { continue }
        let x = index % image.width
        let y = index / image.width
        out.append(Sample(rgb: rgb, lab: lab, x: x, y: y))
    }
    return out
}

private func kMeans(_ samples: [Sample], k: Int) -> [Cluster] {
    guard !samples.isEmpty else { return [] }
    let k = min(k, samples.count)
    var centers = (0..<k).map { samples[samples.count * $0 / k].lab }
    var owned = Array(repeating: 0, count: samples.count)
    for _ in 0..<10 {
        var next = (0..<k).map { _ in Cluster(sum: Lab(l: 0, a: 0, b: 0), count: 0, rgbSum: RGB(r: 0, g: 0, b: 0)) }
        for (i, sample) in samples.enumerated() {
            var best = 0
            var bestD = Double.greatestFiniteMagnitude
            for (c, center) in centers.enumerated() {
                let d = contrast(sample.lab, center)
                if d < bestD { bestD = d; best = c }
            }
            owned[i] = best
            next[best].sum.l += sample.lab.l
            next[best].sum.a += sample.lab.a
            next[best].sum.b += sample.lab.b
            next[best].rgbSum.r += sample.rgb.r
            next[best].rgbSum.g += sample.rgb.g
            next[best].rgbSum.b += sample.rgb.b
            next[best].count += 1
        }
        var moved = false
        for c in 0..<k where next[c].count > 0 {
            let center = next[c].center
            if contrast(center, centers[c]) > 0.4 { moved = true }
            centers[c] = center
        }
        if !moved { return next.filter { $0.count > 0 } }
    }
    return centers.indices.compactMap { c -> Cluster? in
        let members = samples.enumerated().filter { owned[$0.offset] == c }.map(\.element)
        guard !members.isEmpty else { return nil }
        return Cluster(
            sum: Lab(l: members.reduce(0) { $0 + $1.lab.l }, a: members.reduce(0) { $0 + $1.lab.a }, b: members.reduce(0) { $0 + $1.lab.b }),
            count: members.count,
            rgbSum: RGB(r: members.reduce(0) { $0 + $1.rgb.r }, g: members.reduce(0) { $0 + $1.rgb.g }, b: members.reduce(0) { $0 + $1.rgb.b })
        )
    }
}

private func classify(clusters: [Cluster], samples: [Sample], base: Cluster, width: Int, height: Int) -> (kind: FurPattern, strength: Double) {
    let total = Double(clusters.reduce(0) { $0 + $1.count })
    func share(_ match: (Cluster) -> Bool) -> Double {
        Double(clusters.filter(match).reduce(0) { $0 + $1.count }) / total
    }
    let black = share { $0.center.l < 28 }
    let white = share { $0.center.l > 78 && hypot($0.center.a, $0.center.b) < 14 }
    let orange = share { $0.center.a > 10 && $0.center.b > 18 && $0.center.l > 28 && $0.center.l < 78 }
    if black > 0.18 && white > 0.18 { return (.tuxedo, min(1, black + white)) }
    if white > 0.12 && orange > 0.12 && black > 0.1 { return (.calico, min(1, white + orange + black) / 2) }
    if orange > 0.2 && black > 0.12 && white < 0.1 { return (.tortoiseshell, min(1, orange + black) / 2) }
    let stripes = stripeEnergy(samples: samples, base: base.center)
    if stripes > 4 { return (.tabby, min(1, stripes / 16)) }
    if clusters.count == 2 { return (.bicolor, min(1, contrast(clusters[0].center, clusters[1].center) / 40)) }
    if pointed(samples, width: width, height: height) { return (.pointed, 0.6) }
    if spotted(samples: samples, base: base.center) { return (.spotted, 0.55) }
    return (.solid, 0.15)
}

private func stripeEnergy(samples: [Sample], base: Lab) -> Double {
    let near = samples.filter {
        let da = $0.lab.a - base.a
        let db = $0.lab.b - base.b
        return da * da + db * db < 32 * 32
    }
    guard near.count > 30 else { return 0 }
    var jumps: [Double] = []
    let lookup = Dictionary(grouping: near, by: { $0.y })
    for row in lookup.values {
        let sorted = row.sorted { $0.x < $1.x }
        for i in 1..<sorted.count where sorted[i].x - sorted[i - 1].x < 8 {
            jumps.append(abs(sorted[i].lab.l - sorted[i - 1].lab.l))
        }
    }
    guard jumps.count > 8 else { return 0 }
    let meanSquare = jumps.reduce(0) { $0 + $1 * $1 } / Double(jumps.count)
    return meanSquare.squareRoot()
}

private func pointed(_ samples: [Sample], width: Int, height: Int) -> Bool {
    guard width > 8, height > 8 else { return false }
    func mean(_ pick: (Sample) -> Bool) -> Double? {
        let group = samples.filter(pick)
        guard group.count > 8 else { return nil }
        return group.reduce(0) { $0 + $1.lab.l } / Double(group.count)
    }
    guard let mid = mean({ abs($0.x - width / 2) < width / 5 && abs($0.y - height / 2) < height / 5 }),
          let edge = mean({ $0.y < height / 6 || $0.x < width / 8 || $0.x > width * 7 / 8 }) else { return false }
    return edge + 12 < mid
}

private func spotted(samples: [Sample], base: Lab) -> Bool {
    let dark = samples.filter { $0.lab.l + 12 < base.l && contrast($0.lab, base) > 10 }
    func key(_ x: Int, _ y: Int) -> Int { x &* 4096 &+ y }
    let cells = Set(dark.map { key($0.x / 8, $0.y / 8) })
    guard cells.count > 6 else { return false }
    var seen = Set<Int>()
    var blobs = 0
    var largest = 0
    for start in cells where !seen.contains(start) {
        var stack = [start]
        var size = 0
        while let cell = stack.popLast() {
            guard cells.contains(cell), seen.insert(cell).inserted else { continue }
            size += 1
            let x = cell / 4096
            let y = cell % 4096
            stack.append(key(x + 1, y))
            stack.append(key(x - 1, y))
            stack.append(key(x, y + 1))
            stack.append(key(x, y - 1))
        }
        blobs += 1
        largest = max(largest, size)
    }
    return blobs >= 6 && largest <= 4
}

private func recolorOffMain(_ sprite: CGImage, look: PetLook, templateRoles: [RGB: String]) -> CGImage {
    let roles = templateRoles.isEmpty ? [RGB(r: 0, g: 0, b: 0): "outline"] : templateRoles
    guard var pixels = pixels(of: sprite) else { return sprite }
    for i in pixels.indices {
        guard pixels[i].a > 0 else { continue }
        let rgb = RGB(r: Double(pixels[i].r) / 255, g: Double(pixels[i].g) / 255, b: Double(pixels[i].b) / 255)
        let nearest = roles.keys.min { distance($0, rgb) < distance($1, rgb) } ?? rgb
        let role = roles[nearest] ?? "base"
        if role == "outline" {
            let dark = min(rgb.r, min(rgb.g, rgb.b))
            let v = UInt8(min(255, dark * 255 * 0.35))
            pixels[i].r = v
            pixels[i].g = v
            pixels[i].b = v
            continue
        }
        let target: RGB
        switch role {
        case "secondary": target = look.secondary
        case "belly": target = look.belly
        case "eyes": target = look.eyes
        default: target = look.base
        }
        let scale = luminance(nearest) > 0.04 ? luminance(rgb) / luminance(nearest) : 1
        let shifted = RGB(r: target.r * scale, g: target.g * scale, b: target.b * scale)
        let byte = clamp(shifted)
        pixels[i].r = UInt8(min(255, max(0, byte.r * 255)).rounded())
        pixels[i].g = UInt8(min(255, max(0, byte.g * 255)).rounded())
        pixels[i].b = UInt8(min(255, max(0, byte.b * 255)).rounded())
    }
    return bitmap(pixels, width: sprite.width, height: sprite.height) ?? sprite
}

private struct Pix {
    var r, g, b, a: UInt8
}

private func pixels(of image: CGImage) -> [Pix]? {
    let w = image.width, h = image.height
    var data = [UInt8](repeating: 0, count: w * h * 4)
    guard let ctx = CGContext(
        data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    var out: [Pix] = []
    out.reserveCapacity(w * h)
    for i in stride(from: 0, to: data.count, by: 4) {
        let a = data[i + 3]
        if a == 0 {
            out.append(Pix(r: 0, g: 0, b: 0, a: 0))
        } else {
            let af = Double(a)
            out.append(Pix(
                r: UInt8(min(255, Double(data[i]) / af * 255)),
                g: UInt8(min(255, Double(data[i + 1]) / af * 255)),
                b: UInt8(min(255, Double(data[i + 2]) / af * 255)),
                a: a
            ))
        }
    }
    return out
}

private func bitmap(_ pixels: [Pix], width: Int, height: Int) -> CGImage? {
    var data = [UInt8](repeating: 0, count: width * height * 4)
    for (i, p) in pixels.enumerated() {
        let a = Double(p.a) / 255
        data[i * 4] = UInt8(Double(p.r) * a)
        data[i * 4 + 1] = UInt8(Double(p.g) * a)
        data[i * 4 + 2] = UInt8(Double(p.b) * a)
        data[i * 4 + 3] = p.a
    }
    let space = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: &data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    return ctx.makeImage()
}

private func trim(_ image: CGImage) -> CGImage? {
    guard let pixels = pixels(of: image) else { return nil }
    let w = image.width, h = image.height
    var minX = w, minY = h, maxX = 0, maxY = 0
    for y in 0..<h {
        for x in 0..<w where pixels[y * w + x].a > 12 {
            minX = min(minX, x); maxX = max(maxX, x)
            minY = min(minY, y); maxY = max(maxY, y)
        }
    }
    guard maxX >= minX, maxY >= minY else { return nil }
    return image.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1))
}

private func clearCorners(_ image: CGImage) -> CGImage {
    guard var pixels = pixels(of: image), image.width > 2, image.height > 2 else { return image }
    let w = image.width, h = image.height
    for (x, y) in [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)] {
        pixels[y * w + x].a = 0
    }
    return bitmap(pixels, width: w, height: h) ?? image
}

private func boxCutout(_ image: CGImage, box: CGRect?) -> CGImage? {
    guard let box, box.width > 4, box.height > 4 else { return nil }
    let rect = box.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
    guard let cropped = image.cropping(to: rect.integral) else { return nil }
    guard let pixels = pixels(of: cropped) else { return cropped }
    let w = cropped.width, h = cropped.height
    var out = pixels
    let cx = Double(w) / 2, cy = Double(h) / 2
    for y in 0..<h {
        for x in 0..<w {
            let nx = (Double(x) - cx) / cx
            let ny = (Double(y) - cy) / cy
            if nx * nx + ny * ny > 1 { out[y * w + x].a = 0 }
        }
    }
    return bitmap(out, width: w, height: h)
}

private func cgImage(_ buffer: CVPixelBuffer) -> CGImage? {
    let ci = CIImage(cvPixelBuffer: buffer)
    let context = CIContext(options: nil)
    return context.createCGImage(ci, from: ci.extent)
}

private func toLab(_ rgb: RGB) -> Lab {
    func lin(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    let r = lin(rgb.r), g = lin(rgb.g), b = lin(rgb.b)
    func f(_ t: Double) -> Double { t > 0.008856 ? pow(t, 1.0 / 3) : (7.787 * t + 16.0 / 116) }
    let x = f((0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047)
    let y = f((0.2126729 * r + 0.7151522 * g + 0.0721750 * b))
    let z = f((0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883)
    return Lab(l: 116 * y - 16, a: 500 * (x - y), b: 200 * (y - z))
}

private func contrast(_ p: Lab, _ q: Lab) -> Double {
    let dl = p.l - q.l, da = p.a - q.a, db = p.b - q.b
    return sqrt(dl * dl + da * da + db * db)
}

private func distance(_ p: RGB, _ q: RGB) -> Double {
    let dr = p.r - q.r, dg = p.g - q.g, db = p.b - q.b
    return dr * dr + dg * dg + db * db
}

private func luminance(_ rgb: RGB) -> Double { 0.2126 * rgb.r + 0.7152 * rgb.g + 0.0722 * rgb.b }

private func clamp(_ rgb: RGB) -> RGB {
    func c(_ v: Double) -> Double { min(1, max(0, v)) }
    return RGB(r: c(rgb.r), g: c(rgb.g), b: c(rgb.b))
}
