import SceneKit
import AppKit
let renderer = SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
let sheet = NSImage(size:NSSize(width:1040,height:840))
sheet.lockFocus()
NSColor(white:0.52,alpha:1).setFill()
NSRect(x:0,y:0,width:1040,height:840).fill()
for (i,id) in ["midnight","ginger","mochi","ginger","mochi","midnight","ginger","midnight","mochi","ginger","midnight","mochi"].enumerated() {
 let model = FelineModel(festive:id=="midnight",id:id)
 renderer.scene = model.scene
 renderer.pointOfView = model.camera
 var m = FelineMotion(activity:[.sit,.sit,.sit,.walk,.run,.nap,.climb,.leap,.observe,.yarn,.roll,.stretch][i])
 m.stride=1.23; m.progress=0.5; m.tilt=0.65; m.time=1
 model.pose(m)
 SCNTransaction.flush()
 let img = renderer.snapshot(atTime: Double(i),with:CGSize(width:416,height:416),antialiasingMode:.multisampling4X)
 let rect = NSRect(x:i%4*260,y:(2-i/4)*280,width:260,height:280)
 img.draw(in:rect,from:NSRect(x:78,y:52,width:260,height:280),operation:.sourceOver,fraction:1)
}
sheet.unlockFocus()
let bitmap = NSBitmapImageRep(data:sheet.tiffRepresentation!)!
try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"poses.png"))
