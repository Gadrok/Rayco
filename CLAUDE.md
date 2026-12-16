# Instrucciones para Claude Code

Responde siempre en español.

## Qué es
App SwiftUI para iOS 17 ("Rayco") que registra las tomas de pastillas del perro Rayco y las sincroniza entre dos iPhone mediante la API REST de Firestore (sin SDK de Firebase). El propietario no tiene cuenta de Apple Developer: el .ipa se genera SIN FIRMAR y se firma con Signulous. Por eso la app no puede usar iCloud, CloudKit, push ni ninguna capacidad que requiera entitlements.

## Estructura
* `PastillasRayco/Modelo.swift`: turnos, medicamentos (la pauta está en `Turno.medicamentos`), fechas, `Grupo` (código "proyecto:clave").
* `PastillasRayco/Firestore.swift`: cliente REST (runQuery, commit). Ruta: `hogares/{clave}/tomas/{fecha_turno_medicamento}`.
* `PastillasRayco/Store.swift`: estado, sincronización, marcar y desmarcar.
* `PastillasRayco/Avisos.swift`: recordatorios locales y aviso de tomas de la pareja.
* Vistas: `Vistas.swift`, `TarjetaTurno.swift`, `HistorialView.swift`, `AjustesView.swift`.
* `firestore.rules`: reglas de seguridad de Firestore.
* `generar_ipa.sh`: compila el .ipa sin firmar. `.github/workflows/compilar.yml` hace lo mismo en GitHub Actions.

## Reglas
* Compilar con `./generar_ipa.sh`. Si falla, corregir los errores sin cambiar la funcionalidad.
* No añadir entitlements, capacidades de iCloud ni dependencias externas.
* Swift 5 (SWIFT_VERSION 5.0), iOS 17 mínimo, solo iPhone y vertical.
* Textos de la interfaz en español; sin rayas como signo de puntuación.
