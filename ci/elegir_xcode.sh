#!/bin/bash
# Selecciona el Xcode estable más reciente instalado en el ejecutor de GitHub Actions.
set -euo pipefail
ls -d /Applications/Xcode*.app 2>/dev/null || true
elegido=$(ls -d /Applications/Xcode_*.app 2>/dev/null \
  | grep -viE 'beta|release_candidate|_rc' \
  | sed -E 's#^/Applications/Xcode_([0-9.]+)\.app$#\1 &#' \
  | sort -t. -k1,1n -k2,2n -k3,3n \
  | tail -1 | cut -d' ' -f2)
if [ -n "${elegido:-}" ]; then
  sudo xcode-select -s "$elegido"
fi
xcodebuild -version
xcodebuild -showsdks | grep -i ios || true
xcrun simctl list runtimes | grep -i ios || true
