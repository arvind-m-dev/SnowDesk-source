set -eu
bash export.sh
VERSION=Classic-Contour /Applications/Blender.app/Contents/MacOS/Blender -b --offline-mode -noaudio -t 5 --python-exit-code 1 -P view.py -P clip.py >view.log 2>&1
python3 detail.py
ffmpeg -v error -y -framerate 30 -i frames/pose%04d.png -an -c:v libx264 -crf 15 -pix_fmt yuv420p -movflags +faststart Classic-Contour.mp4
