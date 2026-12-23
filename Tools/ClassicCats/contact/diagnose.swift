import SceneKit
import AppKit
for id in ["midnight","kitten-pip"] {
    let cat=FelineModel(festive:id=="midnight",id:id)
    for run in [false,true] {
        let stride:Float=run ? 2.68 : 1.04
        let pace:Float=run ? 10.4 : 2.05
        var n=0
        var err:Float=0,slide:Float=0
        for i in 0..<240 {
            let u=Float(i)/240
            cat.pose(FelineMotion(activity:run ? .run:.walk,age:1,stride:u*2 * .pi,speed:1,time:u*stride/pace,pace:pace))
            for leg in cat.legs where !leg.front {
                let p=cat.body.simdConvertPosition(.zero,from:leg.paw)
                let h=cat.body.simdConvertPosition(.zero,from:leg.hock!)
                precondition(abs(simd_distance(p,h)-0.183)<0.0001)
                let phase=(u+(run ? 0.445 : 0.24)+(leg.side<0 ? (run ? 0.078 : 0.5) : 0)).truncatingRemainder(dividingBy:1)
                let support:Float=run ? 0.314:0.606
                if phase<support {
                    n+=1
                    err=max(err,abs(p.y-0.082))
                    if abs(p.x+0.408-stride*(support*0.5-phase)) > 0.005 {print(i,phase,p)};slide=max(slide,abs(p.x+0.408-stride*(support*0.5-phase)))
                }
            }
        }
        print(id,run ? "run":"walk",n,"planted, max errors in desktop points at 24 pt scale",err*24,slide*24)
        fflush(stdout)
    }
}
