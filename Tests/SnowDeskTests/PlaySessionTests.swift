import SpriteKit
import SceneKit
import XCTest
@testable import SnowDesk

final class PlaySessionTests: XCTestCase {
    func testRandomWindows() {
        let samples = (0..<2000).map { _ in PlayBall.nextDelay()/60 }
        XCTAssertTrue(samples.allSatisfy { (5...10).contains($0) || (10...20).contains($0) || (28...47).contains($0) })
        XCTAssertTrue(samples.contains { $0 < 10 })
        XCTAssertTrue(samples.contains { $0 > 30 })
        XCTAssertEqual(samples.reduce(0,+)/CGFloat(samples.count),29.625,accuracy:2)
    }

    @MainActor func testFullSession() throws {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:1200,height:700),isPrimary:true)
        let cat = CatTraversal(scene,profile:PetRegistry.shared.cats(kittens:false)[0])
        scene.add(cat)
        defer { cat.detach() }
        cat.drag(to:CGPoint(x:470,y:7),in:scene)
        cat.release(in:scene)
        for _ in 0..<100 where cat.mode != .rest { _ = cat.update(dt:0.05,t:0,in:scene) }
        let ball = scene.playBall
        let saved = UserDefaults.standard.object(forKey:"catBall")
        UserDefaults.standard.set(true,forKey:"catBall")
        defer { UserDefaults.standard.set(saved,forKey:"catBall") }
        ball.tick(ball.wait-0.01,in:scene)
        ball.tick(0.02,in:scene)
        XCTAssertTrue(ball.active)
        let duration = ball.remaining
        XCTAssertTrue((120...300).contains(duration))
        var time:CGFloat = 0
        let mirror=try XCTUnwrap(scene.animalStage.actors.childNodes.first?.childNodes.first)
        var hit=false,paused=false
        var lastDirection: Float?
        var reversals=0
        while time<duration+1.2 {
            let dt:CGFloat=0.05
            ball.tick(dt,in:scene)
            _ = cat.update(dt:dt,t:time,in:scene)
            if time < 0.85 && ball.active {
                if let previous=lastDirection, previous != mirror.simdScale.x { reversals+=1 }
                lastDirection=mirror.simdScale.x
            }
            hit = hit || ball.hits > 0
            paused = paused || (ball.resting && ball.remaining>0)
            time += dt
        }
        XCTAssertLessThanOrEqual(reversals,1)
        XCTAssertTrue(hit)
        XCTAssertTrue(paused)
        XCTAssertFalse(ball.active)
        XCTAssertNil(ball.player)
        XCTAssertGreaterThan(ball.wait,298)
        print("Simulated toy session",duration,"seconds, next delay",Int(ball.wait))
    }
}

extension PlaySessionTests {
    @MainActor func testPlayFightSpacing() throws {
        _ = NSApplication.shared
        let scene=SnowScene(screenFrame:CGRect(x:0,y:0,width:720,height:480),isPrimary:true)
        let cats = [PetRegistry.shared.cats(kittens:false)[0],PetRegistry.shared.cats(kittens:true)[0]].map {
            CatTraversal(scene,profile:$0)
        }
        defer { cats.forEach { $0.detach() } }
        for (i,cat) in cats.enumerated() {
            scene.add(cat)
            cat.drag(to:CGPoint(x:310+100*i,y:8),in:scene)
            cat.release(in:scene)
            for _ in 0..<80 where cat.mode != .rest { _ = cat.update(dt:0.04,t:0,in:scene) }
        }
        XCTAssertTrue(cats[0].startVisit(.wrestle,in:scene))
        let stage=scene.animalStage
        let renderer=SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
        renderer.scene=stage.scene
        stage.scene.background.contents=NSColor(srgbRed:0.53,green:0.66,blue:0.76,alpha:1)
        renderer.pointOfView=stage.camera
        stage.camera.simdPosition=SIMD3<Float>(360,26,800)
        stage.camera.camera?.orthographicScale=39
        let output=ProcessInfo.processInfo.environment["SNOWDESK_PAIR"]
        let scale=cats.map { $0.profile.catUnit }.reduce(0,+)
        for f in 0..<90 {
            for cat in cats { _ = cat.update(dt:1.0/30,t:Double(f)/30,in:scene) }
            XCTAssertGreaterThan(cats[1].position.x-cats[0].position.x,scale*0.95)
            if f==50 {
                let placements=stage.actors.childNodes
                XCTAssertEqual(placements.count,2)
                for (index,node) in placements.enumerated() {
                    let facing=try XCTUnwrap(node.childNodes.first)
                    XCTAssertEqual(facing.simdScale.x,index==0 ? 1 : -1)
                    XCTAssertEqual(facing.childNodes.first?.simdScale.x,1)
                }
            }
            if let output {
                try autoreleasepool {
                    let snap=renderer.snapshot(atTime:Double(f)/30,with:CGSize(width:640,height:320),antialiasingMode:.multisampling4X)
                    let bmp=try XCTUnwrap(NSBitmapImageRep(data:try XCTUnwrap(snap.tiffRepresentation)))
                    try bmp.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:output+"/pose"+String(f)+".png"))
                }
            }
        }
    }
}
