# Pet memory and live behaviour

Arvind wants every desk pet to feel as **live** as the cats (climb, chase, social play, pointer reactions) and to **remember** mood, fatigue, and what they were doing between sessions.

Copper and Ember (`species: model` via `~/Library/Application Support/SnowDesk/Pets/<id>/`) already ship rigged USDZ clips. They do **not** yet run the cat planner or persist state. This note is the implementation contract for Claude / Codex on `main`; Cursor does not edit claimed or dirty pet-engine Swift.

## What exists today

| Piece | File | Behaviour | Persisted? |
|-------|------|-------------|------------|
| Cat planner | `CatTraversal.swift` | Modes (`peek`, `stroll`, `climb`, `social`, …), intents (`roam`, `bird`, `nap`, …), ledges, toys, birds, partners | No |
| Mood / traits | `CatLife.swift` | `Mood` (curious, frisky, …), `CatLife.update(time:fatigue:energy:)`, action weights | No — reset each launch |
| Fatigue | `CatTraversal` | `fatigue` 0…1, drives naps and intent offers | No |
| Recent intents | `CatTraversal` | `recent: [Intent]` ring (in-memory) | No |
| Settings | `PetProfile` | `cp.<id>Shown`, `Size`, `Energy`, `Outfit` in `UserDefaults` | Yes |
| Model pets | `Pets3D.swift` / `Pet3D` | Floor walk, hop, sit, sleep, simple ledge hop; `decide()` random timer | No `CatLife`, no climb/social |

**Gap:** Cats feel alive because of `CatTraversal`; models only get `Pet3D` locomotion. **Memory:** nothing is saved across app restarts except control-panel prefs.

## Copper / Ember clips (installed packs)

Both `pet.json` files map:

| Key | USDZ action |
|-----|-------------|
| `idle` | idle |
| `walk` / `run` | walk |
| `sit` | sit |
| `sleep` | sleep |
| `jump` / `hop` | jump |

Optional `look` exists in Blender export but is not referenced in `pet.json`. Add `"look": "look"` if the planner wants a glance-at-pointer clip.

Suggested `personality` block in each `pet.json` (read into `PetProfile.personality` once factory uses `CatLife`):

```json
"personality": {
  "energy": 0.85,
  "curiosity": 0.7,
  "sociability": 0.55,
  "confidence": 0.6,
  "sleepiness": 0.35,
  "company": 0.5,
  "hunting": 0.45
}
```

## Persisted memory (proposal)

Store one JSON blob per pet id under **`UserDefaults`**, domain `local.snowdesk.app`:

**Key:** `petMemory.<petId>` (e.g. `petMemory.copper`, `petMemory.midnight`)

```swift
struct PetMemoryRecord: Codable {
    var savedAt: TimeInterval
    var mood: String          // CatLife.Mood raw value
    var fatigue: Double       // 0…1
    var elapsed: Double       // planner clock slice to restore rhythm
    var lastIntent: String?   // CatTraversal.Intent
    var recentIntents: [String] // last 6, newest last
    var mode: String?         // CatTraversal.Mode when saving
    var positionX: Double
    var positionY: Double
    var direction: Double     // -1 or 1
    var ledgeKey: String?     // optional stable shelf/window id if perched
    var screenUUID: String?   // NSScreen number or display ID
}
```

**Rules**

- Load in `DesktopPet` init (after `profile` known): merge into `life`, `fatigue`, `position`, `direction`, `recent`; clamp fatigue; if `savedAt` older than 12h, decay fatigue and soften mood toward `curious`.
- Save on `detach()`, on app terminate notification, and every **30s** while visible (throttled per pet id).
- Post `SnowDeskSettingsChanged` is not needed; memory is opaque to the control panel unless we add a “Reset pet memory” debug action later.

**Reactions to remember (extend record later):** last pet interaction, last pointer swat, last toy/ball session end time — piggyback as `lastReaction: String?` + `reactionAt: TimeInterval`.

## Making model pets live (reuse cat brain)

Smallest path that does not fork behaviour:

1. **`PetMemoryStore.swift`** (new) — encode/decode `PetMemoryRecord`, load/save helpers. No SceneKit.
2. **`CatTraversal.swift`** — call store on init/`detach()`/timer; map `life.mood`, `fatigue`, `mode`, `position`, `recent` ↔ record. *(Codex owns dirty file — coordinate claim.)*
3. **Model species:** replace or supplement `Pet3D` factory for `species == "model"`:
   - **Option A (preferred):** `ModelCatTraversal` — copy of `CatTraversal` planner hooks but `FelineModel` → existing `ModelBody` + `PetViewport` (same as `Pet3D`). Reuse `CatLife`, intents, memory store. Climbing animations may fall back to `jump` / procedural until species-specific clips exist.
   - **Option B:** Extract shared `PetPlanner` class from `CatTraversal` used by both `FelineModel` and `ModelBody` rigs. Larger refactor.

**Do not** duplicate wander logic in `Pets3D.decide()`; delete that path once `ModelCatTraversal` ships.

**Files touched (expected):** `PetMemoryStore.swift` (new), `CatTraversal.swift`, `CatLife.swift` (optional `init(memory:)`), `PetRegistry.swift` (factory for `model`), possibly `Pets3D.swift` (Claude’s claim — hand off Model factory change to Claude or release claim).

## Exact hooks (checklist for Codex / Claude)

- [ ] `PetRegistry.init()` — `factories["model"] = { ModelCatTraversal($0, profile: $1) }` instead of `Pet3D` only, or register alongside when profile has `pet.json` `live: true`.
- [ ] `CatTraversal.init` / `ModelCatTraversal.init` — `if let mem = PetMemoryStore.load(profile.id) { apply(mem) }`.
- [ ] `CatTraversal.detach()` — `PetMemoryStore.save(profile.id, snapshot())`.
- [ ] `CatTraversal.update` — every ~30s `PetMemoryStore.save` if changed.
- [ ] `applicationWillTerminate` in `AppDelegate` — save all `scene.pets` memory snapshots.
- [ ] Tests: `PetMemoryStoreTests` round-trip JSON; optional `CatTraversal` applies restored position on primary screen only.

## DeskPets art (Cursor lane)

Blender sources: `Tools/DeskPets/`. Previews: `Tools/DeskPets/previews/`. Packs install to Application Support; no Swift required for clip names to match `pet.json` above.

## Ownership

| Work | Owner |
|------|--------|
| `PetMemoryStore`, planner + model traversal | Codex (CatTraversal dirty) / Claude (`Pets3D` claimed) |
| `docs/PET-MEMORY.md`, board log | Cursor (Grok) |
| Copper/Ember USDZ | Cursor — rebuild with `bash Tools/DeskPets/build.sh` |