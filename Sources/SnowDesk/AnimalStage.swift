import SpriteKit
import SceneKit

/// The shared camera holds wildlife and larger cat groups. All positions
/// use screen points, independent of backing scale.
final class AnimalStage {
    let scene = SCNScene()
    let camera = SCNNode()
    let actors = SCNNode()
    private weak var viewport: PetViewport?
    private(set) var motion: CatMotionView?

    func addCat(_ node: SCNNode) {
        if let motion { motion.add(node) }
        else { actors.addChildNode(node) }
    }

    init(size: CGSize) {
        scene.background.contents = NSColor.clear
        scene.rootNode.addChildNode(actors)
        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.projectionDirection = .vertical
        camera.camera?.orthographicScale = Double(size.height/2)
        camera.camera?.zFar = 1600
        camera.simdPosition = V3(Float(size.width/2), Float(size.height/2), 800)
        scene.rootNode.addChildNode(camera)
        FelineModel.illuminate(scene)
    }

    func attach(to host: SKView) {
        if viewport?.superview === host { return }
        let view = PetViewport(frame:host.bounds)
        view.autoresizingMask = [.width,.height]
        view.backgroundColor = .clear
        view.scene = scene
        view.pointOfView = camera
        view.autoenablesDefaultLighting = false
        view.rendersContinuously = false
        view.isPlaying = false
        view.preferredFramesPerSecond = 30
        host.addSubview(view)
        viewport = view
        if MTLCreateSystemDefaultDevice() != nil {
            let cats = CatMotionView(frame:host.bounds,shared:actors)
            cats.autoresizingMask = [.width,.height]
            host.addSubview(cats)
            motion = cats
        }
    }

    func setRate(_ fps: Int) {
        motion?.setRate(fps)
        if viewport?.preferredFramesPerSecond != fps { viewport?.preferredFramesPerSecond = fps }
    }

    func refresh(dt: TimeInterval) {
        motion?.drawPoses(dt:dt)
        guard let viewport else { return }
        let empty = actors.childNodes.isEmpty
        if viewport.isHidden != empty { viewport.isHidden = empty }
    }
}

/// Measure CPU seconds across all threads against monotonic wall time.
/// Pick the highest practical refresh rate without turning off any effects.
struct FrameBudget {
    // Smooth first: Balanced never drops below 20 fps (Battery Saver may go lower),
    // and only slows down when SnowDesk itself uses more than ~12% of one core.
    private static let rates = [6,8,10,12,15,20,24,30]
    private var last: (wall: Double,cpu: Double)?
    private var spare = 0
    private(set) var fps = 30

    mutating func reset() { last = nil; spare = 0 }

    mutating func sample(wall: Double, cpu: Double, mode: Performance) -> Int {
        if mode == .smooth { reset(); return mode.fps }
        let ceiling = mode == .saver ? 12 : 30
        let floor = mode == .saver ? 6 : 20
        fps = max(floor, min(ceiling,fps))
        guard let previous = last, wall-previous.wall < 6 else {
            last = (wall,cpu)
            return fps
        }
        let duration = wall-previous.wall
        guard duration >= 1.4 else { return fps }
        last = (wall,cpu)
        let use = max(0,cpu-previous.cpu)/duration
        let budget = mode == .saver ? 0.06 : 0.12
        if use > budget * 1.15 {
            let available = Double(fps)*budget/use
            // Drop a single step on a transient burst, then measure again.
            let lower = Self.rates.last(where: { $0 < fps }) ?? Self.rates[0]
            let requested = Self.rates.last(where: { Double($0) <= available }) ?? Self.rates[0]
            fps = max(floor, max(lower,requested))
            spare = 0
        } else if use < budget * 0.8 {
            spare += 1
            if spare >= 2, let next = Self.rates.first(where: { $0 > fps && $0 <= ceiling }),
               use*Double(next)/Double(fps) < budget {
                fps = next
                spare = 0
            }
        } else { spare = 0 }
        return fps
    }

    static func processSeconds() -> Double {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF,&usage) == 0 else { return 0 }
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) +
               Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec)*1e-6
    }
}



/// Keep one or two cats in small live 3D views. The compositor moves each
/// view between simulation steps without a CPU readback. Larger groups share
/// the main camera to bound the number of renderers per display.
final class CatMotionView: NSView {
    private struct Actor {
        let node: SCNNode
        let view: PetViewport
        let camera: SCNNode
    }
    private let shared: SCNNode
    private var actors: [Actor] = []
    private var grouped: [SCNNode] = []
    private var fps = 30
    private(set) var glides = 0
    var count: Int { actors.count + grouped.count }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    init(frame: CGRect, shared: SCNNode) {
        self.shared = shared
        super.init(frame:frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func add(_ node: SCNNode) {
        if !grouped.isEmpty || actors.count >= 2 {
            for actor in actors where actor.node.parent != nil {
                shared.addChildNode(actor.node)
                grouped.append(actor.node)
            }
            actors.forEach { $0.view.removeFromSuperview() }
            actors.removeAll()
            shared.addChildNode(node)
            grouped.append(node)
            return
        }
        let scene = SCNScene()
        scene.background.contents = NSColor.clear
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.projectionDirection = .vertical
        camera.camera?.zFar = 1600
        scene.rootNode.addChildNode(camera)
        scene.rootNode.addChildNode(node)
        FelineModel.illuminate(scene)
        let view = PetViewport(frame:.zero)
        view.wantsLayer = true
        view.backgroundColor = .clear
        view.autoenablesDefaultLighting = false
        view.rendersContinuously = false
        view.isPlaying = false
        view.preferredFramesPerSecond = fps
        view.scene = scene
        view.pointOfView = camera
        addSubview(view)
        actors.append(Actor(node:node,view:view,camera:camera))
    }

    func setRate(_ rate: Int) {
        guard fps != rate else { return }
        fps = rate
        for actor in actors { actor.view.preferredFramesPerSecond = rate }
    }

    func displayedFoot(of node: SCNNode) -> CGPoint? {
        guard let view = actors.first(where:{ $0.node === node })?.view,
              let frame = view.layer?.presentation()?.frame, !frame.isEmpty else { return nil }
        return CGPoint(x:frame.midX,y:frame.midY-CGFloat(node.simdScale.x)*0.8)
    }

    func drawPoses(dt: TimeInterval) {
        grouped.removeAll { $0.parent == nil }
        if !grouped.isEmpty && grouped.count <= 2 {
            let nodes = grouped
            grouped.removeAll()
            nodes.forEach { add($0) }
        }
        actors.removeAll { actor in
            if actor.node.parent != nil { return false }
            actor.view.removeFromSuperview()
            return true
        }
        for actor in actors {
            let node = actor.node, view = actor.view
            if view.isHidden != node.isHidden { view.isHidden = node.isHidden }
            guard !node.isHidden else { continue }
            let unit = node.simdScale.x
            let side = ceil(CGFloat(unit)*3.2)*2
            let target = node.simdPosition + V3(0,unit*0.8,800)
            let origin = CGPoint(x:CGFloat(target.x)-side/2,y:CGFloat(target.y)-side/2)
            let resize = view.frame.width != side
            if resize {
                actor.camera.camera?.orthographicScale = Double(side/2)
                view.setFrameSize(CGSize(width:side,height:side))
            }
            if actor.camera.simdPosition != target { actor.camera.simdPosition = target }
            let distance = hypot(origin.x-view.frame.minX,origin.y-view.frame.minY)
            guard resize || distance > 0.01 else { continue }
            let old = view.layer?.presentation()?.position ?? view.layer?.position
            view.setFrameOrigin(origin)
            guard let part = view.layer, let old, !resize, dt > 0,
                  distance < CGFloat(unit)*4, node.name != "dragging" else {
                view.layer?.removeAnimation(forKey:"travel")
                continue
            }
            let glide = CABasicAnimation(keyPath:"position")
            glide.fromValue = NSValue(point:old)
            glide.toValue = NSValue(point:part.position)
            glide.duration = min(0.21,dt)
            glide.timingFunction = CAMediaTimingFunction(name:.linear)
            part.add(glide,forKey:"travel")
            glides += 1
        }
    }

    func drawSnapshot(in context: CGContext, scale: CGSize) {
        let transform = CGAffineTransform(scaleX:scale.width,y:scale.height)
        for actor in actors where !actor.view.isHidden {
            if let image = actor.view.snapshot().cgImage(forProposedRect:nil,context:nil,hints:nil) {
                context.draw(image,in:actor.view.frame.applying(transform))
            }
        }
        for case let thread as CAShapeLayer in layer?.sublayers ?? [] {
            context.saveGState()
            context.concatenate(transform)
            thread.render(in:context)
            context.restoreGState()
        }
        for part in layer?.sublayers ?? [] where part.name == "yarn" {
            guard let content = part.contents, CFGetTypeID(content as CFTypeRef) == CGImage.typeID else { continue }
            let rect = part.bounds.offsetBy(dx:part.position.x-part.bounds.midX,dy:part.position.y-part.bounds.midY)
            context.draw(content as! CGImage,in:rect.applying(transform))
        }
    }
}
