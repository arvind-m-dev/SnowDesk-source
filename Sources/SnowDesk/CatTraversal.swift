import SpriteKit
import SceneKit

final class PetViewport: SCNView {
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var acceptsFirstResponder: Bool { false }
}

/// World positions live in the host screen's point coordinates. Only the model uses 3D units.
final class CatTraversal: DesktopPet {
    let profile: PetProfile
    enum Mode {
        case ball, peek, rest, stroll, follow, swipe, windUp, jump, scaleWall, pullUp, settle
        case sleep, groom, fetch, carry, tag, dash, social, stalk, stretch, roll, shake
        case approach, ascend, descend, observe, yarn, dig, sniff, openBox, openTab, cling
    }
    enum Intent {
        case play, company, dig, bird, window, branch, box, openBox, tab, dock, edge, steal, descend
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
    private var nextTab: CGFloat = 0
    private(set) var mode: Mode = .peek
    private(set) var position: CGPoint = .zero
    private let model: FelineModel
    private let placement = SCNNode()
    private let shadow: SKSpriteNode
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
    private var arc: CGFloat = 0, duration: CGFloat = 0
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
    var annoyed: Bool { elapsed < annoyedUntil }
    var hasDestination: Bool { destination != nil }
    var standingOn: CGWindowID? { shelf?.id }

    // The click belongs to the foreground app. Only observe its location.
    @discardableResult
    func tease(at point: CGPoint, in scene: SnowScene) -> Bool {
        guard scene.cursorPlayEnabled, !dragging, toy == nil, !hidden else { return false }
        let center = scene.animalStage.motion?.displayedFoot(of:placement) ?? position
        guard abs(point.x-center.x) <= unit, point.y >= center.y, point.y <= center.y+2.1*unit else { return false }
        if let other = scene.cursorFollower, other !== self {
            other.annoyedUntil = 0
            if other.mode == .follow { other.enter(.rest) }
        }
        if scene.playBall.player === self { scene.playBall.clear() }
        endPair()
        scene.cursorFollower = self
        annoyedUntil = elapsed + .random(in:4.5...7)
        swatAt = elapsed
        life.react(.frisky,at:elapsed,duration:7)
        if !inFlight { enter(.follow) }
        return true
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
        placement.addChildNode(model.body)
        placement.simdScale = V3(repeating:Float(unit))
        scene.animalStage.addCat(placement)
        shadow = SKSpriteNode(texture: Tex.glow, size: CGSize(width:unit*1.82,height:unit*0.26))
        shadow.color = .black
        shadow.colorBlendFactor = 1
        shadow.zPosition = 69
        scene.addChild(shadow)
        recolor()
        call(scene)
        // Opt-in entrance preview. Resume autonomous play after the last pass.
        if CommandLine.arguments.contains("--cat-run"), scene.effect(of:CatTraversal.self) == nil {
            previewRuns(CommandLine.arguments.contains("--three-passes") ? 3 : 1,in:scene)
        }
        model.pose(motion)
        place()
    }

    func recolor() {
        let base = profile.fur
        model.black.diffuse.contents = base
        model.stripe.diffuse.contents = base.blended(withFraction:0.38,of:.black) ?? base
        model.coat.diffuse.contents = base.blended(withFraction:0.12,of:.white) ?? base
    }

    func resize() {
        unit = profile.catUnit
        placement.simdScale = V3(repeating:Float(unit))
        shadow.size = CGSize(width:unit*1.82,height:unit*0.26)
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
        dragging = true
        placement.name = "dragging"
        returnToy()
        startled = false
        shelf = nil
        destination = nil
        position = CGPoint(x:clamp(point.x,scene),y:max(0,min(point.y,scene.size.height-scene.safeTop-2*unit)))
        motion.activity = .leap
        model.pose(motion)
        place()
    }

    func release(in scene: SnowScene) { dragging = false; placement.name = nil; fall(scene) }

    func detach() {
        endPair()
        returnToy()
        placement.removeFromParentNode()
        shadow.removeFromParent()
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
        if next == .ascend { planRetreat(toward:to.y) }
        if ![.stroll,.follow,.fetch,.carry,.approach,.dash,.tag,.stalk,.ball].contains(next) { pace = 0 }
        if ![.windUp,.jump,.scaleWall,.cling,.pullUp,.descend].contains(next) { wallGrip = nil }
        mode = next
        age = 0
        switch next {
        case .sleep: activityTime = .random(in:14...64)
        case .stretch: activityTime = .random(in:1.1...2.2)
        case .groom: activityTime = .random(in:1.8...5.6)
        case .yarn, .roll: activityTime = .random(in:1.5...4)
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

    private var inFlight: Bool { [.windUp,.jump,.scaleWall,.pullUp,.cling,.yarn,.ascend,.descend].contains(mode) }
    private func clamp(_ x: CGFloat, _ scene: SnowScene) -> CGFloat {
        let margin = min(scene.size.width*0.25,unit*1.12)
        return max(margin,min(scene.size.width-margin,x))
    }

    private func place() {
        let point = V3(Float(position.x),Float(position.y),0)
        if placement.simdPosition != point { placement.simdPosition = point }
        if model.body.simdScale.x != Float(direction) { model.body.simdScale.x = Float(direction) }
        shadow.position = CGPoint(x:position.x,y:position.y+2)
        shadow.alpha = inFlight ? 0 : 0.32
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
        let blend = FelineMotion.runWeight(Float(pace))
        motion.pace = Float(pace)
        // Integrate travel in points per second. Only the sampled leg phase
        // is bandwidth-limited on a slow display.
        let cycle: CGFloat = 1.04+1.64*CGFloat(blend)
        var distance = min(abs(dx),dt*unit*(previous+pace)*0.5*agility*tempo)
        let delta = direction*distance
        if var ledge = shelf {
            guard !ledge.isProp else { return true }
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
        motion.stride += Float(min(0.43,distance/(unit*cycle)))*2 * .pi
        motion.activity = toy != nil ? .carry : (gallop ? .run : .walk)
        motion.speed = gallop ? 1 : 0.4
        return abs(dx) <= distance
    }

    /// Pick exposed windows only. A long climb approaches the nearer edge before hooking both paws over it.
    @discardableResult
    func explore(_ scene: SnowScene, dock: Bool = false, near quarry: CGPoint? = nil) -> Bool {
        guard !inFlight else { return false }
        let occupied = scene.pets.compactMap { pet -> CGPoint? in
            guard let cat = pet as? CatTraversal, cat !== self else { return nil }
            return cat.destination?.point(scene) ?? cat.position
        }
        let path = CatRoutes.path(in:scene,from:position,on:shelf,unit:unit,
                                  confidence:life.confidence,dock:dock,near:quarry,occupied:occupied)
        guard let ledge = path.first, let point = ledge.point(scene) else { return false }
        destination = ledge
        route = Array(path.dropFirst())
        let side: CGFloat = ledge.isProp ? (point.x > position.x ? 1 : -1) :
            (ledge.localX == ledge.bounds.upperBound ? -1 : 1)
        if let owner = ledge.tabOwner, let wall = scene.windows[owner], point.y-position.y > unit*4.8 {
            let left = point.x < wall.rect.midX
            goal = clamp(left ? wall.rect.minX-1.4*unit : wall.rect.maxX+1.4*unit,scene)
        } else { goal = clamp(point.x-side*unit*1.83,scene) }
        if shelf == nil && abs(position.x-goal) > unit*0.32 { enter(.stroll) }
        else { launch(scene) }
        return true
    }

    func goClimbing(_ scene: SnowScene) {
        if !explore(scene) { call(scene) }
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
        let pt = destination?.point(scene) ?? CGPoint(x:goal,y:ground(goal,scene))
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

        init?(_ wall: CGRect, landing: CGPoint, unit: CGFloat, width: CGFloat) {
            let inward: CGFloat = landing.x < wall.midX ? 1 : -1
            edge = inward > 0 ? wall.minX : wall.maxX
            guard edge >= 0, edge <= width, abs(landing.x-edge) <= 1.5*unit,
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
        guard !shelf.isProp, let wall = scene.windows[shelf.tabOwner ?? shelf.id],
              wall.visible else { return nil }
        return WallGrip(wall.rect,landing:point,unit:unit,width:scene.size.width)
    }

    /// Compute time to apex and time to landing separately. The interpolated
    /// parabola has a constant downward acceleration, including high drops.
    private func planJump(_ scene: SnowScene, lift: CGFloat) {
        let gravity = max(1320,unit*66)
        let space = max(0,scene.size.height-scene.safeTop-unit*2.08-max(from.y,to.y))
        let rise = startled ? 0 : min(space,unit*lift + abs(to.x-from.x)*0.075)
        let peak = max(from.y,to.y)+rise
        let up = sqrt(2*(peak-from.y)/gravity)
        let down = sqrt(2*(peak-to.y)/gravity)
        // Scale traversal time while preserving the arc and exact landing point.
        // A startled drop still uses gravity alone.
        duration = max(0.16,(up+down)/(startled ? 1 : sqrt(tempo)))
        arc = gravity*(up+down)*(up+down)/8
        landingForce = min(1,down*1.65)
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
        guard y-position.y > unit*3 else { return }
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
                  live.exposed(in:scene,owner:destination.tabOwner ?? destination.id,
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
                else { enter(.ascend); retreatY = nil }
            }
        case .ascend, .descend:
            let distance = Self.climbDistance(age:age,dt:dt,speed:4.4*unit*tempo,
                                              pulse:0.85/4.4,frequency:15)
            let oldY = position.y
            let floor = ground(position.x,scene)
            let bottom = destination == nil ? floor : max(floor,to.y)
            position.y = mode == .ascend ? min(to.y,oldY+distance) : max(bottom,oldY-distance)
            let travel = position.y-oldY
            motion.activity = .climb
            motion.stride += Float(min(0.39,max(-0.39,travel/(unit*1.32))))*2 * .pi
            gaze = CGPoint(x:position.x+direction*unit,y:position.y+2*unit)
            if mode == .ascend { pauseOnWall() }
            if mode == .ascend && position.y >= to.y {
                if Bool.random() { enter(.yarn) } else { springBack(scene) }
            }
            if mode == .descend && position.y <= floor {
                destination = nil
                land(scene)
            } else if mode == .descend && destination != nil && position.y <= to.y {
                fall(scene)
            }
        case .yarn:
            motion.activity = .yarn
            gaze = nil
            position.y = to.y+unit*0.07*sin(age*4)
            if age > activityTime { enter(.descend) }
        case .windUp:
            motion.activity = .crouch
            gaze = pt ?? to
            if let shelf, shelf.point(scene) == nil { fall(scene); return }
            motion.progress = Float(min(1,age/activityTime))
            if age > activityTime { shelf = nil; enter(.jump) }
        case .jump:
            let u = min(1,age/duration)
            if !climbing, let p = pt { to = p }
            position.x = from.x + (to.x-from.x)*u
            position.y = from.y + (to.y-from.y)*u + 4*arc*u*(1-u)
            motion.activity = .leap
            motion.progress = Float(u)
            motion.backward = (to.x-from.x)*direction < 0
            motion.tilt = Float(max(-1,min(1,(to.y-from.y+4*arc*(1-2*u))/(3*unit))))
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
            motion.stride += Float(min(0.39,amount/(unit*1.32)))*2 * .pi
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
            // Transfer weight after the shoulders clear the lip and brake
            // before touchdown instead of accelerating into the final pose.
            let shift = u*u
            position.x = from.x + (pt.x-from.x)*shift*(3-2*u)
            position.y = from.y + (pt.y-from.y)*(1-(1-u)*(1-u)) + 0.28*unit*sin(u * .pi)
            if u >= 1 { land(scene) }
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
        if shelf?.isProp == true { return }
        let pile = shelf.flatMap { scene.windows[$0.id]?.pile } ?? scene.ground!
        let x = shelf?.localX ?? position.x
        guard let c = pile.column(forLocalX:x), pile.height(at:c) > 0.8 else { return }
        for i in max(0,c-3)...min(pile.count-1,c+3) {
            pile.setHeight(i,pile.height(at:i)-1.4)
            scene.spawnChunk(at:position,vx:.random(in:-88...88),vy:.random(in:45...110))
        }
    }

    @discardableResult
    func visitProp(_ scene: SnowScene, gift: Bool) -> Bool {
        guard shelf == nil, !inFlight, toy == nil, !dragging else { return false }
        let others = scene.pets.compactMap { $0 as? CatTraversal }.filter { $0 !== self }
        let choices: [CatShelf]
        if gift {
            choices = scene.effects.compactMap { effect in
                guard let box = effect as? PresentEffect,
                      !others.contains(where: { $0.destination?.gift === box || $0.shelf?.gift === box }) else { return nil }
                return CatShelf(id:0,localX:0,bounds:0...0,gift:box)
            }
        } else {
            choices = scene.treeTargets.compactMap { point in
                guard !others.contains(where:{ $0.destination?.branch == point || $0.shelf?.branch == point }) else { return nil }
                return CatShelf(id:0,localX:0,bounds:0...0,branch:point)
            }
        }
        for choice in choices.shuffled() {
            guard let p = choice.point(scene), p.y > position.y+5,
                  p.y < scene.size.height-scene.safeTop-unit*2.3 else { continue }
            destination = choice
            let side: CGFloat = p.x < scene.size.width/2 ? 1 : -1
            goal = clamp(p.x+side*unit*2.1,scene)
            enter(.stroll)
            return true
        }
        return false
    }

    private var pawTime: CGFloat = 0
    private var tapped = false
    var canChaseBall: Bool {
        !previewing && !hidden && !dragging && shelf == nil && destination == nil && toy == nil &&
            (mode == .rest || mode == .observe || mode == .stroll)
    }

    func beginChase() {
        enter(.ball)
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
        direction = dx >= 0 ? 1 : -1
        if abs(dx) < unit*1.25 && height < 1.1*unit {
            pawTime = 0.43
            tapped = false
            motion.activity = .crouch
            motion.progress = 0.85
        } else if age < 0.32 || abs(dx) < unit*0.97 {
            motion.activity = .watch
        } else {
            let lead = max(-unit,min(unit,ball.velocity.dx*0.18))
            let aim = clamp(ball.point.x+lead-direction*unit*0.82,scene)
            _ = step(to:aim,run:abs(dx)>unit*2.5,dt:dt,scene:scene)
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
            let distance: CGFloat = kind == .wrestle ? 0.91 : kind == .wash ? 0.67 : 0.51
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
            motion.progress = (phase/0.74).truncatingRemainder(dividingBy:1)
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
                other.goal = other.clamp(position.x+side*unit*1.25,scene)
                other.launch(scene)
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
            if shelf != nil && scene.cursor.y < position.y-2*unit {
                jumpDown(scene)
            } else if age < 0.18 {
                motion.activity = .crouch
            } else if range < 1.8*unit || elapsed-swatAt < 0.32 {
                if elapsed-swatAt > 0.55 { swatAt = elapsed }
                motion.activity = .swipe
                motion.progress = Float(min(1,(elapsed-swatAt)/0.38))
            } else if abs(dx) > unit*0.82 {
                let x = CursorPlay.aim(scene.cursor,velocity:scene.cursorVel,unit:unit)
                _ = step(to:clamp(x-direction*unit*0.65,scene),run:true,dt:dt,scene:scene)
            }
            return
        }
        guard scene.cursorPlayEnabled, cursorPlay.interested(at:elapsed) else {
            enter(.rest)
            return
        }
        let point = scene.cursor
        gaze = point
        let dx = point.x-position.x
        if abs(dx) > 0.55*unit { direction = dx > 0 ? 1 : -1 }
        guard age >= cursorPlay.reaction else { return }
        let aim = CursorPlay.aim(point,velocity:scene.cursorVel,unit:unit)
        let side: CGFloat = dx > 0 ? 1 : -1
        let target = clamp(aim-side*unit*0.85,scene)
        if range < 1.4*unit {
            enter(.swipe)
        } else if cursorPlay.pounce && shelf == nil && abs(dx) > 1.6*unit &&
                    range < 3.4*unit && point.y < position.y+1.8*unit {
            goal = target
            launch(scene)
        } else if abs(dx) < 1.2*unit {
            // Only climb if the pointer is actually near an exposed surface.
            if age > 0.8 && point.y > position.y+2.6*unit {
                if !explore(scene,near:point) && !explore(scene,dock:true,near:point) {
                    enter(.rest)
                }
            }
        } else if (target-position.x)*side > 0 {
            if step(to:target,run:range>unit*4,dt:dt,scene:scene), shelf != nil,
               point.y < position.y-unit && abs(dx) > 2*unit {
                jumpDown(scene)
            }
        }
    }

    func chaseVisitor(_ node: SKNode) {
        guard canChaseBall else { return }
        bird = node
        enter(.stalk)
    }

    private func chaseBird(_ scene: SnowScene, dt: CGFloat) {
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
            if shelf != nil { direction = side; enter(.swipe) }
            else {
                goal = clamp(point.x+side*unit*0.7,scene)
                launch(scene)
            }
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
            case .window,.edge,.branch: bias = life.weight(.climbing)
            case .bird,.steal: bias = life.weight(.hunting)
            case .play,.company: bias = life.weight(.company)
            case .dig: bias = life.weight(.digging)
            case .roam,.box,.tab,.dock: bias = life.weight(.exploring)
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
        if shelf?.gift != nil { offer(.openBox,5*curiosity) }
        if shelf?.isProp != true {
            if digSite(scene) != nil { offer(.dig,2.2*curiosity) }
            if scene.live(BirdsEffect.self) != nil { offer(.bird,2.8*energy) }
            offer(.roam,1.9)
            if !scene.visibleWindows.isEmpty { offer(.window,2.6*energy) }
            if PlayTab.enabled && scene.effect(of:PlayTab.self) == nil && elapsed > nextTab &&
                position.y < scene.size.height-scene.safeTop-4*unit-40 { offer(.tab,1.35*curiosity) }
        }
        if shelf != nil {
            offer(.descend,1.1)
            offer(.hop,2.5*energy)
        } else {
            if availableToPlay {
                offer(.company,4.1)
                offer(.play,(profile.isKitten ? 4.1 : 1.75)*energy)
            }
            offer(.edge,1.05*energy)
            offer(.branch,2*curiosity)
            offer(.box,2.7*curiosity)
            offer(.dock,2.2)
            offer(.steal,1.6*curiosity)
            offer(.hop,1.45*energy)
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
            default: options = CatVisit.Kind.allCases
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
        case .window: return explore(scene)
        case .dock: return explore(scene,dock:true)
        case .branch: return visitProp(scene,gift:false)
        case .box: return visitProp(scene,gift:true)
        case .openBox: enter(.openBox)
        case .tab:
            guard PlayTab.enabled, scene.effect(of:PlayTab.self) == nil else { return false }
            enter(.openTab)
        case .edge:
            goal = clamp(position.x < scene.size.width/2 ? 0 : scene.size.width,scene)
            enter(.approach)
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
        case .hop:
            if shelf != nil { jumpDown(scene) }
            else {
                let side: CGFloat = position.x < scene.size.width/2 ? 1 : -1
                goal = clamp(position.x+side*unit*CGFloat.random(in:2.7...5.7),scene)
                launch(scene)
            }
        case .groom: enter(.groom)
        case .stretch: enter(.stretch)
        case .look: enter(.observe)
        case .nap: enter(.sleep)
        }
        return true
    }

    private func digSite(_ scene: SnowScene) -> (Pile,Int)? {
        guard shelf?.isProp != true else { return nil }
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

    private func pawAtProp(_ scene: SnowScene) {
        motion.activity = .swipe
        motion.progress = Float(min(1,age/0.63))
        if mode == .openBox {
            if age > 0.32 {
                if let box = shelf?.gift { _ = box.click(at:box.position,count:1,in:scene) }
                springBack(scene)
            }
        } else if age > 0.3 && nextTab < elapsed && PlayTab.enabled && scene.effect(of:PlayTab.self) == nil {
            let point = CGPoint(x:position.x+direction*unit*2.8,y:position.y+unit*0.45)
            let tab = PlayTab(at:point,in:scene)
            scene.add(tab)
            nextTab = elapsed + .random(in:45...100)
        } else if age > 0.68 {
            if let w = scene.windows[PlayTab.id], w.visible, w.rect.width > 20, nextTab > elapsed {
                let x = min(w.rect.width*0.8,max(w.rect.width*0.2,position.x-w.rect.minX))
                destination = CatShelf(id:w.id,localX:x,bounds:8...(w.rect.width-8))
                launch(scene)
            } else { enter(.rest) }
        }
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
            placement.isHidden = hidden
            shadow.isHidden = hidden
            toy?.isHidden = hidden
        }
        guard !hidden else { return true }
        if !scene.cursorPlayEnabled || !scene.cursorInside { annoyedUntil = 0 }
        if annoyed && !inFlight && mode != .settle && mode != .follow { enter(.follow) }
        animationClock += dt
        let resting = (mode == .rest || mode == .observe || mode == .peek) && age > 0.45
        let tracking = scene.cursorInside && scene.cursorSpeed > 25 &&
            abs(scene.cursor.x-position.x) < unit*14
        let rate: CGFloat = napping ? 4 : (resting && !tracking ? 6 : (saver ? 15 : 30))
        guard animationClock >= 1/rate-0.001 else { return true }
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
        let canInterrupt = mode == .rest || mode == .observe ||
            (mode == .stroll && destination == nil && age > 0.75)
        if !previewing && canInterrupt && age > 0.35 && scene.cursorPlayEnabled && shelf?.isProp != true &&
            scene.cursorFollower?.mode != .follow &&
            cursorPlay.invite(at:elapsed,distance:range/unit,playfulness:profile.trait("playfulness"),
                              energy:tempo,fatigue:fatigue,kitten:profile.isKitten) {
            scene.cursorFollower = self
            enter(.follow)
        }
        if inFlight { fly(scene,dt:delta) }
        else {
            switch mode {
            case .ball: chaseBall(in:scene,dt:delta)
            case .peek:
                motion.activity = .peek
                if age > peekTime { goal = clamp(position.x+direction*unit*entryDistance,scene); enter(.stroll) }
            case .approach:
                if step(to:goal,run:true,dt:delta,scene:scene) {
                    direction = goal < scene.size.width/2 ? -1 : 1
                    position.x = direction < 0 ? unit*0.52 : scene.size.width-unit*0.52
                    to.y = (scene.size.height-scene.safeTop-unit*2.5)*CGFloat.random(in:0.32...0.95)
                    enter(.ascend)
                }
            case .stroll:
                if let destination, let moving = destination.point(scene), shelf == nil {
                    if let id = destination.tabOwner, let wall = scene.windows[id], moving.y-position.y > unit*4.8 {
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
                if step(to:goal,run:abs(goal-position.x)>unit*3 || shelf?.id == DesktopSurfaces.dockID,dt:delta,scene:scene) {
                    if previewing {
                        passesRemaining -= 1
                        enter(.rest)
                    } else if destination != nil { launch(scene) } else { finishActivity(scene) }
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
            case .openTab,.openBox: pawAtProp(scene)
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
                    else if shelf?.isProp == true {
                        if shelf?.branch != nil && scene.snowFalling {
                            for _ in 0..<7 { scene.spawnChunk(at:position,vx:.random(in:-39...39),vy:.random(in:5...38)) }
                        }
                        enter(.rest)
                        wait = .random(in:3...7)
                    } else if let shelf, let w = scene.windows[shelf.id] {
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
        model.pose(motion,smoothing:Float(1-exp(-delta*response)))
        place()
        return true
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
