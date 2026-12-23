import SceneKit
import AppKit

/// Opt-in instrumentation for a separate developer preview. No frame data
/// or media paths are saved. Render callbacks measure submissions, not vsync.
final class PortraitProfile: NSObject, SCNSceneRendererDelegate {
    private let lock = NSLock()
    private var rendered = [Double]()
    private var ticks = [Double]()
    func recordAnimation(at time:Double) {
        if start > 0 { ticks.append(time) }
    }
    private var latency = [Double]()
    private var probe: DispatchSourceTimer?
    private var start = 0.0, cpu = 0.0
    private var rss: UInt64 = 0
    func renderer(_ renderer: SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) {
        lock.lock()
        rendered.append(CACurrentMediaTime())
        lock.unlock()
    }
    func begin(view:SCNView,studio:PortraitStudio) {
        view.delegate = self
        DispatchQueue.main.asyncAfter(deadline:.now()+2) { [self] in
            start = CACurrentMediaTime()
            cpu = FrameBudget.processSeconds()
            let source = DispatchSource.makeTimerSource(queue:.global(qos:.userInitiated))
            source.schedule(deadline:.now(),repeating:.milliseconds(20))
            source.setEventHandler { [weak self] in
                let sent = CACurrentMediaTime()
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.latency.append((CACurrentMediaTime()-sent)*1000)
                    if self.latency.count % 10 == 1 {
                        var info = mach_task_basic_info()
                        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue:info)/4)
                        let code = withUnsafeMutablePointer(to:&info) {
                            $0.withMemoryRebound(to:integer_t.self,capacity:Int(count)) {
                                task_info(mach_task_self_,task_flavor_t(MACH_TASK_BASIC_INFO),$0,&count)
                            }
                        }
                        if code == KERN_SUCCESS { self.rss = max(self.rss,info.resident_size) }
                    }
                }
            }
            probe = source
            source.resume()
            if let path = ProcessInfo.processInfo.environment["SNOWDESK_PROFILE_MOVIE"] {
                studio.loadMovie(URL(fileURLWithPath:path))
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+12) { self.finish() }
        }
    }
    private func finish() {
        probe?.cancel()
        let duration = CACurrentMediaTime()-start
        let usage = (FrameBudget.processSeconds()-cpu)*100/duration
        lock.lock()
        let times = rendered.filter { $0 >= start }
        lock.unlock()
        let intervals = zip(times.dropFirst(),times).map { ($0-$1)*1000 }.sorted()
        func percentile(_ list:[Double],_ p:Double) -> Double {
            list.isEmpty ? -1 : list[Int(Double(list.count-1)*p)]
        }
        let delays = latency.sorted()
        let report = String(format:"renderHz=%.1f p95FrameMs=%.1f over50ms=%d p95QueueMs=%.2f maxQueueMs=%.2f CPU=%.1f peakRSSMiB=%.1f",
            Double(times.count)/duration,percentile(intervals,0.95),intervals.filter{$0>50}.count,
            percentile(delays,0.95),delays.last ?? -1,usage,Double(rss)/1048576)
        let gaps = zip(ticks.dropFirst(),ticks).map { ($0-$1)*1000 }.sorted()
        let motion = String(format:" tickHz=%.1f maxTickMs=%.2f maxFrameMs=%.2f",
            Double(ticks.count)/duration,gaps.last ?? 0,intervals.last ?? 0)
        FileHandle.standardError.write(Data(("PROFILE "+report+motion+"\n").utf8))
        NSApp.terminate(nil)
    }
}
