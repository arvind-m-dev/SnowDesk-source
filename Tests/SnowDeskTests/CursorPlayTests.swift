import XCTest
import SpriteKit
@testable import SnowDesk

final class CursorPlayTests: XCTestCase {
    func testShortFlickAndCooldown() {
        var play = CursorPlay(random:{ 0 })
        func invite(_ t: CGFloat) -> Bool {
            play.invite(at:t,distance:5,playfulness:0.95,energy:1,fatigue:0,kitten:true)
        }
        XCTAssertFalse(invite(0))
        play.sample(at:1,inside:true,speed:90)
        play.sample(at:1.1,inside:true,speed:0)
        XCTAssertTrue(invite(1.2))
        XCTAssertTrue(play.interested(at:1.5))
        XCTAssertFalse(play.interested(at:2))
        play.sample(at:3,inside:true,speed:120)
        XCTAssertFalse(invite(3))
        play.sample(at:9,inside:true,speed:90)
        XCTAssertTrue(invite(9))
        play.sample(at:9.1,inside:false,speed:90)
        XCTAssertFalse(play.interested(at:9.1))
        XCTAssertFalse(invite(20))
    }

    func testIndependentChoicesAndBoundedLead() {
        for roll: CGFloat in [0.1,0.99] {
            var play = CursorPlay(random:{ roll })
            play.sample(at:1,inside:true,speed:200)
            XCTAssertEqual(play.invite(at:1,distance:7,playfulness:0.8,energy:1,fatigue:0,kitten:false),roll < 0.5)
        }
        for sign: CGFloat in [-1,1] {
            let aim = CursorPlay.aim(CGPoint(x:50,y:15),velocity:CGVector(dx:9000*sign,dy:0),unit:20)
            XCTAssertEqual(aim,50+sign*20)
        }
    }

    func testBatPounceAndIgnoreUnrelatedWindow() {
        _ = NSApplication.shared
        for (offset,expected) in [(CGPoint(x:14,y:19),CatTraversal.Mode.swipe),
                                  (CGPoint(x:46,y:19),.windUp),
                                  (CGPoint(x:4,y:125),.rest)] {
            let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:900,height:600),isPrimary:true)
            scene.cursorPlayEnabled = true
            scene.updateWindows([VisibleWindow(id:71,rect:CGRect(x:480,y:10,width:320,height:115))],at:0)
            let profile = PetRegistry.shared.cats(kittens:true)[0]
            let cat = CatTraversal(scene,profile:profile,cursorPlay:CursorPlay(random:{ 0 }))
            defer { cat.detach() }
            scene.add(cat)
            cat.drag(to:CGPoint(x:175,y:8),in:scene)
            cat.release(in:scene)
            for _ in 0..<100 where cat.mode != .settle { _ = cat.update(dt:0.05,t:0,in:scene) }
            XCTAssertTrue(cat.perform(.look,in:scene))
            var followed = false
            for frame in 0..<45 {
                let t = Double(frame)*0.05
                let point = CGPoint(x:175+offset.x+sin(t*17)*3,y:offset.y)
                scene.updateCursor(global:point,dt:0.05,t:t)
                _ = cat.update(dt:0.05,t:t,in:scene)
                followed = followed || cat.mode == .follow
                if followed && cat.mode != .follow { break }
            }
            XCTAssertTrue(followed)
            XCTAssertEqual(cat.mode,expected)
        }
    }

    func testOneLeaderPerDisplayAndLiveSwitch() {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:-900,y:100,width:900,height:600),isPrimary:true)
        scene.cursorPlayEnabled = true
        let cats = PetRegistry.shared.cats(kittens:true).prefix(2).map {
            CatTraversal(scene,profile:$0,cursorPlay:CursorPlay(random:{ 0.05 }))
        }
        defer { cats.forEach { $0.detach() } }
        for (i,cat) in cats.enumerated() {
            scene.add(cat)
            cat.drag(to:CGPoint(x:180+i*310,y:15),in:scene)
            cat.release(in:scene)
            for _ in 0..<100 where cat.mode != .settle { _ = cat.update(dt:0.05,t:0,in:scene) }
            XCTAssertTrue(cat.perform(.look,in:scene))
        }
        func tick(_ frame: Int) {
            let t = Double(frame)*0.05
            scene.updateCursor(global:CGPoint(x:-580+frame*3,y:125),dt:0.05,t:t)
            cats.forEach { _ = $0.update(dt:0.05,t:t,in:scene) }
            XCTAssertLessThanOrEqual(cats.filter { $0.mode == .follow }.count,1)
        }
        for frame in 0..<24 { tick(frame) }
        XCTAssertEqual(scene.cursor.x,389)
        XCTAssertEqual(scene.cursor.y,25)
        XCTAssertEqual(cats.filter { $0.mode == .follow }.count,1)
        XCTAssertTrue(cats[0].position.x > 185 || cats[1].position.x < 485)
        scene.cursorPlayEnabled = false
        for frame in 24..<32 { tick(frame) }
        XCTAssertFalse(cats.contains { $0.mode == .follow })
    }
}
