# Seguridad de los datos (versión sin conexión 1.0.x)

Verificado en el APK de release: **no declara el permiso `INTERNET`**, así
que la app no puede enviar datos fuera del teléfono.

| Pregunta de Play Console | Respuesta |
|---|---|
| ¿Tu app recopila o comparte alguno de los tipos de datos del usuario requeridos? | **No** |
| ¿Los datos se encriptan en tránsito? | No aplica (no se transmiten datos) |
| ¿Los usuarios pueden solicitar que se borren sus datos? | Los datos viven solo en el dispositivo: se borran desinstalando la app o desde el propio teléfono |

Notas:

- Todo (movimientos, despensa, ajustes) se guarda en el almacenamiento
  local de la app (SQLite y preferencias).
- "Exportar respaldo" crea un archivo que el usuario guarda o comparte
  donde él decida; la app no lo envía a ningún servidor.

## Cuando se active la cuenta de Google (versión con servidor)

Habrá que **actualizar este formulario y la política de privacidad** antes
de publicar esa versión: se recopilarán correo y nombre de la cuenta de
Google (gestión de cuenta), y los datos de la app del usuario que elija
respaldar o compartir (funcionalidad de la app), cifrados en tránsito
(HTTPS), con opción de borrar la cuenta y sus datos desde la app.
