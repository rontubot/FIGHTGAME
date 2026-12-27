# Plan visual: 12 efectos

Investigación hecha el 27/12/2026 sobre Godot 4.7.2, Forward+, con una AMD Radeon integrada (Ryzen 5 PRO 6650U).

## Conclusión

El juego ya tiene una primera versión de 8 de los 12 efectos. Faltan cuatro: dispersión subsuperficial, reflexión planar, cáusticas y luz de borde en los personajes.

La gráfica ya va al límite. A 1280×720 en calidad Alta, cada fotograma cuesta entre 15 y 21 ms de GPU, y para 60 FPS hacen falta 16,6 ms. Por eso cada fase tiene que compensar lo que gasta.

## Qué se ve mal hoy

- **Destellos blancos** en ladrillo, madera y suelo mojado: el relieve es más fino que un píxel y la rugosidad no lo compensa.
- **Moiré** en los contenedores del muelle: las nervaduras se calculan con un seno que no se suaviza con la distancia.
- **El protagonista se pierde** en negro en el callejón, los pasillos y la escalera.
- **La sudadera parece látex** en La Jaula: brilla demasiado para ser tela.
- **Los charcos apenas reflejan** el neón y las farolas.
- **Los conos de luz** del callejón terminan en un borde duro sobre el suelo.

## Los 12 efectos

| # | Efecto | Hoy | Qué haremos |
|---|---|---|---|
| 1 | Ruido procedural | Cada shader repite su propia función de ruido | Una biblioteca común (`.gdshaderinc`) con ruido por capas; suciedad, humedad y desgaste sin repetición visible |
| 2 | Mapa de normales | En superficies y personajes | Atenuarlo con la distancia, añadir detalle fino de cerca y quitar el moiré |
| 3 | Mapa de rugosidad | En superficies y personajes | Subir la rugosidad donde el relieve no cabe en un píxel (elimina destellos); tela mate y piel natural |
| 4 | Oclusión ambiental | SSAO en 5 escenarios, más la de las texturas | Ajustar radio e intensidad por escenario para marcar contactos sin ensuciar |
| 5 | Sombras direccionales suaves | Desenfoque uniforme | Penumbra que crece con la distancia (`light_angular_distance`), solo en la luz principal |
| 6 | Dispersión subsuperficial | No existe | `SSS_STRENGTH` con `sss_mode_skin`, solo en piel; la máscara piel/ropa ya existe |
| 7 | Reflexión planar | No existe (hay SSR y sondas) | Cámara espejada a media resolución para los charcos; allí sustituye al SSR |
| 8 | Cáusticas del agua | No existe | Patrón animado en casco, pilares y muros junto al agua del muelle, y luz ondulante cerca de los charcos |
| 9 | Luz de borde Fresnel | En materiales mojados, no en personajes | Borde suave teñido por la luz del escenario, para separar al luchador del fondo |
| 10 | Niebla volumétrica | En pasillo, muelle y escalera | Añadirla en callejón y Jaula; que las farolas la iluminen y sustituyan a los conos falsos |
| 11 | Resplandor emisivo | Activo en 5 escenarios | Que brillen solo neones, lámparas y fuego, no toda la imagen |
| 12 | Tonos ACES | En 5 escenarios; la sala de práctica usa Filmic | Unificar todos y recalibrar la exposición al final de cada fase |

## Coste medido

Milisegundos de GPU que añade cada efecto a 1280×720. El margen de error ronda 1 ms, así que las diferencias pequeñas no son concluyentes.

| Escenario | Total actual | SSR | SSAO | Niebla | Resplandor | Sombras PCSS | Reflexión planar |
|---|---|---|---|---|---|---|---|
| Callejón | 21,1 | 2,8 | ≈0 | 0,2 | 0,6 | 2,1 | 1,9 |
| Pasillo | 16,5 | 2,0 | 0,2 | 1,2 | 0,7 | 2,1 | 1,3 |
| Muelle | 19,9 | 2,1 | 0,8 | 1,5 | 0,7 | 2,9 | 2,4 |
| Escalera | 17,5 | 2,2 | 1,7 | 1,5 | 0,4 | 2,5 | 1,2 |
| La Jaula | 15,2 | 1,8 | 1,4 | 1,1 | 0,8 | 1,9 | 3,1 |

- **Reflexión planar:** cuesta parecido al SSR y refleja lo que queda fuera de pantalla. Cambiar uno por otro sale casi gratis; usar los dos, no. La medición no incluye el shader del suelo que mostrará el reflejo.
- **Sombras PCSS:** es lo más caro. Se midió en todas las luces con sombra; limitarlo a la principal debería abaratarlo.
- **Sin medir todavía:** dispersión subsuperficial, cáusticas y luz de borde, porque aún no existen. Se medirán al crearlas.

## Fases

Cada fase se ve en el visor mientras se hace y termina con capturas de antes y después, una medición y una parada para que des tu visto bueno.

1. **Superficies** (1, 2, 3) — hecha: biblioteca de ruido, normales y rugosidad. Va primero porque los demás efectos dependen de que las superficies respondan bien a la luz. *Listo cuando* no haya destellos ni moiré al mover la cámara.
2. **Personajes** (6, 9) — hecha: piel, tela y luz de borde. *Listo cuando* el protagonista se distinga del fondo en los cinco escenarios y las heridas se vean igual que ahora.
3. **Luz** (4, 5, 11, 12) — hecha: sombras, oclusión, resplandor y ACES. *Listo cuando* neones y lámparas brillen sin lavar la imagen.
4. **Agua** (7, 8) — hecha: reflejos en charcos y cáusticas en el muelle. *Listo cuando* el neón y los luchadores se reflejen en los charcos.
5. **Atmósfera y rendimiento** (10) — hecha: niebla, niveles de calidad y medición final. *Listo cuando* ningún escenario cueste más que hoy en calidad Alta y Equilibrado se acerque a 60 FPS.

## Resultado de la fase 1 (27/12/2026)

Parpadeo: píxeles que cambian de golpe al avanzar la cámara 2 mm, sumando tres vistas por escenario.

| Escenario | Antes | Después | Cambio | GPU antes | GPU después |
|---|---|---|---|---|---|
| Callejón | 7.087 | 1.384 | −80 % | 18,3 ms | 17,6 ms |
| Pasillo | 5.728 | 149 | −97 % | 15,5 ms | 15,1 ms |
| Muelle | 4.279 | 501 | −88 % | 19,9 ms | 19,4 ms |
| Escalera | 5.176 | 121 | −98 % | 16,3 ms | 16,3 ms |
| La Jaula | 974 | 910 | −7 % | 15,6 ms | 16,1 ms |
| Práctica | 2.398 | 2.362 | −1 % | sin medir | sin medir |

- **Causa principal:** `CLEARCOAT` sobre superficies con relieve. El motor le da un brillo casi de espejo que no se puede filtrar. Ahora solo lo lleva el agua de los charcos.
- **Biblioteca común:** `shaders/lib/surface_common.gdshaderinc` (ruido por capas, normales filtradas, grano fino de cerca y rugosidad sin destellos).
- **La Jaula:** nuevo `shaders/dry_surface.gdshader`, que usa los mapas de rugosidad y oclusión que antes se ignoraban.
- **Texturas:** doce no tenían mipmaps. Todos los mapas ORM hornean ahora la variación de sus normales en la rugosidad.
- **Efecto secundario:** los reflejos de lámparas en suelos secos son más suaves. Los de los charcos llegan en la fase 4.

Izquierda, antes; derecha, después.

![Antes y después](capturas/fase1_superficies.jpg)

## Resultado de la fase 2 (27/12/2026)

Contorno: parte del borde del protagonista que se distingue del fondo en la vista de juego. La cámara varía un poco entre pasadas, así que son cifras orientativas.

| Escenario | Contorno antes | Contorno después | GPU antes | GPU después |
|---|---|---|---|---|
| Callejón | 67 % | 83 % | 16,8 ms | 16,8 ms |
| Pasillo | 67 % | 87 % | 15,1 ms | 14,7 ms |
| Muelle | 39 % | 82 % | 19,4 ms | 19,3 ms |
| Escalera | 74 % | 76 % | 16,1 ms | 16,9 ms |
| La Jaula | 97 % | 96 % | 16,7 ms | 16,9 ms |
| Práctica | 80 % | 98 % | sin medir | sin medir |

- **Tela:** sin barniz; cada pieza (algodón, cuero, calzado, metal) tiene su rugosidad. La lluvia solo moja en callejón, muelle y menú.
- **Piel:** satinada, con luz rojiza filtrada (`BACKLIGHT`). `SSS_STRENGTH` se probó y se descartó: su pasada a pantalla completa costaba de 1 a 2,5 ms.
- **Luz de borde:** `shaders/lib/character_rim.gdshaderinc`. Toma color y dirección de las luces cercanas, solo marca el lado iluminado y baja tanto a plena luz como a oscuras.
- **Heridas:** mismo sistema. El material definitivo se aplica al cargar, no al primer golpe, y conserva los niveles de detalle del modelo.

![Antes y después](capturas/fase2_personajes.jpg)

Izquierda, antes; derecha, después.

## Resultado de la fase 3 (27/12/2026)

![Antes y después](capturas/fase3_luz.jpg)

- **Resplandor:** solo brillan neones, lámparas y fuego. `glow_bloom` pasa de 0,28–0,34 a 0 (0,10 en La Jaula) y el umbral queda en 1.
- **Oclusión:** misma medida de radio, algo más intensa. Ampliar el radio costaba de 1,4 a 2,4 ms y se descartó. Práctica la estrena.
- **Sombras:** penumbra que crece con la distancia solo en la luna del callejón, un foco de La Jaula y el sol de práctica, y solo en calidad Alta. En pasillo, muelles y escaleras costaba unos 1,7 ms, así que llevan sombra suave fija.
- **ACES:** en todos los escenarios. Práctica usa una exposición para los temas oscuros (1,8) y otra para el blanco (0,7).
- **Arreglo de paso:** si se cargaba un escenario en calidad baja, al subir a Alta no volvían el resplandor ni las sombras.

| Escenario | Velo antes → después | Contorno (fase 2 → 3) | GPU antes → después |
|---|---|---|---|
| Callejón | 4,2 → 0,4 | 83 → 96 % | 18,1 → 19,0 ms |
| Pasillo | 1,9 → 0,0 | 87 → 90 % | 16,2 → 16,9 ms |
| Muelles | 2,3 → 0,0 | 82 → 93 % | 21,7 → 21,5 ms |
| Escaleras | 4,9 → 0,3 | 76 → 90 % | 18,1 → 18,3 ms |
| La Jaula | 2,7 → 0,0 | 96 → 97 % | 18,5 → 19,5 ms |

Velo: brillo (0–255) que el resplandor añade a las zonas oscuras. GPU a 1280×720 en Alta; media de dos medidas nuevas y una de referencia, salvo el callejón, donde se descartó una medida atípica de 21,4 ms. El equipo iba ese día unos 2 ms más lento que en la fase 2, así que solo vale comparar dentro de la tabla. El contorno varía algo con la postura.

Parpadeo al mover la cámara: 71 % menos que al principio del plan (78 % tras la fase 1); la diferencia viene sobre todo de la cuadrícula de práctica, ahora más contrastada.

## Resultado de la fase 4 (27/12/2026)

![Antes y después](capturas/fase4_agua.jpg)

- **Reflexión planar** (`scripts/stage/PlanarReflection.gd`): una cámara espejada a media resolución dibuja lo que se ve en los charcos del callejón y del muelle. Refleja neón, lámparas, objetos y luchadores, también lo que queda fuera de pantalla. En esos dos escenarios sustituye al SSR.
- **Asfalto húmedo:** muestra el mismo reflejo, estirado y borroso según su rugosidad. El mar también lo usa, deformado por el oleaje.
- **Brillo exagerado a propósito:** `planar_gain` vale 3,2; con el valor físico las siluetas apenas se leían de noche.
- **Cáusticas** (`shaders/lib/caustics.gdshaderinc`): luz ondulante en el casco y los pilotes del muelle, y más tenue al pie de los muros y contenedores que tienen un charco delante.
- **Cuándo se activa:** el espejo, solo en calidad Alta, en escritorio y cerca de los charcos; en el barco se apaga. Las cáusticas, en Alta y Equilibrado.

| Escenario | GPU en Alta, antes → después | GPU en Equilibrado, antes → después |
|---|---|---|
| Callejón | 18,8 → 16,9 ms | 12,3 → 12,2 ms |
| Muelle | 18,9 → 18,3 ms | 14,0 → 13,9 ms |

A 1280×720, media de dos medidas alternas; «después» incluye la cámara espejada. El margen de error ronda 1 ms. Parpadeo al mover la cámara: 75 % menos que al principio del plan (71 % tras la fase 3).

Límites conocidos: el reflejo del mar se calcula a la altura del muelle, no a la del agua, y la lluvia no se refleja. El callejón del menú principal conserva el SSR.

## Resultado de la fase 5 (27/12/2026)

![Antes y después de la fase 5](capturas/fase5_niebla.jpg)

- **Niebla volumétrica** añadida al callejón y a La Jaula; ya están los cinco escenarios.
- **Haces de lámpara** (`scripts/stage/FogBeam.gd`): focos estrechos que solo iluminan la niebla. Están en las farolas del callejón y del muelle y en los focos de La Jaula. En pasillo y escalera, cada lámpara tiene un halo de polvo.
- **Conos falsos:** en Alta los sustituye la niebla. En las demás calidades y en web se conservan, con el corte duro contra el suelo corregido.
- **Para pagar la niebla:** rejilla de 48 celdas en vez de 64 y oclusión en modo rápido. En La Jaula se quitaron la oclusión en pantalla (2,6 ms; en las capturas comparadas no se apreciaba) y la penumbra variable (1 ms).

![Juego original y resultado final](capturas/plan_completo.jpg)

Arriba, el juego original (izquierda) y el resultado de las cinco fases (derecha), en calidad Alta.

### Niveles de calidad

| Efecto | Rendimiento | Equilibrado | Alta |
|---|---|---|---|
| Superficies, piel, tela, luz de borde, ACES | Sí | Sí | Sí |
| Cáusticas | No | Sí | Sí |
| Oclusión en pantalla | No | Sí, salvo La Jaula | Sí, salvo La Jaula |
| Resplandor, SSR (pasillo y escalera), reflexión planar, niebla, penumbra | No | No | Sí |
| Resolución 3D | 85 % | 100 % | 100 % |

### Medición final

GPU a 1280×720, juego original (commit `66c711b`) → ahora. Media de dos medidas alternas, salvo Rendimiento (una). El margen de error ronda 1 ms; 60 FPS son 16,6 ms.

| Escenario | Alta | Equilibrado | Rendimiento |
|---|---|---|---|
| Callejón | 19,1 → 17,8 | 13,9 → 14,5 | 9,1 → 8,5 |
| Pasillo | 16,1 → 14,6 | 11,2 → 11,5 | 5,6 → 5,8 |
| Muelle | 21,4 → 18,9 | 14,1 → 14,7 | 9,8 → 9,8 |
| Escalera | 17,0 → 16,2 | 11,8 → 12,0 | 4,1 → 4,3 |
| La Jaula | 15,5 → 15,5 | 14,8 → 13,4 | 9,8 → 9,5 |

- Ningún escenario cuesta más que antes en Alta. Callejón y muelle siguen por encima de 16,6 ms, así que en este equipo no llegan a 60 FPS en Alta.
- En Equilibrado los cinco quedan por debajo de 16,6 ms.
- La Jaula en Alta se midió cargándola directamente. Al llegar desde la escalera cuesta 1–2 ms más durante unos segundos; el juego original también lo hacía.
- Parpadeo al mover la cámara: 76 % menos que al principio del plan.

## Límites

- **Versión web:** usa otro renderizador (Compatibility). No admite SSR, niebla volumétrica ni sombras PCSS. Allí conservará las volutas de niebla y las sombras actuales, y recibirá las mejoras de los shaders.
- **Calidad:** los efectos caros van solo en Alta. Equilibrado y Rendimiento cambian menos de 1 ms, salvo La Jaula, que mejora.
- `ARCHITECTURE.md` ya refleja el renderizador y los niveles de calidad reales.

## Ver los cambios en vivo

```powershell
& "$env:USERPROFILE\Downloads\Godot_v4.7.2-stable_win64.exe" --path . res://tools/visual_lab/VisualLab.tscn
```

- Los shaders guardados aparecen en menos de un segundo, sin cerrar el juego.
- `tools/visual_lab/live.json` cambia escenario, cámara y ajustes de ambiente al guardarlo.
- Si cambia un script o una escena, el visor se reinicia solo.
- **F2** pasa de escenario, **F4** oculta el panel, **Esc** libera el ratón.

El visor no se incluye en el juego exportado ni modifica la configuración guardada.

## Fuentes

Documentación oficial de Godot 4.7:
[shaders espaciales](https://docs.godotengine.org/en/4.7/tutorials/shaders/shader_reference/spatial_shader.html) ·
[luces y sombras](https://docs.godotengine.org/en/4.7/tutorials/3d/lights_and_shadows.html) ·
[ambiente y posprocesado](https://docs.godotengine.org/en/4.7/tutorials/3d/environment_and_post_processing.html) ·
[niebla volumétrica](https://docs.godotengine.org/en/4.7/tutorials/3d/volumetric_fog.html)
