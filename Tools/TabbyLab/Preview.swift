import AppKit
import SceneKit
import RealityKit
import QuartzCore
import Combine
final class Timing: NSObject, SCNSceneRendererDelegate, @unchecked Sendable {
    var beats = [Double]()
    let lock = NSLock()
    func beat() {
        lock.lock()
        beats.append(CACurrentMediaTime())
        lock.unlock()
    }
    func renderer(_ renderer: SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) { beat() }
    func finish(_ name: String) {
        lock.lock()
        let times = beats
        lock.unlock()
        guard let last = times.last, let first = times.first, last-first>2 else {
            print("insufficient samples",times.count)
            return
        }
        let warm = times.filter { $0 >= first+2 }
        let dt = zip(warm.dropFirst(),warm).map { ($0.0-$0.1)*1000 }.sorted()
        guard !dt.isEmpty else {return}
        print(name, "callbacks/sec",Double(dt.count)*1000/dt.reduce(0,+),"p95 ms",dt[dt.count*95/100],"max",dt.last!)
        try? JSONEncoder().encode(times).write(to: URL(fileURLWithPath:name+".json"))
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let args = CommandLine.arguments
let reality = args.contains("--reality")
let label = args[1]
let directory = FileManager.default.currentDirectoryPath
let url = URL(fileURLWithPath:directory+"/Saffron.usdz")
let kitten=URL(fileURLWithPath:directory+"/Pip.usdz")
let frame = NSScreen.main!.visibleFrame
let width = args.contains("--large") ? 960.0 : 405.0
let bounds = NSRect(x: 0,y: 0,width:width,height:width*0.35)
let panel = NSPanel(contentRect:bounds,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
panel.isOpaque=false
panel.ignoresMouseEvents=true
panel.backgroundColor = .clear
panel.hasShadow=false
panel.level = .floating
panel.hidesOnDeactivate=false
panel.setFrameOrigin(NSPoint(x:frame.midX-width*0.5,y:frame.minY+8))
let timing = Timing()
var token: Cancellable?
var ar: ARView?
var sc: SCNView?
if reality {
    let view = ARView(frame:bounds)
    ar=view
    view.environment.background = .color(.clear)
    let root = AnchorEntity(world:.zero)
    let model = try Entity.load(contentsOf:url)
    let pip = try Entity.load(contentsOf:kitten)
    model.position.x = -0.36
    pip.position.x = 0.36
    root.addChild(model)
    root.addChild(pip)
    let camera=PerspectiveCamera()
    camera.camera.fieldOfViewInDegrees=26
    camera.look(at:[-0.048,0.208,0],from:[-0.048,0.26,1.235],relativeTo:nil)
    root.addChild(camera)
    let sun=DirectionalLight()
    sun.light.intensity=3000
    sun.look(at:.zero,from:[1,2,1],relativeTo:nil)
    root.addChild(sun)
    view.scene.addAnchor(root)
    func play(_ e:Entity) {
        if let a=e.availableAnimations.first {
            print(e.name)
            e.playAnimation(a.repeat())
        }
        for child in e.children {play(child)}
    }
    play(model);play(pip)
    token=view.scene.subscribe(to:SceneEvents.Update.self) { _ in timing.beat() }
    panel.contentView=view
} else {
    let view=SCNView(frame:bounds)
    sc=view
    let scene=try SCNScene(url:url,options:[.animationImportPolicy:SCNSceneSource.AnimationImportPolicy.playRepeatedly])
    let pip=try SCNScene(url:kitten,options:[.animationImportPolicy:SCNSceneSource.AnimationImportPolicy.playRepeatedly])
    let left=scene.rootNode.childNodes
    for node in left {node.position.x -= 0.36}
    for node in pip.rootNode.childNodes {
        node.position.x += 0.36
        scene.rootNode.addChildNode(node)
    }
    let camera=SCNNode()
    camera.camera=SCNCamera()
    camera.camera!.usesOrthographicProjection=true
    camera.camera!.orthographicScale=0.285
    camera.position=SCNVector3(-0.048,0.212,1.15)
    scene.rootNode.addChildNode(camera)
    view.scene=scene
    view.pointOfView=camera
    view.backgroundColor = .clear
    view.autoenablesDefaultLighting=true
    view.preferredFramesPerSecond=args.contains("--smooth") ? 60 : 30
    view.delegate=timing
    view.isPlaying=true
    view.rendersContinuously=true
    panel.contentView=view
}
func cpuSeconds() -> Double {
    var u=rusage()
    getrusage(RUSAGE_SELF,&u)
    return Double(u.ru_utime.tv_sec+u.ru_stime.tv_sec)+Double(u.ru_utime.tv_usec+u.ru_stime.tv_usec)/1e6
}
var start=0.0, initial=0.0
panel.orderFrontRegardless()
DispatchQueue.main.asyncAfter(deadline:.now()+2) {
    start=CACurrentMediaTime()
    initial=cpuSeconds()
}
func save(_ image:NSImage?,_ path:String){
    guard let bytes=image?.tiffRepresentation, let bitmap=NSBitmapImageRep(data:bytes) else {return}
    try? bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:path))
}
if args.contains("--proof") {
    for (i,t) in [0.28,1.9,3.2,5.48].enumerated() {
        DispatchQueue.main.asyncAfter(deadline:.now()+t) {
            let path=label+String(i)+".png"
            if let ar {ar.snapshot(saveToHDR:false){img in save(img,path)}}
            if let sc {save(sc.snapshot(),path)}
        }
    }
}
DispatchQueue.main.asyncAfter(deadline:.now()+(Double(args[2]) ?? 10)) {
    print("CPU",100*(cpuSeconds()-initial)/(CACurrentMediaTime()-start))
    var usage = rusage_info_v2()
    let result = withUnsafeMutablePointer(to:&usage) { ptr in
        ptr.withMemoryRebound(to:rusage_info_t?.self,capacity:1) {
            proc_pid_rusage(getpid(),RUSAGE_INFO_V2,$0)
        }
    }
    if result == 0 { print("footprint MiB",Double(usage.ri_phys_footprint)/1048576) }
    timing.finish(label)
    panel.orderOut(nil)
    app.terminate(nil)
}
app.run()
