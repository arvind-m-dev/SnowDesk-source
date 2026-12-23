import XCTest
import AppKit
import SpriteKit
@testable import SnowDesk

final class PortalTests: XCTestCase {
    func testChaseClockRecoversFromDroppedFrames() {
        for hz: CGFloat in [12,20,30,60] {
            var clock = CatVisitors.ChaseClock()
            let dt = 1/hz
            var elapsed: CGFloat = 0
            for _ in 0..<120 { elapsed += clock.advance(dt) }
            XCTAssertEqual(elapsed,120*dt,accuracy:0.001)
            let delayed = clock.advance(0.20)
            XCTAssertLessThanOrEqual(delayed,max(1.0/30,dt*1.5)+0.001)
            elapsed += delayed
            for _ in 0..<120 {
                let step = clock.advance(dt)
                XCTAssertLessThanOrEqual(step,dt*1.121)
                elapsed += step
            }
            XCTAssertEqual(elapsed,240*dt+0.20,accuracy:0.001)
        }
    }

    func testIndependentTimerAndNewStylesAcrossVisits() throws {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:1100,height:720),isPrimary:true)
        let cats = [false,true].map { CatTraversal(scene,profile:PetRegistry.shared.cats(kittens:$0)[0]) }
        let visits = scene.visitors
        cats.forEach { scene.add($0) }
        defer { visits.stop(); cats.forEach { $0.detach() } }
        func ready(_ i: Int) {
            let cat = cats[i]
            cat.drag(to:CGPoint(x:300+i*500,y:10),in:scene)
            cat.release(in:scene)
            for _ in 0..<120 where !cat.canChaseBall { _ = cat.update(dt:0.04,t:0,in:scene) }
            XCTAssertTrue(cat.canChaseBall)
        }
        var history: [[CatVisitors.Style]] = []
        var lastLeader: Int?
        var intervals: [Int] = []
        for _ in 0..<20 {
            ready(0)
            ready(1)
            let interval = visits.mouseWait
            XCTAssertTrue((300...1800).contains(interval))
            intervals.append(Int(interval))
            visits.appear(.bird,near:cats[0],in:scene)
            visits.tick(1,in:scene)
            visits.stop()
            XCTAssertEqual(visits.mouseWait,interval-1,accuracy:0.001)
            ready(0)
            visits.tick(interval-3,in:scene)
            XCTAssertNotEqual(visits.kind,.mouse)
            visits.stop()
            ready(0)
            cats[1].drag(to:CGPoint(x:800,y:42),in:scene)
            visits.tick(2,in:scene)
            XCTAssertNil(visits.kind)
            XCTAssertEqual(visits.mouseWait,0)
            ready(1)
            visits.tick(1.6,in:scene)
            XCTAssertEqual(visits.kind,.mouse)
            let node = try XCTUnwrap(scene.children.last)
            let styles = try cats.map { try XCTUnwrap(visits.pursuit(for:$0,target:node)).style }
            XCTAssertNotEqual(styles[0],styles[1])
            for previous in history.suffix(5) {
                for i in cats.indices { XCTAssertNotEqual(previous[i],styles[i]) }
            }
            history.append(styles)
            let leader = try XCTUnwrap(visits.pursuit(for:cats[0],target:node)).intercept ? 1 : 0
            XCTAssertNotEqual(leader,lastLeader)
            lastLeader = leader
            for _ in 0..<27 { visits.tick(1.0/30,in:scene) }
            XCTAssertFalse(try XCTUnwrap(visits.pursuit(for:cats[leader],target:node)).entering)
            XCTAssertTrue(try XCTUnwrap(visits.pursuit(for:cats[1-leader],target:node)).entering)
            visits.stop()
        }
        XCTAssertGreaterThan(Set(intervals).count,1)
        print("Portal intervals (seconds)",intervals)
    }

    func testEntrySwapExitAndCleanup() throws {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:1100,height:720),isPrimary:true)
        let cats = [false,true].map { CatTraversal(scene,profile:PetRegistry.shared.cats(kittens:$0)[0]) }
        defer { scene.visitors.stop(); cats.forEach { $0.detach() } }
        for (i,cat) in cats.enumerated() {
            scene.add(cat)
            cat.drag(to:CGPoint(x:280+i*500,y:10),in:scene)
            cat.release(in:scene)
            for _ in 0..<120 where !cat.canChaseBall { _ = cat.update(dt:0.04,t:0,in:scene) }
        }
        scene.visitors.appear(.mouse,near:cats[0],in:scene)
        let entry = try XCTUnwrap(scene.childNode(withName:"Mouse portal"))
        let iris = try XCTUnwrap(entry.childNode(withName:"Portal iris"))
        var previousScale: CGFloat = 0
        var transitions = 0
        let mouse = try XCTUnwrap(scene.children.last)
        XCTAssertEqual(mouse.alpha,0)
        var initialRole: Bool?
        var swapped = false, escaped = false
        var moved = [false,false]
        var previous = mouse.position.x
        let dt: CGFloat = 1.0/30
        for i in 1...750 {
            scene.visitors.tick(dt,in:scene)
            guard scene.visitors.kind != nil else { break }
            XCTAssertEqual(mouse.position.y,0)
            XCTAssertLessThan(abs(mouse.position.x-previous),13)
            previous = mouse.position.x
            XCTAssertTrue((0...1100).contains(mouse.position.x))
            for (index,cat) in cats.enumerated() {
                _ = cat.update(dt:dt,t:Double(i)/30,in:scene)
                XCTAssertEqual(cat.mode,.stalk)
                if abs(cat.position.x-CGFloat(280+index*500)) > 30 { moved[index] = true }
            }
            let a = try XCTUnwrap(scene.visitors.pursuit(for:cats[0],target:mouse))
            let b = try XCTUnwrap(scene.visitors.pursuit(for:cats[1],target:mouse))
            XCTAssertNotEqual(a.intercept,b.intercept)
            let scale: CGFloat = entry.parent == nil ? 0 : iris.yScale
            XCTAssertLessThan(abs(scale-previousScale),0.095)
            if scale == 1 && previousScale < 1 { transitions += 1 }
            if scale == 0 && previousScale > 0 { transitions += 1 }
            previousScale = scale
            if i == 30 { XCTAssertGreaterThan(entry.alpha,0.9); XCTAssertEqual(mouse.alpha,1) }
            if i == 24, let path = ProcessInfo.processInfo.environment["SNOWDESK_PORTAL_PREVIEW"] {
                let view = SKView(frame:CGRect(x:0,y:0,width:480,height:320))
                let preview = SKNode()
                let backdrop = SKSpriteNode(color:rgb(0.08,0.11,0.16),size:view.frame.size)
                preview.addChild(backdrop)
                let ring = try XCTUnwrap(entry.copy() as? SKNode)
                ring.position = CGPoint(x:0,y:-110)
                ring.setScale(3)
                preview.addChild(ring)
                let image = try XCTUnwrap(view.texture(from:preview,crop:backdrop.frame)).cgImage()
                try NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])?
                    .write(to:URL(fileURLWithPath:path))
            }
            if i == 90 { XCTAssertNil(entry.parent); XCTAssertNil(scene.childNode(withName:"Mouse portal")) }
            if initialRole == nil { initialRole = a.intercept }
            if a.intercept != initialRole { swapped = true }
            if a.leaving, let exit = scene.childNode(withName:"Mouse portal"), exit === entry, mouse.alpha == 0 {
                XCTAssertEqual(mouse.position.x,exit.position.x,accuracy:0.1)
                escaped = true
            }
        }
        XCTAssertEqual(moved,[true,true])
        XCTAssertEqual(transitions,4)
        XCTAssertTrue(swapped && escaped)
        XCTAssertNil(mouse.parent)
        XCTAssertNil(scene.childNode(withName:"Mouse portal"))
        XCTAssertNil(scene.visitors.kind)
        for cat in cats {
            _ = cat.update(dt:0.1,t:26,in:scene)
            XCTAssertNotEqual(cat.mode,.stalk)
        }
    }
}
