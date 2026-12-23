import XCTest
import SceneKit
@testable import SnowDesk

final class PortraitRigTests: XCTestCase {
    func testPlantedShoesCancelForwardTravel() throws {
        let rig = PortraitRig(head:SCNNode(),skin:.brown,shirt:.blue)
        let ankle = try XCTUnwrap(rig.root.childNode(withName:"L Ankle",recursively:true))
        for tick in 0...56 {
            let t = Double(tick)/100
            rig.pose(time:t,walk:1,wave:false)
            let p = ankle.simdWorldPosition
            XCTAssertEqual(p.y,0.09,accuracy:0.001)
            XCTAssertEqual(p.x,0.089,accuracy:0.001)
            XCTAssertEqual(p.z+1.12*Float(t),0.3136,accuracy:0.001)
        }
        rig.pose(time:0.78,walk:1,wave:false)
        XCTAssertGreaterThan(ankle.simdWorldPosition.y,0.19)
    }

    func testInspectionAndWave() throws {
        let head = SCNNode(geometry:SCNSphere(radius:0.1))
        head.geometry?.materials = [SCNMaterial()]
        let rig = PortraitRig(head:head,skin:.brown,shirt:.blue)
        let hand = try XCTUnwrap(rig.root.childNode(withName:"R Wrist",recursively:true))
        let rest = hand.simdWorldPosition
        rig.pose(time:1,walk:0,wave:true)
        XCTAssertGreaterThan(hand.simdWorldPosition.y,rest.y+0.5)
        let joint = try XCTUnwrap(hand.childNodes.first { $0.renderingOrder == 101 })
        XCTAssertTrue(joint.isHidden)
        rig.inspect(wireframe:true,bones:true)
        XCTAssertFalse(joint.isHidden)
        XCTAssertEqual(head.geometry?.firstMaterial?.fillMode,.lines)
        rig.inspect(wireframe:false,bones:false)
        XCTAssertTrue(joint.isHidden)
        XCTAssertEqual(head.geometry?.firstMaterial?.fillMode,.fill)
    }

    func testGravityAndLanding() throws {
        let peak = PortraitJump(seconds:0.62)
        XCTAssertEqual(peak.height,0.282528,accuracy:0.0001)
        XCTAssertEqual(PortraitJump(seconds:0.9).height,0)
        XCTAssertGreaterThan(PortraitJump(seconds:1.02).compression,0.1)
        let rig = PortraitRig(head:SCNNode(),skin:.brown,shirt:.blue)
        let ankle = try XCTUnwrap(rig.root.childNode(withName:"L Ankle",recursively:true))
        let shadow = try XCTUnwrap(rig.root.childNode(withName:"Contact shadow",recursively:true))
        for i in 0...150 {
            let t = Double(i)/100
            rig.pose(time:t,walk:0,wave:false,jump:t)
            let h = ankle.simdWorldPosition.y
            XCTAssertGreaterThanOrEqual(h,0.089)
            if i == 62 { XCTAssertGreaterThan(h,0.45); XCTAssertLessThan(shadow.opacity,0.16)
                XCTAssertGreaterThan(shadow.opacity,0.1) }
            if i == 102 { XCTAssertEqual(h,0.09,accuracy:0.001); XCTAssertGreaterThan(shadow.opacity,0.8) }
        }
    }

    func testFabricSettlesAtDifferentFrameRates() {
        for fps in [12,30,60,120] {
            var spring = PortraitSpring()
            for _ in 0..<fps { spring.follow([0.02,0,-0.01],frequency:16,dt:1/Float(fps)) }
            XCTAssertEqual(spring.offset.x,0.02,accuracy:0.0001)
            for _ in 0..<fps { spring.follow(.zero,frequency:16,dt:1/Float(fps)) }
            XCTAssertLessThan(simd_length(spring.offset),0.0001)
        }
    }
    func testDressFollowsTheAdvancingLeg() throws {
        let rig = PortraitRig(head:SCNNode(),skin:.brown,shirt:.blue)
        rig.wearsDress = true
        let mesh = try XCTUnwrap(rig.root.childNode(withName:"Dress",recursively:true))
        XCTAssertFalse(mesh.isHidden)
        let morph = try XCTUnwrap(mesh.morpher)
        // Verify pinned waistband deltas as uploaded to the renderer.
        for target in morph.targets {
            let source = try XCTUnwrap(target.sources(for:.vertex).first)
            source.data.withUnsafeBytes { bytes in
                for i in 0..<72 {
                    for component in 0..<3 {
                        let index = source.dataOffset+i*source.dataStride+component*source.bytesPerComponent
                        XCTAssertEqual(bytes.loadUnaligned(fromByteOffset:index,as:Float.self),0,accuracy:0.00001)
                    }
                }
            }
        }
        rig.pose(time:0,walk:1,wave:false)
        XCTAssertGreaterThan(morph.weight(forTargetAt:4),morph.weight(forTargetAt:3))
        rig.pose(time:0.5,walk:1,wave:false)
        XCTAssertGreaterThan(morph.weight(forTargetAt:3),morph.weight(forTargetAt:4))
    }
}
