import SceneKit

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
            let runHip = V3(-0.505+0.177*gather,0.749+0.056*sin(f)+0.028*cos(2*f),0)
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
            rib = V3(0.22+bat*0.14,0.78+0.22*bat,0)
            hip.y = 0.52-0.09*bat
            neck = V3(0.22,0.38,0)
            yaw = 1.25
            roll = -0.13*bat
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
                hip.y = 0.53-0.15*m.progress
                hip.z = 0.066*sin(t*39)
                rib.y = 0.43
            } else {
                let compression = sin(.pi*pow(m.progress,0.65))*(0.19+0.11*m.speed)
                rib.y = 0.71-compression
                hip.y = 0.73-0.74*compression
                pitch = 0.16*compression
            }
            neck.y = 0.34
            alert = 1
            tailBias = 0.28
        case .leap:
            hip.y = 0.65 - m.tilt*0.28
            rib.y = 0.68 + m.tilt*0.28
            neck = V3(0.24,0.32,0)
            tailBias = -m.tilt*0.54
            yaw = 1.37
            pitch = -m.tilt * 0.4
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
            hip = V3(-0.23,0.6,0)
            rib = V3(0.045,1.255+0.04*sin(f*2),0)
            neck = V3(0.105,0.38,0)
            pitch = -0.46
            tailBias = -0.79
        default: break
        }
        let facing: Float = m.activity == .observe ? 1.48 : (seated || resting ? -0.62 : -0.33)
        yarn.isHidden = m.activity != .yarn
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
        tongue.isHidden = !licking
        if licking { tongue.simdPosition.z = 0.415 + 0.078*max(0,sin(m.age*9)) }
        move(jaw,V3(0,licking ? -0.026*(1+sin(m.age*9)) : 0,0))
        // Forward gaze is already built into the gallop. Let the eyes
        // lead a chase without turning the whole face away from the viewer.
        let look = (0.62-0.5*blend)*m.gaze.x
        let headYaw = max(-0.32,min(1.49,yaw + look))
        rotate(head,V3(pitch-m.gaze.y*0.39,headYaw,roll))
        move(scarf,rib+V3(0.055,0.173,0))
        rotate(scarf,V3(0,0,climbing ? 0.02 : -0.25))
        scarf.childNode(withName: "ribbon", recursively: false)?.simdEulerAngles.z = 0.14*sin(t*5) - m.speed*0.34
        move(pom,V3(-0.51,0.234 + 0.031*sin(t*4) + 0.043*m.speed*sin(f*2),0.102))
        if m.annoyed { alert = 1; lid = max(lid,0.22) }
        for node in lids {
            node.isHidden = lid < 0.1
            node.simdPosition.y = 0.126*(1-lid)
        }
        let glance: Float = seated && !resting ? 0.008*tanh(8*sin(t*2.34))*pow(max(0,sin(t*1.21)),4) : 0
        for i in ears.indices {
            eyes[i].isHidden = lid >= 0.91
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
                    let support:Float = fast ? 0.314 : 0.606
                    let swing = max(0,(phase-support)/(1-support))
                    let travel = phase < support ? support*0.5-phase : support*(swing*swing*(3-2*swing)-0.5)
                    if !fast {
                        // Ease toe lift and touchdown while the planted stride stays speed-matched.
                        let lift = sin(.pi*swing)
                        let weight = front ? lift : lift*(0.4+0.6*lift)
                        return V3(1.04*travel,0.132*weight,travel)
                    }
                    let stride:Float = m.pace == nil ? 1.98+0.7*m.speed : 2.68
                    let reach = sin(2 * .pi*swing)
                    let extended = front == (reach < 0)
                    let x = stride*travel-(extended ? 0.46 : 0.16)*reach
                    let y = 0.262*sin(.pi*swing)+(extended ? 0.13 : -0.047)*abs(reach)
                    // Fold the hind paws above the passing forepaws during collection.
                    let tuck: Float = front ? 0 : 0.095*sin(.pi*swing)*swing
                    return V3(x-1.6*tuck,y+tuck,travel)
                }
                let walk = path(false)
                let step = (walk+(path(true)-walk)*blend)*drive
                foot.x = (front ? 0.452 : -0.408)+step.x
                foot.y += step.y
                start.x += step.z*0.24
                if !front {
                    // Roll the pelvis over the supporting leg without moving its paw target.
                    let walkPhase = f + 2 * .pi * (side < 0 ? 0.74 : 0.24)
                    let runPhase = f + 2 * .pi * rearLead
                    let walkRoll = V3(0.042*cos(walkPhase), -0.022*sin(walkPhase), 0.012*sin(f+0.24))
                    let runRoll = V3(0.048*cos(runPhase), -0.034*sin(runPhase), 0)
                    start += (walkRoll + (runRoll-walkRoll)*blend)*drive
                }
            }
            if m.activity == .wrestle && front {
                let bat = sin(.pi*m.progress)
                let lead = side == (Int(m.age/0.74)%2 == 0 ? 1 : -1)
                foot.x += (lead ? 0.56 : 0.24)*bat
                foot.y += (lead ? 0.96 : 0.43)*bat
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
                let extensionAmount = sin(.pi*m.progress)
                foot.x += front ? 0.24+0.37*extensionAmount : -0.56+0.82*m.progress
                let reach = max(0,(m.progress-0.64)/0.36)
                let tuck = start.y - (front ? 0.28 : 0.22) + m.tilt*(front ? 0.18 : -0.16)
                foot.y = tuck+(0.082-tuck)*(front ? reach : reach*reach)
                if front { foot.x -= 0.14*reach }
                if m.backward { foot.x = start.x+(front ? 0.15 : -0.36)*extensionAmount }
            }
            if m.activity == .yarn {
                foot.x = front ? 0.47 : 0.19
                foot.y = front ? 1.23+side*0.142 : 0.51+side*0.09
            }
            if climbing {
                let step = f + (side < 0 ? Float.pi : 0) + (front ? 0 : 1.5)
                let phase = (step/(2 * .pi))-floor(step/(2 * .pi))
                let swing = max(0,phase*2-1)
                // During stance, cancel the 1.32 body units of travel per cycle.
                let grip: Float = phase < 0.5 ? 1.32*(0.25-phase) : 0.66*swing*swing*(3-2*swing)-0.33
                foot.x = 0.46-0.16*sin(.pi*swing)
                foot.y = (front ? 1.535 : 0.5) + grip
            }
            if front && side > 0 && (m.activity == .swipe || m.activity == .groom) {
                let reach = m.activity == .groom ? 1 : sin(m.progress * .pi)
                foot.x += (m.activity == .groom ? 0.24 : 0.55)*reach
                foot.y += (m.activity == .groom ? 0.81 : 1.13)*reach
            }
            // Toe pads fan out under load and draw back together on recovery.
            let spread: Float = m.activity == .land ? sin(.pi*m.progress)*0.021 : (climbing ? 0.011 : 0)
            leg.toes[0].simdPosition.z = -0.051-spread
            leg.toes[2].simdPosition.z = 0.051+spread
            // Reach from the scapula before overextending a planted leg.
            if (moving && foot.y < 0.085) || climbing {
                let span = foot-start
                let excess = max(0,simd_length(span)-0.812)
                if excess > 0 { start += simd_normalize(span)*excess }
            }
            let muscle = (moving ? max(0,0.15-foot.y)*0.78 : 0) + 0.13*impact
            leg.muscle.simdScale = V3(1+muscle,1,1+muscle)
            solve(leg, from: start, to: foot, blend: moving || climbing ? min(1,k*2.4) : k)
        }
    }

    // Solve the forelimb to the paw and each hindlimb to a backward-set hock.
    private func solve(_ leg: Leg, from a: V3, to b: V3, blend k: Float) {
        let delta = b-a
        let segment: Float = leg.front ? 0.412 : 0.343
        let heel: Float = 0.183
        let reach = simd_length(delta)
        let axis = atan2(delta.x,-delta.y)
        // Let the metatarsus follow the stride. Fold it closer to the body at rest.
        let flex = min(1,max(0,(0.72-reach)/0.42))
        let heelAngle = axis + 0.26 + 0.34*flex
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
        leg.lower.simdPosition = V3(0,-segment,0)
        turn(leg.lower,l)
        if let hock = leg.hock {
            hock.simdPosition = V3(0,-segment,0)
            turn(hock,heelAngle-u-l)
            leg.paw.simdPosition = V3(0,-heel,0)
            turn(leg.paw,-heelAngle)
        } else {
            leg.paw.simdPosition = V3(0,-segment,0)
            turn(leg.paw,-u-l)
        }
    }
}
