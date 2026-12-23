import AppKit
import XCTest
@testable import SnowDesk

final class WindowJumpTests: XCTestCase {
    func testWalkUpAndCrossBothWays() {
        _ = NSApplication.shared
        for kitten in [false,true] {
            for delta: CGFloat in [-65,0,65] {
                for sign: CGFloat in [-1,1] {
                    checkJump(kitten:kitten,delta:delta,sign:sign)
                }
            }
        }
    }

    private func checkJump(kitten: Bool, delta: CGFloat, sign: CGFloat) {
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:1100,height:780),isPrimary:true)
        let host = VisibleWindow(id:10,rect:CGRect(x:0,y:0,width:1100,height:650))
        let x: CGFloat = sign == 1 ? 30 : 570
        let a = VisibleWindow(id:1,rect:CGRect(x:x,y:20,width:480,height:350),tabOwner:10)
        let b = VisibleWindow(id:2,rect:CGRect(x:x+540*sign,y:20,width:480,height:350+delta),tabOwner:10)
        scene.updateWindows([a,b,host],at:1)
        let cat = CatTraversal(scene,profile:PetRegistry.shared.cats(kittens:kitten)[0])
        scene.add(cat)
        cat.drag(to:CGPoint(x:x+240,y:430),in:scene)
        cat.release(in:scene)
        var started = false, airborne = false
        var peak: CGFloat = 0
        for frame in 1...900 {
            _ = cat.update(dt:1.0/60,t:Double(frame)/60,in:scene)
            if !started && cat.mode == .shake {
                // Recovery from the initial drag has cleared the gravity-only drop.
                started = cat.crossWindow(scene)
                XCTAssertTrue(started)
            } else if started && cat.mode == .windUp {
                XCTAssertEqual(cat.position.x,sign > 0 ? a.rect.maxX : a.rect.minX,accuracy:23)
            } else if started && cat.mode == .jump {
                airborne = true
                peak = max(peak,cat.position.y)
            } else if airborne && cat.mode == .settle {
                XCTAssertEqual(cat.position.y,b.rect.maxY,accuracy:1)
                XCTAssertTrue((b.rect.minX...b.rect.maxX).contains(cat.position.x))
                XCTAssertGreaterThan(peak,max(a.rect.maxY,b.rect.maxY))
                return
            }
        }
        XCTFail("Missed crossing, kitten=\(kitten), delta=\(delta), direction=\(sign), mode=\(cat.mode)")
    }

    func testRejectsDistantOccupiedAndMovedTargets() throws {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:1100,height:780),isPrimary:true)
        let host = VisibleWindow(id:10,rect:CGRect(x:0,y:0,width:1100,height:650))
        let a = VisibleWindow(id:1,rect:CGRect(x:10,y:20,width:400,height:350),tabOwner:10)
        let b = VisibleWindow(id:2,rect:CGRect(x:430,y:20,width:400,height:350),tabOwner:10)
        scene.updateWindows([a,b,host],at:1)
        let source = try XCTUnwrap(CatShelf.available(scene,clearance:51).first { $0.id == 1 })
        let hop = try XCTUnwrap(CatRoutes.crossing(in:scene,from:source,unit:20,occupied:[]))
        let occupied = try XCTUnwrap(hop.landing.point(scene))
        XCTAssertNil(CatRoutes.crossing(in:scene,from:source,unit:20,occupied:[occupied]))
        scene.updateWindows([a,VisibleWindow(id:2,rect:b.rect.offsetBy(dx:180,dy:0),tabOwner:10),host],at:2)
        XCTAssertNil(CatRoutes.takeoff(in:scene,from:source,to:hop.landing,unit:20))
        XCTAssertNil(CatRoutes.crossing(in:scene,from:source,unit:20,occupied:[]))
    }
}
