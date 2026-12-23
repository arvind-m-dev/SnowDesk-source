# SnowDesk 2.0 · Tabby Lab

Local M0 audit and early M1 prototype, 21 December 2026. These tools stay separate from the shipping app and existing pet engine. No shared-engine files changed. Checkout observed on desktop-pets at 2de7236. No renderer migration or live pet replacement.

## Try it

Open Playmates-Jump-Fixed.blend in Blender and press Space over the viewport. Both characters use the same scale and nearly identical standing heights. Frames 1–18 show idle, 19–30 ease into the walk, 31–120 are steady walking, 121–132 settle, 133–150 tap a paw and 151–180 crouch, jump and land. The animation uses one track with markers. Turn viewport overlays on and select a rig to inspect joints. Individual source files include packed coat images. The movie is a silent 30 fps SceneKit render from both exported USDZ files, with a tracking floor, simple shadows and an extra camera view rotating around the cats. It is not a screen recording.

From this directory run `bash build.sh` to regenerate the models, checks, preview and movie using the existing local Blender, Swift toolchain, Python with Pillow and NumPy, usdchecker and ffmpeg. This replaces generated files. `./Preview demo 18 --smooth --large` displays a nonactivating, click-through 18-second preview. `--reality` selects the RealityKit alternative. `python3 bench.py` runs two cats in each configuration, first normally, then with four CPU workers. Workers stop at the end of the test. The preview has no sound, persistent settings or network requests.

## M0 findings

- The Swift package targets macOS 14 and has no external package dependencies. The AppKit host uses transparent overlays with SpriteKit and SceneKit. AnimalStage, CatTraversal, FelineMotion, FelineModel and FelineMesh handle timing, movement, posing and procedural geometry. The existing cat already has a spine, tail and skinning. No editable Blender/GLB/FBX/USDZ cat was found under Assets. Local settings use UserDefaults. Optional window geometry and Accessibility features need separate permission-denied coverage. The city weather code contains a URLSession request, so a fully offline release still requires an audit of enabled modules.
- Seven existing cat tests passed from the prebuilt test bundle. The existing running SnowDesk process, with an uncontrolled mix of activity, averaged 10.04% CPU over 20 samples and 8.51% during four workers. WindowServer averaged 42.02% and 32.31% total. The variation is not a measured saving. No subtraction from a no-app baseline was performed.
- Saffron and Pip are original generated models with a continuous voxel-remeshed coat, custom baked stripes, separate face details and a 34-bone rig each. This is a stylized approximation with fuller shapes, not strand fur or production retopology. No third-party model, animation, texture or reference photo was imported. Each model has 34,128 triangles, above the proposed everyday 8k–15k range. The USDZ exports were played in both macOS renderers. GLB is an additional interchange export without equivalent playback certification.
- Stance tests sample evaluated sole vertices in Blender and compensate for 0.145 metres/second of travel. They cover the steady portion only. Joint continuity checks run on all 180 frames. The jump regression measures the central vertical extent across the same central coat vertices chosen at rest against standing depth. This does not measure volume or certify every deformation. The rig is baked from analytical leg poses. No real-time ledge or obstacle IK is included.

## Final checks and performance

The earlier solver measured the upper limb from a moving shoulder to a rest-pose joint. Fixing the lengths and limiting limb weights on the belly removed the jump distortion. During frames 151–180 the maximum deviation of central torso depth from rest was 0.53% for Saffron and 0.84% for Pip. The initial fixed-world slice caught Pip's tucked foreleg in frames 168–170. The test now follows the same central torso vertices to avoid measuring the elbow. Both animals passed 198 stance samples each with below 0.001% modeled slide and penetration relative to height. Shoulders, elbows, wrists, knees and hocks are checked for chain continuity at every sampled key. Adult and kitten heights in the bind preview are 36.07 cm and 36.01 cm, within one desktop pixel at this scale.

Apple M4, 16 GB, macOS 27.0.1. Two exported cats in a transparent 405 × 142 point panel. Each run lasted 10 seconds including two warmup seconds, once per condition. Loaded runs used four concurrent CPU workers. Normal SnowDesk and Blender stayed open. CPU uses process user and system time as a percentage of one core, footprint is end-of-run physical footprint. SceneKit counts render completions and RealityKit counts scene updates. Neither measures actual display presentation. Columns give ordinary / loaded results.

| Preview | Callbacks per second | p95 interval ms | CPU % | MiB |
|---|---:|---:|---:|---:|
| SceneKit requested 30 | 20 / 20 | 50.97 / 50.13 | 5.4 / 1.0 | 209 / 210 |
| SceneKit requested 60 | 60 / 60 | 17.11 / 16.84 | 16.0 / 2.9 | 211 / 212 |
| RealityKit | 60 / 60 | 17.71 / 18.18 | 31.7 / 9.6 | 230 / 229 |

The lower CPU times under load do not establish an efficiency gain. CPU scheduling and clock frequency were uncontrolled. The requested 30 mode missed the target, even without load. Keep SceneKit for the next prototype, investigate pacing in the app and avoid migration until equivalent presentation measurements exist.

Outstanding M0 gates include controlled hidden/one/two/effects baselines, WindowServer deltas, GPU and energy traces, multiple displays and scales, permission denial, focus and click-through testing, repeated ten-minute runs and the eight-hour soak. Remaining M1 work includes owner art review, deformation topology, blink and facial controls, separate clips, LODs, asset validation beyond the current checks and integration behind an opt-in switch. No full release qualification is implied.
