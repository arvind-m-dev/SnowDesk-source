import AppKit
import SpriteKit
import ServiceManagement
import SceneKit
import Metal
import Carbon

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var overlays: [(window: NSWindow, scene: SnowScene)] = []
    private var statusItem: NSStatusItem!
    private let settings = Settings.shared
    private let room = CozyRoom()
    private let decor = DesktopDecor()
    private var clickMonitor: Any?
    private var calendarTimer: Timer?
    private var hideKey: HotKey?
    private var hiddenAll = false
    private lazy var pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)

    var scenes: [SnowScene] { overlays.map(\.scene) }
    private var primary: SnowScene? { overlays.first?.scene }

    func applicationDidFinishLaunching(_ notification: Notification) {
        pressure.setEventHandler {
            Bake.clearCache()
            Models3D.clearCache()
            Snowcat3D.clearCache()
        }
        pressure.resume()
        decor.onFireChange = { [weak self] in
            guard let self else { return }
            self.primary?.treeTargets = self.decor.treeTargets
            self.primary?.setFireWarmth(at: self.decor.fireX.map { $0 + (Displays.home?.frame.minX ?? 0) })
        }
        NotificationCenter.default.addObserver(self, selector:#selector(changedSetting(_:)),
            name:Notification.Name("SnowDeskSettingsChanged"),object:nil)
        // Review a model independently without starting another desktop overlay.
        if let i = CommandLine.arguments.firstIndex(of:"--portrait-preview") {
            studio.window.title = "SnowDesk  ·  Character Studio Preview"
            studio.show()
            if i+1 < CommandLine.arguments.count {
                studio.load(URL(fileURLWithPath:CommandLine.arguments[i+1]))
            }
            return
        }
        buildOverlays()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "SnowDesk")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // Clicks anywhere (for presents and double-click-to-thaw). Mouse monitoring needs no special permission.
        // Plain clicks reach apps even while the cat watches the cursor.
        // ⌘ over an object (snowman, present...) is caught by the overlay itself so it can be dragged.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] e in
            guard let self, !self.hiddenAll, !self.asleep, !self.manuallyPaused else { return }
            let p = NSEvent.mouseLocation
            if e.modifierFlags.contains(.command) { self.scenes.filter { !$0.isPaused }.forEach { $0.handleClick(globalPoint: p, count: e.clickCount) } }
            if e.modifierFlags.intersection([.command,.control,.option,.shift]).isEmpty && e.clickCount == 1 {
                for scene in self.scenes where !scene.isPaused && scene.screenFrame.contains(p) {
                    let local = CGPoint(x:p.x-scene.screenFrame.minX,y:p.y-scene.screenFrame.minY)
                    for case let cat as CatTraversal in scene.effects.reversed() {
                        if cat.tease(at:local,in:scene) { break }
                    }
                }
            }
            if e.clickCount >= 2 { self.scenes.forEach { $0.thawFrost() } }     // a double-click thaws every display
        }

        // Rest completely while the screen sleeps or is locked; follow Low Power Mode.
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(activityChanged(_:)), name: NSWorkspace.screensDidSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(activityChanged(_:)), name: NSWorkspace.screensDidWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(activityChanged(_:)), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        ws.addObserver(self, selector: #selector(activityChanged(_:)), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        let dn = DistributedNotificationCenter.default()
        dn.addObserver(self, selector: #selector(activityChanged(_:)), name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
        dn.addObserver(self, selector: #selector(activityChanged(_:)), name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applyPerformance), name: .NSProcessInfoPowerStateDidChange, object: nil)

        // ⌃⌥S hides or shows everything.
        hideKey = HotKey(keyCode: UInt32(kVK_ANSI_S), modifiers: UInt32(controlKey | optionKey)) { [weak self] in self?.toggleHidden() }

        WeatherService.shared.onChange = { [weak self] kind in self?.setWeather(kind, fromService: true) }
        WeatherService.shared.start()
        if settings.roomShown { room.show() }
        applyDecor()
        checkCalendar()
        // Seasons and festivals change with the date: look again every hour.
        calendarTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in self?.checkCalendar() }
        screenTimer = Timer.scheduledTimer(withTimeInterval: 0.25,repeats:true) { [weak self] _ in self?.checkFullScreen() }
        checkFullScreen()
        runDevArguments()
    }

    // MARK: - Developer flags (for testing without screen recording)
    //   --demo santa,bury,plough,frost,fire,lights,globe,room,rain,...   run actions at launch
    //   --snapshot DIR SECONDS                                          save what SnowDesk draws as PNGs
    //   --render-wallpapers DIR                                         paint all wallpapers at 1920×1080 and quit

    private func runDevArguments() {
        if CommandLine.arguments.contains("--character-studio") { openPortraitStudio() }
        let args = ProcessInfo.processInfo.arguments
        func value(_ flag: String, _ k: Int = 1) -> String? {
            guard let i = args.firstIndex(of: flag), i + k < args.count else { return nil }
            return args[i + k]
        }
        if args.contains("--request-access") {
            log("Accessibility granted=\(UIPerches.requestAccess())")
        }
        if args.contains("--trace-pets") {
            var remaining = 150
            Timer.scheduledTimer(withTimeInterval:1,repeats:true) { [weak self] timer in
                remaining -= 1
                guard remaining > 0, let self, let scene = self.primary else { timer.invalidate(); return }
                let tabs = scene.individualTabs
                let tabCount = scene.windowOrder.filter { $0.tabOwner != nil }.count
                if let cat = scene.effect(of:CatTraversal.self) {
                    let id = cat.standingOn ?? 0
                    self.log("AX=\(UIPerches.trusted) tabs=\(tabs.count) bars=\(tabCount) cat=\(cat.mode) poses=\(cat.poseCount) x=\(Int(cat.position.x)) y=\(Int(cat.position.y)) shelf=\(id) onTab=\(tabs.contains(id)) toy=\(scene.playBall.toy.rawValue) ballHits=\(scene.playBall.hits) visitor=\(scene.visitors.kind?.rawValue ?? "none")")
                }
            }
        }
        if let dir = value("--render-wallpapers") {
            for i in Wallpapers.names.indices {
                if let img = Wallpapers.render(i, w: 1920, h: 1080) { savePNG(img, URL(fileURLWithPath: dir).appendingPathComponent("wallpaper-\(i).png")) }
            }
            NSApp.terminate(nil)
            return
        }
        if let path = value("--render-snowcat") {
            let frames = Snowcat3D(width: 420).frames()
            if let cg = frames.first?.cgImage() { savePNG(cg, URL(fileURLWithPath: path)) }
            NSApp.terminate(nil)
            return
        }
        if let list = value("--demo") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
                for a in list.split(separator: ",").map(String.init) {
                    switch a {
                    case "panel": openPanel()
                    case "cat-pack":
                        if let scene = primary {
                            for p in PetRegistry.shared.profiles where p.species == "cat" && !p.isKitten && !scene.pets.contains(where: { $0.profile.id == p.id }) {
                                scene.add(CatTraversal(scene,profile:p))
                            }
                        }
                    case "cat-browser", "cat-jumps":
                        guard let scene = primary, let cat = scene.effect(of:CatTraversal.self) else { continue }
                        let browser = a == "cat-browser"
                        let browsers: Set<String> = ["com.google.Chrome","com.apple.Safari","org.mozilla.firefox","com.microsoft.edgemac","com.brave.Browser"]
                        var apps: [pid_t:String] = [:]
                        var attempts = 0
                        var first: CGWindowID?
                        var jumped = false
                        var crossing = false
                        var nextTarget = 0
                        Timer.scheduledTimer(withTimeInterval:0.1,repeats:true) { [weak self, weak scene, weak cat] timer in
                            guard let self, let scene, let cat, attempts < 900 else { timer.invalidate(); return }
                            guard !scene.isPaused else { return }
                            attempts += 1
                            if crossing && cat.mode == .jump { jumped = true }
                            // Check actual landings immediately. Only plan one route per
                            // half-second, even if Chrome has many unreachable tabs.
                            if let id = cat.standingOn, let window = scene.windowOrder.first(where:{ $0.id == id }) {
                                if browser, scene.individualTabs.contains(id), let owner = window.tabOwner,
                                   let pid = scene.windowOrder.first(where:{ $0.id == owner })?.pid,
                                   let app = NSRunningApplication(processIdentifier:pid)?.bundleIdentifier,
                                   browsers.contains(app) {
                                    self.log("Confirmed landing on AX tab \(id) in \(app)")
                                    timer.invalidate()
                                    return
                                }
                                if !browser && scene.individualTabs.contains(id) {
                                    if let first, first != id, jumped {
                                        self.log("Confirmed jump from tab \(first) to \(id)")
                                        timer.invalidate()
                                        return
                                    }
                                    if first != id { first = id; crossing = false; jumped = false }
                                    if !crossing && [.rest,.stroll,.shake,.observe].contains(cat.mode) {
                                        crossing = cat.crossWindow(scene)
                                    }
                                    return
                                }
                            }
                            guard attempts % 5 == 0, !crossing, !cat.hasDestination,
                                  [.rest,.peek,.stroll,.observe].contains(cat.mode) else { return }
                            let tabIDs = scene.individualTabs
                            let targets = scene.windowOrder.filter { window in
                                if !browser { return tabIDs.contains(window.id) }
                                guard tabIDs.contains(window.id), let owner = window.tabOwner,
                                      let pid = scene.windowOrder.first(where:{ $0.id == owner })?.pid else { return false }
                                if apps[pid] == nil { apps[pid] = NSRunningApplication(processIdentifier:pid)?.bundleIdentifier }
                                return browsers.contains(apps[pid] ?? "")
                            }
                            guard !targets.isEmpty else { return }
                            let w = targets[nextTarget % targets.count]
                            nextTarget += 1
                            guard let rect = scene.windows[w.id]?.rect else { return }
                            let edge = cat.position.x < rect.midX ? rect.minX+18 : rect.maxX-18
                            _ = cat.explore(scene,near:CGPoint(x:edge,y:rect.maxY))
                        }
                    case "cat-mouse", "cat-visitor", "cat-toy", "cat-yarn":
                        guard let scene = primary, let cat = scene.effect(of:CatTraversal.self) else { continue }
                        cat.drag(to:CGPoint(x:scene.size.width*0.5,y:10),in:scene)
                        cat.release(in:scene)
                        // Wait for the landing and shake to finish, even at low frame rates.
                        var remaining = 100
                        Timer.scheduledTimer(withTimeInterval:0.1,repeats:true) { [weak scene, weak cat] timer in
                            guard let scene, let cat, remaining > 0 else { timer.invalidate(); return }
                            guard !scene.isPaused else { return }
                            remaining -= 1
                            guard cat.canChaseBall, !scene.playBall.active, scene.visitors.kind == nil else { return }
                            timer.invalidate()
                            if a == "cat-yarn" {
                                // The toy bag contains one of each kind in random order.
                                // Select yarn before presenting the first frame of this demo.
                                for _ in PlayBall.Toy.allCases {
                                    scene.playBall.drop(for:cat,in:scene)
                                    if scene.playBall.toy == .yarn { break }
                                    scene.playBall.clear()
                                }
                            } else if a == "cat-toy" { scene.playBall.drop(for:cat,in:scene) }
                            else { scene.visitors.appear(a == "cat-mouse" ? .mouse : .bird,near:cat,in:scene) }
                        }
                    case "cat-tab", "cat-climb":
                        if let scene = primary { _ = scene.effect(of:CatTraversal.self)?.explore(scene) }
                    case "cat-nap": primary?.pets.forEach { $0.nap() }
                    case "cat-steal":
                        if let sc = primary {
                            sc.snowmen.build(.classic,in:sc,at:sc.size.width/2)
                            DispatchQueue.main.asyncAfter(deadline:.now()+2) { _ = sc.effect(of:CatTraversal.self)?.fetch(sc) }
                        }
                    case "santa": primary?.callSanta()
                    case "bury": bury()
                    case "plough": plough()
                    case "snowman":
                        guard let sc = primary, let sm = sc.effect(of: SnowmanSystem.self) else { break }
                        for (k, r) in [CGFloat(26), 20, 15].enumerated() {
                            DispatchQueue.main.asyncAfter(deadline: .now() + Double(k) * 1.5) {
                                sm.testDrop(at: CGPoint(x: sc.size.width * 0.3, y: sc.size.height * 0.6), radius: r, vel: .zero, thrown: false, in: sc)
                            }
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { self.log("snowman: \(sm.summary)") }
                    case "snowball":
                        guard let sc = primary, let sm = sc.effect(of: SnowmanSystem.self) else { break }
                        sm.testDrop(at: CGPoint(x: sc.size.width * 0.2, y: sc.size.height * 0.5), radius: 18,
                                    vel: CGVector(dx: 900, dy: -300), thrown: true, in: sc)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.log("snowball: \(sm.summary) chunks=\(sc.chunks.count)") }
                    case "present":
                        guard let sc = primary else { break }
                        let p = PresentEffect(at: CGPoint(x: sc.size.width * 0.5, y: sc.size.height * 0.7), vx: 0, scene: sc)
                        sc.add(p)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                            self.log("present: perched=\(p.isPerched) at=\(p.position)")
                            let g = CGPoint(x: p.position.x + sc.screenFrame.minX, y: p.position.y + 10 + sc.screenFrame.minY)
                            sc.handleClick(globalPoint: g, count: 1)
                            self.log("present: opened=\(p.isOpened)")
                        }
                    case "thaw":
                        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [self] in
                            scenes.forEach { $0.handleClick(globalPoint: CGPoint(x: $0.screenFrame.midX, y: $0.screenFrame.midY), count: 2) }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { self.log("thaw: frozen=\(self.primary?.isFrozen ?? false)") }
                        }
                    case "clear": clearSnow()
                    case "follow":
                        WeatherService.shared.follow(city: "Oslo") { r in
                            self.log("follow: \(r)")
                            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                                self.log("follow: summary=\(WeatherService.shared.lastSummary ?? "nil") sceneWeather=\(self.primary?.weather.rawValue ?? "")")
                            }
                        }
                    case "decorate":
                        room.show()
                        log("decorate: ornaments=\(room.testDecorate())")
                    case "deep": scenes.forEach { sc in for c in 0..<sc.ground.count { sc.ground.add(c, 26 + 6 * sin(CGFloat(c) * 0.05)) } }
                    case "frost": freeze()
                    case "fire": decor.apply(fire: true, trees: settings.treeStyle)
                    case "lights": scenes.forEach { $0.setLights(.twinkle) }
                    case "globe": globe()
                    case "room": room.show()
                    case "skater": primary?.sendRider(.skater)
                    case "skier": primary?.sendRider(.skier)
                    case "forest": settings.treeStyle = 2; applyDecor()
                    case "grabtest":
                        guard let sc = primary, let win = overlays.first?.window else { break }
                        sc.snowmen.build(.classic, in: sc, at: 300)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                            self.log("grab: ignoresMouse(before)=\(win.ignoresMouseEvents)")
                            let p0 = sc.perched.last!.node.position
                            func ev(_ t: NSEvent.EventType, _ p: CGPoint) -> NSEvent {
                                NSEvent.mouseEvent(with: t, location: p, modifierFlags: .command, timestamp: 0, windowNumber: win.windowNumber,
                                                   context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                            }
                            let a = CGPoint(x: p0.x, y: p0.y + 20)
                            sc.mouseDown(with: ev(.leftMouseDown, a))
                            sc.mouseDragged(with: ev(.leftMouseDragged, CGPoint(x: 700, y: 500)))
                            sc.mouseDragged(with: ev(.leftMouseDragged, CGPoint(x: 900, y: 600)))
                            sc.mouseUp(with: ev(.leftMouseUp, CGPoint(x: 900, y: 600)))
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                                let p = sc.perched.last!
                                self.log("grab: from=\(p0) to=\(p.node.position) window=\(p.windowID.map(String.init) ?? "ground") count=\(sc.snowmen.count)")
                                sc.mouseDown(with: ev(.leftMouseDown, CGPoint(x: p.node.position.x, y: p.node.position.y + 20)))
                                sc.mouseUp(with: ev(.leftMouseUp, CGPoint(x: p.node.position.x, y: p.node.position.y + 20)))
                                self.log("grab: after cmd-click count=\(sc.snowmen.count) ignoresMouse=\(win.ignoresMouseEvents)")
                            }
                        }
                    case "hidetest":
                        toggleHidden()
                        log("hide: visible=\(overlays.map { $0.window.isVisible }) paused=\(scenes.map(\.isPaused))")
                        toggleHidden()
                        log("show: visible=\(overlays.map { $0.window.isVisible }) paused=\(scenes.map(\.isPaused))")
                    case "sledder": primary?.sendRider(.sledder)
                    case "birds": scenes.forEach { $0.setScenery([.birds, .butterflies]) }
                    case "bats": scenes.forEach { $0.setScenery([.birds, .bats]) }
                    case "stress":
                        // Everything on, events cycling, riders and snowmen; logs node counts and memory.
                        scenes.forEach { $0.setScenery(Set(Scenery.allCases)); $0.weathers = [.snow, .rain, .leaves, .mist] }
                        var k = 0
                        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
                            guard let self, let sc = self.primary else { return }
                            k += 1
                            if k % 2 == 0 { sc.setEvent(EventKind.allCases[(k / 2) % EventKind.allCases.count]) }
                            sc.sendRider(k % 3 == 0 ? .sledder : .skier)
                            sc.snowmen.build(SnowmanStyle.allCases[k % SnowmanStyle.allCases.count], in: sc)
                            if k % 4 == 0 { sc.snowGlobe() }
                            if k % 5 == 0 { self.toggleHidden(); self.toggleHidden() }
                            var nodes = 0
                            sc.enumerateChildNodes(withName: "//*") { _, _ in nodes += 1 }
                            var info = mach_task_basic_info()
                            var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
                            _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count) } }
                            self.log("stress t=\(k * 10)s nodes=\(nodes) effects=\(sc.effects.count) perched=\(sc.perched.count) flakes=\(sc.flakes.count) chunks=\(sc.chunks.count) rssMB=\(info.resident_size / 1_048_576)")
                        }
                    case "river": settings.scenery.insert(.river); applyDecor()
                    case let x where x.hasPrefix("season-"):
                        if let se = Season(rawValue: String(x.dropFirst(7))) { applySeason(se, wallpaper: false) }
                    case let x where x.hasPrefix("event-"):
                        if let ev = EventKind(rawValue: String(x.dropFirst(6))) { scenes.forEach { $0.setEvent(ev) } }
                    case let x where x.hasPrefix("snowmen"):
                        if let sc = primary {
                            for (i, st) in SnowmanStyle.allCases.enumerated() where st != .melting {
                                sc.snowmen.build(st, in: sc, at: sc.size.width * (0.08 + CGFloat(i) * 0.15))
                            }
                        }
                    case let x where x.hasPrefix("weathers-"):
                        let ks = Set(x.dropFirst(9).split(separator: "+").compactMap { WeatherKind(rawValue: String($0)) })
                        scenes.forEach { $0.weathers = ks }
                    default: if let k = WeatherKind(rawValue: a) { scenes.forEach { $0.weather = k } }
                    }
                }
            }
        }
        if let dir = value("--snapshot") {
            let delay = Double(value("--snapshot", 2) ?? "") ?? 6
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
                for (i, sc) in scenes.enumerated() {
                    for cat in sc.pets.compactMap({ $0 as? CatTraversal }) {
                        log("cat \(cat.profile.id) \(cat.mode) \(cat.position)")
                    }
                    log("overlay fps=\(sc.view?.preferredFramesPerSecond ?? 0) actors=\(sc.animalStage.actors.childNodes.count)")
                    if let cats = sc.animalStage.motion {
                        log("motion cats=\(cats.count) glides=\(cats.glides)")
                    }
                    log("ball active=\(sc.playBall.active) hits=\(sc.playBall.hits)")
                    log("tab ledges=\(sc.windowOrder.filter { $0.tabOwner != nil }.count) exact=\(UIPerches.precise && UIPerches.trusted)")
                    let kinds = sc.effects.map { String(describing: type(of: $0)) }
                    let bats = sc.perched.filter { abs($0.node.zRotation - .pi) < 0.01 }.count
                    log("scene\(i): hangingBats=\(bats) perchedNodes=\(sc.perched.count)")
                    log("scene\(i): flakes=\(sc.flakes.count) chunks=\(sc.chunks.count) perched=\(sc.perched.count) slope=\(sc.ground.maxSlope) ploughs=\(sc.ground.ploughsActive) windows=\(sc.visibleWindows.count) effects=\(kinds)")
                }
                for (i, o) in overlays.enumerated() {
                    guard let view = o.window.contentView as? SKView,
                          let img = view.texture(from: o.scene, crop: o.scene.frame)?.cgImage() else { continue }
                    savePNG(img, URL(fileURLWithPath: dir).appendingPathComponent("overlay-\(i).png"), backdrop: true, view:view)
                }
                if let bar = panel?.titlebarAccessoryViewControllers.first?.view,
                   let image = bar.bitmapImageRepForCachingDisplay(in:bar.bounds) {
                    bar.cacheDisplay(in:bar.bounds,to:image)
                    if let cg = image.cgImage { savePNG(cg,URL(fileURLWithPath:dir).appendingPathComponent("actions.png")) }
                }
                if let content = panel?.contentView, let image = content.bitmapImageRepForCachingDisplay(in:content.bounds) {
                    content.cacheDisplay(in:content.bounds,to:image)
                    if let cg = image.cgImage { savePNG(cg,URL(fileURLWithPath:dir).appendingPathComponent("panel.png")) }
                }
                room.snapshot().map { savePNG($0, URL(fileURLWithPath: dir).appendingPathComponent("room.png")) }
                decor.snapshot().map { savePNG($0, URL(fileURLWithPath: dir).appendingPathComponent("decor.png"), backdrop: true) }
            }
        }
    }

    private func log(_ s: String) { FileHandle.standardError.write((s + "\n").data(using: .utf8)!) }

    private func savePNG(_ img: CGImage, _ url: URL, backdrop: Bool = false, view: SKView? = nil) {
        var out = img
        if backdrop, let ctx = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            ctx.setFillColor(CGColor(srgbRed: 0.25, green: 0.3, blue: 0.4, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: img.width, height: img.height))
            // Draw the real window outlines so piles can be judged against them.
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.35))
            let sx = CGFloat(img.width) / (primary?.size.width ?? 1)
            for w in primary?.visibleWindows ?? [] { ctx.stroke(w.rect.applying(CGAffineTransform(scaleX: sx, y: sx)), width: 2) }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
            if let view {
                for v in view.subviews.compactMap({ $0 as? PetViewport }) where !v.isHidden {
                    guard let pet = v.snapshot().cgImage(forProposedRect:nil, context:nil, hints:nil) else { continue }
                    var f = v.frame
                    if view.isFlipped { f.origin.y = view.bounds.height-f.maxY }
                    ctx.draw(pet,in:f.applying(CGAffineTransform(scaleX:CGFloat(img.width)/view.bounds.width,
                                                               y:CGFloat(img.height)/view.bounds.height)))
                }
                for cats in view.subviews.compactMap({ $0 as? CatMotionView }) {
                    cats.drawSnapshot(in:ctx,scale:CGSize(width:CGFloat(img.width)/view.bounds.width,
                                                         height:CGFloat(img.height)/view.bounds.height))
                }
            }
            out = ctx.makeImage() ?? img
        }
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, out, nil)
        CGImageDestinationFinalize(dest)
    }

    // MARK: - Overlays (one per screen)

    private func buildOverlays() {
        // Keep long-lived toggles across rebuilds.
        fullScreenIDs.removeAll()
        for o in overlays {                     // shut the old ones down properly (mic, effects, window)
            o.scene.pets.forEach { $0.detach() }
            o.scene.setLights(.off)
            Retire.window(o.window)
        }
        overlays = []
        let skip = ProcessInfo.processInfo.arguments.contains("--skip-overlay")   // dev: isolate window issues
        for (i, screen) in Displays.active.enumerated() where !skip {
            let frame = screen.frame
            // A non-activating panel: even when it briefly catches a ⌘-drag it never takes focus from your app.
            let window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.hidesOnDeactivate = false
            window.becomesKeyOnlyIfNeeded = true
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.ignoresMouseEvents = true                      // fully click-through
            // Above app windows (and floating ones like picture-in-picture) but just below the Dock and menu bar,
            // so an auto-hiding Dock still slides up and is never covered by snow.
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
            window.collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle]   // hidden during Mission Control
            window.isReleasedWhenClosed = false

            let view = OverlaySKView(frame: NSRect(origin: .zero, size: frame.size))
            view.allowsTransparency = true
            view.ignoresSiblingOrder = true
            view.preferredFramesPerSecond = Performance.current == .smooth ? 60 : frameBudget.fps

            let scene = SnowScene(screenFrame: frame, isPrimary: i == 0)
            scene.safeTop = max(screen.safeAreaInsets.top,frame.maxY-screen.visibleFrame.maxY)
            scene.enabled = settings.snowing
            scene.weathers = settings.weathers
            scene.targetFlakes = settings.intensity.flakeCount
            view.presentScene(scene)

            window.contentView = view
            window.setFrame(frame, display: true)
            window.orderFrontRegardless()
            overlays.append((window, scene))
            scene.animalStage.setRate(view.preferredFramesPerSecond)
            CatMenu.attach(to: scene)
            scene.syncCicadas()

            if settings.lightsMode != .off { scene.setLights(settings.lightsMode) }
            DispatchQueue.main.async { [settings] in
                scene.setScenery(settings.scenery)
                scene.setEvent(settings.activeEvent)
            }
            if hiddenAll { window.orderOut(nil) }
            if hiddenAll || asleep || manuallyPaused { scene.isPaused = true; view.isPaused = true }
        }
    }

    @objc func screensChanged() {
        buildOverlays()
        room.rebuildForScreenChange()
        updatePaused()
        decor.rebuildForScreenChange(fire: settings.fireplace, trees: settings.treeStyle, river: settings.scenery.contains(.river), season: settings.season)
        applyDecor()
        decor.setHidden(hiddenAll)
    }

    /// Fireplace and trees sit on the desktop layer, behind all app windows.
    private func applyDecor() {
        if ProcessInfo.processInfo.arguments.contains("--skip-decor") { return }
        decor.apply(fire: settings.fireplace, trees: settings.treeStyle, river: settings.scenery.contains(.river), season: settings.season)
        decor.setHidden(hiddenAll)
        decor.setPaused(hiddenAll || asleep || manuallyPaused)
    }

    // MARK: - Menu (rebuilt every time it opens, so checkmarks are always current)

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let hide = item(hiddenAll ? "Show All" : "Hide All", #selector(toggleHidden))
        if hideKey?.registered == true { hide.keyEquivalent = "s" }
        else { hide.toolTip = "System shortcut unavailable" }
        hide.keyEquivalentModifierMask = [.control, .option]
        menu.addItem(item("Open Control Panel", #selector(openPanel)))
        menu.addItem(item("Character Studio…", #selector(openPortraitStudio)))
        menu.addItem(hide)
        menu.addItem(item(manuallyPaused ? "Resume" : "Pause", #selector(togglePause)))
        menu.addItem(NSMenuItem(title:"Quit",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q"))
    }

    private(set) var panel: NSWindow?
    private var manuallyPaused = false
    private var fullScreenIDs = Set<ObjectIdentifier>()
    private var screenTimer: Timer?
    private var nextCoverCheck: TimeInterval = 0
    private var frameBudget = FrameBudget()

    private lazy var studio = PortraitStudio { [weak self] in self?.primary }
    @objc func openPortraitStudio() { studio.show() }

    @objc func openPanel() {
        if panel == nil { panel = ControlPanel.window(app: self); installPalette() }
        NSApp.activate(ignoringOtherApps:true)
        panel?.makeKeyAndOrderFront(nil)
    }

    private var queuedWildlife: DispatchWorkItem?
    private var changedWildlife = Set<Scenery>()
    @objc func changedSetting(_ note: Notification) {
        guard let key = note.object as? String else { return }
        if let p = PetRegistry.shared.profiles.first(where: { p in
            ["Shown","Energy","Size","Outfit","Fur"].contains { p.key($0) == key }
        }) {
            if key == p.key("Fur") {
                (primary?.pets.first { $0.profile.id == p.id } as? CatTraversal)?.recolor()
            } else if key == p.key("Size") {
                primary?.pets.first { $0.profile.id == p.id }?.resize()
                if p.id == "midnight" { primary?.cat?.resize() }
            } else if key == p.key("Energy") {
                if p.id == "midnight" { primary?.cat?.energy = p.energyFactor }
            } else if let scene = primary {
                if p.id == "midnight" && key == p.key("Outfit") { scene.setCat(false) }
                PetRegistry.shared.sync(scene,replacing:p.id)
            }
            return
        }
        switch key {
        case "catCursorPlay":
            let enabled = UserDefaults.standard.bool(forKey:key)
            scenes.forEach { $0.cursorPlayEnabled = enabled }
        case "catBallSize": primary?.playBall.resize()
        case "catBall": if !PlayBall.enabled { primary?.playBall.clear() }
        case "catCount": if let scene = primary { PetRegistry.shared.sync(scene) }
        case "cicadasShown","cicadasCount": scenes.forEach { $0.syncCicadas() }
        case "toggleLogin": toggleLogin()
        case "catExactTabs": if UIPerches.precise { UIPerches.requestAccess() }
        case "toggleLedges": toggleUIPerches()
        case "lightweightCat": if let scene = primary { PetRegistry.shared.sync(scene) }
        case "cp.birdsAmount","cp.batsAmount","cp.butterfliesAmount":
            changedWildlife.insert(key == "cp.birdsAmount" ? .birds : key == "cp.batsAmount" ? .bats : .butterflies)
            queuedWildlife?.cancel()
            let job = DispatchWorkItem { [weak self] in
                guard let self else { return }
                let scenery = self.settings.scenery
                let remaining = scenery.subtracting(self.changedWildlife)
                self.changedWildlife.removeAll()
                for scene in self.scenes {
                    scene.setScenery(remaining)
                    scene.setScenery(scenery)
                }
            }
            queuedWildlife = job
            DispatchQueue.main.asyncAfter(deadline:.now()+0.18,execute:job)
        case "scenery":
            scenes.forEach { $0.setScenery(settings.scenery) }
            applyDecor()
        case "weathers":
            WeatherService.shared.stop()
            UserDefaults.standard.removeObject(forKey:"weathersBeforeEvent")
            scenes.forEach { $0.weathers = settings.weathers }
        case "snowing": scenes.forEach { $0.enabled = settings.snowing }
        case "intensity","performance": applyPerformance()
        case "giftsEnabled": refreshGifts()
        case "greetingsEnabled","customGreeting": replayGreeting()
        case "eventChoice":
            applyEvent(settings.activeEvent)
            UserDefaults.standard.set(settings.activeEvent?.rawValue ?? "",forKey:"lastEvent")
        case "season":
            settings.autoSeason = false
            applySeason(settings.season,wallpaper:settings.themeWallpaper)
        case "autoSeason": if settings.autoSeason { checkCalendar(force:true) }
        case "fireplace","treeStyle": applyDecor()
        case "lightsMode":
            UserDefaults.standard.removeObject(forKey:"lightsBeforeEvent")
            scenes.forEach { $0.setLights(settings.lightsMode) }
        case "roomShown": settings.roomShown ? room.show() : room.hide()
        case "roomTheme": room.setTheme(settings.roomTheme)
        case "sounds": Sound.shared.soundsChanged()
        case "displayID": screensChanged()
        default: break
        }
    }

    @objc func togglePause() {
        manuallyPaused.toggle()
        updatePaused()
    }

    private func checkFullScreen() {
        guard !hiddenAll, !asleep, !manuallyPaused else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let mode = Performance.current
        // React to CPU bursts without increasing WindowServer polling.
        if now >= nextCoverCheck {
            nextCoverCheck = now + 0.74
            // Share a recent scene poll. Covered displays still poll independently.
            let snapshot = WindowTracker.snapshot(interval:max(mode.poll,0.22))
            let ids = Set(scenes.filter { DesktopSurfaces.covers($0.screenFrame,windows:snapshot) }.map(ObjectIdentifier.init))
            if ids != fullScreenIDs {
                fullScreenIDs = ids
                updatePaused()
            }
        }
        guard fullScreenIDs.count < overlays.count, mode != .smooth else { return }
        let previous = frameBudget.fps
        let rate = frameBudget.sample(wall:now,cpu:FrameBudget.processSeconds(),mode:mode)
        for overlay in overlays where overlay.scene.animalStage.motion?.poseRate != frameBudget.poseRate {
            overlay.scene.animalStage.motion?.poseRate = frameBudget.poseRate
        }
        guard rate != previous else { return }
        for overlay in overlays {
            if let view = overlay.window.contentView as? SKView, view.preferredFramesPerSecond != rate {
                view.preferredFramesPerSecond = rate
            }
            overlay.scene.animalStage.setRate(rate)
        }
    }

    func item(_ title: String, _ action: Selector, on: Bool = false) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: action, keyEquivalent: "")
        it.target = self
        it.state = on ? .on : .off
        return it
    }

    // MARK: - Actions

    @objc func toggleEnabled() {
        settings.snowing.toggle()
        scenes.forEach { $0.enabled = settings.snowing }
    }

    @objc func pickWeather(_ sender: NSMenuItem) {
        let k = WeatherKind.allCases[sender.tag]
        UserDefaults.standard.removeObject(forKey: "weathersBeforeEvent")      // the user's own choice now wins
        WeatherService.shared.stop()
        var set = settings.weathers
        if k == .clear {
            set = []
        } else if settings.mixWeathers {
            if set.contains(k) { set.remove(k) } else { set.insert(k) }
        } else {
            set = [k]
        }
        setWeathers(set)
    }

    private func setWeather(_ kind: WeatherKind, fromService: Bool) {
        if !fromService { WeatherService.shared.stop() }
        UserDefaults.standard.removeObject(forKey: "weathersBeforeEvent")
        setWeathers(kind == .clear ? [] : [kind])
    }

    private func setWeathers(_ set: Set<WeatherKind>) {
        settings.weathers = set
        scenes.forEach { $0.weathers = set }
    }

    @objc func setPerformance(_ sender: NSMenuItem) {
        Performance.chosen = Performance(rawValue: sender.tag) ?? .balanced
        applyPerformance()
    }

    @objc func applyPerformance() {
        DispatchQueue.main.async { [self] in
            room.updatePerformance()
            let p = Performance.current
            for o in overlays {
                let rate = p == .smooth ? p.fps : min(frameBudget.fps, p == .saver ? 12 : 30)
                (o.window.contentView as? SKView)?.preferredFramesPerSecond = rate
                o.scene.animalStage.setRate(rate)
                o.scene.pollInterval = p.poll
                o.scene.targetFlakes = settings.intensity.flakeCount
            }
        }
    }

    private var inactivity = Inactivity()
    private var asleep: Bool { inactivity.paused }
    @objc func activityChanged(_ notification: Notification) {
        inactivity.receive(notification.name)
        updatePaused()
    }

    /// Nothing is drawn while hidden, asleep or locked, so SpriteKit stops entirely (no CPU, no GPU).
    private func updatePaused() {
        frameBudget.reset()
        let globalStop = hiddenAll || asleep || manuallyPaused
        for o in overlays {
            let covered = fullScreenIDs.contains(ObjectIdentifier(o.scene))
            let stop = globalStop || covered
            if stop { o.scene.cancelGrab() }
            else if Performance.current != .smooth {
                (o.window.contentView as? SKView)?.preferredFramesPerSecond = frameBudget.fps
                o.scene.animalStage.setRate(frameBudget.fps)
                o.scene.animalStage.motion?.poseRate = frameBudget.poseRate
            }
            // Set the wake rate before showing the window and scheduling
            // the first redraw. Avoid repeatedly ordering a hidden panel out.
            if hiddenAll || covered {
                if o.window.isVisible { o.window.orderOut(nil) }
            } else if !o.window.isVisible { o.window.orderFrontRegardless() }
            o.scene.isPaused = stop
            (o.window.contentView as? SKView)?.isPaused = stop
        }
        let stop = globalStop || primary.map { fullScreenIDs.contains(ObjectIdentifier($0)) } == true
        decor.setPaused(stop)
        room.updateVisibility(hidden: hiddenAll, paused: stop)
        MicBeat.shared.suspended = globalStop || fullScreenIDs.count == scenes.count
        Sound.shared.setPaused(stop)
    }

    @objc func toggleHidden() {
        hiddenAll.toggle()
        for o in overlays {
            if hiddenAll { o.window.orderOut(nil) } else { o.window.orderFrontRegardless() }
        }
        decor.setHidden(hiddenAll)
        updatePaused()
    }

    @objc func toggleMix() { settings.mixWeathers.toggle() }

    // MARK: Seasons, events, nature

    /// Dress everything for a season: weather, scenery, trees, river and (optionally) wallpaper.
    private func applySeason(_ se: Season, wallpaper: Bool) {
        settings.season = se
        if !settings.snowing && !WeatherService.shared.isFollowing { settings.snowing = true; scenes.forEach { $0.enabled = true } }
        // A city owns the weather until stopped. Seasons still control scenery.
        if !WeatherService.shared.isFollowing {
            let defaults = UserDefaults.standard
            if defaults.object(forKey: "weathersBeforeEvent") != nil {
                defaults.set(se.weathers.map(\.rawValue), forKey: "weathersBeforeEvent")
            } else {
                setWeathers(se.weathers)
            }
        }
        settings.scenery = se.scenery
        scenes.forEach { $0.setScenery(se.scenery) }
        if settings.treeStyle == 0 { settings.treeStyle = 2 }
        applyDecor()
        if wallpaper { setWallpaper(settings.activeEvent?.wallpaper ?? se.wallpaper) }
    }

    @objc func pickSeason(_ sender: NSMenuItem) {
        settings.autoSeason = false
        applySeason(Season.allCases[sender.tag], wallpaper: settings.themeWallpaper)
    }

    @objc func toggleAutoSeason() {
        settings.autoSeason.toggle()
        if settings.autoSeason { checkCalendar(force: true) }
    }

    @objc func toggleThemeWallpaper() { settings.themeWallpaper.toggle() }

    func applyEvent(_ ev: EventKind?) {
        scenes.forEach { $0.setEvent(ev) }
        let ud = UserDefaults.standard
        // Always unwind the previous event, including direct event-to-event changes.
        if let saved = ud.array(forKey: "weathersBeforeEvent") as? [String] {
            setWeathers(Set(saved.compactMap(WeatherKind.init(rawValue:))))
            ud.removeObject(forKey: "weathersBeforeEvent")
        }
        if ud.object(forKey: "lightsBeforeEvent") != nil {
            let m = LightsMode(rawValue: ud.integer(forKey: "lightsBeforeEvent")) ?? .off
            settings.lightsMode = m
            scenes.forEach { $0.setLights(m) }
            ud.removeObject(forKey: "lightsBeforeEvent")
        }
        guard let ev else { return }
        if !WeatherService.shared.isFollowing, let w = ev.weathers {
            ud.set(settings.weathers.map(\.rawValue), forKey: "weathersBeforeEvent")
            setWeathers(w)
        }
        if ev == .christmas && settings.lightsMode == .off {
            ud.set(settings.lightsMode.rawValue, forKey: "lightsBeforeEvent")
            settings.lightsMode = .twinkle
            scenes.forEach { $0.setLights(.twinkle) }
        }
        if settings.themeWallpaper, let wp = ev.wallpaper { setWallpaper(wp) }
    }

    @objc func pickEvent(_ sender: NSMenuItem) {
        settings.eventChoice = sender.representedObject as? String ?? "auto"
        applyEvent(settings.activeEvent)
        UserDefaults.standard.set(settings.activeEvent?.rawValue ?? "", forKey: "lastEvent")
    }

    /// Follows the calendar: a new season (when automatic) or a festival starting or ending.
    private func checkCalendar(force: Bool = false) {
        if settings.autoSeason {
            let se = Season.current(latitude: settings.cityName == nil ? 1 : settings.cityLat)
            if se != settings.season || force { applySeason(se, wallpaper: settings.themeWallpaper) }
        }
        let ev = settings.activeEvent
        let key = "lastEvent"
        if UserDefaults.standard.string(forKey: key) != (ev?.rawValue ?? "") {
            UserDefaults.standard.set(ev?.rawValue ?? "", forKey: key)
            applyEvent(ev)
        } else {
            scenes.forEach { $0.setEvent(ev) }
        }
    }

    @objc func toggleScenery(_ sender: NSMenuItem) {
        let sc = Scenery.allCases[sender.tag]
        var set = settings.scenery
        if set.contains(sc) { set.remove(sc) } else { set.insert(sc) }
        settings.scenery = set
        scenes.forEach { $0.setScenery(set) }
        if sc == .river { applyDecor() }
    }

    @objc func toggleUIPerches() {
        if UIPerches.wanted { UIPerches.wanted = false; return }
        UIPerches.wanted = true
        if !UIPerches.requestAccess() {
            let a = NSAlert()
            a.messageText = "Let SnowDesk see buttons and rows"
            a.informativeText = "To perch on buttons, rows, toolbars and dividers inside your apps, SnowDesk needs Accessibility access. It only reads where things are on screen, never their contents, and never clicks or types.\n\nTurn on SnowDesk in System Settings › Privacy & Security › Accessibility. Cats, birds, bats and snow can use exposed tabs and controls within a few seconds."
            a.addButton(withTitle: "OK")
            NSApp.activate(ignoringOtherApps: true)
            a.runModal()
        }
    }

    @objc func sendSkater() { primary?.sendRider(.skater) }
    @objc func sendSkier() { primary?.sendRider(.skier) }
    @objc func sendSledder() { primary?.sendRider(.sledder) }

    @objc func buildSnowman(_ sender: NSMenuItem) {
        guard let sc = primary else { return }
        let style = SnowmanStyle(rawValue: sender.tag) ?? SnowmanStyle.allCases.randomElement()!
        sc.snowmen.build(style, in: sc)
    }

    @objc func knockSnowmen() { scenes.forEach { $0.snowmen.knockAll(in: $0) } }

    @objc func followCity() {
        let alert = NSAlert()
        alert.messageText = "Follow the weather in your city"
        alert.informativeText = "SnowDesk checks the forecast every 30 minutes using Open-Meteo (free, no account). Only the city you type is sent."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = "e.g. Chennai, Oslo, Toronto"
        field.stringValue = settings.cityName ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: "Follow")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let city = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !city.isEmpty else { return }
        WeatherService.shared.follow(city: city) { result in
            if case let .failure(err) = result {
                let a = NSAlert()
                a.messageText = "Couldn't follow that city"
                a.informativeText = err.localizedDescription
                a.runModal()
            }
        }
    }

    @objc func stopFollowing() { WeatherService.shared.stop() }

    @objc func setIntensity(_ sender: NSMenuItem) {
        guard let level = Intensity(rawValue: sender.tag) else { return }
        settings.intensity = level
        scenes.forEach { $0.targetFlakes = level.flakeCount }
    }

    @objc func callSanta() { primary?.callSanta() }
    @objc func bury() { scenes.forEach { $0.buryDesktop() } }
    @objc func plough() { scenes.forEach { $0.sendPlough() } }
    /// Freeze or thaw every display together.
    @objc func freeze() {
        let freezeNow = !(primary?.isFrozen ?? false)
        scenes.forEach { if $0.isFrozen != freezeNow { $0.toggleFrost() } }
    }
    @objc func globe() { scenes.forEach { $0.snowGlobe() } }
    @objc func clearSnow() { scenes.forEach { $0.clearAllSnow() } }

    @objc func toggleFire() {
        settings.fireplace.toggle()
        applyDecor()
    }

    @objc func setTrees(_ sender: NSMenuItem) {
        settings.treeStyle = sender.tag
        applyDecor()
    }

    @objc func setLights(_ sender: NSMenuItem) {
        guard let m = LightsMode(rawValue: sender.tag) else { return }
        UserDefaults.standard.removeObject(forKey: "lightsBeforeEvent")
        settings.lightsMode = m
        scenes.forEach { $0.setLights(m) }
    }

    @objc func toggleRoom() { room.isShown ? room.hide() : room.show() }
    @objc func decorate() { room.startDecorating() }
    @objc func pickRoom(_ sender: NSMenuItem) {
        room.setTheme(sender.tag)
        if !room.isShown { room.show() }
    }

    @objc func pickWallpaper(_ sender: NSMenuItem) { setWallpaper(sender.tag) }

    private func setWallpaper(_ index: Int) {
        // The cozy room is drawn over the wallpaper, so it would hide the new one.
        if room.isShown { room.hide() }
        Wallpapers.apply(index) { error in
            guard let error else {
                UserDefaults.standard.set(Wallpapers.names[index], forKey:"lastWallpaper")
                return
            }
            let a = NSAlert()
            a.messageText = "Couldn't set the wallpaper"
            a.informativeText = error.localizedDescription
            a.runModal()
        }
    }

    @objc func pickDisplay(_ sender: NSMenuItem) {
        settings.displayID = (sender.representedObject as? NSNumber)?.uint32Value ?? 0
        screensChanged()
    }

    @objc func toggleSounds() {
        settings.sounds.toggle()
        Sound.shared.soundsChanged()
    }
    @objc func toggleSantaVisits() { settings.santaVisits.toggle() }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change login setting"
            alert.informativeText = "Move SnowDesk.app to your Applications folder and try again.\n\n\(error.localizedDescription)"
            alert.runModal()
        }
    }
}

/// Lets the very first click reach the scene (for ⌘-drag) without activating SnowDesk.
final class OverlaySKView: SKView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
