import XCTest
import SceneKit
import SpriteKit
@testable import SnowDesk

final class CatLifeTests: XCTestCase {
    func testMoodAndPreferences() {
        let p = PetProfile(id:"test",displayName:"Test",species:"cat",
                           personality:["confidence":0.8,"digging":1,"sociability":0.7])
        var life = CatLife(p)
        XCTAssertEqual(life.favourite,.digging)
        XCTAssertEqual(life.confidence,0.8)
        let usual = life.weight(.climbing)
        life.react(.wary,at:3,duration:5)
        life.update(time:6,fatigue:1,energy:1)
        XCTAssertLessThan(life.weight(.climbing),usual)
        life.update(time:9,fatigue:1,energy:1)
        XCTAssertEqual(life.mood,.sleepy)
    }

    func testBudgetBacksOffAndRecovers() {
        var budget = FrameBudget()
        var t: Double = 0, cpu: Double = 0
        func sample(_ usage: Double) -> Int {
            t += 3
            cpu += 3*usage
            return budget.sample(wall:t,cpu:cpu,mode:.balanced)
        }
        let first = sample(0)
        let low = sample(0.25)
        XCTAssertLessThan(low,first)
        for _ in 0..<5 { _ = sample(0.04) }
        XCTAssertGreaterThan(sample(0.04),low)
        XCTAssertEqual(budget.sample(wall:t,cpu:cpu,mode:.smooth),60)
    }

    func testRouteUsesOnlyRealTabsAsIntermediateSteps() {
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:800,height:600),isPrimary:true)
        let host = VisibleWindow(id:50,rect:CGRect(x:15,y:0,width:725,height:400))
        let dock = VisibleWindow(id:DesktopSurfaces.dockID,rect:CGRect(x:80,y:0,width:190,height:55))
        let low = VisibleWindow(id:51,rect:CGRect(x:110,y:43,width:135,height:30),tabOwner:50)
        let mid = VisibleWindow(id:52,rect:CGRect(x:295,y:134,width:115,height:30),tabOwner:50)
        let upper = VisibleWindow(id:53,rect:CGRect(x:455,y:228,width:180,height:30),tabOwner:50)
        func path() -> [CatShelf] {
            CatRoutes.path(in:scene,from:CGPoint(x:124,y:0),on:nil,unit:20,confidence:0.75,
                           dock:false,near:CGPoint(x:490,y:258),occupied:[])
        }
        scene.updateWindows([low,mid,upper,dock,host],at:1)
        let route = path()
        XCTAssertEqual(route.map(\.id),[low.id,mid.id,upper.id])
        scene.updateWindows([low,upper,dock,host],at:2)
        XCTAssertNil(route.first(where:{ $0.id == mid.id })?.point(scene))
        XCTAssertTrue(path().isEmpty)
    }

    func testPairedActivitiesAndInterruption() {
        _ = NSApplication.shared
        for kind in CatVisit.Kind.allCases {
            let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:800,height:600),isPrimary:true)
            let cats = PetRegistry.shared.cats(kittens:true).prefix(2).map { CatTraversal(scene,profile:$0) }
            for (i,cat) in cats.enumerated() {
                scene.add(cat)
                cat.drag(to:CGPoint(x:240+120*i,y:8),in:scene)
                cat.release(in:scene)
                for _ in 0..<80 where cat.mode != .rest { _ = cat.update(dt:0.04,t:0,in:scene) }
            }
            XCTAssertTrue(cats[0].startVisit(kind,in:scene))
            for i in 0..<45 {
                for cat in cats { _ = cat.update(dt:0.05,t:Double(i)*0.05,in:scene) }
            }
            XCTAssertTrue(cats.allSatisfy { $0.mode == .social })
            XCTAssertLessThan(abs(cats[0].position.x-cats[1].position.x),40)
            if kind == .wrestle || kind == .wash {
                cats[1].drag(to:CGPoint(x:400,y:120),in:scene)
            } else {
                cats[1].detach()
            }
            XCTAssertEqual(cats[0].mode,.rest)
            _ = cats[0].update(dt:0.2,t:3,in:scene)
            XCTAssertEqual(cats[0].mode,.rest)
            cats.forEach { $0.detach() }
            XCTAssertTrue(scene.animalStage.actors.childNodes.isEmpty)
        }
    }

    func testPoseSheet() throws {
        guard let path = ProcessInfo.processInfo.environment["SNOWDESK_CAT_PREVIEW"] else {
            throw XCTSkip("Set SNOWDESK_CAT_PREVIEW to render poses")
        }
        _ = NSApplication.shared
        let renderer = SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
        let image = NSImage(size:CGSize(width:960,height:460))
        image.lockFocus()
        NSColor(srgbRed:0.20,green:0.29,blue:0.41,alpha:1).setFill()
        NSRect(x:0,y:0,width:960,height:460).fill()
        for (index,activity) in [FelineMotion.Activity.walk,.run,.climb,.land,.wrestle,.lick,.nuzzle,.nap].enumerated() {
            let scene = AnimalStage(size:CGSize(width:240,height:230))
            let p = PetRegistry.shared.cats(kittens:true)[index%3]
            let cat = FelineModel(festive:index == 2,id:p.id)
            cat.black.diffuse.contents = p.fur
            cat.coat.diffuse.contents = p.fur.blended(withFraction:0.12,of:.white)
            cat.stripe.diffuse.contents = p.fur.blended(withFraction:0.38,of:.black)
            let node = scene.actors.part(at:V3(135,34,0))
            node.simdScale = V3(repeating:68)
            node.addChildNode(cat.body)
            cat.pose(FelineMotion(activity:activity,age:0.8,stride:2.6,progress:0.48,speed:0.75,time:1.9))
            renderer.scene = scene.scene
            renderer.pointOfView = scene.camera
            let snap = renderer.snapshot(atTime:0,with:CGSize(width:480,height:460),antialiasingMode:.multisampling4X)
            snap.draw(in:NSRect(x:(index%4)*240,y:(1-index/4)*230,width:240,height:230))
        }
        image.unlockFocus()
        let rep = try XCTUnwrap(NSBitmapImageRep(data:try XCTUnwrap(image.tiffRepresentation)))
        try rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:path))
    }
}
