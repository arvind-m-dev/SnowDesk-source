import XCTest
import SceneKit
@testable import SnowDesk

final class PortraitCaptureTests: XCTestCase {
    func testInterpolationAndLoop() {
        var a = PortraitFrame(), b = PortraitFrame()
        a.joints[.leftWrist] = .zero
        b.joints[.leftWrist] = [1,0,0]
        b.mouth.x = 1
        let clip = PortraitCapture(frames:[a,b],rate:2,bodyCount:2,faceCount:0)
        XCTAssertEqual(clip.sample(0.25).joints[.leftWrist]?.x,0.5)
        XCTAssertEqual(clip.sample(1.25).mouth.x,0.5)
        XCTAssertEqual(clip.sample(0.9).mouth.x,1)
    }

    func testUnreadableClip() async {
        do {
            _ = try await PortraitCapture.read(URL(fileURLWithPath:"/dev/null")) { _ in }
            XCTFail("Expected invalid movie to be rejected")
        } catch {}
    }

    @MainActor func testStudioRecordingControls() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["SNOWDESK_CAPTURE_TEST"], let photo = env["SNOWDESK_PORTRAIT_TEST"] else {
            throw XCTSkip("Real video fixture required")
        }
        _ = NSApplication.shared
        let studio = PortraitStudio { nil }
        let content = try XCTUnwrap(studio.window.contentView)
        content.layoutSubtreeIfNeeded()
        func flatten(_ v:NSView) -> [NSView] { [v]+v.subviews.flatMap(flatten) }
        let views = flatten(content)
        let buttons = views.compactMap { $0 as? NSButton }
        let clear = try XCTUnwrap(buttons.first { $0.title == "Clear Clip" })
        let video = try XCTUnwrap(buttons.first { $0.title == "Import Video…" })
        let mode = try XCTUnwrap(views.compactMap { $0 as? NSSegmentedControl }.first { $0.segmentCount == 5 })
        let scrub = try XCTUnwrap(views.compactMap { $0 as? NSSlider }.first { $0.minValue == 0 })
        let pause = try XCTUnwrap(buttons.first { $0.title == "Pause" })
        XCTAssertFalse(video.isEnabled)
        studio.load(URL(fileURLWithPath:photo))
        for _ in 0..<80 where !video.isEnabled { try await Task.sleep(nanoseconds:100_000_000) }
        XCTAssertTrue(video.isEnabled)
        let url = URL(fileURLWithPath:dir).appendingPathComponent("smile.mp4")
        studio.loadMovie(url)
        video.performClick(nil)
        XCTAssertFalse(clear.isEnabled)
        studio.loadMovie(url)
        for _ in 0..<400 where !clear.isEnabled { try await Task.sleep(nanoseconds:100_000_000) }
        XCTAssertEqual(mode.selectedSegment,4)
        XCTAssertTrue(scrub.isEnabled)
        pause.performClick(nil)
        XCTAssertEqual(pause.title,"Play")
        scrub.doubleValue = 1
        XCTAssertTrue(scrub.sendAction(scrub.action,to:scrub.target))
        clear.performClick(nil)
        XCTAssertFalse(mode.isEnabled(forSegment:4))
        XCTAssertFalse(scrub.isEnabled)
        XCTAssertTrue(video.isEnabled)
    }

    @MainActor func testRecordedMotion() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["SNOWDESK_CAPTURE_TEST"], let photo = env["SNOWDESK_PORTRAIT_TEST"] else {
            throw XCTSkip("Set the capture directory and portrait fixture to render real clips")
        }
        _ = NSApplication.shared
        let face = try PortraitHead(url:URL(fileURLWithPath:photo))
        for name in ["dance","smile","gym"] {
            let url = URL(fileURLWithPath:dir).appendingPathComponent(name+".mp4")
            let clip = try await PortraitCapture.read(url) { _ in }
            print("Tracked",name,clip.frames.count,clip.bodyCount,clip.faceCount)
            XCTAssertGreaterThan(clip.frames.count,25)
            if name == "dance" { XCTAssertGreaterThan(clip.bodyCount,25); XCTAssertGreaterThan(clip.frames.filter { $0.joints[.leftAnkle] != nil }.count,25) }
            if name == "gym" { XCTAssertTrue(clip.frames.allSatisfy { $0.joints[.leftAnkle] == nil }) }
            if name == "smile" { XCTAssertGreaterThan(clip.faceCount,25); XCTAssertEqual(clip.bodyCount,0) }
            let stage = SCNScene()
            let rig = face.rig(style:2)
            rig.wearsDress = true
            stage.rootNode.addChildNode(rig.root)
            FelineModel.illuminate(stage)
            PortraitStudio.addFloor(to:stage)
            stage.background.contents = NSColor(srgbRed:0.13,green:0.17,blue:0.23,alpha:1)
            let camera = SCNNode()
            camera.camera = SCNCamera()
            camera.camera?.usesOrthographicProjection = true
            camera.camera?.projectionDirection = .vertical
            camera.camera?.orthographicScale = name == "smile" ? 0.24 : 1.54
            camera.position = SCNVector3(0,name == "smile" ? 1.64 : 1.55,4)
            camera.look(at:SCNVector3(0,name == "smile" ? 1.64 : 0.95,0))
            stage.rootNode.addChildNode(camera)
            let renderer = SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
            renderer.scene = stage
            renderer.pointOfView = camera
            let left = try XCTUnwrap(rig.root.childNode(withName:"L Wrist",recursively:true))
            let mesh = try XCTUnwrap(rig.root.childNode(withName:"Portrait Surface",recursively:true)?.morpher)
            var heights = [CGFloat](), expressions = [CGFloat]()
            for i in 0..<Int(clip.duration*30) {
                try autoreleasepool {
                    let t = Double(i)/30
                    rig.pose(time:t,walk:0,wave:false,elapsed:1.0/30,capture:clip.sample(t))
                    heights.append(left.worldPosition.y)
                    expressions.append(mesh.weight(forTargetAt:0))
                    for side in ["L","R"] {
                        let ankle = try XCTUnwrap(rig.root.childNode(withName:side+" Ankle",recursively:true))
                        XCTAssertGreaterThanOrEqual(ankle.worldPosition.y,0.089)
                    }
                    let image = renderer.snapshot(atTime:t,with:CGSize(width:480,height:640),antialiasingMode:.multisampling4X)
                    let bitmap = try XCTUnwrap(NSBitmapImageRep(data:try XCTUnwrap(image.tiffRepresentation)))
                    try bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:dir).appendingPathComponent("\(name)-\(i).png"))
                }
            }
            if name == "dance" { XCTAssertGreaterThan(heights.max()!-heights.min()!,0.15) }
            if name == "smile" { XCTAssertGreaterThan(expressions.max()!-expressions.min()!,0.1) }
        }
    }
}
