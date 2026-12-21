import SpriteKit

/// A transient SnowDesk-only perch. It never orders a window or sends input to an app.
final class PlayTab: SceneEffect {
    static let id = CGWindowID.max-1
    static var enabled: Bool { UserDefaults.standard.object(forKey:"catPlayTabs") as? Bool ?? true }
    let node = SKNode()
    let rect: CGRect
    private var remaining: CGFloat = .random(in:10...19)
    private(set) var closed = false

    init(at origin: CGPoint, in scene: SnowScene) {
        let w: CGFloat = min(116,scene.size.width*0.6)
        rect = CGRect(x:min(scene.size.width-w,max(0,origin.x-w/2)),y:origin.y,width:w,height:32)
        let ink = NSColor(calibratedRed:0.18,green:0.23,blue:0.34,alpha:0.91)
        let frost = NSColor(calibratedRed:0.78,green:0.91,blue:1,alpha:1)
        node.addChild(Shape.rect(CGRect(origin:.zero,size:rect.size),radius:9,fill:ink,stroke:frost))
        node.addChild(Shape.rect(CGRect(x:0,y:0,width:w,height:6),radius:2,fill:frost))
        node.addChild(Shape.ellipse(CGRect(x:14,y:11,width:10,height:7),fill:frost))
        for dx in [-6,0,6] {
            node.addChild(Shape.ellipse(CGRect(x:17+dx,y:dx == 0 ? 21 : 19,width:4,height:5),fill:frost))
        }
        for dy: CGFloat in [-4,4] {
            node.addChild(Shape.line([CGPoint(x:w-20,y:18-dy),CGPoint(x:w-12,y:18+dy)],color:frost,width:1.6))
        }
        node.position = rect.origin
        node.zPosition = 54
        node.yScale = 0.08
        let rise = SKAction.scaleY(to:1,duration:0.21)
        rise.timingMode = .easeOut
        node.run(rise)
        scene.addChild(node)
    }

    func click(at p: CGPoint,count: Int,in scene: SnowScene) -> Bool {
        guard rect.contains(p) else { return false }
        close()
        return true
    }

    func close() {
        closed = true
        node.removeFromParent()
    }

    func update(dt: CGFloat,t: TimeInterval,in scene: SnowScene) -> Bool {
        remaining -= dt
        if remaining <= 0 || scene.effect(of:CatTraversal.self) == nil { close() }
        return !closed
    }
}
