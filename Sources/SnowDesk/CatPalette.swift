import SwiftUI

extension PetProfile {
    var fur: NSColor {
        let defaultRGB = ["ginger":0xee9136, "mochi":0x353954, "biscuit":0xe8b879,
            "kitten-pip":0xffab56, "kitten-bean":0x676476, "kitten-peach":0xfacbad,
            "kitten-pepper":0x222531, "kitten-cloud":0xf4f1e4, "kitten-fig":0x976042][id] ?? 0x1b1b24
        let rgb = UserDefaults.standard.object(forKey:key("Fur")) as? Int ?? defaultRGB
        return NSColor(srgbRed:CGFloat(rgb >> 16 & 255)/255, green:CGFloat(rgb >> 8 & 255)/255,
                       blue:CGFloat(rgb & 255)/255, alpha:1)
    }
}

extension AppDelegate {
    func installPalette() {
        let bar = NSTitlebarAccessoryViewController()
        bar.layoutAttribute = .bottom
        let stack = NSStackView()
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top:4,left:12,bottom:4,right:12)
        let actions = NSPopUpButton(frame:.zero,pullsDown:true)
        actions.addItem(withTitle:"Actions")
        for (title, action) in [("Edit greeting",#selector(editGreeting)),("Reset greeting",#selector(clearGreeting)),
            ("Replay greeting",#selector(replayGreeting)),("Knock snowmen",#selector(knockSnowmen)),
            ("Call Santa",#selector(callSanta)),("Ice skater",#selector(sendSkater)),("Skier",#selector(sendSkier)),("Sledder",#selector(sendSledder)),
            ("Snow globe",#selector(globe)),("Bury",#selector(bury)),
            ("Plough",#selector(plough)),("Freeze",#selector(freeze)),("Clear snow",#selector(clearSnow)),
            ("Follow city",#selector(followCity)),("Stop following",#selector(stopFollowing)),("Decorate",#selector(decorate))] {
            actions.addItem(withTitle:title)
            actions.lastItem?.target = self
            actions.lastItem?.action = action
        }
        stack.addArrangedSubview(actions)
        let snowmen = NSPopUpButton(frame:.zero,pullsDown:true)
        snowmen.addItem(withTitle:"Snowmen")
        for style in SnowmanStyle.allCases {
            snowmen.addItem(withTitle:style.title)
            snowmen.lastItem?.tag = style.rawValue
            snowmen.lastItem?.target = self
            snowmen.lastItem?.action = #selector(buildSnowman(_:))
        }
        stack.addArrangedSubview(snowmen)
        let wallpapers = NSPopUpButton(frame:.zero,pullsDown:true)
        wallpapers.addItem(withTitle:"Set wallpaper")
        for (index,title) in Wallpapers.names.enumerated() {
            wallpapers.addItem(withTitle:title)
            wallpapers.lastItem?.tag = index
            wallpapers.lastItem?.target = self
            wallpapers.lastItem?.action = #selector(pickWallpaper(_:))
        }
        stack.addArrangedSubview(wallpapers)
        stack.setFrameSize(stack.fittingSize)
        bar.view = stack
        panel?.addTitlebarAccessoryViewController(bar)
    }

}

extension PetProfile {
    var colorBinding: Binding<Color> {
        Binding(get:{ Color(nsColor:fur) },set:{ value in
            guard let color = NSColor(value).usingColorSpace(.sRGB) else { return }
            let rgb = [color.redComponent,color.greenComponent,color.blueComponent].reduce(0) {
                $0*256 + Int(($1*255).rounded())
            }
            UserDefaults.standard.set(rgb,forKey:key("Fur"))
            NotificationCenter.default.post(name:Notification.Name("SnowDeskSettingsChanged"),object:key("Fur"))
        })
    }
}
