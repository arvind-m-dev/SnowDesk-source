p='../../Sources/SnowDesk/FelineModel.swift'
s=open('contour-model.swift').read().replace('lower: SCNNode, paw: SCNNode','lower: SCNNode, hock: SCNNode?, paw: SCNNode')
a=s.index('        let rings:');z=s.index('        let torso',a)
s=s[:a]+'''        // Side sections from the Saffron study, in the classic cat's local scale.
        // The nearly level loin narrows at the tail rather than ending in a sphere.
        let back: [(Float,Float,Float,Float)] = [
            // x, dorsal edge, ventral edge, half width
            (-0.766,0.065,0.063,0.002),(-0.751,0.146,-0.026,0.086),
            (-0.719,0.207,-0.103,0.157),(-0.664,0.268,-0.181,0.219),
            (-0.604,0.305,-0.236,0.262),(-0.535,0.321,-0.267,0.285),
            (-0.46,0.325,-0.282,0.296),(-0.38,0.324,-0.277,0.301),
            (-0.29,0.318,-0.266,0.299),(-0.19,0.315,-0.276,0.301),
            (-0.1,0.318,-0.301,0.31),(0,0.322,-0.322,0.315)
        ]
        var rings = back.map { x,top,bottom,width in
            (V3(x,(top+bottom)*0.5,0),(top-bottom)*0.5,width)
        }
        for i in 1...12 {
            let a = Float(i) * .pi / 24
            let section = max(0.001,cos(a))
            rings.append((V3(radii.x*sin(a),0,0),radii.y*section,radii.z*section))
        }
''' +s[z:]
s=s.replace('V3(0.35,0.28,0.28)','V3(0.322,0.283,0.279)').replace('V3(-0.41,0.02,0)','V3(-0.41,0.025,0)')
s=s.replace('let lower = upper.part(), paw = lower.part()','''let lower = upper.part()
                let hock = front ? nil : lower.part()
                let paw = (hock ?? lower).part()''')
a=s.index('                let thigh =');z=s.index('                paw.oval',a)
s=s[:a]+'''                let thigh = front ? V3(0.103,0.24,0.105) : V3(0.18,0.303,0.158)
                let thighCenter = front ? V3(0,-0.15,0) : V3(-0.044,-0.107,0)
                if let hock {
                    // A full upper haunch, tapering into the forward knee.
                    let sections: [(V3,Float,Float)] = [
                        (V3(-0.024,0.189,0),0.004,0.004),
                        (V3(-0.042,0.14,0),0.115,0.093),
                        (V3(-0.056,0.054,0),0.169,0.139),
                        (V3(-0.06,-0.057,0),0.187,0.164),
                        (V3(-0.04,-0.16,0),0.173,0.156),
                        (V3(-0.018,-0.253,0),0.143,0.135),
                        (V3(0,-0.326,0),0.098,0.099),
                        (V3(0,-0.391,0),0.045,0.051),
                        (V3(0,-0.4,0),0.002,0.002)
                    ]
                    muscle.part(FelineMesh.sweep(sections,black,sides:20))
                    lower.oval(V3(0,-0.135,0),V3(0.094,0.211,0.09),black)
                    hock.oval(V3(0,-0.073,0),V3(0.066,0.155,0.071),black)
                } else {
                    muscle.oval(thighCenter,thigh,black)
                    lower.oval(V3(0,-0.16,0),V3(0.082,0.25,0.084),black)
                }
                muscle.part(FelineMesh.fur(thigh,count:400,length:0.034,color:coat,flow:V3(0,-1,0)),at:thighCenter)
''' +s[z:]
s=s.replace('for y: Float in [-0.1,-0.23] {','for y: Float in (front ? [-0.1,-0.23] : [-0.1,-0.206]) {').replace('V3(0.085,0.036,0.087),stripe','front ? V3(0.085,0.036,0.087) : V3(0.096,0.032,0.093),stripe').replace('muscle.oval(V3(0,-0.16,0),V3(thigh.x+0.006,0.05,thigh.z+0.007),stripe)','muscle.oval(V3(thighCenter.x,-0.16,0),V3(thigh.x+0.006,0.05,thigh.z+0.007),stripe)').replace('lower: lower, paw: paw','lower: lower, hock: hock, paw: paw').replace('joints:[hips,chest,belly,jaw]+limbs+shoulders','joints:[hips,chest,belly,jaw]+limbs+legs.compactMap { $0.hock }+shoulders')
open(p,'w').write(s)
p='../../Sources/SnowDesk/FelineMotion.swift'
s=open('contour-motion.swift').read().replace('seated || resting ? -0.16 : 0.048','seated || resting ? -0.16 : 0.078')
s=s.replace('    // Planar two-link inverse kinematics, elbows behind and stifles ahead of the ankle.','    // Solve the forelimb to the paw and each hindlimb to a backward-set hock.')
a=s.index('        let segment: Float = 0.412');z=s.index('        let bend:',a)
s=s[:a]+'''        let segment: Float = leg.front ? 0.412 : 0.343
        let heel: Float = 0.183
        let reach = simd_length(delta)
        let axis = atan2(delta.x,-delta.y)
        // Let the metatarsus follow the stride. Fold it closer to the body at rest.
        let flex = min(1,max(0,(0.72-reach)/0.42))
        let heelAngle = axis + 0.26 + 0.34*flex
        let target = leg.front ? delta : delta - V3(sin(heelAngle),-cos(heelAngle),0)*heel
        let d = min(2*segment-0.003,max(0.065,simd_length(target)))
''' +s[z:]
s=s.replace('let angle = atan2(delta.x,-delta.y)','let angle = atan2(target.x,-target.y)').replace('        leg.paw.simdPosition = V3(0,-segment,0)\n        turn(leg.paw,-u-l)','''        if let hock = leg.hock {
            hock.simdPosition = V3(0,-segment,0)
            turn(hock,heelAngle-u-l)
            leg.paw.simdPosition = V3(0,-heel,0)
            turn(leg.paw,-heelAngle)
        } else {
            leg.paw.simdPosition = V3(0,-segment,0)
            turn(leg.paw,-u-l)
        }''')
open(p,'w').write(s)
