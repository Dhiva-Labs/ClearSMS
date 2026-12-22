#!/usr/bin/env bash
# Draws the Google Play screenshots and feature graphic. Needs Python with Pillow.
set -euo pipefail
cd "$(dirname "$0")/.."
flutter test tool/store_graphics.dart
# Google Play wants these without transparency.
python3 - <<'PY'
from glob import glob
from PIL import Image
for path in sorted(glob('store/screenshots/*.png')) + ['store/feature-graphic.png']:
    Image.open(path).convert('RGB').save(path, optimize=True)
PY
