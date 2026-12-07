# UGC Modding & Data-Driven Authoring Guide

Este proyecto separa completamente las reglas de combate (GDScript) de los datos de contenido (`data/*.json` y `resources/*.tres`). Esto permite crear **nuevos escenarios, personajes, armas y campañas** sin editar ni romper la lógica central.

## 1. Crear un Nuevo Moveset o Arma (JSON)
Copia `res://data/movesets/protagonist_unarmed.json` o `res://data/movesets/weapon_lead_pipe.json` y guarda tu variante en `res://data/movesets/` (o en `user://mods/movesets/` en runtime).

Campos clave por ataque (`AttackData`):
- `attack_height`: `"HIGH"`, `"MID"` o `"LOW"` (alimenta el sistema de esquive adaptativo).
- `attack_direction`: `"LEFT"`, `"RIGHT"` o `"CENTER"` (define el flanco óptimo de Slip/Counter).
- `impact_window`: segundos previos al impacto donde el defensor recibe el aviso de esquive perfecto.
- `cancellable_to_defense`: `true` en ataques ligeros para fluidez estilo Arkham/Sifu; `false` en pesados.
- `animation_state`: nombre exacto del estado en `AnimationTree` (opcional en Greybox).
- `hitbox_socket`: nombre del `Marker3D` (`hand_r`, `hand_l`, `foot_r`, `foot_l`, `weapon_socket`).

## 2. Crear un Nuevo Escenario (Stage)
1. Construye la geometría 3D en una nueva escena `.tscn` y añade tus piezas modulares a los grupos estándar:
   - `env_wall`, `env_ledge`, `env_low_obstacle`, `env_throwable`, `env_weapon`.
2. Añade un nodo `StageFlowManager`, uno o más `StageTriggerZone` (`Area3D`) y nodos `EnemySpawner` con `spawner_id` únicos.
3. Crea un archivo JSON de oleadas basado en `res://data/stages/stage_01_alley.json` y asígnalo a `StageFlowManager.stage_config_json_path`.

## 3. Carga Dinámica (`DataLoader`)
`DataLoader.load_moveset(path)` y `DataLoader.load_stage_config(path)` aceptan tanto rutas `res://` como `user://`, con caché interna y validación de fallback si falta algún campo en el JSON de un modder.
