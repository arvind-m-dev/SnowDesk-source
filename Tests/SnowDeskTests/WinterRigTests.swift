import XCTest
import SpriteKit
import SceneKit
@testable import SnowDesk

final class WinterRigTests: XCTestCase {
    private func check(_ rig: WinterRig) throws {
        let skin = try XCTUnwrap(rig.skin.skinner)
        XCTAssertGreaterThanOrEqual(skin.bones.count,10)
        XCTAssertEqual(skin.bones.count,Set(skin.bones.compactMap(\.name)).count)
        XCTAssertEqual(skin.boneWeights.vectorCount,skin.boneIndices.vectorCount)
        XCTAssertGreaterThan(skin.boneWeights.vectorCount,100)
        for bone in skin.bones {
            XCTAssertTrue(bone.simdWorldPosition.x.isFinite && bone.simdWorldPosition.y.isFinite)
        }
    }

    func testBirdWristAndFeet() throws {
        for distant in [true,false] {
            let bird = BirdRig(distant:distant)
            let wrist = try XCTUnwrap(bird.rig.bones.first { $0.name == "wrist.1.0" })
            bird.pose(dt:0.1,time:1,beat:0,spread:0)
            let rest = wrist.simdWorldPosition
            bird.pose(dt:0.1,time:2,beat:1,spread:1)
            XCTAssertGreaterThan(simd_distance(wrist.simdWorldPosition,rest),5)
            try check(bird.rig)
        }
    }

    func testPlantedBlades() throws {
        for kind in RidersEffect.Kind.allCases {
            let rider = RiderRig(kind)
            for tuck: Float in [0,0.5,1] {
                rider.pose(phase:0,effort:1,tuck:tuck,air:0,spin:0)
                try check(rider.rig)
                if kind != .sledder {
                    for boot in rider.rig.bones where boot.name?.hasPrefix("boot.") == true {
                        XCTAssertEqual(boot.simdWorldPosition.y,3.3,accuracy:0.01)
                        XCTAssertEqual(boot.simdWorldTransform.columns.0.y,0,accuracy:0.01)
                    }
                }
            }
        }
    }

    func testRidersFinish() {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:850,height:520),isPrimary:true)
        let riders = RidersEffect(skiers:true,sledders:true,skaters:true,scene:scene)
        scene.updateWindows([VisibleWindow(id:21,rect:CGRect(x:100,y:30,width:500,height:300))],at:0)
        for kind in RidersEffect.Kind.allCases { riders.send(kind,scene:scene) }
        riders.finish()
        var alive = true
        for frame in 0..<600 where alive {
            if frame == 30 { scene.updateWindows([],at:1.5) }
            alive = riders.update(dt:0.05,t:Double(frame)*0.05,in:scene)
        }
        XCTAssertFalse(alive)
    }

    func testWinterPreview() throws {
        guard let path = ProcessInfo.processInfo.environment["SNOWDESK_WINTER_PREVIEW"] else {
            throw XCTSkip("Set SNOWDESK_WINTER_PREVIEW to write a pose sheet")
        }
        _ = NSApplication.shared
        let renderer = SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
        let image = NSImage(size:NSSize(width:900,height:520))
        image.lockFocus()
        NSColor(srgbRed:0.18,green:0.26,blue:0.39,alpha:1).setFill()
        NSRect(x:0,y:0,width:900,height:520).fill()
        func draw(_ stage: WinterStage, _ x: Int, _ y: Int) {
            renderer.scene = stage.scene
            renderer.pointOfView = stage.camera
            let snap = renderer.snapshot(atTime:0,with:CGSize(width:480,height:480),antialiasingMode:.multisampling4X)
            snap.draw(in:CGRect(x:Double(x)*300,y:Double(y)*260,width:300,height:300))
        }
        for (i,kind) in [RidersEffect.Kind.skater,.skier,.sledder].enumerated() {
            let rider = RiderRig(kind)
            rider.pose(phase:1,effort:1,tuck:0.1,air:0,spin:0)
            draw(rider.stage,i,0)
            let stage = WinterStage(side:48,centerY:4)
            let bird = BirdRig(variety:i)
            stage.world.addChildNode(bird.rig.root)
            bird.pose(dt:0.1,time:1,beat:[0,1,-0.65][i],spread:i == 0 ? 0 : 1)
            draw(stage,i,1)
        }
        image.unlockFocus()
        let rep = try XCTUnwrap(NSBitmapImageRep(data:try XCTUnwrap(image.tiffRepresentation)))
        try rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:path))
    }
}
