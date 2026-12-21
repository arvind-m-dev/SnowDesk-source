import XCTest
import SpriteKit
import SceneKit
@testable import SnowDesk

final class AuditTests: XCTestCase {
    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    func testIndependentCats() {
        let cats = PetRegistry.shared.profiles.filter { $0.species == "cat" }
        XCTAssertTrue(Set(cats.map { $0.id }).isSuperset(of:["midnight","ginger","mochi","biscuit"]))
        for key in ["Shown","Size","Energy","Outfit","Fur"] {
            XCTAssertEqual(Set(cats.map { $0.key(key) }).count,cats.count)
        }
    }

    func testRigAndPoses() {
        let model = FelineModel(festive:false,id:"ginger")
        XCTAssertEqual(model.legs.count,4)
        XCTAssertGreaterThanOrEqual(model.tail.count,8)
        XCTAssertTrue(model.body.childNodes.contains { ($0.skinner?.bones.count ?? 0) >= 4 })
        for activity in FelineMotion.Activity.allCases {
            model.pose(FelineMotion(activity:activity))
            XCTAssertEqual(model.yarn.isHidden,activity != .yarn)
            for paw in model.legs.map({ $0.paw }) {
                XCTAssertTrue(simd_length(paw.simdWorldPosition).isFinite)
            }
        }
    }

    func testAlertAndRelaxedFace() {
        let model = FelineModel(festive:false,id:"kitten-pip")
        model.pose(FelineMotion(activity:.nap))
        let folded = model.whiskers[0].simdScale.y
        model.pose(FelineMotion(activity:.watch,gaze:SIMD2<Float>(1,0)))
        XCTAssertGreaterThan(model.whiskers[0].simdScale.y,folded)
        XCTAssertNotEqual(model.ears[0].simdEulerAngles.x,model.ears[1].simdEulerAngles.x)
        model.pose(FelineMotion(activity:.land,progress:0))
        let height = model.chest.simdPosition.y
        model.pose(FelineMotion(activity:.land,progress:0.5))
        XCTAssertLessThan(model.chest.simdPosition.y,height-0.1)
        XCTAssertGreaterThan(model.legs[0].toes[2].simdPosition.z,0.051)
    }

    func testPawPlant() {
        let model = FelineModel(festive:false)
        let leg = model.legs.first { $0.front && $0.side > 0 }!
        for gait in [FelineMotion.Activity.walk, .run] {
            let stride: Float = gait == .run ? 1.98 : 1.04
            for phase: Float in [0.04,0.14,0.22] {
                model.pose(FelineMotion(activity:gait,stride:phase*2 * .pi))
                let point = model.body.simdConvertPosition(.zero,from:leg.paw)
                let contact: Float = gait == .run ? 0.314 : 0.606
                XCTAssertEqual(point.x+phase*stride,0.452+stride*contact/2,accuracy:0.012)
                XCTAssertEqual(point.y,0.082,accuracy:0.012)
            }
        }
    }

    func testCountsPreserveSelectedPetsAndIndependentSwitches() {
        let registry = PetRegistry.shared
        let kittens = registry.cats(kittens:true)
        let adults = registry.cats(kittens:false)
        XCTAssertEqual(kittens.count,6)
        withSavedDefaults((kittens+adults).map { $0.key("Shown") }+["giftsEnabled","greetingsEnabled"]) {
            XCTAssertFalse(Settings.shared.giftsEnabled)
            XCTAssertFalse(Settings.shared.greetingsEnabled)
            let last = kittens.last!
            UserDefaults.standard.set(true,forKey:last.key("Shown"))
            registry.setCount(3,kittens:true)
            XCTAssertTrue(last.shown)
            XCTAssertEqual(kittens.filter { $0.shown }.count,3)
            registry.setCount(0,kittens:false)
            XCTAssertFalse(adults.contains { $0.shown })
            XCTAssertEqual(kittens.filter { $0.shown }.count,3)
            registry.setCount(99,kittens:true)
            XCTAssertTrue(kittens.allSatisfy { $0.shown })
            registry.setCount(-1,kittens:true)
            XCTAssertFalse(kittens.contains { $0.shown })
        }
    }

    func testTabDisappearanceDropsEveryColumnInOnePoll() {
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:800,height:600),isPrimary:true)
        let tab = VisibleWindow(id:CGWindowID.max-8,rect:CGRect(x:100,y:300,width:120,height:26))
        let host = VisibleWindow(id:25,rect:CGRect(x:60,y:50,width:650,height:390))
        scene.updateWindows([tab,host],at:1)
        let pile = scene.windows[tab.id]!.pile
        for column in 0..<pile.count { pile.setHeight(column,6) }
        let ledge = CatShelf(id:tab.id,localX:40,bounds:20...100)
        XCTAssertNotNil(ledge.point(scene))
        scene.updateWindows([host],at:2)
        XCTAssertNil(ledge.point(scene))
        XCTAssertTrue(pile.isEmpty)
        XCTAssertEqual(scene.chunks.count,pile.count)
        XCTAssertEqual(scene.chunks.reduce(0) { $0+$1.snowAmount },CGFloat(pile.count)*6)
        scene.updateWindows([host],at:3)
        XCTAssertEqual(scene.chunks.count,pile.count)
    }

    func testCicadasToggleAndCount() {
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:800,height:600),isPrimary:true)
        withSavedDefaults(["cicadasShown","cicadasCount"]) {
            UserDefaults.standard.set(true,forKey:"cicadasShown")
            for value in [4,9,1] {
                UserDefaults.standard.set(Double(value),forKey:"cicadasCount")
                scene.syncCicadas()
                XCTAssertEqual(scene.effect(of:Cicadas.self)?.root.children.count,value)
            }
            UserDefaults.standard.set(false,forKey:"cicadasShown")
            scene.syncCicadas()
            XCTAssertNil(scene.effect(of:Cicadas.self))
        }
    }

    func testClosingWindowSendsCatToNextLedge() {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:800,height:600),isPrimary:true)
        let upper = VisibleWindow(id:7,rect:CGRect(x:120,y:280,width:440,height:80))
        let lower = VisibleWindow(id:8,rect:CGRect(x:80,y:90,width:540,height:60))
        scene.updateWindows([upper,lower],at:1)
        let cat = CatTraversal(scene,profile:PetRegistry.shared.cats(kittens:false)[0])
        defer { cat.detach() }
        cat.drag(to:CGPoint(x:260,y:454),in:scene)
        cat.release(in:scene)
        for _ in 0..<90 where cat.mode != .rest { _ = cat.update(dt:0.04,t:0,in:scene) }
        XCTAssertEqual(cat.position.y,360,accuracy:0.01)
        scene.updateWindows([lower],at:2)
        for _ in 0..<90 where cat.mode != .shake { _ = cat.update(dt:0.04,t:0,in:scene) }
        XCTAssertEqual(cat.mode,.shake)
        XCTAssertEqual(cat.position.y,150,accuracy:0.01)
    }

    func testKittenJumpsAndFallsWhenBranchOrGiftDisappears() {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:800,height:600),isPrimary:true)
        let kitten = CatTraversal(scene,profile:PetRegistry.shared.cats(kittens:true)[0])
        defer { kitten.detach() }
        let box = PresentEffect(at:CGPoint(x:380,y:12),vx:0,scene:scene)
        scene.add(box)
        for _ in 0..<12 { _ = box.update(dt:0.04,t:0,in:scene) }
        XCTAssertTrue(kitten.visitProp(scene,gift:true))
        func advance(until mode: CatTraversal.Mode) {
            for frame in 0..<500 {
                _ = kitten.update(dt:0.04,t:Double(frame)*0.04,in:scene)
                XCTAssertNotEqual(kitten.mode,.scaleWall)
                if kitten.mode == mode { return }
            }
            XCTFail("Expected \(mode), got \(kitten.mode)")
        }
        advance(until:.rest)
        XCTAssertEqual(kitten.position.y,26,accuracy:0.01)
        box.dismiss(in:scene)
        advance(until:.shake)
        XCTAssertEqual(kitten.position.y,0,accuracy:0.01)
        scene.treeTargets = [CGPoint(x:90,y:62)]
        XCTAssertTrue(kitten.visitProp(scene,gift:false))
        advance(until:.jump)
        advance(until:.rest)
        XCTAssertEqual(kitten.position.y,62,accuracy:0.01)
        // Leave an intact tree voluntarily, then jump back and lose the branch.
        XCTAssertTrue(kitten.perform(.hop,in:scene))
        advance(until:.jump)
        advance(until:.settle)
        XCTAssertEqual(kitten.position.y,0,accuracy:0.01)
        XCTAssertTrue(kitten.visitProp(scene,gift:false))
        advance(until:.jump)
        advance(until:.rest)
        scene.treeTargets = []
        advance(until:.shake)
        XCTAssertEqual(kitten.position.y,0,accuracy:0.01)
    }

    func testBirdChaseAndEscape() throws {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:800,height:600),isPrimary:true)
        let cat = CatTraversal(scene,profile:PetRegistry.shared.cats(kittens:true)[0])
        defer { cat.detach() }
        cat.drag(to:CGPoint(x:150,y:10),in:scene)
        cat.release(in:scene)
        for _ in 0..<100 where cat.mode != .rest { _ = cat.update(dt:0.04,t:0,in:scene) }
        let birds = BirdsEffect(scene:scene)
        scene.add(birds)
        _ = birds.update(dt:0.04,t:1,in:scene)
        _ = birds.update(dt:0.04,t:8,in:scene)
        let target = try XCTUnwrap(birds.quarry(near:cat.position))
        target.position = CGPoint(x:310,y:6)
        XCTAssertTrue(cat.perform(.bird,in:scene))
        XCTAssertEqual(cat.mode,.stalk)
        for _ in 0..<100 where cat.mode != .jump { _ = cat.update(dt:0.04,t:0,in:scene) }
        XCTAssertEqual(cat.mode,.jump)
        XCTAssertGreaterThan(cat.position.x,220)
        _ = birds.update(dt:0.04,t:8.04,in:scene)
        XCTAssertGreaterThan(target.position.y,6)
    }

    func testKittensInviteAndPounce() {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:800,height:600),isPrimary:true)
        let pair = PetRegistry.shared.cats(kittens:true).prefix(2).map { CatTraversal(scene,profile:$0) }
        defer { pair.forEach { $0.detach() } }
        for (index,cat) in pair.enumerated() {
            scene.add(cat)
            cat.drag(to:CGPoint(x:200+index*100,y:10),in:scene)
            cat.release(in:scene)
            for _ in 0..<100 where cat.mode != .rest { _ = cat.update(dt:0.04,t:0,in:scene) }
        }
        XCTAssertTrue(pair[0].startTag(scene))
        XCTAssertEqual(pair[1].mode,.dash)
        var swiped = false, pounced = false
        for frame in 0..<220 {
            for cat in pair { _ = cat.update(dt:0.04,t:Double(frame)*0.04,in:scene) }
            swiped = swiped || pair[1].mode == .swipe
            pounced = pounced || pair[0].mode == .jump
            if pounced && swiped { break }
        }
        XCTAssertTrue(swiped && pounced)
    }

    func testPawDigAndToyTab() {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:800,height:600),isPrimary:true)
        let cat = CatTraversal(scene,profile:PetRegistry.shared.cats(kittens:true)[0])
        scene.add(cat)
        defer { cat.detach() }
        func tick(_ frames: Int) {
            for _ in 0..<frames { _ = cat.update(dt:0.04,t:0,in:scene) }
        }
        cat.drag(to:CGPoint(x:350,y:30),in:scene)
        cat.release(in:scene)
        for _ in 0..<100 where cat.mode != .rest { tick(1) }
        XCTAssertFalse(cat.perform(.dig,in:scene))
        for i in 0..<scene.ground.count { scene.ground.setHeight(i,4) }
        let total = scene.ground.heights.reduce(0,+)
        XCTAssertTrue(cat.perform(.dig,in:scene))
        tick(18)
        XCTAssertLessThan(scene.ground.heights.reduce(0,+),total)
        XCTAssertFalse(scene.chunks.isEmpty)
        withSavedDefaults(["catPlayTabs"]) {
            XCTAssertTrue(cat.perform(.tab,in:scene))
            tick(12)
            guard let tab = scene.effect(of:PlayTab.self) else { return XCTFail("Tab was not created") }
            scene.updateWindows([VisibleWindow(id:PlayTab.id,rect:tab.rect)],at:1)
            for _ in 0..<80 where cat.mode != .settle { tick(1) }
            XCTAssertEqual(cat.position.y,tab.rect.maxY,accuracy:0.05)
            XCTAssertTrue(tab.click(at:CGPoint(x:tab.rect.midX,y:tab.rect.midY),count:1,in:scene))
            scene.updateWindows([],at:2)
            tick(2)
            XCTAssertEqual(cat.mode,.jump)
            UserDefaults.standard.set(false,forKey:"catPlayTabs")
            XCTAssertFalse(PlayTab.enabled)
        }
    }

    func testAutonomousPlayAcrossChangingSurfaces() {
        _ = NSApplication.shared
        let scene = SnowScene(screenFrame:CGRect(x:0,y:0,width:860,height:580),isPrimary:true)
        scene.treeTargets = [CGPoint(x:52,y:85),CGPoint(x:800,y:110)]
        let group = PetRegistry.shared.cats(kittens:true).prefix(2)+PetRegistry.shared.cats(kittens:false).prefix(1)
        let cats = group.map { CatTraversal(scene,profile:$0) }
        defer { cats.forEach { $0.detach() } }
        cats.forEach { scene.add($0) }
        let window = VisibleWindow(id:81,rect:CGRect(x:200,y:90,width:375,height:242))
        let dock = VisibleWindow(id:DesktopSurfaces.dockID,rect:CGRect(x:250,y:0,width:415,height:54))
        let birds = BirdsEffect(scene:scene)
        scene.add(birds)
        for frame in 0..<1400 {
            let time = Double(frame)*0.05
            if frame%5 == 0 {
                var windows = frame%240 < 185 ? [dock,window] : [dock]
                if let tab = scene.effect(of:PlayTab.self), !tab.closed {
                    windows.insert(VisibleWindow(id:PlayTab.id,rect:tab.rect),at:0)
                }
                scene.updateWindows(windows,at:time)
            }
            _ = birds.update(dt:0.05,t:time,in:scene)
            if let tab = scene.effect(of:PlayTab.self), !tab.update(dt:0.05,t:time,in:scene) {
                scene.remove { $0 === tab }
            }
            for cat in cats {
                _ = cat.update(dt:0.05,t:time,in:scene)
                XCTAssertTrue(cat.position.x.isFinite && cat.position.y.isFinite)
                XCTAssertTrue((-30...890).contains(cat.position.x))
                XCTAssertTrue((-10...580).contains(cat.position.y))
            }
        }
    }

    func testCalendarOverlap() {
        XCTAssertEqual(EventKind.on(date(2027, 10, 29)), .diwali)
        XCTAssertEqual(EventKind.on(date(2030, 10, 26)), .diwali)
        XCTAssertEqual(EventKind.on(date(2027, 10, 31)), .halloween)
        XCTAssertEqual(EventKind.on(date(2031, 3, 9)), .holi)
        XCTAssertEqual(EventKind.on(date(2032, 11, 2)), .diwali)
    }

    func testSeasonAndWeather() {
        XCTAssertEqual(Season.current(on: date(2027, 1, 1), latitude: -30), .summer)
        XCTAssertEqual(WeatherService.kind(code: 95, isDay: false, lat: 0, month: 6), .storm)
        XCTAssertEqual(WeatherService.kind(code: 0, isDay: false, lat: -30, month: 1), .fireflies)
    }

    func testIndependentPauseReasons() {
        var state = Inactivity()
        state.receive(NSWorkspace.screensDidSleepNotification)
        state.receive(Notification.Name("com.apple.screenIsLocked"))
        state.receive(NSWorkspace.screensDidWakeNotification)
        XCTAssertTrue(state.paused)
        state.receive(NSWorkspace.sessionDidResignActiveNotification)
        state.receive(Notification.Name("com.apple.screenIsUnlocked"))
        XCTAssertTrue(state.paused)
        state.receive(NSWorkspace.sessionDidBecomeActiveNotification)
        XCTAssertFalse(state.paused)
    }

    func testPileEdgesAndResize() {
        let pile = Pile(width: 100, maxHeight: 24)
        XCTAssertNil(pile.column(forLocalX: -1))
        XCTAssertEqual(pile.column(forLocalX: 99.5), 33)
        XCTAssertEqual(pile.center(33), 99.5)
        XCTAssertNil(pile.column(forLocalX: 100))
        pile.resize(to: 101)
        XCTAssertEqual(pile.column(forLocalX: 100.9), 33)
        pile.resize(to: 99)
        XCTAssertNil(pile.column(forLocalX: 99))
    }

    func testPileReactivation() {
        let p = Pile(width: 120, maxHeight: 24)
        XCTAssertFalse(p.hasSnow)
        p.deposit(column: 3, amount: 4)
        XCTAssertTrue(p.hasSnow)
        XCTAssertEqual(p.heights.reduce(0,+), 4)
        p.melt(by: 10)
        XCTAssertFalse(p.hasSnow)
        p.add(2, 6)
        XCTAssertTrue(p.hasSnow)
        _ = p.takeAll()
        XCTAssertFalse(p.hasSnow)
    }

    func testGiftCleanupAndGreeting() {
        let s = Settings.shared
        let defaults = UserDefaults.standard
        let keys = ["giftsEnabled", "greetingsEnabled", "customGreeting"]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
        s.giftsEnabled = true
        s.greetingsEnabled = true
        s.customGreeting = "Happy Birthday!"
        let scene = SnowScene(screenFrame: CGRect(x: 0, y: 0, width: 800, height: 600), isPrimary: false)
        scene.setEvent(.christmas)
        func gifts() -> Int { scene.effects.filter { $0 is PresentEffect }.count }
        XCTAssertEqual(gifts(), 3)
        func labels(_ n: SKNode) -> [String] {
            [ (n as? SKLabelNode)?.text ].compactMap { $0 } + n.children.flatMap(labels)
        }
        XCTAssertTrue(labels(scene).contains("Happy Birthday!"))
        s.greetingsEnabled = false
        scene.refreshGreetings()
        XCTAssertFalse(labels(scene).contains("Happy Birthday!"))
        XCTAssertEqual(gifts(), 3)
        let event = scene.live(EventEffect.self)!
        s.giftsEnabled = false
        event.updateGifts(scene)
        XCTAssertEqual(gifts(), 0)
        s.giftsEnabled = true
        event.updateGifts(scene)
        XCTAssertEqual(gifts(), 3)
        scene.setEvent(.diwali)
        XCTAssertEqual(gifts(), 0)
    }

    func testSecondaryDisplayAndOcclusion() {
        let scene = SnowScene(screenFrame: CGRect(x: 800, y: 0, width: 800, height: 600), isPrimary: false)
        let lower = VisibleWindow(id: 1, rect: CGRect(x: 720, y: 0, width: 500, height: 300))
        let front = VisibleWindow(id: 2, rect: CGRect(x: 900, y: 100, width: 120, height: 320))
        let other = VisibleWindow(id: 3, rect: CGRect(x: 0, y: 0, width: 300, height: 200))
        scene.updateWindows([front, lower, other], at: 1)
        XCTAssertEqual(scene.visibleWindows.count, 2)
        XCTAssertNil(scene.windows[3])
        XCTAssertEqual(scene.surface(under: 50, atOrBelow: 500).windowID, 1)
        XCTAssertEqual(scene.surface(under: 150, atOrBelow: 500).windowID, 2)
        XCTAssertNil(scene.surface(under: 150, atOrBelow: 370).windowID)
        scene.updateWindows([lower], at: 2)
        XCTAssertEqual(scene.surface(under: 150, atOrBelow: 370).windowID, 1)
        scene.updateWindows([], at: 125)
        XCTAssertNil(scene.surface(under: 150, atOrBelow: 500).windowID)
        XCTAssertTrue(scene.windows.isEmpty)
    }

    func testWeatherDownshift() {
        let scene = SnowScene(screenFrame: CGRect(x: 0, y: 0, width: 800, height: 600), isPrimary: false)
        let old = UserDefaults.standard.object(forKey: "intensity")
        defer { UserDefaults.standard.set(old, forKey: "intensity") }
        for kind in [WeatherKind.rain, .leaves, .petals, .fireflies] {
            Settings.shared.intensity = .heavy
            let weather = AmbientWeather(kind: kind, scene: scene)
            for _ in 0..<25 { _ = weather.update(dt: 0, t: 0, in: scene) }
            let high = weather.fallers
            Settings.shared.intensity = .light
            _ = weather.update(dt: 0, t: 0, in: scene)
            XCTAssertGreaterThan(weather.fallers, 0)
            XCTAssertLessThan(weather.fallers, high)
        }
    }

    private func withSavedDefaults(_ keys: [String], run: () -> Void) {
        let defaults = UserDefaults.standard
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
        keys.forEach { defaults.removeObject(forKey: $0) }
        run()
    }

    func testFestivalOverrideDates() {
        withSavedDefaults(["festivalDates"]) {
            UserDefaults.standard.set(["holi-2040": "03-19", "diwali-2040": "02-31"], forKey: "festivalDates")
            XCTAssertEqual(EventKind.on(date(2040, 3, 19)), .holi)
            XCTAssertNil(EventKind.festivalDate(.diwali, year: 2040))
        }
    }

    func testDirectFestivalSwitch() {
        withSavedDefaults(["weathers", "weather", "weathersBeforeEvent", "lightsMode", "lightsBeforeEvent", "cityName", "themeWallpaper"]) {
            let s = Settings.shared
            s.weathers = [.rain]
            s.lightsMode = .off
            let app = AppDelegate()
            app.applyEvent(.christmas)
            XCTAssertEqual(s.weathers, [.snow])
            XCTAssertEqual(s.lightsMode, .twinkle)
            app.applyEvent(.diwali)
            XCTAssertEqual(s.weathers, [.rain])
            XCTAssertEqual(s.lightsMode, .off)
            app.applyEvent(.easter)
            app.applyEvent(nil)
            XCTAssertEqual(s.weathers, [.rain])
        }
    }

    func testOutOfOrderWeatherAndCancellation() {
        withSavedDefaults(["cityName", "cityLat", "cityLon"]) {
            var replies: [([String: Any]?) -> Void] = []
            let service = WeatherService { _, done in replies.append(done) }
            defer { service.stop() }
            service.follow(city: "A") { _ in XCTFail("Stale lookup") }
            service.follow(city: "B") { _ in }
            replies[1](["results": [["name": "B", "latitude": 2.0, "longitude": 2.0]]])
            replies[0](["results": [["name": "A", "latitude": 1.0, "longitude": 1.0]]])
            XCTAssertEqual(Settings.shared.cityName, "B")
            service.onChange = { _ in XCTFail("Cancelled forecast") }
            service.stop()
            replies[2](["current": ["weather_code": 61]])
            XCTAssertNil(Settings.shared.cityName)
        }
    }
}
