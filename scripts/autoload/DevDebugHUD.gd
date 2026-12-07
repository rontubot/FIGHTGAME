extends CanvasLayer
## HUD Visual de Desarrollador activable/desactivable con [F3] (100% compartido en todos los Stages y UGC).
## Muestra en tiempo real sobre el mundo 3D y en paneles tácticos:
## - Cono de visión frontal, visión periférica, punto ciego y anillos de percepción del jugador.
## - Cono de visión real, radio de oído, línea de visión (LOS), agresividad, token de ataque, rol,
##   personalidad, ruta táctica y estado de combate de cada NPC enemigo.
## - Estado e interacciones físicas de objetos del entorno (cajas/mesas, puertas, armas, arrojadizos, bordes).
## - Radar táctico cenital en vivo (top-right) y tabla de monitoreo de combate/NPCs.

var is_enabled: bool = false

var _canvas: Control = null
var _font: Font = null
var _panel_top_left: PanelContainer = null
var _top_left_lbl: RichTextLabel = null
var _panel_bottom_left: PanelContainer = null
var _bottom_left_lbl: RichTextLabel = null
var _text_refresh_timer: float = 0.0

const RADAR_SIZE: float = 176.0
const RADAR_WORLD_RADIUS: float = 13.5


func _ready() -> void:
	layer = 35
	process_mode = Node.PROCESS_MODE_ALWAYS
	_font = ThemeDB.fallback_font
	_build_ui()
	_set_enabled(false)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.pressed and not kev.echo and kev.keycode == KEY_F3:
			_set_enabled(not is_enabled)
			get_viewport().set_input_as_handled()


func _set_enabled(enabled: bool) -> void:
	is_enabled = enabled
	visible = enabled
	if _canvas != null:
		_canvas.visible = enabled
	if enabled:
		_text_refresh_timer = 0.0
		_refresh_text_panels()
		if _canvas != null:
			_canvas.queue_redraw()


func _process(delta: float) -> void:
	if not is_enabled:
		return
	if _canvas != null:
		_canvas.queue_redraw()
	_text_refresh_timer -= delta
	if _text_refresh_timer <= 0.0:
		_text_refresh_timer = 0.12
		_refresh_text_panels()


func _build_ui() -> void:
	_canvas = Control.new()
	_canvas.name = "DevDebugCanvas"
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_on_canvas_draw)
	add_child(_canvas)

	# Panel superior izquierdo: Telemetría del sistema, jugador y Director de Combate
	_panel_top_left = _make_dev_panel()
	_panel_top_left.anchor_left = 0.0
	_panel_top_left.anchor_top = 0.0
	_panel_top_left.offset_left = 14.0
	_panel_top_left.offset_top = 14.0
	_panel_top_left.custom_minimum_size = Vector2(362.0, 0.0)
	_canvas.add_child(_panel_top_left)

	_top_left_lbl = RichTextLabel.new()
	_top_left_lbl.bbcode_enabled = true
	_top_left_lbl.fit_content = true
	_top_left_lbl.scroll_active = false
	_top_left_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_left_lbl.add_theme_font_size_override("normal_font_size", 11)
	_top_left_lbl.add_theme_font_size_override("bold_font_size", 11)
	_panel_top_left.add_child(_top_left_lbl)

	# Panel inferior izquierdo: Monitor en vivo de NPCs + interacciones con objetos + leyenda
	_panel_bottom_left = _make_dev_panel()
	_panel_bottom_left.anchor_left = 0.0
	_panel_bottom_left.anchor_top = 1.0
	_panel_bottom_left.anchor_bottom = 1.0
	_panel_bottom_left.offset_left = 14.0
	_panel_bottom_left.offset_top = -238.0
	_panel_bottom_left.offset_bottom = -14.0
	_panel_bottom_left.custom_minimum_size = Vector2(470.0, 0.0)
	_canvas.add_child(_panel_bottom_left)

	_bottom_left_lbl = RichTextLabel.new()
	_bottom_left_lbl.bbcode_enabled = true
	_bottom_left_lbl.fit_content = true
	_bottom_left_lbl.scroll_active = false
	_bottom_left_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bottom_left_lbl.add_theme_font_size_override("normal_font_size", 10)
	_bottom_left_lbl.add_theme_font_size_override("bold_font_size", 10)
	_panel_bottom_left.add_child(_bottom_left_lbl)


func _make_dev_panel() -> PanelContainer:
	var pc: PanelContainer = PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.025, 0.038, 0.055, 0.78)
	sb.border_color = Color(0.24, 0.84, 0.96, 0.50)
	sb.border_width_left = 2
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.corner_radius_top_left = 4
	sb.corner_radius_top_right = 4
	sb.corner_radius_bottom_left = 4
	sb.corner_radius_bottom_right = 4
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 7
	sb.content_margin_bottom = 7
	pc.add_theme_stylebox_override("panel", sb)
	return pc


func _on_canvas_draw() -> void:
	if not is_enabled or _canvas == null:
		return
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var vp: Viewport = get_viewport()
	if vp == null:
		return
	var cam: Camera3D = vp.get_camera_3d()
	var player: PlayerController = _find_player()

	if cam != null and is_instance_valid(cam):
		_draw_environment_objects_3d(cam, tree, player)
		if player != null and is_instance_valid(player):
			_draw_player_vision_3d(cam, player)
		_draw_enemies_3d(cam, tree, player)

	# Radar táctico cenital en esquina superior derecha
	_draw_tactical_radar(vp.get_visible_rect().size, tree, player)


func _draw_player_vision_3d(cam: Camera3D, player: PlayerController) -> void:
	var p_pos: Vector3 = player.global_position
	var fwd: Vector3 = _get_actor_forward(player)
	var tp: ThreatPerceptionComponent = player.threat_perception
	var focus_deg: float = tp.focused_fov_half_angle_deg if tp != null else 55.0
	var periph_deg: float = tp.peripheral_fov_half_angle_deg if tp != null else 95.0
	var range_vis: float = minf(tp.perception_range if tp != null else 12.0, 9.0)

	# Cono frontal enfocado del jugador (cian)
	_draw_world_vision_cone(cam, p_pos, fwd, focus_deg, range_vis * 0.72, Color(0.20, 0.90, 1.0, 0.08), Color(0.24, 0.92, 1.0, 0.65))
	# Bordes de visión periférica (azul suave)
	_draw_world_vision_cone(cam, p_pos, fwd, periph_deg, range_vis * 0.45, Color(0.20, 0.55, 1.0, 0.03), Color(0.35, 0.68, 1.0, 0.35))
	# Sector de Punto Ciego a la espalda (rojo tenue)
	var blind_half_deg: float = maxf(10.0, 180.0 - periph_deg)
	_draw_world_vision_cone(cam, p_pos, -fwd, blind_half_deg, 3.2, Color(1.0, 0.22, 0.24, 0.09), Color(1.0, 0.32, 0.32, 0.48))

	# Anillo de presión cercana 360°
	if tp != null:
		_draw_world_circle(cam, p_pos, tp.close_pressure_radius, Color(1.0, 0.72, 0.25, 0.26), 24, 1.1)

	# Línea de mira / soft-lock del jugador hacia su objetivo apuntado
	var aim_t: Node3D = player.get_aim_selected_target()
	var eye_p: Vector3 = p_pos + Vector3(0.0, 1.50, 0.0)
	if aim_t != null and is_instance_valid(aim_t):
		var aim_h: CombatEnums.AttackHeight = player.get_aim_selected_height()
		var target_y: float = 1.50 if aim_h == CombatEnums.AttackHeight.HIGH else (1.02 if aim_h == CombatEnums.AttackHeight.MID else 0.45)
		var dst_p: Vector3 = aim_t.global_position + Vector3(0.0, target_y, 0.0)
		_draw_world_segment(cam, eye_p, dst_p, Color(0.28, 0.96, 1.0, 0.75), 1.6, true)
		var sp_dst: Dictionary = _project_point(cam, dst_p)
		if bool(sp_dst["ok"]):
			var pt: Vector2 = sp_dst["pos"] as Vector2
			_canvas.draw_circle(pt, 4.5, Color(0.28, 0.96, 1.0, 0.92))
			var h_tag: String = "HEAD" if aim_h == CombatEnums.AttackHeight.HIGH else ("MID" if aim_h == CombatEnums.AttackHeight.MID else "LOW")
			_draw_badge(pt + Vector2(8.0, -6.0), "AIM:%s" % h_tag, Color(0.28, 0.96, 1.0, 1.0))
	else:
		_draw_world_segment(cam, eye_p, eye_p + fwd * 3.8, Color(0.28, 0.96, 1.0, 0.45), 1.4, true)


func _draw_enemies_3d(cam: Camera3D, tree: SceneTree, player: PlayerController) -> void:
	for node: Node in tree.get_nodes_in_group(&"enemies"):
		if not (node is EnemyAIController) or not is_instance_valid(node):
			continue
		var enemy: EnemyAIController = node as EnemyAIController
		var cc: CombatComponent = enemy.combat_component
		if cc == null or not cc.is_alive():
			continue

		var e_pos: Vector3 = enemy.global_position
		var e_fwd: Vector3 = _get_actor_forward(enemy)
		var has_token: bool = CombatDirector != null and CombatDirector.has_attack_token(enemy)
		var aggr_val: float = _compute_live_aggression(enemy, has_token)
		var state_col: Color = _color_for_enemy_state(enemy, has_token, aggr_val)

		# 1. Cono de visión real del enemigo en el suelo (desde su ThreatPerceptionComponent)
		var e_tp: ThreatPerceptionComponent = enemy.threat_perception
		var fov_half: float = e_tp.focused_fov_half_angle_deg if e_tp != null else 55.0
		var periph_half: float = e_tp.peripheral_fov_half_angle_deg if e_tp != null else 95.0
		var cone_len: float = clampf(e_tp.perception_range if e_tp != null else 12.0, 4.0, 8.5)
		var fill_c: Color = Color(state_col.r, state_col.g, state_col.b, 0.14 if has_token else 0.08)
		var edge_c: Color = Color(state_col.r, state_col.g, state_col.b, 0.85 if has_token else 0.56)
		_draw_world_vision_cone(cam, e_pos, e_fwd, fov_half, cone_len, fill_c, edge_c)
		# Borde periférico del NPC
		_draw_world_vision_cone(cam, e_pos, e_fwd, periph_half, cone_len * 0.42, Color(state_col.r, state_col.g, state_col.b, 0.02), Color(state_col.r, state_col.g, state_col.b, 0.24))

		# 2. Radio de audición en NPCs aún no alertados (muestra sigilo vs caminar de pie)
		if not enemy.is_combat_active and e_tp != null:
			var hear_r: float = e_tp.hearing_radius_stealth if (player != null and player.is_stealthing) else e_tp.hearing_radius_standing
			_draw_world_circle(cam, e_pos, hear_r, Color(0.95, 0.85, 0.35, 0.32), 20, 1.0)

		# 3. Halo en el suelo si posee Attack Token activo o es Boss
		if has_token:
			_draw_world_circle(cam, e_pos, 0.72, Color(1.0, 0.18, 0.26, 0.92), 22, 2.2)
		elif enemy.is_boss:
			_draw_world_circle(cam, e_pos, 0.80, Color(1.0, 0.62, 0.18, 0.78), 22, 1.8)

		# 4. Punto visual / Línea de visión desde los ojos del enemigo
		var e_eye: Vector3 = e_pos + Vector3(0.0, 1.56, 0.0)
		_draw_world_segment(cam, e_eye, e_eye + e_fwd * 2.1, edge_c, 1.5, false)

		if player != null and is_instance_valid(player):
			var p_eye: Vector3 = player.global_position + Vector3(0.0, 1.48, 0.0)
			var dist_p: float = e_pos.distance_to(player.global_position)
			if dist_p <= 16.0:
				var has_los: bool = _check_world_los(enemy, e_eye, p_eye, player)
				if enemy.is_combat_active or enemy.awareness >= 0.10 or enemy.is_boss_waiting:
					var los_col: Color = Color(1.0, 0.25, 0.25, 0.72) if (has_los and has_token) else (Color(1.0, 0.78, 0.22, 0.52) if has_los else Color(0.55, 0.60, 0.68, 0.28))
					_draw_world_segment(cam, e_eye, p_eye, los_col, 1.4 if has_los else 1.0, not has_los)

		# 5. Interacciones con otros NPCs, rutas de navegación y objetos
		if not enemy.is_combat_active and enemy.conversation_partner != null and is_instance_valid(enemy.conversation_partner):
			if enemy.get_instance_id() < enemy.conversation_partner.get_instance_id():
				_draw_world_segment(cam, e_pos + Vector3(0.0, 1.35, 0.0), enemy.conversation_partner.global_position + Vector3(0.0, 1.35, 0.0), Color(0.68, 0.56, 1.0, 0.55), 1.4, true)

		if enemy.is_combat_active:
			# Vector de velocidad / movimiento actual
			var flat_v: Vector3 = Vector3(enemy.velocity.x, 0.0, enemy.velocity.z)
			if flat_v.length_squared() > 0.09:
				_draw_world_segment(cam, e_pos + Vector3(0.0, 0.14, 0.0), e_pos + Vector3(0.0, 0.14, 0.0) + flat_v * 0.42, Color(0.32, 0.96, 0.62, 0.78), 1.8, false)
			# Slot asignado en el anillo táctico del Director
			if enemy.current_role == CombatEnums.EnemyTacticalRole.CIRCLE_STRAFE and enemy.assigned_ring_pos != Vector3.ZERO:
				_draw_world_segment(cam, e_pos + Vector3(0.0, 0.08, 0.0), enemy.assigned_ring_pos + Vector3(0.0, 0.08, 0.0), Color(0.38, 0.78, 0.98, 0.34), 1.1, true)
			# Enemigo yendo a agarrar un objeto arrojadizo
			if enemy.current_role == CombatEnums.EnemyTacticalRole.SEEK_THROWABLE and enemy.target_throwable != null and is_instance_valid(enemy.target_throwable):
				_draw_world_segment(cam, e_pos + Vector3(0.0, 1.05, 0.0), enemy.target_throwable.global_position + Vector3(0.0, 0.25, 0.0), Color(1.0, 0.90, 0.20, 0.85), 2.0, true)
			# Waypoint de puerta si está saliendo/entrando de un cuarto
			if enemy._has_door_waypoint:
				_draw_world_segment(cam, e_pos + Vector3(0.0, 0.20, 0.0), enemy._active_door_waypoint + Vector3(0.0, 0.20, 0.0), Color(0.25, 0.92, 0.98, 0.72), 1.5, true)

		# 6. Etiqueta flotante de telemetría sobre la cabeza del enemigo
		var tag_world: Vector3 = e_pos + Vector3(0.0, 2.08, 0.0)
		var sp_tag: Dictionary = _project_point(cam, tag_world)
		if bool(sp_tag["ok"]):
			var scr: Vector2 = sp_tag["pos"] as Vector2
			var in_blind: bool = player != null and player.threat_perception != null and player.threat_perception.is_node_in_blind_spot(enemy)
			_draw_enemy_dev_card(scr, enemy, cc, has_token, aggr_val, state_col, in_blind)


func _draw_enemy_dev_card(
	pos: Vector2,
	enemy: EnemyAIController,
	cc: CombatComponent,
	has_token: bool,
	aggr_val: float,
	accent: Color,
	in_blind_spot: bool
) -> void:
	var card_w: float = 166.0
	var card_h: float = 54.0
	var rect: Rect2 = Rect2(pos.x - card_w * 0.5, pos.y - card_h, card_w, card_h)
	_canvas.draw_rect(rect, Color(0.02, 0.03, 0.05, 0.80), true)
	_canvas.draw_rect(rect, Color(accent.r, accent.g, accent.b, 0.82), false, 1.2)

	var dname: String = enemy.stats.display_name if enemy.stats != null else enemy.name
	var token_s: String = " [TOK]" if has_token else (" [BOSS]" if enemy.is_boss else "")
	var blind_s: String = " • BLIND" if in_blind_spot else ""
	_canvas.draw_string(_font, Vector2(rect.position.x + 5.0, rect.position.y + 12.0), "%s%s%s" % [dname, token_s, blind_s], HORIZONTAL_ALIGNMENT_LEFT, card_w - 10.0, 10, accent.lightened(0.22))

	var state_str: String = _combat_state_short(cc.current_state)
	var role_str: String = _role_short(enemy)
	var pers_str: String = _personality_short(enemy.personality)
	_canvas.draw_string(_font, Vector2(rect.position.x + 5.0, rect.position.y + 24.0), "%s | %s | %s" % [role_str, state_str, pers_str], HORIZONTAL_ALIGNMENT_LEFT, card_w - 10.0, 9, Color(0.84, 0.90, 0.96, 0.92))

	# Barra visual de Agresividad + Awareness
	var bar_x: float = rect.position.x + 5.0
	var bar_y: float = rect.position.y + 29.0
	var bar_w: float = card_w - 10.0
	_canvas.draw_rect(Rect2(bar_x, bar_y, bar_w, 5.0), Color(1.0, 1.0, 1.0, 0.14), true)
	var aggr_ratio: float = clampf(aggr_val / 1.6, 0.0, 1.0)
	var aggr_col: Color = Color(1.0, 0.22, 0.24, 0.95) if aggr_ratio >= 0.65 else (Color(1.0, 0.72, 0.20, 0.95) if aggr_ratio >= 0.35 else Color(0.32, 0.86, 0.78, 0.90))
	_canvas.draw_rect(Rect2(bar_x, bar_y, bar_w * aggr_ratio, 5.0), aggr_col, true)

	var hp_pct: int = int(round((cc.current_hp / maxf(1.0, cc.max_hp)) * 100.0))
	var bal_pct: int = int(round((cc.current_structure / maxf(1.0, cc.max_structure)) * 100.0))
	var st_pct: int = int(round(cc.get_stamina_ratio() * 100.0))
	var pain_pct: int = int(round(cc.get_overall_pain_ratio() * 100.0))
	var line3: String = "AG:%.2f  HP:%d%%  EQ:%d%%  ST:%d%%  DL:%d%%" % [aggr_val, hp_pct, bal_pct, st_pct, pain_pct]
	if not enemy.is_combat_active:
		line3 = "AG:%.2f  AWARE:%d%%  HP:%d%%" % [aggr_val, int(round(enemy.awareness * 100.0)), hp_pct]
	_canvas.draw_string(_font, Vector2(rect.position.x + 5.0, rect.position.y + 47.0), line3, HORIZONTAL_ALIGNMENT_LEFT, card_w - 10.0, 9, Color(0.76, 0.84, 0.90, 0.92))


func _draw_environment_objects_3d(cam: Camera3D, tree: SceneTree, player: PlayerController) -> void:
	var p_pos: Vector3 = player.global_position if player != null else cam.global_position

	# 1. Cajas, mesas y obstáculos físicos interactivos (`env_low_obstacle`)
	for node: Node in tree.get_nodes_in_group(&"env_low_obstacle"):
		if not (node is Node3D) or not is_instance_valid(node):
			continue
		var obs: Node3D = node as Node3D
		if obs.global_position.distance_to(p_pos) > 16.0:
			continue
		var ctrl: InteractiveObstacle = InteractiveObstacle.get_controller(obs)
		var sz: Vector3 = ctrl.box_size if ctrl != null else Vector3(1.1, 0.9, 1.1)
		var col: Color = Color(0.95, 0.68, 0.22, 0.52)
		var label: String = "OBS"
		if ctrl != null:
			if ctrl.is_broken:
				continue
			if ctrl.kind == InteractiveObstacle.ObstacleKind.INDUSTRIAL_TABLE:
				label = "MESA %d%%" % int(round((ctrl.durability / maxf(1.0, ctrl.max_durability)) * 100.0))
			elif ctrl.kind == InteractiveObstacle.ObstacleKind.METAL_FIXTURE:
				label = "METAL"
				col = Color(0.62, 0.76, 0.90, 0.45)
			else:
				label = "CAJA %d%%" % int(round((ctrl.durability / maxf(1.0, ctrl.max_durability)) * 100.0))
			if ctrl._slide_vel.length_squared() > 0.04:
				col = Color(1.0, 0.36, 0.22, 0.90)
				_draw_world_segment(cam, obs.global_position + Vector3(0.0, 0.45, 0.0), obs.global_position + Vector3(0.0, 0.45, 0.0) + ctrl._slide_vel * 0.5, col, 2.0, false)
		_draw_world_box_footprint(cam, obs.global_transform, sz, col)
		var sp: Dictionary = _project_point(cam, obs.global_position + Vector3(0.0, sz.y * 0.65, 0.0))
		if bool(sp["ok"]):
			_draw_badge(sp["pos"] as Vector2, label, col.lightened(0.18))

	# 2. Puertas físicas interactivas (`env_door`)
	for node: Node in tree.get_nodes_in_group(&"env_door"):
		if not (node is InteractiveDoor) or not is_instance_valid(node):
			continue
		var door: InteractiveDoor = node as InteractiveDoor
		if door.global_position.distance_to(p_pos) > 18.0:
			continue
		var is_moving: bool = absf(door._angular_vel_deg) > 8.0
		var d_col: Color = Color(1.0, 0.36, 0.24, 0.92) if is_moving else (Color(0.32, 0.94, 0.62, 0.72) if door.is_open else Color(0.95, 0.78, 0.30, 0.72))
		var sp: Dictionary = _project_point(cam, door.global_position + Vector3(0.0, 1.85, 0.0))
		if bool(sp["ok"]):
			var st: String = "SLAM!" if is_moving else ("ABIERTA" if door.is_open else "CERRADA")
			_draw_badge(sp["pos"] as Vector2, "PUERTA %s (%d°)" % [st, int(round(door._current_angle_deg))], d_col)

	# 3. Objetos arrojadizos (`env_throwable`)
	for node: Node in tree.get_nodes_in_group(&"env_throwable"):
		if not (node is ThrowableProp) or not is_instance_valid(node):
			continue
		var prop: ThrowableProp = node as ThrowableProp
		if prop.global_position.distance_to(p_pos) > 16.0:
			continue
		var p_col: Color = Color(1.0, 0.22, 0.26, 0.95) if prop.is_thrown else (Color(1.0, 0.88, 0.22, 0.85) if prop.is_claimed else Color(0.24, 0.88, 0.98, 0.78))
		if prop.is_thrown and prop.linear_velocity.length_squared() > 0.5:
			_draw_world_segment(cam, prop.global_position, prop.global_position + prop.linear_velocity * 0.22, p_col, 2.2, false)
		var sp: Dictionary = _project_point(cam, prop.global_position + Vector3(0.0, 0.32, 0.0))
		if bool(sp["ok"]):
			var pt: Vector2 = sp["pos"] as Vector2
			_canvas.draw_circle(pt, 3.5, p_col)
			var st_p: String = "VOLANDO!" if prop.is_thrown else ("RECLAMADO" if prop.is_claimed else "LISTO(%d)" % prop.remaining_uses)
			_draw_badge(pt + Vector2(6.0, -6.0), "%s [%s]" % [prop.display_name.to_upper(), st_p], p_col)

	# 4. Armas recogibles (`env_weapon`)
	for node: Node in tree.get_nodes_in_group(&"env_weapon"):
		if not (node is WeaponProp) or not is_instance_valid(node):
			continue
		var wep: WeaponProp = node as WeaponProp
		if wep.is_picked_up or wep.global_position.distance_to(p_pos) > 16.0:
			continue
		var w_col: Color = Color(1.0, 0.62, 0.18, 0.88)
		var sp: Dictionary = _project_point(cam, wep.global_position + Vector3(0.0, 0.36, 0.0))
		if bool(sp["ok"]):
			var pt: Vector2 = sp["pos"] as Vector2
			_canvas.draw_circle(pt, 4.0, w_col)
			_draw_badge(pt + Vector2(6.0, -6.0), "ARMA: %s (%d)" % [wep.weapon_name.to_upper(), wep.durability], w_col)

	# 5. Bordes / Caídas (`env_ledge`)
	for node: Node in tree.get_nodes_in_group(&"env_ledge"):
		if not (node is Node3D) or not is_instance_valid(node):
			continue
		var lg: Node3D = node as Node3D
		if lg.global_position.distance_to(p_pos) > 14.0:
			continue
		var l_col: Color = Color(1.0, 0.44, 0.16, 0.78)
		if lg.has_meta(&"env_ledge_direction"):
			var dv: Variant = lg.get_meta(&"env_ledge_direction")
			if dv is Vector3 and (dv as Vector3).length_squared() > 0.01:
				_draw_world_segment(cam, lg.global_position + Vector3(0.0, 0.2, 0.0), lg.global_position + Vector3(0.0, 0.2, 0.0) + (dv as Vector3).normalized() * 1.4, l_col, 2.0, false)
		var sp: Dictionary = _project_point(cam, lg.global_position + Vector3(0.0, 0.4, 0.0))
		if bool(sp["ok"]):
			_draw_badge(sp["pos"] as Vector2, "BORDE KO", l_col)


func _draw_tactical_radar(vp_size: Vector2, tree: SceneTree, player: PlayerController) -> void:
	var margin: float = 14.0
	var rect: Rect2 = Rect2(vp_size.x - RADAR_SIZE - margin, margin, RADAR_SIZE, RADAR_SIZE)
	var center: Vector2 = rect.position + rect.size * 0.5
	var rad_px: float = RADAR_SIZE * 0.46

	_canvas.draw_rect(rect, Color(0.02, 0.032, 0.048, 0.82), true)
	_canvas.draw_rect(rect, Color(0.24, 0.84, 0.96, 0.55), false, 1.2)

	# Anillos de distancia (4m, 8m, 13.5m) y ejes
	_canvas.draw_arc(center, rad_px, 0.0, TAU, 36, Color(0.24, 0.84, 0.96, 0.22), 1.0)
	_canvas.draw_arc(center, rad_px * 0.60, 0.0, TAU, 32, Color(0.24, 0.84, 0.96, 0.15), 1.0)
	_canvas.draw_arc(center, rad_px * 0.30, 0.0, TAU, 24, Color(1.0, 0.72, 0.25, 0.20), 1.0)
	_canvas.draw_line(center + Vector2(-rad_px, 0.0), center + Vector2(rad_px, 0.0), Color(1.0, 1.0, 1.0, 0.07), 1.0)
	_canvas.draw_line(center + Vector2(0.0, -rad_px), center + Vector2(0.0, rad_px), Color(1.0, 1.0, 1.0, 0.07), 1.0)
	_canvas.draw_string(_font, rect.position + Vector2(6.0, 13.0), "RADAR TÁCTICO [F3]", HORIZONTAL_ALIGNMENT_LEFT, RADAR_SIZE - 12.0, 9, Color(0.45, 0.90, 1.0, 0.95))

	if player == null or not is_instance_valid(player):
		return

	var p_pos: Vector3 = player.global_position
	var p_fwd: Vector3 = _get_actor_forward(player)
	var p_right: Vector3 = Vector3(-p_fwd.z, 0.0, p_fwd.x).normalized()

	# Cono de visión del jugador en el radar (siempre mirando hacia ARRIBA)
	var tp: ThreatPerceptionComponent = player.threat_perception
	var focus_rad: float = deg_to_rad(tp.focused_fov_half_angle_deg if tp != null else 55.0)
	var periph_rad: float = deg_to_rad(tp.peripheral_fov_half_angle_deg if tp != null else 95.0)
	_draw_radar_cone(center, -PI * 0.5, focus_rad, rad_px * 0.86, Color(0.24, 0.92, 1.0, 0.14), Color(0.24, 0.92, 1.0, 0.55))
	_draw_radar_cone(center, PI * 0.5, maxf(0.15, PI - periph_rad), rad_px * 0.48, Color(1.0, 0.22, 0.24, 0.14), Color(1.0, 0.30, 0.30, 0.42))

	# Objetos del entorno en el radar (cajas, puertas, armas, arrojadizos)
	for node: Node in tree.get_nodes_in_group(&"env_low_obstacle"):
		if node is Node3D and is_instance_valid(node):
			var rp: Vector2 = _world_to_radar((node as Node3D).global_position - p_pos, p_right, p_fwd, center, rad_px)
			if rp.distance_to(center) <= rad_px:
				_canvas.draw_rect(Rect2(rp - Vector2(2.5, 2.5), Vector2(5.0, 5.0)), Color(0.95, 0.68, 0.22, 0.65), true)

	for node: Node in tree.get_nodes_in_group(&"env_throwable"):
		if node is ThrowableProp and is_instance_valid(node):
			var rp: Vector2 = _world_to_radar((node as Node3D).global_position - p_pos, p_right, p_fwd, center, rad_px)
			if rp.distance_to(center) <= rad_px:
				_canvas.draw_circle(rp, 2.4, Color(0.24, 0.90, 1.0, 0.85))

	for node: Node in tree.get_nodes_in_group(&"env_weapon"):
		if node is WeaponProp and is_instance_valid(node) and not (node as WeaponProp).is_picked_up:
			var rp: Vector2 = _world_to_radar((node as Node3D).global_position - p_pos, p_right, p_fwd, center, rad_px)
			if rp.distance_to(center) <= rad_px:
				_canvas.draw_circle(rp, 3.0, Color(1.0, 0.62, 0.18, 0.95))

	# Enemigos + su propio cono de visión en el radar
	for node: Node in tree.get_nodes_in_group(&"enemies"):
		if not (node is EnemyAIController) or not is_instance_valid(node):
			continue
		var enemy: EnemyAIController = node as EnemyAIController
		if enemy.combat_component == null or not enemy.combat_component.is_alive():
			continue
		var rel: Vector3 = enemy.global_position - p_pos
		var rp: Vector2 = _world_to_radar(rel, p_right, p_fwd, center, rad_px)
		if rp.distance_to(center) > rad_px:
			rp = center + (rp - center).normalized() * rad_px
		var has_tok: bool = CombatDirector != null and CombatDirector.has_attack_token(enemy)
		var aggr: float = _compute_live_aggression(enemy, has_tok)
		var ec: Color = _color_for_enemy_state(enemy, has_tok, aggr)

		# Cono de visión del enemigo en coordenadas del radar
		var ef: Vector3 = _get_actor_forward(enemy)
		var local_e_x: float = ef.dot(p_right)
		var local_e_y: float = -ef.dot(p_fwd)
		var e_ang: float = atan2(local_e_y, local_e_x)
		var e_fov: float = deg_to_rad(enemy.threat_perception.focused_fov_half_angle_deg if enemy.threat_perception != null else 55.0)
		_draw_radar_cone(rp, e_ang, e_fov, 22.0, Color(ec.r, ec.g, ec.b, 0.18), Color(ec.r, ec.g, ec.b, 0.65))
		_canvas.draw_circle(rp, 4.2 if (has_tok or enemy.is_boss) else 3.2, ec)
		if has_tok:
			_canvas.draw_arc(rp, 6.2, 0.0, TAU, 16, Color(1.0, 0.24, 0.30, 0.95), 1.4)

	# Punto central del jugador
	_canvas.draw_circle(center, 3.8, Color(0.96, 0.98, 1.0, 1.0))


func _refresh_text_panels() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var player: PlayerController = _find_player()
	var fps: int = Engine.get_frames_per_second()
	var scene_name: String = tree.current_scene.name if tree.current_scene != null else "N/A"
	var tok_act: int = CombatDirector.get_active_token_count() if CombatDirector != null else 0
	var tok_max: int = CombatDirector.max_attack_tokens if CombatDirector != null else 0
	var act_en: int = CombatDirector.get_active_enemy_count() if CombatDirector != null else 0

	var lines_tl: PackedStringArray = PackedStringArray()
	lines_tl.append("[b][color=#4CE8FF]DEV HUD [F3][/color][/b]  •  [color=#B8D4E4]%s  |  %d FPS  |  TS %.2fx[/color]" % [scene_name, fps, Engine.time_scale])
	lines_tl.append("[color=#7CC8DC]DIRECTOR:[/color] Tokens [b]%d/%d[/b]   En combate: [b]%d[/b]" % [tok_act, tok_max, act_en])

	if player != null and player.combat_component != null:
		var cc: CombatComponent = player.combat_component
		var p_spd: float = Vector2(player.velocity.x, player.velocity.z).length()
		var st_name: String = _combat_state_short(cc.current_state)
		var fat_pct: int = int(round(cc.get_stamina_fatigue_factor() * 100.0))
		var pain_pct: int = int(round(cc.get_overall_pain_ratio() * 100.0))
		var vis_c: int = player.threat_perception.visible_threats.size() if player.threat_perception != null else 0
		var atk_info: String = "-"
		if cc.active_attack != null:
			var rec_meta: String = str(cc.active_attack.get_meta(&"ko_recipe", ""))
			atk_info = "%s%s" % [cc.active_attack.display_name, (" (%s)" % rec_meta) if not rec_meta.is_empty() else ""]
		lines_tl.append("[color=#8EE8A8]PLAYER:[/color] %s | %.1f m/s | HP %d/%d | ST %d%% | EQ %d%%" % [
			st_name,
			p_spd,
			int(round(cc.current_hp)),
			int(round(cc.max_hp)),
			int(round(cc.get_stamina_ratio() * 100.0)),
			int(round((cc.current_structure / maxf(1.0, cc.max_structure)) * 100.0)),
		])
		lines_tl.append("[color=#8EE8A8]FATIGA:[/color] %d%% (Atk x%.2f / Pwr x%.2f) | [color=#FF9E6E]DOLOR:[/color] %d%%" % [
			fat_pct,
			cc.get_stamina_attack_speed_multiplier(),
			cc.get_strike_power_multiplier(&"hand_r"),
			pain_pct,
		])
		lines_tl.append("[color=#8EE8A8]ATAQUE:[/color] %s | Visibles: %d" % [atk_info, vis_c])
		if player.threat_perception != null and not player.threat_perception.surround_context.is_empty():
			var sc: Dictionary = player.threat_perception.surround_context
			var form_e: CombatEnums.GuardFormation = sc.get("formation", CombatEnums.GuardFormation.RELAXED) as CombatEnums.GuardFormation
			lines_tl.append("[color=#FFD269]FLANCOS 360°:[/color] %s  (F:%.1f L:%.1f R:%.1f B:%.1f)" % [
				CombatEnums.guard_formation_to_label(form_e),
				float(sc.get("front_pressure", 0.0)),
				float(sc.get("left_pressure", 0.0)),
				float(sc.get("right_pressure", 0.0)),
				float(sc.get("back_pressure", 0.0)),
			])
	else:
		lines_tl.append("[color=#9AB0C0]Sin protagonista activo en esta escena.[/color]")

	if _top_left_lbl != null:
		_top_left_lbl.text = "\n".join(lines_tl)

	# Panel inferior izquierdo: Tabla de NPCs + Conteo de Objetos Interactivos
	var lines_bl: PackedStringArray = PackedStringArray()
	var alive_enemies: Array[EnemyAIController] = []
	for node: Node in tree.get_nodes_in_group(&"enemies"):
		if node is EnemyAIController and is_instance_valid(node):
			var e: EnemyAIController = node as EnemyAIController
			if e.combat_component != null and e.combat_component.is_alive():
				alive_enemies.append(e)

	if player != null and is_instance_valid(player):
		var p_pos: Vector3 = player.global_position
		alive_enemies.sort_custom(func(a: EnemyAIController, b: EnemyAIController) -> bool:
			return a.global_position.distance_squared_to(p_pos) < b.global_position.distance_squared_to(p_pos)
		)

	lines_bl.append("[b][color=#4CE8FF]MONITOR NPCs (%d vivos)[/color][/b]   [color=#8EA6B8]OBJ: %d cajas | %d puertas | %d props | %d armas[/color]" % [
		alive_enemies.size(),
		tree.get_nodes_in_group(&"env_low_obstacle").size(),
		_count_interactive_doors(tree),
		tree.get_nodes_in_group(&"env_throwable").size(),
		tree.get_nodes_in_group(&"env_weapon").size(),
	])

	var shown: int = mini(alive_enemies.size(), 7)
	for i: int in range(shown):
		var e: EnemyAIController = alive_enemies[i]
		var ec: CombatComponent = e.combat_component
		var tok: bool = CombatDirector != null and CombatDirector.has_attack_token(e)
		var ag: float = _compute_live_aggression(e, tok)
		var dist_s: String = "%.1fm" % e.global_position.distance_to(player.global_position) if player != null else "-"
		var col_hex: String = "#FF4D5A" if tok else ("#FFA442" if e.is_combat_active else ("#FFE066" if e.awareness >= 0.14 else "#82D2DC"))
		var nm: String = e.stats.display_name if e.stats != null else e.name
		var blind_tag: String = " [color=#FF7878]BLIND[/color]" if (player != null and player.threat_perception != null and player.threat_perception.is_node_in_blind_spot(e)) else ""
		lines_bl.append("[color=%s]●[/color] [b]%s[/b] (%s) | AG:[b]%.2f[/b] | %s/%s | HP:%d%% DL:%d%% | %s%s" % [
			col_hex,
			nm,
			"TOK" if tok else _role_short(e),
			ag,
			_alert_short(e.alert_state),
			_combat_state_short(ec.current_state),
			int(round((ec.current_hp / maxf(1.0, ec.max_hp)) * 100.0)),
			int(round(ec.get_overall_pain_ratio() * 100.0)),
			dist_s,
			blind_tag,
		])

	lines_bl.append("[color=#7E94A8]LEYENDA: [color=#3DE8FF]FOV Jugador[/color] • [color=#FF4D5A]Token/Ataque[/color] • [color=#FFA442]Alerta[/color] • [color=#FFE066]Sospecha/Prop[/color] • [color=#52F09E]Vel/Puerta[/color][/color]")
	if _bottom_left_lbl != null:
		_bottom_left_lbl.text = "\n".join(lines_bl)


func _compute_live_aggression(enemy: EnemyAIController, has_token: bool) -> float:
	var base_aggr: float = enemy.stats.aggression_level if enemy.stats != null else 1.0
	if not enemy.is_combat_active:
		if enemy.alert_state == CombatEnums.NPCAlertState.SHOVE_WARNING:
			return base_aggr * 0.72
		if enemy.alert_state == CombatEnums.NPCAlertState.CONFRONTING:
			return base_aggr * 0.48
		return base_aggr * enemy.awareness * 0.35
	var bonus: float = 0.45 if has_token else 0.0
	if enemy.is_boss and not enemy.is_boss_low_balance():
		bonus += 0.25
	if enemy.combat_component != null:
		var pain_damp: float = lerpf(1.0, 0.72, enemy.combat_component.get_overall_pain_ratio())
		return clampf((base_aggr + bonus) * pain_damp, 0.1, 2.0)
	return clampf(base_aggr + bonus, 0.1, 2.0)


func _color_for_enemy_state(enemy: EnemyAIController, has_token: bool, aggr_val: float) -> Color:
	if has_token:
		return Color(1.0, 0.20, 0.28, 1.0)
	if enemy.is_combat_active:
		return Color(1.0, 0.56, 0.18, 1.0) if aggr_val >= 0.95 else Color(0.98, 0.74, 0.24, 1.0)
	match enemy.alert_state:
		CombatEnums.NPCAlertState.SHOVE_WARNING:
			return Color(1.0, 0.44, 0.18, 1.0)
		CombatEnums.NPCAlertState.CONFRONTING:
			return Color(1.0, 0.68, 0.22, 1.0)
		CombatEnums.NPCAlertState.SUSPICIOUS:
			return Color(1.0, 0.90, 0.30, 1.0)
		_:
			return Color(0.38, 0.84, 0.92, 1.0)


func _draw_world_vision_cone(
	cam: Camera3D,
	origin: Vector3,
	forward: Vector3,
	half_angle_deg: float,
	length: float,
	fill_col: Color,
	edge_col: Color
) -> void:
	var base_p: Vector3 = origin + Vector3(0.0, 0.06, 0.0)
	var steps: int = 12
	var half_rad: float = deg_to_rad(half_angle_deg)
	var prev_pt: Vector3 = Vector3.ZERO
	var poly_pts: PackedVector2Array = PackedVector2Array()
	var orig_proj: Dictionary = _project_point(cam, base_p)
	var poly_ok: bool = bool(orig_proj["ok"])
	if poly_ok:
		poly_pts.append(orig_proj["pos"] as Vector2)

	for i: int in range(steps + 1):
		var u: float = float(i) / float(steps)
		var ang: float = lerpf(-half_rad, half_rad, u)
		var dir: Vector3 = forward.rotated(Vector3.UP, ang)
		var rim_p: Vector3 = base_p + dir * length
		if i == 0 or i == steps:
			_draw_world_segment(cam, base_p, rim_p, edge_col, 1.5, false)
		if i > 0:
			_draw_world_segment(cam, prev_pt, rim_p, edge_col, 1.2, false)
		prev_pt = rim_p
		if poly_ok:
			var pr: Dictionary = _project_point(cam, rim_p)
			if bool(pr["ok"]):
				poly_pts.append(pr["pos"] as Vector2)
			else:
				poly_ok = false

	if poly_ok and poly_pts.size() >= 3 and fill_col.a > 0.005:
		_canvas.draw_colored_polygon(poly_pts, fill_col)


func _draw_world_circle(cam: Camera3D, center: Vector3, radius: float, col: Color, segs: int = 20, width: float = 1.2) -> void:
	var base: Vector3 = center + Vector3(0.0, 0.06, 0.0)
	var prev: Vector3 = base + Vector3(radius, 0.0, 0.0)
	for i: int in range(1, segs + 1):
		var a: float = (TAU * float(i)) / float(segs)
		var cur: Vector3 = base + Vector3(cos(a) * radius, 0.0, sin(a) * radius)
		_draw_world_segment(cam, prev, cur, col, width, false)
		prev = cur


func _draw_world_box_footprint(cam: Camera3D, xform: Transform3D, sz: Vector3, col: Color) -> void:
	var hx: float = sz.x * 0.5
	var hz: float = sz.z * 0.5
	var y_off: float = -sz.y * 0.42
	var c0: Vector3 = xform * Vector3(-hx, y_off, -hz)
	var c1: Vector3 = xform * Vector3(hx, y_off, -hz)
	var c2: Vector3 = xform * Vector3(hx, y_off, hz)
	var c3: Vector3 = xform * Vector3(-hx, y_off, hz)
	_draw_world_segment(cam, c0, c1, col, 1.3, false)
	_draw_world_segment(cam, c1, c2, col, 1.3, false)
	_draw_world_segment(cam, c2, c3, col, 1.3, false)
	_draw_world_segment(cam, c3, c0, col, 1.3, false)


## Dibuja un segmento 3D proyectado en 2D con recorte seguro contra el plano cercano de la cámara (cero artefactos).
func _draw_world_segment(cam: Camera3D, a: Vector3, b: Vector3, col: Color, width: float = 1.4, dashed: bool = false) -> void:
	var inv: Transform3D = cam.global_transform.affine_inverse()
	var la: Vector3 = inv * a
	var lb: Vector3 = inv * b
	var near_z: float = -0.15
	if la.z > near_z and lb.z > near_z:
		return
	var wa: Vector3 = a
	var wb: Vector3 = b
	if la.z > near_z:
		var t: float = (near_z - la.z) / (lb.z - la.z)
		wa = a.lerp(b, clampf(t, 0.0, 1.0))
	elif lb.z > near_z:
		var t2: float = (near_z - lb.z) / (la.z - lb.z)
		wb = b.lerp(a, clampf(t2, 0.0, 1.0))

	var pa: Vector2 = cam.unproject_position(wa)
	var pb: Vector2 = cam.unproject_position(wb)
	if dashed:
		_canvas.draw_dashed_line(pa, pb, col, width, 6.0)
	else:
		_canvas.draw_line(pa, pb, col, width, true)


func _project_point(cam: Camera3D, world_pos: Vector3) -> Dictionary:
	var local_p: Vector3 = cam.global_transform.affine_inverse() * world_pos
	if local_p.z >= -0.12:
		return {"ok": false, "pos": Vector2.ZERO}
	return {"ok": true, "pos": cam.unproject_position(world_pos)}


func _draw_badge(pos: Vector2, text: String, col: Color) -> void:
	var sz: Vector2 = _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9)
	var rect: Rect2 = Rect2(pos.x - 3.0, pos.y - sz.y, sz.x + 6.0, sz.y + 4.0)
	_canvas.draw_rect(rect, Color(0.02, 0.03, 0.05, 0.72), true)
	_canvas.draw_string(_font, Vector2(pos.x, pos.y + 1.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, col)


func _draw_radar_cone(origin: Vector2, center_ang: float, half_rad: float, radius: float, fill_col: Color, edge_col: Color) -> void:
	var pts: PackedVector2Array = PackedVector2Array([origin])
	var steps: int = 10
	for i: int in range(steps + 1):
		var a: float = lerpf(center_ang - half_rad, center_ang + half_rad, float(i) / float(steps))
		pts.append(origin + Vector2(cos(a), sin(a)) * radius)
	_canvas.draw_colored_polygon(pts, fill_col)
	_canvas.draw_line(origin, pts[1], edge_col, 1.1, true)
	_canvas.draw_line(origin, pts[pts.size() - 1], edge_col, 1.1, true)


func _world_to_radar(rel_world: Vector3, p_right: Vector3, p_fwd: Vector3, center: Vector2, rad_px: float) -> Vector2:
	var lx: float = rel_world.dot(p_right)
	var ly: float = -rel_world.dot(p_fwd)
	return center + Vector2(lx, ly) * (rad_px / RADAR_WORLD_RADIUS)


func _find_player() -> PlayerController:
	if CombatDirector != null and CombatDirector.player_target != null and is_instance_valid(CombatDirector.player_target):
		if CombatDirector.player_target is PlayerController:
			return CombatDirector.player_target as PlayerController
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	for n: Node in tree.get_nodes_in_group(&"player"):
		if n is PlayerController and is_instance_valid(n):
			return n as PlayerController
	return null


func _get_actor_forward(actor: FighterBase) -> Vector3:
	var ref_b: Basis = actor.visual_root.global_transform.basis if actor.visual_root != null else actor.global_transform.basis
	var f: Vector3 = -ref_b.z
	f.y = 0.0
	return f.normalized() if f.length_squared() > 0.001 else Vector3.FORWARD


func _check_world_los(from_body: CollisionObject3D, from_p: Vector3, to_p: Vector3, to_body: CollisionObject3D) -> bool:
	var world: World3D = from_body.get_world_3d()
	if world == null:
		return true
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from_p, to_p, 1)
	q.exclude = [from_body.get_rid(), to_body.get_rid()]
	return world.direct_space_state.intersect_ray(q).is_empty()


func _count_interactive_doors(tree: SceneTree) -> int:
	var c: int = 0
	for n: Node in tree.get_nodes_in_group(&"env_door"):
		if n is InteractiveDoor:
			c += 1
	return c


func _combat_state_short(st: CombatEnums.CombatState) -> String:
	match st:
		CombatEnums.CombatState.IDLE: return "IDLE"
		CombatEnums.CombatState.MOVING: return "MOVE"
		CombatEnums.CombatState.STARTUP: return "STARTUP"
		CombatEnums.CombatState.ACTIVE: return "ACTIVE!"
		CombatEnums.CombatState.RECOVERY: return "RECOV"
		CombatEnums.CombatState.GUARDING: return "GUARD"
		CombatEnums.CombatState.PLANTED_SLIP: return "SLIP"
		CombatEnums.CombatState.DODGING: return "DODGE"
		CombatEnums.CombatState.COUNTERING: return "COUNTER"
		CombatEnums.CombatState.COUNTER_WHIFF: return "WHIFF"
		CombatEnums.CombatState.GRAPPLED_VICTIM: return "GRAPPLED"
		CombatEnums.CombatState.STUNNED: return "STUN"
		CombatEnums.CombatState.STRUCTURE_BROKEN: return "BROKEN"
		CombatEnums.CombatState.KNOCKED_DOWN: return "DOWN"
		CombatEnums.CombatState.WALL_SLAMMED: return "WALL!"
		CombatEnums.CombatState.VAULTING: return "PARKOUR"
		CombatEnums.CombatState.TAKEDOWN_ATTACKER, CombatEnums.CombatState.TAKEDOWN_VICTIM: return "FINISHER"
		_: return "DEAD"


func _alert_short(al: CombatEnums.NPCAlertState) -> String:
	match al:
		CombatEnums.NPCAlertState.CONVERSING_IDLE: return "IDLE"
		CombatEnums.NPCAlertState.SUSPICIOUS: return "SUSP"
		CombatEnums.NPCAlertState.CONFRONTING: return "CONFR"
		CombatEnums.NPCAlertState.SHOVE_WARNING: return "SHOVE"
		CombatEnums.NPCAlertState.COMBAT_ALERT: return "COMBAT"
		_: return "KO"


func _role_short(enemy: EnemyAIController) -> String:
	if not enemy.is_combat_active:
		return "WAIT_BOSS" if enemy.is_boss_waiting else _alert_short(enemy.alert_state)
	match enemy.current_role:
		CombatEnums.EnemyTacticalRole.ATTACKER: return "ATTACK"
		CombatEnums.EnemyTacticalRole.SEEK_THROWABLE: return "SEEK_PROP"
		CombatEnums.EnemyTacticalRole.TAUNT_INTIMIDATE: return "TAUNT"
		_: return "STRAFE"


func _personality_short(pers: EnemyAIController.NPCPersonality) -> String:
	match pers:
		EnemyAIController.NPCPersonality.FLANKER: return "FLANK"
		EnemyAIController.NPCPersonality.BRUISER_INTIMIDATOR: return "BRUIS"
		_: return "ANALY"
