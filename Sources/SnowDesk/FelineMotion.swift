import SceneKit

/// Motion is sampled against the same wall clock as the view's glide.
/// A simulation tick can arrive between any two draws. Continue from the
/// actual phase at that instant, even if no draw happened at the boundary.
struct PoseSegment {
    private var start = FelineMotion()
    private var end = FelineMotion()
    private var duration = 1.0
    private(set) var endTime = 0.0

    func sample(at now: Double) -> FelineMotion {
        end.sampled(from:start,fraction:Float(1+(now-endTime)/duration))
    }

    mutating func advance(to target: FelineMotion, from initial: FelineMotion? = nil,
                          at now: Double, duration: Double) {
        start = initial ?? sample(at:now)
        end = target
        self.duration = max(0.001,duration)
        endTime = now+self.duration
    }
}

/// Positions in a right-facing local frame. All time and gait parameters use seconds and distance.
struct FelineMotion {
    enum Activity: String, CaseIterable {
        case wrestle, lick, nuzzle, peek, sit, watch, walk, run, crouch, leap, catchEdge, climb, land, swipe, nap, groom, carry, stretch, roll, shake, observe, yarn, dig, sniff
    }
    var activity: Activity = .peek
    var age: Float = 0
    var stride: Float = 0
    var gaze = SIMD2<Float>.zero
    var blink: Float = 0
    var tilt: Float = 0
    var annoyed = false
    var backward = false
    var progress: Float = 0
    var speed: Float = 0
    var time: Float = 0
    var pace:Float?

    var needsInBetweenPoses: Bool {
        switch activity {
        case .walk,.run,.carry,.climb,.catchEdge,.leap,.land,.crouch,.swipe,.roll,.dig,.shake: return true
        default: return false
        }
    }

    // Sample the gait itself, before solving IK. Interpolating the bone
    // angles after IK would lift a supporting paw off the surface.
    func sampled(from start: Self, fraction: Float) -> Self {
        let u = max(0,min(1,fraction))
        var pose = self
        pose.stride = start.stride+(stride-start.stride)*u
        pose.time = start.time+(time-start.time)*u
        pose.gaze = start.gaze+(gaze-start.gaze)*u
        pose.blink = start.blink+(blink-start.blink)*u
        if let a = start.pace, let b = pace { pose.pace = a+(b-a)*u }
        if activity == start.activity {
            pose.age = start.age+(age-start.age)*u
            pose.progress = start.progress+(progress-start.progress)*u
            pose.tilt = start.tilt+(tilt-start.tilt)*u
        } else {
            pose.progress *= u
        }
        return pose
    }

    // A swinging paw first rolls off its toes and then reaches forward.
    // Match ground velocity at both ends, so contact never brakes abruptly.
    static func walkingPaw(phase: Float, front: Bool) -> V3 {
        let support: Float = 0.606
        let u = max(0,(phase-support)/(1-support))
        let travel = support*0.5-phase + u - sin(2 * .pi*u)/(2 * .pi)
        let arc = sin(.pi*u)
        let lift = arc*arc*(front ? 1.0 : 0.90-0.13*sin(2 * .pi*u))
        return V3(1.04*travel,0.132*lift,travel)
    }

    static func ease(_ value: Float) -> Float {
        let x = max(0,min(1,value))
        return x*x*(3-2*x)
    }

    // The front legs take first contact. A deeper drop transfers more
    // energy to the hips as the rear paws touch down.
    static func compression(_ progress: Float, impact: Float) -> (front: Float,rear: Float) {
        let rear = max(0,min(1,(progress-0.15)/0.85))
        let elbows = sin(.pi*pow(progress,0.68))*(0.19+0.06*impact)
        let hips = sin(.pi*pow(rear,0.85))*(0.115+0.19*impact)
        return (max(0,elbows),max(0,hips))
    }

    // A braking step has a shorter reach. Advance its phase by the same
    // ratio to keep the supporting paw stationary on the desktop.
    static func reach(at pace: Float) -> Float {
        min(1,max(0.4,pace/2.12))
    }

    static func strideLength(pace: Float) -> Float {
        (1.04+1.64*runWeight(pace))*reach(at:pace)
    }

    static func runWeight(_ pace:Float) -> Float {
        let x = min(1,max(0,(pace-2.12)/5.1))
        return x*x*(3-2*x)
    }
}

extension FelineModel {
    func pose(_ m: FelineMotion, smoothing k: Float = 1) {
        let t = m.time, f = m.stride
        let resting = m.activity == .nap
        let running = m.activity == .run || (m.activity == .carry && m.speed > 0.6)
        // At sprint speed a whole stride lasts about 250 ms. Keep the
        // spine in phase with the planted paws, with more damping at the tip.
        let blend = m.pace.map(FelineMotion.runWeight) ?? (running ? 1 : 0)
        let drive = min(1,(m.pace ?? 2.12)/2.12)
        let follow = k+blend*k*(1-k)
        func move(_ node: SCNNode,_ p: V3) { node.simdPosition += (p-node.simdPosition)*follow }
        func rotate(_ node: SCNNode,_ a: V3) { node.simdEulerAngles += (a-node.simdEulerAngles)*follow }
        let moving = running || m.activity == .walk || m.activity == .carry
        let climbing = m.activity == .climb || m.activity == .catchEdge
        let seated = [.observe,.sit,.watch,.swipe,.groom,.peek,.nuzzle,.lick,.wrestle].contains(m.activity)
        let breath = sin(t * (kitten ? 3.6 : 2.65))*0.014
        var hip = V3(-0.43,0.72,0), rib = V3(0.46,0.74+breath,0)
        var neck = V3(0.19,0.42,0)
        var yaw: Float = 1.12, pitch: Float = 0, roll: Float = 0
        var tailBias: Float = 1.05
        var lid = m.blink, alert: Float = 0.5
        if seated {
            hip = V3(-0.28,0.34,0)
            rib = V3(0.18,0.8+breath,0)
            neck = V3(0.083,0.465,0)
            yaw = 0.67
            tailBias = 0.06
        }
        if moving {
            // Gather the loin as the hind feet pass under the chest, extend on push-off.
            let gather = (1-cos(f+0.5))*0.5
            hip.y = 0.76+0.019*cos(f*2)*drive
            hip.z = 0.018*sin(f+0.24)*drive
            rib.y = 0.753-0.026*cos(f*2)*drive
            let runHip = V3(-0.505+0.177*gather,0.746+0.071*sin(f-0.14)+0.018*cos(2*f),0.014*sin(f-0.38))
            let runRib = V3(0.48-0.11*gather,0.743-0.044*sin(f)+0.036*cos(2*f),0)
            hip += (runHip-hip)*blend
            rib += (runRib-rib)*blend
            neck = V3(0.292,0.296+0.016*cos(f*2)*drive,0)
            neck += (V3(0.333,1.062-rib.y+0.022*cos(f*2-0.36),0)-neck)*blend
            tailBias = 0.99+0.08*sin(f)*drive
            yaw = 1.44-0.21*blend
            pitch = (0.022+0.016*sin(f-0.2))*blend
        }
        switch m.activity {
        case .nap:
            hip.y = 0.325
            rib = V3(0.19,0.326+breath,0)
            neck = V3(0.24,0.17,0.105)
            lid = 1
            yaw = 0.34
            roll = -0.48
            tailBias = 0.02
        case .stretch:
            rib.y = 0.35
            hip.y = 0.84
            neck.y = 0.21
            pitch = 0.32
            lid = 0.57
            tailBias = 1.35
        case .roll:
            hip.y = 0.48
            rib.y = 0.49
            neck = V3(0.36,0.02,0.09)
            yaw = 0.6
            alert = 1
            tailBias = 0.06
        case .shake:
            roll = 0.23*sin(t*32)
            yaw += 0.29*sin(t*32)
            lid = 0.76
        case .watch, .peek:
            roll = 0.17 * sin(t*1.81)
            alert = 0.95
        case .swipe:
            rib.y += 0.12 * sin(.pi*m.progress)
            alert = 1
        case .wrestle:
            let bat = sin(.pi*m.progress)
            rib = V3(0.22+bat*0.12-0.058*m.tilt,0.78+0.14*bat-0.05*m.tilt,0)
            hip.y = 0.52-0.09*bat
            neck = V3(0.22,0.38,0)
            yaw = 1.12
            roll = 0.095*m.tilt-0.13*bat
            alert = 1
        case .nuzzle:
            rib = V3(0.13,0.64+breath,0)
            neck = V3(0.19,0.31,0.05)
            yaw = 0.64
            pitch = 0.16
            roll = 0.26+sin(m.age*3)*0.14
            lid = 0.9
        case .lick:
            let lick = sin(m.age*9.2)
            rib = V3(0.23,0.81+breath,0)
            neck = V3(0.36+0.04*lick,0.39+0.056*lick,0)
            yaw = 1.3
            pitch = 0.44 + 0.17*lick
            lid = 0.45
        case .groom:
            pitch = 0.47 + 0.18 * sin(m.age*9)
            neck.y -= 0.19
            lid = 0.68
        case .sniff,.dig:
            let digging = m.activity == .dig
            let beat = sin(m.age*(digging ? 16.53 : 8))
            hip.y = 0.68+beat*0.029
            rib.y = digging ? 0.51 : 0.48
            neck = V3(0.32,0.042+beat*0.037,0)
            pitch = digging ? 0.43 : 0.78
            yaw = 1.1+0.12*sin(t*3)
            tailBias = 0.94+0.12*sin(t*4)
            roll = digging ? beat*0.12 : 0.05
        case .land, .crouch:
            if m.activity == .crouch {
                let load = FelineMotion.ease(m.progress/0.72)
                let push = FelineMotion.ease((m.progress-0.72)/0.28)
                hip.x -= 0.065*load-0.10*push
                hip.y = 0.53-0.15*load+0.26*push
                hip.z = 0.046*sin(t*32)*(1-push)
                rib.y = 0.49-0.07*load+0.34*push
                rib.x += 0.055*push
            } else {
                let weight = FelineMotion.compression(m.progress,impact:m.speed)
                hip.y = 0.735+0.066*(1-FelineMotion.ease(m.progress/0.28))-weight.rear
                rib.y = 0.705-0.064*(1-FelineMotion.ease(m.progress/0.26))-weight.front
                rib.x += 0.055*weight.front/0.25
                pitch = 0.24*weight.front-0.13*weight.rear
            }
            neck.y = 0.34
            alert = 1
            tailBias = 0.28
        case .leap:
            let reach = FelineMotion.ease((m.progress-0.58)/0.42)
            let pitchBias = 0.16*m.tilt*(1-reach)
            hip.y = 0.686-pitchBias+0.115*reach
            rib.y = 0.703+pitchBias-0.062*reach
            neck = V3(0.24,0.32,0)
            tailBias = -m.tilt*0.54
            yaw = 1.37
            pitch = -pitchBias*1.4
            if m.backward {
                yaw = 0.5+0.3*m.progress
                hip.y += 0.12*sin(.pi*m.progress)
                tailBias = 0.75
            }
        case .observe:
            yaw = 1.47
            pitch = -0.17
        case .yarn:
            hip = V3(-0.17,0.61,0)
            rib = V3(0,1.24,0)
            neck = V3(-0.04,0.44,0)
            yaw = 0.5
            tailBias = -1.3
        case .catchEdge, .climb:
            // Hind feet push into the trunk while the opposite shoulder reaches.
            let pull = sin(2*f-0.45)
            hip = V3(-0.19+0.043*pull,0.605-0.04*cos(2*f),0.025*sin(f))
            rib = V3(0.032-0.035*pull,1.245+0.046*sin(f*2),-0.024*sin(f))
            neck = V3(0.105,0.38,0)
            pitch = -0.46
            tailBias = -0.79
        default: break
        }
        let facing: Float = m.activity == .observe ? 1.48 : (seated || resting ? -0.62 : -0.33)
        if yarn.isHidden != (m.activity != .yarn) { yarn.isHidden = m.activity != .yarn }
        if !yarn.isHidden { yarn.simdEulerAngles.z = sin(t*3)*0.12 }
        let turn: Float = m.activity == .roll ? 2.69 + 0.28*sin(t*5) : 0
        body.simdOrientation = simd_slerp(body.simdOrientation, simd_quatf(angle:facing,axis:V3(0,1,0)) *
            simd_quatf(angle:turn,axis:V3(1,0,0)), k)
        move(body,V3(0,0.48*(1-cos(turn)),0))
        // The shoulder blades slide independently over the ribs during a stride.
        let load = moving ? cos(f) : 0
        let impact = m.activity == .land ? sin(.pi*m.progress) : 0
        for (index, shoulder) in shoulders.enumerated() {
            let beat = index == 0 ? load : -load
            move(shoulder,V3(0.40+0.053*beat,0.06+0.049*beat, index == 0 ? -0.218 : 0.218))
            shoulder.simdScale.y = 1 + 0.08*beat - 0.16*impact
            shoulder.simdScale.z = 1 + 0.12*impact
        }
        move(hips,hip+V3(0.43,0,0))
        move(chest,rib-V3(0.46,0,0))
        move(belly,(hip+rib)/2-V3(0,0.027,0))
        rotate(belly,V3(0,0,atan2(rib.y-hip.y,rib.x-hip.x)))
        belly.simdScale.x = 0.54 + 0.52 * simd_distance(rib,hip)
        let pelvisDelta = hip+V3(0.43,0,0)
        let chestDelta = rib-V3(0.46,0,0)
        let arch = V3(0,breath+0.035+blend*(0.007-0.071*cos(f+0.5)),0)
        move(lumbar,(2*pelvisDelta+chestDelta)/3+arch)
        move(thorax,(pelvisDelta+2*chestDelta)/3+arch)
        move(neckJoint,rib+neck*0.42)
        move(head,neck*0.58)
        let size:Float = (kitten ? 1.095 : 0.925)*(1+0.045*blend)
        head.simdScale += (V3(repeating:size)-head.simdScale)*k
        let licking = m.activity == .lick || m.activity == .groom
        if tongue.isHidden == licking { tongue.isHidden = !licking }
        if licking { tongue.simdPosition.z = 0.415 + 0.078*max(0,sin(m.age*9)) }
        move(jaw,V3(0,licking ? -0.026*(1+sin(m.age*9)) : 0,0))
        // Forward gaze is already built into the gallop. Let the eyes
        // lead a chase without turning the whole face away from the viewer.
        let look = (m.activity == .wrestle ? 0.17 : 0.62-0.5*blend)*m.gaze.x
        let headYaw = max(-0.32,min(1.49,yaw + look))
        rotate(head,V3(pitch-m.gaze.y*0.39,headYaw,roll))
        move(scarf,rib+V3(0.055,0.173,0))
        rotate(scarf,V3(0,0,climbing ? 0.02 : -0.25))
        scarf.childNode(withName: "ribbon", recursively: false)?.simdEulerAngles.z = 0.14*sin(t*5) - m.speed*0.34
        move(pom,V3(-0.51,0.234 + 0.031*sin(t*4) + 0.043*m.speed*sin(f*2),0.102))
        if m.annoyed { alert = 1; lid = max(lid,0.22) }
        for node in lids {
            if node.isHidden != (lid < 0.1) { node.isHidden = lid < 0.1 }
            if !node.isHidden { node.simdPosition.y = 0.126*(1-lid) }
        }
        let glance: Float = seated && !resting ? 0.008*tanh(8*sin(t*2.34))*pow(max(0,sin(t*1.21)),4) : 0
        for i in ears.indices {
            if eyes[i].isHidden != (lid >= 0.91) { eyes[i].isHidden = lid >= 0.91 }
            let side: Float = i == 0 ? -1 : 1
            let twitch = pow(max(0,sin(t*1.46+side)),50) * 0.22
            let toward = max(0,m.gaze.x*side)
            rotate(ears[i],V3(m.annoyed ? -0.76 : (resting ? -0.54 : -0.19*toward),side*(0.16+0.32*toward),-side*(0.39+twitch+(resting ? 0.42 : 0))))
            let fan: Float = resting ? -0.22 : (running ? -0.09 : 0.18*alert+0.042*sin(t*4+side))
            rotate(whiskers[i],V3(0,-side*fan,side*fan*0.35))
            whiskers[i].simdScale.y = 0.84+fan
            eyes[i].simdScale.y = max(0.046,1-lid)
            pupils[i].simdScale.x = 0.74 + 0.48*alert
            pupils[i].simdPosition = V3(m.gaze.x*0.029+glance,m.gaze.y*0.023,0.078)
        }
        if let base = tail.first {
            let shape = V3(repeating:1)+V3(-0.05,0.21,0.21)*blend
            base.simdScale += (shape-base.simdScale)*k
        }
        for (i,n) in tail.enumerated() {
            let v = Float(i)
            let wave = sin(t*(m.annoyed ? 9 : (resting ? 1.4 : 2.8))-v*0.29)
            if i == 0 { move(n,hip+V3(-0.21,seated || resting ? -0.16 : 0.078,0)) }
            if m.activity == .yarn {
                rotate(n,V3(0,0,i == 0 ? 1.2 : -0.205))
                continue
            }
            if seated || resting {
                let curl: Float = i == 0 ? 0.92 : (i < 8 ? 0.26 : 0.063+0.028*wave)
                let tip = max(0,(v-11)/5)
                let lash = resting ? 0 : tip*0.19*sin(12*t-v*0.4)*pow(max(0,sin(t*1.44)),6)
                let parked = V3(0,curl+lash,i < 3 ? 0.033 : 0)
                let delay = 0.65-0.24*v/Float(tail.count-1)
                n.simdEulerAngles += (parked-n.simdEulerAngles)*(1-pow(1-k,delay))
                continue
            }
            let bend: Float = -0.048+0.032*wave
            let tip = max(0,(v-11)/5)
            let flick: Float = m.activity == .crouch ? 0.17*sin(t*15-v*0.31) : 0.069*sin(t*5-v*0.29)
            let curl: Float = (m.annoyed ? 0.11 : 0.044)*wave+tip*flick
            let walk = V3(0,curl,i == 0 ? -tailBias : bend)
            if blend > 0 {
                // A slow balance sweep rides over a smaller stride response.
                func tangent(_ u:Float) -> V3 {
                    let hook = max(0,(u-0.58)/0.42)
                    let arc = 0.56-0.69*sin(u*2.35)+0.82*hook*hook
                    let lag = 0.063*sin(f-0.82-u*2.45)+0.21*u*sin(t*3.2-u*2.1)
                    return V3(0,(0.09+0.28*u)*sin(t*3.6-u*1.9),-arc-lag)
                }
                let u = v/Float(tail.count-1)
                let prior = i == 0 ? V3.zero : tangent((v-1)/Float(tail.count-1))
                let target = walk+(tangent(u)-prior-walk)*blend
                n.simdEulerAngles += (target-n.simdEulerAngles)*(follow+(k-follow)*u)
            } else {
                // Let the tip finish the last swing as the base lifts to a walk.
                let response = moving ? 1-pow(1-k,0.91-0.34*v/Float(tail.count-1)) : k
                n.simdEulerAngles += (walk-n.simdEulerAngles)*response
            }
        }

        for leg in legs {
            let front = leg.front, side = leg.side
            var start = front ? rib : hip
            start.z = side * (front ? 0.169 : 0.183)
            var foot = V3(start.x+0.024,0.082,start.z)
            var fold: Float = 0, toePitch: Float = 0
            if seated && !front { foot.x += 0.192 }
            if resting { foot.x += front ? 0.23 : 0.13 }
            if moving {
                // Four separate contacts at a walk, paired contacts and suspension at a gallop.
                let rearLead: Float = (side < 0 ? 0.078 : 0) + 0.445
                func path(_ fast:Bool) -> V3 {
                    let walkOffset: Float = (side < 0 ? 0.5 : 0) + (front ? 0 : 0.24)
                    let offset: Float = fast ? (front ? (side < 0 ? 0.078 : 0) : rearLead) : walkOffset
                    let cycle = f/(2 * .pi)+offset
                    let phase = cycle-floor(cycle)
                    if !fast { return FelineMotion.walkingPaw(phase:phase,front:front) }
                    let support:Float = 0.314
                    let swing = max(0,(phase-support)/(1-support))
                    let travel = phase < support ? support*0.5-phase : support*(swing*swing*(3-2*swing)-0.5)
                    let stride:Float = m.pace == nil ? 1.98+0.7*m.speed : 2.68
                    let reach = sin(2 * .pi*swing)
                    if !front {
                        // Match ground velocity at both ends. Extend behind the hip
                        // before folding the ankle and swinging the paw through.
                        let arc = sin(.pi*swing)
                        let lift = arc*arc
                        let sweep = swing-reach/(2 * .pi)
                        let advance = stride*(support*0.5-phase+sweep)
                        fold = blend*lift
                        toePitch = -0.31*fold*sin(.pi*swing+0.42)
                        return V3(advance-0.185*lift, lift*(0.324+0.087*reach),travel)
                    }
                    let extended = reach < 0
                    let x = stride*travel-(extended ? 0.46 : 0.16)*reach
                    let y = 0.262*sin(.pi*swing)+(extended ? 0.13 : -0.047)*abs(reach)
                    return V3(x,y,travel)
                }
                let step: V3
                if blend == 1 { step = path(true) }
                else {
                    let walk = path(false)
                    let reach = FelineMotion.reach(at:m.pace ?? 2.12)
                    step = blend == 0 ? walk*reach : walk+(path(true)-walk)*blend
                }
                foot.x = (front ? 0.452 : -0.408)+step.x
                foot.y += step.y
                start.x += step.z*0.24
                if !front {
                    // Roll the pelvis over the supporting leg without moving its paw target.
                    let walkPhase = f + 2 * .pi * (side < 0 ? 0.74 : 0.24)
                    let runPhase = f + 2 * .pi * rearLead
                    let walkRoll = V3(0.042*cos(walkPhase), -0.022*sin(walkPhase), 0.012*sin(f+0.24))
                    let runRoll = V3(0.069*cos(runPhase-0.32), -0.053*sin(runPhase+0.18), 0)
                    start += (walkRoll + (runRoll-walkRoll)*blend)*drive
                }
            }
            if m.activity == .wrestle && front {
                let bat = sin(.pi*m.progress)
                let lead = side == (Int(m.age/0.74)%2 == 0 ? 1 : -1)
                foot.x += (lead ? 0.69 : 0.22)*bat + 0.18*m.tilt
                foot.y += (lead ? 0.93 : 0.42)*bat + (lead ? 0.31 : 0.67)*m.tilt
            }
            if m.activity == .dig && front {
                let sweep = m.age*16.53+(side < 0 ? Float.pi : 0)
                foot.x += 0.13+0.23*cos(sweep)
                foot.y += 0.18*max(0,-sin(sweep))
            }
            if m.activity == .stretch && front { foot.x += 0.47 }
            if m.activity == .roll {
                foot.y = start.y-0.44+sin(t*10+side)*0.1
                foot.x += front ? -0.16 : 0.25
            }
            if m.activity == .leap {
                let reach = FelineMotion.ease((m.progress-0.56)/0.44)
                let tuck = FelineMotion.ease(m.progress/0.45)
                let extensionAmount = sin(.pi*m.progress)
                if front {
                    foot.x += 0.29*extensionAmount+0.095*reach
                    foot.y += (1-reach)*(0.20+0.23*tuck)
                    toePitch = -0.24*extensionAmount
                } else {
                    foot.x += -0.38*(1-tuck)+0.165*tuck-0.085*reach
                    foot.y += 0.36*tuck*(1-reach)+0.14*reach
                    fold = tuck*(1-reach)
                    toePitch = -0.42*extensionAmount
                }
                if m.backward { foot.x = start.x+(front ? 0.15 : -0.36)*extensionAmount }
            }
            if m.activity == .land {
                // Hold contact in body coordinates while the shoulders and
                // pelvis continue forward, then lower the hind paws.
                let rearTouch = FelineMotion.ease(m.progress/0.21)
                foot.x = front ? 0.579 : -0.326
                if !front { foot.y += 0.14*(1-rearTouch) }
            }
            if m.activity == .yarn {
                foot.x = front ? 0.47 : 0.19
                foot.y = front ? 1.23+side*0.142 : 0.51+side*0.09
            }
            if climbing {
                let step = f + (side < 0 ? Float.pi : 0) + (front ? 0 : 1.5)
                let phase = (step/(2 * .pi))-floor(step/(2 * .pi))
                let swing = max(0,(phase-0.55)/0.45)
                let release = sin(.pi*swing)
                let lift = release*release
                // During stance, cancel the 1.32 body units of travel per cycle.
                let grip: Float = 1.32*(0.275-phase+swing-sin(2 * .pi*swing)/(2 * .pi))
                foot.x = 0.46-0.195*lift
                fold = 0.48*lift
                toePitch = 0.44-0.25*lift
                foot.y = (front ? 1.535 : 0.5) + grip
            }
            if front && side > 0 && (m.activity == .swipe || m.activity == .groom) {
                let reach = m.activity == .groom ? 1 : sin(m.progress * .pi)
                foot.x += (m.activity == .groom ? 0.24 : 0.55)*reach
                foot.y += (m.activity == .groom ? 0.81 : 1.13)*reach
            }
            // Toe pads fan out under load and draw back together on recovery.
            let spread: Float = m.activity == .land ? sin(.pi*m.progress)*0.021 : (climbing ? 0.011 : 0)
            if leg.toes[2].simdPosition.z != 0.051+spread {
                leg.toes[0].simdPosition.z = -0.051-spread
                leg.toes[2].simdPosition.z = 0.051+spread
            }
            // Reach from the scapula before overextending a planted leg.
            if ((moving || m.activity == .land) && foot.y < 0.085) || climbing {
                let span = foot-start
                let excess = max(0,simd_length(span)-0.812)
                if excess > 0 { start += simd_normalize(span)*excess }
            }
            let muscle = (moving ? max(0,0.15-foot.y)*0.78 : 0) + 0.13*impact
            leg.muscle.simdScale = V3(1+muscle,1,1+muscle)
            solve(leg, from: start, to: foot, fold: fold, toePitch: toePitch, blend: moving || climbing || m.activity == .land ? min(1,k*2.4) : k)
        }
    }

    // Solve the forelimb to the paw and each hindlimb to a backward-set hock.
    private func solve(_ leg: Leg, from a: V3, to b: V3, fold: Float, toePitch: Float, blend k: Float) {
        let delta = b-a
        let segment: Float = leg.front ? 0.412 : 0.343
        let heel: Float = 0.183
        let reach = simd_length(delta)
        let axis = atan2(delta.x,-delta.y)
        // Let the metatarsus follow the stride. Fold it closer to the body at rest.
        let flex = min(1,max(0,(0.72-reach)/0.42))
        let heelAngle = axis + 0.26 + 0.34*flex + 0.43*fold
        let target = leg.front ? delta : delta - V3(sin(heelAngle),-cos(heelAngle),0)*heel
        let d = min(2*segment-0.003,max(0.065,simd_length(target)))
        let bend: Float = leg.front ? 1 : -1
        let angle = atan2(target.x,-target.y)
        let offset = acos(d/(2*segment))
        let u = angle - bend*offset
        let l = bend*offset*2
        leg.upper.simdPosition += (a-leg.upper.simdPosition)*k
        func turn(_ n: SCNNode, _ angle: Float) {
            let diff = angle-n.simdEulerAngles.z
            n.simdEulerAngles.z += atan2(sin(diff),cos(diff))*k
        }
        turn(leg.upper,u)
        if leg.lower.simdPosition.y != -segment {
            leg.lower.simdPosition = V3(0,-segment,0)
            leg.hock?.simdPosition = V3(0,-segment,0)
            leg.paw.simdPosition = V3(0,leg.front ? -segment : -heel,0)
        }
        turn(leg.lower,l)
        if let hock = leg.hock {
            turn(hock,heelAngle-u-l)
            turn(leg.paw,toePitch-heelAngle)
        } else {
            turn(leg.paw,toePitch-u-l)
        }
    }
}
