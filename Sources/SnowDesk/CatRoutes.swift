import SpriteKit

/// Search only at a decision point. Every landing is rechecked in the live
/// scene before the next jump so a route cannot outlive its windows.
enum CatRoutes {
    private struct Stop {
        var shelf: CatShelf
        let point: CGPoint
        let bottom: CGFloat
        let goal: Bool
        let occupied: Bool
    }

    static func path(in scene: SnowScene, from origin: CGPoint, on current: CatShelf?,
                     unit: CGFloat, confidence: CGFloat, dock: Bool, near quarry: CGPoint?,
                     occupied: [CGPoint]) -> [CatShelf] {
        let shelves = CatShelf.available(scene,clearance:unit*2.55)
        var stops: [Stop] = []
        let reach = unit*(6.5+confidence*3.5)
        for var shelf in shelves where shelf.id != current?.id {
            guard let w = scene.windows[shelf.id] else { continue }
            let support = shelf.tabOwner.flatMap { scene.windows[$0] }
            let low = shelf.bounds.lowerBound, high = shelf.bounds.upperBound
            let aim = min(high,max(low,(quarry?.x ?? origin.x) - w.rect.minX))
            let x = (abs(aim-low) < unit || abs(aim-high) < unit) ? [low,high] : [low,high,aim]
            for local in x {
                shelf.localX = local
                guard let p = shelf.point(scene), p.y > 15,
                      p.y < scene.size.height-scene.safeTop-unit*2.2,
                      p.x > unit*0.48, p.x < scene.size.width-unit*0.48 else { continue }
                let close = quarry.map { abs($0.y-p.y) < 1.6*unit && abs($0.x-p.x) < 2.1*unit } ?? true
                let target = close && (shelf.id == DesktopSurfaces.dockID) == dock
                let busy = occupied.contains { hypot($0.x-p.x,$0.y-p.y) < 1.75*unit }
                stops.append(Stop(shelf:shelf,point:p,bottom:support?.rect.minY ?? w.rect.minY,goal:target,occupied:busy))
            }
            if stops.count >= 96 { break }
        }
        for branch in scene.treeTargets.prefix(12) where current?.branch != branch {
            let shelf = CatShelf(id:0,localX:0,bounds:0...0,branch:branch)
            guard let p = shelf.point(scene), p.y > 12, p.y < scene.size.height-scene.safeTop-2.5*unit,
                  !occupied.contains(where:{ hypot(p.x-$0.x,p.y-$0.y) < 2*unit }) else { continue }
            stops.append(Stop(shelf:shelf,point:p,bottom:0,goal:false,occupied:false))
        }
        guard stops.contains(where:{ $0.goal }) else { return [] }
        // A high wall must be reached at an exposed end. A distant floating
        // toolbar needs a lower foothold before the cat can reach its edge.
        func cost(_ from: CGPoint, _ stop: Stop, walking: Bool) -> CGFloat {
            let dx = abs(stop.point.x-from.x), dy = stop.point.y-from.y
            if !walking && dx > reach { return .infinity }
            if dy > unit*4.8 {
                // Reach inner tabs in hops along the strip. A vertical climb
                // must start at the supporting window's actual side.
                guard !stop.shelf.isProp,
                      let wall = scene.windows[stop.shelf.tabOwner ?? stop.shelf.id], wall.visible,
                      let grip = CatTraversal.WallGrip(wall.rect,landing:stop.point,unit:unit,width:scene.size.width),
                      grip.exposed(in:scene,owner:wall.id,from:max(stop.bottom,from.y+min(dy*0.35,unit*2.5)),
                                   to:stop.point.y)
                else { return .infinity }
                if stop.bottom-from.y > unit*5.5 { return .infinity }
                if stop.shelf.id != 0 && stop.shelf.localX != stop.shelf.bounds.lowerBound &&
                    stop.shelf.localX != stop.shelf.bounds.upperBound { return .infinity }
            }
            let approach = dx/unit * (walking ? 0.38 : 0.14)
            let climb = max(0,dy/unit-4.8) * (1.2-confidence*0.55)
            return 1 + approach + climb + (stop.occupied ? 12 : 0)
        }
        var best = stops.map { cost(origin,$0,walking:current == nil) }
        var previous = Array(repeating:-1,count:stops.count)
        var done = Set<Int>()
        while let i = stops.indices.filter({ !done.contains($0) && best[$0].isFinite })
            .min(by:{ best[$0] < best[$1] }) {
            done.insert(i)
            let here = stops[i]
            for j in stops.indices where !done.contains(j) && stops[j].shelf.id != here.shelf.id {
                let score = best[i]+cost(here.point,stops[j],walking:false)
                if score < best[j] { best[j] = score; previous[j] = i }
            }
        }
        let candidates = stops.indices.filter { stops[$0].goal && best[$0].isFinite }
        let ranked = candidates.map { ($0,best[$0]+(quarry == nil ? CGFloat.random(in:0...5) : 0)) }
        guard var i = ranked.min(by:{ $0.1 < $1.1 })?.0 else { return [] }
        var path: [CatShelf] = []
        while i >= 0 { path.append(stops[i].shelf); i = previous[i] }
        return path.reversed()
    }
}
