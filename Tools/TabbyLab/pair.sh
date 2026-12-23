set -eu
B=/Applications/Blender.app/Contents/MacOS/Blender
for pet in Saffron Pip; do
 export KITTEN=0
 if [ "$pet" = Pip ];then export KITTEN=1; fi
 "$B" -b --offline-mode -t 7 -noaudio --python-exit-code 1 -P tabby.py >"$pet.log" 2>&1
 LABEL="$pet" "$B" -b "$pet.blend" --offline-mode -t 7 -noaudio --python-exit-code 1 -P angles.py >angles.log 2>&1
 usdchecker "$pet.usdz"
 cat "$pet-metrics.json"
done
