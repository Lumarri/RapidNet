# RapidNet

**Versión 0.4.0:** [Descargar APK](https://github.com/Lumarri/RapidNet/releases/download/v0.4.0/RapidNet-0.4.0-Control-TV.apk)
· [Código fuente ZIP](https://github.com/Lumarri/RapidNet/releases/download/v0.4.0/RapidNet-0.4.0-source.zip)
· [Notas de la versión](https://github.com/Lumarri/RapidNet/releases/tag/v0.4.0)

App Flutter para duplicar la pantalla de un celular Android en el navegador de
una **PC o un televisor compatible** conectado al **hotspot del mismo celular**.
No hace falta un router ni un tercer Wi-Fi. En PC también admite la red local del
anclaje USB, si el teléfono permite el acceso entre la PC y el host.

## Usar la app

Si actualizas desde 0.1, instala el nuevo APK encima y **recarga la página de la
PC** para cargar el receptor con audio y el protocolo nuevo.

1. Instala el APK en un celular Android 7 o posterior.
2. Activa tus datos móviles y el **punto de acceso Wi-Fi** del celular.
3. Conecta la PC a esa red, como haces para usar su internet.
4. Abre RapidNet y pulsa **Iniciar transmisión**. Autoriza la captura en Android.
   En Android 14 o posterior puedes elegir una app o toda la pantalla.
   Para sonido, activa **Compartir audio interno** y concede el permiso de audio.
5. Escribe en el navegador de la PC la dirección que muestra RapidNet, por
   ejemplo `http://192.168.43.1:8787`. **La IP del ejemplo no es fija**: usa la de
   tu celular.
6. Introduce en la PC el código de ocho dígitos que muestra la app.
7. Abre lo que quieras compartir en el celular. Puedes ampliar el receptor a
   pantalla completa. Detén la sesión en la app o en la notificación de Android.
   Gira el celular con autorrotación activa para emitir horizontal. El receptor
   también permite **Girar 90°**, silenciar y reactivar el sonido. El menú de
   orientación de RapidNet cambia la vista de la propia app.

La PC solo necesita un navegador moderno (Edge, Chrome o Firefox). El celular
continúa compartiendo su internet y las imágenes viajan por la red local; la app
no sube la pantalla a un servidor ni incluye servicios de terceros. El uso de
internet que hagan otras apps sigue utilizando los datos del celular.

## Ver la pantalla del celular en el televisor

1. Conecta la TV al **Wi-Fi que comparte el celular**.
2. Inicia la transmisión en RapidNet y concede los permisos de captura.
3. Pulsa **Conectar un televisor** en la app para ver la dirección para TV.
   En el navegador de la TV abre esa dirección, por ejemplo
   `http://192.168.43.1:8787/tv`. Usa la IP que muestra tu celular.
   También puedes abrir la dirección habitual y seleccionar **Modo TV**.
4. Escribe los ocho dígitos con el teclado de la página, usando **flechas y OK**
   del control remoto, o con las teclas numéricas del control si el navegador
   las entrega a la página. Selecciona **Conectar pantalla**.
5. La imagen ocupa la vista de la TV conservando su proporción. **OK** muestra
   los controles: audio, giro, pantalla completa y desconexión. **Atrás** muestra
   u oculta los controles sin cortar la transmisión. Si el navegador no admite
   pantalla completa, el modo TV sigue llenando el área de la página.

Puedes conectar **PC y TV a la misma sesión**, con el mismo código. Una TV lenta
no bloquea a la PC. Se mantienen 720p por defecto, sonido interno y el objetivo
de 30 fps; la fluidez efectiva depende del celular, la TV y la red.

Esta versión utiliza el **navegador de la TV**, no descubrimiento automático de
Chromecast, Miracast ni un APK instalado en el televisor. Necesita JavaScript con
async/await, Canvas 2D, WebSocket binario y, para sonido, Web Audio. El receptor
evita optional chaining y BigInt, y utiliza Image si no existe createImageBitmap
para reducir requisitos de motores de TV antiguos. La compatibilidad cambia
según el modelo, año y navegador; no está garantizada en todos los Smart TV ni
validada todavía en un televisor físico. Si no hay navegador compatible, se
puede abrir el receptor en una PC conectada por HDMI a la TV.

Los fabricantes documentan las versiones y diferencias de sus motores:
[Samsung](https://developer.samsung.com/smarttv/develop/specifications/web-engine-specifications.html)
y [LG webOS](https://webostv.developer.lge.com/develop/specifications/web-api-and-web-engine).
Estas tablas orientan la compatibilidad, pero no sustituyen una prueba del
navegador del modelo concreto.

## Usar el celular como control de RapidNet en la TV

1. Actualiza el APK del **celular** e inicia una transmisión.
2. Recarga la página de la TV en el modo `/tv` e introduce el código de ocho dígitos.
3. En la app del celular pulsa **Usar celular como control**.
4. Si hay varias TVs, selecciona la que quieras manejar. Cada receptor muestra
   su nombre (TV 1, TV 2, etc.) junto al estado de la transmisión.

El control permite flechas, **OK**, **Atrás**, mostrar u ocultar botones, ajustar
el volumen del audio de RapidNet, silenciar, girar 90°, ajustar la imagen o llenar
la pantalla y desconectar solo esa TV. **Llenar** conserva la proporción y recorta
los bordes visibles; **Ajustar** muestra la imagen entera. La PC continúa recibiendo
la transmisión. El estado se actualiza también al manejar los botones del receptor
con el control físico de la TV.

La pantalla completa del navegador se activa con el control físico de la TV,
porque requiere una [interacción local](https://developer.mozilla.org/en-US/docs/Web/Security/Defenses/User_activation). Desde el celular se pueden ocultar los
botones y ajustar la imagen en toda el área de la página. Si el sonido quedó
bloqueado por el navegador, actívalo una vez en la TV.

Cada orden espera confirmación del receptor, con hasta tres segundos de espera.
Si no llega, se avisa sin repetirla automáticamente. Si la TV seleccionada se
desconecta, el control no pasa a otra TV. Vuelve a seleccionarla después de
conectarla. Los receptores anteriores siguen recibiendo imagen, pero hay que
recargar el modo TV para habilitar este control.

## Versión 0.4.0: control desde el celular, modo TV, 720p y audio

- Pantalla en directo, con ajustes **480p**, **720p HD** (predeterminado) y **Nativa**.
- Receptor **Modo TV** en `/tv`: diseño para pantalla grande, teclado numérico,
  navegación con control remoto y controles que se ocultan durante la reproducción.
- Opción **Usar celular como control**, con selección de TV y confirmación de
  órdenes. Maneja la transmisión de RapidNet en el receptor conectado.
- Transporte JPEG por WebSocket; **30 fps por defecto** y opción de 15 fps.
  720p limita el **lado corto a 720 píxeles**, conservando la proporción de la
  pantalla o ventana seleccionada. En una pantalla 16:9 son 1280 × 720 horizontal
  o 720 × 1280 vertical; el Moto conectado reporta 720 × 1612 píxeles, por lo que
  en pantalla completa serán 1612 × 720 en horizontal o 720 × 1612 en vertical.
  La captura no recorta, deforma ni amplía artificialmente una fuente más pequeña. Nativa
  conserva la resolución de la fuente; el perfil HD utiliza mayor calidad JPEG.
  Los valores reales dependen del dispositivo, los cambios en pantalla y la red.
- Rotación y redimensionado de la captura, incluida la captura de una app en
  Android 14 o posterior.
- Código nuevo por sesión, máximo cinco intentos fallidos por minuto y dirección
  IP, y un máximo de ocho conexiones simultáneas entre pendientes y receptores.
- Confirmación individual de cada imagen: una PC lenta no acumula video atrasado
  ni bloquea a los demás receptores. Reconexión del navegador con intentos limitados.
- Audio interno estéreo, 48 kHz, desde **Android 10**. Se utiliza la captura de
  reproducción de Android, no el micrófono. El permiso que solicita Android se
  llama RECORD_AUDIO. Si se deniega o el dispositivo no lo admite, continúa el video.
- Algunas apps bloquean la captura de su audio; llamadas y contenido protegido
  no se capturan. Si el navegador bloquea el sonido, pulsa **Activar audio**.
- Sin grabación ni envío de archivos.

El transporte utiliza **HTTP/WS local, sin cifrado**. El código limita quién puede
ver la pantalla, pero no cifra el tráfico: utiliza tu hotspot protegido con
contraseña y dispositivos de confianza. No expongas el puerto 8787 a internet.
Las apps con protección de captura o DRM pueden verse en negro. Android puede
detener la captura al bloquear la pantalla. Salir a otra app permite seguir
transmitiendo; cerrar RapidNet desde aplicaciones recientes detiene la sesión.

## Si no conecta

- Comprueba que la PC esté conectada al hotspot correcto y que la app esté
  transmitiendo. Usa la dirección completa, con `http://` y `:8787`.
- Pulsa actualizar red después de activar el hotspot. Si aparecen varias
  direcciones, prueba otra. La app prioriza interfaces de hotspot y USB y descarta
  interfaces de datos móviles y VPN conocidas.
- En Windows ejecuta `ipconfig`. La **Puerta de enlace predeterminada** de la
  conexión compartida suele ser el celular. Prueba
  `http://PUERTA_DE_ENLACE:8787`.
  Si Android no muestra esa interfaz, pulsa **Ingresar IP manualmente** en la app
  y escribe la puerta de enlace del celular para poder iniciar.
- Si cambias de red o la IP del celular cambia, actualiza la dirección y abre la
  nueva en el navegador. El código se conserva hasta detener la sesión.
- Una VPN, un proxy o el aislamiento del fabricante pueden bloquear el acceso
  local. Prueba sin VPN o usa **anclaje USB** y la dirección de esa interfaz.
- Si Android detiene la captura, inicia una sesión nueva y vuelve a autorizar.

La presencia de una dirección privada no garantiza que la PC pueda alcanzarla:
la conectividad efectiva debe comprobarse en el teléfono y hotspot reales.

## Desarrollo

Preparado con Flutter 3.47.7 / Dart 3.13.5, JDK 21 y Android SDK 36. El mínimo de
Android es API 24 y el target es API 36. No requiere plugins de captura ni
dependencias de producción adicionales a Flutter.

```powershell
flutter pub get
flutter analyze
flutter test
flutter run
flutter build apk --release
```

APK de distribución local: `build/app/outputs/flutter-apk/app-release.apk`.
La configuración usa la firma de desarrollo; configura un keystore propio antes
de distribuir actualizaciones estables o publicar en una tienda.

Para probar solo el receptor desde esta PC:

```powershell
dart run tool/receiver_preview.dart
# Opcional: transmite una imagen JPEG de prueba, no la pantalla del celular.
dart run tool/receiver_preview.dart ruta/a/imagen.jpg
```

El comando imprime la URL y el código. No representa una prueba de captura Android.

Prueba adicional en un navegador Chromium real, sin dependencias npm:

```powershell
node tool/browser_smoke.mjs
```

En Windows utiliza Edge por defecto. Puedes especificar `BROWSER_EXECUTABLE` y
`DART_EXECUTABLE` si están instalados en otras rutas. Verifica emparejamiento,
código incorrecto, decodificación JPEG, sonido PCM, desconexión, reconexión,
parada desde el emisor y diseño en escritorio, móvil y TV. En modo TV verifica
las flechas, OK, Atrás, ingreso del código, giro, silencio y reproducción sin
createImageBitmap, BigInt ni Fullscreen API. Deja las capturas en
`build/verification/`. Es una prueba en Chromium de escritorio, no en una TV física.
También envía órdenes desde el servidor real a la TV para comprobar volumen
mediante GainNode, silencio, giro, encuadre, navegación y desconexión confirmada.

## Arquitectura

`ScreenCaptureService` (Kotlin) mantiene la captura con `MediaProjection`, servicio
en primer plano y notificación para detenerla. `ImageReader` entrega imágenes
RGBA, que se ajustan y comprimen a JPEG fuera del hilo principal. Un `EventChannel`
lleva los JPEG a Flutter y un `MethodChannel` coordina permisos y confirmaciones.
Sin receptores se reduce la frecuencia de codificación y se conserva una última
imagen para las conexiones que llegan cuando la pantalla está estática.

`InternalAudioCapture` utiliza `AudioPlaybackCaptureConfiguration` y `AudioRecord`
en un hilo de audio. Entrega PCM16 estéreo en bloques de 20 ms. Las imágenes y el
audio incluyen timestamps del mismo reloj monotónico; el receptor usa Web Audio
y una cola acotada de imágenes para coordinar la reproducción con unos 100 ms
de margen, reajustándolo si se pierde la conexión. Los bitmaps y el búfer JPEG se
reutilizan para reducir las asignaciones al capturar a 30 fps.

`CastServer` (Dart) escucha IPv4 en el puerto 8787, sirve los cinco recursos del
receptor desde assets y autentica cada WebSocket. El código se envía dentro del
socket, fuera de la URL. El protocolo v2 tiene una cabecera de 24 bytes con tipo,
versión, canales, ID, timestamp en microsegundos y frecuencia de muestreo, seguida
del JPEG o PCM16 little-endian. Solo se envía otra imagen a un receptor cuando
confirma ese ID. El audio tiene confirmaciones independientes y admite hasta
seis bloques en tránsito por receptor, evitando acumular sonido atrasado.
El receptor no descarga bibliotecas, fuentes ni recursos externos.

El receptor informa su tipo y la capacidad de control al emparejarse. El servidor
mantiene un ID diferente por conexión y el último estado validado de cada TV.
Las órdenes del celular usan el mismo WebSocket autenticado, con ID y confirmación
independientes del audio y video. Se admiten como máximo cuatro órdenes pendientes
por receptor y se cancelan al desconectar o detener. Los receptores no pueden
ordenar cambios en otros receptores; no existe un endpoint HTTP de control.

Las pruebas cubren servidor HTTP y WebSocket reales sobre loopback, autenticación,
control de flujo, receptores lentos, origen, límites de intentos, parada de sesión,
denegación de permisos y recuperación del controlador. Los permisos y la captura
de Android requieren una prueba adicional en un dispositivo físico; la batería de
pruebas de escritorio no los valida.

Referencias de implementación: [MediaProjection de Android](https://developer.android.com/media/grow/media-projection),
[captura de audio interno](https://developer.android.com/media/platform/av-capture),
[permisos de red local](https://developer.android.com/privacy-and-security/local-network-permission)
y [EventChannel de Flutter](https://api.flutter.dev/flutter/services/EventChannel-class.html).
Antes de aumentar el target a API 37, incorpora el permiso de red local indicado
en la documentación de Android.
