# Especificación del avatar 3D — Budgetfy

Documento para quien crea el modelo 3D. La app (Flutter, Android) cargará el
archivo y lo controlará por **nombres exactos** de nodos, materiales, morph
targets y animaciones. Si un nombre cambia, la app no lo encuentra: respeta la
nomenclatura de este documento al pie de la letra.

---

## 1. Concepto

- Personaje **3D estilizado tipo película animada** (NO chibi): proporción
  de cuerpo **~1 : 5.5** (altura = 5.5 cabezas), cuerpo con anatomía normal,
  cabeza y ojos **ligeramente** más grandes que lo realista y rasgos faciales
  marcados (cejas, boca y párpados bien definidos) para que la expresión se
  lea en tamaño pequeño. Se mostrará de cuerpo completo dentro de una
  tarjeta del celular (~120×160 px) y más grande en la pantalla de
  personalización.
- Expresiones exageradas lo justo: a tamaño chico debe distinguirse
  sonrisa cerrada / amplia / con dientes, cejas levantadas y tristeza.
- Atuendo base: **playera blanca, short negro, tenis** (blancos con detalle
  oscuro). Cabello negro corto, tono de piel medio.
- Debe poder ser **masculino o femenino** con el mismo esqueleto.
- El estado del personaje refleja las finanzas del usuario en 7 niveles
  (−3 … +3), ver sección 6.

## 2. Formato y límites técnicos (obligatorio)

| Requisito | Valor |
|---|---|
| Formato | **glTF 2.0 binario (`.glb`)**, un solo archivo para la base |
| Ejes / unidades | Y arriba, metros, personaje mirando hacia **+Z** |
| Origen | Entre los pies, a nivel del piso |
| Altura | ~1.7 unidades (metros) |
| Triángulos | **≤ 20 000** en total con todo visible (ideal 12–15 k) |
| Huesos | ≤ 60, máximo **4 influencias por vértice** |
| Texturas | PBR metallic-roughness, **máx. 1024×1024** (512 para piezas chicas), PNG o JPG; preferible atlas |
| Tamaño del archivo | **≤ 8 MB** el `.glb` base |
| Animaciones | 30 fps, **en el lugar** (sin desplazamiento de raíz), loops sin salto |
| Validación | **0 errores** en el Khronos glTF Validator; probar en https://gltf-viewer.donmccurdy.com |

No usar: extensiones propietarias, Draco/meshopt (por ahora), shaders
personalizados, partículas del motor de origen (todo debe ser geometría,
texturas o morph targets estándar de glTF).

## 3. Esqueleto

- Un solo armature llamado **`Armature`**, humanoide estándar. Nombres de
  hueso estilo Mixamo/Unity (`Hips`, `Spine`, `Spine1`, `Neck`, `Head`,
  `LeftEye`, `RightEye`, `LeftShoulder`, `LeftArm`, `LeftForeArm`,
  `LeftHand`, … `LeftUpLeg`, `LeftLeg`, `LeftFoot`, `LeftToeBase`, y sus
  equivalentes `Right…`).
- **Huesos de ojos obligatorios** (`LeftEye`, `RightEye`): la app puede mover
  la mirada por código.
- La misma estructura y nombres para ambos sexos y para **toda la ropa**:
  cualquier prenda futura se pesa (skin) a este mismo esqueleto.

### Sockets para accesorios rígidos
Nodos vacíos (empties) emparentados a huesos, con estos nombres exactos:

| Nodo | Padre | Uso |
|---|---|---|
| `Socket_Head` | `Head` | gorros, gorras |
| `Socket_Face` | `Head` | lentes |
| `Socket_Neck` | `Neck` | collares, bufandas |
| `Socket_Wrist_L` | `LeftHand` | reloj, pulsera |
| `Socket_Back` | `Spine1` | mochila |

## 4. Partes del modelo (mallas)

Cada pieza es una **malla separada con nombre exacto**; la app muestra u oculta
mallas según la configuración del usuario.

| Malla | Descripción |
|---|---|
| `Body` | Cuerpo y cabeza (piel). Incluye morph `Body_Feminine` (ver §5) |
| `Eyes` | Globos oculares (iris con material propio) |
| `Brows` | Cejas (usan el material del cabello) |
| `Teeth` | Dientes (visibles solo con ciertas expresiones) |
| `Hair_Short` | Cabello corto (default) |
| `Hair_Long` | Cabello largo |
| `Hair_Curly` | Cabello rizado |
| `Hair_Bald` | Sin cabello (malla vacía o casco mínimo) |
| `FacialHair_Stubble` | Barba de pocos días |
| `FacialHair_Beard` | Barba completa |
| `FacialHair_Mustache` | Bigote |
| `Shirt_Clean` | Playera blanca impecable |
| `Shirt_Wrinkled` | Playera arrugada (nivel −1) |
| `Shirt_Dirty` | Playera arrugada y con manchas (nivel −2) |
| `Shirt_Torn` | Playera rota, sucia, con agujeros (alpha mask) (nivel −3) |
| `Shorts_Clean` / `Shorts_Dirty` / `Shorts_Torn` | Short negro en 3 estados |
| `Shoes_Clean` / `Shoes_Dirty` / `Shoes_Torn` | Tenis en 3 estados |
| `FX_Dirt_Light` | Manchitas en piel/cara (decal), nivel −2 |
| `FX_Dirt_Heavy` | Suciedad marcada en piel/cara (decal), nivel −3 |
| `FX_Sparkles` | Destellos alrededor del personaje (planos con textura), niveles +2 y +3 |
| `FX_Aura` | Halo suave detrás (plano con gradiente, aditivo/transparente), nivel +3 |

> Todas las variantes de ropa deben coincidir en forma (misma silueta), para
> que cambiar de una a otra no "salte".

## 5. Morph targets (shape keys)

Con estos nombres exactos, valores 0…1:

**Cara / expresión** (en la malla `Body`; si `Brows`/`Teeth` deben moverse,
repetir el mismo morph con el mismo nombre en esas mallas):

| Morph | Uso |
|---|---|
| `Blink_L`, `Blink_R` | Parpadeo (la app parpadea por código a intervalos aleatorios) |
| `Smile` | Sonrisa cerrada |
| `Smile_Big` | Sonrisa amplia |
| `Smile_Teeth` | Sonrisa mostrando dientes cerrados (confianza) |
| `Sad` | Boca triste |
| `Worried` | Cejas preocupadas |
| `Brows_Up` | Cejas levantadas |
| `Eyes_Relaxed` | Párpados a media altura, mirada tranquila |

**Cuerpo / estado:**

| Morph | Malla(s) | Uso |
|---|---|---|
| `Body_Feminine` | `Body` **y todas las prendas** | 0 = cuerpo masculino, 1 = femenino. Las prendas llevan el mismo morph para ajustarse |
| `Hair_Messy` | todas las `Hair_*` | Despeinado (0 = peinado, 1 = muy despeinado) |

## 6. Estados financieros (niveles)

La app calcula un nivel de −3 a +3 y configura el modelo así:

| Nivel | Ropa (mallas visibles) | Piel / FX | Cara (morphs) | `Hair_Messy` | Brillo (emissive*) | Animación idle |
|---|---|---|---|---|---|---|
| **−3** | `Shirt_Torn`, `Shorts_Torn`, `Shoes_Torn` | `FX_Dirt_Heavy` | `Sad` 1, `Worried` 1 | 1.0 | 0 | `Idle_Sad_3` |
| **−2** | `Shirt_Dirty`, `Shorts_Dirty`, `Shoes_Dirty` | `FX_Dirt_Light` | `Sad` 0.6, `Worried` 0.6 | 0.6 | 0 | `Idle_Sad_2` |
| **−1** | `Shirt_Wrinkled`, `Shorts_Clean`, `Shoes_Clean` | — | `Worried` 0.4 | 0.3 | 0 | `Idle_Sad_1` |
| **0** | `*_Clean` | — | neutral | 0 | 0 | `Idle_Neutral` |
| **+1** | `*_Clean` | — | `Smile` 1 | 0 | tenis 0.4 | `Idle_Happy_1` |
| **+2** | `*_Clean` | `FX_Sparkles` | `Smile_Big` 1 | 0 | ropa y tenis 0.6 | `Idle_Happy_2` |
| **+3** | `*_Clean` | `FX_Sparkles`, `FX_Aura` | `Smile_Teeth` 1, `Brows_Up` 0.6, `Eyes_Relaxed` 0.5 | 0 | todo 1.0 | `Idle_Happy_3` |

\* **Brillo:** las prendas y tenis llevan **emissive texture** (bordes/costuras
y reflejos) y la app sube `emissiveFactor` de 0 a 1. Con 0 no debe notarse.

## 7. Animaciones (clips)

Todos en el mismo `.glb`, sobre `Armature`, con estos nombres exactos.
**No** incluir parpadeo dentro de los clips (lo hace la app con
`Blink_L/R`), pero sí el movimiento de cabeza y la mirada.

### Idles (loop, 4–8 s)
Cada idle incluye respiración sutil y **voltear a los lados** de forma natural
(cabeza + ojos) al menos una vez por ciclo.

| Clip | Postura / actitud |
|---|---|
| `Idle_Neutral` | Relajado, mira alrededor con curiosidad |
| `Idle_Happy_1` | Ligero rebote, contento |
| `Idle_Happy_2` | Más energía, se balancea, mira con orgullo |
| `Idle_Happy_3` | Pose segura (manos en cadera o brazos cruzados relajados), mirada tranquila al frente, movimientos lentos |
| `Idle_Sad_1` | Hombros un poco caídos, suspira |
| `Idle_Sad_2` | Encorvado, se rasca la cabeza, mira al piso |
| `Idle_Sad_3` | Muy encorvado, cabeza baja, movimientos pesados |

### Reacciones (una sola vez, 1–2.5 s, empiezan y terminan en la pose de `Idle_Neutral`)

| Clip | Cuándo lo usa la app |
|---|---|
| `React_Improve` | Sube de nivel (p. ej. marcó una deuda como pagada): pequeño festejo |
| `React_Worse` | Baja de nivel: se lleva la mano a la cara / suspiro |
| `React_Celebrate` | Llega a +3: salto o puño arriba |
| `Wave` | Saludo al abrir la app o al tocar el avatar |
| `Tap_Poke` | Al tocar el avatar: reacción breve de sorpresa |

### Onboarding

| Clip | Uso |
|---|---|
| `Intro` | Primera aparición tras crear el avatar (2–3 s) |
| `Turntable_Pose` | Pose estática en T relajada / A-pose para la pantalla de personalización (1 frame o loop quieto) |

## 8. Materiales y colores personalizables

La app cambia colores multiplicando `baseColorFactor`, así que estas piezas
deben tener **textura en escala de grises/blanca** (el detalle va en la
textura, el color lo pone la app):

| Material | Personalizable | Default |
|---|---|---|
| `Mat_Skin` | Tono de piel | medio `#C68A5E` |
| `Mat_Hair` | Color de cabello (cabello, cejas) | negro `#1E1A18` |
| `Mat_FacialHair` | Color de vello facial | negro `#1E1A18` |
| `Mat_Iris` | Color de ojos | café `#5A3A22` |
| `Mat_Shirt` | (futuro) color de playera | blanco `#FFFFFF` |
| `Mat_Shorts` | (futuro) color de short | negro `#151515` |
| `Mat_Shoes` | — | blanco con suela oscura (color en textura) |

Materiales separados para: `Mat_EyeWhite`, `Mat_Teeth`, `Mat_FX` (sparkles/aura,
transparente). Usar `alphaMode: MASK` en `Shirt_Torn` (agujeros) y `BLEND` solo
en FX.

## 8.5 Retrato para la card (cabeza y hombros)

En la pantalla principal el avatar se muestra **dentro de un círculo de
~60 px** en la esquina de la card de balance, encuadrado de **cabeza y
hombros** (busto). Para eso:

- Incluir una **cámara glTF** llamada **`Camera_Portrait`** (perspectiva,
  FOV ~25–30°) que encuadre del pecho a la parte superior de la cabeza, con la
  cara centrada y un poco arriba del centro, mirando al personaje de frente
  (ligeramente de 3/4 está bien). La app usará esa cámara tal cual.
- El encuadre debe funcionar con **todos los peinados** (incluido el largo) y
  con gorros/gorras de la fase 2: dejar ~10 % de margen sobre la cabeza.
- En el retrato la **expresión es lo que más se ve**: los morphs de cara
  (§5) y el brillo/aura de los niveles +2/+3 deben notarse a ese tamaño.
- Los idles (§7) se reproducen también en el retrato: el voltear a los lados
  y la respiración deben verse bien en busto (que los hombros se muevan
  sutilmente).
- **Entregable extra:** 7 imágenes PNG **512×512 con fondo transparente**,
  una por nivel (`portrait_n3.png` … `portrait_0.png` … `portrait_p3.png`),
  renderizadas con `Camera_Portrait`, el atuendo base y la apariencia por
  defecto. La app las usará como imagen de respaldo mientras carga el 3D o en
  teléfonos de gama baja.

## 9. Accesorios (fase 2, archivos aparte)

Cada accesorio es un **`.glb` independiente**:

- **Rígidos** (gorros, gorras, lentes, reloj, mochila): un solo nodo raíz con
  el nombre del accesorio (`Acc_Cap_Red`, `Acc_Glasses_Round`, …), con su
  origen en el punto donde se engancha al socket (§3). Sin esqueleto.
- **Prendas** (suéteres, playeras, pantalones, calzado): pesadas al **mismo
  esqueleto `Armature`** con los mismos nombres de hueso, e incluir el morph
  `Body_Feminine`. Nombre del nodo `Wear_<Tipo>_<Nombre>` (p. ej.
  `Wear_Top_Hoodie_Gray`). Al usarse, la app oculta la pieza base que
  reemplaza.
- Calidad por tier (los desbloquea la app): `T1` básico, `T2` mejor material
  y detalles, `T3` premium con emissive. Incluir el tier en el nombre del
  archivo: `acc_cap_red_T1.glb`.

## 10. Entregables

1. `avatar_base.glb`: todo lo de las secciones 3–8.5 (incluye
   `Camera_Portrait`).
1. `portrait_n3.png` … `portrait_p3.png` (§8.5).
2. Una **captura por nivel** (−3 … +3) y de cada variante de cabello y vello
   facial, para revisar.
3. Lista de los nombres reales de nodos, materiales, morphs y clips
   (exportada del validador o de Blender), para comprobar que coinciden con
   este documento.
4. (Opcional) el archivo fuente `.blend`.

## 11. Checklist rápido

- [ ] `.glb` glTF 2.0, ≤ 8 MB, ≤ 20 k triángulos, texturas ≤ 1024.
- [ ] Validador Khronos sin errores.
- [ ] Mira a +Z, origen en los pies, Y arriba.
- [ ] Nombres exactos de mallas (§4), morphs (§5), clips (§7), materiales (§8).
- [ ] Huesos `LeftEye`/`RightEye` presentes; sockets (§3) presentes.
- [ ] Cámara `Camera_Portrait` encuadra cabeza y hombros (§8.5).
- [ ] Idles en loop sin salto, en el lugar, sin parpadeo incluido.
- [ ] Texturas personalizables en escala de grises.
- [ ] Ropa en sus 3–4 estados con la misma silueta.
- [ ] `Body_Feminine` en el cuerpo y en todas las prendas.
