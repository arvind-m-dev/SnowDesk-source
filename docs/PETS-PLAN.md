# SnowDesk pets + scheduler: plan and prompts

Goal: live desktop pets (a cat first, then more) that walk above the Dock, sit on window tops and UI ledges,
react to the pointer, and can be made to look like your own pet from a photo. Plus a scheduler so you pick
**what shows up when** (pets, snow, Santa, festivals, fireplace, forest…).

Inspired by the *idea* of desktop pets like Fureverdock (walks above the Dock, hide before screen share,
photo-to-pet). All art, names and code are our own: nothing is copied from Fureverdock or Purrsona.

## Who does what

| Who | Job | Delivers to |
|---|---|---|
| **Claude Code** (this session) | Pet engine in SnowDesk: walking, sitting, sleeping, jumping onto windows and UI ledges, pointer reactions, several pets at once, Pet menu, built-in vector cat (works before any art arrives), sprite-strip loader, scheduler window, auto-hide during calls, wiring the photo feature in, testing, commits | `SnowDesk/` on `main` |
| **ChatGPT** (image generation) | Pixel-art sprite strips for the pets | you save them into `SnowDesk/Assets/Pets/<pet-id>/` |
| **Grok** | Pet personalities and behaviour tuning as JSON, plus scheduler presets as JSON | you save them as `SnowDesk/Assets/Pets/pets.json` and `SnowDesk/Assets/schedule-presets.json` |
| **Cursor** | "Photo to pet": read a pet photo, cut the pet out, work out its fur colours and pattern | its own folder `SnowDesk-petphoto` (branch `pet-photo`); Claude reviews and merges |

Rules that keep everyone out of each other's way:
- Cursor works **only** in `/Users/arvind/Documents/Work_projects/REA/SnowDesk-petphoto` (a separate git worktree on branch `pet-photo`) and creates only the files its prompt names.
- ChatGPT and Grok never touch code. You paste their files into the folders above and tell Claude "assets are in".
- Claude never edits the `pet-photo` branch; it reviews and merges it when Cursor is done.

---

## Prompt 1 — ChatGPT (sprites). Paste as is.

```text
You are a pixel artist. Create ORIGINAL pixel-art animation sprite strips for a desktop pet app on macOS.
The pet walks along the bottom of the screen and sits on top of windows, so it is always drawn in SIDE VIEW,
FACING RIGHT, standing on the bottom edge of each frame. Do not imitate any existing app, game or brand.

Pet #1: "Ginger", an orange tabby cat — warm orange fur, darker orange stripes, cream chest and paws,
green eyes, pink nose, long expressive tail. Cute, round, readable at small size.

Technical rules (very important — the app slices these images automatically):
- One PNG per animation, TRANSPARENT background, no shadow, no ground line, no text, no border.
- Every frame is exactly 64 x 64 pixels, frames laid out left to right in ONE row, no gaps.
  So a 6-frame strip is 384 x 64 px.
- Crisp pixel art (hard edges, no anti-aliasing blur), limited palette (max ~16 colours).
- The cat is the same size and in the same place in every frame of every strip:
  paws touch the bottom pixel row (y = 63), body roughly centred horizontally, about 40–48 px long.
- Facing right in all strips (the app mirrors it for walking left).

Make these strips (name : frames : what happens):
1. idle.png    : 4 : standing, gentle breathing, tail sways
2. walk.png    : 8 : relaxed walk cycle, loops seamlessly
3. run.png     : 6 : fast gallop, loops
4. sit.png     : 4 : sitting, blinks, tail curls (loopable)
5. sleep.png   : 4 : curled up asleep, slow breathing (loopable)
6. jump.png    : 6 : crouch, push off, mid-air stretched, falling, landing, recover
7. groom.png   : 6 : sitting and licking a front paw
8. paw.png     : 6 : batting at something above with a front paw (playing with a snowflake)
9. lookup.png  : 2 : sitting, head tilted up looking at something
10. stretch.png: 6 : big cat stretch, front down, back up, then back to standing
11. pounce.png : 6 : wiggle, leap forward low, land with paws out

Deliver each strip as its own downloadable PNG with the exact file names above.
If you cannot make one image per strip, give one sheet with one strip per row in the order above,
each row 8 frames wide (512 px), unused cells transparent, and tell me the frame count per row.

After Ginger, ask me if I want the next pets with the same rules:
"Pepper" (black-and-white tuxedo cat), "Mochi" (grey British shorthair), "Biscuit" (corgi dog),
"Snowball" (white bunny), "Waddles" (penguin).
```

---

## Prompt 2 — Grok (behaviour + scheduler presets). Paste as is.

```text
I am building desktop pets for a macOS menu-bar app. Pets walk along the bottom of the screen above the Dock,
can jump onto the top edge of app windows and onto UI ledges, react to the mouse pointer, and must never get in
the way of work (clicks always pass through to apps; pets fade when the pointer is near unless being petted).

Design believable, charming personalities and behaviour tuning. Output ONLY valid JSON (no comments, no prose)
in exactly this schema, for these pets: ginger (orange tabby cat, curious and playful), pepper (tuxedo cat,
lazy and dignified), mochi (grey British shorthair, sleepy and shy), biscuit (corgi, energetic and friendly),
snowball (white bunny, timid, hops), waddles (penguin, clumsy, slides on snow).

{
  "version": 1,
  "pets": [
    {
      "id": "ginger",
      "displayName": "Ginger",
      "species": "cat | dog | bunny | penguin",
      "personality": { "energy": 0-1, "curiosity": 0-1, "shyness": 0-1, "sleepiness": 0-1, "playfulness": 0-1 },
      "speeds": { "walk": px_per_sec, "run": px_per_sec, "jumpHeight": px },
      "animationFps": { "idle": n, "walk": n, "run": n, "sit": n, "sleep": n, "jump": n, "groom": n, "paw": n, "lookup": n, "stretch": n, "pounce": n },
      "states": {
        "<stateName>": { "minSeconds": n, "maxSeconds": n, "next": { "<stateName>": probability, ... } }
      },
      "pointer": {
        "noticeRadius": px, "lookAtChance": 0-1, "followChance": 0-1, "pounceChance": 0-1,
        "pounceRadius": px, "fleeIfFasterThan": px_per_sec, "pettingHoverSeconds": n, "pettingReaction": "purr | wag | nuzzle | flap"
      },
      "perching": { "jumpOntoWindowsChance": 0-1, "maxJumpUp": px, "preferHighPlaces": 0-1, "napOnWindowsChance": 0-1 },
      "weatherReactions": { "snow": "text", "rain": "text", "storm": "text", "night": "text" },
      "sounds": ["short sound idea names, e.g. purr, soft-meow, chirp"],
      "idleQuirks": ["2-5 short, distinctive behaviours"]
    }
  ],
  "statesAllowed": ["idle", "walk", "run", "sit", "sleep", "jump", "groom", "paw", "lookup", "stretch", "pounce"]
}

Rules: every "next" map uses only statesAllowed and its probabilities add up to 1.0. Speeds are for a 64 px tall
sprite on a 1920 px wide screen (walk 25–60, run 90–180). Make each pet feel different. Keep pets calm during
typical work hours behaviour-wise (more sitting/sleeping), more playful when the pointer is idle for long.

Then, as a SECOND separate JSON block, give 8 scheduler presets in exactly this schema:

{
  "version": 1,
  "presets": [
    {
      "id": "workday-calm",
      "name": "Workday calm",
      "description": "one sentence",
      "rules": [
        {
          "days": ["mon","tue","wed","thu","fri","sat","sun"],
          "from": "HH:MM", "to": "HH:MM",
          "dates": null or ["MM-DD", ...],
          "show": ["pets","snow","weather","santa","festival","fireplace","forest","lights","birds","river","wallpaper"],
          "hide": [same names],
          "pets": ["ginger", ...] or null,
          "weather": "snow | rain | storm | leaves | petals | fireflies | meteors | mist | cloud | clear | follow-city | null",
          "intensity": "light | medium | heavy | null",
          "hideDuringCalls": true or false
        }
      ]
    }
  ]
}

Include presets for: workday calm, cozy evening, weekend fun, focus mode (almost nothing), Christmas week,
night owl, rainy-day mood, presentation-safe (everything hidden while a call or screen share is likely).
```

---

## Prompt 3 — Cursor (photo to pet). Open the folder first, then paste.

Open this folder in Cursor (File → Open Folder):
`/Users/arvind/Documents/Work_projects/REA/SnowDesk-petphoto`

```text
You are working in a Swift Package (macOS 14+, Swift 5 language mode) for a menu-bar app called SnowDesk.
This folder is a git worktree on branch `pet-photo`. Another AI is changing other files on `main` at the
same time, so follow these limits exactly:

ONLY create these new files, and change nothing else except adding a test target to Package.swift:
- Sources/SnowDesk/PetPhoto.swift
- Tests/SnowDeskTests/PetPhotoTests.swift
- Tests/SnowDeskTests/Fixtures/ (a few small sample pet photos you generate or that are public-domain)
Do not edit any other existing file. Do not rename anything. Do not reformat other files.

Task: "photo to pet". Given a photo of the user's real cat or dog, produce (1) a cut-out of the pet and
(2) a compact description of its look that the app will use to recolour its pixel-art pet sprites.

Implement exactly this public API in Sources/SnowDesk/PetPhoto.swift:

import AppKit
import Vision
import CoreImage

struct RGB: Codable, Equatable { var r: Double; var g: Double; var b: Double }   // 0...1, sRGB

enum FurPattern: String, Codable, CaseIterable {
    case solid, tabby, tuxedo, calico, tortoiseshell, bicolor, pointed, spotted
}

struct PetLook: Codable, Equatable {
    var species: String          // "cat", "dog" or "unknown" (from Vision animal recognition)
    var base: RGB                // main fur colour
    var secondary: RGB           // stripes/patches colour (same as base if solid)
    var belly: RGB               // chest/belly/paws colour (lightest large area)
    var eyes: RGB                // best guess, default warm green for cats, brown for dogs
    var pattern: FurPattern
    var patternStrength: Double  // 0...1, how visible the pattern is
    var confidence: Double       // 0...1 overall
}

enum PetPhotoError: Error { case unreadableImage, noPetFound }

enum PetPhoto {
    /// Foreground cut-out of the pet (transparent background), trimmed to its bounds.
    static func cutout(from imageURL: URL) async throws -> CGImage
    /// Analyse fur colours and pattern from the pet's pixels only.
    static func analyze(imageURL: URL) async throws -> PetLook
    /// Map one of our template sprite colours to the user's pet colours (used to recolour sprites).
    /// Template palette roles: "base", "secondary", "belly", "eyes", "outline". Outline stays dark.
    static func recolor(sprite: CGImage, look: PetLook, templateRoles: [RGB: String]) -> CGImage
}

How:
- Use Vision only (no third-party packages, no network): VNRecognizeAnimalsRequest for species,
  VNGenerateForegroundInstanceMaskRequest (macOS 14) for the mask; fall back to the animal bounding box.
- Colours: k-means (k = 4…5) on the masked pixels in Lab space, ignore near-white/near-black highlights and
  tiny clusters; base = biggest cluster, belly = lightest sizeable cluster, secondary = most contrasting
  sizeable cluster.
- Pattern heuristics: tuxedo (big black + big white), calico (white + orange + black), tortoiseshell
  (mixed orange + black, little white), bicolor (two big clusters), tabby (stripe-like texture: high
  directional gradient energy in base-coloured areas), pointed (darker face/ears/paws vs light body),
  spotted, else solid.
- recolor: for each pixel of the sprite, find the nearest template colour (by role) and replace it with the
  matching PetLook colour, keeping each pixel's relative lightness so shading survives; keep alpha.
- Everything runs off the main thread; no UI code in this file.

Tests (XCTest, `swift test` must pass): cutout returns an image smaller than the photo with transparent
corners; analyze on an orange tabby fixture gives an orange-ish base and pattern tabby or bicolor;
recolor keeps alpha and changes a template "base" pixel to the look's base colour.

When done: run `swift build` and `swift test`, then make ONE git commit on branch `pet-photo` with a clear
message. Do not push. Do not merge. Reply with a short summary of the API and any limits you found.
```

---

## Handoff checklist (tell Claude when each is done)

- [ ] ChatGPT strips saved in `SnowDesk/Assets/Pets/ginger/` (idle.png, walk.png, …)
- [ ] Grok JSON saved as `SnowDesk/Assets/Pets/pets.json` and `SnowDesk/Assets/schedule-presets.json`
- [ ] Cursor committed on branch `pet-photo` (folder `SnowDesk-petphoto`)

Claude meanwhile builds the pet engine with a built-in vector cat, so pets work before any art arrives;
dropped-in sprites and JSON are picked up automatically.
