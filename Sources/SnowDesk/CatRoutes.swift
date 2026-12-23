import SpriteKit

/// Search only at a decision point. Every landing is rechecked in the live
/// scene before the next jump so a route cannot outlive its windows.
enum CatRoutes {
    /// Walk to the facing edge of a tab before jumping to a neighboring tab.
    static func crossing(in scene: SnowScene, from source: CatShelf, unit: CGFloat,
                         occupied: [CGPoint], toward pointer: CGPoint? = nil) -> (takeoff: CGFloat, landing: CatShelf)? {
        guard let start = source.point(scene), let a = scene.windows[source.id] else { return nil }
        var best: (CGFloat, CatShelf)?
        var cost = CGFloat.infinity
        for var target in CatShelf.available(scene,clearance:unit*2.55)
        where target.id != source.id {
            guard let b = scene.windows[target.id] else { continue }
            if let pointer {
                guard target.bounds.contains(pointer.x-b.rect.minX),
                      abs(pointer.y-b.rect.maxY) < 95 else { continue }
            }
            let right = b.rect.midX > a.rect.midX
            target.localX = right ? target.bounds.lowerBound : target.bounds.upperBound
            guard let x = takeoff(in:scene,from:source,to:target,unit:unit),
                  let q = target.point(scene),
                  !occupied.contains(where:{ hypot($0.x-q.x,$0.y-q.y) < unit*2 }) else { continue }
            let score = abs(start.x-x)*0.25 + abs(q.x-x) + abs(q.y-start.y)
            if score < cost { cost = score; best = (x,target) }
        }
        return best
    }

    /// Recheck only the chosen pair each frame, without scanning all ledges.
    static func takeoff(in scene: SnowScene, from source: CatShelf, to target: CatShelf,
                        unit: CGFloat) -> CGFloat? {
        guard let a = scene.windows[source.id], let b = scene.windows[target.id],
              let q = target.point(scene) else { return nil }
        let right = b.rect.midX > a.rect.midX
        let gap = right ? b.rect.minX-a.rect.maxX : a.rect.minX-b.rect.maxX
        var edge = source
        edge.localX = right ? source.bounds.upperBound : source.bounds.lowerBound
        guard gap >= -1, gap <= unit*6, let p = edge.point(scene),
              abs(p.x-(right ? a.rect.maxX : a.rect.minX)) <= unit,
              abs(q.x-(right ? b.rect.minX : b.rect.maxX)) <= unit,
              abs(q.y-p.y) <= unit*4.8,
              max(p.y,q.y) < scene.size.height-scene.safeTop-unit*2.55 else { return nil }
        return p.x
    }

    private struct Stop {
        var shelf: CatShelf
        let point: CGPoint
        let bottom: CGFloat
        let goal: Bool
        let occupied: Bool
    }

    static func path(in scene: SnowScene, from origin: CGPoint, on current: CatShelf?,
                     unit: CGFloat, confidence: CGFloat, dock: Bool, near quarry: CGPoint?,
                     occupied: [CGPoint], cursor: Bool = false) -> [CatShelf] {
        guard !dock else { return [] }
        let shelves = CatShelf.available(scene,clearance:unit*2.55)
        var stops: [Stop] = []
        let reach = unit*(6.5+confidence*3.5)
        for var shelf in shelves where shelf.id != current?.id {
            guard let w = scene.windows[shelf.id] else { continue }
            let support = scene.windows[shelf.tabOwner]
            let low = shelf.bounds.lowerBound, high = shelf.bounds.upperBound
            let aim = min(high,max(low,(quarry?.x ?? origin.x) - w.rect.minX))
            let x = (abs(aim-low) < unit || abs(aim-high) < unit) ? [low,high] : [low,high,aim]
            for local in x {
                shelf.localX = local
                guard let p = shelf.point(scene), p.y > 15,
                      p.y < scene.size.height-scene.safeTop-unit*2.2,
                      p.x > unit*0.48, p.x < scene.size.width-unit*0.48 else { continue }
                let close = quarry.map { point -> Bool in
                    if cursor {
                        // A pointer over the middle of a high bar is served by
                        // climbing an exposed end, then walking along the bar.
                        let above = point.y-p.y
                        return above >= -unit && above <= 108
                            && abs(point.x-(w.rect.minX+aim)) < 1.6*unit
                            && p.y > origin.y+unit
                    }
                    return abs(point.y-p.y) < 1.6*unit && abs(point.x-p.x) < 2.1*unit
                } ?? true
                let busy = occupied.contains { hypot($0.x-p.x,$0.y-p.y) < 1.75*unit }
                stops.append(Stop(shelf:shelf,point:p,bottom:support?.rect.minY ?? w.rect.minY,goal:close,occupied:busy))
            }
            if stops.count >= 96 { break }
        }
        guard stops.contains(where:{ $0.goal }) else { return [] }
        // Climb only from an exposed side of the tab's own window.
        // Higher or more distant tabs can be reached via other open tabs.
        func cost(_ from: CGPoint, _ stop: Stop, walking: Bool) -> CGFloat {
            let dx = abs(stop.point.x-from.x), dy = stop.point.y-from.y
            if !walking && dx > reach { return .infinity }
            if dy > unit*4.8 {
                // Reach inner tabs in hops along the strip. A vertical climb
                // must start at the supporting window's actual side.
                guard let wall = scene.windows[stop.shelf.tabOwner], wall.visible,
                      let grip = CatTraversal.WallGrip(wall.rect,landing:stop.point,unit:unit,width:scene.size.width,tabInset:true),
                      grip.exposed(in:scene,owner:wall.id,from:max(stop.bottom,from.y+min(dy*0.35,unit*2.5)),
                                   to:stop.point.y)
                else { return .infinity }
                if stop.bottom-from.y > unit*5.5 { return .infinity }
                if stop.shelf.localX != stop.shelf.bounds.lowerBound &&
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
