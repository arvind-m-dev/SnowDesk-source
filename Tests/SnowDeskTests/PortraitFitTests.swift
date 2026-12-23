import XCTest
import SceneKit
@testable import SnowDesk

final class PortraitFitTests: XCTestCase {
    func testEightProjectedSilhouettes() throws {
        // Rasterize a stationary elliptical mannequin, rotating only the camera.
        let width = 0.41, depth = 0.21
        let samples = try PortraitFit.angles(8).map { angle in
            let span = hypot(width*cos(Double(angle)),depth*sin(Double(angle)))
            return try XCTUnwrap(PortraitFit.measure(width:400,height:960) { x,y in
                guard (30...930).contains(y) else { return false }
                return abs(x-200) < (y < 160 ? 42 : Int(span*250))
            })
        }
        let fit = try PortraitFit.solve(samples)
        XCTAssertEqual(fit.width.x,Float(width)/0.379,accuracy:0.025)
        XCTAssertEqual(fit.depth.x,Float(depth)/0.249,accuracy:0.025)
        XCTAssertEqual(try PortraitFit.solve([samples[0]]).depth.x,1,accuracy:0.001)
        XCTAssertThrowsError(try PortraitFit.solve(Array(samples.prefix(5))))
        XCTAssertNil(PortraitFit.measure(width:80,height:80) { _,_ in true })
    }

    @MainActor func testEightRenderedViews() throws {
        guard let source = ProcessInfo.processInfo.environment["SNOWDESK_PORTRAIT_TEST"] else {
            throw XCTSkip("Provide a front portrait")
        }
        let scene = SCNScene()
        scene.background.contents = NSColor.clear
        let rig = try PortraitHead(url:URL(fileURLWithPath:source)).rig()
        scene.rootNode.addChildNode(rig.root)
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.projectionDirection = .vertical
        camera.camera?.orthographicScale = 1.1
        camera.position = SCNVector3(0,0.9,4)
        scene.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        let mask = try XCTUnwrap(CGContext(data:nil,width:320,height:512,bitsPerComponent:8,
            bytesPerRow:1280,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
        let rect = CGRect(x:0,y:0,width:320,height:512)
        var samples = [PortraitFit.V]()
        var sections = [PortraitSection]()
        for (i,angle) in try PortraitFit.angles(8).enumerated() {
            rig.root.simdEulerAngles.y = angle
            let photo = renderer.snapshot(atTime:0,with:rect.size,antialiasingMode:.none)
            mask.clear(rect)
            mask.draw(try XCTUnwrap(photo.cgImage(forProposedRect:nil,context:nil,hints:nil)),in:rect)
            let bytes = try XCTUnwrap(mask.data).assumingMemoryBound(to:UInt8.self)
            if [0,2,4].contains(i) {
                sections.append(try PortraitSection(image:XCTUnwrap(photo.cgImage(forProposedRect:nil,context:nil,hints:nil)),w:320,h:512) { x,y in
                    bytes[(y*320+x)*4+3] > 180
                })
            }
            samples.append(try XCTUnwrap(PortraitFit.measure(width:320,height:512) { x,y in
                bytes[(y*320+x)*4+3] > 180
            }))
        }
        let fit = try PortraitFit.solve(samples)
        XCTAssertEqual(fit.count,8)
        var head = try PortraitHead(url:URL(fileURLWithPath:source))
        head.fit = try PortraitFit.solve([samples[0],samples[2],samples[4]])
        head.fit.reconstruction = try PortraitReconstruction(sections)
        let model = head.rig()
        let shirt = try XCTUnwrap(model.root.childNode(withName:"Reconstructed torso",recursively:true))
        XCTAssertNotNil(shirt.geometry?.firstMaterial?.diffuse.contents)
        XCTAssertEqual(head.fit.reconstruction?.rings.count,49)
        XCTAssertEqual(PortraitWalker.desktopScale(catUnit:24,height:1080)*1.8,210,accuracy:0.1)
        XCTAssertEqual(PortraitWalker.desktopScale(catUnit:12,height:1080)*1.8,105,accuracy:0.1)
        XCTAssertGreaterThan(samples[0].x,samples[2].x)
        XCTAssertEqual(samples[0].x,samples[4].x,accuracy:0.015)
    }

    @MainActor func testThreeViewPhotoImport() async throws {
        guard let source = ProcessInfo.processInfo.environment["SNOWDESK_PORTRAIT_TEST"] else {
            throw XCTSkip("Provide a front portrait")
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:dir) }
        let scene = SCNScene()
        FelineModel.illuminate(scene)
        scene.background.contents = NSColor.lightGray
        let rig = try PortraitHead(url:URL(fileURLWithPath:source)).rig()
        scene.rootNode.addChildNode(rig.root)
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.projectionDirection = .vertical
        camera.camera?.orthographicScale = 1.06
        camera.position = SCNVector3(0,0.90,4)
        scene.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        func snapshot(_ url:URL) throws {
            let photo = renderer.snapshot(atTime:0,with:CGSize(width:840,height:1680),antialiasingMode:.none)
            let bitmap = try XCTUnwrap(NSBitmapImageRep(data:try XCTUnwrap(photo.tiffRepresentation)))
            try XCTUnwrap(bitmap.representation(using:.png,properties:[:])).write(to:url)
        }
        let urls = ["1-front.png","2-right.png","3-back.png"].map { dir.appendingPathComponent($0) }
        XCTAssertEqual(PortraitFit.viewLabels,["Front","Right-facing profile","Back"])
        let selected = PortraitFit.orderedViews([urls[2],urls[0],urls[1]])
        XCTAssertEqual(selected,urls)
        XCTAssertEqual(try PortraitFit.angles(3),[0,Float.pi/2,Float.pi])
        for (i,angle) in try PortraitFit.angles(3).enumerated() {
            rig.root.simdEulerAngles.y = angle
            try snapshot(urls[i])
        }
        let alert = PortraitStudio.viewConfirmation([urls[2],urls[0],urls[1]])
        let row = try XCTUnwrap(alert.accessoryView as? NSStackView)
        XCTAssertEqual(row.arrangedSubviews.count,3)
        for (i,item) in row.arrangedSubviews.enumerated() {
            let column = try XCTUnwrap(item as? NSStackView)
            let labels = column.arrangedSubviews.compactMap { ($0 as? NSTextField)?.stringValue }
            XCTAssertEqual(labels,[PortraitFit.viewLabels[i],urls[i].lastPathComponent])
            let preview = try XCTUnwrap((column.arrangedSubviews[1] as? NSImageView)?.image)
            let expected = try XCTUnwrap(NSImage(contentsOf:urls[i]))
            XCTAssertTrue(try XCTUnwrap(preview.tiffRepresentation) == expected.tiffRepresentation)
        }
        var photo = try PortraitHead(url:selected[0])
        photo.fit = try PortraitFit.read(selected)
        XCTAssertNotNil(photo.fit.reconstruction)
        let rebuilt = photo.rig(style:2)
        rebuilt.wearsDress = ProcessInfo.processInfo.environment["SNOWDESK_TEST_DRESS"] == "1"
        let node = try XCTUnwrap(rebuilt.root.childNode(withName:"Reconstructed torso",recursively:true))
        XCTAssertEqual(node.morpher?.targets.count,5)
        XCTAssertEqual(node.boundingBox.min.y,-0.116,accuracy:0.001)
        XCTAssertEqual(node.boundingBox.max.y,0.457,accuracy:0.001)
        rig.root.removeFromParentNode()
        scene.rootNode.addChildNode(rebuilt.root)
        var sleeveCount = 0
        rebuilt.root.enumerateChildNodes { child,_ in
            if child.name == "Continuous sleeve" {
                sleeveCount += 1
                XCTAssertEqual(child.skinner?.bones.count,4)
                XCTAssertEqual(child.skinner?.boneWeights.vectorCount,child.geometry?.sources(for:.vertex).first?.vectorCount)
            }
        }
        XCTAssertEqual(sleeveCount,2)
        if let output = ProcessInfo.processInfo.environment["SNOWDESK_PORTRAIT_OUTPUT"] {
            for (i,angle) in try PortraitFit.angles(3).enumerated() {
                rebuilt.root.simdEulerAngles.y = angle
                try snapshot(URL(fileURLWithPath:output).appendingPathComponent("rebuilt-\(i).png"))
            }
            if let dir = ProcessInfo.processInfo.environment["SNOWDESK_CAPTURE_TEST"] {
                let clip = try await PortraitCapture.read(URL(fileURLWithPath:dir).appendingPathComponent("dance.mp4")) { _ in }
                let wrist = try XCTUnwrap(rebuilt.root.childNode(withName:"L Wrist",recursively:true))
                let ankle = try XCTUnwrap(rebuilt.root.childNode(withName:"L Ankle",recursively:true))
                camera.camera?.orthographicScale = 1.14
                for (i,angle) in try PortraitFit.angles(3).enumerated() {
                    rebuilt.root.simdEulerAngles.y = angle
                    var lift:Float = 0, low:Float = 2, high:Float = 0
                    let hair = try XCTUnwrap(rebuilt.root.childNode(withName:"Hair",recursively:true)?.morpher)
                    let hem = try XCTUnwrap(node.morpher)
                    let tips = try XCTUnwrap(rebuilt.root.childNode(withName:"Hair",recursively:true)).childNodes.filter { $0.name == "Hair tip" }
                    XCTAssertEqual(tips.count,28)
                    let skirt = try XCTUnwrap(rebuilt.root.childNode(withName:"Dress",recursively:true)?.morpher)
                    var contact:CGFloat = 0
                    var spread:Float = 0
                    var hairRange = [CGFloat](), hemRange = [CGFloat]()
                    var initialLuma:CGFloat = 0
                    let rest = tips.map { $0.simdPosition }
                    var peakRaise:CGFloat = 0, turnSpread:Float = 0
                    var yoke:CGFloat = 0, rebound:CGFloat = 0
                    for frame in 0..<240 {
                        let t = Double(frame)/24
                        camera.position.y = frame >= 144 ? 1.05 : 0.9
                        camera.camera?.orthographicScale = frame >= 144 ? 1.24 : 1.14
                        let walking = frame < 48
                        var step:Float = 0
                        var pose = walking ? nil : clip.sample(t-2)
                        if frame >= 144 {
                            // Synthetic stress sequence, separate from the recorded dance.
                            let u = Float(frame-144)/95
                            let raise = pow(sin(.pi*min(1,u*2)),2)
                            let pivot = max(0,min(1,(u-0.36)/0.57))
                            rebuilt.root.simdEulerAngles.y = angle+2*Float.pi*pivot*pivot*(3-2*pivot)
                            var f = PortraitFrame()
                            let a = 2.92*raise+0.12
                            let leg = 1.43*raise
                            let knee = SIMD3<Float>(0.10-0.14*raise,1-0.43*cos(leg),0.43*sin(leg))
                            let elbow = SIMD3<Float>(0.18+0.31*sin(a),1.42-0.31*cos(a),0)
                            f.joints = [.leftShoulder:[0.18,1.42,0],.leftElbow:elbow,
                                .leftWrist:elbow+SIMD3<Float>(0.25*sin(a),-0.25*cos(a),0.045),
                                .leftHip:[0.10,1,0],.leftKnee:knee,.leftAnkle:knee+SIMD3<Float>(0,-0.42,-0.1*raise),
                                .rightHip:[-0.10,1,0],.rightKnee:[-0.10,0.57,0.07],.rightAnkle:[-0.10,0.14,0]]
                            if pivot > 0 {
                                step = (pivot*3).truncatingRemainder(dividingBy:1)
                                f.hideLegs()
                            }
                            pose = f
                        }
                        rebuilt.pose(time:t,walk:walking ? 1 : 0,wave:false,
                            elapsed:[0,48,144].contains(frame) ? 0 : 1.0/24,
                            pivot:step,capture:pose)
                        if frame >= 144 {
                            yoke = max(yoke,hem.weight(forTargetAt:4))
                            rebound = max(rebound,abs(skirt.weight(forTargetAt:11)),abs(skirt.weight(forTargetAt:12)))
                            peakRaise = max(peakRaise,skirt.weight(forTargetAt:9),skirt.weight(forTargetAt:10))
                            if frame > 190 {
                                for (tip,origin) in zip(tips,rest) {
                                    let distance = simd_distance(tip.simdPosition,origin)
                                    XCTAssertLessThan(distance,0.16)
                                    turnSpread = max(turnSpread,distance)
                                }
                            }
                        }
                        if tips.count >= 2 { spread = max(spread,simd_distance(tips[0].simdPosition-rest[0],tips[1].simdPosition-rest[1])) }
                        if rebuilt.wearsDress {
                            contact = max(contact,skirt.weight(forTargetAt:3),skirt.weight(forTargetAt:4))
                        }
                        hairRange.append(hair.weight(forTargetAt:0))
                        hemRange.append(hem.weight(forTargetAt:0))
                        let foot = ankle.simdWorldPosition.y
                        XCTAssertGreaterThanOrEqual(foot,0.088)
                        if walking { lift = max(lift,foot) }
                        else if frame < 144 {
                            low = min(low,wrist.simdWorldPosition.y)
                            high = max(high,wrist.simdWorldPosition.y)
                        }
                        try autoreleasepool {
                            let view = renderer.snapshot(atTime:t,with:CGSize(width:540,height:540),antialiasingMode:.multisampling2X)
                            let bitmap = try XCTUnwrap(NSBitmapImageRep(data:try XCTUnwrap(view.tiffRepresentation)))
                            // Check the switch to animated hem buffers without
                            // depending on a particular skin tone or garment color.
                            if frame < 3 {
                                let sample = try XCTUnwrap(bitmap.cgImage?.cropping(to:CGRect(x:264,y:168,width:12,height:12)))
                                let mean = try XCTUnwrap(CGContext(data:nil,width:1,height:1,bitsPerComponent:8,
                                    bytesPerRow:4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
                                mean.interpolationQuality = .high
                                mean.draw(sample,in:CGRect(x:0,y:0,width:1,height:1))
                                let rgb = try XCTUnwrap(mean.data).assumingMemoryBound(to:UInt8.self)
                                let luma = CGFloat(Int(rgb[0])+2*Int(rgb[1])+Int(rgb[2]))/4
                                if frame == 0 { initialLuma = luma }
                                XCTAssertEqual(luma,initialLuma,accuracy:18)
                            }
                            let target = URL(fileURLWithPath:output).appendingPathComponent("motion-\(i)-\(frame).png")
                            try XCTUnwrap(bitmap.representation(using:.png,properties:[:])).write(to:target)
                        }
                    }
                    if rebuilt.wearsDress { XCTAssertGreaterThan(contact,0.1) }
                    XCTAssertGreaterThan(spread,0.0001)
                    XCTAssertGreaterThan(turnSpread,0.01)
                    XCTAssertGreaterThan(yoke,0.9)
                    if rebuilt.wearsDress { XCTAssertGreaterThan(rebound,0.05) }
                    if rebuilt.wearsDress { XCTAssertGreaterThan(peakRaise,0.25) }
                    for samples in [hairRange,hemRange] {
                        XCTAssertTrue(samples.allSatisfy { $0.isFinite })
                        XCTAssertGreaterThan(samples.max()!-samples.min()!,0.01)
                    }
                    XCTAssertGreaterThan(lift,0.18)
                    XCTAssertGreaterThan(high-low,0.15)
                }
            }
        }
    }

    func testTurnLagReversesAndSettles() {
        // Subtract the same idle motion to isolate whole-body yaw. Both
        // directions cross the +/- pi boundary during the turn.
        func samples(_ sign:Float, fps:Int) -> [Float] {
            let head = SCNNode(), hair = SCNNode(), tip = SCNNode()
            hair.name = "Hair"
            tip.name = "Hair tip"
            tip.simdPosition = [0,-0.18,-0.16]
            hair.addChildNode(tip)
            head.addChildNode(hair)
            let rig = PortraitRig(head:head,skin:.brown,shirt:.blue)
            return (0...fps*2).map { i in
                let t = Double(i)/Double(fps)
                let u = Float(min(1,t))
                rig.root.simdEulerAngles.y = sign*2 * .pi*u*u*(3-2*u)
                rig.pose(time:t,walk:0,wave:false)
                return tip.simdPosition.x
            }
        }
        for fps in [30,60] {
            let baseline = samples(0,fps:fps)
            for sign:Float in [-1,1] {
                let turned = samples(sign,fps:fps)
                let delta = zip(turned,baseline).map { ($0-$1)*sign }
                XCTAssertGreaterThan(delta[fps/2],0.015)
                XCTAssertLessThan(abs(delta[fps*2]),0.002)
                for i in 1..<delta.count {
                    XCTAssertLessThan(abs(delta[i]-delta[i-1]),0.025)
                }
            }
        }
    }

    func testSkirtSideAndRearContacts() throws {
        let rig = PortraitRig(head:SCNNode(),skin:.brown,shirt:.blue)
        rig.wearsDress = true
        let morph = try XCTUnwrap(rig.root.childNode(withName:"Dress",recursively:true)?.morpher)
        var frame = PortraitFrame()
        frame.joints = [.leftHip:[0,1,0],.leftKnee:[0.31,0.72,0],.leftAnkle:[0.31,0.3,0],
                        .rightHip:[0,1,0],.rightKnee:[0,0.71,-0.32],.rightAnkle:[0,0.3,-0.32]]
        rig.pose(time:0,walk:0,wave:false,capture:frame)
        XCTAssertGreaterThan(morph.weight(forTargetAt:8),0.1)
        XCTAssertGreaterThan(morph.weight(forTargetAt:5),0.1)
        for i in 1...45 { rig.pose(time:Double(i)/60,walk:0,wave:false) }
        XCTAssertLessThan(morph.weight(forTargetAt:8),0.01)
        XCTAssertLessThan(morph.weight(forTargetAt:5),0.01)
    }

    func testIndependentViewContributions() throws {
        // Change just one synthetic photograph at a time, including pigment.
        func view(_ radius:Int,_ ink:CGFloat) throws -> PortraitSection {
            let ctx = try XCTUnwrap(CGContext(data:nil,width:256,height:512,bitsPerComponent:8,
                bytesPerRow:1024,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.setFillColor(red:ink,green:0.3,blue:0.4,alpha:1)
            ctx.fill(CGRect(x:0,y:0,width:256,height:512))
            return try PortraitSection(image:XCTUnwrap(ctx.makeImage()),w:256,h:512) { x,y in
                (6...506).contains(y) && abs(x-128) < radius
            }
        }
        func red(_ image:CGImage,_ x:Int) throws -> UInt8 {
            let bytes = try XCTUnwrap(image.dataProvider?.data)
            return CFDataGetBytePtr(bytes)[image.bytesPerRow*50+x*4]
        }
        let originals = try [view(49,0.2),view(32,0.3),view(48,0.4)]
        let base = try PortraitReconstruction(originals)
        for i in 0...2 {
            var views = originals
            views[i] = try view(i == 1 ? 39 : 57,0.9)
            let changed = try PortraitReconstruction(views)
            let before = base.rings[20], after = changed.rings[20]
            if i == 1 {
                XCTAssertGreaterThan(after.2,before.2)
                XCTAssertEqual(after.1,before.1)
                XCTAssertNotEqual(base.profile,changed.profile)
            } else {
                XCTAssertGreaterThan(after.1,before.1)
                XCTAssertEqual(after.2,before.2)
                XCTAssertEqual(base.profile,changed.profile)
            }
            for (j,x) in [128,0,384].enumerated() {
                XCTAssertEqual(try red(changed.shirt,x) != red(base.shirt,x),i == j)
            }
            XCTAssertEqual(try red(changed.rearHair,60) != red(base.rearHair,60),i == 2)
        }
    }

    func testRealSilhouette() throws {
        guard let file = ProcessInfo.processInfo.environment["SNOWDESK_BODY_VIEW"] else {
            throw XCTSkip("Provide a full-body image")
        }
        let fit = try PortraitFit.read([URL(fileURLWithPath:file)])
        XCTAssertNotNil(fit.color)
        XCTAssertEqual(fit.count,1)
        print("Measured width factors",fit.width)
    }

    func testCapturedStanceAndRelease() throws {
        let rig = PortraitRig(head:SCNNode(),skin:.brown,shirt:.blue)
        let ankle = try XCTUnwrap(rig.root.childNode(withName:"L Ankle",recursively:true))
        var frame = PortraitFrame()
        frame.joints = [.leftHip:[0,1,0],.leftKnee:[0,0.6,0.12],.leftAnkle:[0,0.2,0],
                        .rightHip:[0,1,0],.rightKnee:[0,0.6,0.12],.rightAnkle:[0,0.2,0]]
        rig.pose(time:0,walk:0,wave:false,capture:frame)
        let initial = ankle.simdWorldPosition
        frame.travel.x = 0.025
        rig.pose(time:0.03,walk:0,wave:false,capture:frame)
        XCTAssertLessThan(simd_distance(initial,ankle.simdWorldPosition),0.001)
        frame.travel.y = 0.13
        rig.pose(time:0.06,walk:0,wave:false,capture:frame)
        XCTAssertGreaterThan(ankle.simdWorldPosition.y,0.2)
    }
}
