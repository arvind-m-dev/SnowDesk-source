import AppKit
import XCTest
@testable import SnowDesk

final class CursorClimbTests: XCTestCase {
    func testClickedCatChasesAcrossHighTab() { checkChase(tab:true, direct:true) }
    func testUpwardGestureSelectsNearestCat() { checkChase(tab:true, direct:false) }
    func testClickedCatIgnoresPlainWindow() { checkChase(tab:false, direct:true) }

    private func checkChase(tab: Bool, direct: Bool) {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:1920,height:1080),isPrimary:true)
        scene.safeTop = 30
        scene.cursorPlayEnabled = true
        let host = VisibleWindow(id:1,rect:CGRect(x:0,y:0,width:1920,height:tab ? 1050:720))
        let bar = VisibleWindow(id:2,rect:CGRect(x:10,y:972,width:1900,height:10),tabOwner:1)
        scene.updateWindows(tab ? [bar,host] : [host],at:1)
        let cat = CatTraversal(scene,profile:PetRegistry.shared.cats(kittens:tab)[0])
        scene.add(cat)
        let other = CatTraversal(scene,profile:PetRegistry.shared.cats(kittens:false)[0])
        scene.add(other)
        defer { cat.detach(); other.detach() }
        for (i,c) in [cat,other].enumerated() {
            c.drag(to:CGPoint(x:500+i*1100,y:12),in:scene)
            c.release(in:scene)
            for _ in 0..<100 where c.mode != .shake { _ = c.update(dt:0.04,t:0,in:scene) }
        }
        let click = CGPoint(x:500,y:direct ? 14:330)
        XCTAssertFalse(other.tease(at:click,in:scene))
        XCTAssertEqual(cat.tease(at:click,in:scene),direct)
        let cursor = CGPoint(x:1140,y:tab ? 1045:748)
        var climbed = false
        for frame in 1...900 {
            let t = Double(frame)/30
            scene.updateCursor(global:cursor,dt:1.0/30,t:t)
            _ = cat.update(dt:1.0/30,t:t,in:scene)
            if frame < 50 { _ = other.update(dt:1.0/30,t:t,in:scene) }
            climbed = climbed || cat.mode == .scaleWall
            if !tab {
                XCTAssertFalse(climbed)
                XCTAssertNil(cat.standingOn)
                if frame == 170 { XCTAssertLessThan(abs(cursor.x-cat.position.x),cat.profile.catUnit*1.4); return }
            }
            if cat.swattingCursor && cat.standingOn == 2 {
                XCTAssertTrue(climbed)
                XCTAssertTrue(scene.cursorFollower === cat)
                XCTAssertLessThan(abs(cursor.x-cat.position.x),cat.profile.catUnit*1.4)
                XCTAssertFalse(other.annoyed)
                scene.cursorPlayEnabled = false
                _ = cat.update(dt:0.1,t:t+0.1,in:scene)
                XCTAssertFalse(cat.annoyed)
                return
            }
        }
        XCTFail("Missed swat: \(cat.mode), \(cat.position), climbed \(climbed)")
    }

    func testPointerMovesToLowerNeighbor() {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:1100,height:780),isPrimary:true)
        scene.cursorPlayEnabled = true
        let high = VisibleWindow(id:1,rect:CGRect(x:10,y:0,width:460,height:400),tabOwner:10)
        let low = VisibleWindow(id:2,rect:CGRect(x:510,y:0,width:460,height:325),tabOwner:10)
        let host = VisibleWindow(id:10,rect:CGRect(x:0,y:0,width:1080,height:450))
        scene.updateWindows([high,low,host],at:1)
        let cat = CatTraversal(scene,profile:PetRegistry.shared.cats(kittens:false)[0])
        scene.add(cat)
        defer { cat.detach() }
        cat.drag(to:CGPoint(x:250,y:445),in:scene)
        cat.release(in:scene)
        for _ in 0..<100 where cat.mode != .shake { _ = cat.update(dt:0.04,t:0,in:scene) }
        XCTAssertTrue(cat.tease(at:CGPoint(x:250,y:415),in:scene))
        for frame in 1...360 {
            let point = frame < 24 ? CGPoint(x:265,y:426) : CGPoint(x:650,y:350)
            scene.updateCursor(global:point,dt:1.0/30,t:Double(frame)/30)
            _ = cat.update(dt:1.0/30,t:Double(frame)/30,in:scene)
            XCTAssertGreaterThanOrEqual(cat.position.y,325)
            if cat.standingOn == 2 && cat.swattingCursor { return }
        }
        XCTFail("Did not follow onto lower window")
    }

    func testPlainClickWithoutLiftDoesNotStartChase() {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:900,height:600),isPrimary:true)
        scene.cursorPlayEnabled = true
        let cat = CatTraversal(scene,profile:PetRegistry.shared.cats(kittens:false)[0])
        scene.add(cat)
        defer { cat.detach() }
        XCTAssertFalse(cat.tease(at:CGPoint(x:300,y:320),in:scene))
        for i in 1...50 {
            let t = Double(i)*0.05
            scene.updateCursor(global:CGPoint(x:600,y:i < 40 ? 340:570),dt:0.05,t:t)
            _ = cat.update(dt:0.05,t:t,in:scene)
            XCTAssertFalse(cat.annoyed)
        }
    }
}

extension CursorClimbTests {
    @MainActor func testTabFollowsWithoutAddingSupportArtwork() throws {
        _ = NSApplication.shared
        let scene=SnowScene(screenFrame:CGRect(x:0,y:0,width:800,height:600),isPrimary:true)
        let host=VisibleWindow(id:42,rect:CGRect(x:0,y:0,width:760,height:490))
        var tab=VisibleWindow(id:45,rect:CGRect(x:30,y:450,width:300,height:12))
        tab.tabOwner=42
        scene.updateWindows([tab,host],at:1)
        let shelf=CatShelf(id:45,localX:100,bounds:15...285,tabOwner:42)
        let point=try XCTUnwrap(shelf.point(scene))
        XCTAssertNil(scene.childNode(withName:"Cat support rope"))
        tab=VisibleWindow(id:45,rect:tab.rect.offsetBy(dx:50,dy:0),tabOwner:42)
        scene.updateWindows([tab,host],at:2)
        XCTAssertEqual(try XCTUnwrap(shelf.point(scene)).x,point.x+50,accuracy:0.01)
        scene.updateWindows([host],at:3)
        XCTAssertNil(shelf.point(scene))
        XCTAssertNil(scene.childNode(withName:"Cat support rope"))
    }
}
