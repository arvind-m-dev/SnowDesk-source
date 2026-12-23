import AppKit
import SpriteKit
import SceneKit
import UniformTypeIdentifiers

extension PortraitHead {
    func rig(style:Int = 1,repair:Int = 0) -> PortraitRig {
        PortraitRig(head:makeHead(style:style,repair:repair),skin:skin,shirt:fit.color ?? shirt,fit:fit)
    }
}

/// The avatar shares the scene clock and camera. Removing it releases the portrait.
final class PortraitWalker: SceneEffect {
    let rig: PortraitRig
    private var clock = 0.0
    private let shadow = SKSpriteNode(texture:Tex.glow,size:CGSize(width:57,height:10))
    private var x: CGFloat
    private var facing: CGFloat = 1
    private var turning: CGFloat = 0
    private var sinceTurn: CGFloat = 0
    private var fallSpeed: CGFloat = 0
    private var impact: CGFloat = 0
    private var landingAge: CGFloat = 1
    private var scale: CGFloat = 78
    private let adultCat = PetRegistry.shared.profiles.first
    static func desktopScale(catUnit:CGFloat,height:CGFloat) -> CGFloat {
        // Approx. 1.75 cat units to the ears, five standing cats per adult.
        min(height*0.68,catUnit*1.75*5)/1.8
    }

    private var recording: PortraitCapture?
    var clipPaused = false
    func setClip(_ value:PortraitCapture?, at time:Double, paused:Bool) {
        recording = value
        clipPaused = paused
        clock = value == nil ? 0 : time
    }
    var cadence: CGFloat = 1
    init(_ photo: PortraitHead, in scene: SnowScene,style:Int = 1,repair:Int = 0) {
        rig = photo.rig(style:style,repair:repair)
        rig.root.simdScale = SIMD3(repeating:Float(scale))
        x = scene.size.width*0.32
        shadow.color = .black
        shadow.colorBlendFactor = 1
        shadow.alpha = 0.42
        shadow.zPosition = 68
        scene.addChild(shadow)
        scene.animalStage.actors.addChildNode(rig.root)
        _ = update(dt:0,t:0,in:scene)
    }

    func detach() { rig.root.removeFromParentNode(); shadow.removeFromParent() }
    deinit { detach() }

    func update(dt: CGFloat, t: TimeInterval, in scene: SnowScene) -> Bool {
        if let adult = adultCat {
            let target = Self.desktopScale(catUnit:adult.catUnit,height:scene.size.height)
            if target != scale {
                scale = target
                rig.root.simdScale = SIMD3(repeating:Float(scale))
                shadow.size = CGSize(width:scale*0.73,height:scale*0.13)
            }
        }
        let step = min(0.1,dt)
        if let recording {
            if !clipPaused { clock += step*cadence }
            let frame = recording.sample(clock)
            rig.root.eulerAngles.y = 0
            let y = scene.ground.height(at:scene.ground.column(forLocalX:x) ?? 0)
            rig.root.position = SCNVector3(x,y,0)
            shadow.position = CGPoint(x:x+CGFloat(frame.travel.x)*scale,y:y+1)
            shadow.alpha = 0.42*exp(-CGFloat(frame.travel.y)*4)
            rig.pose(time:clock,walk:0,wave:false,elapsed:clipPaused ? 0 : step,capture:frame)
            return true
        }
        let walkingRate = cadence*min(1,86/scale)
        let inset = max(50,scale*0.57)
        let edge = facing > 0 ? scene.size.width-inset : inset
        let distance = (edge-x)*facing
        var blend: CGFloat = 0
        var angle = facing*1.35
        var pivot: CGFloat = 0
        if turning > 0 {
            turning = max(0,turning-step)
            pivot = 1-turning/0.8
            angle *= cos(.pi*pivot)
            if turning == 0 { facing *= -1 }
        } else {
            sinceTurn += step
            blend = min(1,max(0,distance/32),sinceTurn*3)
            if distance < 1 { turning = 0.8; sinceTurn = 0 }
            x += facing*sin(1.35)*1.12*scale*step*blend*walkingRate
        }
        clock += step*walkingRate
        let column = scene.ground.column(forLocalX:x) ?? 0
        let floor = scene.ground.height(at:column)
        let gravity = PortraitJump.gravity*scale
        var y = rig.root.position.y-fallSpeed*step-0.5*gravity*step*step
        landingAge += step
        if y <= floor {
            if fallSpeed > 55 {
                impact = min(0.115,fallSpeed/(scale*24))
                landingAge = 0
            }
            y = floor
            fallSpeed = 0
        } else { fallSpeed += gravity*step }
        rig.root.position = SCNVector3(x,y,0)
        rig.root.eulerAngles.y = angle
        shadow.position = CGPoint(x:x,y:floor+1)
        shadow.alpha = 0.42*exp(-(y-floor)/scale)
        let absorb = impact*pow(sin(.pi*min(1,landingAge/0.29)),2)
        let grounded = max(0,1-(y-floor)/12)
        rig.pose(time:clock,walk:blend*grounded,wave:false,elapsed:step,
                 pivot:Float(pivot),landing:Float(absorb))
        return true
    }
}

final class PortraitStudio: NSObject, NSWindowDelegate {
    let window = NSWindow(contentRect:NSRect(x:0,y:0,width:760,height:674),
                          styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false)
    private let canvas = SCNView(frame:NSRect(x:0,y:0,width:468,height:674))
    private let stage = SCNScene()
    private let camera = SCNNode()
    private let mode = NSSegmentedControl(labels:["Idle","Walk","Wave","Jump","Clip"],trackingMode:.selectOne,target:nil,action:nil)
    private let forget = NSButton(title:"Clear Clip",target:nil,action:nil)
    private let video = NSButton(title:"Import Video…",target:nil,action:nil)
    private let scrub = NSSlider(value:0,minValue:0,maxValue:1,target:nil,action:nil)
    private let play = NSButton(title:"Pause",target:nil,action:nil)
    private var movieTask: Task<Void,Never>?
    private var generation = 0
    private var recording: PortraitCapture?
    private var playhead = 0.0
    private let outfit = NSButton(checkboxWithTitle:"Dress",target:nil,action:nil)
    private let hair = NSSegmentedControl(labels:["Off","Short","Long"],trackingMode:.selectOne,target:nil,action:nil)
    private let fix = NSSegmentedControl(labels:["Off","Left","Right"],trackingMode:.selectOne,target:nil,action:nil)
    private let speed = NSSlider(value:1,minValue:0.65,maxValue:1.4,target:nil,action:nil)
    private let mesh = NSButton(checkboxWithTitle:"Wireframe",target:nil,action:nil)
    private let joints = NSButton(checkboxWithTitle:"Bones",target:nil,action:nil)
    private let status = NSTextField(wrappingLabelWithString:"")
    private let desktop = NSButton(title:"Add to Desktop",target:nil,action:nil)
    private let fitButton = NSButton(title:"Build From Body Views…",target:nil,action:nil)
    private let choose = NSButton(title:"Choose Photo…",target:nil,action:nil)
    private let save = NSButton(title:"Export 3D Scene…",target:nil,action:nil)
    private let scene: () -> SnowScene?
    private var photo: PortraitHead?
    private var model: PortraitRig?
    private var timeDebt = 0.0
    private var timer: CADisplayLink?
    private var profile: PortraitProfile?
    private var clock = 0.0, last = 0.0, walk = 0.0
    private var paused = false
    private var jumpTime:Double?

    init(scene: @escaping () -> SnowScene?) {
        self.scene = scene
        super.init()
        window.title = "SnowDesk  ·  Character Studio"
        window.isReleasedWhenClosed = false
        window.center()
        window.delegate = self
        let content = window.contentView!
        content.addSubview(canvas)
        canvas.backgroundColor = NSColor(srgbRed:0.13,green:0.17,blue:0.23,alpha:1)
        canvas.antialiasingMode = .multisampling2X
        canvas.scene = stage
        canvas.allowsCameraControl = true
        FelineModel.illuminate(stage)
        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.projectionDirection = .vertical
        stage.rootNode.addChildNode(camera)
        Self.addFloor(to:stage)
        let controls = NSStackView()
        controls.orientation = .vertical
        controls.alignment = .leading
        controls.spacing = 4
        controls.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(controls)
        NSLayoutConstraint.activate([controls.topAnchor.constraint(equalTo:content.topAnchor,constant:24),
            controls.leadingAnchor.constraint(equalTo:canvas.trailingAnchor,constant:22),
            controls.widthAnchor.constraint(equalToConstant:248)])
        func title(_ text:String,_ size:CGFloat) {
            let label = NSTextField(labelWithString:text)
            label.font = .systemFont(ofSize:size,weight:.semibold)
            controls.addArrangedSubview(label)
        }
        func button(_ b:NSButton,_ action:Selector) {
            b.target = self
            b.action = action
            b.bezelStyle = .rounded
            b.widthAnchor.constraint(equalToConstant:248).isActive = true
            controls.addArrangedSubview(b)
        }
        title("Photo to 3D",22)
        status.preferredMaxLayoutWidth = 246
        status.widthAnchor.constraint(equalToConstant:246).isActive = true
        status.heightAnchor.constraint(equalToConstant:58).isActive = true
        status.textColor = .secondaryLabelColor
        controls.addArrangedSubview(status)
        button(choose,#selector(pick))
        button(fitButton,#selector(pickViews))
        choose.keyEquivalent = "\r"
        let demo = CommandLine.arguments.contains("--portrait-preview")
        hair.selectedSegment = demo ? 2 : 1
        outfit.state = demo ? .on : .off
        fix.selectedSegment = 0
        for (label,selector) in [("Hair",hair),("Repair cheek",fix)] {
            title(label,13)
            selector.target = self
            selector.action = #selector(refit)
            selector.widthAnchor.constraint(equalToConstant:248).isActive = true
            controls.addArrangedSubview(selector)
        }
        fix.toolTip = "Choose the covered side as seen in the front view. Copies texture from the other cheek."
        outfit.target = self
        outfit.action = #selector(changeOutfit)
        controls.addArrangedSubview(outfit)
        video.target = self
        video.action = #selector(importVideo)
        forget.target = self
        forget.action = #selector(clearClip)
        forget.isEnabled = false
        controls.addArrangedSubview(NSStackView(views:[video,forget]))
        scrub.widthAnchor.constraint(equalToConstant:248).isActive = true
        scrub.target = self
        scrub.action = #selector(seek)
        scrub.isEnabled = false
        scrub.toolTip = "Scrub recording"
        controls.addArrangedSubview(scrub)
        mode.setEnabled(false,forSegment:4)
        mode.target = self
        mode.action = #selector(selectMotion)
        mode.selectedSegment = 1
        mode.widthAnchor.constraint(equalToConstant:248).isActive = true
        controls.addArrangedSubview(mode)
        speed.target = self
        speed.action = #selector(changeSpeed)
        speed.widthAnchor.constraint(equalToConstant:185).isActive = true
        controls.addArrangedSubview(NSStackView(views:[NSTextField(labelWithString:"Pace"),speed]))
        button(play,#selector(togglePause(_:)))
        title("Inspect",14)
        for check in [mesh,joints] { check.target = self; check.action = #selector(inspect) }
        controls.addArrangedSubview(NSStackView(views:[mesh,joints]))
        let view = NSSegmentedControl(labels:["Body","Face","Side"],trackingMode:.momentary,target:self,action:#selector(preset(_:)))
        view.widthAnchor.constraint(equalToConstant:248).isActive = true
        controls.addArrangedSubview(view)
        let hint = NSTextField(labelWithString:"Drag to rotate  ·  Scroll to zoom")
        hint.textColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize:12)
        controls.addArrangedSubview(hint)
        button(desktop,#selector(toggleDesktop))
        button(save,#selector(exportScene))
        button(NSButton(title:"Clear Photo",target:nil,action:nil),#selector(clear))
        clear()
    }

    static func addFloor(to stage:SCNScene) {
        let base = SCNCylinder(radius:0.68,height:0.024)
        base.firstMaterial?.diffuse.contents = NSColor(white:0.48,alpha:1)
        for light in stage.rootNode.childNodes.compactMap({ $0.light }) where light.type == .directional {
            light.castsShadow = true
            light.shadowMode = .deferred
            light.shadowColor = NSColor.black.withAlphaComponent(0.36)
            light.shadowRadius = 5
            light.shadowMapSize = CGSize(width:1024,height:1024)
            light.orthographicScale = 1.8
            light.shadowBias = 0.001
            break
        }
        let platform = SCNNode(geometry:base)
        platform.position.y = -0.012
        stage.rootNode.addChildNode(platform)
    }

    func show() {
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
        desktop.title = scene()?.effect(of:PortraitWalker.self) == nil ? "Add to Desktop" : "Remove from Desktop"
        last = CACurrentMediaTime()
        if timer == nil {
            let tick = canvas.displayLink(target:self,selector:#selector(animate(_:)))
            tick.preferredFrameRateRange = CAFrameRateRange(minimum:30,maximum:60,preferred:60)
            tick.add(to:.main,forMode:.common)
            timer = tick
        }
    }

    func windowWillClose(_ notification: Notification) {
        if movieTask != nil { cancelProcessing(); status.stringValue = "Video import cancelled." }
        timer?.invalidate()
        timer = nil
        if CommandLine.arguments.contains("--portrait-preview") { NSApp.terminate(nil) }
    }

    @objc private func animate(_ link:CADisplayLink) {
        let now = link.targetTimestamp
        // Advance to the display deadline, spreading a delayed tick over
        // subsequent frames instead of jumping the skeleton in one step.
        let gap = max(0,now-last)
        profile?.recordAnimation(at:CACurrentMediaTime())
        let extra = min(timeDebt,0.004)
        let dt = min(1.0/30,gap+extra)
        timeDebt = gap > 0.15 || paused ? 0 : min(0.08,max(0,timeDebt+gap-dt))
        last = now
        guard !paused, window.isVisible, !window.isMiniaturized else { return }
        if mode.selectedSegment == 4, let recording {
            playhead = (playhead+dt*speed.doubleValue).truncatingRemainder(dividingBy:recording.duration)
            scrub.doubleValue = playhead
            model?.pose(time:playhead,walk:0,wave:false,elapsed:dt,capture:recording.sample(playhead))
            return
        }
        clock += dt*speed.doubleValue
        walk += ((mode.selectedSegment == 1 ? 1.0 : 0.0)-walk)*(1-exp(-dt*10))
        // A jump uses real seconds, independent of the walking tempo.
        if mode.selectedSegment == 3 || jumpTime != nil {
            jumpTime = (jumpTime ?? 0)+dt
            if mode.selectedSegment != 3 && (jumpTime ?? 0).truncatingRemainder(dividingBy:2.1) > 1.2 {
                jumpTime = nil
            }
        }
        let jumping = jumpTime != nil
        model?.pose(time:clock,walk:jumping ? 0 : walk,wave:!jumping && mode.selectedSegment == 2,
                    jump:jumpTime,elapsed:dt)
    }
    @objc private func selectMotion() {
        let clip = mode.selectedSegment == 4 ? recording : nil
        let walker = scene()?.effect(of:PortraitWalker.self)
        walker?.setClip(clip,at:playhead,paused:paused)
        jumpTime = nil
        if let clip {
            model?.pose(time:playhead,walk:0,wave:false,elapsed:0,capture:clip.sample(playhead))
        } else if paused {
            model?.pose(time:clock,walk:mode.selectedSegment == 1 ? 1 : 0,wave:mode.selectedSegment == 2,elapsed:0)
        }
    }
    @objc private func seek() {
        playhead = scrub.doubleValue
        mode.selectedSegment = 4
        selectMotion()
    }
    @objc private func clearClip() {
        cancelProcessing()
        recording = nil
        scrub.isEnabled = false
        scrub.doubleValue = 0
        forget.isEnabled = false
        if mode.selectedSegment == 4 { mode.selectedSegment = 0 }
        mode.setEnabled(false,forSegment:4)
        scene()?.effect(of:PortraitWalker.self)?.setClip(nil,at:0,paused:false)
        model?.pose(time:clock,walk:0,wave:false,elapsed:0)
        status.stringValue = "Motion cleared. Import another video to continue."
    }
    @objc private func importVideo() {
        if movieTask != nil {
            cancelProcessing()
            status.stringValue = "Video import cancelled."
            return
        }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie]
        panel.message = "One person, full body for movement or close-up for expressions. Processed on this Mac."
        panel.beginSheetModal(for:window) { [weak self] response in
            if response == .OK, let url = panel.url { self?.loadMovie(url) }
        }
    }
    private func cancelProcessing() {
        generation += 1
        movieTask?.cancel()
        movieTask = nil
        video.title = "Import Video…"
    }
    func loadMovie(_ url:URL) {
        cancelProcessing()
        let token = generation
        video.title = "Cancel Video Import"
        status.stringValue = "Reading movement on this Mac…"
        movieTask = Task(priority:.utility) { @MainActor [weak self] in
            defer {
                if let self, self.generation == token {
                    self.movieTask = nil
                    self.video.title = "Import Video…"
                }
            }
            do {
                let clip = try await PortraitCapture.read(url) { [weak self] fraction in
                    DispatchQueue.main.async { [weak self] in
                        guard let self, token == self.generation, self.movieTask != nil else { return }
                        self.status.stringValue = "Tracking body and face locally · " + String(Int(fraction*100)) + "%"
                    }
                }
                guard let self, token == self.generation else { return }
                self.recording = clip
                self.forget.isEnabled = true
                self.scrub.maxValue = max(0,clip.duration-1/clip.rate)
                self.scrub.doubleValue = 0
                self.scrub.isEnabled = true
                self.playhead = 0
                self.paused = false
                self.play.title = "Pause"
                self.mode.setEnabled(true,forSegment:4)
                self.mode.selectedSegment = 4
                self.selectMotion()
                let signals = [clip.bodyCount > 0 ? "body" : nil,clip.faceCount > 0 ? "face" : nil].compactMap { $0 }
                self.status.stringValue = String(format:"%.1f s · ",clip.duration)+signals.joined(separator:" + ")+" · Looping locally"
                self.focus(clip.bodyCount < clip.frames.count/4 ? 1 : 0)
            } catch {
                if let self, self.generation == token { self.status.stringValue = error.localizedDescription }
            }
        }
    }
    @objc private func changeOutfit() {
        model?.wearsDress = outfit.state == .on
        scene()?.effect(of:PortraitWalker.self)?.rig.wearsDress = outfit.state == .on
    }

    @objc private func changeSpeed() {
        scene()?.effect(of:PortraitWalker.self)?.cadence = speed.doubleValue
    }
    private var fitting = false
    private func confirmViews(_ urls:[URL]) -> Bool {
        guard urls.count == 3 else { return true }
        return Self.viewConfirmation(urls).runModal() == .alertFirstButtonReturn
    }

    static func viewConfirmation(_ urls:[URL]) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Check the three views"
        alert.informativeText = "Photos are assigned by filename. The profile should face the right edge of the image. If the order is wrong, cancel and number the files 1, 2 and 3."
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 10
        for (url,label) in zip(PortraitFit.orderedViews(urls),PortraitFit.viewLabels) {
            let image = NSImageView()
            image.imageScaling = .scaleProportionallyUpOrDown
            image.image = NSImage(contentsOf:url)
            let name = NSTextField(labelWithString:url.lastPathComponent)
            name.lineBreakMode = .byTruncatingMiddle
            name.toolTip = url.lastPathComponent
            let column = NSStackView(views:[NSTextField(labelWithString:label),image,name])
            column.orientation = .vertical
            column.alignment = .centerX
            NSLayoutConstraint.activate([image.widthAnchor.constraint(equalToConstant:148),
                image.heightAnchor.constraint(equalToConstant:172),name.widthAnchor.constraint(equalToConstant:148)])
            row.addArrangedSubview(column)
        }
        row.frame.size = row.fittingSize
        alert.accessoryView = row
        alert.addButton(withTitle:"Use These Views")
        alert.addButton(withTitle:"Cancel")
        return alert
    }

    @objc private func pickViews() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.message = """
        Number files in rotation order. Choose front alone, front + side, front + right-facing profile + back, four quarter turns starting at front, or eight views every 45° starting at front. Keep your pose, clothing and lighting constant, arms slightly apart and shoes visible. Unseen shape is estimated. Reload portrait to reset.
        """
        guard panel.runModal() == .OK else { return }
        guard confirmViews(panel.urls) else { return }
        let urls = panel.urls, token = revision
        fitting = true
        fitButton.isEnabled = false
        status.stringValue = "Measuring body views locally…"
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let result = Result { try PortraitFit.read(urls) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.fitting = false
                self.fitButton.isEnabled = self.photo != nil
                guard self.revision == token else { return }
                do {
                    let fit = try result.get()
                    self.photo?.fit = fit
                    self.refit()
                    self.status.stringValue = "Silhouette approximation from \(fit.count) view(s). Hidden details inferred."
                } catch { self.status.stringValue = error.localizedDescription }
            }
        }
    }

    @objc private func refit() {
        guard let photo else { return }
        let active = scene()?.effect(of:PortraitWalker.self) != nil
        removeWalker()
        display(photo.rig(style:hair.selectedSegment,repair:fix.selectedSegment))
        if active { toggleDesktop() }
    }
    @objc private func togglePause(_ button:NSButton) {
        paused.toggle()
        scene()?.effect(of:PortraitWalker.self)?.clipPaused = paused
        button.title = paused ? "Play" : "Pause"
    }
    @objc private func inspect() { model?.inspect(wireframe:mesh.state == .on,bones:joints.state == .on) }
    @objc private func preset(_ sender:NSSegmentedControl) { focus(sender.selectedSegment) }
    private func focus(_ index:Int) {
        let y: CGFloat = index == 1 ? 1.64 : 0.97
        camera.camera?.orthographicScale = index == 1 ? 0.24 : (mode.selectedSegment == 4 ? 1.54 : 1.18)
        camera.position = SCNVector3(index == 2 ? 4 : 0,y+(index == 1 ? 0 : 0.66),index == 2 ? 0 : 4)
        camera.look(at:SCNVector3(0,y,0))
        canvas.pointOfView = camera
        canvas.defaultCameraController.target = SCNVector3(0,y,0)
    }

    private func display(_ rig:PortraitRig) {
        model?.root.removeFromParentNode()
        model = rig
        changeOutfit()
        stage.rootNode.addChildNode(rig.root)
        inspect()
        focus(0)
        video.isEnabled = photo != nil
        fitButton.isEnabled = photo != nil && !fitting
        selectMotion()
        desktop.isEnabled = photo != nil && scene() != nil
        if scene() == nil { desktop.title = "Preview Only" }
        save.isEnabled = photo != nil
    }

    @objc private func pick() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.message = "Choose one clear front portrait, or three high-resolution standing photos numbered 1 front, 2 profile facing right, 3 back. Keep arms apart from waist and leave margin above hair and below shoes."
        panel.beginSheetModal(for:window) { [weak self] result in
            guard let self, result == .OK, let url = panel.url else { return }
            let files = PortraitFit.orderedViews(panel.urls)
            guard files.count == 1 || files.count == 3 else {
                self.status.stringValue = "Select one portrait or three standing views."
                return
            }
            guard self.confirmViews(files) else { return }
            self.load(files.first ?? url,views:files.count == 3 ? files : [])
        }
    }
    private var revision = 0
    private var demoStarted = false
    func load(_ url:URL,views:[URL] = []) {
        revision += 1
        let request = revision
        status.stringValue = "Finding facial landmarks on this Mac…"
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let result = Result {
                var portrait = try PortraitHead(url:url)
                if !views.isEmpty { portrait.fit = try PortraitFit.read(views) }
                return portrait
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.revision == request else { return }
                switch result {
                case .success(let portrait):
                    self.removeWalker()
                    self.photo = portrait
                    self.fix.selectedSegment = 0
                    self.refit()
                    self.status.stringValue = portrait.fit.reconstruction != nil ? "Three-view silhouette approximation with projected textures. Joints estimated." : "Photo mapped locally. Body shape and unseen features are estimated."
                    if CommandLine.arguments.contains("--portrait-preview"), CommandLine.arguments.contains("--profile-studio"), self.profile == nil {
                        if let angle = ProcessInfo.processInfo.environment["SNOWDESK_PROFILE_ANGLE"],
                           let degrees = Float(angle), [0,90,180].contains(degrees) {
                            self.model?.root.simdEulerAngles.y = degrees * .pi / 180
                        }
                        self.profile = PortraitProfile()
                        self.profile?.begin(view:self.canvas,studio:self)
                    }
                    if !self.demoStarted, CommandLine.arguments.contains("--portrait-preview"),
                       let i = CommandLine.arguments.firstIndex(of:"--motion-preview"), i+1 < CommandLine.arguments.count {
                        if CommandLine.arguments.contains("--profile-studio") { return }
                        self.demoStarted = true
                        self.loadMovie(URL(fileURLWithPath:CommandLine.arguments[i+1]))
                    }
                case .failure(let error): self.status.stringValue = error.localizedDescription
                }
            }
        }
    }
    private func removeWalker() {
        scene()?.remove { effect in
            guard let walker = effect as? PortraitWalker else { return false }
            walker.detach()
            return true
        }
        desktop.title = "Add to Desktop"
    }
    @objc private func toggleDesktop() {
        guard let scene = scene(), let photo else { return }
        if scene.effect(of:PortraitWalker.self) != nil { removeWalker() }
        else {
            scene.add(PortraitWalker(photo,in:scene,style:hair.selectedSegment,repair:fix.selectedSegment))
            changeSpeed()
            changeOutfit()
            selectMotion()
            desktop.title = "Remove from Desktop"
        }
    }
    @objc private func clear() {
        revision += 1
        clearClip()
        mode.selectedSegment = 1
        removeWalker()
        photo = nil
        let dummy = SCNNode(geometry:SCNSphere(radius:0.1))
        dummy.scale = SCNVector3(0.82,1.15,0.92)
        dummy.geometry?.firstMaterial?.diffuse.contents = NSColor.lightGray
        display(PortraitRig(head:dummy,skin:.lightGray,shirt:.systemTeal))
        status.stringValue = "Choose one front-facing portrait. Processing stays on this Mac. Photos are held in memory until cleared or quit."
    }
    @objc private func exportScene() {
        guard let model else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Character.scn"
        panel.message = "The exported pose includes the portrait texture and joint hierarchy."
        panel.beginSheetModal(for:window) { [weak self] choice in
            guard let self, choice == .OK, let url = panel.url else { return }
            let output = SCNScene()
            output.rootNode.addChildNode(model.root.clone())
            self.status.stringValue = output.write(to:url,options:nil,delegate:nil,progressHandler:nil)
                ? "Saved the current 3D pose and joints." : "Could not save this scene."
        }
    }
}
