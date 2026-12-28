# ARCHITECTURE.md — Project Alleyway (Modular 3D Brawler / Beat 'em Up)

> **Motor Objetivo:** Godot 4.3+ (GDScript con tipado estático estricto)  
> **Perfil de Renderizado:** `Forward+` en escritorio y `Compatibility` (WebGL2) en web. Los efectos caros (niebla volumétrica, reflexión planar, SSR, resplandor, penumbra) solo se activan en calidad Alta; Equilibrado queda por debajo de 16,6 ms de GPU a 1280×720 en la gráfica integrada de referencia. Detalle y mediciones en `docs/PLAN_VISUAL.md`.  
> **Filosofía:** 100% Data-Driven & UGC-Ready. Ninguna regla de combate depende de un modelo 3D, esqueleto ni animación concreta.

---

## 1. Estructura de Carpetas del Proyecto

```text
res://
├── project.godot                     # Configuración global, Input Map, Autoloads, Capas de Física
├── ARCHITECTURE.md                   # Este documento (contrato técnico entre Código y Arte 3D)
├── data/                             # Datos externos JSON (100% editables para UGC / Modding)
│   ├── movesets/
│   │   ├── protagonist_unarmed.json  # Moveset base del protagonista (Light, Heavy, Counters, Takedown)
│   │   └── weapon_lead_pipe.json     # Moveset temporal de arma contundente (env_weapon)
│   └── stages/
│       └── stage_01_alley.json       # Definición de fases y oleadas del Stage 1 ("El Callejón")
├── docs/
│   └── UGC_MODDING_GUIDE.md          # Guía rápida para crear personajes, armas y stages personalizados
├── resources/                        # Custom Resources (.tres) de estadísticas base
│   ├── stats_player_default.tres
│   ├── stats_enemy_brawler.tres
│   ├── stats_enemy_rusher.tres
│   └── stats_enemy_heavy.tres
├── scenes/
│   ├── actors/
│   │   ├── Player.tscn               # Protagonista modular (Greybox + Rig de Sensores + Cámara)
│   │   └── EnemyBase.tscn            # Base de enemigo parametrizable por arquetipo
│   ├── props/
│   │   ├── ThrowableProp.tscn        # Objeto arrojadizo/pateable con RigidBody3D (env_throwable)
│   │   └── WeaponPickup.tscn         # Arma recogible con durabilidad y moveset (env_weapon)
│   └── stages/
│       └── alley_stage_01.tscn       # Vertical Slice jugable (Greybox completo del Callejón)
└── scripts/
    ├── autoload/
    │   ├── DataLoader.gd             # Carga JSON -> MovesetResource / StageWaveResource (soporta user:// para UGC)
    │   └── CombatDirector.gd         # Gestor de Attack Tokens y posicionamiento radial para 8-9 enemigos
    ├── combat/
    │   ├── CombatEnums.gd            # Enums globales (alturas, direcciones, posturas, estados, maniobras)
    │   ├── AttackData.gd             # Resource de ataque individual (daño, postura, ventana de impacto)
    │   ├── MovesetResource.gd        # Resource de árbol de combos, counters y takedowns
    │   ├── CharacterStatsResource.gd # Resource de atributos (HP, Estructura, Peso, Velocidad)
    │   ├── CombatComponent.gd        # Combate fluido, cancelación, soft-lock magnético y remates
    │   ├── AdaptiveDodgeComponent.gd # Esquive contextual por 4 RayCast3D + postura + ventana de contraataque
    │   └── EnvironmentInteractionComponent.gd # Interacción con env_wall, env_ledge, env_low_obstacle, throwables y armas
    ├── actors/
    │   ├── FighterBase.gd            # CharacterBody3D base que orquesta componentes y sockets 3D
    │   ├── PlayerController.gd       # Input del jugador, control de cámara SpringArm3D y comandos de combate
    │   └── EnemyAIController.gd      # IA gobernada por CombatDirector (Tokens, anillo radial, búsqueda de props)
    ├── props/
    │   ├── ThrowableProp.gd          # Lógica de impacto, lanzamiento y patada de objetos RigidBody3D
    │   └── WeaponProp.gd             # Arma del escenario que entrega MovesetResource temporal y durabilidad
    ├── stage/
    │   ├── StageWaveResource.gd      # Resource de configuración de fases y oleadas de un stage
    │   ├── StageFlowManager.gd       # Máquina de estados reutilizable de 4 fases (Exploración -> Cierre)
    │   ├── StageIntro.gd             # Entrada de todos los escenarios: cámara quieta, el jugador entra por la derecha desde detrás de ella y la cámara pasa a su espalda (sin control hasta que termina)
    │   ├── EnemySpawner.gd           # Punto de aparición parametrizable por arquetipo
    │   ├── SurvivalStageManager.gd   # La Jaula: entrada de rivales sin final, presión por tiempo, jefes y récord (reglas en stage_05_cage.json)
    │   ├── CageAtmosphereBuilder.gd  # La Jaula: octógono, portones con túnel, gradas y luces
    │   ├── TutorialStageManager.gd   # La Plaza (tutorial): guion de lecciones; congela con `paused` y espera la tecla que enseña. Cada tecla (y su aviso) está cerrada hasta su lección: `takedown_locked`, `input_gate`. Rivales con `set_scripted_pursuit`
    │   ├── PlazaAtmosphereBuilder.gd # La Plaza: monumento, mercadillo, farolas y bocacalles por donde entran los rivales
    │   ├── ArenaCrowd.gd             # Público: cuerpos (MultiMesh) y sonido movidos por una emoción compartida
    │   └── StageTriggerZone.gd       # Area3D detonante de fases / encuentros
    └── ui/
        ├── BootLoadingScreen.gd      # Arranque: neón 3D con fallos y chispas mientras carga el menú. `assets/ui/boot_splash.png` es su captura apagada
        └── CombatHUD.gd              # HUD de juego y telemetría de combate (HP, Postura, Tokens, Esquive)
```

---

## 2. Capas de Física 3D (`3d_physics`)

| Capa | Bitmask | Nombre | Uso |
| :--- | :--- | :--- | :--- |
| **1** | `1` | `World` | Suelo, paredes (`env_wall`), barandas (`env_ledge`), obstáculos (`env_low_obstacle`). |
| **2** | `2` | `Player` | Cuerpo físico del jugador (`CharacterBody3D`). |
| **3** | `4` | `Enemy` | Cuerpos físicos de enemigos (`CharacterBody3D`). |
| **4** | `8` | `Props` | Objetos arrojadizos (`RigidBody3D`) y armas recogibles (`Area3D`/`RigidBody3D`). |
| **5** | `16` | `CombatSensors` | Sensores auxiliares de combate / detección de entorno. |
| **6** | `32` | `Triggers` | Volúmenes `Area3D` de flujo de escenario (`StageTriggerZone`, zonas de caída de `env_ledge`). |

---

## 3. Contrato de Nodos para Artista 3D y Programador de Personajes

Cuando el artista 3D reemplace los meshes Greybox en `Player.tscn` o `EnemyBase.tscn`, **NO debe modificar ni borrar los nodos de lógica**. Solo debe reemplazar el contenido dentro de `VisualRoot` respetando esta jerarquía exacta:

```text
FighterBase (CharacterBody3D)              <-- PlayerController.gd o EnemyAIController.gd
├── CollisionShape3D                       <-- Cápsula estándar (radio ~0.38m, altura ~1.8m, Y = 0.9m)
├── VisualRoot (Node3D)                    <-- ROTA hacia el objetivo (orientado a -Z en Godot)
│   ├── CharacterModel (Scene .glb/.gltf)  <-- [ARTE 3D] Importación del personaje definitivo
│   │   ├── Skeleton3D                     <-- [ARTE 3D] Esqueleto humanoide estándar
│   │   │   ├── PhysicalBoneSimulator3D    <-- [ARTE 3D] (Opcional Godot 4.3+) Para ragdoll parcial / impactos / wall-slam
│   │   │   ├── BoneAttachment3D (Hand_R)  <-- [ARTE 3D] Adjuntar Marker3D "hand_r" y "weapon_socket"
│   │   │   ├── BoneAttachment3D (Hand_L)  <-- [ARTE 3D] Adjuntar Marker3D "hand_l"
│   │   │   ├── BoneAttachment3D (Foot_R)  <-- [ARTE 3D] Adjuntar Marker3D "foot_r"
│   │   │   └── BoneAttachment3D (Foot_L)  <-- [ARTE 3D] Adjuntar Marker3D "foot_l"
│   │   └── AnimationPlayer                <-- Clips de animación con nombres de `animation_state` en JSON
│   ├── AnimationTree                      <-- [ARTE 3D / TECH ART] StateMachine + BlendSpace2D conectados a FighterBase
│   └── CombatSockets (Node3D)             <-- [GREYBOX ACTUAL] Marcadores activos hasta migrar a BoneAttachment3D
│       ├── hand_r (Marker3D)              <-- Origen de hitbox de puño derecho
│       ├── hand_l (Marker3D)              <-- Origen de hitbox de puño izquierdo
│       ├── foot_r (Marker3D)              <-- Origen de hitbox de patada derecha
│       ├── foot_l (Marker3D)              <-- Origen de hitbox de patada izquierda
│       └── weapon_socket (Marker3D)       <-- Punto de anclaje visual del arma recogida (`env_weapon`)
├── DodgeSensors (Node3D)                  <-- [CRÍTICO] 4 RayCast3D del AdaptiveDodgeComponent (Layer 1: World)
│   ├── RayLeft (RayCast3D)                <-- Posición Y=1.0, target_position = (-1.35, 0, 0)
│   ├── RayRight (RayCast3D)               <-- Posición Y=1.0, target_position = (1.35, 0, 0)
│   ├── RayBack (RayCast3D)                <-- Posición Y=1.0, target_position = (0, 0, 1.5)
│   └── RayDown (RayCast3D)                <-- Posición Y=0.3, target_position = (0, -1.6, 0) (detecta suelo/borde)
├── Components (Node)
│   ├── CombatComponent (Node)
│   ├── AdaptiveDodgeComponent (Node)
│   └── EnvironmentInteractionComponent (Node)
└── CameraPivot (Node3D)                   <-- Solo en Player.tscn
    └── SpringArm3D                        <-- Controlado por PlayerController y StageFlowManager
        └── Camera3D
```

### 3.1. Integración de `AnimationTree` (Parámetros Esperados)
Cuando el artista conecte un `AnimationTree` a `FighterBase.animation_tree_path`, el sistema alimenta automáticamente los siguientes parámetros (comprobando su existencia antes de escribirlos, para evitar errores si faltan animaciones):
- `parameters/locomotion/blend_position` (`Vector2`): velocidad relativa `(strafe, forward)` normalizada `[-1, 1]`.
- `parameters/stance/transition_request` (`String`): `"standing"` o `"crouched"`.
- `parameters/playback` (`AnimationNodeStateMachinePlayback`): recibe `travel(attack_data.animation_state)` (ej. `"light_jab_r"`, `"heavy_haymaker"`, `"dodge_slip_left"`, `"dodge_duck"`, `"counter_hook_r"`, `"takedown_finisher"`, `"wall_slam"`).

### 3.2. Integración de `PhysicalBoneSimulator3D` (Godot 4.3+)
`AdaptiveDodgeComponent` y `FighterBase` exponen un enlace opcional `physical_bone_simulator_path: NodePath`:
- En impactos pesados, `env_wall` slams o `DEAD`, `FighterBase.trigger_physical_hit_reaction(impulse, bone_names)` activa simulación física parcial (`physical_bones_start_simulation(bone_names)`) durante unos milisegundos o completa al morir, sin romper el `CharacterBody3D`.
- Durante esquives extremos (`DUCK` / `SLIP`), puede habilitar simulación secundaria en accesorios/ropa o capa superior.

---

### 3.3. Capa física del movimiento (sin clips de animación)
Las poses procedurales solo expresan la **intención**; el movimiento final sale de estas piezas:

| Pieza | Dónde | Ajuste principal |
|---|---|---|
| Inercia de carrera, frenada y giro | `FighterBase.drive_planar()` / `turn_visual_to_yaw()` | `DRIVE_MAX_ACCEL`, `DRIVE_MAX_BRAKE`, `TURN_MAX_SPEED` |
| Zancada al andar y correr (talón → planta → punta) | `ProceduralStickmanAnimator._compute_gait_stride()` / `_update_foot_planner()` | largo de paso, `strike_pitch`, `toe_pitch`; el esqueleto rueda sobre la punta real en `HumanoidSkeletonDriver._compute_grounded_foot_target()` |
| Pasos de equilibrio (pies clavados al suelo) | `ProceduralStickmanAnimator._update_balance_steps()` | `_discrete_step_lead()` |
| Base de golpeo a mano limpia (paso adelante y peso detrás del puño) | `ProceduralStickmanAnimator._update_strike_lunge()` | `_strike_lunge_w`, apoyos en `_rest_foot_local()` |
| Braceo cruzado con las piernas | `ProceduralStickmanAnimator._get_arm_swing_phase()` | adelanta la orden lo que tardan en responder el hombro y el esqueleto |
| Límites anatómicos del esqueleto final (recorrido y velocidad) | `HumanoidSkeletonDriver._enforce_skeleton_anatomy()` | `SPINE_ROM`, `NECK_ROM`, `ELBOW_MAX_FLEX`, `SHOULDER_ROLL_*`, `BONE_MAX_SPEED` |
| Reacción por articulación al punto de impacto | `BodyImpactDynamics` | tabla de `inertia`, `freq`, `zeta`, `limit` (menos inercia = más reacción) |
| Mano/pie dirigidos al cuerpo real | `CombatComponent._begin_strike_reach()` → `HumanoidSkeletonDriver` | la trayectoria se bloquea al 55 % |
| Distancia propia de cada golpe | `CombatComponent._get_bare_strike_distance()` | jab 1,02 m, directo 0,95 m, ganchos y uppercuts 0,84 m |
| Extensión máxima del brazo al impactar | `max_ext` en `_begin_strike_reach()` → `HumanoidSkeletonDriver._reach_max_ext` | recto 0,985, volado 0,95, gancho 0,86, uppercut 0,84 |
| Mano del golpe anterior al encadenar | `HumanoidSkeletonDriver.hand_over_strike_reach()` / `_apply_reach_tails()` | `REACH_TAIL_TIME` (0,20 s): vuelve a la guardia mientras se carga el siguiente |
| Banco de pruebas de movimiento | `tools/motion_lab/MotionLab.tscn` | tiras de imagen y métricas; `--hits=0/3` (acierto) y `--evade=duck` (esquivas) |
| Caída y levantada | `HumanoidSkeletonDriver.begin_living_fall()` / `end_living_fall()` | ragdoll también con el luchador vivo |
| Modelo 3D de cada enemigo y jefe | `CharacterStatsResource.model_scenes` (fichas `resources/stats_enemy_*.tres`) → `HumanoidSkeletonDriver._pick_model_from_stats()` | varios modelos = se alternan; GLB en `models/enemies/`, generados desde los FBX de Mixamo con `models/_originales_mixamo/convertir.gd` |
| Choque entre cuerpos | `FighterBase._exchange_body_momentum()` | velocidad mínima de cierre 1,2 m/s |

Reglas: un único `move_and_slide()` por tick (el del controlador), y la velocidad horizontal se cambia siempre con `drive_planar()`, nunca eje por eje.

## 4. Contrato de Entorno Modular (Grupos y Metadata)

Cualquier diseñador de niveles o creador de contenido UGC puede construir un escenario nuevo colocando piezas estáticas o físicas en estos **Grupos de Godot**:

| Grupo | Tipo de Nodo Recomendado | Metadata Opcional | Comportamiento Automático |
| :--- | :--- | :--- | :--- |
| `env_wall` | `StaticBody3D` (Layer 1) | `env_damage_bonus` (`float`, def `10.0`)<br>`env_structure_bonus` (`float`, def `25.0`) | Si un personaje golpeado/empujado impacta contra este nodo, recibe daño extra de HP/Postura y queda aturdido (`WALL_SLAMMED`). Además bloquea los `RayCast3D` laterales del esquive adaptativo (forzando `DUCK` o `STEP_BACK`). |
| `env_ledge` | `Area3D` o `StaticBody3D` (Layer 1/6) | `env_ledge_drop_force` (`float`, def `9.0`)<br>`env_ledge_direction` (`Vector3`) | Permite empujar o lanzar enemigos aturdidos por encima del borde/baranda (`Interact` o Heavy cerca del borde). |
| `env_low_obstacle` | `StaticBody3D` (Layer 1) | `env_vault_height` (`float`, def `1.0`)<br>`env_structure_bonus` (`float`, def `20.0`) | El jugador puede deslizarse por encima (`Vault` con `Interact`/`Dodge` frente al obstáculo). Estampar a un enemigo contra él añade daño de postura. |
| `env_throwable` | `RigidBody3D` (Layer 4, script `ThrowableProp.gd`) | `throw_damage` (`float`, def `18.0`)<br>`throw_structure_damage` (`float`, def `30.0`) | Botellas, ladrillos, sillas. El jugador puede patearlos/arrojarlos (`E`) hacia el objetivo con soft-lock. Los enemigos sin token de `CombatDirector` pueden ir a buscarlos para arrojarlos. |
| `env_weapon` | `Area3D` / `RigidBody3D` (Layer 4, script `WeaponProp.gd`) | `weapon_moveset_path` (`String`)<br>`weapon_durability` (`int`, def `6`) | Tubos, bates. Al recogerlo (`E`), reemplaza temporalmente el `MovesetResource` de `CombatComponent`. Al agotarse la durabilidad, el arma se rompe y restaura el moveset desarmado. |

---

## 5. Flujo de Señales de los 4 Pilares de Combate

```text
[Atacante: CombatComponent]
   │ 1. Inicia ataque (STARTUP) -> evalúa Soft-Lock magnético
   │ 2. Entra en `impact_window` -> emite `incoming_attack_telegraphed(attacker, AttackData)`
   ▼
[Defensor: AdaptiveDodgeComponent]
   │ 3. Registra amenaza entrante (height, direction, expires_at)
   │ 4. Jugador pulsa Dodge -> consulta 4 RayCast3D + Stance (STANDING/CROUCHED)
   │ 5. Elige maniobra dinámica: SLIP_LEFT / SLIP_RIGHT / DUCK / STEP_BACK
   │ 6. Si evade dentro de ventana -> abre Counter Window en ese flanco
   ▼
[Defensor: CombatComponent]
   │ 7. Siguiente Light/Heavy ejecuta CounterAttack del MovesetResource
   │ 8. Aplica daño de HP + Postura -> si knockback golpea `env_wall`, EnvironmentInteractionComponent suma daño
   │ 9. Si `current_structure <= 0` -> enemigo entra en `STRUCTURE_BROKEN` (habilita Takedown `F`)
   ▼
[Autoload: CombatDirector]
   └─ Gestiona pool de 2-3 Attack Tokens entre 8-9 enemigos + anillo radial + búsqueda de `env_throwable`
```

---

## 6. Controles por Defecto (Testing Inmediato en Greybox)

- **WASD / Flechas:** Movimiento relativo a cámara + dirección de Soft-Lock.
- **Mouse:** Rotar cámara (`Escape` libera el cursor / clic izquierdo lo captura en ventana).
- **Clic Izquierdo / `J`:** Ataque Ligero (cadena de combos, cancelable a Esquive/Guardia; ejecuta Contraataque si se pulsa tras esquive perfecto).
- **Clic Derecho / `K`:** Ataque Pesado (rompe guardia, gran daño de postura y empuje contra `env_wall` / `env_ledge`).
- **Espacio / Shift:** Esquive Adaptativo (evalúa sensores `RayCast3D`, postura y amenaza entrante).
- **`Q` / `L`:** Guardia / Bloqueo (mientras se mantiene pulsado).
- **`E`:** Interactuar con Entorno (recoger `env_weapon`, arrojar/patear `env_throwable`, hacer `Vault` sobre `env_low_obstacle` o lanzar enemigo por `env_ledge`).
- **`F`:** Remate (`Takedown`) sobre un enemigo cercano con postura rota (`STRUCTURE_BROKEN`).

## Muelle (escenario 3): entorno y cierres

- `DocksAtmosphereBuilder.gd` monta el recorrido jugable y sus colisiones. Al final une las cajas quietas por material (`MeshMerge.gd`); quedan sueltas las cajas rompibles, las puertas y los suelos que reflejan.
- `HarborBackdrop.gd` es todo lo que se ve fuera del recorrido: ciudad, puente, muelles vecinos, faro, boyas y ocho barcos en un circuito cerrado (nunca aparecen ni desaparecen). No tiene colisiones ni luces propias. `harbor_backdrop.gdshader` le da texturas, relieve, óxido, humedad y cáusticas; recibe la luna y las lámparas cercanas, y calcula las farolas lejanas y la bruma.
- `HarborMesh.gd` junta cajas, cilindros y cascos en una sola malla por sector; las luces lejanas van en `MultiMesh` (`harbor_light.gdshader`), cada una con su reflejo en el agua.
- Reflejos: hay dos `PlanarReflection`, uno al nivel del muelle y otro al del mar para cuando se está en el barco. Sus zonas no se solapan, así que solo trabaja uno a la vez. Solo en calidad Alta.
- Los enseres (`DocksDressing`) proyectan sombra con cajas sencillas (`ShadowProxies`); las mallas de detalle no, porque bajaban mucho los FPS.
- Web: el mismo shader se compila con `FLAT_LIGHT` y el fondo va en su propia capa, fuera de las lámparas. Sin eso, cada luz con sombra repinta la ciudad y se pierden las ventanas.
- Edificios: `_build_city` reúne primero todos los volúmenes (`_towers`) y luego los construye con `HarborMesh.tower`. Cada columna de fachada guarda en `CUSTOM0.zw` hasta qué altura le tapan los vecinos la luna y el cielo. Pisos, pilastras, balcones y huecos de ventana, con su sombra, salen del shader. La dirección de la luna está en dos sitios que deben coincidir: `_tower_shade` y `harbor_backdrop.gdshader`.
- La elipse de la orilla está en dos sitios que deben coincidir: `HarborBackdrop.SHORE_*` y `shaders/lib/harbor_shore.gdshaderinc`.
- `DocksDressing.gd` pone barandas, vallas, verja de entrada, proa y enseres. Sus obstáculos usan `env_wall`: con `env_low_obstacle` el juego los cambiaría por cajas rompibles.
- Cierres: `_add_invisible_boundary` lleva cada pared desde el fondo del agua (`SEAL_BOTTOM`) hasta el techo (`SEAL_TOP`). Quien caiga al agua vuelve al recorrido (`_rescue_from_water`), tanto el jugador como los rivales.

## Línea gráfica de los menús: neón

Menú principal, selector de escenarios, opciones, pausa/resultados y pantalla de carga comparten las piezas de `scripts/ui/neon/`:

- **`NeonText`**: texto de tubo de un trazo. Las letras salen de un atlas de distancias (`assets/ui/neon/neon_letras.png` + `data/ui/neon_letras.json`) que genera `models/_originales_mixamo/hornear_letras_neon.gd`; el brillo lo pone `shaders/ui_neon_text.gdshader`. Si un nombre tiene un símbolo sin letra de tubo, se escribe entero con la letra normal.
- **`NeonFrame`**: tubo alrededor de un panel (`shaders/ui_neon_frame.gdshader`). `NeonUI.panel()` devuelve el panel ya montado.
- **`NeonButton`**: un `Button` normal (`text`, `disabled`, `pressed`) dibujado en neón.
- **`NeonUI`**: colores, barras, deslizadores y epígrafes. Los párrafos van en letra normal para que se lean bien.

Regla: lo no elegido es vidrio apagado y lo elegido se enciende; nunca hay dos opciones encendidas en la misma lista. Cada escenario tiene su color (`MainMenu._accent_for`) y su foto (`assets/ui/stages/<nombre de la escena>.jpg`), que usan el selector y la pantalla de carga.

## Voces de los luchadores

Cada `FighterBase` lleva una boca (`scripts/audio/FighterVoice.gd`) y todo pasa por `speak(tipo, volumen)`: un solo sonido a la vez, con prioridad de los quejidos sobre las frases y de estas sobre los esfuerzos. La respiración del protagonista es continua (`SoundManager.set_player_breath`). Los cortes de `audio/voices/` salen de `models/_originales_mixamo/hornear_voces.gd`.
