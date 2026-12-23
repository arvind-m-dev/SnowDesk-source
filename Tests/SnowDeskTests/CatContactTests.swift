import XCTest
import AppKit
@testable import SnowDesk

final class CatContactTests: XCTestCase {
    func testClimbDistanceIsIndependentOfFrameRate() {
        func distance(_ rate: Int) -> CGFloat {
            let dt = 1/CGFloat(rate)
            var total: CGFloat = 0
            for frame in 1...rate {
                let step = CatTraversal.climbDistance(age:CGFloat(frame)*dt,dt:dt,
                                                      speed:140,pulse:0.34,frequency:18)
                XCTAssertGreaterThan(step,0)
                total += step
            }
            return total
        }
        XCTAssertEqual(distance(6),distance(60),accuracy:0.001)
        XCTAssertEqual(distance(12),distance(30),accuracy:0.001)
    }

    func testReleasedCatDoesNotJumpUpBeforeFalling() {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:800,height:600),isPrimary:true)
        let cat = CatTraversal(scene,profile:PetRegistry.shared.cats(kittens:true)[0])
        defer { cat.detach() }
        cat.drag(to:CGPoint(x:380,y:310),in:scene)
        cat.release(in:scene)
        for frame in 1...40 where cat.mode == .jump {
            let previous = cat.position.y
            _ = cat.update(dt:0.04,t:Double(frame)*0.04,in:scene)
            XCTAssertLessThanOrEqual(cat.position.y,previous+0.001)
            XCTAssertGreaterThanOrEqual(cat.position.y,0)
        }
        XCTAssertEqual(cat.position.y,0,accuracy:0.01)
    }

    func testCoveredWallBelowClearLandingCannotSupportClimb() throws {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:800,height:600),isPrimary:true)
        let host = VisibleWindow(id:42,rect:CGRect(x:100,y:0,width:480,height:400))
        let cover = VisibleWindow(id:43,rect:CGRect(x:60,y:80,width:150,height:120))
        let grip = try XCTUnwrap(CatTraversal.WallGrip(host.rect,landing:CGPoint(x:118,y:400),
                                                      unit:24,width:800))
        scene.updateWindows([cover,host],at:1)
        XCTAssertFalse(grip.exposed(in:scene,owner:42,from:70,to:400))
        XCTAssertTrue(grip.exposed(in:scene,owner:42,from:250,to:400))
        scene.updateWindows([host,cover],at:2)
        XCTAssertTrue(grip.exposed(in:scene,owner:42,from:70,to:400))
    }

    func testHighInteriorTabCannotBecomeAVerticalWall() {
        _ = NSApplication.shared
        let key = "catClimbTabs"
        let old = UserDefaults.standard.object(forKey:key)
        UserDefaults.standard.set(true,forKey:key)
        defer { UserDefaults.standard.set(old,forKey:key) }
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:800,height:600),isPrimary:true)
        let window = VisibleWindow(id:42,rect:CGRect(x:0,y:0,width:800,height:595))
        let tab = VisibleWindow(id:45,rect:CGRect(x:250,y:490,width:176,height:12),tabOwner:42)
        scene.updateWindows([tab,window],at:1)
        let route = CatRoutes.path(in:scene,from:CGPoint(x:90,y:0),on:nil,unit:24,
                                   confidence:0.7,dock:false,near:CGPoint(x:270,y:502),occupied:[])
        XCTAssertTrue(route.isEmpty)
    }
}
