#!/bin/sh
set -euo pipefail
cd "$(dirname "$0")"
BLENDER="${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}"
"$BLENDER" -b --offline-mode -noaudio --python-exit-code 1 --python build_pets.py