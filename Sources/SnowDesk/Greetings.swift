import SpriteKit

extension Settings {
    var giftsEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "giftsEnabled") as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: "giftsEnabled") }
    }
    var greetingsEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "greetingsEnabled") as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: "greetingsEnabled") }
    }
    var customGreeting: String? {
        get { UserDefaults.standard.string(forKey: "customGreeting") }
        set { UserDefaults.standard.set(newValue, forKey: "customGreeting") }
    }
}

extension SnowScene {
    @discardableResult
    func showBanner(_ text: String, color: NSColor = .systemBlue) -> SKNode {
        childNode(withName: "greetingBanner")?.removeFromParent()
        let g = SKNode()
        g.name = "greetingBanner"
        for (off, color) in [(CGPoint(x: 2, y: -2), NSColor.black.withAlphaComponent(0.45)), (.zero, NSColor.white)] {
            let l = SKLabelNode(text: text)
            l.fontName = "Avenir Next Demi Bold"
            l.fontSize = 46
            l.fontSize *= min(1, size.width * 0.9 / max(1, l.frame.width))
            l.fontColor = color
            l.position = off
            g.addChild(l)
        }
        let glow = glowSprite(color, size: 520, alpha: 0.25)
        glow.yScale = 0.25
        glow.position.y = 16
        glow.zPosition = -1
        g.addChild(glow)
        g.position = CGPoint(x: size.width / 2, y: size.height * 0.78)
        g.alpha = 0
        g.setScale(0.8)
        g.zPosition = 85
        addChild(g)
        g.run(.sequence([.wait(forDuration: 0.8), .group([.fadeIn(withDuration: 0.8), .scale(to: 1, duration: 0.8)]),
                         .wait(forDuration: 5), .fadeOut(withDuration: 1.5), .removeFromParent()]))
        return g
    }
    func removeGifts(_ gifts: [PresentEffect]) {
        for gift in gifts { gift.dismiss(in: self) }
        remove { effect in gifts.contains { $0 === effect } }
    }

    func refreshGreetings() {
        effects.compactMap { $0 as? PresentEffect }.forEach { $0.clearMessage() }
        childNode(withName: "greetingBanner")?.removeFromParent()
        guard Settings.shared.greetingsEnabled else { return }
        if let event = live(EventEffect.self) { event.greet(self) }
        else if let custom = Settings.shared.customGreeting { showBanner(custom) }
    }
}

extension AppDelegate {
    @objc func toggleGifts() {
        Settings.shared.giftsEnabled.toggle()
        refreshGifts()
    }

    func refreshGifts() {
        for scene in scenes {
            if !Settings.shared.giftsEnabled {
                scene.removeGifts(scene.effects.compactMap { $0 as? PresentEffect })
            }
            scene.live(EventEffect.self)?.updateGifts(scene)
        }
    }

    @objc func replayGreeting() {
        scenes.forEach { $0.refreshGreetings() }
    }

    @objc func toggleGreetings() {
        Settings.shared.greetingsEnabled.toggle()
        scenes.forEach { $0.refreshGreetings() }
    }

    @objc func clearGreeting() {
        Settings.shared.customGreeting = nil
        scenes.forEach { $0.refreshGreetings() }
    }

    @objc func editGreeting() {
        let alert = NSAlert()
        alert.messageText = "Custom greeting"
        alert.informativeText = "Use up to 100 characters for festival banners and opened gifts. Leave blank to restore the original messages."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 24))
        field.stringValue = Settings.shared.customGreeting ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        while alert.runModal() == .alertFirstButtonReturn {
            let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { clearGreeting(); return }
            guard text.count <= 100 else { NSSound.beep(); continue }
            Settings.shared.customGreeting = text
            Settings.shared.greetingsEnabled = true
            scenes.forEach { $0.refreshGreetings() }
            return
        }
    }
}
