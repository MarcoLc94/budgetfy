# Publicar Mi presupuesto en Google Play

Versión actual: **1.0.0 (1)**, sin conexión (sin permiso de internet).
Paquete: `space.mipresupuesto.app`.

Archivos de esta carpeta:

| Archivo | Para qué |
|---|---|
| `icon-512.png` | Ícono de la app en la ficha (512×512) |
| `feature-graphic.png` | Imagen destacada (1024×500) |
| `listing.md` | Nombre, descripción corta y completa |
| `data-safety.md` | Respuestas del formulario "Seguridad de los datos" |
| `privacy-policy.md` | Política de privacidad (hay que publicarla en una URL) |

Regenerar imágenes: `dart run tool/make_store_assets.dart`.

---

## 1. Llave de subida (una sola vez)

Play firma la app con su propia llave (*Play App Signing*); tú solo firmas
con una **llave de subida**. Créala fuera del repositorio (es público):

```bash
mkdir -p ~/keys
keytool -genkey -v -keystore ~/keys/mipresupuesto-upload.jks \
  -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Te pedirá una contraseña y tus datos. Luego crea
`android/key.properties` (ya está en `.gitignore`, nunca se sube):

```properties
storePassword=LA_CONTRASEÑA
keyPassword=LA_CONTRASEÑA
keyAlias=upload
storeFile=/home/TU_USUARIO/keys/mipresupuesto-upload.jks
```

**Respalda el `.jks` y la contraseña** (gestor de contraseñas + otra copia).
Si los pierdes, Google puede restablecer la llave de subida, pero es un
trámite.

> Cuando exista la llave, los APK/AAB de release se firman con ella. El ID de
> cliente Android de Google (login) usa el SHA-1 de la llave de depuración:
> al activar el login habrá que agregar también el SHA-1 de la llave de
> subida y el de *Play App Signing* (Play Console → Integridad de la app).
> SHA-1 de la llave de subida:
> `keytool -list -v -keystore ~/keys/mipresupuesto-upload.jks -alias upload`

## 2. Compilar el paquete para Play

```bash
flutter build appbundle --release
# → build/app/outputs/bundle/release/app-release.aab
```

Para cada actualización sube el número en `pubspec.yaml`
(`version: 1.0.1+2`: el número después del `+` siempre debe aumentar).

## 3. Play Console

1. **Crear app** (hecho 2026-12-02): nombre "Space: Mi presupuesto", idioma español (México), app,
   gratuita. Acepta las declaraciones.
2. **Configurar la app** (panel → tareas):
   - Política de privacidad: URL pública de `privacy-policy.md`.
   - Acceso a la app: todas las funciones disponibles sin acceso especial.
   - Anuncios: no contiene anuncios.
   - Clasificación de contenido: cuestionario → categoría *Utilidad,
     productividad…*; sin violencia, sexo, apuestas, etc. → apta para todos.
   - Público objetivo: 18 años o más (evita requisitos de apps para niños).
   - Seguridad de los datos: ver `data-safety.md`.
   - Apps financieras: declara que **no** ofrece préstamos ni servicios
     financieros regulados (es una herramienta de presupuesto personal).
   - Categoría: **Finanzas**. Correo de contacto.
3. **Ficha de Play Store**: textos de `listing.md`, ícono, imagen destacada y
   **capturas** del teléfono (mínimo 2, recomendadas 4–8, verticales).
4. **Pruebas**: cuentas personales nuevas deben pasar por **prueba cerrada
   con al menos 12 testers durante 14 días** antes de poder publicar en
   producción. Crea la pista "Prueba cerrada", sube el `.aab` y agrega los
   correos de los testers.
5. **Producción**: tras la prueba, solicita acceso a producción y publica.
