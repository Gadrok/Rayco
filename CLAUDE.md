# Instrucciones para Claude Code

Responde siempre en español.

## Qué es
App SwiftUI para iOS 26 o superior ("Rayco") que registra las tomas de pastillas del perro Rayco y las sincroniza entre dos iPhone mediante la API REST de Firestore (sin SDK de Firebase). El propietario no tiene cuenta de Apple Developer: el .ipa se genera SIN FIRMAR y se firma con Signulous. Por eso la app no puede usar iCloud, CloudKit, push ni ninguna capacidad que requiera entitlements. Los dos iPhone que la usan tienen iOS 27.

## Estructura
* `PastillasRayco/Modelo.swift`: turnos, medicamentos (la pauta está en `Turno.medicamentos`), `Toma`, `EstadoTurno`, fechas (siempre con zona horaria actual y a prueba de cambio de hora), `Grupo` (código "proyecto:clave"), claves de UserDefaults.
* `PastillasRayco/Firestore.swift`: protocolo `ServicioTomas` y cliente REST (runQuery, commit). Ruta: `hogares/{clave}/tomas/{fecha_turno_medicamento}`. Crear usa la precondición `exists: false` (no pisa la toma de la otra persona) y borrar usa `updateTime`.
* `PastillasRayco/Registro.swift`: copia local de las tomas (lo último leído del servidor) más la cola de cambios pendientes de enviar. Se guarda en UserDefaults.
* `PastillasRayco/Store.swift`: estado, sincronización en serie (enviar pendientes y luego leer), sondeo, cambio de día y de red, marcar y desmarcar, aviso de tomas de la pareja (por huella clave+hora, no por nombre).
* `PastillasRayco/Avisos.swift`: cálculo de recordatorios (`PlanAvisos`, puro) y `ProgramadorAvisos`, que los aplica de uno en uno.
* `PastillasRayco/Demo.swift`: datos de ejemplo para las capturas (`-demo YES`). Nunca usa Firebase.
* Vistas: `Vistas.swift` (raíz, pestañas, Hoy, bienvenida, estado de sincronización), `TarjetaTurno.swift` (sección de cada turno), `HistorialView.swift` (Calendario y detalle del día), `AjustesView.swift`.
* `PastillasRaycoTests/`: pruebas con Swift Testing.
* `firestore.rules`: reglas de seguridad de Firestore (se publican a mano en la consola de Firebase).
* `generar_ipa.sh`: compila el .ipa sin firmar. `.github/workflows/compilar.yml` ejecuta las pruebas, hace capturas (antes y después) y compila el .ipa en GitHub Actions.
* `ci/`: scripts de Actions. `ci/icono/` contiene el dibujo del icono (`perro.mvg`) y `generar.sh` para regenerarlo con ImageMagick.

## Reglas
* Compilar con `./generar_ipa.sh` (o en GitHub Actions). Si falla, corregir los errores sin cambiar la funcionalidad.
* No añadir entitlements, capacidades de iCloud ni dependencias externas.
* Swift 5 (SWIFT_VERSION 5.0), iOS 26 mínimo, solo iPhone y vertical.
* No cambiar la ruta ni los campos de los documentos de Firestore (fecha, turno, medicamento, dadoPor, hora): la versión instalada en el otro iPhone tiene que seguir entendiéndolos.
* Interfaz con componentes del sistema (Liquid Glass): `.glassEffect` y estilos de cristal solo en controles flotantes o de navegación, nunca sobre el contenido.
* El proyecto usa carpetas sincronizadas: un archivo nuevo dentro de `PastillasRayco/` o `PastillasRaycoTests/` se incluye solo.
* Textos de la interfaz en español; sin rayas como signo de puntuación.
