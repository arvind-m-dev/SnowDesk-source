set -eu
mkdir -p replay
swiftc -suppress-warnings ../../Sources/SnowDesk/Feline{Mesh,Model,Motion}.swift parade/main.swift -o parade/render
parade/render --check --replay >replay.log
ffmpeg -v error -y -framerate 30 -i replay/%04d.png -filter_complex '[0:v]split[a][b];[a]crop=220:ih:0:0[left];[b]crop=220:ih:iw-220:0[right];[left][right]hstack,scale=880:980:flags=lanczos' -an -c:v libx264 -pix_fmt yuv420p -crf 15 -movflags +faststart Tree-Climb.mp4
