# Budgetfy backend — diseño

Objetivo: que la app siga funcionando **100 % sin conexión** (local primero) y,
cuando haya señal, sincronice con el servidor. Tener cuenta es **opcional**.

Fases:

1. **Cuenta + respaldo/sincronización personal**: login con Google; todos tus
   datos se replican en tu *espacio personal* (respaldo en la nube y varios
   teléfonos).
2. **Despensas compartidas**: una despensa (lista + productos) vive en un
   *espacio compartido* con colaboradores que pueden editarla en tiempo real.
3. (Después) IA con Groq a través del servidor, notificaciones, web.

---

## 1. Modelo: espacios y registros

El servidor **no conoce** las tablas de la app. Guarda *registros* genéricos
(JSON) agrupados en *espacios*. Así la app puede agregar tablas o columnas sin
cambiar el backend.

```
users          id, google_sub, email, name
spaces         id, kind (personal | shared), name, owner_id
space_members  space_id, user_id, role (owner | editor)
invites        code, space_id, expires_at, max_uses, uses
records        space_id, entity, id (uuid), data (jsonb), deleted,
               updated_at, updated_by, device_id, seq
```

- **Espacio personal**: se crea al primer login. Solo tú lo ves. Contiene
  movimientos, series, conceptos, fondos, catálogo de despensa, etc.
- **Espacio compartido**: uno por despensa compartida. Contiene la despensa,
  sus renglones y una *copia* del nombre/unidad/categoría de cada producto
  (para que el colaborador los vea sin acceder a tu catálogo personal).
- **Lo financiero no se comparte**: el fondo del que sale la despensa queda en
  tu espacio personal. El colaborador ve el presupuesto de la despensa, no tus
  movimientos. Cerrar y pagar la despensa solo lo hace el dueño (afecta sus
  fondos).

### Identificadores

Cada registro sincronizable lleva un **UUID generado en el teléfono**. Así un
registro creado sin señal no choca con otro al subirse, y reenviar no duplica.
La app conserva sus ids enteros locales; el UUID es una columna extra
(`sync_id`).

---

## 2. Protocolo de sincronización

### Subir cambios (push)

```
POST /v1/sync/push
{ "device_id": "pixel-7-abc",
  "changes": [
    { "space_id": "…", "entity": "pantry_items", "id": "uuid",
      "data": { …campos… }, "deleted": false,
      "updated_at": "2026-11-30T18:04:05.123Z" } ] }
```

- La app guarda cada cambio local en una **cola** (`sync_outbox`) y la envía
  cuando hay red, en lotes.
- El servidor aplica **último en escribir gana** por registro: acepta el cambio
  solo si su `updated_at` es más nuevo que el guardado (empate: gana el
  `device_id` mayor, para que todos lleguen al mismo resultado).
- **Idempotente**: reenviar el mismo cambio no hace nada. La app borra de la
  cola todo lo confirmado (`ok` o `stale`; *stale* = el servidor ya tenía algo
  más nuevo, que llegará en el siguiente pull).
- Borrar = `deleted: true` (lápida), para que el borrado también se propague.

### Bajar cambios (pull)

```
POST /v1/sync/pull
{ "cursors": { "<space_id>": 1840, … }, "limit": 500 }
→ { "spaces": [ … ], "changes": [ { …, "seq": 1841 } ],
    "cursors": { "<space_id>": 1902 }, "has_more": false }
```

- Cada escritura recibe un `seq` creciente del servidor.
- La app guarda un **cursor por espacio** (último `seq` visto) y pide lo
  posterior. Un espacio nuevo (te acaban de invitar) empieza en 0 y baja todo
  su contenido.
- Si `has_more`, se repite el pull.

### Tiempo real

`GET /v1/events` (Server-Sent Events). El servidor avisa
`{"space_id": "…", "seq": 1903}` cuando algo cambia en tus espacios; la app
responde haciendo un pull. Sin conexión no pasa nada: al volver la señal se
hace push + pull.

### Conflictos (casos reales)

| Caso | Resultado |
|---|---|
| Tú y tu colaborador agregan productos distintos sin señal | Ambos quedan (cada renglón es un registro) |
| Ambos palomean el mismo producto | Queda la última edición |
| Uno borra un renglón y el otro lo edita | Gana el más reciente (borrar o editar) |
| Editas sin señal 2 días | Al reconectar se aplica si nadie lo cambió después |

---

## 3. Autenticación

1. La app inicia sesión con **Google Sign-In** y obtiene un *ID token*.
2. `POST /v1/auth/google {id_token}`: el servidor verifica la firma con las
   llaves públicas de Google, el emisor, la audiencia (tu *Web client ID*) y la
   expiración. Crea el usuario (y su espacio personal) si es nuevo.
3. Responde con un **access token** (JWT, 15 min) y un **refresh token**
   opaco (30 días) que **rota en cada uso**. Si un refresh ya usado se vuelve
   a presentar, se revoca toda esa sesión (robo de token).
4. `DELETE /v1/me` borra la cuenta y todos sus datos (requisito de Play
   Store).

En la app: el refresh token va en almacenamiento cifrado
(`flutter_secure_storage`); el access token solo en memoria.

---

## 4. Endpoints

| Método | Ruta | Qué hace |
|---|---|---|
| GET | `/healthz` | Salud (incluye la BD) |
| POST | `/v1/auth/google` | Login con ID token de Google |
| POST | `/v1/auth/refresh` | Rota el refresh token |
| POST | `/v1/auth/logout` | Revoca la sesión |
| GET | `/v1/me` | Usuario y espacio personal |
| DELETE | `/v1/me` | Borra cuenta y datos |
| POST | `/v1/sync/push` | Subir cambios |
| POST | `/v1/sync/pull` | Bajar cambios |
| GET | `/v1/events` | Avisos en tiempo real (SSE) |
| GET | `/v1/spaces` | Mis espacios y miembros |
| POST | `/v1/spaces` | Crear espacio compartido |
| POST | `/v1/spaces/{id}/invites` | Código de invitación |
| POST | `/v1/invites/{code}/accept` | Unirse con el código |
| DELETE | `/v1/spaces/{id}/members/{user}` | Quitar miembro o salirse |

---

## 5. Cambios en la app (siguiente etapa)

1. Columna `sync_id` (UUID) y `updated_at` en las tablas sincronizables, con
   migración que rellena las filas existentes.
2. Tabla `sync_outbox` + escritura en ella dentro de la misma transacción de
   cada cambio local.
3. `SyncService`: push → pull al abrir la app, al volver la señal, cada pocos
   minutos y al recibir un evento.
4. Pantalla de cuenta (opcional): iniciar sesión, estado de sincronización,
   cerrar sesión, borrar cuenta.
5. Compartir despensa: botón *Compartir* → crea el espacio, sube la despensa y
   muestra el código para el colaborador.

## 6. Despliegue

Un VPS pequeño (1 vCPU, 1 GB) alcanza: Postgres + API (~30 MB de RAM) + Caddy
(HTTPS automático). Ver `README.md`.

## 7. Límites y pendientes

- Hub de eventos en memoria: suficiente para **una** instancia. Para varias,
  cambiar a `LISTEN/NOTIFY` de Postgres.
- Reloj del teléfono: *último en escribir gana* usa la hora del dispositivo; un
  reloj muy desfasado puede ganar o perder ediciones. Aceptable para este uso.
- Límite por registro: 64 KB de JSON; por push: 1 000 cambios.
