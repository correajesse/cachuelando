# Cachuelando

> Tu oficio, tu cachuelo: servicios a domicilio con pago seguro en Ecuador.
> PROJECT-IIS2026 · Advanced Programming · Yachay Tech

MVP de la app descrita en el Canvas: el cliente encuentra un maestro verificado cerca, ve el precio fijo,
chatea dentro de la app, paga y la plata queda **retenida** hasta que dice **"¡Ya quedó!"**.

## Entregables (PROJECT-IIS2026)

- Presentación: [`Cachuelando-PROJECT-IIS2026.pptx`](Cachuelando-PROJECT-IIS2026.pptx) (plantilla del curso; se arma con `presentacion/llenar_plantilla.py`)
- Video demo (2 min 15 s): [`Cachuelando-demo.mp4`](Cachuelando-demo.mp4) (se arma con `demo/armar_video.py`)
- App publicada: https://cachuelando.onrender.com · Descarga del APK: https://cachuelando.onrender.com/descargar

## Qué hay en el repo

```
backend/            API REST  — Node.js + Express + PostgreSQL + JWT
  src/domain.js       Reglas de negocio: comisión 10%/5%, flujo del pedido, filtro anti-evasión, sanciones,
                      cédula, dirección, código de llegada, distancia
  src/schema.sql      Tablas: users, trades, services, orders, payments, payment_intents (DeUna), payouts (transferencias a maestros),
                      messages, sanctions, ratings, disputes, incidents (seguridad), notifications (avisos), events
  src/routes/         auth · catalog (búsqueda y servicios) · orders (pedido y pago retenido) · chat (moderación)
                      · me (dirección, disponibilidad, antecedentes, avisos) · share (visita compartida) · admin (KPIs)
  src/jobs.js         Tareas cada minuto: vencer solicitudes sin respuesta y liberar pagos a las 48 h
  src/notify.js       Avisos a los usuarios (push simulado)
  src/payments.js     Pasarela SIMULADA (Payphone / Kushki / DeUna)
  public/admin/       Panel Admin web: incidentes, KPIs, disputas, pagos a maestros, sanciones, verificación
  test/               Pruebas unitarias (node --test)
demo/               Guion, grabaciones y script del video demo (voz con Piper, montaje con ffmpeg)
presentacion/       Plantilla del curso y script que la llena con capturas reales
app/                App móvil Flutter (Android + web) con perfil de cliente y de trabajador
  lib/api.dart        Cliente HTTP de la API
  lib/models.dart     Modelos
  lib/screens/        Login/registro, buscar, perfil del maestro, chat, pedido/pago, mis servicios…
```

## Cómo correrlo

Requisitos: Node 20+, Flutter 3.x, y PostgreSQL (aquí con Podman/Docker).

En esta PC Node y Flutter quedaron instalados en `~/.local/opt`. Para usarlos en una terminal:

```bash
export PATH=~/.local/opt/node/bin:~/.local/opt/flutter/bin:$PATH
```

Si reinicias la PC, vuelve a encender la base con `podman start cachuelando-db`.

```bash
# 1. Base de datos
podman run -d --name cachuelando-db -e POSTGRES_USER=cachuelo -e POSTGRES_PASSWORD=cachuelo_dev \
  -e POSTGRES_DB=cachuelando -p 5432:5432 docker.io/library/postgres:17-alpine

# 2. Backend
cd backend
cp .env.example .env
npm install
npm run db:init      # crea tablas + datos de prueba del piloto (Ibarra)
npm test             # pruebas de comisión, filtro del chat y sanciones
npm start            # http://localhost:3000

# 3. App Flutter (web, servida por el mismo backend)
cd ../app
flutter pub get
flutter build web    # luego abre http://localhost:3000
# o en un emulador Android:  flutter run   (usa http://10.0.2.2:3000)
```

Panel admin: http://localhost:3000/admin

### Probar en un celular Android

- **Sin instalar nada:** con el celular en el mismo WiFi, abre `http://<IP-de-la-PC>:3000` en Chrome
  (la IP sale con `ip -4 addr`).
- **APK:** `flutter build apk --release --dart-define=API_URL=http://<IP-de-la-PC>:3000`
  → `app/build/app/outputs/flutter-apk/app-release.apk`. Si la PC cambia de red, no hace falta recompilar:
  en la pantalla de inicio toca **Servidor** y escribe la nueva dirección.
- **Si el WiFi no deja que el celular vea a la PC** (pasa en el WiFi de la U): conecta el celular por USB con
  depuración USB, corre `adb reverse tcp:3000 tcp:3000` y en **Servidor** pon `http://localhost:3000`.
  El SDK de Android y un JDK 21 quedaron en `~/.local/opt/android-sdk` y `~/.local/opt/jdk21`.

### Usuarios de prueba (contraseña `cachuelo123`)

| Rol        | Correo                     |
|------------|----------------------------|
| Cliente    | maria@cachuelando.ec       |
| Trabajador | lucho@cachuelando.ec (Don Lucho, gasfitero) |
| Admin      | admin@cachuelando.ec (clave aparte: `ADMIN_PASSWORD` en `.env`, no se sube a GitHub) |
| Trabajador sin verificar | jhon@cachuelando.ec |

## Publicado en internet (Render + Neon)

- App web y API: **https://cachuelando.onrender.com** · Panel admin: **https://cachuelando.onrender.com/admin**
- Base de datos: PostgreSQL en **Neon** (plan gratis, AWS us-east-2). Servidor en **Render** (plan gratis, Ohio), configurado con `render.yaml`.
- El APK apunta a esa dirección: funciona con cualquier WiFi o con datos móviles, sin la PC.
- **Descarga con QR:** https://cachuelando.onrender.com/descargar (página con instrucciones y el APK). El afiche para
  imprimir está en `QR-Cachuelando.png`. Al actualizar la app, compila con `--split-per-abi` y reemplaza
  `backend/public/descargar/Cachuelando.apk` (arm64) y `Cachuelando-antiguos.apk` (armeabi-v7a).
- El plan gratis de Render **se duerme** tras ~15 min sin uso: la primera petición tarda ~50 s. Ábrelo un rato antes de presentar.
  Mientras duerme no corren las tareas automáticas (vencimientos, liberar a las 48 h, reembolsos); se ponen al día al despertar.

**Actualizar lo publicado:** cada `git push` a `main` vuelve a desplegar en Render. Si cambiaste la app, primero `./publicar-web.sh`
(copia la versión web a `backend/public/app`, porque Render no tiene Flutter).

**Reiniciar los datos de prueba en Neon** (la conexión está en `backend/.env.neon`, que no se sube a GitHub):

```bash
cd backend && export $(grep -v '^#' .env.neon | xargs -d '\n') && node src/scripts/init-db.js
```

**APK para Render:**

```bash
cd app && flutter build apk --release --dart-define=API_URL=https://cachuelando.onrender.com
```

## Flujo del pedido

```
solicitado ─acepta─▶ pendiente_pago ─paga─▶ pagado ─sale─▶ en_camino ─código─▶ en_progreso ─termina─▶ terminado
   │ rechaza / 15 min      │ 30 min          │ cancela (reembolso)                                    │ "¡Ya quedó!"
   ▼                       ▼                 ▼                                                        ▼ o 48 h sin reclamo
rechazado / expirado    expirado          cancelado / reembolsado                                 completado
```

1. **Busca el servicio** — `GET /api/workers?trade=gasfiteria`: solo maestros verificados, con antecedentes al día
   y disponibles, ordenados por cercanía (Haversine); Plan Destacado primero.
2. **Pide el servicio** — `POST /api/orders` con día/hora y qué pasó. La descripción pasa por el filtro anti-evasión.
   El maestro recibe un aviso y tiene **15 min** para aceptar o rechazar. Todavía no se cobra nada.
3. **Chatea dentro de la app** — `POST /api/chats/:id/messages`. El filtro detecta teléfonos (incluso `098 765 4321` o
   "cero nueve ocho…"), correos y palabras como *WhatsApp*, *wsp*, *Insta*, *por fuera*.
   1.ª vez: advertencia · 2.ª vez: suspensión de 7 días · 3.ª vez: cuenta bloqueada.
4. **Paga** (cuando el maestro aceptó; tiene 30 min) — tarjeta o transferencia con `POST /api/orders/:id/pay`, o
   **DeUna** con código QR:
   - `POST /api/orders/:id/deuna` genera el cobro: QR + enlace para abrir DeUna en el celular, vence en 10 min.
   - La app consulta `GET /api/orders/:id/deuna/:ref` cada 3 s.
   - Cuando el cliente aprueba en DeUna, la pasarela avisa a `POST /api/payments/deuna/webhook`
     (con el header `x-deuna-secret`) → pago `retenido` y pedido `pagado`.
   - En modo simulado (`DEUNA_MODE=simulado` en `.env`) la app muestra el botón *Simular pago aprobado en DeUna*.
5. **Visita** — el maestro marca "¡Voy en camino!" (`/depart`), en la puerta escribe el **código de llegada** del
   cliente (`/arrive`) y al final "Terminé el trabajo" (`/finish`).
6. **Confirma, califica y se libera el pago** — `POST /api/orders/:id/confirm` → `liberado`; calificaciones de ambos lados.
   Si el cliente no confirma ni reclama en **48 h** desde "Terminé", el pago se libera solo (así el maestro no queda sin cobrar).
   Si algo sale mal: reclamo (disputa) → el admin decide **liberar** o **reembolsar**.

**Cancelaciones:** el cliente puede cancelar gratis hasta que el maestro sale (si ya pagó, se le devuelve todo).
El maestro puede cancelar después de aceptar y antes de salir; el cliente recibe su reembolso y no cuenta como falta.

### Si el cliente paga y el maestro nunca llega

El código de llegada es la prueba de que el maestro llegó: si no lo escribió, para el sistema no llegó.

- 30 min antes de la hora agendada, si el maestro todavía no sale, le llega un recordatorio ("¿ya vas?").
- Desde la **hora agendada + 45 min**, el cliente ve el botón **"El maestro no llegó"** (`POST /api/orders/:id/no_show`):
  se le devuelve todo al instante, sin esperar al admin.
- Si nadie hace nada, a las **3 h** de la hora agendada el sistema reembolsa solo (`src/jobs.js`).
- El maestro recibe una **falta** (últimos 30 días): 1.ª → **1 día** sin poder aceptar trabajos nuevos, 2.ª → **7 días**,
  3.ª → cuenta bloqueada. Durante la pausa no aparece en las búsquedas, pero sí puede terminar los trabajos que ya
  tiene (si se le suspendiera del todo, dejaría plantados a más clientes). Además baja en el orden de búsqueda.
- El panel admin muestra "Maestros que no llegaron" y las faltas de cada maestro.

## Seguridad: que no entre cualquiera a la casa

| Momento | Medida |
|---------|--------|
| Antes | **Cédula validada** (dígito verificador) para clientes y maestros; una cuenta por cédula. |
| Antes | **Certificado de antecedentes penales** (Ministerio del Interior): el maestro envía el n.º, el admin lo revisa y **vence a los 6 meses**. Sin certificado vigente no aparece en las búsquedas. |
| Antes | **Dirección oculta**: el maestro solo ve el sector y la distancia. La dirección exacta aparece cuando el cliente paga y **se vuelve a ocultar** al terminar. |
| Antes | El maestro ve si el cliente está verificado y su calificación (el maestro también entra a una casa desconocida). |
| Durante | **"¿Quién va a tu casa?"**: nombre, cédula enmascarada, fecha de revisión de antecedentes y calificación. |
| Durante | **Código de llegada** de 4 dígitos que solo ve el cliente. El maestro lo escribe en su app para empezar. Con 5 intentos equivocados se bloquea, se avisa al cliente ("No abras la puerta") y se crea un incidente. |
| Durante | **Compartir la visita** con un familiar: página `/v/<token>` sin dirección ni montos, que se actualiza sola. |
| Durante | **Botón de ayuda**: llama al 911 y/o crea un incidente que aparece primero en el panel admin. |
| Después | Todo queda registrado (quién, cuándo, chat, pago retenido). Calificación de los dos lados, reclamo y **bloqueo inmediato** desde el panel. |

La comparación biométrica de la selfie con la cédula y la consulta automática de antecedentes necesitan servicios
pagados (por ejemplo, la API del Registro Civil): en el MVP el admin las revisa a mano.

## Avisos al maestro y al cliente

Cada paso crea un aviso en la tabla `notifications` (solicitud nueva, aceptado, pagado, en camino, llegó,
terminado, pago liberado, alerta de seguridad…). La app los consulta cada 10 s, muestra el número en la
pestaña y una **notificación del celular** (Android). Con la app cerrada no llegan: para eso hay que activar
push con **Firebase Cloud Messaging** (crear el proyecto de Firebase, agregar `google-services.json` a la app,
guardar el token de cada celular e implementar el envío en `src/notify.js`).

El maestro puede ponerse **No disponible** en *Mis trabajos* para no recibir solicitudes.

### Cómo le llega la plata al maestro

Solo Cachuelando necesita cuenta de comercio (DeUna Negocios / Payphone / Kushki). El cliente paga con su app
de siempre y la plata llega a la cuenta de Cachuelando: eso es el pago **retenido**.

1. El maestro registra en *Perfil → Mis pagos* su cuenta bancaria (banco, ahorros/corriente, número, titular y cédula/RUC).
   Solo él y el admin la ven; en las listas aparece enmascarada (`••••7890`).
2. Cuando el cliente dice "¡Ya quedó!", la parte del maestro pasa a **Por transferir**.
3. Una vez por semana, el admin abre *Pagos a maestros* en el panel:
   - descarga el **CSV para pagos masivos** (cédula, titular, banco, tipo, cuenta, monto) para cargarlo en la banca empresarial, o transfiere uno por uno;
   - pulsa **Marcar transferido** y escribe el n.º de comprobante. Eso crea un registro en `payouts`, que guarda una copia de la cuenta usada.
4. El maestro ve en la app cuánto tiene **Retenido**, **Por transferir** y **Transferido**, con el historial de transferencias.

El formato del CSV es genérico: cada banco pide su propio formato para pagos masivos, así que hay que adaptarlo al banco de la empresa.

Comisión: 10% en trabajos menores a $100 y 5% desde $100 (ej. $40 → comisión $4, maestro recibe $36).
Los montos se guardan en centavos (enteros) para evitar errores de redondeo.

## Publicidad de ferreterías

Las ferreterías pagan una tarifa mensual para mostrar ofertas a los maestros. El maestro las ve en su perfil
(*Ofertas para tu oficio*), solo las de sus oficios o las generales, y al tocar una ve el cupón para mostrar en caja.
El admin crea, pausa y activa anuncios en el panel, ve cuántas veces se vieron y se tocaron, y el indicador
"Publicidad de ferreterías" suma lo que dejan al mes. Tablas: `ads` y `ad_events`. En los datos de prueba las
ferreterías son inventadas.

## Pipeline de datos y KPIs (slide 8)

Cada acción guarda un evento en la tabla `events` (búsqueda, pedido, aceptación, pago, mensaje, evasión,
llegada, ayuda, calificación), listo para exportar a BigQuery. El panel admin calcula: pedidos completados por
semana, tiempo de respuesta (de la solicitud a que el maestro acepta) y % sin respuesta, incidentes abiertos,
intentos de evasión, ingresos por comisión y calificación promedio, más el ranking de trabajadores.

## Simulado vs. real

Para el MVP académico algunas piezas del stack están simuladas:

| Slide                     | En este MVP |
|---------------------------|-------------|
| Payphone / Kushki         | `payments.js` genera una referencia falsa; el escrow (retener/liberar/reembolsar) sí es real en la BD |
| DeUna                     | Flujo completo con QR, vencimiento, consulta de estado y webhook; el QR apunta a una URL de demostración. Para cobrar de verdad hay que reemplazar `createDeunaRequest` en `payments.js` por la API de DeUna Negocios con las credenciales del comercio |
| Firebase (chat + push)    | Chat por la API REST con consulta cada 3 s; moderación en el servidor. Avisos guardados en la BD + notificación local del celular mientras la app está abierta; el push con la app cerrada queda simulado (`PUSH_MODE=simulado`) |
| Google Maps API           | Sectores de Ibarra con coordenadas fijas + distancia Haversine |
| Verificación de antecedentes | El maestro envía el n.º del certificado y el admin lo revisa a mano (vence a los 6 meses); no hay selfie ni biometría |
| Botón de ayuda            | Abre el marcador con el 911 y crea un incidente para el admin; no hay central de monitoreo 24/7 |
