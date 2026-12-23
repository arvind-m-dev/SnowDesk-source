set -eu
B=/Applications/Blender.app/Contents/MacOS/Blender
for n in Saffron Pip; do
 "$B" -b "$n.blend" --offline-mode -t 4 -noaudio --python-exit-code 1 -P validate.py >"$n-validation.log" 2>&1
 grep torso "$n-validation.log"
 "$B" -b "$n.blend" --offline-mode -t 4 -noaudio --python-exit-code 1 -P gait.py >"$n-gait.log"
 usdchecker "$n.usdz"
done
python3 diagnostics.py
