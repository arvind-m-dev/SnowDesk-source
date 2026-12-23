import SpriteKit
import SceneKit

final class PetViewport: SCNView {
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var acceptsFirstResponder: Bool { false }
}

/// Desktop distances are points. A jump has one downward acceleration,
/// regardless of energy, frame rate or cat size. Energy affects the push-off.
struct CatFlight {
    static let gravity: CGFloat = 1820
    let duration: CGFloat
    let rise: CGFloat
    let descentSpeed: CGFloat
    let launchSpeed: CGFloat

    init(height: CGFloat, clearance: CGFloat) {
        let g = Self.gravity
        launchSpeed = sqrt(2*g*(max(0,height)+max(0,clearance)))
        descentSpeed = sqrt(2*g*(max(0,-height)+max(0,clearance)))
        let seconds = (launchSpeed+descentSpeed)/g
        // A flush ledge with no overhead room is a step across the seam.
        duration = max(0.12,seconds)
        rise = g*seconds*seconds/8
    }

    func offset(_ u: CGFloat) -> CGFloat { 4*rise*u*(1-u) }
    func velocity(_ u: CGFloat) -> CGFloat { launchSpeed-(launchSpeed+descentSpeed)*u }
}

/// World positions live in the host screen's point coordinates. Only the model uses 3D units.
final class CatTraversal: DesktopPet {
    let profile: PetProfile
    enum Mode {
        case ball, peek, rest, stroll, follow, swipe, windUp, jump, scaleWall, pullUp, settle
        case sleep, groom, fetch, carry, tag, dash, social, stalk, stretch, roll, shake
        case descend, observe, dig, sniff, cling
    }
    enum Intent {
        case play, company, dig, bird, tab, steal, descend
        case roam, hop, groom, stretch, sniff, nap, look
    }
    private var life: CatLife
    private var visit: CatVisit?
    private var initiator = false
    private var cooldown: [Intent:CGFloat] = [:]
    private var recent: [Intent] = []
    private let curiosity = CGFloat.random(in:0.72...1.35)
    private var tempo: CGFloat = 1
    private let agility = CGFloat.random(in:0.88...1.16)
    private var activityTime: CGFloat = 0
    private var fatigue: CGFloat = 0
    private var nextScrape: CGFloat = 0
    private var retreatY: CGFloat?
    private var wantsRetreat = false
    private(set) var mode: Mode = .peek
    private(set) var position: CGPoint = .zero
    private let model: FelineModel
    private let placement = SCNNode()
    private weak var motionView: CatMotionView?
    private let facing = SCNNode()
    private let shadow = SCNNode()
    private static let contact = Tex.make(64,16) { context, bounds in
        context.scaleBy(x:1,y:0.25)
        Tex.radial(context,CGRect(x:0,y:0,width:64,height:64),
                   [.black,NSColor.black.withAlphaComponent(0.42),NSColor.black.withAlphaComponent(0)],[0,0.45,1])
    }.cgImage()
    private var poseTimer: Timer?
    private var displayed = FelineMotion()
    private var segment = PoseSegment()
    private var drawBudget = PoseBudget()
    private var lastDraw: TimeInterval = 0
    private var poseResponse: Float = 16
    private(set) var poseCount = 0
    private var unit: CGFloat
    private var dragging = false
    private var pace: CGFloat = 0
    private var motion = FelineMotion()
    private var direction: CGFloat = 1
    private var age: CGFloat = 0, wait: CGFloat = 0
    private var elapsed: CGFloat = 0, nextBlink: CGFloat = 2.2
    private var animationClock: CGFloat = 0
    private var blinkWidth: CGFloat = 0.12
    private var saver = false
    private var goal: CGFloat = 0
    private var entryDistance: CGFloat = 4
    private(set) var passesRemaining = 0
    var previewing:Bool { passesRemaining > 0 }

    func previewRuns(_ count:Int,in scene:SnowScene) {
        guard mode == .peek, count > 0 else { return }
        passesRemaining = min(count,6)
        entryDistance = max(3,scene.size.width/unit-3)
    }
    private var nextSeparation: CGFloat = 0
    private var from = CGPoint.zero, to = CGPoint.zero
    private var flight = CatFlight(height:0,clearance:0)
    private var shelf: CatShelf?, destination: CatShelf?
    private var route: [CatShelf] = []
    private var wallGrip: WallGrip?
    private var climbing: Bool { wallGrip != nil }
    private var target: DeskProp?
    private var toy: SKNode?
    private weak var partner: CatTraversal?
    private weak var bird: SKNode?
    private var nextPlay: CGFloat = 0
    private var landingForce: CGFloat = 0
    private var lastTheft: CGFloat = -60
    private var nextPuff: CGFloat = 0
    private var cursorPlay: CursorPlay
    private var lastMotion: CGFloat = 0
    private var annoyedUntil: CGFloat = 0
    private var swatAt: CGFloat = 0
    private var invitation: (point: CGPoint, expires: CGFloat)?
    private var nextCursorRoute: CGFloat = 0
    var swattingCursor: Bool { mode == .follow && motion.activity == .swipe }
    var annoyed: Bool { elapsed < annoyedUntil }
    var hasDestination: Bool { destination != nil }
    var standingOn: CGWindowID? { shelf?.id }

    // The click belongs to the foreground app. Only observe its location.
    @discardableResult
    func tease(at point: CGPoint, in scene: SnowScene) -> Bool {
        guard scene.cursorPlayEnabled, !dragging, toy == nil, !hidden else { return false }
        let center = scene.animalStage.motion?.displayedFoot(of:placement) ?? position
        guard abs(point.x-center.x) <= unit, point.y >= center.y, point.y <= center.y+2.1*unit else {
            // A click elsewhere only arms a short upward gesture. A normal
            // click, small movement, or horizontal drag leaves the cat alone.
            invitation = (point,elapsed+1.4)
            return false
        }
        pursueCursor(scene)
        return true
    }

    private func pursueCursor(_ scene: SnowScene) {
        for case let cat as CatTraversal in scene.pets { cat.invitation = nil }
        if let other = scene.cursorFollower, other !== self {
            other.annoyedUntil = 0
            if other.mode == .follow { other.enter(.rest) }
        }
        if scene.playBall.player === self { scene.playBall.clear() }
        endPair()
        scene.cursorFollower = self
        annoyedUntil = elapsed + 8
        nextCursorRoute = elapsed
        swatAt = elapsed-1
        life.react(.frisky,at:elapsed,duration:8)
        if !inFlight {
            destination = nil
            startled = false
            enter(.follow)
        }
    }
    private var gaze: CGPoint?
    private var hidden = false
    private var startled = false
    private let peekTime = CGFloat.random(in:1.1...3.8)
    private var nextCheck: CGFloat = 0

    init(_ scene: SnowScene, profile: PetProfile, cursorPlay: CursorPlay = CursorPlay()) {
        self.cursorPlay = cursorPlay
        self.profile = profile
        life = CatLife(profile)
        unit = profile.catUnit
        model = FelineModel(festive: profile.festive, id: profile.id)
        // Mirror the whole pose, including the head rotation. A negative scale on
        // the rotating body used to turn the left-facing cat away from its partner.
        placement.addChildNode(facing)
        facing.addChildNode(model.body)
        placement.simdScale = V3(repeating:Float(unit))
        scene.animalStage.addCat(placement)
        motionView = scene.animalStage.motion
        // The contact shadow belongs to the same moving viewport as the
        // paws. A separate SpriteKit shadow would lead by a simulation tick.
        let plane = SCNPlane(width:1.38,height:0.135)
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = Self.contact
        material.writesToDepthBuffer = false
        plane.materials = [material]
        shadow.geometry = plane
        shadow.simdPosition = V3(0,0.018,-0.5)
        shadow.opacity = 0.21
        placement.addChildNode(shadow)
        recolor()
        call(scene)
        // Opt-in entrance preview. Resume autonomous play after the last pass.
        if CommandLine.arguments.contains("--cat-run"), scene.effect(of:CatTraversal.self) == nil {
            previewRuns(CommandLine.arguments.contains("--three-passes") ? 3 : 1,in:scene)
        }
        stopPlayback()
        displayed = motion
        model.pose(motion)
        motionView?.changed(placement)
        place()
    }

    func recolor() {
        let base = profile.fur
        model.black.diffuse.contents = base
        model.stripe.diffuse.contents = base.blended(withFraction:0.38,of:.black) ?? base
        model.coat.diffuse.contents = base.blended(withFraction:0.12,of:.white) ?? base
        motionView?.changed(placement)
    }

    func resize() {
        unit = profile.catUnit
        placement.simdScale = V3(repeating:Float(unit))
        place()
    }

    func hit(_ p: CGPoint) -> Bool {
        !hidden && abs(p.x-position.x) < unit && p.y >= position.y && p.y < position.y+2.1*unit
    }

    // Release the other cat immediately, even when a sleeping pair is
    // between animation ticks or one animal has just left the registry.
    private func endPair() {
        if let other = partner, other.partner === self {
            other.nextPlay = other.elapsed + 3
            other.enter(.rest)
        }
        partner = nil
        visit = nil
    }

    func drag(to point: CGPoint, in scene: SnowScene) {
        passesRemaining = 0
        endPair()
        if scene.playBall.player === self { scene.playBall.clear() }
        annoyedUntil = 0
        invitation = nil
        dragging = true
        placement.name = "dragging"
        returnToy()
        startled = false
        shelf = nil
        destination = nil
        position = CGPoint(x:clamp(point.x,scene),y:max(0,min(point.y,scene.size.height-scene.safeTop-2*unit)))
        motion.activity = .leap
        stopPlayback()
        displayed = motion
        model.pose(motion)
        motionView?.changed(placement)
        place()
    }

    func release(in scene: SnowScene) { dragging = false; placement.name = nil; fall(scene) }

    func detach() {
        endPair()
        returnToy()
        placement.removeFromParentNode()
        stopPlayback()
    }

    func call(_ scene: SnowScene) {
        endPair()
        returnToy()
        startled = false
        shelf = nil
        destination = nil
        let others = scene.pets.compactMap { $0 as? CatTraversal }.filter { $0 !== self }
        direction = Bool.random() ? 1 : -1
        entryDistance = CGFloat.random(in:3...6)
        for _ in 0..<8 {
            let x = direction > 0 ? entryDistance*unit : scene.size.width-entryDistance*unit
            if !others.contains(where: { abs(x-($0.mode == .peek ? ($0.direction > 0 ? $0.entryDistance*$0.unit : scene.size.width-$0.entryDistance*$0.unit) : $0.position.x)) < 2*unit }) { break }
            direction *= -1
            entryDistance = CGFloat.random(in:3...max(4,scene.size.width/unit*0.47))
        }
        motion.time = Float.random(in:0...12)
        nextBlink = elapsed + .random(in:0.7...4.1)
        position.x = direction > 0 ? -0.18*unit : scene.size.width+0.18*unit
        position.y = ground(position.x,scene)
        enter(.peek)
    }

    private func enter(_ next: Mode) {
        if next != .stroll && next != .rest { passesRemaining = 0 }
        if ![.stroll,.windUp,.jump,.cling,.scaleWall,.pullUp,.settle].contains(next) {
            route.removeAll(keepingCapacity:true)
        }
        if next == .rest || next == .sleep {
            destination = nil
            bird = nil
            partner = nil
        }
        if next != .social {
            visit = nil
            if next != .dash && next != .tag { partner = nil }
        }
        if ![.stroll,.follow,.fetch,.carry,.dash,.tag,.stalk,.ball].contains(next) { pace = 0 }
        if ![.windUp,.jump,.scaleWall,.cling,.pullUp,.descend].contains(next) { wallGrip = nil }
        mode = next
        age = 0
        switch next {
        case .sleep: activityTime = .random(in:14...64)
        case .stretch: activityTime = .random(in:1.1...2.2)
        case .groom: activityTime = .random(in:1.8...5.6)
        case .roll: activityTime = .random(in:1.5...4)
        case .dig: nextScrape = 0.14; activityTime = .random(in:1.1...2.9)
        case .sniff: activityTime = .random(in:0.8...2.1)
        case .cling: activityTime = .random(in:0.18...0.72)
        case .windUp: activityTime = .random(in:0.18...0.39)/tempo
        default: break
        }
        if mode == .rest || mode == .observe {
            wait = (profile.isKitten ? .random(in:1.8...4.8) : .random(in:2.2...9.5))/profile.energyFactor
        }
    }

    func nap() {
        endPair()
        returnToy()
        if !inFlight { enter(.sleep) }
    }

    private func ground(_ x: CGFloat, _ scene: SnowScene) -> CGFloat {
        let c = scene.ground.column(forLocalX: max(0,min(scene.size.width-1,x))) ?? 0
        return scene.ground.height(at: c)
    }

    private var inFlight: Bool { [.windUp,.jump,.scaleWall,.pullUp,.cling,.descend].contains(mode) }
    private func clamp(_ x: CGFloat, _ scene: SnowScene) -> CGFloat {
        let margin = min(scene.size.width*0.25,unit*1.12)
        return max(margin,min(scene.size.width-margin,x))
    }

    private func place() {
        let point = V3(Float(position.x),Float(position.y),0)
        if motionView?.moveViewport(placement,to:point) != true, placement.simdPosition != point {
            placement.simdPosition = point
        }
        if facing.simdScale.x != Float(direction) {
            facing.simdScale.x = Float(direction)
            motionView?.changed(placement)
        }
        let airborne = inFlight || dragging || hidden
        if shadow.isHidden != airborne {
            shadow.isHidden = airborne
            motionView?.changed(placement)
        }
        toy?.position = CGPoint(x:position.x+direction*unit*(mode == .roll ? 0.29 : 0.91),y:position.y+unit*(mode == .roll ? 1.18 : 0.88))
    }

    private func step(to x: CGFloat, run: Bool, dt: CGFloat, scene: SnowScene) -> Bool {
        let dx = x-position.x
        if abs(dx) < 1.5 { return true }
        direction = dx > 0 ? 1 : -1
        let sprint: CGFloat = profile.isKitten ? 12.8 : 10.8
        let speed: CGFloat = run ? (mode == .dash ? sprint*0.85 : sprint) : 2.12
        let stopping = mode == .stroll && destination == nil
        let remaining = abs(dx)/unit
        let desired = min(speed,max(stopping ? 0.32 : 0.95,sqrt((stopping ? 9 : 66)*remaining)))
        let previous = pace
        pace += max(-35*dt,min(29*dt,desired-pace))
        let gallop = pace > 3.2
        motion.pace = Float(pace)
        // Preserve the complete distance, including long low-rate frames.
        let cycle = CGFloat(FelineMotion.strideLength(pace:Float(pace)))
        var distance = min(abs(dx),dt*unit*(previous+pace)*0.5*agility*tempo)
        let delta = direction*distance
        if var ledge = shelf {
            let next = min(ledge.bounds.upperBound,max(ledge.bounds.lowerBound,ledge.localX+delta))
            guard next != ledge.localX else { return true }
            distance = abs(next-ledge.localX)
            ledge.localX = next
            guard let pt = ledge.point(scene) else { return true }
            shelf = ledge
            position = pt
        } else {
            position.x += delta
            position.y = ground(position.x,scene)
        }
        motion.stride += Float(distance/(unit*cycle))*2 * .pi
        motion.activity = toy != nil ? .carry : (gallop ? .run : .walk)
        motion.speed = gallop ? 1 : 0.4
        return abs(dx) <= distance
    }

    /// A window can support a climb, but only a live tab can be the destination.
    @discardableResult
    func explore(_ scene: SnowScene, near quarry: CGPoint? = nil) -> Bool {
        guard !scene.individualTabs.isEmpty, !inFlight else { return false }
        let occupied = scene.pets.compactMap { pet -> CGPoint? in
            guard let cat = pet as? CatTraversal, cat !== self else { return nil }
            return cat.destination?.point(scene) ?? cat.position
        }
        let path = CatRoutes.path(in:scene,from:position,on:shelf,unit:unit,
                                  confidence:life.confidence,dock:false,near:quarry,occupied:occupied,
                                  cursor:(annoyed || mode == .follow) && quarry != nil)
        guard let ledge = path.first, let point = ledge.point(scene) else { return false }
        destination = ledge
        route = Array(path.dropFirst())
        let side: CGFloat = ledge.localX == ledge.bounds.upperBound ? -1 : 1
        if let wall = scene.windows[ledge.tabOwner], point.y-position.y > unit*4.8 {
            let left = point.x < wall.rect.midX
            goal = clamp(left ? wall.rect.minX-1.4*unit : wall.rect.maxX+1.4*unit,scene)
        } else { goal = clamp(point.x-side*unit*1.83,scene) }
        if shelf == nil && abs(position.x-goal) > unit*0.32 { enter(.stroll) }
        else { launch(scene) }
        return true
    }

    @discardableResult
    func crossWindow(_ scene: SnowScene, toward pointer: CGPoint? = nil) -> Bool {
        guard let shelf, !inFlight, !startled else { return false }
        let others = scene.pets.compactMap { pet -> CGPoint? in
            guard let cat = pet as? CatTraversal, cat !== self else { return nil }
            return cat.destination?.point(scene) ?? cat.position
        }
        guard let hop = CatRoutes.crossing(in:scene,from:shelf,unit:unit,occupied:others,toward:pointer) else { return false }
        route.removeAll()
        destination = hop.landing
        goal = hop.takeoff
        enter(.stroll)
        return true
    }

    private func jumpDown(_ scene: SnowScene) {
        destination = nil
        if position.x < 4*unit { direction = 1 }
        if position.x > scene.size.width-4*unit { direction = -1 }
        goal = clamp(position.x+direction*unit*CGFloat.random(in:2.4...5.8),scene)
        destination = landingBelow(x:goal,scene:scene)
        launch(scene)
    }

    private func launch(_ scene: SnowScene) {
        // A disappearing target cancels takeoff. The floor is only a
        // fallback for a descent from a tab or a gravity-driven fall.
        guard destination != nil || shelf != nil else { enter(.rest); return }
        let landing = destination?.point(scene)
        if destination != nil && landing == nil { enter(.rest); return }
        let pt = landing ?? CGPoint(x:goal,y:ground(goal,scene))
        direction = pt.x >= position.x ? 1 : -1
        from = position
        let rise = pt.y-position.y
        wallGrip = nil
        to = pt
        if rise > 4.8*unit, let destination, let grip = gripFor(destination,pt,scene) {
            let contact = max(position.y+min(rise*0.35,unit*2.5),grip.bottom)
            if contact <= pt.y-1.48*unit {
                wallGrip = grip
                direction = grip.facing
                to = CGPoint(x:grip.x,y:contact)
            }
        }
        planJump(scene, lift:climbing ? 0.38 : 1.02)
        enter(.windUp)
    }

    struct WallGrip {
        let x, bottom, facing, edge: CGFloat

        init?(_ wall: CGRect, landing: CGPoint, unit: CGFloat, width: CGFloat, tabInset: Bool = false) {
            let inward: CGFloat = landing.x < wall.midX ? 1 : -1
            edge = inward > 0 ? wall.minX : wall.maxX
            // Reach an inset first tab from the real window edge without
            // inserting a helper platform over the title bar.
            let reach = tabInset ? min(160,max(136,7*unit)) : 1.5*unit
            guard edge >= 0, edge <= width, abs(landing.x-edge) <= reach,
                  landing.y <= wall.maxY+unit, landing.y > wall.minY else { return nil }
            bottom = wall.minY
            let margin = 0.55*unit
            // At a display boundary the body must hang inside, facing out.
            let outside = edge-inward*margin
            facing = outside < margin || outside > width-margin ? -inward : inward
            let clearance = facing == inward ? margin : 0.69*unit
            x = edge-facing*clearance
            guard x >= margin, x <= width-margin else { return nil }
        }

        func exposed(in scene: SnowScene, owner: CGWindowID, from low: CGFloat, to high: CGFloat) -> Bool {
            let x = edge+scene.screenFrame.minX
            for window in scene.windowOrder {
                if window.id == owner { return true }
                if window.tabOwner == owner || window.id == DesktopSurfaces.dockID { continue }
                let rect = window.rect
                if rect.minX < x && x < rect.maxX &&
                   rect.minY < high+scene.screenFrame.minY && rect.maxY > low+scene.screenFrame.minY {
                    return false
                }
            }
            return false
        }

        func supports(_ previous: WallGrip, at y: CGFloat, unit: CGFloat) -> Bool {
            facing == previous.facing && abs(x-previous.x) <= 0.25*unit && y >= bottom
        }
    }

    // Integrate the climbing rhythm over the actual frame interval. Sampling
    // only the end of a frame makes the average speed change in saver mode.
    static func climbDistance(age: CGFloat, dt: CGFloat, speed: CGFloat,
                              pulse: CGFloat, frequency: CGFloat) -> CGFloat {
        let wave = (cos((age-dt)*frequency)-cos(age*frequency))/frequency
        return speed*(dt+pulse*wave)
    }

    private func gripFor(_ shelf: CatShelf, _ point: CGPoint, _ scene: SnowScene) -> WallGrip? {
        guard let wall = scene.windows[shelf.tabOwner],
              wall.visible else { return nil }
        return WallGrip(wall.rect,landing:point,unit:unit,width:scene.size.width,tabInset:true)
    }

    /// Compute time to apex and time to landing separately. The interpolated
    /// parabola has a constant downward acceleration, including high drops.
    private func planJump(_ scene: SnowScene, lift: CGFloat) {
        let space = max(0,scene.size.height-scene.safeTop-unit*2.08-max(from.y,to.y))
        let effort = unit*lift*tempo + abs(to.x-from.x)*0.065
        let clearance = startled ? 0 : min(space,effort)
        flight = CatFlight(height:to.y-from.y,clearance:clearance)
        landingForce = min(1,flight.descentSpeed/1050)
    }

    private func landingBelow(x: CGFloat,scene: SnowScene) -> CatShelf? {
        var best: CatShelf?
        var height = ground(x,scene)
        for var candidate in CatShelf.available(scene,clearance:2.55*unit) {
            guard candidate.id != shelf?.id, let window = scene.windows[candidate.id] else { continue }
            candidate.localX = x-window.rect.minX
            if candidate.bounds.contains(candidate.localX), let point = candidate.point(scene),
               point.y < position.y-4, point.y > height, point.y < scene.size.height-scene.safeTop-2.1*unit {
                best = candidate
                height = point.y
            }
        }
        return best
    }

    private func fall(_ scene: SnowScene) {
        route.removeAll()
        let x = clamp(position.x,scene)
        destination = landingBelow(x:x,scene:scene)
        shelf = nil
        wallGrip = nil
        from = position
        to = destination?.point(scene) ?? CGPoint(x:x,y:ground(x,scene))
        startled = true
        life.react(.wary,at:elapsed,duration:.random(in:4...11))
        planJump(scene,lift:0)
        enter(.jump)
    }

    private func land(_ scene: SnowScene) {
        shelf = destination
        destination = nil
        if let p = shelf?.point(scene) { position = p }
        else { position.y = ground(position.x,scene) }
        if shelf != nil && !startled { life.react(.curious,at:elapsed,duration:8) }
        enter(.settle)
        scatter(scene)
    }

    private func planRetreat(toward y: CGFloat) {
        retreatY = nil
        guard !annoyed, y-position.y > unit*3 else { return }
        wantsRetreat = CGFloat.random(in:0...1) < (profile.isKitten ? 0.46 : 0.34) - 0.22*life.confidence
        if wantsRetreat || Bool.random() {
            retreatY = position.y+(y-position.y)*CGFloat.random(in:0.32...0.72)
        }
    }

    private func pauseOnWall() {
        if let retreatY, position.y >= retreatY {
            self.retreatY = nil
            enter(.cling)
        }
    }

    func springBack(_ scene: SnowScene) {
        route.removeAll()
        let x = clamp(position.x-direction*unit*CGFloat.random(in:2.6...5.6),scene)
        destination = landingBelow(x:x,scene:scene)
        shelf = nil
        wallGrip = nil
        bird = nil
        from = position
        to = destination?.point(scene) ?? CGPoint(x:x,y:ground(x,scene))
        planJump(scene,lift:0.74)
        enter(.jump)
    }

    private func fly(_ scene: SnowScene, dt: CGFloat) {
        if destination != nil && destination?.point(scene) == nil { fall(scene); return }
        let pt = destination?.point(scene)
        if let grip = wallGrip {
            let contact = mode == .jump || mode == .windUp ? to.y : position.y
            guard let destination, let pt, let live = gripFor(destination,pt,scene),
                  live.supports(grip,at:contact,unit:unit), contact <= pt.y+unit*0.4,
                  live.exposed(in:scene,owner:destination.tabOwner,
                               from:contact,to:min(pt.y,contact+unit*1.5)) else {
                fall(scene)
                return
            }
            if mode == .descend { to.y = live.bottom }
            if mode != .pullUp {
                if mode == .jump || mode == .windUp { to.x = live.x }
                else if mode == .descend && age < 0.32 {
                    // Swing over the lip before starting the downward stride.
                    let u = age/0.32
                    position.x = from.x + (live.x-from.x)*u*u*(3-2*u)
                    motion.activity = .catchEdge
                    gaze = CGPoint(x:live.x,y:live.bottom)
                    return
                } else { position.x = live.x }
                wallGrip = live
            }
        }
        if let p = pt, mode == .jump && !climbing && hypot(p.x-to.x,p.y-to.y) > 3*unit {
            fall(scene)
            return
        }
        if let p = pt, (p.x < 0 || p.x > scene.size.width || p.y > scene.size.height-unit*2-scene.safeTop) {
            fall(scene); return
        }
        switch mode {
        case .cling:
            motion.activity = .catchEdge
            gaze = CGPoint(x:position.x-3*unit*direction,y:position.y-unit)
            if age > activityTime {
                if wantsRetreat { springBack(scene) }
                else if destination != nil { enter(.scaleWall) }
                else { fall(scene) }
            }
        case .descend:
            let distance = Self.climbDistance(age:age,dt:dt,speed:4.4*unit*tempo,
                                              pulse:0.85/4.4,frequency:15)
            let oldY = position.y
            let floor = ground(position.x,scene)
            let bottom = destination == nil ? floor : max(floor,to.y)
            position.y = max(bottom,oldY-distance)
            let travel = position.y-oldY
            motion.activity = .climb
            motion.stride += Float(travel/(unit*1.32))*2 * .pi
            gaze = CGPoint(x:position.x+direction*unit,y:position.y+2*unit)
            if mode == .descend && position.y <= floor {
                destination = nil
                land(scene)
            } else if mode == .descend && destination != nil && position.y <= to.y {
                fall(scene)
            }
        case .windUp:
            motion.activity = .crouch
            gaze = pt ?? to
            if let shelf {
                guard let current = shelf.point(scene) else { fall(scene); return }
                if hypot(current.x-from.x,current.y-from.y) > unit*0.5 ||
                   (pt.map { hypot($0.x-to.x,$0.y-to.y) > unit } == true && !climbing) {
                    position = current
                    enter(.rest)
                    return
                }
            }
            motion.progress = Float(min(1,age/activityTime))
            if age > activityTime { shelf = nil; enter(.jump) }
        case .jump:
            let u = min(1,age/flight.duration)
            if !climbing, let p = pt { to = p }
            position.x = from.x + (to.x-from.x)*u
            position.y = from.y + (to.y-from.y)*u + flight.offset(u)
            // Restore the curvature between the two samples used by the compositor.
            let interval = u-max(0,(age-dt)/flight.duration)
            scene.animalStage.motion?.trackArc(placement,rise:flight.rise*interval*interval)
            motion.activity = .leap
            motion.progress = Float(u)
            motion.backward = (to.x-from.x)*direction < 0
            let horizontal = abs(to.x-from.x)/flight.duration
            motion.tilt = Float(tanh(flight.velocity(u)/max(440,horizontal)))
            motion.speed = Float(landingForce)
            gaze = pt ?? to
            if u >= 1 {
                if climbing, let pt {
                    planRetreat(toward:pt.y-unit*1.22)
                    enter(.scaleWall)
                } else { land(scene) }
            }
        case .scaleWall:
            guard let pt else { fall(scene); return }
            motion.activity = .climb
            gaze = pt
            let travel = Self.climbDistance(age:age,dt:dt,speed:max(104,unit*6.4)*tempo,
                                            pulse:0.34,frequency:18)
            let amount = min(travel,max(0,pt.y-unit*1.22-position.y))
            position.y += amount
            motion.stride += Float(amount/(unit*1.32))*2 * .pi
            pauseOnWall()
            if position.y >= pt.y-unit*1.22 {
                from = position
                enter(.pullUp)
            }
        case .pullUp:
            guard let pt else { fall(scene); return }
            let u = min(1,age/0.45)
            motion.activity = u < 0.44 ? .catchEdge : .leap
            motion.tilt = Float(1-u)
            motion.progress = Float(u)
            // Transfer weight after the shoulders clear the lip and brake
            // before touchdown instead of accelerating into the final pose.
            let shift = u*u
            position.x = from.x + (pt.x-from.x)*shift*(3-2*u)
            position.y = from.y + (pt.y-from.y)*(1-(1-u)*(1-u)) + 0.28*unit*sin(u * .pi)
            if u >= 1 { landingForce = 0.12; land(scene) }
        default: break
        }
    }

    @discardableResult
    func fetch(_ scene: SnowScene) -> Bool {
        guard !inFlight, shelf == nil, toy == nil,
              let prop = scene.props(kind:"snowman").first(where: { ($0.base?.y ?? 999) < unit && $0.topPiece != nil }),
              let base = prop.base else { return false }
        target = prop
        goal = clamp(base.x + (position.x > base.x ? 1 : -1)*unit*0.79,scene)
        enter(.fetch)
        return true
    }

    private func returnToy() {
        toy?.removeFromParent()
        if toy != nil { target?.restoreTopPiece() }
        toy = nil
        target = nil
        bird = nil
    }

    private func scatter(_ scene: SnowScene) {
        guard elapsed > nextPuff else { return }
        nextPuff = elapsed+0.45
        let pile = shelf.flatMap { scene.windows[$0.id]?.pile } ?? scene.ground!
        let x = shelf?.localX ?? position.x
        guard let c = pile.column(forLocalX:x), pile.height(at:c) > 0.8 else { return }
        for i in max(0,c-3)...min(pile.count-1,c+3) {
            pile.setHeight(i,pile.height(at:i)-1.4)
            scene.spawnChunk(at:position,vx:.random(in:-88...88),vy:.random(in:45...110))
        }
    }

    private var pawTime: CGFloat = 0
    private var tapped = false
    private var watchingToy = true
    private var turnDelay: CGFloat = 0
    var canChaseBall: Bool {
        !previewing && !hidden && !dragging && shelf == nil && destination == nil && toy == nil &&
            (mode == .rest || mode == .observe || mode == .stroll)
    }

    func beginChase() {
        enter(.ball)
        pace = 0
        tapped = false
        watchingToy = true
        turnDelay = 0
        pawTime = 0
    }

    private func chaseBall(in scene: SnowScene, dt: CGFloat) {
        let ball = scene.playBall
        guard ball.player === self else {
            // Complete the swat even when a balloon vanishes at contact.
            if tapped && pawTime > 0 {
                pawTime = max(0,pawTime-dt)
                motion.activity = .swipe
                motion.progress = Float(1-pawTime/0.43)
            } else { enter(.rest) }
            return
        }
        gaze = ball.point
        let dx = ball.point.x-position.x
        let height = ball.point.y-position.y
        if pawTime > 0 {
            pawTime = max(0,pawTime-dt)
            motion.activity = .swipe
            motion.progress = Float(1-pawTime/0.43)
            if !tapped && pawTime < 0.25 {
                tapped = true
                if abs(dx) < 1.7*unit && height < unit*1.6 {
                    ball.bat(direction:direction,in:scene)
                }
            }
            return
        }
        // Keep facing the toy through tiny bounces and wait for a real crossing.
        turnDelay = max(0,turnDelay-dt)
        if !ball.resting && dx*direction < -unit*0.56 && turnDelay == 0 {
            direction *= -1
            turnDelay = 0.32
            pace = 0
        }
        if ball.resting || age < 0.34 || height > 3.2*unit {
            motion.activity = .watch
            pace = 0
            watchingToy = true
            return
        }
        if abs(dx) < unit*1.25 && height < 1.1*unit {
            watchingToy = true
            pace = 0
            pawTime = 0.43
            tapped = false
            motion.activity = .crouch
            motion.progress = 0.85
        } else {
            let lead = max(-unit,min(unit,ball.velocity.dx*0.15))
            let aim = clamp(ball.point.x+lead-direction*unit*0.82,scene)
            let gap = (aim-position.x)*direction
            // Separate stop and restart thresholds prevent a watch/run oscillation.
            if gap < (watchingToy ? 0.34 : 0.12)*unit {
                watchingToy = true
                pace = 0
                motion.activity = .watch
            } else {
                watchingToy = false
                _ = step(to:aim,run:abs(dx)>unit*2.5,dt:dt,scene:scene)
            }
        }
    }

    private var availableToPlay: Bool {
        !previewing && mode == .rest && !hidden && !dragging && shelf == nil && elapsed >= nextPlay
    }

    @discardableResult
    func startVisit(_ kind: CatVisit.Kind,in scene: SnowScene) -> Bool {
        guard availableToPlay, let other = scene.pets.compactMap({ $0 as? CatTraversal })
            .filter({ $0 !== self && $0.availableToPlay && abs($0.position.x-position.x) < unit*32 })
            .min(by:{ abs($0.position.x-position.x) < abs($1.position.x-position.x) }) else { return false }
        let margin = max(unit,other.unit)*2.3
        guard scene.size.width > margin*2 else { return false }
        let middle = min(scene.size.width-margin,max(margin,(position.x+other.position.x)/2))
        let invitation = CatVisit(kind,midpoint:middle)
        let side: CGFloat = position.x <= other.position.x ? 1 : -1
        for cat in [self,other] {
            cat.initiator = cat === self
            cat.partner = cat === self ? other : self
            cat.direction = cat === self ? side : -side
            // Leave room for the larger kitten head and the reach of each forepaw.
            let distance: CGFloat = (kind == .wrestle ? 0.95 : kind == .wash ? 0.855 : 0.745)
                + (cat.profile.isKitten ? 0.065 : 0)
            cat.goal = middle - cat.direction*cat.unit*distance
            cat.visit = invitation
            cat.enter(.social)
        }
        return true
    }

    private func meet(_ scene: SnowScene, dt: CGFloat) {
        guard let pair = visit, let other = partner, other.partner === self,
              other.visit === pair, !other.dragging, !other.hidden, !dragging else {
            enter(.rest)
            return
        }
        gaze = other.position
        if !pair.started {
            if age > 12 { enter(.rest); return }
            let dx = abs(goal-position.x)
            if dx > 1.5 {
                _ = step(to:goal,run:dx > unit*4,dt:dt,scene:scene)
                return
            }
            direction = goal < pair.midpoint ? 1 : -1
            motion.activity = .watch
            pace = 0
            guard abs(other.goal-other.position.x) <= 1.5 else { return }
            pair.started = true
        }
        if initiator { pair.time += dt }
        direction = goal < pair.midpoint ? 1 : -1
        let t = pair.time
        let phase = Float(t) + (initiator ? 0 : 0.37)
        if t >= pair.duration || (scene.cursorInside && scene.cursorSpeed > 95 &&
            hypot(scene.cursor.x-position.x,scene.cursor.y-position.y) < unit*2) {
            for cat in [self,other] {
                cat.nextPlay = cat.elapsed + .random(in:9...21)
                cat.life.react(pair.kind == .wrestle ? .frisky : .affectionate,at:cat.elapsed,duration:14)
                cat.enter(pair.kind == .doze ? .stretch : .rest)
            }
            return
        }
        motion.age = phase
        switch pair.kind {
        case .wrestle:
            motion.activity = .wrestle
            // Take turns reaching. Only one cat extends its paws at a time.
            let beat = t/0.54
            let myTurn = (Int(beat)%2 == 0) == initiator
            motion.age = Float(Int(beat)/2)*0.74 + 0.01
            motion.tilt = myTurn ? 0 : Float(sin(.pi*beat.truncatingRemainder(dividingBy:1)))
            motion.progress = myTurn ? Float(beat.truncatingRemainder(dividingBy:1)) : 0
        case .wash:
            motion.activity = ((Int(t/1.36)%2 == 0) == initiator) ? .lick : .nuzzle
        case .cuddle: motion.activity = .nuzzle
        case .doze:
            gaze = nil
            motion.activity = t < 1.4 ? .nuzzle : .nap
        }
    }

    @discardableResult
    func startTag(_ scene: SnowScene) -> Bool {
        guard availableToPlay, let other = scene.pets.compactMap({ $0 as? CatTraversal })
            .filter({ $0 !== self && $0.availableToPlay })
            .min(by:{ abs($0.position.x-position.x) < abs($1.position.x-position.x) }) else { return false }
        partner = other
        other.partner = self
        nextPlay = elapsed + .random(in:10...25)
        other.nextPlay = other.elapsed + .random(in:10...25)
        life.react(.frisky,at:elapsed,duration:16)
        enter(.tag)
        other.goal = other.position.x
        other.enter(.dash)
        return true
    }

    private func playTag(_ scene: SnowScene, dt: CGFloat) {
        guard let other = partner, other.partner === self, !other.dragging, age < 16 else {
            enter(.rest)
            return
        }
        let dx = other.position.x-position.x
        let gap = abs(dx)
        let side: CGFloat = dx < 0 ? -1 : 1
        gaze = other.position
        if mode == .dash {
            // Wait for the invitation, dart away and turn to bat at the pursuer.
            if age < 0.35 || gap > unit*7 {
                direction = side
                motion.activity = .watch
            } else if abs(goal-position.x) < 1.5 && gap > unit*3.5 {
                motion.activity = .crouch
                direction = side
            } else if gap < unit*2.4 {
                direction = side
                enter(.swipe)
                other.enter(.swipe)
            } else {
                _ = step(to:goal,run:true,dt:dt,scene:scene)
            }
        } else {
            if age < 0.36 {
                direction = side
                motion.activity = .crouch
                return
            }
            if gap < 6.5*unit && other.goal == other.position.x && other.pace == 0 {
                other.goal = other.clamp(other.position.x+side*unit*CGFloat.random(in:5...10),scene)
            }
            _ = step(to:clamp(other.position.x-side*unit,scene),run:true,dt:dt,scene:scene)
        }
    }

    private func followPointer(_ scene: SnowScene, dt: CGFloat, range: CGFloat) {
        motion.activity = .watch
        if annoyed && scene.cursorPlayEnabled && scene.cursorInside {
            let dx = scene.cursor.x-position.x
            gaze = scene.cursor
            if abs(dx) > unit*0.2 { direction = dx > 0 ? 1 : -1 }
            if age < 0.18 { motion.activity = .crouch; return }
            let canPlan = elapsed >= nextCursorRoute
            // Prefer a reachable neighboring tab over a drop to the floor.
            if let shelf, let w = scene.windows[shelf.id],
               !shelf.bounds.contains(scene.cursor.x-w.rect.minX), canPlan {
                nextCursorRoute = elapsed+0.45
                if crossWindow(scene,toward:scene.cursor) {
                    annoyedUntil = max(annoyedUntil,elapsed+10)
                    return
                }
            }
            if shelf != nil && scene.cursor.y < position.y-2*unit {
                jumpDown(scene)
            } else if abs(dx) < 1.35*unit && range < (shelf == nil ? 1.85*unit : 90) {
                if elapsed-swatAt > 0.78 { swatAt = elapsed }
                if elapsed-swatAt > 0.38 { return }
                motion.activity = .swipe
                motion.progress = Float(min(1,(elapsed-swatAt)/0.38))
            } else {
                if canPlan && scene.cursor.y > position.y+2.3*unit {
                    nextCursorRoute = elapsed+0.45
                    if explore(scene,near:scene.cursor) {
                        // Include the approach run, wall climb and ledge run.
                        let budget = scene.size.width/(unit*5) + scene.size.height/max(104,unit*6.4)
                        annoyedUntil = max(annoyedUntil,elapsed+min(45,budget+6))
                        return
                    }
                }
                guard abs(dx) > unit*0.82 else { pace = 0; return }
                let x = CursorPlay.aim(scene.cursor,velocity:scene.cursorVel,unit:unit)
                _ = step(to:clamp(x-direction*unit*0.65,scene),run:true,dt:dt,scene:scene)
            }
            return
        }
        guard scene.cursorPlayEnabled, scene.cursorInside, cursorPlay.interested(at:elapsed) else {
            enter(.rest)
            return
        }
        let point = scene.cursor
        gaze = point
        let dx = point.x-position.x
        let side: CGFloat = dx > 0 ? 1 : -1
        if abs(dx) > 0.55*unit { direction = side }
        guard age >= cursorPlay.reaction else { return }
        if elapsed >= nextCursorRoute && !scene.individualTabs.isEmpty {
            nextCursorRoute = elapsed+0.45
            if let shelf, let w = scene.windows[shelf.id],
               !shelf.bounds.contains(point.x-w.rect.minX), crossWindow(scene,toward:point) { return }
            if point.y > position.y+2.3*unit, explore(scene,near:point) { return }
        }
        if shelf != nil && point.y < position.y-2*unit {
            jumpDown(scene)
        } else if range < 1.4*unit {
            enter(.swipe)
        } else if abs(dx) < 1.2*unit {
            // Watch vertically from the floor when there is no tab to climb.
            pace = 0
        } else {
            let aim = CursorPlay.aim(point,velocity:scene.cursorVel,unit:unit)
            let target = clamp(aim-side*unit*0.85,scene)
            if (target-position.x)*side > 0 {
                _ = step(to:target,run:abs(dx)>unit*4,dt:dt,scene:scene)
            }
        }
    }

    func chaseVisitor(_ node: SKNode) {
        guard canChaseBall else { return }
        bird = node
        animationClock = 0
        nextMouseStrike = 0
        mouseStrike = -1
        mouseLead = 0
        enter(.stalk)
    }

    private var nextMouseStrike: CGFloat = 0
    private var mouseStrike: CGFloat = -1
    private var mouseLead: CGFloat = 0

    private func chaseMouse(_ point: CGPoint, plan: CatVisitors.Pursuit, in scene: SnowScene, dt: CGFloat) {
        gaze = point
        let dx = point.x-position.x
        if plan.entering || plan.leaving {
            motion.activity = plan.entering ? .crouch : .watch
            direction = dx >= 0 ? 1 : -1
            pace = 0
            return
        }
        if age-mouseStrike < 0.35 {
            motion.activity = .swipe
            motion.progress = Float((age-mouseStrike)/0.35)
            return
        }
        let timing = plan.style.timing
        let side: CGFloat = dx > 0 ? 1 : -1
        // Ease through turns and role changes instead of flipping the aim
        // across the mouse in a single frame. Kittens commit a little earlier.
        let anticipation = timing.lead * (profile.isKitten ? 0.82 : 1.0)
        var offset = plan.intercept ? plan.speed*anticipation : -side*unit*0.84
        var hold = false
        var sprint = timing.run*(profile.isKitten ? 0.8:1.05)
        switch plan.style {
        case .burst:
            // Gather briefly between short sprints.
            hold = age.truncatingRemainder(dividingBy:2.15) > 1.79
        case .shadow:
            // Trail just out of reach, closing in when the mouse turns.
            if dx*plan.speed > 0 { offset = -side*unit*2.45 }
            else { sprint = 1.25 }
        case .feint:
            // Step back from an oncoming mouse, then dart in after it.
            if dx*plan.speed < 0 && abs(dx) < unit*4.2 && abs(dx) > unit*1.9 {
                offset = -dx-side*unit*0.95
                sprint = 3.5
            }
        case .counter:
            if dx*plan.speed < 0 && abs(dx) < unit*6 { hold = true }
            else { offset = plan.speed*anticipation; sprint = 1.2 }
        default: break
        }
        mouseLead += (offset-mouseLead)*(1-exp(-dt*9))
        var x = point.x + mouseLead
        if let other = plan.other {
            let clearance = unit*2.35
            x = position.x < other.x ? min(x,other.x-clearance) : max(x,other.x+clearance)
        }
        if abs(dx) < unit*1.72 && age >= nextMouseStrike {
            direction = side
            pace = 0
            mouseStrike = age
            nextMouseStrike = age+timing.recovery*(profile.isKitten ? 0.85:1.05)
            motion.activity = .swipe
        } else if hold || abs(x-position.x) < unit*0.68 ||
                    (plan.style == .ambusher && plan.intercept && dx*plan.speed < 0 && abs(dx) < unit*5) {
            direction = side
            pace = 0
            motion.activity = hold || plan.intercept ? .crouch : .watch
        } else {
            _ = step(to:clamp(x,scene),run:abs(x-position.x) > unit*sprint,dt:dt,scene:scene)
        }
    }

    private func chaseBird(_ scene: SnowScene, dt: CGFloat) {
        if let bird, bird.scene === scene, let plan = scene.visitors.pursuit(for:self,target:bird) {
            chaseMouse(bird.position,plan:plan,in:scene,dt:dt)
            return
        }
        guard let bird, bird.scene === scene, !bird.isHidden, age < 8 else { enter(.rest); return }
        let point = bird.position
        let dx = point.x-position.x
        let side: CGFloat = dx < 0 ? -1 : 1
        gaze = point
        if age < 0.42 {
            direction = side
            motion.activity = .crouch
        } else if abs(dx) < unit*2.9 && abs(point.y-position.y) < unit*3.2 {
            if !scene.visitors.escape(bird) { scene.live(BirdsEffect.self)?.scatter(bird,in:scene) }
            self.bird = nil
            direction = side
            enter(.swipe)
        } else if abs(dx) < unit || step(to:clamp(point.x,scene),run:true,dt:dt,scene:scene) {
            motion.activity = .watch
            if age > 2 { enter(.rest) }
        }
    }

    // Each cat samples its own next action from the current surroundings.
    // Recent activities lose weight. Ineligible choices have no side effects.
    private func finishActivity(_ scene: SnowScene) {
        enter(.rest)
        let chance = (profile.isKitten ? 0.54 : 0.32)*(1-fatigue)
        if CGFloat.random(in:0...1) < chance { choose(scene) }
    }

    private func choose(_ scene: SnowScene) {
        let energy = profile.energyFactor*(1.2-0.65*fatigue)
        var choices: [(Intent,CGFloat)] = []
        func offer(_ intent: Intent,_ weight: CGFloat) {
            guard elapsed >= cooldown[intent,default:0], weight > 0 else { return }
            let bias: CGFloat
            switch intent {
            case .tab: bias = life.weight(.climbing)
            case .bird,.steal: bias = life.weight(.hunting)
            case .play,.company: bias = life.weight(.company)
            case .dig: bias = life.weight(.digging)
            case .roam: bias = life.weight(.exploring)
            case .nap: bias = life.mood == .sleepy ? 4 : 1
            default: bias = 1
            }
            let novelty: CGFloat = recent.last == intent ? 0.08 : (recent.contains(intent) ? 0.4 : 1)
            let score = -log(CGFloat.random(in:0.0001...1))/(weight*novelty*bias)
            choices.append((intent,score))
        }
        offer(.sniff,0.68*curiosity)
        offer(.stretch,0.42)
        offer(.groom,0.66)
        offer(.look,0.43)
        if fatigue > 0.3 || elapsed-lastMotion > 55 {
            offer(.nap,0.2+3*fatigue*profile.trait("sleepiness"))
        }
        if digSite(scene) != nil { offer(.dig,2.2*curiosity) }
        if scene.live(BirdsEffect.self) != nil { offer(.bird,2.8*energy) }
        offer(.roam,1.9)
        if !scene.individualTabs.isEmpty { offer(.tab,3.2*energy) }
        if shelf != nil {
            offer(.descend,1.1)
            offer(.hop,2.5*energy)
        } else {
            if availableToPlay {
                offer(.company,4.1)
                offer(.play,(profile.isKitten ? 4.1 : 1.75)*energy)
            }
            offer(.steal,1.6*curiosity)
        }
        for (intent,_) in choices.sorted(by:{ $0.1 < $1.1 }) {
            guard perform(intent,in:scene) else { continue }
            cooldown[intent] = elapsed + .random(in:3...11)
            recent = Array((recent+[intent]).suffix(3))
            return
        }
        if shelf != nil { jumpDown(scene) } else { enter(.rest) }
    }

    func perform(_ intent: Intent,in scene: SnowScene) -> Bool {
        switch intent {
        case .company:
            let options: [CatVisit.Kind]
            switch life.mood {
            case .sleepy: options = [.doze,.doze,.cuddle]
            case .frisky: options = [.wrestle,.wrestle,.wash]
            case .affectionate: options = [.wash,.cuddle,.doze]
            default: options = CatVisit.Kind.allCases + [.wrestle]
            }
            return startVisit(options.randomElement()!,in:scene)
        case .play: return startTag(scene)
        case .dig:
            guard digSite(scene) != nil else { return false }
            enter(.dig)
        case .sniff: enter(.sniff)
        case .bird:
            guard let node = scene.live(BirdsEffect.self)?.quarry(near:position) else { return false }
            if abs(node.position.y-position.y) < 5*unit {
                bird = node
                enter(.stalk)
            } else if shelf == nil && explore(scene,near:node.position) { bird = node }
            else { return false }
        case .tab: return explore(scene)
        case .steal:
            guard elapsed-lastTheft > 45 && fetch(scene) else { return false }
            lastTheft = elapsed
        case .descend:
            guard let shelf, let point = shelf.point(scene),
                  let grip = gripFor(shelf,point,scene), point.y-grip.bottom > 3*unit,
                  abs(position.x-grip.x) <= 1.5*unit else { return false }
            wallGrip = grip
            direction = grip.facing
            from = position
            to.y = grip.bottom
            destination = shelf
            self.shelf = nil
            enter(.descend)
        case .roam:
            if let shelf, let w = scene.windows[shelf.id] {
                let mid = (shelf.bounds.lowerBound+shelf.bounds.upperBound)/2
                goal = w.rect.minX+(shelf.localX < mid ? shelf.bounds.upperBound : shelf.bounds.lowerBound)
            } else { goal = clamp(.random(in:0...scene.size.width),scene) }
            enter(.stroll)
        case .hop: return crossWindow(scene)
        case .groom: enter(.groom)
        case .stretch: enter(.stretch)
        case .look: enter(.observe)
        case .nap: enter(.sleep)
        }
        return true
    }

    private func digSite(_ scene: SnowScene) -> (Pile,Int)? {
        let pile = shelf.flatMap { scene.windows[$0.id]?.pile } ?? scene.ground!
        let x = (shelf?.localX ?? position.x)+direction*unit*0.58
        guard let c = pile.column(forLocalX:x) else { return nil }
        for i in max(0,c-3)...min(pile.count-1,c+3) where pile.height(at:i) > 0.55 {
            return (pile,i)
        }
        return nil
    }

    private func dig(_ scene: SnowScene) {
        motion.activity = .dig
        gaze = CGPoint(x:position.x+direction*unit*0.67,y:position.y)
        if age >= activityTime { enter(.rest); return }
        if age < nextScrape { return }
        nextScrape += 0.19
        guard let (pile,c) = digSite(scene) else { enter(.sniff); return }
        let depth = min(1.7,pile.height(at:c))
        pile.setHeight(c,pile.height(at:c)-depth)
        let origin = CGPoint(x:position.x+direction*unit*0.55,y:position.y+3)
        scene.spawnChunk(at:origin,vx:-direction*CGFloat.random(in:70...155),vy:.random(in:55...98))
    }

    func update(dt: CGFloat,t: TimeInterval,in scene: SnowScene) -> Bool {
        if dragging { return true }
        elapsed += dt
        cursorPlay.sample(at:elapsed,inside:scene.cursorInside && scene.cursorPlayEnabled,speed:scene.cursorSpeed)
        if scene.cursorInside && scene.cursorSpeed > 36 { lastMotion = elapsed }
        let napping = mode == .sleep || (visit?.kind == .doze && visit?.started == true)
        let exertion: CGFloat = napping ? -0.034 : (inFlight || pace > 0 ? 0.009 : 0.001)
        fatigue = min(1,max(0,fatigue+dt*exertion))
        if elapsed >= nextCheck {
            nextCheck = elapsed+0.5
            life.update(time:elapsed,fatigue:fatigue,energy:tempo)
            // Sample preferences with the other slow checks, never per paw.
            tempo = 1 + 0.32*(profile.energyFactor-1)
            saver = Performance.current == .saver
            hidden = DesktopSurfaces.covers(scene.screenFrame,windows:scene.windowOrder)
            if placement.isHidden != hidden { placement.isHidden = hidden }
            if let toy, toy.isHidden != hidden { toy.isHidden = hidden }
        }
        guard !hidden else { return true }
        if !scene.cursorPlayEnabled || !scene.cursorInside {
            annoyedUntil = 0
            invitation = nil
        }
        if let pending = invitation {
            if elapsed > pending.expires { invitation = nil }
            else if scene.cursor.y-pending.point.y >= 110 && toy == nil && !previewing &&
                        scene.cursor.y > scene.size.height*0.55 {
                let candidates = scene.pets.compactMap { $0 as? CatTraversal }.filter {
                    $0.invitation != nil && !$0.dragging && !$0.hidden && $0.toy == nil && !$0.previewing
                }
                func distance(_ cat: CatTraversal) -> CGFloat {
                    hypot(cat.position.x-pending.point.x,cat.position.y-pending.point.y)
                }
                if candidates.min(by:{ distance($0) < distance($1) }) === self { pursueCursor(scene) }
            }
        }
        let approaching = mode == .stroll && destination != nil
        if annoyed && !inFlight && !approaching && mode != .settle && mode != .follow { enter(.follow) }
        let pursuing = mode == .stalk && scene.visitors.pursuingMouse(self,target:bird)
        animationClock += pursuing ? scene.visitors.chaseDelta : dt
        let resting = (mode == .rest || mode == .observe || mode == .peek) && age > 0.45
        let tracking = scene.cursorInside && scene.cursorSpeed > 25 &&
            abs(scene.cursor.x-position.x) < unit*14
        let activeRate: CGFloat = saver ? 15 : (pursuing ? 60 : 30)
        let rate: CGFloat = napping ? 4 : (resting && !tracking ? 6 : activeRate)
        let minimum = pursuing && !saver ? 1.0/75 : 1/rate-0.001
        guard animationClock >= minimum else { return true }
        let delta = min(0.25,animationClock)
        animationClock = 0
        age += delta
        motion.age = Float(age)
        motion.time += Float(delta)
        motion.speed = 0
        motion.pace = nil
        motion.progress = 0
        motion.backward = false
        motion.tilt = 0
        let cur = scene.cursor
        let range = hypot(cur.x-position.x,cur.y-position.y-unit)
        let active = scene.cursorInside && scene.cursorSpeed > 36
        gaze = scene.cursorInside && range < unit*(7+8*profile.trait("curiosity")) ? cur : nil
        if let ledge = shelf, !inFlight {
            if let pt = ledge.point(scene), pt.y < scene.size.height-scene.safeTop-unit*2.1 {
                position = pt
            } else { fall(scene) }
        }
        if shelf == nil && !inFlight { position.y = ground(position.x,scene) }
        // Follow from either screen edge and from quiet activities. Finish
        // a committed jump, climb or interaction before changing course.
        let canInterrupt = mode == .peek || mode == .rest || mode == .observe ||
            mode == .sniff || mode == .groom || mode == .stretch || mode == .sleep ||
            (mode == .stroll && destination == nil)
        if !previewing && canInterrupt && scene.cursorPlayEnabled && scene.cursorInside &&
            scene.cursorFollower?.mode != .follow && scene.cursorFollower?.annoyed != true &&
            cursorPlay.invite(at:elapsed) {
            scene.cursorFollower = self
            nextCursorRoute = elapsed
            gaze = cur
            enter(.follow)
        }
        if inFlight { fly(scene,dt:delta) }
        else {
            switch mode {
            case .ball: chaseBall(in:scene,dt:delta)
            case .peek:
                motion.activity = .peek
                if age > peekTime { goal = clamp(position.x+direction*unit*entryDistance,scene); enter(.stroll) }
            case .stroll:
                // Track a moving window and cancel if either edge becomes blocked.
                if let target = destination, let shelf {
                    guard let x = CatRoutes.takeoff(in:scene,from:shelf,to:target,unit:unit)
                    else { enter(.rest); break }
                    goal = x
                }
                if let destination, let moving = destination.point(scene), shelf == nil {
                    if let wall = scene.windows[destination.tabOwner], moving.y-position.y > unit*4.8 {
                        goal = clamp(moving.x < wall.rect.midX ? wall.rect.minX-1.4*unit : wall.rect.maxX+1.4*unit,scene)
                    } else {
                        let approach: CGFloat = goal < moving.x ? -1 : 1
                        goal = clamp(moving.x+approach*unit*1.83,scene)
                    }
                }
                if let destination, destination.point(scene) == nil {
                    enter(.rest)
                    break
                }
                if step(to:goal,run:abs(goal-position.x)>unit*3,dt:delta,scene:scene) {
                    if previewing {
                        passesRemaining -= 1
                        enter(.rest)
                    } else if destination != nil {
                        // A blocked step also returns true. Never launch short of the edge.
                        if shelf != nil && abs(position.x-goal) > 1.5 { enter(.rest) }
                        else { launch(scene) }
                    } else { finishActivity(scene) }
                }
            case .observe:
                motion.activity = .observe
                gaze = nil
                if active && range < unit*8 { enter(.rest) } else if age > wait { finishActivity(scene) }
            case .rest:
                if previewing {
                    motion.activity = .watch
                    if age >= 1.15 {
                        goal = clamp(position.x < scene.size.width/2 ? scene.size.width-unit*3 : unit*3,scene)
                        enter(.stroll)
                    }
                    break
                }
                motion.activity = gaze == nil ? .sit : .watch
                if let gaze, abs(gaze.x-position.x) > unit*0.95 && age > 0.6 { direction = gaze.x>position.x ? 1 : -1 }
                if shelf == nil && age > 0.45 && elapsed > nextSeparation {
                    nextSeparation = elapsed + .random(in:0.7...1.4)
                    if let other = scene.pets.compactMap({ $0 as? CatTraversal }).first(where: {
                        $0 !== self && $0.mode == .rest && hypot($0.position.x-position.x,$0.position.y-position.y) < unit+$0.unit
                    }) {
                        let side: CGFloat = position.x < other.position.x ? -1 : 1
                        goal = clamp(position.x+side*unit*CGFloat.random(in:2.4...4),scene)
                        if abs(goal-position.x) > unit { enter(.stroll); break }
                    }
                }
                if age > wait { choose(scene) }
            case .follow:
                followPointer(scene,dt:delta,range:range)
            case .dig: dig(scene)
            case .sniff:
                motion.activity = .sniff
                gaze = nil
                if age > activityTime { finishActivity(scene) }
            case .social: meet(scene,dt:delta)
            case .tag, .dash:
                playTag(scene,dt:delta)
            case .stalk:
                chaseBird(scene,dt:delta)
            case .fetch:
                if step(to:goal,run:true,dt:delta,scene:scene) {
                    if let p = target?.topPiece?.center {
                        direction = p.x > position.x ? 1 : -1
                        enter(.swipe)
                    } else { returnToy(); enter(.rest) }
                }
            case .swipe:
                motion.activity = .swipe
                motion.progress = Float(min(1,age/0.69))
                gaze = target?.topPiece?.center ?? gaze
                if age > 0.29 {
                    if let p = target, let piece = p.topPiece, hypot(piece.center.x-position.x,piece.center.y-position.y) < max(86,unit*3.6),
                       let n = p.takeTopPiece() {
                        toy = n
                        n.zPosition = 71
                        n.setScale(0.84)
                        scene.addChild(n)
                        goal = clamp(position.x-direction*unit*4,scene)
                        enter(.carry)
                    } else { scatter(scene) }
                }
                if age > 0.7 { returnToy(); enter(.rest) }
            case .carry:
                motion.activity = .carry
                _ = step(to:goal,run:true,dt:delta,scene:scene)
                if age > 3 { enter(.roll) }
            case .roll:
                motion.activity = .roll
                if age > activityTime { returnToy(); enter(.groom) }
            case .shake:
                motion.activity = .shake
                if age > 0.8 { enter(.rest) }
            case .stretch:
                motion.activity = .stretch
                if age > activityTime { finishActivity(scene) }
            case .settle:
                motion.activity = .land
                let recovery = 0.17+0.14*landingForce
                motion.progress = Float(min(1,age/recovery))
                motion.speed = Float(landingForce)
                if age > recovery {
                    if startled { startled = false; enter(.shake) }
                    else if annoyed && route.isEmpty {
                        // Give the cat time to track the pointer after a long climb.
                        annoyedUntil = elapsed + 10
                        enter(.follow)
                    }
                    else if let next = route.first {
                        if let point = next.point(scene), abs(point.x-position.x) <= unit*10,
                           point.y < scene.size.height-scene.safeTop-2.2*unit {
                            destination = route.removeFirst()
                            launch(scene)
                        } else { enter(.rest) }
                    }
                    else if let bird, bird.scene === scene && abs(bird.position.y-position.y) < unit*3 {
                        enter(.stalk)
                    }
                    else if let shelf, let w = scene.windows[shelf.id] {
                        goal = w.rect.minX+(direction > 0 ? shelf.bounds.upperBound : shelf.bounds.lowerBound)
                        enter(.stroll)
                    } else { finishActivity(scene) }
                }
            case .sleep:
                motion.activity = .nap
                gaze = nil
                if age > activityTime || (active && range < unit*1.9) { enter(.stretch) }
            case .groom:
                motion.activity = .groom
                if age > activityTime { finishActivity(scene) }
            default: break
            }
        }
        let focus = gaze ?? CGPoint(x:position.x+direction*unit*2,y:position.y+unit)
        let look = SIMD2<Float>(Float(tanh((focus.x-position.x)*direction/(2*unit))),
                                Float(tanh((focus.y-position.y-unit)/(2*unit))))
        motion.gaze += (look-motion.gaze)*Float(1-exp(-delta*12))
        let blink = max(0,min(1,1.26-abs(elapsed-nextBlink)/blinkWidth))
        motion.blink = Float(blink*blink*(3-2*blink))
        if elapsed > nextBlink+blinkWidth*1.26 {
            nextBlink = elapsed + .random(in:2.2...6.4)
            blinkWidth = resting && Bool.random() ? .random(in:0.29...0.54) : 0.12
        }
        motion.annoyed = annoyed
        let settling = (mode == .rest || mode == .observe) && age < 0.45
        let response:CGFloat = settling ? 9 : (inFlight ? 22 : 16)
        presentPose(in:scene,dt:delta,response:Float(response))
        place()
        return true
    }

    private func stopPlayback() {
        poseTimer?.invalidate()
        poseTimer = nil
        lastDraw = 0
    }

    // Only the small 3D view needs extra samples. The weather, physics,
    // window tracking and behaviour clocks stay at their adaptive rates.
    private func presentPose(in scene: SnowScene, dt: CGFloat, response: Float) {
        guard !saver, motion.needsInBetweenPoses, dt > 0.04,
              let view = scene.animalStage.motion, view.count <= 2, view.window != nil else {
            stopPlayback()
            displayed = motion
            model.pose(motion,smoothing:1-exp(-Float(dt)*response))
            motionView?.changed(placement)
            poseCount += 1
            return
        }
        let now = CACurrentMediaTime()
        segment.advance(to:motion,from:poseTimer == nil ? displayed : nil,at:now,duration:min(0.2,dt))
        poseResponse = response
        // Do not restart the timer at the end of every simulation step.
        // A single clock keeps the spacing even across rate changes.
        guard poseTimer == nil else { return }
        lastDraw = now
        let interval = drawBudget.interval(wall:now,cpu:FrameBudget.processSeconds(),rate:view.poseRate,
                                           surfaces:scene.windowOrder.count)
        let timer = Timer(fire:Date(timeIntervalSinceNow:interval),interval:interval,repeats:true) {
            [weak self, weak scene, weak view] timer in
            guard let self, let scene, let view, view.window != nil, view.count <= 2,
                  !scene.isPaused, !self.hidden, !self.dragging, self.placement.parent != nil else {
                timer.invalidate()
                self?.stopPlayback()
                return
            }
            let now = CACurrentMediaTime()
            let dt = Float(min(0.2,now-self.lastDraw))
            self.lastDraw = now
            self.displayed = self.segment.sample(at:now)
            self.model.pose(self.displayed,smoothing:1-exp(-dt*self.poseResponse))
            view.changed(self.placement,drawNow:true)
            self.poseCount += 1
            if now > self.segment.endTime+0.025 {
                self.stopPlayback()
                return
            }
            let next = self.drawBudget.interval(wall:now,cpu:FrameBudget.processSeconds(),rate:view.poseRate,
                                           surfaces:scene.windowOrder.count)
            timer.fireDate = Date(timeIntervalSinceNow:max(0.005,next-(CACurrentMediaTime()-now)))
        }
        poseTimer = timer
        RunLoop.main.add(timer,forMode:.common)
    }

    func click(at p: CGPoint,count: Int,in scene: SnowScene) -> Bool {
        guard !hidden, abs(p.x-position.x) < unit, p.y >= position.y, p.y < position.y+2.1*unit else { return false }
        if count == 1 && tease(at:p,in:scene) { return true }
        if !inFlight && toy == nil {
            annoyedUntil = 0
            life.react(.affectionate,at:elapsed,duration:24)
            enter(.groom)
        }
        for i in 0..<4 {
            let spark = glowSprite(.systemPink,size:12,alpha:0.85)
            spark.position = CGPoint(x:p.x+CGFloat(i-2)*9,y:p.y)
            spark.zPosition = 72
            scene.addChild(spark)
            spark.run(.sequence([.group([.moveBy(x:0,y:44,duration:0.8),.fadeOut(withDuration:0.8)]),.removeFromParent()]))
        }
        return true
    }
}
