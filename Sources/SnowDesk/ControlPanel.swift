import AppKit
import SwiftUI
import ServiceManagement

/// Birds, bats and butterflies scale their counts from the amount sliders.
enum WildlifeAmount {
    static func count(_ kind: Scenery, base: Int) -> Int {
        let key: String
        switch kind {
        case .birds: key = "cp.birdsAmount"
        case .bats: key = "cp.batsAmount"
        case .butterflies: key = "cp.butterfliesAmount"
        default: return max(0, base)
        }
        let scale = UserDefaults.standard.object(forKey: key) as? Double ?? 1
        return max(0, Int((Double(base) * scale).rounded()))
    }
}

/// Settings window. Call `ControlPanel.show()` from the menu.
enum ControlPanel {
    private static var panel: NSWindow?

    static func show() {
        ensure().makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    /// Keeps the menu line Codex already added in AppDelegate compiling.
    static func window(app: AppDelegate) -> NSWindow {
        _ = app
        return ensure()
    }

    private static func ensure() -> NSWindow {
        if let panel { return panel }
        let host = NSHostingController(rootView: ControlPanelView())
        let w = NSWindow(contentViewController: host)
        w.title = "SnowDesk"
        w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        w.setContentSize(NSSize(width: 680, height: 520))
        w.minSize = NSSize(width: 560, height: 420)
        w.isReleasedWhenClosed = false
        panel = w
        return w
    }
}

private enum PanelSection: String, CaseIterable, Identifiable {
    case pets, wildlife, weather, festivals, decor, performance, displays
    var id: String { rawValue }
    var title: String {
        switch self {
        case .pets: return "Pets"
        case .wildlife: return "Wildlife"
        case .weather: return "Weather"
        case .festivals: return "Festivals"
        case .decor: return "Decor"
        case .performance: return "Performance"
        case .displays: return "Displays"
        }
    }
}

private struct ControlPanelView: View {
    @State private var section: PanelSection = .pets

    @State private var revision = 0
    var body: some View {
        let _ = revision
        NavigationSplitView {
            List(PanelSection.allCases, selection: $section) { item in
                Text(item.title).tag(item)
            }
            .navigationSplitViewColumnWidth(min: 148, ideal: 168, max: 200)
            .navigationTitle("SnowDesk")
        } detail: {
            NavigationStack {
                detail
                    .formStyle(.grouped)
                    .navigationTitle(section.title)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("SnowDeskSettingsChanged"))) { _ in
            revision &+= 1
        }
    }

    @ViewBuilder private var detail: some View {
        switch section {
        case .pets: pets
        case .wildlife: wildlife
        case .weather: weather
        case .festivals: festivals
        case .decor: decor
        case .performance: performance
        case .displays: displays
        }
    }

    private func countControl(kittens: Bool) -> some View {
        let registry = PetRegistry.shared
        let group = registry.cats(kittens:kittens)
        let value = group.filter { $0.shown }.count
        return Slider(value:Binding(get:{ Double(value) },set:{ number in
            registry.setCount(Int(number.rounded()),kittens:kittens)
            Store.post("catCount")
        }),in:0...Double(group.count),step:1) {
            Text(kittens ? "Kittens  \(value)" : "Cats  \(value)")
        }
    }

    private var pets: some View {
        Form {
            Section {
                countControl(kittens:false)
                countControl(kittens:true)
                Toggle("Follow and play with pointer",isOn:Store.bool("catCursorPlay",true)).toggleStyle(.switch)
                Toggle("Chase surprise toys",isOn:Store.bool("catBall",true)).toggleStyle(.switch)
                if PlayBall.enabled {
                    Slider(value:Store.double("catBallSize",100),in:60...180,step:5) { Text("Ball and balloon size") }
                }
                Toggle("Occasional bird",isOn:Store.bool("catVisit.bird",true))
                Toggle("Mouse and mouse hole",isOn:Store.bool("catVisit.mouse",true))
                Toggle("Play tabs",isOn:Store.bool("catPlayTabs",true)).toggleStyle(.switch)
                Toggle("Climb tabs and toolbars",isOn:Store.bool("catClimbTabs",true)).toggleStyle(.switch)
                if UIPerches.tabs {
                    Toggle("Exact tabs with Accessibility",isOn:Store.bool("catExactTabs",false))
                    if UIPerches.precise && !UIPerches.trusted {
                        Button("Allow Accessibility") { UIPerches.requestAccess() }
                    }
                }
            }
            ForEach(PetRegistry.shared.profiles) { pet in
                Section {
                    Toggle(pet.isKitten ? pet.displayName+" · Kitten" : pet.displayName, isOn:Store.bool(pet.key("Shown"),pet.id == "midnight"))
                        .toggleStyle(.switch)
                    if pet.shown {
                        if pet.species == "cat" {
                            ColorPicker("Fur",selection:pet.colorBinding,supportsOpacity:false)
                        }
                        Slider(value:Store.double(pet.key("Size"),100),in:50...200,step:5) {
                            Text("Size \(Int((pet.size*100).rounded()))%")
                        }
                        Picker("Energy",selection:Store.int(pet.key("Energy"),pet.id == "mochi" ? 0 : (pet.id == "biscuit" || pet.isKitten) ? 2 : 1)) {
                            Text("Calm").tag(0)
                            Text("Normal").tag(1)
                            Text("Playful").tag(2)
                        }.pickerStyle(.segmented)
                        if pet.species == "cat" {
                            Toggle("Santa hat and scarf",isOn:Binding(get:{ pet.festive },set:{ on in
                                Store.int(pet.key("Outfit"),0).wrappedValue = on ? 1 : 0
                            })).toggleStyle(.checkbox)
                        }
                    }
                }
            }
        }
    }

    private var wildlife: some View {
        Form {
            Section {
                ForEach([Scenery.skaters,.skiers,.sledders,.river],id:\.rawValue) { item in
                    Toggle(item.title,isOn:Store.member("scenery",value:item.rawValue,fallback:["birds"]))
                }
                Toggle("UI ledges",isOn:Binding(get:{ UIPerches.wanted },set:{ _ in Store.post("toggleLedges") }))
            }
            creature("Birds", scenery: "birds", amount: "cp.birdsAmount")
            Section("Cicadas") {
                Toggle("On",isOn:Store.bool("cicadasShown",false)).toggleStyle(.switch)
                Slider(value:Store.double("cicadasCount",4),in:1...12,step:1) {
                    Text("Amount  \(Cicadas.count)")
                }
            }
            creature("Bats", scenery: "bats", amount: "cp.batsAmount")
            creature("Butterflies", scenery: "butterflies", amount: "cp.butterfliesAmount")
        }
    }

    private func creature(_ title: String, scenery: String, amount: String) -> some View {
        Section(title) {
            Toggle("On", isOn: Store.member("scenery", value: scenery, fallback: ["birds"]))
                .toggleStyle(.switch)
            Slider(value: Store.double(amount, 1), in: 0.25...3) { Text("Amount") }
        }
    }

    private var weather: some View {
        Form {
            Section {
                Toggle("Snow", isOn: Store.bool("snowing", true)).toggleStyle(.switch)
                Picker("Intensity", selection: Store.int("intensity", Intensity.medium.rawValue)) {
                    ForEach(Intensity.allCases, id: \.rawValue) { level in
                        Text(level.title).tag(level.rawValue)
                    }
                }
                Toggle("Mix", isOn: Store.bool("mixWeathers", false)).toggleStyle(.switch)
            }
            Section("Weather") {
                ForEach(WeatherKind.allCases, id: \.rawValue) { kind in
                    Toggle(kind.title, isOn: Store.weathers(kind.rawValue)).toggleStyle(.checkbox)
                }
            }
        }
    }

    private var festivals: some View {
        Form {
            Section {
                Toggle("Santa", isOn: Store.bool("santaVisits", true)).toggleStyle(.switch)
                Toggle("Gifts", isOn: Store.bool("giftsEnabled", false)).toggleStyle(.switch)
                Toggle("Greetings", isOn: Store.bool("greetingsEnabled", false)).toggleStyle(.switch)
                Toggle("Follow calendar", isOn: Store.bool("autoSeason", false)).toggleStyle(.switch)
                Toggle("Wallpaper", isOn: Store.bool("themeWallpaper", false)).toggleStyle(.switch)
            }
            Section {
                Picker("Festival", selection: Store.string("eventChoice", "auto")) {
                    Text("Auto").tag("auto")
                    Text("Off").tag("off")
                    ForEach(EventKind.allCases, id: \.rawValue) { event in
                        Text(event.title).tag(event.rawValue)
                    }
                }
                Picker("Season", selection: Store.string("season", Season.winter.rawValue)) {
                    ForEach(Season.allCases, id: \.rawValue) { season in
                        Text(season.title).tag(season.rawValue)
                    }
                }
            }
        }
    }

    private var decor: some View {
        Form {
            Section {
                Toggle("Fireplace", isOn: Store.bool("fireplace", false)).toggleStyle(.switch)
                Picker("Forest", selection: Store.int("treeStyle", 2)) {
                    Text("Off").tag(0)
                    Text("A few").tag(1)
                    Text("Forest").tag(2)
                }
                Picker("Lights", selection: Store.int("lightsMode", LightsMode.off.rawValue)) {
                    ForEach(LightsMode.allCases, id: \.rawValue) { mode in
                        Text(shortLights(mode)).tag(mode.rawValue)
                    }
                }
                Toggle("Cozy room", isOn: Store.bool("roomShown", false)).toggleStyle(.switch)
                Picker("Room", selection: Store.int("roomTheme", 0)) {
                    ForEach(Array(CozyRoom.themes.enumerated()), id: \.offset) { index, name in
                        Text(name).tag(index)
                    }
                }
            }
        }
    }

    private var performance: some View {
        Form {
            Section {
                Picker("Mode", selection: Store.int("performance", Performance.balanced.rawValue)) {
                    Text("Saver").tag(Performance.saver.rawValue)
                    Text("Balanced").tag(Performance.balanced.rawValue)
                    Text("Smooth").tag(Performance.smooth.rawValue)
                }
                Toggle("Open at login",isOn:Binding(get:{ SMAppService.mainApp.status == .enabled },set:{ _ in Store.post("toggleLogin") }))
                Toggle("Sounds", isOn: Store.bool("sounds", true)).toggleStyle(.switch)
            }
        }
    }

    private var displays: some View {
        Form {
            Section {
                Picker("Show on", selection: Store.int("displayID", 0)) {
                    Text("All").tag(0)
                    ForEach(NSScreen.screens, id: \.displayID) { screen in
                        Text(screen.localizedName).tag(Int(screen.displayID))
                    }
                }
            }
        }
    }

    private func shortLights(_ mode: LightsMode) -> String {
        switch mode {
        case .off: return "Off"
        case .twinkle: return "Twinkle"
        case .chase: return "Chase"
        case .music: return "Music"
        }
    }
}

private enum Store {
    static func post(_ key: String) {
        NotificationCenter.default.post(name: Notification.Name("SnowDeskSettingsChanged"), object: key)
    }

    static func bool(_ key: String, _ def: Bool) -> Binding<Bool> {
        Binding(
            get: { UserDefaults.standard.object(forKey: key) as? Bool ?? def },
            set: {
                UserDefaults.standard.set($0, forKey: key)
                post(key)
            }
        )
    }

    static func int(_ key: String, _ def: Int) -> Binding<Int> {
        Binding(
            get: { UserDefaults.standard.object(forKey: key) as? Int ?? def },
            set: {
                UserDefaults.standard.set($0, forKey: key)
                post(key)
            }
        )
    }

    static func double(_ key: String, _ def: Double) -> Binding<Double> {
        Binding(
            get: { UserDefaults.standard.object(forKey: key) as? Double ?? def },
            set: {
                UserDefaults.standard.set($0, forKey: key)
                post(key)
            }
        )
    }

    static func string(_ key: String, _ def: String) -> Binding<String> {
        Binding(
            get: {
                let raw = UserDefaults.standard.string(forKey: key) ?? def
                if key == "eventChoice", raw.isEmpty { return "off" }
                return raw
            },
            set: {
                let stored = (key == "eventChoice" && $0 == "off") ? "" : $0
                UserDefaults.standard.set(stored, forKey: key)
                post(key)
            }
        )
    }

    static func member(_ key: String, value: String, fallback: [String]) -> Binding<Bool> {
        Binding(
            get: { set(key, fallback: fallback).contains(value) },
            set: { on in
                var values = set(key, fallback: fallback)
                if on { values.insert(value) } else { values.remove(value) }
                UserDefaults.standard.set(values.sorted(), forKey: key)
                post(key)
            }
        )
    }

    static func weathers(_ value: String) -> Binding<Bool> {
        Binding(
            get: { weatherSet().contains(value) },
            set: { on in
                var values = weatherSet()
                if on { values.insert(value) } else { values.remove(value) }
                if on && (!Settings.shared.mixWeathers || value == WeatherKind.clear.rawValue) { values = [value] }
                if on && value != WeatherKind.clear.rawValue { values.remove(WeatherKind.clear.rawValue) }
                let sorted = values.sorted()
                UserDefaults.standard.set(sorted, forKey: "weathers")
                UserDefaults.standard.set(sorted.first ?? WeatherKind.clear.rawValue, forKey: "weather")
                post("weathers")
            }
        )
    }

    private static func set(_ key: String, fallback: [String]) -> Set<String> {
        if let raw = UserDefaults.standard.array(forKey: key) as? [String] { return Set(raw) }
        return Set(fallback)
    }

    private static func weatherSet() -> Set<String> {
        if let raw = UserDefaults.standard.array(forKey: "weathers") as? [String] { return Set(raw) }
        let one = UserDefaults.standard.string(forKey: "weather") ?? WeatherKind.snow.rawValue
        return one == WeatherKind.clear.rawValue ? [] : [one]
    }
}
