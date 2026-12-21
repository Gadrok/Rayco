#!/bin/bash
# Imprime el UDID de un simulador de iPhone disponible con el iOS más reciente instalado.
set -euo pipefail
xcrun simctl list devices available -j | python3 -c '
import json, re, sys
datos = json.load(sys.stdin)["devices"]
candidatos = []
for runtime, equipos in datos.items():
    m = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if not m:
        continue
    version = (int(m.group(1)), int(m.group(2)))
    for e in equipos:
        nombre = e["name"]
        if not nombre.startswith("iPhone"):
            continue
        # Preferencia: modelo Pro normal (pantalla de tamaño habitual), luego cualquier iPhone.
        pref = 2 if re.fullmatch(r"iPhone \d+ Pro", nombre) else (1 if re.fullmatch(r"iPhone \d+", nombre) else 0)
        num = int((re.search(r"iPhone (\d+)", nombre) or [0, 0])[1] or 0)
        candidatos.append((version, pref, num, e["udid"], nombre))
if not candidatos:
    sys.exit("No hay simuladores de iPhone disponibles")
candidatos.sort()
mejor = candidatos[-1]
print(f"Simulador elegido: {mejor[4]} con iOS {mejor[0][0]}.{mejor[0][1]}", file=sys.stderr)
print(mejor[3])
'
