import AppKit
import SceneKit
import RealityKit
import QuartzCore
let app = NSApplication.shared
let url=URL(fileURLWithPath:FileManager.default.currentDirectoryPath+"/Saffron.usdz")
let scene=try SCNScene(url:url,options:[.animationImportPolicy:SCNSceneSource.AnimationImportPolicy.playRepeatedly])
var skins=0,keys=0,geos=0
scene.rootNode.enumerateChildNodes { node,_ in
 if node.skinner != nil {skins+=1}
 keys+=node.animationKeys.count
 if let g=node.geometry {
 geos+=1
 if g.sources(for:.vertex).first!.vectorCount>2000 { print("body",g.sources(for:.color).count,g.firstMaterial!.diffuse.contents ?? "nil") }
 }
}
print("SceneKit",skins,keys,geos,scene.rootNode.boundingBox)
do {
let model=try Entity.load(contentsOf:url)
var clips=0
func count(_ e:Entity){clips+=e.availableAnimations.count;for c in e.children{count(c)}}
count(model)
print("RealityKit",clips,model.visualBounds(relativeTo:nil))
} catch {print(error)}
