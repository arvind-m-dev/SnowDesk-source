import AppKit

/// Desktop cat preferences (kept here so the cat needs no edits in Settings.swift).
enum CatPrefs {
    private static let d = UserDefaults.standard
    static var shown: Bool {
        get { d.object(forKey: "catShown") as? Bool ?? true }
        set { d.set(newValue, forKey: "catShown") }
    }
    static var outfit: CatOutfit {
        get { CatOutfit(rawValue: d.object(forKey: "catOutfit") as? Int ?? CatOutfit.santa.rawValue) ?? .santa }
        set { d.set(newValue.rawValue, forKey: "catOutfit") }
    }
    /// 0 calm, 1 normal, 2 playful.
    static var energy: Int {
        get { d.object(forKey: "catEnergy") as? Int ?? 1 }
        set { d.set(newValue, forKey: "catEnergy") }
    }
    static var energyFactor: CGFloat { [0.55, 1, 1.6][min(max(energy, 0), 2)] }
}

extension SnowScene {
    var cat: CatEffect? { effects.compactMap { $0 as? CatEffect }.first { !$0.isFinishing } }

    func setCat(_ on: Bool) {
        if on, cat == nil {
            let c = CatEffect(scene: self, outfit: CatPrefs.outfit)
            c.energy = CatPrefs.energyFactor
            add(c)
        } else if !on {
            cat?.finish()
        }
    }
}

enum CatMenu {
    static func attach(to scene: SnowScene) {
        PetRegistry.shared.sync(scene)
    }
}
