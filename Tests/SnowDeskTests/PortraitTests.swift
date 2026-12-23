import XCTest
import SceneKit
import SpriteKit
@testable import SnowDesk

final class PortraitTests: XCTestCase {
    func testBunnyAndPenguinDropAcrossFrameRates() throws {
        _ = NSApplication.shared
        for species in ["bunny","penguin"] {
            let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:800,height:600),isPrimary:true)
            let profile = try XCTUnwrap(Pet3D.extraProfiles(excluding:[]).first { $0.species == species })
            let pet = try XCTUnwrap(Pet3D.factories[species]?(scene,profile))
            defer { pet.detach() }
            let view = try XCTUnwrap(scene.children.compactMap { $0 as? SK3DNode }.last)
            func drop(_ fps:Int) -> CGFloat {
                pet.drag(to:CGPoint(x:300,y:400),in:scene)
                pet.release(in:scene)
                for i in 1...(fps/3) {
                    _ = scene.advanceEffect(pet,dt:1/CGFloat(fps),time:Double(i)/Double(fps))
                }
                return view.position.y
            }
            XCTAssertEqual(drop(6),drop(60),accuracy:0.01)
            XCTAssertEqual(drop(30),drop(60),accuracy:0.01)
        }
    }

    func testStudioMenuOpensWindow() throws {
        _ = NSApplication.shared
        let app = AppDelegate()
        let menu = NSMenu()
        app.menuNeedsUpdate(menu)
        let item = try XCTUnwrap(menu.item(withTitle:"Character Studio…"))
        let action = try XCTUnwrap(item.action)
        XCTAssertTrue(NSApp.sendAction(action,to:item.target,from:item))
        let window = try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0.title.contains("Character Studio") })
        window.close()
    }

    func testBadImageFailsCleanly() {
        XCTAssertThrowsError(try PortraitHead(url:URL(fileURLWithPath:"/dev/null")))
    }

    func testPhotoRig() throws {
        guard let path = ProcessInfo.processInfo.environment["SNOWDESK_PORTRAIT_TEST"] else {
            throw XCTSkip("Set SNOWDESK_PORTRAIT_TEST to an upright portrait")
        }
        _ = NSApplication.shared
        let photo = try PortraitHead(url:URL(fileURLWithPath:path))
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:560,height:400),isPrimary:true)
        let studio = PortraitStudio { scene }
        studio.window.contentView?.layoutSubtreeIfNeeded()
        let stack = try XCTUnwrap(studio.window.contentView?.subviews.compactMap { $0 as? NSStackView }.first)
        XCTAssertGreaterThanOrEqual(stack.frame.minY,0)
        XCTAssertGreaterThan(stack.frame.height,300)
        let controls = stack.arrangedSubviews.compactMap { $0 as? NSButton }
        let add = try XCTUnwrap(controls.first { $0.title == "Add to Desktop" })
        let clear = try XCTUnwrap(controls.first { $0.title == "Clear Photo" })
        XCTAssertFalse(add.isEnabled)
        studio.load(URL(fileURLWithPath:path))
        let deadline = Date().addingTimeInterval(6)
        while !add.isEnabled && Date() < deadline {
            RunLoop.main.run(until:Date().addingTimeInterval(0.03))
        }
        XCTAssertTrue(add.isEnabled)
        add.performClick(nil)
        XCTAssertNotNil(scene.effect(of:PortraitWalker.self))
        clear.performClick(nil)
        XCTAssertNil(scene.effect(of:PortraitWalker.self))
        XCTAssertFalse(add.isEnabled)
        let walker = PortraitWalker(photo,in:scene)
        var turned = false
        for tick in 0..<500 {
            let old = walker.rig.root.position
            _ = walker.update(dt:0.04,t:Double(tick)*0.04,in:scene)
            let point = walker.rig.root.position
            XCTAssertLessThan(abs(point.x-old.x),4)
            XCTAssertEqual(point.y,0,accuracy:0.01)
            if point.x < old.x { turned = true }
        }
        XCTAssertTrue(turned)
        for c in scene.ground.heights.indices { scene.ground.add(c,35) }
        _ = walker.update(dt:0.03,t:21,in:scene)
        let raised = walker.rig.root.position.y
        for c in scene.ground.heights.indices { scene.ground.clearColumn(c) }
        _ = walker.update(dt:0.03,t:21.03,in:scene)
        XCTAssertGreaterThan(walker.rig.root.position.y,0)
        XCTAssertLessThan(walker.rig.root.position.y,raised)
        for i in 1...20 { _ = walker.update(dt:0.03,t:21.03+Double(i)*0.03,in:scene) }
        XCTAssertEqual(walker.rig.root.position.y,0,accuracy:0.01)
        walker.detach()
        XCTAssertNil(walker.rig.root.parent)
        let repaired = photo.texture(repair:2)
        let pixels = NSBitmapImageRep(cgImage:repaired)
        let original = NSBitmapImageRep(cgImage:photo.image)
        for eye in photo.eyes {
            let x = Int(eye.x), y = photo.image.height-Int(eye.y)
            for offset in -2...2 {
                let before = try XCTUnwrap(original.colorAt(x:x,y:y+offset)?.usingColorSpace(.sRGB))
                let after = try XCTUnwrap(pixels.colorAt(x:x,y:y+offset)?.usingColorSpace(.sRGB))
                XCTAssertEqual(before.greenComponent,after.greenComponent,accuracy:0.025)
            }
        }
        XCTAssertEqual(repaired.width,photo.image.width)
        XCTAssertEqual(repaired.height,photo.image.height)
        XCTAssertNil(photo.makeHead(style:0).childNode(withName:"Hair",recursively:true))
        let long = try XCTUnwrap(photo.makeHead(style:2).childNode(withName:"Hair",recursively:true))
        XCTAssertLessThan(long.boundingBox.min.y,-0.13)
        let head = photo.makeHead(style:2)
        let mesh = try XCTUnwrap(head.childNodes.first?.geometry)
        XCTAssertGreaterThan(mesh.sources(for:.vertex)[0].vectorCount,2000)
        let rig = PortraitRig(head:head,skin:photo.skin,shirt:photo.shirt)
        let hair = try XCTUnwrap(head.childNode(withName:"Hair",recursively:true)?.morpher)
        var peak: CGFloat = 0
        for i in 1...60 {
            rig.pose(time:Double(i)/60,walk:1,wave:false)
            peak = max(peak,abs(hair.weight(forTargetAt:0)))
        }
        XCTAssertGreaterThan(peak,0.01)
        let stage = SCNScene()
        stage.rootNode.addChildNode(rig.root)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".scn")
        defer { try? FileManager.default.removeItem(at:file) }
        XCTAssertTrue(stage.write(to:file,options:nil,delegate:nil,progressHandler:nil))
        let loaded = try SCNScene(url:file)
        let joint = try XCTUnwrap(loaded.rootNode.childNode(withName:"Head",recursively:true))
        let texture = try XCTUnwrap(joint.childNode(withName:"Portrait Surface",recursively:true)?.geometry?.firstMaterial?.diffuse.contents)
        if let bytes = texture as? Data { XCTAssertNotNil(NSImage(data:bytes)) }
        else { XCTAssertTrue(texture is NSImage) }
        FelineModel.illuminate(stage)
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.projectionDirection = .vertical
        stage.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
        renderer.scene = stage
        renderer.pointOfView = camera
        for i in 0..<5 {
            let close = i == 0 || i == 4
            camera.camera?.orthographicScale = close ? 0.185 : 1.02
            camera.position = SCNVector3(0,close ? 1.66 : 0.9,4)
            rig.pose(time:0.22,walk:i == 2 ? 1 : 0,wave:i == 3)
            rig.root.eulerAngles.y = i == 4 ? 1.48 : (i == 2 ? 1.1 : 0)
            rig.inspect(wireframe:i == 3,bones:i == 3)
            let image = renderer.snapshot(atTime:0,with:CGSize(width:420,height:560),antialiasingMode:.multisampling4X)
            if let dir = ProcessInfo.processInfo.environment["SNOWDESK_PORTRAIT_OUTPUT"] {
                let bitmap = try XCTUnwrap(NSBitmapImageRep(data:try XCTUnwrap(image.tiffRepresentation)))
                try bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:dir).appendingPathComponent("pose-\(i).png"))
            }
        }
    
        if let dir = ProcessInfo.processInfo.environment["SNOWDESK_PORTRAIT_FRAMES"] {
            stage.background.contents = NSColor(srgbRed:0.15,green:0.19,blue:0.26,alpha:1)
            PortraitStudio.addFloor(to:stage)
            camera.camera?.orthographicScale = 1.18
            camera.position = SCNVector3(0,1.63,4)
            camera.look(at:SCNVector3(0,0.97,0))
            rig.wearsDress = true
            for i in 0..<240 {
                autoreleasepool {
                    let t = Double(i)/30
                    rig.root.eulerAngles.y = sin(t*0.96)*1.22
                    let stride = min(1,max(0,(3.35-t)*3))
                    rig.pose(time:t,walk:stride,wave:t>5.3,jump:t >= 3.6 && t < 5.1 ? t-3.6 : nil)
                    rig.inspect(wireframe:false,bones:false)
                    let frame = renderer.snapshot(atTime:t,with:CGSize(width:480,height:640),antialiasingMode:.multisampling4X)
                    if let data = frame.tiffRepresentation, let bitmap = NSBitmapImageRep(data:data) {
                        try? bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:dir).appendingPathComponent("frame-\(i).png"))
                    }
                }
            }
        }
    }
}
