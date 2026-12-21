#!/bin/bash
# Genera los iconos de la app (claro y oscuro) a partir de perro.mvg. Necesita ImageMagick 7.
set -euo pipefail
cd "$(dirname "$0")"
DESTINO=../../PastillasRayco/Assets.xcassets/AppIcon.appiconset
magick -size 1024x1024 radial-gradient:'#FFD978'-'#E8692E' \
  \( -size 1024x1024 -background none mvg:perro.mvg \) -composite \
  -alpha off -depth 8 "$DESTINO/icono.png"
magick -size 1024x1024 radial-gradient:'#3B4A6B'-'#121826' \
  \( -size 1024x1024 -background none mvg:perro.mvg \) -composite \
  -alpha off -depth 8 "$DESTINO/icono-oscuro.png"
magick "$DESTINO/icono.png" -resize 360x360 ../../PastillasRayco/Assets.xcassets/Perro.imageset/perro.png
echo "Iconos generados en $DESTINO"
