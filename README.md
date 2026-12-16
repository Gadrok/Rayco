# Rayco: pastillas compartidas entre dos iPhone

App para iPhone (iOS 17 o superior) que registra las tomas de Rayco y las comparte entre dos iPhone mediante Firebase Firestore (plan gratuito de Google, sin tarjeta). No necesita cuenta de desarrollador de Apple: se compila sin firmar y se firma con Signulous.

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

El plan gratuito (Spark) da decenas de miles de lecturas y escrituras al día; esta app usa unas pocas decenas.

## 2. Generar el .ipa sin firmar
Opción A, con Xcode (gratis, Mac App Store):
1. Instala Xcode, ábrelo una vez y acepta la licencia.
2. En Terminal, dentro de esta carpeta: `./generar_ipa.sh`
3. Sale `Rayco.ipa` en la misma carpeta.

Opción B, sin instalar Xcode: sube esta carpeta a un repositorio de GitHub, pestaña Actions > "Compilar IPA" > Run workflow, y descarga el artefacto `Rayco-ipa` cuando termine.

## 3. Firmar e instalar con Signulous
1. Sube `Rayco.ipa` a Signulous desde tu iPhone, firma e instala.
2. Pásale el mismo `Rayco.ipa` a Maite (AirDrop) y que haga lo mismo con su Signulous.

## 4. Puesta en marcha
1. En TU iPhone: tu nombre, "Empiezo yo", pega el ID del proyecto de Firebase y "Crear registro".
2. Pulsa "Enviar código" y mándaselo a Maite por WhatsApp o Mensajes.
3. En el iPhone de Maite: su nombre, "Me ha invitado mi pareja", pega el código (botón del portapapeles) y "Unirme".

## Funcionamiento
* Cada pastilla se marca individualmente o con "He dado todas". Se ve quién la dio y a qué hora; desmarcar pide confirmación.
* El otro iPhone se actualiza al abrir la app, al deslizar hacia abajo, cada 30 segundos con la app abierta y, de vez en cuando, en segundo plano (cuando iOS lo permite). Si al sincronizar detecta tomas nuevas de la otra persona, muestra un aviso.
* Recordatorios locales por turno (horas configurables en cada iPhone) con segundo aviso una hora después; si el turno ya consta como dado, se anulan.
* Calendario con los últimos 14 días; desde ahí se pueden corregir días anteriores.

## Seguridad
El código del registro incluye una clave aleatoria de 40 caracteres: sin ella no se pueden leer ni escribir las tomas. Compártelo solo con tu pareja.

## Limitación respecto a la versión con iCloud
Sin cuenta de desarrollador de Apple no hay notificaciones push, así que el aviso de "Maite ha dado las pastillas" llega cuando tu iPhone sincroniza (al abrir la app o en segundo plano cuando iOS lo decide), no al instante.
