# Rayco: pastillas compartidas entre dos iPhone

App para iPhone (iOS 26 o superior) que registra las tomas de Rayco y las comparte entre dos iPhone mediante Firebase Firestore (plan gratuito de Google, sin tarjeta). No necesita cuenta de desarrollador de Apple: se compila sin firmar y se firma con Signulous.

## Pauta configurada
* Mañana: Vetmedin, Terbasmin, Cardalis, Libeo
* Mediodía: Vetmedin, Terbasmin
* Noche: Vetmedin, Terbasmin, Libeo

(Para cambiarla: `PastillasRayco/Modelo.swift`, propiedad `medicamentos` de `Turno`.)

## 1. Crear la base de datos en Firebase (10 minutos, una sola vez)
1. Entra en https://console.firebase.google.com con tu cuenta de Google y pulsa "Crear un proyecto". Nombre: por ejemplo `rayco-pastillas`. Puedes desactivar Google Analytics.
2. En el menú lateral: Compilación (Build) > Firestore Database > Crear base de datos. Edición Standard, ubicación `eur3 (Europe)`, "Iniciar en modo de producción".
3. Pestaña "Reglas": borra lo que hay, pega el contenido del archivo `firestore.rules` y pulsa "Publicar".
4. Rueda dentada > Configuración del proyecto > General: copia el "ID del proyecto" (algo como `rayco-pastillas-1a2b3`).

El plan gratuito (Spark) da decenas de miles de lecturas y escrituras al día; esta app usa unos pocos cientos.

## 2. Conseguir el .ipa sin firmar
Opción A, la más sencilla: descarga `Rayco.ipa` de la última versión publicada en la sección Releases del repositorio.

Opción B, con GitHub Actions: pestaña Actions > "Compilar IPA" > Run workflow, y descarga el artefacto `Rayco-ipa` cuando termine. Cada vez que se sube un cambio, Actions también ejecuta las pruebas y genera capturas de todas las pantallas (artefactos `Capturas-despues` y `Capturas-antes`).

Opción C, con Xcode 26 o posterior en un Mac:
1. Instala Xcode, ábrelo una vez y acepta la licencia.
2. En Terminal, dentro de esta carpeta: `./generar_ipa.sh`
3. Sale `Rayco.ipa` en la misma carpeta.

## 3. Firmar e instalar con Signulous
1. Sube `Rayco.ipa` a Signulous desde tu iPhone, firma e instala.
2. Pásale el mismo `Rayco.ipa` a Maite (AirDrop) y que haga lo mismo con su Signulous.

Al actualizar desde la versión 1 no hace falta volver a unirse: se conservan el registro, el nombre y las horas de los avisos.

## 4. Puesta en marcha
1. En TU iPhone: tu nombre, "Empiezo yo", pega el ID del proyecto de Firebase y "Crear registro".
2. En la pestaña Hoy, pulsa "Enviar código" y mándaselo a Maite por WhatsApp o Mensajes.
3. En el iPhone de Maite: su nombre, "Me ha invitado mi pareja", pega el código (botón Pegar) y "Unirme".

## Funcionamiento
* Tres pestañas: Hoy, Calendario y Ajustes.
* Cada pastilla se marca con un toque o todas a la vez con "He dado todas". Se ve quién la dio y a qué hora; desmarcar pide confirmación.
* Sin conexión también se puede marcar: el cambio se guarda en el iPhone (con el icono de la nube con flecha) y se envía solo al recuperar la conexión. La app recuerda el último estado conocido, así que al abrirla sin red no aparece todo como pendiente.
* Si los dos marcáis la misma pastilla a la vez, se respeta la primera: no se pisa el nombre ni la hora de la otra persona.
* El otro iPhone se actualiza al abrir la app, al deslizar hacia abajo, al recuperar la conexión, cada 30 segundos con la app abierta (cada 5 minutos repasa también los días anteriores) y, de vez en cuando, en segundo plano (cuando iOS lo permite). Si detecta tomas nuevas de la otra persona, muestra un aviso.
* Recordatorios locales por turno (horas configurables en cada iPhone) con segundo aviso una hora después, programados para los próximos 10 días. Si el turno ya consta como dado, se anulan y se retiran los que ya se habían mostrado.
* Calendario con los últimos 14 días; desde ahí se pueden corregir días anteriores (se guarda la hora prevista del turno).
* El cambio de día, de hora (horario de verano) y de zona horaria se aplica al momento.

## Pruebas
`PastillasRaycoTests` contiene pruebas automáticas (Swift Testing) de fechas y turnos, de la fusión de tomas, de la sincronización (conflictos, modo sin conexión, reintentos, avisos de la pareja), del cliente de Firestore y de los recordatorios. Se ejecutan en el simulador en GitHub Actions con cada cambio.

## Seguridad
El código del registro incluye una clave aleatoria de 40 caracteres: sin ella no se pueden leer ni escribir las tomas. En Ajustes está oculto hasta que se toca. Compártelo solo con tu pareja.

## Limitación respecto a la versión con iCloud
Sin cuenta de desarrollador de Apple no hay notificaciones push, así que el aviso de "Maite ha dado las pastillas" llega cuando tu iPhone sincroniza (al abrir la app o en segundo plano cuando iOS lo decide), no al instante. Si cierras la app deslizándola hacia arriba en el selector de apps, iOS deja de despertarla en segundo plano hasta que la vuelvas a abrir.
