# Encargo: que `avatar_female.glb` tenga la misma calidad que `avatar_male.glb`

En la app (Flutter + flutter_scene) el modelo masculino se ve bien y el
femenino se ve mal. Se compararon los dos GLB y la diferencia está en **cómo
están hechos los materiales y las texturas**, no en el motor. El objetivo es
rehacer el femenino **con el mismo método que el masculino**.

## Lo que tiene el masculino (referencia de calidad)

- **1 malla**, ~18,500 triángulos, esqueleto de 23 huesos.
- **Una sola textura pintada** (`texture_diffuse`, PNG) compartida por todos
  los materiales (piel, cabello, playera, short, tenis), más
  `texture_normal` y una textura combinada metal/rugosidad
  (`texture_metallic-texture_roughness`).
- `baseColorFactor` en blanco (1,1,1): todo el color viene de la textura.
- Ojos y cara **pintados en la textura** (no geometría separada).
- Pesa 3.7 MB.

## Lo que tiene el femenino (por qué se ve mal)

1. **La piel usa la textura equivocada.** `Mat_Skin` usa
   `Budgetfy_Monochrome` (una textura gris genérica, compartida con cabello,
   playera y short) **teñida** con un color plano (0.565, 0.254, 0.112). Por
   eso la cara se ve oscura, plana y con manchas grises en mejillas, barbilla
   y bajo el ojo derecho.
   - La cara pintada original (piel, rubor, labios, sombreado) **sí está** en
     la textura `diffuse_retouch`, y las UV de la cara coinciden con ella,
     pero en el GLB solo la usa `Mat_Shoes`.
2. **Una tira de geometría de piel suelta** cuelga del lado izquierdo de la
   cara, bajo la mandíbula (parte de la malla de `Mat_Skin`).
3. **Ojos de 3 capas casi pegadas:** iris a 0.4 mm sobre el blanco y pupila a
   0.1 mm sobre el iris. En GPUs de celular se pelean por el mismo píxel
   (z-fighting) y se ven sucios.
4. 8 mallas y 11 materiales con colores planos, sin texturas de normal ni
   rugosidad en la piel.

## Qué hacer

- **Hornear (bake) una textura de color única** para todo el personaje, como
  el masculino, partiendo de `diffuse_retouch` / el arte original: piel con
  su rubor y labios, cabello, ropa y tenis en la misma textura.
  `baseColorFactor` en blanco.
- **Agregar normal map y metal/rugosidad** como el masculino (metal 0,
  rugosidad ~0.6–0.8 en piel y ropa).
- **Ojos pintados en la textura** (como el masculino). Si se prefiere
  conservar geometría de ojos, separar las capas **al menos 1 mm**.
- **Eliminar la tira de piel suelta** del lado izquierdo de la cara.
- Unir en **una sola malla** si es posible.
- **Parpadeo: opcional.** Si conservar los morphs (`Blink_L`, `Blink_R`,
  `Smile`, etc.) complica que se vea bien, se pueden quitar: la prioridad es
  que se vea igual de bien que el masculino.

## Lo que NO debe cambiar (la app depende de esto)

- Nombre del archivo: `avatar_female.glb`.
- Esqueleto: mismos 23 huesos con los **mismos nombres** (`Head`, `Neck`,
  `LeftEye`, `RightEye`, etc.) y la misma pose de reposo.
- Animación **`Idle_Neutral`** (mismo nombre, en loop).
- Nodo de cámara **`Camera_Portrait`** (mismo nombre y posición aproximada,
  apuntando a la cara).
- Escala real (~1.7 m de alto), pies en Y = 0, mirando hacia +Z, Y arriba.

## Exportación

- glTF 2.0 binario (`.glb`), texturas **embebidas** en PNG o JPG, máximo
  2048×2048.
- Transformaciones aplicadas; máximo 4 influencias de hueso por vértice,
  pesos normalizados.
- Triángulos en el mismo orden que el masculino (~18–20 mil).
- Revisar en Blender (vista frontal, luz de estudio) que se vea a la par del
  masculino antes de entregar.
