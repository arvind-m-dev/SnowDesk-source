# DeskPets — Blender originals for SnowDesk

Original side-view pets for SnowDesk **model** folders. These are **not** cats and do not replace Midnight, Ginger, Mochi, Biscuit, or the kittens. Nothing here imports TabbyLab, ClassicCats, or Saffron meshes.

## Pets

| ID | Name | Species vibe | Clips |
|---|---|---|---|
| `copper` | Copper | Short-legged golden dog | idle, walk, sit, sleep, jump |
| `ember` | Ember | Russet fox with white chest | idle, walk, sit, sleep, jump |

## Build

```sh
bash build.sh
```

Outputs:

- `copper/Copper.blend`, `ember/Ember.blend`
- `previews/copper-*.png`, `previews/ember-*.png`
- `packs/copper/model.usdz` + `pet.json`
- `packs/ember/model.usdz` + `pet.json`

## Install on your Mac (no Swift changes)

Copy a pack into Application Support:

```sh
mkdir -p "$HOME/Library/Application Support/SnowDesk/Pets/copper"
cp packs/copper/model.usdz packs/copper/pet.json "$HOME/Library/Application Support/SnowDesk/Pets/copper/"
```

Repeat for `ember`. Restart SnowDesk, then turn the new pet on in **Control Panel → Pets**. They use the existing `model` species loader in `Pets3D.swift` (no repo edit required).

Feet sit near `z = 0`, facing `+x`, height `1.0` in `pet.json`.

## Live behavior note

Imported models get walk, hop, sit, sleep, and idle from their clips. Fur is baked mesh tufts on the back and tail (exports in USDZ; not SceneKit strand fur). They do **not** yet get cat-level climbing, toys, or social play until a future species hook wires them into `CatTraversal`-class life. The live cats keep their fur, climbing, and social play.