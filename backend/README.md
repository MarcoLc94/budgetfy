# Budgetfy backend (Go)

API para la cuenta opcional de Budgetfy: login con Google, respaldo y
sincronización entre teléfonos y despensas compartidas en tiempo real. La app
sigue funcionando sin conexión; este servidor solo recibe y reparte cambios.

Diseño completo (modelo, protocolo de sincronización, conflictos):
[docs/DESIGN.md](docs/DESIGN.md).

- Go 1.24+, PostgreSQL 15+.
- Dependencias: `chi` (router), `pgx` (Postgres), `golang-jwt`.
- Sin ORM; las migraciones están en `internal/db/migrations` y se aplican
  solas al arrancar.

## Estructura

```
cmd/api/            main: config, BD, migraciones, servidor HTTP
internal/config/    variables de entorno
internal/db/        pool de Postgres + migraciones embebidas
internal/auth/      verificación del ID token de Google, JWT, refresh tokens
internal/store/     consultas (usuarios, sesiones, espacios, registros)
internal/hub/       avisos en tiempo real (SSE) en memoria
internal/api/       handlers HTTP + pruebas de integración
```

## Correr en tu máquina

```bash
# Postgres desechable en Docker (puerto 55432)
./scripts/test-db.sh

export DATABASE_URL="postgres://postgres:test@localhost:55432/postgres?sslmode=disable"
export JWT_SECRET="$(openssl rand -base64 48)"
export GOOGLE_CLIENT_IDS="tu-web-client-id.apps.googleusercontent.com"
go run ./cmd/api          # escucha en :8080
curl localhost:8080/healthz
```

## Pruebas

```bash
./scripts/test-db.sh
TEST_DATABASE_URL="postgres://postgres:test@localhost:55432/postgres?sslmode=disable" \
  go test ./...
```

Sin `TEST_DATABASE_URL` las pruebas de integración se omiten (las de `auth`
siempre corren). **Ojo:** las pruebas borran el esquema `public` de esa BD;
no la apuntes a una base con datos reales.

## Google Sign-In (una vez)

En [Google Cloud Console](https://console.cloud.google.com/) → *APIs y
servicios* → *Credenciales*:

1. **Pantalla de consentimiento OAuth**: tipo *Externo*, nombre de la app,
   correo de soporte.
2. **ID de cliente OAuth → Aplicación web**. Su *Client ID* va en
   `GOOGLE_CLIENT_IDS` y en la app como `serverClientId`.
3. **ID de cliente OAuth → Android**: paquete `space.mipresupuesto.app` y el
   **SHA-1** de la llave con la que firmas el APK:
   ```bash
   keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey \
     -storepass android | grep SHA1
   ```
   Si después firmas con una llave de release, agrega también su SHA-1.

## Desplegar en un VPS

Requisitos: un VPS con Docker (1 vCPU / 1 GB alcanza), un dominio con un
registro **A** apuntando a su IP y los puertos 80 y 443 abiertos.

```bash
# en el VPS
git clone <tu repo> && cd budgetfy/backend
cp .env.example .env
nano .env                         # DOMAIN, POSTGRES_PASSWORD, JWT_SECRET, GOOGLE_CLIENT_IDS
docker compose up -d --build
curl https://api.tudominio.com/healthz   # {"status":"ok"}
```

Caddy obtiene y renueva el certificado HTTPS automáticamente. Postgres no se
expone a internet (solo lo ve la API dentro de la red de Docker).

Actualizar: `git pull && docker compose up -d --build` (las migraciones nuevas
se aplican al arrancar).

### Respaldos

```bash
crontab -e
0 3 * * * /ruta/budgetfy/backend/scripts/backup.sh
```

Guarda un `pg_dump` diario en `backups/` (14 días). **Copia esa carpeta fuera
del VPS** (otro servidor, S3, Backblaze con `rclone`): un respaldo en el mismo
disco no sirve si el VPS se pierde.

Restaurar:

```bash
docker compose exec -T db pg_restore -U budgetfy -d budgetfy --clean < backups/budgetfy-AAAA-MM-DD.dump
```

## API

| Método | Ruta | Auth | Qué hace |
|---|---|---|---|
| GET | `/healthz` | — | Salud (incluye BD) |
| POST | `/v1/auth/google` | — | `{id_token}` → sesión |
| POST | `/v1/auth/refresh` | — | `{refresh_token}` → sesión nueva (rota) |
| POST | `/v1/auth/logout` | — | `{refresh_token}` → revoca la sesión |
| GET | `/v1/me` | Bearer | Usuario y espacio personal |
| DELETE | `/v1/me` | Bearer | Borra cuenta y datos |
| POST | `/v1/sync/push` | Bearer | `{device_id, changes[]}` → estado por cambio |
| POST | `/v1/sync/pull` | Bearer | `{cursors, limit}` → cambios + cursores |
| GET | `/v1/events` | Bearer | SSE: `change` (`{space_id, seq}`) e `invite` |
| GET | `/v1/spaces` | Bearer | Espacios y miembros |
| POST | `/v1/spaces` | Bearer | `{name}` → espacio compartido |
| POST | `/v1/spaces/{id}/invites` | Bearer | Código de invitación (7 días, 5 usos) |
| POST | `/v1/invites/{code}/accept` | Bearer | Unirse al espacio con código |
| PUT | `/v1/me/username` | Bearer | `{username}` → elegir @usuario |
| GET | `/v1/users/{username}` | Bearer | Buscar a alguien por @usuario |
| POST | `/v1/spaces/{id}/members` | Bearer | `{username}` → invitar (queda pendiente) |
| GET | `/v1/member-invites` | Bearer | Invitaciones que me hicieron |
| POST | `/v1/member-invites/{id}/accept` | Bearer | Aceptar (entra como editor) |
| POST | `/v1/member-invites/{id}/decline` | Bearer | Rechazar |
| DELETE | `/v1/spaces/{id}/members/{user}` | Bearer | Quitar miembro / salirse |

La sesión devuelve `access_token` (15 min), `access_expires_at`,
`refresh_token` (30 días, rota en cada uso) y `user`.

## Pendiente

- Integración en la app (columna `sync_id`, cola `sync_outbox`, `SyncService`,
  pantalla de cuenta, botón *Compartir despensa*). Ver `docs/DESIGN.md` §5.
- Límite de peticiones por IP/usuario (por ahora solo límites de tamaño).
- Proxy de Groq para la IA.
