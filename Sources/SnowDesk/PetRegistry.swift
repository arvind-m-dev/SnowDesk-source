import SpriteKit

/// Each instance owns a rig, behaviour and transient prop interactions. Hosts never manipulate the bones.
protocol DesktopPet: SceneEffect {
    var profile: PetProfile { get }
    func detach()
    func resize()
    func call(_ scene: SnowScene)
    func nap()
    func hit(_ point: CGPoint) -> Bool
    func drag(to point: CGPoint, in scene: SnowScene)
    func release(in scene: SnowScene)
}

struct PetProfile: Decodable, Identifiable {
    let id: String
    let displayName: String
    let species: String
    let personality: [String: Double]?
    private var defaults: UserDefaults { .standard }
    func key(_ setting: String) -> String {
        if id == "midnight" { return setting == "Size" ? "cp.catSize" : "cat"+setting }
        return "cp."+id+setting
    }
    var isKitten: Bool { species == "cat" && id.hasPrefix("kitten-") }
    var catUnit: CGFloat { (isKitten ? 18 : 24) * size }
    var shown: Bool { defaults.object(forKey:key("Shown")) as? Bool ?? (id == "midnight") }
    var size: CGFloat { min(2,max(0.5,(defaults.object(forKey:key("Size")) as? Double ?? 100)/100)) }
    var energyFactor: CGFloat {
        if let strength = defaults.object(forKey:key("Energy")) as? Int {
            return [0.55,1,1.6][min(2,max(0,strength))]
        }
        if personality?["energy"] == nil { return id == "mochi" ? 0.55 : id == "biscuit" ? 1.6 : 1 }
        return 0.5+trait("energy")
    }
    var festive: Bool {
        (defaults.object(forKey:key("Outfit")) as? Int ?? (id == "midnight" ? 1 : 0)) == CatOutfit.santa.rawValue
    }
    func trait(_ name: String) -> CGFloat { CGFloat(min(1,max(0,personality?[name] ?? 0.5))) }
}

final class PetRegistry {
    static let shared = PetRegistry()
    typealias Factory = (SnowScene, PetProfile) -> DesktopPet
    private var factories: [String: Factory] = ["cat": { CatTraversal($0, profile: $1) }]
    private struct File: Decodable { let pets: [PetProfile] }
    private let catalog: [PetProfile]
    var profiles: [PetProfile] { catalog.filter { factories[$0.species] != nil } }

    init() {
        var pets = [PetProfile(id:"midnight",displayName:"Midnight",species:"cat",personality:nil)]
        let url = Bundle.main.resourceURL?.appendingPathComponent("Assets/Pets/pets.json")
        if let url, let data = try? Data(contentsOf:url), let file = try? JSONDecoder().decode(File.self,from:data) {
            for p in file.pets where !p.id.isEmpty && p.species != "model" {
                if p.id == "midnight" && p.species == "cat" { pets[0] = p }
                else if !pets.contains(where: { $0.id == p.id }) { pets.append(p) }
            }
        }
        for (id,name) in [("ginger","Ginger"),("mochi","Mochi"),("biscuit","Biscuit")] where !pets.contains(where: { $0.id == id }) {
            pets.append(PetProfile(id:id,displayName:name,species:"cat",personality:nil))
        }
        for (name,energy) in [("Pip",0.96),("Bean",0.83),("Peach",0.72),("Pepper",0.94),("Cloud",0.68),("Fig",0.89)] {
            let id = "kitten-"+name.lowercased()
            if !pets.contains(where:{ $0.id == id }) {
                pets.append(PetProfile(id:id,displayName:name,species:"cat",
                    personality:["energy":energy,"curiosity":0.92,"playfulness":0.95,"sleepiness":0.35]))
            }
        }
        factories.merge(Pet3D.factories) { existing, _ in existing }
        pets += Pet3D.extraProfiles(excluding: pets.map { $0.id })      // includes the user's own 3D models
        catalog = pets
    }

    func cats(kittens: Bool) -> [PetProfile] {
        profiles.filter { $0.species == "cat" && $0.isKitten == kittens }
    }

    // Preserve hand-picked cats and all their customisations when the total changes.
    func setCount(_ requested: Int, kittens: Bool) {
        let group = cats(kittens:kittens)
        let count = min(group.count,max(0,requested))
        let selected = group.filter { $0.shown }
        if count < selected.count {
            for p in selected.dropFirst(count) { UserDefaults.standard.set(false,forKey:p.key("Shown")) }
        } else {
            for p in group.filter({ !$0.shown }).prefix(count-selected.count) {
                UserDefaults.standard.set(true,forKey:p.key("Shown"))
            }
        }
    }

    func register(_ species: String, factory: @escaping Factory) { factories[species] = factory }

    func sync(_ scene: SnowScene, replacing id: String? = nil) {
        guard scene.isPrimary else { return }
        let vector = UserDefaults.standard.bool(forKey:"lightweightCat")
        for pet in scene.pets where !pet.profile.shown || pet.profile.id == id || (vector && pet.profile.id == "midnight") {
            pet.detach()
            scene.remove { $0 === pet }
        }
        scene.setCat(vector && profiles[0].shown)
        for profile in profiles where profile.shown && !(vector && profile.id == "midnight") {
            guard !scene.pets.contains(where: { $0.profile.id == profile.id }),
                  let make = factories[profile.species] else { continue }
            scene.add(make(scene,profile))
        }
    }
}

extension SnowScene {
    var pets: [DesktopPet] { effects.compactMap { $0 as? DesktopPet } }
}
