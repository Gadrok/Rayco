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
DIAGNOSTICO="$DESTINO/diagnostico"
mkdir -p "$DIAGNOSTICO"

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
    sleep 8
    nombre="${PREFIJO}_${pantalla}_$( [ "$apariencia" = light ] && echo claro || echo oscuro )"
    archivo="$DESTINO/$nombre.png"
    xcrun simctl io "$UDID" screenshot "$archivo" >/dev/null
    echo "Captura: $archivo"
    # Diagnóstico: estado del proceso y pila del hilo principal (por si la app se queda bloqueada).
    pid=$(pgrep -f "PastillasRayco.app/PastillasRayco" | head -1 || true)
    if [ -n "$pid" ]; then
      echo "  proceso $pid en marcha"
      sample "$pid" 2 -file "$DIAGNOSTICO/$nombre.sample.txt" >/dev/null 2>&1 || true
    else
      echo "  la app NO está en marcha"
    fi
    sleep 6
    xcrun simctl io "$UDID" screenshot "$DIAGNOSTICO/$nombre.tarde.png" >/dev/null
    xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
  done
done

cp ~/Library/Logs/DiagnosticReports/PastillasRayco* "$DIAGNOSTICO/" 2>/dev/null || true
ls "$DIAGNOSTICO"
