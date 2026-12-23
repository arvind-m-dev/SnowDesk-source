import XCTest
import AppKit
import SpriteKit
@testable import SnowDesk

final class ChaseTests: XCTestCase {
    private func grip(_ x: CGFloat, left: CGFloat = 100, bottom: CGFloat = 80) -> CatTraversal.WallGrip? {
        CatTraversal.WallGrip(CGRect(x:left,y:bottom,width:400,height:350),
                              landing:CGPoint(x:x,y:400),unit:20,width:800)
    }

    func testOnlyPhysicalSidesSupportClimbing() throws {
        XCTAssertNil(grip(260))
        XCTAssertNil(grip(2,left:-10))
        XCTAssertEqual(try XCTUnwrap(grip(115)).x,89)
        XCTAssertEqual(try XCTUnwrap(grip(485)).x,511)
    }

    func testContactBreaksWhenWindowMovesAway() throws {
        let start = try XCTUnwrap(grip(115))
        XCTAssertTrue(start.supports(start,at:80,unit:20))
        XCTAssertFalse(start.supports(start,at:79,unit:20))
        XCTAssertFalse(try XCTUnwrap(grip(155,left:140)).supports(start,at:120,unit:20))
        XCTAssertFalse(try XCTUnwrap(grip(115,bottom:150)).supports(start,at:120,unit:20))
    }

    func testMovingWindowReleasesClimbingKitten() {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:800,height:600),isPrimary:true)
        let cat = CatTraversal(scene,profile:PetRegistry.shared.cats(kittens:true)[0])
        defer { cat.detach() }
        let frame = CGRect(x:200,y:50,width:320,height:340)
        let tab = VisibleWindow(id:43,rect:CGRect(x:212,y:350,width:155,height:24),tabOwner:42)
        scene.updateWindows([tab,VisibleWindow(id:42,rect:frame)],at:1)
        XCTAssertTrue(cat.explore(scene))
        for tick in 0..<500 where cat.mode != .scaleWall {
            _ = cat.update(dt:0.04,t:Double(tick)*0.04,in:scene)
        }
        XCTAssertEqual(cat.mode,.scaleWall)
        XCTAssertGreaterThanOrEqual(cat.position.y,frame.minY)
        let x = cat.position.x
        scene.updateWindows([VisibleWindow(id:42,rect:frame.offsetBy(dx:100,dy:0))],at:2)
        _ = cat.update(dt:0.04,t:21,in:scene)
        XCTAssertEqual(cat.mode,.jump)
        XCTAssertEqual(cat.position.x,x,accuracy:0.01)
    }

    func testFlushSidesFaceTheScreenBoundary() throws {
        let left = try XCTUnwrap(grip(15,left:0))
        let right = try XCTUnwrap(grip(785,left:400))
        XCTAssertEqual(left.facing,-1)
        XCTAssertEqual(left.x,13.8,accuracy:0.01)
        XCTAssertEqual(right.facing,1)
        XCTAssertEqual(right.x,786.2,accuracy:0.01)
    }

    func testSharedPerchLosesSupportWhenCovered() {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:800,height:600),isPrimary:true)
        let host = VisibleWindow(id:42,rect:CGRect(x:100,y:80,width:400,height:270))
        let cover = VisibleWindow(id:43,rect:CGRect(x:120,y:180,width:160,height:220))
        let ledge = Ledge(windowID:42,localX:100,yRel:0,onPile:true,minLocalX:16,
                          maxLocalX:384,size:host.rect.size)
        scene.updateWindows([host],at:1)
        XCTAssertNotNil(scene.point(of:ledge))
        scene.updateWindows([cover,host],at:2)
        XCTAssertNil(scene.point(of:ledge))
        scene.updateWindows([host,cover],at:3)
        XCTAssertNotNil(scene.point(of:ledge))
    }

    func testVisitorTouchesDownSoftlyAndMouseStaysGrounded() throws {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:800,height:600),isPrimary:true)
        for kind in [CatVisitors.Kind.bird,.mouse] {
            let key = "catVisit."+kind.rawValue
            let old = UserDefaults.standard.object(forKey:key)
            UserDefaults.standard.set(true,forKey:key)
            defer { UserDefaults.standard.set(old,forKey:key) }
            let cat = CatTraversal(scene,profile:PetRegistry.shared.cats(kittens:true)[0])
            scene.add(cat)
            defer { scene.visitors.stop(); cat.detach() }
            cat.drag(to:CGPoint(x:300,y:10),in:scene)
            cat.release(in:scene)
            for _ in 0..<100 where !cat.canChaseBall { _ = cat.update(dt:0.04,t:0,in:scene) }
            scene.visitors.appear(kind,near:cat,in:scene)
            XCTAssertEqual(scene.visitors.kind,kind)
            let visitor = try XCTUnwrap(scene.children.last)
            let start = visitor.position
            for _ in 0..<10 { scene.visitors.tick(0.1,in:scene) }
            let approach = visitor.position
            scene.visitors.tick(0.1,in:scene)
            XCTAssertNotEqual(start.x,approach.x)
            if kind == .bird {
                XCTAssertEqual(start.y-visitor.position.y,120,accuracy:0.1)
                XCTAssertLessThan(abs(approach.y-visitor.position.y),1.1)
                XCTAssertLessThan(abs(approach.x-visitor.position.x),0.6)
            } else {
                XCTAssertEqual(approach.y,0)
                XCTAssertEqual(visitor.position.y,0)
            }
        }
    }
}
