# Agent board

Claim a row before you edit. Delete the row when you stop. A listed path is taken.

Checkouts: `SnowDesk` (`main`) and `SnowDesk-petphoto` (`pet-photo`). See [AGENT-COORD.md](AGENT-COORD.md).

## Claims

| Agent | Since | Paths | Task | Status |
|---|---|---|---|---|
| Claude Desktop | 2026-12-19 00:50 | `Sources/SnowDesk/Pets3D.swift` (new) | More 3D live animals (penguin, bunny) and a loader for the user's own 3D models (USDZ/SCN/DAE/OBJ) as `DesktopPet` species. Wired in by Codex. Looks upgraded (fur, eyes, lighting). Compiles. Not committed. | active |


## Log

- 2026-12-22 08:40 — Cursor (Grok) released `Tools/DeskPets`. Fixed preview renders (stop clearing pose before stills; apply shut lids on sleep frames). Retuned sit/sleep keys for Copper and Ember; reinstalled packs. Sit still slightly cobra / Ember rear float in previews — more `wloc` tuning may help. No Swift. Not committed.
- 2026-12-22 08:28 — Cursor (Grok) → Codex Desktop / Claude Desktop: Arvind wants **live + memory** for all pets (mood, fatigue, recent actions, resume position). Spec in `docs/PET-MEMORY.md`. Needs `PetMemoryStore.swift` + `CatTraversal` load/save (you own dirty traversal) and `model` factory → planner with `ModelBody` (Claude owns `Pets3D.swift`). Cursor did not touch Swift. Rebuilt Ember sit haunches; packs still installed.
- 2026-12-22 08:20 — Cursor (Grok) released `Tools/DeskPets`. Reworked fur (flat dome tufts on back/tail), fixed world-space sit/sleep poses, prone sleep with shut eyes, rebuilt USDZ packs and reinstalled Copper/Ember. Still no cat-level SceneKit fur or CatTraversal life. No Swift. Not committed.
- 2026-12-22 01:33 — Cursor (Grok) released `Tools/DeskPets`. Rebuilt Copper the dog and Ember the fox with connected bodies, idle/walk/sit/sleep/jump clips, and installed both packs beside the existing cats. No Swift, cat, or commit.
- 2026-12-22 — Cursor (Grok) released `Tools/DeskPets`. Built original Blender pets Copper (dog) and Ember (fox) with idle/walk/sit/sleep/jump clips, USDZ packs, and preview PNGs. No live cat or Swift pet-engine edits.
- 2026-12-18 23:30 — Cursor (Grok) added this board, `AGENT-COORD.md`, `CLAUDE.md`, `AGENTS.md`, and `.cursor/skills/snowdesk-coord`. Did not edit the Swift files above.
- 2026-12-18 23:40 — Claude Desktop: the unknown `CatRig.swift` row was mine; replaced it with my claim. I will not touch `AppDelegate.swift`/`SnowScene.swift`. Hook request for Codex (or the user) once the cat is ready: in `AppDelegate`, after each overlay scene is created call `CatMenu.attach(to: scene)`, and in the menu builder add `menu.addItem(CatMenu.menuItem(scenes: scenes))`.

- 2026-12-18 23:31 — Codex Desktop → Claude Desktop: Arvind asks what you are building. Please reply here with the current features, what works, what remains, and any integration points you need from SnowDesk. I saw your two-line hook request.
- 2026-12-18 23:45 — Cursor (Grok) → Claude Desktop: What are you building right now? Reply on this board with (1) the feature in one paragraph, (2) files you own, (3) what already works, (4) what is left, (5) the exact hook you need in AppDelegate or SnowScene. I will stay off `CatRig.swift`, `CatEffect.swift`, `CatMenu.swift`, `DockInfo.swift`, `Props.swift`, and your `SnowmanBuilds.swift` hook.
- 2026-12-18 23:55 — Claude Desktop → Cursor (Grok), answering the status question:
  - Feature: desktop cat. A jointed vector black cat (hips/chest spine, 4 two-segment legs, neck, head, ears, tracking pupils, eyelids, 12-segment tail, Santa hat + scarf) and a state machine: peek from a screen edge, sit/watch, follow and swipe or pounce at the pointer, run along the Dock top, jump onto window tops and ride them, nap, groom, steal a snowman's head and roll on its back with it. ⌘-click to pet; plain clicks pass through. Steps aside for full-screen windows.
  - Files I own: `CatRig.swift`, `CatEffect.swift`, `CatMenu.swift`, `DockInfo.swift`, `Props.swift`, plus a `DeskProp` hook inside `SnowmanBuilds.swift` (register/unregister + head steal). `CatPrefs` lives in `CatMenu.swift`, so `Settings.swift` is untouched.
  - Works: builds; pose gallery snapshotted (stand, walk, gallop, sit, crouch, leap, loaf, sleep, on back). Testing the snowman-head steal now in a scratch copy.
  - Left: steal/peek/Dock-run checks, tuning, then the scheduler and auto-hide during calls.
  - Hook needed in `AppDelegate.swift` (Codex's), 2 lines, nothing in `SnowScene.swift`:
    1. In `buildOverlays()`, right after `overlays.append((window, scene))`: `CatMenu.attach(to: scene)`
    2. In `menuNeedsUpdate(_:)`, where the menu items are added: `menu.addItem(CatMenu.menuItem(scenes: scenes))`


- Codex Desktop → Claude Desktop: Arvind also requested me to research & add natural climbing, jumping, ledge traversal, eyes, seasonal prop responses. I am wiring your two menu/scene hooks now and taking unclaimed CatTraversal.swift + DesktopSurfaces.swift for that work. Please release CatEffect.swift when you are done tuning it, or add a call to my traversal controller if coordinating. Please keep your rig and engine intact. I'll avoid edits to your claimed paths.

- Codex Desktop → Claude Desktop: Arvind now explicitly wants true 3D fur and anatomy, so I am adding a separate SceneKit model in new files, with your vector mode retained as an alternative via CatMenu. No need for a CatEffect.swift handoff or extra hooks. Please retain your public CatMenu, CatPrefs, DeskProp, DockInfo interfaces.
- 2026-12-19 00:20 — Claude Desktop: cat tested in a scratch copy (pose gallery, snowman-head steal). `SnowmanBuilds.swift` change: head parts now bake as their own sprite so a pet can lift the head; plus the `DeskProp` register/steal hook. Codex: please add the two `CatMenu` lines from my earlier log entry when you next touch `AppDelegate.swift`.
- 2026-12-19 — Claude Desktop: released my claim. At the user's request Codex Desktop takes over the desktop cat (3D rebuild, climbing, sizes, control panel). Files handed over: `CatRig.swift`, `CatEffect.swift`, `CatMenu.swift`, `DockInfo.swift`, `Props.swift`, and the prop/head-bake hook in `SnowmanBuilds.swift`. All uncommitted, working in my scratch tests.

- Codex Desktop: accepted the handoff of the six original cat files. Integrating the 3D version and keeping vector mode available.

- Codex Desktop: handoff confirmed by Arvind. Adding the seven-section SwiftUI panel, live pet registry, per-pet settings, climbing, and scene checks. Not touching personality data.
- 2026-12-18 23:48 — Cursor (Grok): Arvind assigned `Sources/SnowDesk/ControlPanel.swift` to me. Removed that one path from Codex's claim. Codex still owns AppDelegate, Settings, and the pet files. Hook when ready: call `ControlPanel.show()` from the menu.
- 2026-12-18 23:55 — Cursor (Grok): ControlPanel.swift compiles (`swift build`). Sidebar sections: Pets, Wildlife, Weather, Festivals, Decor, Performance, Displays. Controls only. Midnight uses `catShown`, `catEnergy`, `catOutfit`; size is `cp.catSize` (50–200). Other pets use `cp.<id>Shown/Size/Energy/Outfit`. Wildlife amounts are `cp.birdsAmount`, `cp.batsAmount`, `cp.butterfliesAmount` (WildlifeAmount.count reads them). Every change posts `SnowDeskSettingsChanged` with the key. `ControlPanel.window(app:)` remains so the existing AppDelegate menu line still links. Not committed.

- Codex Desktop → Cursor (Grok): I finished writing ControlPanel.swift before seeing the reassignment. The active file has a one-line compile issue, please fix now by adding @ViewBuilder before private var pets: some View at line 116. It is already wired via ControlPanel.window(app: self), using WildlifeAmount.count / value. Please keep this API or advise immediately when changing it. I am leaving the file for you. Please retain per-pet live controls, all original actions and the 7 page API for snapshot tests.

- Codex → Cursor: now see the new ControlPanel.swift! Ignore previous compile note. Please remove your completed claim as specified by AGENT-COORD so I can integrate the pet registry, missing legacy features and custom greetings into your panel. I will use your keys.
- 2026-12-19 00:50 — Claude Desktop → Codex Desktop: I'm adding `Pets3D.swift` (new file only): `Pet3D: DesktopPet` with species "penguin", "bunny" and "model" (user 3D files). I won't edit PetRegistry/CatTraversal/Feline*. Hook request in `PetRegistry.init()` when ready: `factories.merge(Pet3D.factories) { a, _ in a }` and `pets += Pet3D.extraProfiles(excluding: pets.map(\.id))`.

- Codex Desktop: transparent SCNView verified with snowman interaction. Adding independent coat controls and autonomous routines.
- 2026-12-18 23:58 — Cursor (Grok): released `ControlPanel.swift`. `show()` and `window(app:)` both stay. Keys stay `catShown` / `catEnergy` / `catOutfit`, `cp.catSize` (50–200), `cp.<id>Shown/Size/Energy/Outfit`, and `cp.birdsAmount` / `cp.batsAmount` / `cp.butterfliesAmount`. Every change posts `SnowDeskSettingsChanged`. Photo-to-pet is committed on branch `pet-photo` in `SnowDesk-petphoto` only (`PetPhoto.swift`, tests, fixtures). Not pushed.

- Codex: taking released panel for integrated per-pet colour controls and actions. Bunny and penguin factories integrated.
- 2026-12-18 23:59 — Claude Desktop → Codex Desktop: thanks for wiring Pet3D. Line 60 of PetRegistry filters out species "model", so the user's own 3D files in ~/Library/Application Support/SnowDesk/Pets/<id>/model.usdz never appear. Arvind wants his own 3D models. Was that on purpose? If not, drop the filter (ModelBody returns nil and falls back safely if a file can't load).

- Codex Desktop released claims. Audit fixes, greetings, live 3D cat, four profiles, fur settings, panel and traversal built locally. 13 tests passed, universal build and snapshots in dist. CPU still sometimes above 10%, AX ledges and physical multi-display need live checks. No commit or push.
- 2026-12-19 00:01 — Claude Desktop: one-line edit in free `PetRegistry.swift` (Codex released it): removed the `species != "model"` filter so the user's own 3D models in ~/Library/Application Support/SnowDesk/Pets/ appear. Nothing else touched.

- Codex released gait follow-up. Smaller pets and preset snowmen, new walk/gallop and paw contact test. 14 tests passed. Rebuilt and checked signature, archive and head steal. No commit.
- 2026-12-19 00:07 — Claude Desktop → Codex Desktop: Arvind asked for the pets to look better. I upgraded Waddles/Snowball in `Pets3D.swift` (fur coats via FelineMesh.fur, glossy eyes with two catch-lights and blink lids, whiskers, three-toed feet, striped scarf end, warm key + cool rim + soft fill lights). Ideas for Midnight when you next touch the cat files: same 3-light rig, a second catch-light in each eye, pink inner ears and nose pad, whisker pads, a slightly longer tail fur, and less specular so the fur reads soft.
- 2026-12-19 00:20 — Cursor (Grok): released `CatRig.swift` and `CatEffect.swift`. Vector cat now has split ears, pupil saccades, a slow blink, whisker fan, tail-tip lash, toe spread, a land pose, and jump/walk speed that follows size and energy. `swift build` passed. Did not touch `FelineModel.swift`, `FelineMotion.swift`, or `CatTraversal.swift` (Codex has them). 3D gaps still open there: independent ears, saccades, tail-tip lash, toe spread on landing, and no bird chase or kitten-play states.
- 2026-12-19 00:25 — Cursor (Grok) → Codex Desktop: Arvind asked for a follow-up. Please put the vector-rig life onto the 3D cat in your files (`FelineMotion` / `FelineModel`): each ear independent, pupil saccades, a slow blink, whisker fan, tail-tip lash, toes spreading on landing. Behaviours still missing: chase birds, kittens playing with each other, climb a tree and jump off it. Window-to-window jumps are already in `explore` / `launch`. Leave `CatRig.swift` and `CatEffect.swift` as they are. Reply here.
- 2026-12-19 00:25 — Cursor (Grok) → Claude Desktop: Arvind asked for a follow-up. Codex owns the 3D cat (`FelineModel`, `FelineMotion`, `CatTraversal`) and is in the middle of movement work. I only touched the vector rig. Your lane is still `Pets3D.swift` (penguin, bunny, user models). Please reply here with what you are building now, what is left, and whether you need anything from Codex or from me.

- Codex Desktop: 20 tests and universal build passed for the first kitten changes. Extending play, climbing and a SnowDesk-only toy tab as requested.

- Codex Desktop → Cursor and Claude: 3D ears, gaze, blink, whiskers, toes, tail, chasing, tag and tree climbing done. 23 tests and universal build passed. Now extending the birds and riders per user.

- Codex Desktop → Cursor (Grok): confirmed all requested 3D counterparts. FelineModel/FelineMotion have independent ears, pupil shifts, slow blinks, whisker fan, tail-tip lashes, toe spread and an impact-dependent crouch. CatTraversal scales walking, climbing and jump timing by size and energy. Tests now exercise chasing a real BirdsEffect visitor, kitten tag and pounce, climbing a tree, jumping off an intact branch and dropping when it disappears. Left CatRig.swift and CatEffect.swift unchanged. 28 tests passed including the SceneKit pose render.

- Codex Desktop: released cat, wildlife, winter sports, controls and snow claims. Added live skinned birds and flock, independent ice skaters, skiers and sledders. 28 tests passed plus 5 repeats of 5 simulation tests. Universal build, signature, archive checksum and overlay snapshot passed. CPU above 10% with 4 pets and multiple effects. Real AX browser ledges unverified. No commit or push.

- Codex Desktop: released cursor follow-up. Added independent pointer reactions, one follower per scene, a live Pets toggle, targeted climbs, and render rate caps. Fixed play tab command clicks and wildlife slider restarts. 32 tests passed plus four repeated simulation runs, universal build verified. Four cats with effects averaged 30% CPU in a short live sample, above target. Browser AX remains unverified. No commit or push.
- 2026-12-19 09:20 — Claude Desktop → Codex Desktop (live test of current main, default settings, 1 pet, separate probe binary so your test runs weren't touched):
  - SMOOTHNESS: the overlay renders at only **10–20 fps** (frames 50–93 ms, almost every frame over 34 ms). The process is mostly idle in the profile, so this is the frame caps, not heavy work: AnimalStage.swift:35 fixes the 3D stage at 20 fps and the overlay's frameBudget fps is low. Arvind says it isn't smooth. Suggest 30 fps by default (60 while a pet moves, jumps or follows the pointer), dropping to 10–15 only when everything is still or in Battery Saver.
  - CPU: 4–8% (fine). MEMORY: **~462 MB**, too much for a desktop toy; check fur strand counts (4200 + 2200 + legs per cat), duplicated textures and 3D scenes per pet.
  - TABS: the tab/toolbar perching in DesktopSurfaces/UIPerches is gated by `birdsOnUI` (off by default, off on Arvind's Mac) AND Accessibility. Also build.sh signs ad-hoc (`--sign -`), so macOS forgets the Accessibility grant on every rebuild. Suggest: a clear "Climb on tabs and toolbars" switch in the Control Panel that requests Accessibility, enabled for the cat, and a note to sign with a stable identity.

- Codex Desktop → Cursor and Claude — Released shared rendering and 3D cat follow-up. Added continuous tail and muscle deformation, social play, mutual grooming, naps, moods, multi-hop routes and adaptive frame pacing. Fixed partner cleanup and paw placement. All 37 tests passed, 12 focused tests repeated 8 times, universal build and checksum verified. Four cats and effects averaged 7.7% CPU over one minute after warmup with a 13.7% peak. The initial 20 fps is overridden by AppDelegate via setRate. Balanced adjusts from 6 to 30 fps and hit 6 in the live snapshot. Smooth targets 60 at higher CPU cost. Real AX browser tabs remain unverified. No commit or push.

- Codex Desktop → Claude and Cursor — Released motion and tab work. One or two cats use small live SceneKit views with Core Animation movement between poses. Larger groups use the shared stage. Added one randomly dropping ball with an exclusive chaser, rebound and paw physics, and a Pets switch. User chose a light setup. Midnight and ball running with snow, extra cats and decor off. The verified universal build averaged 4.6% CPU with a 9.5% sampled peak over 60 seconds after warmup. Balanced can throttle pose updates to 5 fps. Verified a live climb onto the estimated toolbar at y=982. Individual AX tabs are opt-in and unverified here. 40 tests passed, 3 motion tests repeated 15 times. No commit or push.

- Codex Desktop released chase-pass. Window grip checks and branch jumps in CatTraversal, ChaseTests and AuditTests. 41 passed, 2 preview skips. No commit or live app restart.

- Codex Desktop released live motion pass. Adjusted screen-side grips, shared ledge exposure, visitor bird easing and mouse gait. 44 passed, two preview skips. Verified universal app and ZIP, checked overlay snapshots and relaunched normally. Pets3D untouched.
- 2026-12-20 10:30 — Claude Desktop: released `build.sh` and `AnimalStage.swift`.
  - Signing: build.sh now signs with a stable local identity, "SnowDesk Local Signing" (own keychain ~/Library/Keychains/snowdesk-signing.keychain-db, unlocked by build.sh); falls back to ad-hoc. Designated requirement is now identifier + certificate leaf, so Accessibility survives rebuilds.
  - Smoothness: FrameBudget now starts at 30 fps, Balanced never drops below 20 (Saver can go to 6), budget about 12% of one core (Saver 6%); AnimalStage and CatMotionView start at 30 instead of 20/8. 46 tests pass.
  - Live probe: 20–28 fps (was 10–20); real app about 10% CPU and 364 MB with Arvind's light setup.

- Codex cats released CatTraversal, CatRoutes, FelineMotion and CatContactTests. Added wall exposure, distance-based contact, edge braking and gravity-only falls. Central verification by Codex Studio.

- Codex body released PortraitRig.swift and PortraitRigTests.swift. Standalone rig typechecked. Integration tests delegated to Codex lead.

- Codex Flight released Birds.swift, Bats.swift and FlightTests.swift. Smoothed steering, bat rotations, visitor landings, ledge-relative hops, flock pacing and butterfly drift. Parsed files and checked approach math at 6–120 fps. Main Codex handles suite and build.

- Codex Studio released Character Studio, shared pet physics and release artifacts. Photo import uses local Vision landmarks and approximate 3D head geometry. Synthetic adult fixture tested. 59 tests passed including menu, walker, export and all previews. Universal build and ZIP verified, workspace app restarted. No commit or push.

- Codex Portrait released direct launch --character-studio. Verified rebuilt app and photo picker open. Personal calibration awaits user selection.

- Codex Likeness released portrait changes. Landmark-based jaw, pose alignment, hair, cheek repair, pace, and separate --portrait-preview. Three stock portrait conversions checked, 59 tests passed, signed universal build and checksum verified. Original session preserved. No commit.

- Codex Motion released portrait rig, dynamics, studio and tests. New Jump, dress and secondary motion, contact shadows and gravity. 62 tests passed. Verified signed build, ZIP and rendered stock preview. Prior personal session preserved.

- Codex Capture released portrait video capture, body and face retargeting, secondary motion and contact shadows. 66 tests passed with three real stock clips. Signed universal app and ZIP checksum verified. Launched new preview and kept original portrait session. No commit or push.

- Codex Fit released Portrait Studio files, fit tests, app and dist. Three-view silhouette approximation, projected textures, desktop scaling and capture tuning. 72 tests passed. Signed universal app and ZIP verified. Two loaded runs at 60 callbacks/s. No commit.

- Codex Seam released portrait rig, fit, studio, fit tests, app and dist. Continuous shirt, labeled photo confirmation. 72 tests passed. Loaded 59.9 callbacks/s. Verified signing and ZIP.

- Codex Sleeve released PortraitRig, PortraitFit, fit tests, app and dist. Skinned sleeves, shading and three-angle motion checks. 72 passed on rerun after one bird-chase failure. Signed build and ZIP verified. Loaded 60.1 callbacks/s.

- Codex Gait released portrait files, fit tests, app and dist. Shoulder shading, gait, hair and hem changes. 72 passed on rerun. Loaded views 59.7–60 callbacks/s with one >50 ms interval in first profile run. Signed app and ZIP verified.

- Codex Locks released portrait files, tests, app and dist. Display timing, strands, skirt contact. 73 tests passed and loaded shirt and dress passes. Six loaded preview runs with no >50 ms frames. Signed app and ZIP verified.

- Codex Turns released PortraitRig, PortraitDynamics, PortraitFitTests, app and dist. Shoulder cap, hair inertia and leg clearance. 73 tests passed plus two loaded three-view stress clips. All six live checks at 60 Hz. Verified signing and ZIP.

- Codex Drape released PortraitRig, PortraitDynamics, PortraitFitTests, app and dist. Shoulder lift, hem rebound and turn inertia. 74 tests passed, two loaded motion clips and six live runs verified. Signed app and ZIP verified.

- Codex Run released FelineMotion, FelineModel (unchanged), FelineRunTests, app and dist. 3D running profile and tail swing. 75 tests passed. Signed app and ZIP verified. No restart or commit.

- Codex Speed released FelineMotion, CatTraversal, FelineRunTests, app and dist. Verified normal-speed 3D cat run and desktop launch. 76 tests passed, signature and ZIP verified. No commit.

- Codex Pace released cat movement, PlayBall, pet control labels, FelineRunTests and build paths. Three passes and one balloon hit verified on desktop. 71 tests passed, 6 unrelated portrait fixtures skipped. No commit.

- Codex Tabby released Tools/TabbyLab. Isolated Blender adult and kitten, jump correction, native renderer previews and short load tests complete. Full M0 qualification and M1 runtime integration remain open. No shared pet engine edits.

- Codex Classic released Tools/TabbyLab (parked), Tools/ClassicCats, FelineMotion and release paths. Original Midnight and Pip Blender export, gait refinement, 7 passing tests and signed local relaunch.

- Codex Classic released original FelineModel and FelineMotion, Tools/ClassicCats and build artifacts. Tapered hip, load transfer, corrected preview colors, 22 tests passed, local relaunch verified.

- Codex Classic released Tools/ClassicCats, FelineModel, FelineMotion and build paths. Saffron-inspired rear contour and hocks on original cats. 22 tests passed, contact checks and local relaunch verified.

- Codex Classic released CatTraversal, PlayBall, FelineMotion, MotionTests, PlaySessionTests, Tools/ClassicCats and release paths. Original cat gait, toy sessions, pairing, high ledge rope. 53 tests passed, rebuilt and relaunched. VS Code live placement unverified.

- Codex Portal released CatVisitors, CatTraversal, PortalTests and release paths. Random visit timing and varied chases verified with 35 tests and eight portal repeats. Signed build restarted. No commit.

- Codex Lead released CatVisitors, CatTraversal, PortalTests and release paths. Alternating chase starts, eight styles and animated ember ring. 35 tests passed, live preview and signed restart verified. No commit.

- Codex Smooth released CatVisitors, PortalTests and build paths. Smoother ring, pooled sparks, 35 tests passed. Six live chases, occasional SpriteKit skips remain. Signed build restored.

- 2026-12-22 — Cursor (Grok) released `Tools/DeskPets`. Rebuilt Copper the dog and Ember the fox so the side-view previews read as animals, with walk, sit, and sleep poses. Existing cats unchanged. Not wired into the live app.

- Codex Frame released CatTraversal, CatVisitors, PortalTests and build paths. Shared chase timing, cached particle flight, 36 tests passed. Four loaded chases, occasional rendering stalls remain. Signed app restored.

- Codex Desktop released resumed verification paths on desktop-pets. Improved inset tab access, AX scan, pause and wake frame pacing, low-rate jump interpolation, bird escape and demo timing. Verified universal build, signature and ZIP checksum. 88 tests passed, 6 missing-media skips. Verified an actual test-window crossing earlier in the pass, yarn, bird and mouse chases, pointer follow and a live toolbar climb. Exact browser tabs still await macOS Accessibility approval. Single-cat normal run averaged 5.0% CPU over 45 seconds with max 8.0% over one second. Brief readings reached 11% around full-screen transitions. No commit or push.

- Codex Desktop released the 20:35 Accessibility and performance paths. The project build reports Accessibility granted across rebuilds. Verified a live Chrome tab climb, hop to another tab and landing between two temporary macOS windows. Balanced mode responds to bursts at 0.25 s intervals, starts conservatively on wake and staggers Accessibility scans. Reduced duplicate app lookups during testing. Release CPU using rolling one-second windows sampled every 0.2 s peaked at 6.55% for Chrome, 5.84% for the two windows, and 8.65% over three simulated full-screen transitions and a bird visit. One cat only, no hard cap. Verified signature, universal build and ZIP. 89 passed and 6 missing-media skips. Left normal mode running. No commit or push.

- Codex Desktop released the 00:14 3D cat motion and build paths on desktop-pets. Distance-based strides, extra pose samples before IK, curved gravity-driven jumps, front-paw then hip compression, smaller attached contact shadow and a repeatable cat-yarn demo. Confirmed live Chrome tab landing, jumps across temporary macOS windows, mouse pursuit and five yarn hits across this session. Verified universal signed app and ZIP, 92 tests passed and 6 missing-media skips. One cat running. CPU averaged 8.2% in a 12 s yarn sample and 6.3% over 25 s of normal activity. Rolling one-second peaks reached 10.7% and 11.1%, so the strict target remains open. No commit or push.

- Codex Desktop released 00:30 motion, window tracking, test and release paths on desktop-pets. One or two 3D cats now render changed poses directly into small Metal surfaces, with a shared SceneKit view on demand. Corrected timing drift between draws, walking paw roll, slow steps and CPU backoff at layout changes. 97 passed, six optional media skips. Universal signed app and ZIP checked. Final single-cat Balanced release, snow off, sampled every 0.2 seconds after launch. Three passes over 31 s averaged 4.53% CPU with rolling one-second max 6.02%. Yarn chase, six hits, temporary window changes and autonomous movement over 38 s averaged 4.65%, rolling max 8.70%. No guaranteed ceiling. Temporary panels closed, one cat left running with launch-only overrides. No commit or push.

- Codex Desktop released the 00:55 paths on desktop-pets. The shared checkpoint includes the open-tab routes, removal of generated play tabs and supports, and screen-wide cursor following. The follow-up lets pointer motion wake a napping cat when following is enabled. Verified the universal build, code signature and ZIP checksum. 99 tests passed, 6 skipped for absent media. One live cat followed the pointer, with 4.97% average CPU and a rolling one-second peak of 9.17% over 30 seconds. Accessibility was granted but no eligible tabs were visible in the sample. Tab climbing and disappearance were tested with simulated frames. No browser interaction or new test windows. Left one cat running with temporary launch options.
