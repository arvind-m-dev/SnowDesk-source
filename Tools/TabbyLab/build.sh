#!/bin/bash
# Run from this folder. All inputs are local. Regeneration overwrites generated art.
set -eu
B=/Applications/Blender.app/Contents/MacOS/Blender
bash pair.sh
python3 sheet.py
"$B" -b Saffron.blend --offline-mode -noaudio --python-exit-code 1 -P together.py
mkdir -p native
swiftc -suppress-warnings Movie.swift -o Movie
./Movie
ffmpeg -v error -y -framerate 30 -i native/%03d.png -an -c:v libx264 -crf 15 -pix_fmt yuv420p -movflags +faststart Playmates.mp4
bash verify.sh
swiftc -suppress-warnings Preview.swift -o Preview
