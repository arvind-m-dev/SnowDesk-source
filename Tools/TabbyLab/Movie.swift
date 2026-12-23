import SceneKit
import AppKit
let device=MTLCreateSystemDefaultDevice()!
let renderer=SCNRenderer(device:device,options:nil)
let scene=SCNScene()
renderer.scene=scene
let camera=SCNNode()
camera.camera=SCNCamera()
camera.camera!.usesOrthographicProjection=true
camera.camera!.orthographicScale=0.30
scene.rootNode.addChildNode(camera)
renderer.pointOfView=camera
let bg = NSColor(srgbRed:0.11,green:0.17,blue:0.235,alpha:1)
scene.background.contents=bg
func light(_ type:SCNLight.LightType,_ power:CGFloat,_ p:SCNVector3) {
    let n=SCNNode()
    n.light=SCNLight()
    n.light!.type=type
    n.light!.intensity=power
    n.position=p
    n.look(at:SCNVector3Zero)
    scene.rootNode.addChildNode(n)
}
light(.ambient,460,SCNVector3(0,3,1))
light(.directional,940,SCNVector3(2,4,4))
light(.directional,570,SCNVector3(-1,3,-3))
var models=[SCNNode]()
let floor=SCNPlane(width:5,height:2)
floor.firstMaterial?.diffuse.contents=NSColor(srgbRed:0.21,green:0.32,blue:0.398,alpha:1)
let ground=SCNNode(geometry:floor);ground.eulerAngles.x = -.pi/2
scene.rootNode.addChildNode(ground)
for (i,name) in ["Saffron","Pip"].enumerated() {
    let url=URL(fileURLWithPath:FileManager.default.currentDirectoryPath+"/"+name+".usdz")
    let imported=try SCNScene(url:url,options:[.animationImportPolicy:SCNSceneSource.AnimationImportPolicy.playUsingSceneTimeBase])
    let pivot=SCNNode()
    pivot.position.x = i==0 ? -0.365 : 0.36
    let m=imported.rootNode.clone()
    m.position.x=0.045
    pivot.addChildNode(m)
    scene.rootNode.addChildNode(pivot)
    models.append(pivot)
}
let guide=SCNNode()
scene.rootNode.addChildNode(guide)
for i in -10...10 {
    let tile=SCNPlane(width:0.002,height:2)
    tile.firstMaterial?.diffuse.contents=NSColor(srgbRed:0.17,green:0.265,blue:0.345,alpha:1)
    let n=SCNNode(geometry:tile)
    n.eulerAngles.x = -.pi/2
    n.position=SCNVector3(Double(i)*0.145,0.00002,0)
    guide.addChildNode(n)
}
let shade=NSImage(size:NSSize(width:256,height:256),flipped:false) { rect in
    NSGradient(starting:NSColor(white:0,alpha:0.63),ending:.clear)!.draw(in:rect,relativeCenterPosition:.zero)
    return true
}
var shades=[SCNNode]()
for pivot in models {
    let plane=SCNPlane(width:0.57,height:0.21)
    let mat=plane.firstMaterial!
    mat.diffuse.contents=shade
    mat.lightingModel = .constant
    mat.writesToDepthBuffer=false
    let shadow=SCNNode(geometry:plane)
    shadow.eulerAngles.x = -.pi/2
    shadow.position=SCNVector3(0.045,0.0001,0)
    pivot.addChildNode(shadow)
    shades.append(shadow)
}
for i in 0..<390 {
    autoreleasepool {
        SCNTransaction.begin()
        SCNTransaction.animationDuration=0
        let angle=i<300 ? max(0,1-Double(i)/30)*1.37 : (Double(i-300)/90)*2*Double.pi
        let t=min(299,i)
        let x=0.145*max(0,min(3,Double(t-30)/30))
        guide.position.x = -(x+0.375*max(0,min(5,Double(t-200)/16))).truncatingRemainder(dividingBy:0.145)
        let air=max(0.0,min(1.0,(Double(t)-157.25)/14.5))
        for shadow in shades {shadow.opacity=1-2.5*air*(1-air)}
        for m in models {m.eulerAngles.y = -angle}
        camera.position=SCNVector3(0,0.33,1.4)
        camera.look(at:SCNVector3(0,0.224,0))
        SCNTransaction.commit()
        let time=Double(t)/30
        renderer.sceneTime=time
        let image=renderer.snapshot(atTime:time,with:CGSize(width:1120,height:440),antialiasingMode:.multisampling4X)
        let rep=NSBitmapImageRep(data:image.tiffRepresentation!)!
        let dst=String(format:"native/%03d.png",i)
        try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:dst))
    }
}
