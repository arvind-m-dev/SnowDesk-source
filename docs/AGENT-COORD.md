# SnowDesk agent coordination

Claude Desktop, Codex Desktop, and Cursor (Grok) share these folders. They are two checkouts of one git repo.

| Checkout | Branch | Path |
|---|---|---|
| Main app | `main` | `/Users/arvind/Documents/Work_projects/REA/SnowDesk` |
| Photo-to-pet | `pet-photo` | `/Users/arvind/Documents/Work_projects/REA/SnowDesk-petphoto` |

Uncommitted edits stay in the checkout that made them. The same path edited in both checkouts conflicts when the branches meet.

## Before you edit

1. Read [AGENT-BOARD.md](AGENT-BOARD.md).
2. Run `git status --short` in the checkout you are in.
3. If a file you need is on the board, or its mtime is newer than your last look and you did not write it, leave it. Pick another file or wait.
4. Add your own claim to the board (agent, time, paths, task). Then edit.
5. Remove the claim when you stop, even if the work is unfinished. Say so in the log.

## Lanes

Stay in your lane unless the board shows the path is free and your task cannot be done otherwise. Claim the exception before editing.

| Agent | Owns | Leaves alone |
|---|---|---|
| **Claude Desktop** | Pet engine on `main`: walking, sitting, sleeping, jumping onto windows and UI ledges, pointer reactions, several pets, Pet menu, vector cat, sprite-strip loader, scheduler, auto-hide during calls. Small hooks in `SnowScene`, `AppDelegate`, and `Settings` that those features need. | `pet-photo` checkout. `Assets/Pets/pets.json` and `Assets/schedule-presets.json` while Grok has them claimed. Any path on the board. |
| **Codex Desktop** | App features on `main` that are not the pet engine: gifts and greetings, sound, lights, cozy room, inactivity, menu polish around those. | Pet-engine files Claude has claimed (`CatRig.swift` and later pet/scheduler files). `pet-photo` checkout. JSON personality and preset files. Any path on the board. |
| **Cursor (Grok)** | `docs/`, coordination files, `Assets/Pets/pets.json`, `Assets/schedule-presets.json`. Photo-to-pet only in the `pet-photo` checkout, and only `Sources/SnowDesk/PetPhoto.swift`, `Tests/SnowDeskTests/PetPhotoTests.swift`, `Tests/SnowDeskTests/Fixtures/`, plus a test target in that checkout's `Package.swift`. | Swift on `main` that is dirty or claimed. Do not commit, reset, stash, or reformat another agent's work. |

ChatGPT does not edit the repo. Sprite strips are saved by the user into `Assets/Pets/<pet-id>/`.

## Shared rules

- Clicks pass through to other apps. `⌘`-click is for SnowDesk objects. `⌃⌥S` hides the overlay. Do not change that unless the task is about it.
- One `SceneEffect` per feature. Snow piles in `SnowScene`; other weather is `AmbientWeather`.
- No new packages. macOS 14, Swift package, SpriteKit and AppKit only.
- Do not commit unless the user asks. Never `git add` a path you did not change. Never commit a secret.
- Do not push, force-push, or amend unless the user asks.
- Build with `./build.sh` only when you need to verify your own change. A universal build is slow; do not start one while another build is running.
- Art, names, and code stay original. Nothing copied from Fureverdock or Purrsona.

## Project map

Menu-bar accessory app (`main.swift` → `AppDelegate`). One transparent SpriteKit overlay per screen, just under the Dock, every Space. `WindowTracker` reads window frames with no Screen Recording permission. Each window and the ground has a `Pile`. `Settings` is `UserDefaults`.

| Area | Files |
|---|---|
| Scene, snow, perched objects | `SnowScene.swift`, `Pile.swift`, `Textures.swift` |
| Other weather, city weather | `Weather.swift`, `WeatherService.swift` |
| Seasons, festivals | `Seasons.swift`, `Events.swift` |
| Birds, bats, skiers, UI ledges | `Birds.swift`, `Bats.swift`, `Skiers.swift`, `UIPerches.swift`, `Ledge.swift` |
| Santa, snowmen, frost, plough, fire, lights | `Santa.swift`, `Snowman.swift`, `SnowmanBuilds.swift`, `Frost.swift`, `Plough.swift`, `Fireplace.swift`, `Lights.swift` |
| Wallpapers, trees, cozy room, 3D cat vehicle | `Wallpapers.swift`, `WallpapersMore.swift`, `Decor.swift`, `CozyRoom.swift`, `Models3D.swift`, `Snowcat3D.swift` |
| Shell | `AppDelegate.swift`, `Settings.swift`, `HotKey.swift`, `Sound.swift`, `SceneActions.swift` |
| In progress beside the plan | `CatRig.swift` (vector cat), `Greetings.swift`, `Inactivity.swift` |

Plan for pets and the scheduler: [PETS-PLAN.md](PETS-PLAN.md).
