import XCTest
import SceneKit
import SpriteKit
@testable import SnowDesk

final class MotionTests: XCTestCase {
    func testBallChaseIsExclusiveAndCleansUp() {
        let saved = UserDefaults.standard.object(forKey:"catBall")
        UserDefaults.standard.set(true,forKey:"catBall")
        defer { UserDefaults.standard.set(saved,forKey:"catBall") }
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:800,height:600),isPrimary:true)
        let cats = PetRegistry.shared.cats(kittens:true).prefix(2).map { CatTraversal(scene,profile:$0) }
        for (i,cat) in cats.enumerated() {
            scene.add(cat)
            cat.drag(to:CGPoint(x:200+300*i,y:10),in:scene)
            cat.release(in:scene)
            for _ in 0..<50 where cat.mode != .rest { _ = cat.update(dt:0.05,t:0,in:scene) }
        }
        let ball = scene.playBall
        XCTAssertTrue((300...2820).contains(ball.wait))
        ball.tick(ball.wait-0.1,in:scene)
        XCTAssertFalse(ball.active)
        ball.tick(0.11,in:scene)
        XCTAssertTrue(ball.active)
        XCTAssertEqual(cats.filter { $0.mode == .ball }.count,1)
        guard let cat = ball.player else { return XCTFail("No chaser") }
        for i in 0..<170 where ball.hits == 0 {
            ball.tick(0.1,in:scene)
            _ = cat.update(dt:0.1,t:Double(i)/10,in:scene)
            XCTAssertGreaterThanOrEqual(ball.point.y,0)
            XCTAssertTrue((0...800).contains(ball.point.x))
        }
        XCTAssertGreaterThan(ball.hits,0)
        cat.drag(to:CGPoint(x:100,y:50),in:scene)
        ball.tick(0.1,in:scene)
        XCTAssertFalse(ball.active)
        XCTAssertNil(ball.player)
        cats.forEach { $0.detach() }
    }

    func testHighTabUsesItsWindowAndDisappears() {
        let saved = UserDefaults.standard.object(forKey:"catClimbTabs")
        UserDefaults.standard.set(true,forKey:"catClimbTabs")
        defer { UserDefaults.standard.set(saved,forKey:"catClimbTabs") }
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:800,height:600),isPrimary:true)
        scene.safeTop = 30
        let host = VisibleWindow(id:42,rect:CGRect(x:0,y:0,width:800,height:570))
        var tab = VisibleWindow(id:45,rect:CGRect(x:10,y:490,width:176,height:12))
        func route() -> [CatShelf] {
            CatRoutes.path(in:scene,from:CGPoint(x:115,y:0),on:nil,unit:24,confidence:0.7,
                           dock:false,near:CGPoint(x:32,y:502),occupied:[])
        }
        scene.updateWindows([tab,host],at:1)
        XCTAssertTrue(route().isEmpty)
        tab.tabOwner = host.id
        scene.updateWindows([tab,host],at:2)
        guard let first = route().first else { return XCTFail("No climb to the high tab") }
        XCTAssertEqual(first.id,tab.id)
        XCTAssertEqual(first.tabOwner,host.id)
        scene.updateWindows([host],at:3)
        XCTAssertNil(first.point(scene))
    }

    func testSmallViewsSwitchToSharedCameraAndBack() throws {
        _ = NSApplication.shared
        let group = SCNNode()
        let view = CatMotionView(frame:CGRect(x:0,y:0,width:800,height:600),shared:group)
        let cats = (0..<3).map { _ in SCNNode() }
        for cat in cats { cat.simdScale = V3(repeating:20); view.add(cat) }
        view.drawPoses(dt:0.1)
        XCTAssertEqual(group.childNodes.count,3)
        cats.last?.removeFromParentNode()
        view.drawPoses(dt:0.1)
        XCTAssertEqual(view.subviews.count,2)
        XCTAssertEqual(group.childNodes.count,0)
        cats[0].simdPosition.x += 12
        view.drawPoses(dt:0.1)
        XCTAssertEqual(view.glides,1)
        let glide = try XCTUnwrap(view.subviews.first?.layer?.animation(forKey:"travel") as? CABasicAnimation)
        let start = try XCTUnwrap((glide.fromValue as? NSValue)?.pointValue)
        let end = try XCTUnwrap((glide.toValue as? NSValue)?.pointValue)
        XCTAssertEqual(end.x-start.x,12,accuracy:0.01)
        XCTAssertEqual(glide.duration,0.1,accuracy:0.001)
        cats.forEach { $0.removeFromParentNode() }
        view.drawPoses(dt:0.1)
        XCTAssertTrue(view.subviews.isEmpty)
    }
}
