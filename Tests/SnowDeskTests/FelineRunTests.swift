import XCTest
import SceneKit
import SpriteKit
@testable import SnowDesk

final class FelineRunTests: XCTestCase {
    @MainActor func testThreePassesAndToyDrops() throws {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:900,height:600),isPrimary:true)
        let cat = CatTraversal(scene,profile:PetRegistry.shared.cats(kittens:false)[0])
        scene.add(cat)
        defer { cat.detach() }
        cat.previewRuns(3,in:scene)
        var previous = cat.position.x
        var endpoints = [CGFloat]()
        for frame in 1...2400 where cat.previewing {
            let count = cat.passesRemaining
            scene.playBall.tick(1.0/60,in:scene)
            XCTAssertFalse(scene.playBall.active)
            _ = cat.update(dt:1.0/60,t:Double(frame)/60,in:scene)
            if count != cat.passesRemaining {
                endpoints.append(cat.position.x)
                XCTAssertGreaterThan(abs(cat.position.x-previous),scene.size.width*0.6)
                previous = cat.position.x
            }
        }
        XCTAssertEqual(endpoints.count,3)
        let ball = scene.playBall
        var choices = [PlayBall.Toy]()
        for _ in 0..<8 {
            ball.drop(for:cat,in:scene)
            let kind = ball.toy
            XCTAssertNotEqual(choices.last,kind)
            choices.append(kind)
            ball.tick(0.04,in:scene)
            XCTAssertEqual(ball.fibers.isEmpty,kind != .yarn)
            ball.bat(direction:1,in:scene)
            XCTAssertEqual(ball.hits,1)
            XCTAssertEqual(ball.active,kind != .balloon)
            if kind == .balloon {
                XCTAssertNil(ball.player)
                XCTAssertNotNil(scene.childNode(withName:"Balloon confetti"))
            }
            ball.clear()
        }
        XCTAssertEqual(Set(choices.prefix(4)).count,4)
        XCTAssertEqual(Set(choices.suffix(4)).count,4)
        if let path = ProcessInfo.processInfo.environment["SNOWDESK_PACE_OUTPUT"] {
            let strip = NSImage(size:CGSize(width:320,height:80))
            strip.lockFocus()
            NSColor.darkGray.setFill()
            NSRect(x:0,y:0,width:320,height:80).fill()
            for (i,kind) in PlayBall.Toy.allCases.enumerated() {
                let texture = try XCTUnwrap(PlayBall.textures[kind])
                NSImage(cgImage:texture.cgImage(),size:.zero).draw(in:NSRect(x:8+80*i,y:8,width:64,height:64))
            }
            strip.unlockFocus()
            let image = try XCTUnwrap(NSBitmapImageRep(data:try XCTUnwrap(strip.tiffRepresentation)))
            try XCTUnwrap(image.representation(using:.png,properties:[:])).write(to:URL(fileURLWithPath:path+"-toys.png"))
        }
    }

    @MainActor func testDesktopPace() throws {
        _ = NSApplication.shared
        let stage = AnimalStage(size:CGSize(width:600,height:146))
        let model = FelineModel(festive:false)
        let root = stage.actors.part(at:V3(95,21,0))
        root.simdScale = V3(repeating:48)
        root.addChildNode(model.body)
        let renderer = SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
        renderer.scene = stage.scene
        stage.scene.background.contents = NSColor(srgbRed:0.59,green:0.70,blue:0.8,alpha:1)
        renderer.pointOfView = stage.camera
        let output = ProcessInfo.processInfo.environment["SNOWDESK_PACE_OUTPUT"]
        let tip = try XCTUnwrap(model.tail.last)
        let dt:Float = 1/30
        var stride:Float = 0, distance:Float = 0, pace:Float = 0
        var previous:V3?
        for frame in 0..<144 {
            let t = Float(frame)*dt
            let old = pace
            pace = max(0,min(10.8,pace+(frame < 92 ? 29 : -13)*dt))
            let travel = (old+pace)*dt*0.5
            distance += travel
            let gallop = pace > 3.2
            stride += travel*2 * .pi/(1.04+1.64*FelineMotion.runWeight(pace))
            let pose = FelineMotion(activity:pace == 0 ? .sit : (gallop ? .run : .walk),age:t,stride:stride,
                gaze:[tanh(1),0],speed:gallop ? 1 : 0.4,time:t,pace:pace)
            model.pose(pose,smoothing:frame == 0 ? 1 : 1-exp(-dt*(pace == 0 ? 9 : 16)))
            root.simdPosition.x = 130+distance*48
            stage.camera.simdPosition.x = 300+distance*39
            let end = model.body.simdConvertPosition(.zero,from:tip)
            if pace > 7.3 && frame > 15, let previous {
                XCTAssertLessThan(simd_distance(previous,end),0.21)
                XCTAssertGreaterThan(end.y,0.30)
            }
            previous = end
            if let output {
                try autoreleasepool {
                    let snap = renderer.snapshot(atTime:Double(t),with:CGSize(width:1200,height:292),antialiasingMode:.multisampling4X)
                    let rep = try XCTUnwrap(NSBitmapImageRep(data:try XCTUnwrap(snap.tiffRepresentation)))
                    try XCTUnwrap(rep.representation(using:.png,properties:[:])).write(to:URL(fileURLWithPath:"\(output)-\(frame).png"))
                }
            }
        }
    }

    @MainActor func testGallop() throws {
        _ = NSApplication.shared
        let scene = AnimalStage(size:CGSize(width:360,height:180))
        let cat = FelineModel(festive:false)
        let root = scene.actors.part(at:V3(200,23,0))
        root.simdScale = V3(repeating:78)
        root.addChildNode(cat.body)
        let renderer = SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
        renderer.scene = scene.scene
        scene.scene.background.contents = NSColor(srgbRed:0.59,green:0.70,blue:0.8,alpha:1)
        renderer.pointOfView = scene.camera
        let tip = try XCTUnwrap(cat.tail.last)
        let base = try XCTUnwrap(cat.tail.first)
        var previous:V3?
        var heights = [Float](), lateral = [Float]()
        for frame in 0..<60 {
            let t = Float(frame)/60
            cat.pose(FelineMotion(activity:.run,age:1+t,stride:6 * .pi*t,speed:0.85,time:1+t))
            let end = cat.body.simdConvertPosition(.zero,from:tip)
            let muzzle = cat.body.simdConvertPosition(.zero,from:cat.head)
            XCTAssertGreaterThan(muzzle.y,0.98)
            XCTAssertGreaterThan(end.y,0.34)
            XCTAssertLessThan(end.x,base.simdPosition.x-0.96)
            if let previous { XCTAssertLessThan(simd_distance(end,previous),0.135) }
            previous = end
            heights.append(end.y)
            lateral.append(end.z)
            if let output = ProcessInfo.processInfo.environment["SNOWDESK_RUN_OUTPUT"] {
                try autoreleasepool {
                    let snap = renderer.snapshot(atTime:Double(t),with:CGSize(width:720,height:360),antialiasingMode:.multisampling4X)
                    let rep = try XCTUnwrap(NSBitmapImageRep(data:try XCTUnwrap(snap.tiffRepresentation)))
                    try XCTUnwrap(rep.representation(using:.png,properties:[:])).write(to:URL(fileURLWithPath:"\(output)-\(frame).png"))
                }
            }
        }
        XCTAssertGreaterThan(heights.max()!-heights.min()!,0.14)
        XCTAssertGreaterThan(lateral.max()!-lateral.min()!,0.12)
        for frame in 0..<60 {
            let t = Float(frame)/60
            cat.pose(FelineMotion(activity:.walk,stride:4 * .pi*t,speed:0.4,time:2+t),smoothing:0.234)
            let end = cat.body.simdConvertPosition(.zero,from:tip)
            if let previous { XCTAssertLessThan(simd_distance(end,previous),0.55) }
            previous = end
        }
        XCTAssertEqual(base.simdScale.y,1,accuracy:0.001)
        XCTAssertEqual(cat.head.simdScale.x,0.925,accuracy:0.001)
    }
}
