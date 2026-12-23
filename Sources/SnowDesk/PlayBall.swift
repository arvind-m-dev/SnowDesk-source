import SpriteKit

/// Only one ball is in play per desktop. All clocks follow scene time, so a
/// sleeping Mac or a paused overlay cannot accumulate a queue of drops.
final class PlayBall {
    static var enabled: Bool { UserDefaults.standard.object(forKey:"catBall") as? Bool ?? true }
    private(set) weak var player: CatTraversal?
    private(set) var point = CGPoint.zero
    private(set) var velocity = CGVector.zero
    private(set) var hits = 0
    private(set) var active = false
    enum Toy: String, CaseIterable {
        case yarn, beach, tennis, balloon
        var gravity:CGFloat {
            switch self {
            case .balloon: return 240
            case .beach: return 590
            default: return 810
            }
        }
        var bounce:CGFloat {
            switch self {
            case .balloon: return 0.28
            case .beach: return 0.67
            case .tennis: return 0.72
            case .yarn: return 0.51
            }
        }
        var size:CGFloat {
            switch self {
            case .beach: return 1.24
            case .balloon: return 1.16
            case .tennis: return 0.89
            case .yarn: return 1
            }
        }
    }
    private(set) var toy:Toy = .yarn
    private var bag = [Toy]()
    private var lastToy:Toy?
    private func nextToy() -> Toy {
        if bag.isEmpty {
            bag = Toy.allCases.shuffled()
            if lastToy == nil, CommandLine.arguments.contains("--three-passes"),
               let index = bag.firstIndex(of:.balloon) {
                bag.swapAt(index,bag.count-1)
            } else if bag.last == lastToy { bag.swapAt(0,bag.count-1) }
        }
        let picked = bag.removeLast()
        lastToy = picked
        return picked
    }
    // The weighted mean is 29.6 minutes. Advance in active scene time only.
    static func nextDelay() -> CGFloat {
        switch Int.random(in:0..<20) {
        case 0..<3: return .random(in:300...600)
        case 3..<6: return .random(in:600...1200)
        default: return .random(in:1680...2820)
        }
    }
    private(set) var wait = PlayBall.nextDelay()
    private(set) var remaining: CGFloat = 0
    private(set) var resting = false
    private var breakTime: CGFloat = 0
    private var departing: CGFloat = 0
    private var inSession: Bool { remaining > 0 || departing > 0 }

    private var age: CGFloat = 0
    private var limit = 0
    private(set) var radius: CGFloat = 8
    private let thread = CAShapeLayer()
    private(set) var fibers: [CGPoint] = []
    private var previous: [CGPoint] = []

    func resize() {
        guard let player else { return }
        let percent = UserDefaults.standard.object(forKey:"catBallSize") as? Double ?? 100
        radius = max(7,min(16,player.profile.catUnit*0.47))*toy.size*max(0.6,min(1.8,percent/100))
        ball.bounds = CGRect(x:0,y:0,width:2*radius,height:2*radius)
        fallback?.size = ball.bounds.size
    }

    // A lightly damped chain. The loose end trails the rolling ball, folds
    // against the ground and lifts when a paw sends the ball airborne.
    private func unwind(_ h: CGFloat, _ scene: SnowScene) {
        let length = radius*0.51
        if fibers.isEmpty {
            fibers = (0...12).map { CGPoint(x:point.x,y:point.y+CGFloat($0)*length) }
            previous = fibers
        }
        fibers[0] = CGPoint(x:point.x+radius*0.72*cos(spin),y:point.y+radius*0.72*sin(spin))
        for i in 1..<fibers.count {
            let p = fibers[i]
            fibers[i].x += (p.x-previous[i].x)*0.964
            fibers[i].y += (p.y-previous[i].y)*0.964-910*h*h
            previous[i] = p
        }
        for _ in 0..<4 {
            for i in 1..<fibers.count {
                let x = fibers[i].x-fibers[i-1].x, y = fibers[i].y-fibers[i-1].y
                let d = max(0.001,hypot(x,y))
                let k = (1-length/d)*(i == 1 ? 1 : 0.5)
                if i > 1 {
                    fibers[i-1].x += x*k
                    fibers[i-1].y += y*k
                }
                fibers[i].x = max(0,min(scene.size.width-1,fibers[i].x-x*k))
                let floor = scene.ground.height(at:scene.ground.column(forLocalX:fibers[i].x) ?? 0)+1
                fibers[i].y = max(floor,fibers[i].y-y*k)
                if fibers[i].y == floor { previous[i].x = fibers[i].x }
            }
        }
    }

    private func threadPath() -> CGPath {
        let path = CGMutablePath()
        path.move(to:fibers[0])
        for i in 1..<fibers.count {
            let p = fibers[i-1], q = fibers[i]
            path.addQuadCurve(to:CGPoint(x:(p.x+q.x)/2,y:(p.y+q.y)/2),control:p)
        }
        return path
    }
    private var spin: CGFloat = 0
    private let ball = CALayer()
    private var fallback: SKSpriteNode?

    private static let yarn = Tex.make(64,64) { ctx,rect in
        let space = CGColorSpace(name:CGColorSpace.sRGB)!
        let colors = [NSColor(red:1,green:0.85,blue:0.52,alpha:1),
                      NSColor(red:0.99,green:0.32,blue:0.16,alpha:1),
                      NSColor(red:0.52,green:0.065,blue:0.14,alpha:1)]
        ctx.addEllipse(in:rect.insetBy(dx:1,dy:1))
        ctx.clip()
        if let gradient = CGGradient(colorsSpace:space,colors:colors.map(\.cgColor) as CFArray,locations:[0,0.6,1]) {
            ctx.drawRadialGradient(gradient,startCenter:CGPoint(x:20,y:46),startRadius:2,
                endCenter:CGPoint(x:32,y:32),endRadius:32,options:.drawsAfterEndLocation)
        }
        for angle: CGFloat in [0.9,-0.48] {
            ctx.saveGState()
            ctx.translateBy(x:32,y:32)
            ctx.rotate(by:angle)
            ctx.setLineWidth(1.5)
            for y in stride(from:-32,through:32,by:4) {
                ctx.setStrokeColor((y%8 == 0 ? NSColor.white : NSColor.brown).withAlphaComponent(0.46).cgColor)
                ctx.move(to:CGPoint(x:-33,y:y))
                ctx.addQuadCurve(to:CGPoint(x:33,y:y),control:CGPoint(x:0,y:y+17))
                ctx.strokePath()
            }
            ctx.restoreGState()
        }
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.57).cgColor)
        ctx.setLineWidth(3)
        for y: CGFloat in [4,12,20,43,51] {
            ctx.move(to:CGPoint(x:0,y:y))
            ctx.addQuadCurve(to:CGPoint(x:64,y:y+12),control:CGPoint(x:29,y:y+26))
            ctx.strokePath()
        }
    }

    static let textures:[Toy:SKTexture] = {
        var result = [Toy.yarn:yarn]
        for kind in [Toy.beach,.tennis,.balloon] {
            result[kind] = Tex.make(64,64) { ctx,rect in
                let balloon = kind == .balloon
                let shade = CGColorSpaceCreateDeviceRGB()
                if balloon {
                    ctx.setFillColor(NSColor.systemPink.cgColor)
                    ctx.move(to:CGPoint(x:32,y:10))
                    ctx.addLine(to:CGPoint(x:27,y:1))
                    ctx.addLine(to:CGPoint(x:37,y:1))
                    ctx.fillPath()
                }
                ctx.addEllipse(in:balloon ? CGRect(x:8,y:6,width:48,height:57) : rect.insetBy(dx:1,dy:1))
                ctx.clip()
                ctx.setFillColor((balloon ? NSColor.systemPink : NSColor(srgbRed:0.72,green:0.93,blue:0.06,alpha:1)).cgColor)
                ctx.fill(rect)
                if kind == .beach {
                    let colors:[NSColor] = [.systemRed,.white,.systemBlue,.white,.systemYellow,.white]
                    for (i,c) in colors.enumerated() {
                        ctx.setFillColor(c.cgColor)
                        ctx.move(to:CGPoint(x:23,y:43))
                        let a = CGFloat(i)*CGFloat.pi/3
                        ctx.addArc(center:CGPoint(x:23,y:43),radius:55,startAngle:a,endAngle:a+CGFloat.pi/3+0.01,clockwise:false)
                        ctx.fillPath()
                    }
                    ctx.setFillColor(NSColor.white.cgColor)
                    ctx.fillEllipse(in:CGRect(x:16,y:36,width:14,height:14))
                } else if kind == .tennis {
                    ctx.setStrokeColor(NSColor.white.cgColor)
                    ctx.setLineWidth(4)
                    for x in [-26,46] {
                        ctx.strokeEllipse(in:CGRect(x:x,y:-5,width:44,height:74))
                    }
                }
                let colors = [NSColor.white.withAlphaComponent(0.68),NSColor.clear,NSColor.black.withAlphaComponent(0.42)]
                if let g = CGGradient(colorsSpace:shade,colors:colors.map(\.cgColor) as CFArray,locations:[0,0.46,1]) {
                    ctx.drawRadialGradient(g,startCenter:CGPoint(x:20,y:47),startRadius:1,
                        endCenter:CGPoint(x:28,y:39),endRadius:40,options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
                }
                if balloon {
                    ctx.setFillColor(NSColor.white.withAlphaComponent(0.85).cgColor)
                    ctx.fillEllipse(in:CGRect(x:16,y:40,width:6,height:12))
                }
            }
        }
        return result
    }()

    private func pop(in scene:SnowScene) {
        for i in 0..<12 {
            let a = CGFloat(i)*CGFloat.pi/6
            let color:[NSColor] = [.systemPink,.systemYellow,.white,.systemTeal]
            let piece = SKSpriteNode(color:color[i%4],size:CGSize(width:radius*0.24,height:radius*0.48))
            piece.name = "Balloon confetti"
            piece.position = point
            piece.zPosition = 73
            piece.zRotation = a
            scene.addChild(piece)
            let dx = cos(a)*radius*2.8
            let dy = (sin(a)+1.1)*radius*2.4
            let burst = SKAction.moveBy(x:dx,y:dy,duration:0.17)
            burst.timingMode = .easeOut
            piece.run(.sequence([.group([.sequence([burst,.moveBy(x:dx*0.22,y:-radius*1.6,duration:0.25)]),
                .rotate(byAngle:4,duration:0.42),.fadeOut(withDuration:0.42)]),.removeFromParent()]))
        }
        removeToy()
        if remaining > 5 { wait = .random(in:3...5) }
        else { clear() }
    }

    func clear() {
        removeToy()
        remaining = 0
        departing = 0
        wait = Self.nextDelay()
    }

    private func removeToy() {
        active = false
        player = nil
        thread.removeFromSuperlayer()
        thread.removeAllAnimations()
        thread.path = nil
        fibers.removeAll()
        previous.removeAll()
        ball.removeAllAnimations()
        ball.removeFromSuperlayer()
        fallback?.removeFromParent()
        fallback = nil
        resting = false
        breakTime = 0
    }

    func tick(_ dt: CGFloat, in scene: SnowScene) {
        // The settings handler cancels active play on disable. Do not read
        // defaults every frame while waiting for a minutes-long timer.
        if !active && !inSession && wait > dt {
            wait -= dt
            return
        }
        guard Self.enabled else { clear(); return }
        if remaining > 0 {
            remaining = max(0,remaining-dt)
            if remaining == 0 {
                guard active else { clear(); return }
                departing = 0.68
                resting = true
                velocity = CGVector(dx:velocity.dx*0.3,dy:0)
            }
        }
        if !active {
            wait -= dt
            guard wait <= 0 else { return }
            wait = .random(in:1.5...4)
            guard !scene.pets.contains(where:{ ($0 as? CatTraversal)?.previewing == true }), let cat = scene.pets.compactMap({ $0 as? CatTraversal })
                .filter({ $0.canChaseBall }).randomElement() else { return }
            if remaining == 0 { remaining = .random(in:120...300) }
            drop(for:cat,in:scene)
        }
        age += dt
        guard let player, player.mode == .ball, scene.effects.contains(where:{ $0 === player })
            else { clear(); return }
        if departing > 0 {
            departing = max(0,departing-dt)
            if departing == 0 { clear(); return }
        } else if remaining == 0 {
            // Explicit, one-off test and preview drops remain short.
            if age >= 17 || hits >= limit { clear(); return }
        } else if resting {
            breakTime -= dt
            if breakTime <= 0 { resting = false; age = 0 }
        } else if age > 16 || hits >= limit {
            // Leave the same toy on the ground between short bursts of play.
            resting = true
            breakTime = .random(in:2.4...7.8)
            limit = hits + .random(in:2...5)
        }
        // Integrate at most 1/90 s at a time even with slow weather updates.
        let steps = max(1,Int(ceil(dt*90)))
        let h = dt / CGFloat(steps)
        var path = [NSValue(point:point)]
        let oldSpin = spin
        var curves: [CGPath] = thread.path.map { [$0] } ?? []
        for i in 1...steps {
            point.x += velocity.dx*h
            if point.x < radius || point.x > scene.size.width-radius {
                point.x = min(scene.size.width-radius,max(radius,point.x))
                velocity.dx *= -0.81
            }
            let col = scene.ground.column(forLocalX:point.x) ?? 0
            let floor = scene.ground.height(at:col)+radius
            velocity.dy -= toy.gravity*h
            if toy == .balloon {
                velocity.dy = max(-205,velocity.dy)
                velocity.dx += (34*sin(age*3.6)-velocity.dx)*h*2.5
            }
            point.y += velocity.dy*h
            if departing == 0 && point.y <= floor {
                point.y = floor
                velocity.dy = velocity.dy < -42 ? -velocity.dy * toy.bounce : 0
                velocity.dx *= exp(-h*1.9)
            }
            if toy == .balloon { spin = 0.18*sin(age*3.6) }
            else { spin -= velocity.dx*h/radius }
            if toy == .yarn { unwind(h,scene) }
            if i%3 == 0 || i == steps {
                path.append(NSValue(point:point))
                if toy == .yarn { curves.append(threadPath()) }
            }
        }
        if let host = scene.animalStage.motion?.layer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if ball.superlayer == nil {
                thread.strokeColor = NSColor.systemOrange.cgColor
                thread.fillColor = nil
                thread.lineWidth = 1.65
                thread.lineCap = .round
                thread.frame = host.bounds
                if toy == .yarn { host.addSublayer(thread) }
                ball.name = toy.rawValue
                ball.contents = Self.textures[toy]?.cgImage()
                ball.bounds = CGRect(x:0,y:0,width:2*radius,height:2*radius)
                host.addSublayer(ball)
            }
            if toy == .yarn {
                let trail = CAKeyframeAnimation(keyPath:"path")
                trail.values = curves
                trail.duration = dt
                thread.add(trail,forKey:"unwind")
                thread.path = curves.last
            }
            let arc = CAKeyframeAnimation(keyPath:"position")
            arc.values = path
            arc.duration = dt
            ball.add(arc,forKey:"arc")
            let roll = CABasicAnimation(keyPath:"transform.rotation.z")
            roll.fromValue = oldSpin
            roll.toValue = spin
            roll.duration = dt
            ball.add(roll,forKey:"spin")
            ball.position = point
            ball.setAffineTransform(CGAffineTransform(rotationAngle:spin))
            ball.opacity = Float(departing > 0 ? departing/0.68 : (inSession ? 1 : min(1,max(0,17-age))))
            thread.opacity = ball.opacity
            CATransaction.commit()
        } else {
            if fallback == nil {
                let sprite = SKSpriteNode(texture:Self.textures[toy],size:CGSize(width:2*radius,height:2*radius))
                sprite.zPosition = 72
                scene.addChild(sprite)
                fallback = sprite
            }
            fallback?.alpha = departing > 0 ? departing/0.68 : 1
            fallback?.position = point
            fallback?.zRotation = spin
        }
    }

    func drop(for cat: CatTraversal, in scene: SnowScene) {
        guard !active else { return }
        toy = nextToy()
        spin = 0
        age = 0
        hits = 0
        limit = .random(in:3...6)
        active = true
        player = cat
        let unit = cat.profile.catUnit
        resize()
        let side: CGFloat = cat.position.x < scene.size.width/2 ? 1 : -1
        let x = cat.position.x+side*unit*CGFloat.random(in:4...11)
        point = CGPoint(x:max(radius,min(scene.size.width-radius,x)),y:scene.size.height+radius)
        velocity = CGVector(dx:side*CGFloat.random(in:-28...54),dy:-30)
        cat.beginChase()
    }

    func bat(direction: CGFloat, in scene: SnowScene) {
        guard active, !resting else { return }
        if toy == .balloon {
            hits += 1
            pop(in:scene)
            return
        }
        let side: CGFloat = point.x < 70 ? 1 : (point.x > scene.size.width-70 ? -1 : direction)
        velocity = CGVector(dx:side*CGFloat.random(in:105...235),dy:.random(in:100...285))
        hits += 1
    }
}
