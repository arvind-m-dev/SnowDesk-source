# Original SnowDesk cats in Blender

Classic.blend contains the original movement. Classic-Stride.blend contains the small hind-leg and posture revision. Both capture Midnight and kitten Pip at model scale. Space plays the 96-frame sample at 30 fps. Frame 31 starts acceleration and frame 45 is steady running. The loop goes directly back to the walking sample.

These are baked mesh shape keys for visual review. Poses come from the local FelineModel and FelineMotion sources. The application keeps its live procedural animation. SceneKit spheres are tessellated for export, and Blender viewport shading approximates the app materials. The live desktop size and any random interactions are excluded. No replacement cats are imported into SnowDesk.

To regenerate the revised preview with the current two cats enabled, run from this directory using the local tools. The exporter reads enabled cat and outfit preferences. The Blender script expects the Midnight and kitten-pip files.

```sh
bash export.sh
mkdir -p frames
VERSION=Classic-Stride /Applications/Blender.app/Contents/MacOS/Blender -b --offline-mode -noaudio --python-exit-code 1 -P view.py -P clip.py
ffmpeg -v error -y -framerate 30 -i frames/pose%04d.png -an -c:v libx264 -crf 15 -pix_fmt yuv420p -movflags +faststart Classic-Stride.mp4
```

Classic-Contour.blend and Classic-Contour.mp4 are the latest original-cat previews. Run bash check.sh to refresh them for Midnight and Pip. The new export also applies the app's runtime coat colors. The earlier Classic and Classic-Stride previews show the model defaults. The previous hip was a separate sphere. Its replacement uses the torso rings and upper leg shape, with mild side-to-side loading during walking. The amplitude and timing are artistic settings informed by the walking study at https://pubmed.ncbi.nlm.nih.gov/16823027/ .

Classic-Haunch.blend and Classic-Haunch.mp4 show the Saffron-inspired hindquarters. The side sections are adapted from profile.py measurements of the local Saffron.blend, scaled for the shorter original body. The classic rig now has an extra hock on each rear leg. Run bash haunch.sh for the current view. The contact/main.swift check samples 240 phases at the app's normal 2.12 walk pace and a 10.4 run pace with the pose solver unsmoothed. At 24 points per unit, maximum target error was 0.0035 points at standard speed. The preview uses 2.05 for its slower walk, where the existing pace-dependent step reduction gives up to 0.247 points of horizontal deviation against full-stride travel.

Classic-Bound.mp4 uses the updated rear-leg swing. The permanent changes are in FelineMotion.swift. The trunks belong to a temporary, silent desktop preview in parade/main.swift. Run bash trees.sh to compile and check it, then parade/show to play the two original cats in a transparent overlay. It does not manage other SnowDesk processes. Both cats run, climb, walk, climb and run again, with recorded activity transitions. Sizing and speed follow default profiles. Climbing uses the regular 1.32-unit stride and 4.4 units/second average ascent, without behavior randomization.

Play-Fight.mp4 is a 30 fps render of a Midnight and Pip visit from PlaySessionTests.testPlayFightSpacing. They take turns swatting and lean away during the other cat's reach. Their spacing is based on model scale rather than mesh collision detection. Mirroring is now outside the animated body so starting a left-facing chase no longer rotates the face away.

Automatic toy play uses active scene time. Each completed session schedules a fresh wait. 15% are 5–10 minutes, 15% are 10–20 minutes and 70% are 28–47 minutes, averaging 29.625 minutes of wait. A session runs for 2–5 minutes including brief breathers, then the toy falls through the floor and fades. Popping a balloon allows a replacement toy after a few seconds during that session. Hiding, pausing, visitors and lack of available cats can delay the next event. Dragging a cat, interrupting a chase or disabling toys can end a session early. Normal independent social play, grooming and wildlife run on their own timers.

The small braided support follows an exposed tab, toolbar or high ledge. It is removed when that support disappears or the cat leaves it. Toolbar geometry can be estimated when precise accessibility data is unavailable. VS Code windows are treated as surfaces only. No tree overlay is installed by the climbing demo.
