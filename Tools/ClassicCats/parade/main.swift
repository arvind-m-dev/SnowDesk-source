import AppKit
import SceneKit
import QuartzCore
let app=NSApplication.shared
app.setActivationPolicy(.accessory)
let frame=NSScreen.main!.visibleFrame
let width=Float(frame.width), h:CGFloat=min(490,frame.height*0.66)
let panel=NSPanel(contentRect:CGRect(x:frame.minX,y:frame.minY,width:frame.width,height:h),styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
panel.isOpaque=false;panel.backgroundColor = .clear;panel.hasShadow=false
panel.ignoresMouseEvents=true;panel.level = .floating;panel.hidesOnDeactivate=false
panel.collectionBehavior=[.canJoinAllSpaces,.ignoresCycle]
let view=SCNView(frame:CGRect(x:0,y:0,width:frame.width,height:h))
view.backgroundColor = .clear;view.preferredFramesPerSecond=60
let scene=SCNScene()
scene.background.contents=NSColor.clear
let cam=SCNNode();cam.camera=SCNCamera();cam.camera!.usesOrthographicProjection=true
cam.camera!.projectionDirection = .vertical;cam.camera!.orthographicScale=Double(h)/2
cam.camera!.zFar=1600;cam.simdPosition=V3(width/2,Float(h/2),800)
scene.rootNode.addChildNode(cam);FelineModel.illuminate(scene)
view.scene=scene;view.pointOfView=cam
panel.contentView=view
let treeHeight = h-18
func tree(_ left:Bool) -> SCNNode {
 let image=NSImage(size:NSSize(width:92,height:treeHeight))
 image.lockFocus()
 func paint(_ hex:Int) {
  NSColor(srgbRed:CGFloat((hex>>16)&255)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:1).set()
 }
 func stroke(_ hex:Int,_ weight:CGFloat,_ pts:[CGPoint]) {
  let p=NSBezierPath();p.move(to:pts[0])
  for q in pts.dropFirst(){p.line(to:q)}
  paint(hex);p.lineWidth=weight;p.lineCapStyle = .round;p.stroke()
 }
 let trunk=NSBezierPath()
 trunk.move(to:.zero);trunk.line(to:CGPoint(x:54,y:0));trunk.line(to:CGPoint(x:36,y:32))
 trunk.line(to:CGPoint(x:36,y:treeHeight-48));trunk.line(to:CGPoint(x:8,y:treeHeight-36));trunk.close()
 NSGraphicsContext.saveGraphicsState();trunk.addClip()
 NSGradient(colors:[0x432a20,0x92603e,0x704125,0xbd8851].map{NSColor(srgbRed:CGFloat(($0>>16)&255)/255,green:CGFloat(($0>>8)&255)/255,blue:CGFloat($0&255)/255,alpha:1)})!.draw(in:trunk.bounds,angle:0)
 for n in 0..<170 {
  let y=CGFloat(n*67%Int(treeHeight)), x=CGFloat(n*13%40)
  stroke([0x573221,0x976846,0x734427][n%3],CGFloat(n%3+1)*0.66,[CGPoint(x:x,y:y),CGPoint(x:x+2,y:y+7),CGPoint(x:x-1,y:y+CGFloat(13+n%21))])
 }
 NSGraphicsContext.restoreGraphicsState()
 for i in 0..<4 {
  let p=CGPoint(x:CGFloat(10+i*19),y:treeHeight-26-CGFloat(i%2)*14)
  stroke(0x64422b,8,[CGPoint(x:23,y:treeHeight-70),p])
  for j in 0..<10 {
   let a=CGFloat(j)*2.4
   paint([0x244b3a,0x43724b,0x648946,0x86a952][(i+j)%4])
   NSBezierPath(ovalIn:NSRect(x:p.x-10+13*cos(a),y:p.y-9+12*sin(a),width:22,height:18)).fill()
  }
 }
 image.unlockFocus()
 let plane=SCNPlane(width:92,height:treeHeight)
 plane.firstMaterial!.diffuse.contents=image;plane.firstMaterial!.lightingModel = .constant
 plane.firstMaterial!.isDoubleSided=true
 let node=SCNNode(geometry:plane)
 node.simdPosition=V3(left ? 46:width-46,Float(treeHeight/2),-60)
 node.simdScale.x=left ? 1 : -1
 scene.rootNode.addChildNode(node)
 return node
}
let trunks=[tree(true),tree(false)]
class Cat {
 enum Stage {case pause,travel,grip,up,hold,down,release,finished}
 var stage=Stage.pause, age:Float=0, y:Float=3

 let model:FelineModel,root=SCNNode()
 let id:String,unit:Float,sprint:Float
 var x:Float,dir:Float,pace:Float=0,stride:Float=0
 var pass=0, rest:Float=1.2
 init(_ kitten:Bool) {
  id=kitten ? "kitten-pip":"midnight";unit=kitten ? 18:24;sprint=kitten ? 12.8:10.8
  dir=kitten ? -1:1;x=kitten ? width-50:50
  model=FelineModel(festive:!kitten,id:id)
  let base=NSColor(srgbRed:kitten ? 1:0.106,green:kitten ? 0.671:0.106,blue:kitten ? 0.337:0.141,alpha:1)
  model.black.diffuse.contents=base
  model.coat.diffuse.contents=base.blended(withFraction:0.12,of:.white)
  model.stripe.diffuse.contents=base.blended(withFraction:0.38,of:.black)
  scene.rootNode.addChildNode(root);root.addChildNode(model.body)
  root.simdScale=V3(repeating:unit)
  root.simdPosition=V3(x,3,kitten ? 70:0)
 }
 func change(_ s:Stage,_ t:Float) {
  stage=s;age=0
  print(id,s,pass,Int(x),Int(y),Int(t));fflush(stdout)
 }
 func tick(_ dt:Float,_ t:Float) {
  var activity=FelineMotion.Activity.watch
  age+=dt
  let end=36+unit*0.54
  switch stage {
  case .pause:
   if age>1.15 {change(.travel,t)}
  case .travel:
   let run=pass != 1
   let left=dir>0 ? width-end-x:x-end
   let target=min(run ? sprint:2.12,max(0.32,sqrt(9*max(0,left/unit))))
   let old=pace
   pace+=max(-35*dt,min(29*dt,target-pace))
   let step=min(left,dt*unit*(old+pace)*0.5)
   x+=dir*step
   stride+=step*2*Float.pi/(unit*(1.04+1.64*FelineMotion.runWeight(pace)))
   activity=pace>3.2 ? .run:.walk
   if left-step<0.1 {
    pass+=1;pace=0
    change(pass==3 ? .finished:.grip,t)
   }
  case .grip:
   activity = .catchEdge
   if age>0.4 {change(.up,t)}
  case .up,.down:
   activity = .climb
   let top=Float(h)-144
   let distance=unit*(4.4*dt+0.85*(cos((age-dt)*15)-cos(age*15))/15)
   let next=stage == .up ? min(top,y+distance):max(3,y-distance)
   stride+=(next-y)*2*Float.pi/(unit*1.32)
   y=next
   if stage == .up && y>=top {change(.hold,t)}
   else if stage == .down && y<=3 {change(.release,t)}
  case .hold:
   activity = .climb
   if age>0.92 {change(.down,t)}
  case .release:
   activity = age<0.25 ? .catchEdge:.watch
   if age>0.64 { dir = -dir;change(.pause,t) }
  case .finished:break
  }
  model.body.simdScale.x=dir;root.simdPosition.x=x;root.simdPosition.y=y
  model.pose(FelineMotion(activity:activity,age:age,stride:stride,gaze:[0.24,0],speed:pace>3.2 ? 1:0.4,time:t,pace:pace),smoothing:t<0.06 ? 1:1-exp(-dt*16))
 }
}
let cats=[Cat(false),Cat(true)]
var start=CACurrentMediaTime(),last=start
if CommandLine.arguments.contains("--check") {
 let renderer=SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
 renderer.scene=scene;renderer.pointOfView=cam
 scene.background.contents=NSColor(srgbRed:0.64,green:0.75,blue:0.84,alpha:1)
 let replay=CommandLine.arguments.contains("--replay")
 for i in 0..<(replay ? 1320:960) {
  let t=Float(i)/60
  for cat in cats {cat.tick(1/60,t)}
  if replay && i>=480 && i%2==0 {
   try autoreleasepool {
    let shot=renderer.snapshot(atTime:Double(t),with:NSSize(width:CGFloat(width),height:h),antialiasingMode:.multisampling4X)
    let bitmap=NSBitmapImageRep(data:shot.tiffRepresentation!)!
    try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:String(format:"replay/%04d.png",(i-480)/2)))
   }
  } else if !replay && (i==730 || i==771) {
   let shot=renderer.snapshot(atTime:Double(t),with:NSSize(width:CGFloat(width),height:h),antialiasingMode:.multisampling4X)
   let bitmap=NSBitmapImageRep(data:shot.tiffRepresentation!)!
   try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"tree"+String(i)+".png"))
  }
 }
 exit(0)
}
let timer=Timer(timeInterval:1/60,repeats:true){_ in
 let now=CACurrentMediaTime(),dt=Float(min(0.08,now-last));last=now
 SCNTransaction.begin();SCNTransaction.animationDuration=0
 for cat in cats{cat.tick(dt,Float(now-start))}
 SCNTransaction.commit()
 view.needsDisplay=true
 if cats.allSatisfy({$0.stage == .finished && $0.age>1}) || now-start>150 {app.terminate(nil)}
}
RunLoop.main.add(timer,forMode:.common)
panel.orderFrontRegardless()
print("ready",width);fflush(stdout)
app.run()
