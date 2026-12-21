import AVFoundation
import Vision
import CoreImage

struct PortraitFrame {
    typealias Joint = VNHumanBodyPose3DObservation.JointName
    typealias Vector = SIMD3<Float>
    var joints = [Joint:Vector]()
    var head = Vector.zero
    var mouth = Vector.zero // jaw opening, smile, brow lift
    var eyes = Vector.zero // left and right eyelid closure, face confidence
    var grip = SIMD2<Float>.zero
    var travel = Vector.zero

    func mix(_ next:Self,_ fraction:Float) -> Self {
        func blend(_ a:Vector,_ b:Vector) -> Vector { a+(b-a)*fraction }
        var result = self
        result.grip = grip+(next.grip-grip)*fraction
        result.head = blend(head,next.head)
        result.mouth = blend(mouth,next.mouth)
        result.eyes = blend(eyes,next.eyes)
        result.travel = blend(travel,next.travel)
        for (key,p) in next.joints { result.joints[key] = blend(joints[key] ?? p,p) }
        return result
    }

    mutating func readBody(_ observation:VNHumanBodyPose3DObservation) {
        // Vision may infer a whole person from a cropped upper body.
        // Keep only chains whose endpoints are inside the actual image.
        for key in observation.availableJointNames {
            guard let uv = try? observation.pointInImage(key), (-0.015...1.015).contains(uv.x),
                  (-0.015...1.015).contains(uv.y) else { continue }
            guard let point = try? observation.recognizedPoint(key) else { continue }
            let p = point.position.columns.3
            let v = Vector(p.x,p.y,p.z)
            if simd_length(v).isFinite { joints[key] = v }
        }
        guard joints[.leftShoulder] != nil, joints[.rightShoulder] != nil else {
            joints.removeAll()
            return
        }
        if joints[.leftAnkle] != nil, joints[.rightAnkle] != nil, let hip = try? observation.pointInImage(.root),
           let foot = try? observation.pointInImage(.leftAnkle),
           let other = try? observation.pointInImage(.rightAnkle),
           let top = try? observation.pointInImage(.topHead) {
            let floor = min(foot.y,other.y)
            travel = Vector(Float(hip.x),Float(floor),Float(top.y-floor))
        }
    }

    mutating func hideLegs() {
        for key:Joint in [.leftKnee,.rightKnee,.leftAnkle,.rightAnkle] { joints.removeValue(forKey:key) }
        travel = .zero
    }

    mutating func readFace(_ observation:VNFaceObservation) {
        guard let marks = observation.landmarks else { return }
        func size(_ region:VNFaceLandmarkRegion2D?) -> CGRect {
            let points = region?.normalizedPoints ?? []
            guard let first = points.first else { return .zero }
            return points.reduce(CGRect(origin:first,size:.zero)) { $0.union(CGRect(origin:$1,size:.zero)) }
        }
        let left = size(marks.leftEye), right = size(marks.rightEye)
        let lips = size(marks.outerLips), inside = size(marks.innerLips)
        let span = abs(left.midX-right.midX)
        guard span > 0.12, lips.width > 0.05 else { return }
        func unit(_ n:CGFloat) -> Float { Float(min(1,max(0,n))) }
        func blink(_ eye:CGRect) -> Float { unit((0.23-eye.height/max(0.001,eye.width))/0.16) }
        let brow = (size(marks.leftEyebrow).midY+size(marks.rightEyebrow).midY-left.midY-right.midY)/(2*span)
        mouth = Vector(unit((inside.height/lips.width-0.025)*3.25),unit((lips.width/span-0.79)*3.2),unit((brow-0.265)*5))
        eyes = Vector(blink(left),blink(right),1)
        head = Vector(-(observation.pitch?.floatValue ?? 0),observation.yaw?.floatValue ?? 0,
                      Float(atan2(right.midY-left.midY,span))*(right.midX > left.midX ? 1 : -1))
    }
}

struct PortraitCapture {
    enum Failure: LocalizedError {
        case unreadable, noPerson
        var errorDescription: String? {
            switch self {
            case .unreadable: return "Couldn’t decode that movie. Try a local MP4 or MOV."
            case .noPerson: return "No clear movement found. Try a well-lit clip of one person facing the camera."
            }
        }
    }
    let frames:[PortraitFrame]
    let rate:Double
    let bodyCount:Int
    let faceCount:Int
    var duration:Double { Double(frames.count)/rate }

    func sample(_ time:Double) -> PortraitFrame {
        let index = max(0,time).truncatingRemainder(dividingBy:duration)*rate
        let i = min(frames.count-1,Int(index))
        return frames[i].mix(frames[min(i+1,frames.count-1)],Float(index-Double(i)))
    }

    static func read(_ url:URL,progress:@escaping (Double)->Void) async throws -> Self {
        let asset = AVURLAsset(url:url)
        guard let track = try await asset.loadTracks(withMediaType:.video).first else { throw Failure.unreadable }
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { throw Failure.unreadable }
        let transform = try await track.load(.preferredTransform)
        let reader = try AVAssetReader(asset:asset)
        let output = AVAssetReaderTrackOutput(track:track,outputSettings:[
            kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw Failure.unreadable }
        reader.add(output)
        guard reader.startReading() else { throw Failure.unreadable }
        defer { reader.cancelReading() }
        let rate = 15.0
        var frames = [PortraitFrame]()
        var bodies = 0, faces = 0
        let context = CIContext(options:[.cacheIntermediates:false,.priorityRequestLow:true])
        let body = VNDetectHumanBodyPose3DRequest()
        let visible = VNDetectHumanBodyPoseRequest()
        let face = VNDetectFaceLandmarksRequest()
        let hands = VNDetectHumanHandPoseRequest()
        // Offline analysis shares the GPU with SceneKit. Prefer throughput
        // over competing with interactive frames for immediate execution.
        for request:VNRequest in [face,body,visible,hands] {
            request.preferBackgroundProcessing = true
        }
        hands.maximumHandCount = 2
        var grip = SIMD2<Float>.zero
        var start:Double?
        while reader.status == .reading {
            try Task.checkCancellation()
            let before = frames.count
            let more = autoreleasepool { () -> Bool in
                guard let sample = output.copyNextSampleBuffer() else { return false }
                let pts = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                guard pts.isFinite else { return true }
                if start == nil { start = pts }
                let time = pts-(start ?? pts)
                guard time+0.0001 >= Double(frames.count)/rate,
                      let pixels = CMSampleBufferGetImageBuffer(sample) else { return true }
                let upright = CIImage(cvPixelBuffer:pixels).transformed(by:transform)
                let scale = min(1,768/max(upright.extent.width,upright.extent.height))
                let small = upright.transformed(by:CGAffineTransform(scaleX:scale,y:scale))
                guard let image = context.createCGImage(small,from:small.extent) else { return true }
                let handler = VNImageRequestHandler(cgImage:image)
                var frame = PortraitFrame()
                var closeUp = false
                if (try? handler.perform([face])) != nil, let results = face.results, results.count == 1 {
                    closeUp = results[0].boundingBox.height > 0.34
                    frame.readFace(results[0])
                    if frame.eyes.z > 0 { faces += 1 }
                }
                if !closeUp, (try? handler.perform([body])) != nil, let result = body.results?.first {
                    frame.readBody(result)
                    let detected = (try? handler.perform([visible])) != nil ? visible.results?.first : nil
                    if frames.count % 4 == 0, let detected,
                       (try? handler.perform([hands])) != nil {
                        grip = .zero
                        for hand in hands.results ?? [] {
                            guard let wrist = try? hand.recognizedPoint(.wrist),
                                  let base = try? hand.recognizedPoint(.middleMCP),
                                  let tip = try? hand.recognizedPoint(.middleTip),
                                  min(wrist.confidence,base.confidence,tip.confidence) > 0.4 else { continue }
                            func distance(_ point:VNRecognizedPoint) -> Float {
                                hypot(Float(point.x-wrist.x)*Float(image.width),Float(point.y-wrist.y)*Float(image.height))
                            }
                            let wrists:[VNHumanBodyPoseObservation.JointName] = [.leftWrist,.rightWrist]
                            let distances = wrists.map { key -> Float in
                                guard let joint = try? detected.recognizedPoint(key), joint.confidence > 0.32 else { return .infinity }
                                return distance(joint)
                            }
                            let side = distances[0] < distances[1] ? 0 : 1
                            if distance(base) > 7 && distances[side] < Float(image.height)*0.09 {
                                grip[side] = min(1,max(0,(1.85-distance(tip)/distance(base))/0.9))
                            }
                        }
                    }
                    frame.grip = grip
                    let legKeys:[VNHumanBodyPoseObservation.JointName] = [.leftKnee,.rightKnee,.leftAnkle,.rightAnkle]
                    let supported = legKeys.allSatisfy { key in
                        guard let point = try? detected?.recognizedPoint(key) else { return false }
                        return point.confidence > 0.32 && point.location.y > 0.018
                    }
                    if !supported || frame.travel.z < 0.24 || frame.travel.z > 1.02 {
                        frame.hideLegs()
                    }
                }
                if !frame.joints.isEmpty { bodies += 1 }
                // Preserve elapsed time even when a source has a low or variable frame rate.
                if let last = frames.last {
                    while Double(frames.count+1)/rate <= min(time,duration) { frames.append(last) }
                }
                frames.append(frame)
                if frames.count % 5 == 1 { progress(min(1,time/duration)) }
                return true
            }
            if !more { break }
            // Leave a gap between Vision batches for interactive GPU work.
            if frames.count != before { try await Task.sleep(nanoseconds:3_000_000) }
            else { await Task.yield() }
        }
        guard reader.status != .failed else { throw Failure.unreadable }
        guard max(bodies,faces) >= 2 else { throw Failure.noPerson }
        // A few isolated detections on an upper-body recording should not
        // momentarily enable the legs. Use a stable support level for jumps.
        let supportedFrames = frames.filter { $0.travel.z > 0.25 }
        if supportedFrames.count*3 < frames.count {
            for i in frames.indices { frames[i].hideLegs() }
        }
        let reference = frames.first { $0.travel.z > 0.25 }?.travel
        let faceSamples = frames.filter { $0.eyes.z > 0 }
        let widths = faceSamples.map { $0.mouth.y }.sorted()
        let low = widths.isEmpty ? 0 : widths[widths.count/10]
        let high = widths.isEmpty ? 1 : widths[widths.count*9/10]
        var previous = PortraitFrame()
        var misses = 0
        for i in frames.indices {
            var f = frames[i]
            if high-low > 0.14 && f.eyes.z > 0 {
                f.mouth.y = max(0,min(1,(f.mouth.y-low)/(high-low)))
            }
            if f.joints.isEmpty {
                misses += 1
                if misses < 5 { f.joints = previous.joints; f.travel = previous.travel }
            }
            else if let origin = reference, f.travel.z > 0.25 {
                let shift = (f.travel-origin)*(1.75/origin.z)
                f.travel = SIMD3(min(0.32,max(-0.32,shift.x)),min(0.42,max(0,shift.y-0.025)),0)
            } else { f.travel = .zero }
            if !frames[i].joints.isEmpty { misses = 0 }
            if f.eyes.z == 0 { f.head = previous.head; f.mouth = previous.mouth*0.75 }
            if i > 0 {
                let eyes = f.eyes, present = f.joints
                f = previous.mix(f,0.64)
                f.eyes.z = eyes.z
                f.eyes.x = max(eyes.x,f.eyes.x)
                f.eyes.y = max(eyes.y,f.eyes.y)
                f.joints = f.joints.filter { present[$0.key] != nil }
            }
            frames[i] = f
            previous = f
        }
        return Self(frames:frames,rate:rate,bodyCount:bodies,faceCount:faces)
    }
}
