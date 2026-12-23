import XCTest
import AppKit
import Metal
@testable import SnowDesk

final class ChaseVerificationTests: XCTestCase {
    func testInsetBrowserTabUsesNoManufacturedCorner() throws {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:960,height:640),isPrimary:true)
        let parent = VisibleWindow(id:5,rect:CGRect(x:0,y:0,width:960,height:610))
        let first = VisibleWindow(id:81,rect:CGRect(x:118,y:514,width:182,height:30),tabOwner:5)
        scene.safeTop = 30
        scene.updateWindows([first,parent],at:1)
        let route = CatRoutes.path(in:scene,from:CGPoint(x:110,y:0),on:nil,unit:24,
                                   confidence:0.7,dock:false,near:CGPoint(x:136,y:544),occupied:[])
        XCTAssertEqual(route.map(\.id),[81])
        scene.updateWindows([parent],at:2)
        XCTAssertNil(route.last?.point(scene))
    }

    @MainActor func testFastDropStillGlidesAtLowFrameRates() {
        for fps in [6.0,8,10,15,30] {
            let limit = CatMotionView.travelLimit(unit:16,dt:1/fps)
            XCTAssertGreaterThan(limit,1500/fps)
            XCTAssertLessThan(limit,400)
        }
    }

    @MainActor func testLocalMotionTransfersToSharedScene() throws {
        _ = NSApplication.shared
        let stage = AnimalStage(size:CGSize(width:800,height:600))
        let queue = try XCTUnwrap(MTLCreateSystemDefaultDevice()?.makeCommandQueue())
        let view = CatMotionView(frame:CGRect(x:0,y:0,width:800,height:600),shared:stage.actors,queue:queue)
        let cat = stage.camera.clone()
        cat.camera = nil
        cat.simdPosition = .zero
        view.add(cat)
        let position = V3(245,160,0)
        XCTAssertTrue(view.moveViewport(cat,to:position))
        view.drawPoses(dt:0.1)
        XCTAssertEqual(cat.simdPosition,.zero)
        view.add(cat.clone())
        view.add(cat.clone())
        XCTAssertEqual(cat.simdPosition,position)
        XCTAssertFalse(view.moveViewport(cat,to:.zero))
    }

    func testLowRateGallopSamplesFullDistanceBeforeIK() {
        let start = FelineMotion(activity:.run,stride:6.0,time:3,pace:10.8)
        var end = start
        end.time += 1.0/6
        let turns: Float = 10.8/6/2.68
        end.stride += turns*2 * .pi
        for i in 0...5 {
            let fraction = Float(i)/5
            let pose = end.sampled(from:start,fraction:fraction)
            let covered = (pose.stride-start.stride)*2.68/(2 * .pi)
            XCTAssertEqual(covered,1.8*fraction,accuracy:0.0001)
            XCTAssertEqual(pose.time,3+fraction/6,accuracy:0.0001)
        }
        XCTAssertTrue(end.needsInBetweenPoses)
        XCTAssertFalse(FelineMotion(activity:.nap).needsInBetweenPoses)
    }

    func testStrideDoesNotDriftWhenDrawAndSimulationClocksDiffer() {
        var segment = PoseSegment()
        let initial = FelineMotion(activity:.run,stride:0)
        for i in 0..<40 {
            let t = Double(i)/6
            segment.advance(to:FelineMotion(activity:.run,stride:Float(i+1)),
                            from:i == 0 ? initial : nil,at:t,duration:1.0/6)
            XCTAssertEqual(segment.sample(at:t+0.05).stride,Float(i)+0.3,accuracy:0.0001)
            XCTAssertEqual(segment.sample(at:t+0.12).stride,Float(i)+0.72,accuracy:0.0001)
        }
        XCTAssertEqual(segment.sample(at:10).stride,40)
    }

    func testWalkingPawMatchesGroundVelocityAtContact() {
        let h:Float = 0.001
        for front in [true,false] {
            func paw(_ phase: Float) -> V3 { FelineMotion.walkingPaw(phase:phase,front:front) }
            for (a,b) in [(paw(0.606),paw(0.606+h)),(paw(1-h),paw(0))] {
                XCTAssertEqual((b.x-a.x)/h,-1.04,accuracy:0.004)
                XCTAssertEqual((b.y-a.y)/h,0,accuracy:0.012)
            }
            XCTAssertGreaterThan(paw(0.8).y,0.11)
        }
    }

    func testSupplementaryDrawsBackOffAndRecover() {
        var budget = PoseBudget()
        let base = budget.interval(wall:1,cpu:0,rate:15)
        let busy = budget.interval(wall:1.07,cpu:0.012,rate:15)
        XCTAssertGreaterThan(busy,base)
        XCTAssertLessThanOrEqual(budget.interval(wall:1.15,cpu:0.045,rate:12),0.125)
        XCTAssertEqual(budget.interval(wall:2,cpu:0.045,rate:15),base)
    }

    func testLayoutChangeReservesHeadroomThenRestoresCadence() {
        var budget = PoseBudget()
        for i in 0...8 {
            _ = budget.interval(wall:Double(i)*0.1,cpu:Double(i)*0.003,rate:20,surfaces:1)
        }
        XCTAssertEqual(budget.interval(wall:0.9,cpu:0.027,rate:20,surfaces:1),1.0/20)
        XCTAssertEqual(budget.interval(wall:1,cpu:0.030,rate:20,surfaces:4),1.0/12)
        for i in 1...7 {
            _ = budget.interval(wall:1+Double(i)*0.1,cpu:0.03+Double(i)*0.003,rate:20,surfaces:4)
        }
        XCTAssertEqual(budget.interval(wall:1.8,cpu:0.054,rate:20,surfaces:4),1.0/20)
    }

    func testSlowStepKeepsStancePawPlanted() throws {
        let cat = FelineModel(festive:false)
        let leg = try XCTUnwrap(cat.legs.first(where:{ $0.front && $0.side > 0 }))
        for speed: Float in [0.32,0.95,1.45,2.12] {
            let length = FelineMotion.strideLength(pace:speed)
            for phase: Float in [0.04,0.24,0.55] {
                cat.pose(FelineMotion(activity:.walk,stride:phase*2 * .pi,pace:speed))
                let foot = cat.body.simdConvertPosition(.zero,from:leg.paw)
                XCTAssertEqual(foot.x+phase*length,0.452+0.303*length,accuracy:0.012)
                XCTAssertEqual(foot.y,0.082,accuracy:0.012)
            }
        }
    }

    func testGravityAndContactOrder() throws {
        for height: CGFloat in [-760,-90,0,85,370] {
            let flight = CatFlight(height:height,clearance:28)
            let end = flight.launchSpeed*flight.duration-CatFlight.gravity*flight.duration*flight.duration/2
            XCTAssertEqual(end,height,accuracy:0.001)
            XCTAssertEqual(flight.velocity(1),-flight.descentSpeed,accuracy:0.001)
            XCTAssertEqual(flight.offset(0.5)+height/2,
                           flight.launchSpeed*flight.duration/2-CatFlight.gravity*flight.duration*flight.duration/8,accuracy:0.001)
        }
        let drop = CatFlight(height:-300,clearance:0)
        XCTAssertEqual(drop.launchSpeed,0)
        let early = FelineMotion.compression(0.12,impact:1)
        XCTAssertGreaterThan(early.front,0)
        XCTAssertEqual(early.rear,0)
        XCTAssertGreaterThan(FelineMotion.compression(0.55,impact:1).rear,
                             FelineMotion.compression(0.55,impact:0.2).rear)
        let model = FelineModel(festive:false)
        model.pose(FelineMotion(activity:.land,progress:0,speed:0.8))
        for leg in model.legs {
            let y = model.body.simdConvertPosition(.zero,from:leg.paw).y
            XCTAssertEqual(y,leg.front ? 0.082 : 0.222,accuracy:0.01)
        }
        model.pose(FelineMotion(activity:.land,progress:0.4,speed:0.8))
        for leg in model.legs {
            XCTAssertEqual(model.body.simdConvertPosition(.zero,from:leg.paw).y,0.082,accuracy:0.01)
        }
    }

    func testBurstBackoffAndWake() {
        var budget = FrameBudget()
        _ = budget.sample(wall:1,cpu:0,mode:.balanced)
        XCTAssertEqual(budget.sample(wall:1.25,cpu:0.032,mode:.balanced),6)
        XCTAssertEqual(budget.poseRate,12)
        for i in 1...8 {
            XCTAssertEqual(budget.sample(wall:1.25+Double(i)*0.25,cpu:0.032+Double(i)*0.006,mode:.balanced),6)
        }
        XCTAssertEqual(budget.sample(wall:3.75,cpu:0.092,mode:.balanced),8)
        XCTAssertEqual(budget.poseRate,20)
        budget.reset()
        XCTAssertEqual(budget.sample(wall:200,cpu:3,mode:.balanced),6)
        XCTAssertEqual(budget.sample(wall:201,cpu:3.02,mode:.smooth),60)
    }

    func testBalancedReducesSimulationCostBeforeTenPercent() {
        var budget = FrameBudget()
        let initial = budget.sample(wall:10,cpu:0,mode:.balanced)
        let slowed = budget.sample(wall:12,cpu:0.18,mode:.balanced)
        XCTAssertLessThan(slowed,initial)
        let busy = budget.sample(wall:14,cpu:0.54,mode:.balanced)
        XCTAssertLessThan(busy,slowed)
        XCTAssertGreaterThanOrEqual(busy,6)
        // A pause or wake should discard the old sampling interval.
        budget.reset()
        XCTAssertEqual(budget.sample(wall:60,cpu:2,mode:.balanced),busy)
        for i in 1...6 {
            _ = budget.sample(wall:60+Double(i)*2,cpu:2+Double(i)*0.06,mode:.balanced)
        }
        XCTAssertGreaterThan(budget.fps,busy)
        budget.reset()
        XCTAssertLessThanOrEqual(budget.fps,8)
    }
}
