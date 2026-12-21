#!/bin/bash
# Hace capturas de cada pantalla en el simulador, en modo claro y oscuro.
# Uso: ci/capturas.sh <ruta .app> <carpeta destino> <prefijo>
# La app se lanza con datos de ejemplo (-demo YES), nunca con datos reales.
set -euo pipefail

APP="$1"
DESTINO="$2"
PREFIJO="$3"
BUNDLE="es.fjhr.rayco.pastillas"
mkdir -p "$DESTINO"

UDID="${SIMULADOR_UDID:-$(ci/simulador.sh)}"
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl status_bar "$UDID" override --time "9:41" --dataNetwork wifi --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 || true

for apariencia in light dark; do
  xcrun simctl ui "$UDID" appearance "$apariencia"
  for pantalla in bienvenida hoy calendario dia ajustes; do
    # Se reinstala cada vez para empezar siempre desde cero.
    xcrun simctl uninstall "$UDID" "$BUNDLE" 2>/dev/null || true
    xcrun simctl install "$UDID" "$APP"
    argumentos=(-capturas YES -pantalla "$pantalla" -AppleLanguages "(es)" -AppleLocale es_ES)
    if [ "$pantalla" != "bienvenida" ]; then
      argumentos+=(-demo YES -nombre Fernando)
    fi
    xcrun simctl launch "$UDID" "$BUNDLE" "${argumentos[@]}" >/dev/null
    sleep 6
    archivo="$DESTINO/${PREFIJO}_${pantalla}_$( [ "$apariencia" = light ] && echo claro || echo oscuro ).png"
    xcrun simctl io "$UDID" screenshot "$archivo" >/dev/null
    echo "Captura: $archivo"
    xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
  done
done
