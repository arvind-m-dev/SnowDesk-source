import XCTest
import SpriteKit
@testable import SnowDesk

final class CursorPlayTests: XCTestCase {
    func testFollowRenewsWithMovementAndEndsOnExit() {
        var play = CursorPlay(random:{ 0.99 })
        XCTAssertFalse(play.invite(at:0))
        play.sample(at:1,inside:true,speed:12)
        XCTAssertTrue(play.invite(at:1.2))
        XCTAssertFalse(play.invite(at:1.3))
        XCTAssertTrue(play.interested(at:2))
        XCTAssertFalse(play.interested(at:3))
        play.sample(at:3,inside:true,speed:120)
        XCTAssertTrue(play.invite(at:3))
        play.sample(at:3.1,inside:false,speed:90)
        XCTAssertFalse(play.interested(at:3.1))
        XCTAssertFalse(play.invite(at:3.2))
    }

    func testBoundedLead() {
        for sign: CGFloat in [-1,1] {
            let aim = CursorPlay.aim(CGPoint(x:50,y:15),velocity:CGVector(dx:9000*sign,dy:0),unit:20)
            XCTAssertEqual(aim,50+sign*20)
        }
    }

    func testBatAndFollowWithoutCreatingJumpTargets() {
        _ = NSApplication.shared
        for (offset,expected) in [(CGPoint(x:14,y:19),CatTraversal.Mode.swipe),
                                  (CGPoint(x:46,y:19),.swipe),
                                  (CGPoint(x:4,y:125),.follow)] {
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

    func testDistantCursorAlwaysGetsAttentionWithoutClicking() {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:1920,height:1080),isPrimary:true)
        scene.cursorPlayEnabled = true
        let cat = CatTraversal(scene,profile:PetRegistry.shared.cats(kittens:true)[0],
                               cursorPlay:CursorPlay(random:{ 0.99 }))
        scene.add(cat)
        defer { cat.detach() }
        cat.drag(to:CGPoint(x:110,y:0),in:scene)
        cat.release(in:scene)
        for _ in 0..<100 where cat.mode != .rest { _ = cat.update(dt:0.05,t:0,in:scene) }
        let start = cat.position.x
        for frame in 0..<22 {
            let t = Double(frame)*0.05
            scene.updateCursor(global:CGPoint(x:1500+frame*2,y:800),dt:0.05,t:t)
            _ = cat.update(dt:0.05,t:t,in:scene)
        }
        XCTAssertEqual(cat.mode,.follow)
        XCTAssertGreaterThan(cat.position.x,start+40)
        XCTAssertNil(cat.standingOn)
    }

    func testDistantMovementWakesNappingCatOnlyWithFollowEnabled() {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:1600,height:900),isPrimary:true)
        let cat = CatTraversal(scene,profile:PetRegistry.shared.cats(kittens:false)[0])
        scene.add(cat)
        defer { cat.detach() }
        cat.nap()
        let farX: CGFloat = cat.position.x < 800 ? 1400 : 200
        func move(_ frame: Int, by dx: CGFloat) {
            let t = Double(frame)*0.05
            scene.updateCursor(global:CGPoint(x:farX+dx,y:710),dt:0.05,t:t)
            _ = cat.update(dt:0.05,t:t,in:scene)
        }
        scene.cursorPlayEnabled = true
        for frame in 0..<20 { move(frame,by:0) }
        XCTAssertEqual(cat.mode,.sleep)
        scene.cursorPlayEnabled = false
        for frame in 20..<40 { move(frame,by:CGFloat(frame)) }
        XCTAssertEqual(cat.mode,.sleep)
        scene.cursorPlayEnabled = true
        for frame in 40..<60 { move(frame,by:CGFloat(frame)) }
        XCTAssertEqual(cat.mode,.follow)
        XCTAssertNil(cat.standingOn)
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
