import XCTest
import SpriteKit
@testable import SnowDesk

final class FlightTests: XCTestCase {
    func testFlightAndLandingAgreeAcrossFrameRates() {
        func sample(_ fps: Int) -> (CGPoint,CGPoint) {
            let dt = 1/CGFloat(fps)
            var position = CGPoint(x:10,y:40)
            var velocity = CGVector(dx:-15,dy:8)
            for _ in 0..<fps {
                FlightMotion.steer(&position,&velocity,toward:CGVector(dx:90,dy:25),response:4,dt:dt)
            }
            let cruise = position
            let goal = CGPoint(x:100,y:20)
            for _ in 0..<fps {
                let before = position
                FlightMotion.approach(&position,&velocity,goal:goal,dt:dt)
                XCTAssertTrue((before.x...goal.x).contains(position.x))
                XCTAssertTrue((goal.y...before.y).contains(position.y))
            }
            XCTAssertLessThan(hypot(position.x-goal.x,position.y-goal.y),0.9)
            return (cruise,position)
        }
        let baseline = sample(60)
        for fps in [6,12,15,30,120] {
            let path = sample(fps)
            XCTAssertEqual(path.0.x,baseline.0.x,accuracy:0.001)
            XCTAssertEqual(path.0.y,baseline.0.y,accuracy:0.001)
            XCTAssertEqual(path.1.x,baseline.1.x,accuracy:0.001)
            XCTAssertEqual(path.1.y,baseline.1.y,accuracy:0.001)
        }
    }

    func testFastDiveCannotPassThroughPerch() {
        var position = CGPoint(x:45,y:105)
        var velocity = CGVector(dx:180,dy:-360)
        FlightMotion.approach(&position,&velocity,goal:CGPoint(x:50,y:100),dt:0.2)
        XCTAssertGreaterThan(position.y,100)
        XCTAssertLessThan(position.x,50)
    }

    func testHopTravelsAlongLedgeAndEndsWithFeetOnIt() {
        var hop = FlightMotion.Hop(start:90,end:76)
        XCTAssertEqual(hop.x,90)
        XCTAssertEqual(hop.lift,0)
        hop.elapsed = 0.14
        XCTAssertEqual(hop.x,83,accuracy:0.001)
        XCTAssertEqual(hop.lift,6,accuracy:0.001)
        hop.elapsed = 0.32
        XCTAssertEqual(hop.x,76)
        XCTAssertEqual(hop.lift,0)
    }
}
