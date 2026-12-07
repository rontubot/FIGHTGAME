# Guía Rápida de Integración de Personajes 3D Realistas (`.glb`)

La arquitectura del juego está 100% desacoplada del modelo 3D. Cuando tengas tus modelos humanos realistas (Blender / MakeHuman / Mixamo), intégralos en menos de 5 minutos sin tocar el combate:

## 1. Requisitos del Modelo 3D (`.glb`)
- **Formato:** `glTF Binary (.glb)` con materiales PBR embebidos (Albedo, Normal, Roughness).
- **Escala:** `1 unidad = 1 metro` (altura aprox. `1.78m`), pies apoyados en `Y = 0.0`, mirando hacia **`-Z`** (o girar `+180°` en Y dentro de `VisualRoot`).
- **Poligonaje recomendado (gama media):** `15,000 – 25,000` triángulos por personaje, texturas `1024×1024` o `2048×2048`.
- **Acabado de lluvia:** activa `Clearcoat = 0.35–0.45` y reduce `Roughness` (`0.28–0.40`) en chaquetas y hombros para capturar los reflejos del neón verde y la farola.
- **Esqueleto estándar:** Rig humanoide estándar (**Mixamo**, **Rigify Humanoid** o **MakeHuman**).

## 2. Retargeting Nativo en Godot 4
1. Coloca tu `.glb` en `res://assets/characters/` (p. ej. `protagonist.glb`, `thug_brawler.glb`).
2. Haz doble clic en el `.glb` en el FileSystem de Godot → pestaña **Importar / Avanzado**.
3. Selecciona `Skeleton3D` → **Retarget → Bone Map** → crea un `BoneMap` con perfil **`SkeletonProfileHumanoid`**. Godot mapeará automáticamente todos los huesos estándar para compartir animaciones entre protagonista, NPCs y futuros mods UGC.

## 3. Conectar al Combat System en `Player.tscn` o `EnemyBase.tscn`
1. Abre `scenes/actors/Player.tscn` (o `EnemyBase.tscn`).
2. Arrastra tu `.glb` como hijo de **`VisualRoot`** y oculta o elimina `StickmanAnimator`.
3. Añade **`BoneAttachment3D`** a los huesos `LeftHand`, `RightHand`, `LeftFoot`, `RightFoot` y coloca un `Marker3D` dentro de cada uno nombrado exactamente:
   - `hand_l`
   - `hand_r`
   - `weapon_socket` (en `RightHand`)
   - `foot_l` / `foot_r`
   > `FighterBase._cache_sockets()` detecta estos `Marker3D` automáticamente para calcular los hitboxes exactos y el punto real 3D de cada impacto (`impact_world_pos`).
4. Conecta tu **`AnimationTree`** (StateMachine) y **`PhysicalBoneSimulator3D`** (opcional para ragdoll/reacciones físicas) asignando sus rutas en los campos exportados del nodo raíz `Player` / `EnemyBase`:
   - `animation_tree_path`
   - `physical_bone_simulator_path`

## 4. Estados de Animación esperados por el Moveset
El sistema envía automáticamente `travel(animation_state)` al `AnimationTree`:
- Boxeo base: `boxing_jab_l`, `boxing_cross_r`, `boxing_hook_l`, `boxing_body_hook_l`, `boxing_body_hook_r`, `boxing_overhand_r`, `boxing_uppercut_l`, `boxing_uppercut_r`, `npc_chest_shove`.
- Locomoción 2D: parámetro `parameters/locomotion/blend_position` (`Vector2`).
- Postura: parámetro `parameters/stance/transition_request` (`"standing"` / `"crouched"`).
