import SpriteKit
import SceneKit

/// The shared camera holds wildlife and larger cat groups. All positions
/// use screen points, independent of backing scale.
final class AnimalStage {
    let scene = SCNScene()
    let camera = SCNNode()
    let actors = SCNNode()
    private weak var viewport: PetViewport?
    private weak var host: SKView?
    private var sharedRate = 10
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
        if self.host === host { return }
        self.host = host
        if let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() {
            let cats = CatMotionView(frame:host.bounds,shared:actors,queue:queue)
            cats.autoresizingMask = [.width,.height]
            host.addSubview(cats)
            motion = cats
        }
    }

    // A second full-display SceneKit view has its own display link even
    // when nothing is on that stage. Create it only for shared actors.
    private func attachShared(to host: SKView) {
        let view = PetViewport(frame:host.bounds)
        view.autoresizingMask = [.width,.height]
        view.backgroundColor = .clear
        view.scene = scene
        view.pointOfView = camera
        view.autoenablesDefaultLighting = false
        view.rendersContinuously = false
        view.isPlaying = false
        view.preferredFramesPerSecond = sharedRate
        host.addSubview(view,positioned:.below,relativeTo:motion)
        viewport = view
    }

    func setRate(_ fps: Int) {
        sharedRate = fps
        if viewport?.preferredFramesPerSecond != fps { viewport?.preferredFramesPerSecond = fps }
    }

    func refresh(dt: TimeInterval) {
        motion?.drawPoses(dt:dt)
        let empty = actors.childNodes.isEmpty
        if viewport == nil, !empty, let host { attachShared(to:host) }
        guard let viewport else { return }
        if viewport.isHidden != empty { viewport.isHidden = empty }
    }
}

/// Keep some of the one-second CPU allowance for overlays, AX and window
/// changes. Only optional in-between draws spend this reserve. Never stop
/// advancing the cat or the compositor when another thread is busy.
struct PoseBudget {
    private var previous: (wall: Double, cpu: Double)?
    private var excess = 0.0
    private var lastSurfaceCount: Int?
    private var settleUntil = 0.0

    mutating func interval(wall: Double, cpu: Double, rate: Int, surfaces: Int = 0) -> Double {
        // New windows and tab strips arrive in batches. Leave room for
        // their geometry and the first poses after a pause or idle spell.
        if lastSurfaceCount != surfaces || wall-(previous?.wall ?? wall) >= 0.5 {
            lastSurfaceCount = surfaces
            settleUntil = wall+0.65
        }
        let normal = 1.0/Double(wall < settleUntil ? min(rate,12) : rate)
        defer { previous = (wall,cpu) }
        guard let last = previous, wall >= last.wall, wall-last.wall < 0.5, cpu >= last.cpu else {
            excess = 0
            return normal
        }
        // Account for work across all threads since the preceding draw.
        // At most 14 ms of debt, paid back as soon as pressure subsides.
        excess = min(0.014,max(0,excess+(cpu-last.cpu)-0.062*(wall-last.wall)))
        return min(0.125,normal + excess*3)
    }
}

/// Measure CPU seconds across all threads against monotonic wall time.
/// Pick the highest practical refresh rate without turning off any effects.
struct FrameBudget {
    // Reserve headroom for short bursts of activity. The compositor
    // continues interpolating travel between simulation updates.
    private static let rates = [6,8,10,12,15,20,24,30]
    private var last: (wall: Double,cpu: Double)?
    private var spare: Double = 0
    private(set) var fps = 10
    private(set) var poseRate = 15
    private var recoverAfter = 0.0

    mutating func reset() {
        last = nil
        spare = 0
        // Allow for the first redraw after a pause before ramping back up.
        fps = 6
        poseRate = 15
        recoverAfter = 0
    }

    mutating func sample(wall: Double, cpu: Double, mode: Performance) -> Int {
        if mode == .smooth { reset(); return mode.fps }
        let ceiling = mode == .saver ? 12 : 30
        let floor = 6
        fps = max(floor, min(ceiling,fps))
        guard let previous = last, wall-previous.wall < 6 else {
            last = (wall,cpu)
            return fps
        }
        let duration = wall-previous.wall
        guard duration >= 0.20 else { return fps }
        last = (wall,cpu)
        let use = max(0,cpu-previous.cpu)/duration
        // The small viewport can keep animating between overlay updates.
        // Give it its own backoff even when the overlay is at its floor.
        if use > 0.058 {
            poseRate = min(poseRate,use > 0.072 ? 12 : 15)
            recoverAfter = wall+2.5
        } else if wall >= recoverAfter && use < 0.042 {
            poseRate = 20
        }
        let budget = mode == .saver ? 0.044 : 0.055
        if use > budget * 1.2 {
            // Respond within a quarter second, before a burst fills a whole
            // second. Hold at the floor during a large redraw.
            if use >= 0.10 { fps = floor }
            else { fps = Self.rates.last(where: { $0 < fps }) ?? floor }
            spare = 0
        } else if use < budget * 0.82 {
            // Only sustained headroom earns a faster rate. A long gap or
            // change of Spaces must not count as many cheap frames.
            spare += min(duration,0.8)
            if spare >= 2.35, let next = Self.rates.first(where: { $0 > fps && $0 <= ceiling }),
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
    // The desktop compositor moves this small live surface. Submit one
    // Metal pass per changed skeleton, never a draw just to move a layer.
    private final class Actor {
        let node: SCNNode
        let surface = CAMetalLayer()
        let host = NSView(frame:.zero)
        let camera: SCNNode
        let renderer: SCNRenderer
        var foot: V3?
        var dirty = true
        private var depth: MTLTexture?

        init(node: SCNNode, camera: SCNNode, scene: SCNScene, device: MTLDevice) {
            self.node = node
            self.camera = camera
            host.layer = surface
            host.wantsLayer = true
            surface.device = device
            surface.isOpaque = false
            surface.pixelFormat = .bgra8Unorm
            surface.framebufferOnly = true
            renderer = SCNRenderer(device:device,options:nil)
            renderer.scene = scene
            renderer.pointOfView = camera
            renderer.autoenablesDefaultLighting = false
        }

        func draw(queue: MTLCommandQueue) {
            guard dirty, !surface.isHidden, !surface.bounds.isEmpty,
                  let target = surface.nextDrawable(), let buffer = queue.makeCommandBuffer() else { return }
            let w = target.texture.width, h = target.texture.height
            if depth?.width != w || depth?.height != h {
                let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.depth32Float,
                                                                    width:w,height:h,mipmapped:false)
                desc.storageMode = .private
                desc.usage = .renderTarget
                depth = queue.device.makeTexture(descriptor:desc)
            }
            guard let depth else { return }
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target.texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColorMake(0,0,0,0)
            pass.colorAttachments[0].storeAction = .store
            pass.depthAttachment.texture = depth
            pass.depthAttachment.loadAction = .clear
            pass.depthAttachment.storeAction = .dontCare
            renderer.render(atTime:CACurrentMediaTime(),viewport:CGRect(x:0,y:0,width:w,height:h),
                            commandBuffer:buffer,passDescriptor:pass)
            buffer.present(target)
            buffer.commit()
            dirty = false
        }
    }

    private let queue: MTLCommandQueue?
    private let shared: SCNNode
    private var actors: [Actor] = []
    private var grouped: [SCNNode] = []
    var poseRate = 15
    private(set) var glides = 0
    var count: Int { actors.count + grouped.count }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    init(frame: CGRect, shared: SCNNode, queue: MTLCommandQueue? = MTLCreateSystemDefaultDevice()?.makeCommandQueue()) {
        self.shared = shared
        self.queue = queue
        super.init(frame:frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func add(_ node: SCNNode) {
        if queue == nil || !grouped.isEmpty || actors.count >= 2 {
            for actor in actors where actor.node.parent != nil {
                if let foot = actor.foot { actor.node.simdPosition = foot }
                shared.addChildNode(actor.node)
                grouped.append(actor.node)
            }
            actors.forEach { $0.host.removeFromSuperview() }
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
        guard let queue else { return }
        let actor = Actor(node:node,camera:camera,scene:scene,device:queue.device)
        addSubview(actor.host)
        actors.append(actor)
    }

    func changed(_ node: SCNNode, drawNow: Bool = false) {
        guard let actor = actors.first(where: { $0.node === node }) else { return }
        actor.dirty = true
        if drawNow, window != nil, let queue { actor.draw(queue:queue) }
    }

    // Keep a dedicated camera and model in local coordinates. Only the
    // compositor needs the desktop position. Shared scenes still use world space.
    func moveViewport(_ node: SCNNode, to foot: V3) -> Bool {
        guard let i = actors.firstIndex(where:{ $0.node === node }) else { return false }
        actors[i].foot = foot
        return true
    }

    func displayedFoot(of node: SCNNode) -> CGPoint? {
        guard let surface = actors.first(where:{ $0.node === node })?.surface,
              let frame = surface.presentation()?.frame, !frame.isEmpty else { return nil }
        return CGPoint(x:frame.midX,y:frame.midY-CGFloat(node.simdScale.x)*0.8)
    }

    // Fast drops and long jumps can cover more than four body units in one
    // low-rate frame. Keep interpolating those without animating a teleport.
    static func travelLimit(unit: CGFloat, dt: TimeInterval) -> CGFloat {
        max(unit*4, min(0.2,CGFloat(dt))*max(1800,unit*48))
    }

    private var arcHeights: [ObjectIdentifier: CGFloat] = [:]

    func trackArc(_ node: SCNNode, rise: CGFloat) {
        if rise > 0.15 { arcHeights[ObjectIdentifier(node)] = rise }
    }

    func drawPoses(dt: TimeInterval) {
        defer { if !arcHeights.isEmpty { arcHeights.removeAll(keepingCapacity:true) } }
        grouped.removeAll { $0.parent == nil }
        if queue != nil && !grouped.isEmpty && grouped.count <= 2 {
            let nodes = grouped
            grouped.removeAll()
            nodes.forEach { add($0) }
        }
        actors.removeAll { actor in
            if actor.node.parent != nil { return false }
            actor.host.removeFromSuperview()
            return true
        }
        guard !actors.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let scale = window?.backingScaleFactor ?? 1
        for actor in actors {
            let node = actor.node, part = actor.surface
            if part.isHidden != node.isHidden {
                part.isHidden = node.isHidden
                actor.dirty = true
            }
            guard !node.isHidden else { continue }
            let unit = node.simdScale.x
            let side = ceil(CGFloat(unit)*3.2)*2
            let target = node.simdPosition + V3(0,unit*0.8,800)
            let foot = actor.foot ?? node.simdPosition
            let center = CGPoint(x:CGFloat(foot.x),y:CGFloat(foot.y+unit*0.8))
            let resize = part.bounds.width != side || part.contentsScale != scale
            if resize {
                actor.camera.camera?.orthographicScale = Double(side/2)
                actor.host.setFrameSize(CGSize(width:side,height:side))
                part.contentsScale = scale
                part.drawableSize = CGSize(width:side*scale,height:side*scale)
                actor.dirty = true
            }
            if actor.camera.simdPosition != target {
                actor.camera.simdPosition = target
                actor.dirty = true
            }
            if window != nil, let queue { actor.draw(queue:queue) }
            let origin = CGPoint(x:center.x-side/2,y:center.y-side/2)
            let distance = hypot(origin.x-actor.host.frame.minX,origin.y-actor.host.frame.minY)
            guard resize || distance > 0.01 else { continue }
            let old = part.presentation()?.position ?? part.position
            actor.host.setFrameOrigin(origin)
            guard !resize, dt > 0,
                  distance < Self.travelLimit(unit:CGFloat(unit),dt:dt), node.name != "dragging" else {
                part.removeAnimation(forKey:"travel")
                continue
            }
            let glide: CAPropertyAnimation
            if let height = arcHeights[ObjectIdentifier(node)] {
                let jump = CAKeyframeAnimation(keyPath:"position")
                let end = part.position
                let sign: CGFloat = isFlipped == part.isGeometryFlipped ? 1 : -1
                jump.values = (0...6).map { i -> NSValue in
                    let u = CGFloat(i)/6
                    let lift = sign*height*4*u*(1-u)
                    return NSValue(point:CGPoint(x:old.x+(end.x-old.x)*u,
                                                 y:old.y+(end.y-old.y)*u+lift))
                }
                glide = jump
            } else {
                let travel = CABasicAnimation(keyPath:"position")
                travel.fromValue = NSValue(point:old)
                travel.toValue = NSValue(point:part.position)
                glide = travel
            }
            glide.duration = min(0.21,dt)
            glide.timingFunction = CAMediaTimingFunction(name:.linear)
            part.add(glide,forKey:"travel")
            glides += 1
        }
    }

    func drawSnapshot(in context: CGContext, scale: CGSize) {
        let transform = CGAffineTransform(scaleX:scale.width,y:scale.height)
        for actor in actors where !actor.surface.isHidden && !actor.surface.bounds.isEmpty {
            let snap = actor.renderer.snapshot(atTime:CACurrentMediaTime(),with:actor.surface.drawableSize,
                                               antialiasingMode:.none)
            if let image = snap.cgImage(forProposedRect:nil,context:nil,hints:nil) {
                context.draw(image,in:actor.surface.frame.applying(transform))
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
