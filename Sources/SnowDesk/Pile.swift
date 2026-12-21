import SpriteKit

/// A heightmap of settled snow sitting on a horizontal ledge (a window's top edge, or the screen bottom).
/// Local coordinates: x from 0 to `width`, y up from the ledge.
final class Pile {
    static let colW: CGFloat = 3

    private(set) var heights: [CGFloat]
    var exposed: [Bool]
    var maxHeight: CGFloat
    /// Steepest step between neighbouring columns before snow slumps (raised while ploughing so walls hold).
    var maxSlope: CGFloat { ploughsActive > 0 ? 12 : 1.3 }
    /// Ploughs currently cutting this pile; while > 0 the cut walls are allowed to stand.
    var ploughsActive = 0
    let node = SKShapeNode()
    var dirty = true

    /// Height at which a drift breaks loose and slides off (re-rolled after every slide).
    private var avalancheAt: CGFloat = .random(in: 15...21)
    private var spillLeft: CGFloat = 0
    private var spillRight: CGFloat = 0

    init(width: CGFloat, maxHeight: CGFloat) {
        self.width = width
        let n = max(1, Int(ceil(width / Pile.colW)))
        heights = Array(repeating: 0, count: n)
        exposed = Array(repeating: true, count: n)
        self.maxHeight = maxHeight
        node.fillColor = NSColor(calibratedWhite: 1, alpha: 0.97)
        // Do not tessellate a second stroked mesh for every snow deposit.
        node.strokeColor = .clear
        node.lineWidth = 0
        node.isAntialiased = true
    }

    var count: Int { heights.count }
    private(set) var width: CGFloat
    private(set) var hasSnow = false

    func center(_ index: Int) -> CGFloat {
        let left = CGFloat(index) * Self.colW
        return (left + min(width, left + Self.colW)) / 2
    }
    var isEmpty: Bool { !heights.contains { $0 > 0.3 } }

    func column(forLocalX x: CGFloat) -> Int? {
        guard x >= 0, x < width else { return nil }
        let c = Int(x / Pile.colW)
        return (c >= 0 && c < heights.count) ? c : nil
    }

    func height(at c: Int) -> CGFloat { heights[c] }

    func resize(to width: CGFloat) {
        guard width != self.width else { return }
        self.width = width
        dirty = true
        let n = max(1, Int(ceil(width / Pile.colW)))
        guard n != heights.count else { return }
        let old = heights
        heights = (0..<n).map { i in
            let src = Int(CGFloat(i) / CGFloat(n) * CGFloat(old.count))
            return old[min(src, old.count - 1)]
        }
        exposed = Array(repeating: true, count: n)
        dirty = true
    }

    func deposit(column c: Int, amount: CGFloat) {
        hasSnow = true
        heights[c] += amount * 0.5
        let side = amount * 0.25
        if c > 0, exposed[c - 1] { heights[c - 1] += side } else { heights[c] += side }
        if c + 1 < heights.count, exposed[c + 1] { heights[c + 1] += side } else { heights[c] += side }
        dirty = true
    }

    func setHeight(_ c: Int, _ h: CGFloat) {
        if h > 0 { hasSnow = true }
        heights[c] = max(0, h)
        dirty = true
    }

    /// Lifts `fraction` of the snow off every column; returns (localX, amount lifted).
    func loft(fraction: CGFloat) -> [(x: CGFloat, h: CGFloat)] {
        var out: [(CGFloat, CGFloat)] = []
        for i in heights.indices where heights[i] > 0.6 {
            let r = heights[i] * fraction
            heights[i] -= r
            out.append((center(i), r))
        }
        if !out.isEmpty { dirty = true }
        return out
    }

    /// If the drift has grown past its breaking point, a slab around the tallest spot breaks loose.
    /// Returns (localX, amount, direction) samples for the snow that slid off; direction points to the nearer end.
    func checkAvalanche() -> [(x: CGFloat, h: CGFloat, dir: CGFloat)] {
        guard let peak = heights.indices.max(by: { heights[$0] < heights[$1] }),
              heights[peak] >= avalancheAt else { return [] }
        avalancheAt = .random(in: 15...21)
        let half = Int.random(in: 12...40)                       // 36–120 px either side
        let lo = max(0, peak - half), hi = min(heights.count - 1, peak + half)
        let dir: CGFloat = peak < heights.count / 2 ? -1 : 1
        var out: [(CGFloat, CGFloat, CGFloat)] = []
        for i in lo...hi where heights[i] > 1 {
            let edge = 1 - abs(CGFloat(i - peak)) / CGFloat(half + 1)   // breaks deepest at the peak
            let r = heights[i] * (0.35 + 0.45 * edge)
            heights[i] -= r
            out.append((center(i), r, dir))
        }
        dirty = true
        return out
    }

    /// Melts columns whose centre lies within [fromX, toX] (local coordinates).
    func melt(by amount: CGFloat, fromX: CGFloat, toX: CGFloat) {
        let lo = max(0, Int(fromX / Pile.colW)), hi = min(heights.count - 1, Int(toX / Pile.colW))
        guard lo <= hi else { return }
        for i in lo...hi where heights[i] > 0 {
            heights[i] = max(0, heights[i] - amount)
            dirty = true
        }
    }

    func add(_ c: Int, _ amount: CGFloat) {
        hasSnow = true
        heights[c] = min(maxHeight, heights[c] + amount)
        dirty = true
    }

    func clearColumn(_ c: Int) {
        if heights[c] > 0 { heights[c] = 0; dirty = true }
    }

    func melt(by amount: CGFloat) {
        guard hasSnow else { return }
        hasSnow = false
        for i in heights.indices where heights[i] > 0 {
            heights[i] = max(0, heights[i] - amount)
            if heights[i] > 0 { hasSnow = true }
            dirty = true
        }
    }

    /// Removes all snow and returns it as (localX, height) samples so the caller can spawn falling chunks.
    func takeAll() -> [(x: CGFloat, h: CGFloat)] {
        var out: [(CGFloat, CGFloat)] = []
        for i in heights.indices where heights[i] > 0.6 {
            out.append((center(i), heights[i]))
        }
        hasSnow = false
        heights = Array(repeating: 0, count: heights.count)
        dirty = true
        return out
    }

    /// Lets snow slump into a natural slope; snow spills off open ends.
    /// Returns local x positions where a lump of snow fell off the edge.
    func settle(spillsAtEdges: Bool) -> [CGFloat] {
        let n = heights.count
        guard hasSnow, n > 1 else { return [] }
        for _ in 0..<2 {
            for i in 0..<(n - 1) where exposed[i] && exposed[i + 1] {
                let d = heights[i] - heights[i + 1]
                if abs(d) > maxSlope {
                    let m = (abs(d) - maxSlope) / 2 * (d > 0 ? 1 : -1)
                    heights[i] -= m
                    heights[i + 1] += m
                    dirty = true
                }
            }
        }
        for i in 0..<n where heights[i] > maxHeight {
            heights[i] = maxHeight
            dirty = true
        }
        guard spillsAtEdges else { return [] }
        var spills: [CGFloat] = []
        let edgeMax: CGFloat = 3
        if heights[0] > edgeMax {
            spillLeft += heights[0] - edgeMax
            heights[0] = edgeMax
            dirty = true
        }
        if heights[n - 1] > edgeMax {
            spillRight += heights[n - 1] - edgeMax
            heights[n - 1] = edgeMax
            dirty = true
        }
        if spillLeft > 2.5 { spills.append(0); spillLeft = 0 }
        if spillRight > 2.5 { spills.append(width); spillRight = 0 }
        return spills
    }

    func rebuildPathIfNeeded() {
        guard dirty else { return }
        dirty = false
        guard !isEmpty else {
            node.path = nil
            return
        }
        let path = CGMutablePath()
        var inRun = false
        var previous: CGFloat = 0
        let cw = Pile.colW
        for i in heights.indices {
            let h = exposed[i] ? heights[i] : 0
            let x = CGFloat(i) * cw
            if h > 0.3 {
                if !inRun {
                    path.move(to: CGPoint(x: x, y: -0.5))
                    path.addLine(to: CGPoint(x: x, y: min(h, 1.5)))
                    inRun = true
                }
                // Skip interior points along straight or subpixel-flat runs.
                let next = i+1 < count && exposed[i+1] ? heights[i+1] : 0
                if previous <= 0.3 || next <= 0.3 || abs(2*h-previous-next) > 0.08 || i%4 == 0 {
                    path.addLine(to: CGPoint(x: center(i), y: h))
                }
            } else if inRun {
                path.addLine(to: CGPoint(x: x, y: -0.5))
                path.closeSubpath()
                inRun = false
            }
            previous = h
        }
        if inRun {
            path.addLine(to: CGPoint(x: width, y: -0.5))
            path.closeSubpath()
        }
        node.path = path
    }
}
