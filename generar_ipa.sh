#!/bin/bash
# Genera Rayco.ipa SIN FIRMAR, listo para firmarlo con Signulous.
# No necesita cuenta de desarrollador: solo Xcode instalado.
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v xcodebuild >/dev/null 2>&1 || xcode-select -p | grep -q CommandLineTools; then
  echo "Necesitas Xcode (Mac App Store). Después ejecuta:"
  echo "  sudo xcode-select -s /Applications/Xcode.app"
  exit 1
fi

xcodebuild -runFirstLaunch >/dev/null 2>&1 || true
if ! xcodebuild -showsdks 2>/dev/null | grep -q iphoneos; then
  echo "Descargando la plataforma iOS para Xcode (solo la primera vez)..."
  xcodebuild -downloadPlatform iOS
fi

rm -rf build Payload Rayco.ipa
echo "Compilando..."
xcodebuild \
  -project PastillasRayco.xcodeproj \
  -scheme PastillasRayco \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  -quiet build

mkdir -p Payload
cp -R build/Build/Products/Release-iphoneos/PastillasRayco.app Payload/
zip -qry Rayco.ipa Payload
rm -rf Payload

echo ""
echo "Listo: $(pwd)/Rayco.ipa (sin firmar). Súbelo a Signulous para firmarlo en cada iPhone."
