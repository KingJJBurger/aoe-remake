extends RefCounted

const UiContext := preload("res://scripts/ui/ui_context.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiNavigation := preload("res://scripts/ui/ui_navigation.gd")


var ui: UiContext
var session: GameSession
var views: SceneViews
var navigation: UiNavigation


func _init(p_ui: UiContext, p_session: GameSession, p_views: SceneViews, p_navigation: UiNavigation) -> void:
	ui = p_ui
	session = p_session
	views = p_views
	navigation = p_navigation


var _drag_start_world: Vector2 = Vector2.ZERO
var _dragging_select: bool = false
var _double_click_select := false
var _idle_cycle_idx: int = 0
var _control_groups: Dictionary = {}  # key 1..9 -> {"units": Array[int], "building": int}
var _last_group_key: int = -1
var _last_group_tap_ms: int = 0
var _touches: Dictionary = {}  # finger_id -> Vector2 (viewport coords)
var _touch_primary_id: int = -1
var _touch_start_screen: Vector2 = Vector2.ZERO
var _touch_start_world: Vector2 = Vector2.ZERO
var _touch_start_ms: int = 0
var _touch_dragged: bool = false
var _touch_long_pressed: bool = false
var _touch_was_pinching: bool = false
var _pinch_prev_dist: float = 0.0
var _pinch_prev_center: Vector2 = Vector2.ZERO
var _last_tap_ms: int = 0
var _last_tap_screen: Vector2 = Vector2.ZERO
var _last_tap_unit_kind: String = ""
var _last_touch_release_ms: int = 0
var _last_touch_release_screen: Vector2 = Vector2.ZERO
var _double_tap_box_armed: bool = false
var _double_tap_box_active: bool = false
var _wall_dragging: bool = false
var _wall_drag_start: Vector2i = Vector2i(-1, -1)
var _wall_chain_segments: int = 0
var _scaled_cursors: Dictionary = {}
var _scaled_cursors_zoom: float = -1.0
var _custom_cursor_mode: String = ""


func _compute_wall_line(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var pts: Array[Vector2i] = []
	var dx := b.x - a.x
	var dy := b.y - a.y
	if abs(dx) >= abs(dy):
		var step := 1 if dx >= 0 else -1
		var len_x: int = mini(abs(dx), 24)
		for i in range(len_x + 1):
			pts.append(Vector2i(a.x + i * step, a.y))
	else:
		var step := 1 if dy >= 0 else -1
		var len_y: int = mini(abs(dy), 24)
		for i in range(len_y + 1):
			pts.append(Vector2i(a.x, a.y + i * step))
	return pts


func _update_wall_line_preview(cur_tile: Vector2i) -> void:
	if not _wall_dragging or views.renderer.build_ghost_kind != 10:
		views.renderer.wall_preview_tiles.clear()
		views.renderer.wall_preview_valid = PackedByteArray()
		return
	var line := _compute_wall_line(_wall_drag_start, cur_tile)
	views.renderer.wall_preview_tiles = line
	var valids := PackedByteArray()
	valids.resize(line.size())
	for i in range(line.size()):
		valids[i] = 1 if session.bridge.can_place_building(10, line[i].x, line[i].y) else 0
	views.renderer.wall_preview_valid = valids


func _commit_wall_line_placement(end_chain: bool = false) -> void:
	var builders := ui.selection.selected_villager_ids()
	if builders.is_empty():
		_cancel_build_ghost()
		return
	var placed := 0
	var packed := PackedInt32Array(builders)
	var last_tile := _wall_drag_start
	for i in range(views.renderer.wall_preview_tiles.size()):
		var wt = views.renderer.wall_preview_tiles[i]
		last_tile = wt
		# Skip the already-placed corner anchor tile on continuation segments
		if _wall_chain_segments > 0 and i == 0 and wt == _wall_drag_start:
			continue
		if session.bridge.can_place_building(10, wt.x, wt.y):
			session.bridge.issue_construct_building_queued(packed, 10, wt.x, wt.y, _wall_chain_segments > 0 or placed > 0 or Input.is_key_pressed(KEY_SHIFT))
			var c = views.renderer.tile_to_iso_elevated(float(wt.x), float(wt.y))
			views.renderer.add_command_marker(c, Color(0.95, 0.85, 0.30))
			placed += 1
	if placed > 0:
		views.audio_mgr.play_sfx("BuildHammer")
		_wall_chain_segments += 1
	elif not end_chain:
		views.audio_mgr.play_sfx("UiError")
	if end_chain:
		_cancel_build_ghost()
		return
	# Keep wall mode active & advance corner/branch anchor to the snapped segment end!
	_wall_dragging = true
	_wall_drag_start = last_tile
	views.renderer.wall_anchor_tile = last_tile
	_update_wall_line_preview(last_tile)
	if views.hint_label != null:
		views.hint_label.text = "Mauer-Bau: Linksklick = nächster Knick | Klick auf letzten Knick = Fertig | ESC = Abbruch"


func _update_build_ghost_hover() -> void:
	if views.renderer.build_ghost_kind < 0 or session.is_touch_ui:
		return
	var tile = views.renderer.iso_to_tile_elevated(views.renderer.get_global_mouse_position())
	views.renderer.build_ghost_tile = tile
	views.renderer.build_ghost_valid = session.bridge.can_place_building(views.renderer.build_ghost_kind, tile.x, tile.y)
	if _wall_dragging and views.renderer.build_ghost_kind == 10:
		_update_wall_line_preview(tile)


func _input(event: InputEvent) -> void:
	if is_instance_valid(ui.dialogs.scenario_editor):
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			ui.dialogs.scenario_editor.queue_free()
			views.canvas_layer.get_viewport().set_input_as_handled()
		return
	# Keybinding capture inside Settings -> Tastenbelegung
	if not ui.preferences.rebinding_action.is_empty() and event is InputEventKey:
		var rk := event as InputEventKey
		if rk.pressed and not rk.echo:
			if rk.keycode == KEY_ESCAPE:
				ui.preferences.rebinding_action = ""
				ui.events.refresh_keybind_buttons_requested.emit()
			elif rk.keycode != KEY_SHIFT and rk.keycode != KEY_CTRL and rk.keycode != KEY_ALT and rk.keycode != KEY_META:
				ui.preferences.keybindings[ui.preferences.rebinding_action] = int(rk.keycode)
				ui.preferences.rebinding_action = ""
				ui.events.refresh_keybind_buttons_requested.emit()
				ui.events.save_encrypted_settings_requested.emit()
				views.audio_mgr.play_sfx("UiClick")
			views.canvas_layer.get_viewport().set_input_as_handled()
		return

	# Allow skipping Intro Video or Loading Screen with ANY key, click, or touch immediately!
	if session.app_screen == GameSession.AppScreen.INTRO_VIDEO:
		if (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
			ui.events.finish_intro_video_requested.emit()
			views.canvas_layer.get_viewport().set_input_as_handled()
		return
	if session.app_screen == GameSession.AppScreen.LOADING and not session.cli_show_loading:
		if (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
			ui.events.complete_loading_screen_requested.emit()
			views.canvas_layer.get_viewport().set_input_as_handled()
		return
	# Auto-dismiss Quick Design/Theme/Audio dropdown whenever clicking back into the game
	if ui.hud.theme_quick_panel != null and ui.hud.theme_quick_panel.visible:
		var is_press := (event is InputEventMouseButton and (event as InputEventMouseButton).pressed) or (event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed)
		if is_press:
			var opt_popup_open := false
			for opt in [ui.hud.theme_quick_gfx_opt, ui.hud.theme_quick_sfx_opt, ui.hud.theme_quick_music_opt, ui.hud.theme_quick_hud_opt]:
				if opt != null and opt.get_popup().visible:
					opt_popup_open = true
					break
			if not opt_popup_open:
				var pos: Vector2 = (event as InputEventMouseButton).position if event is InputEventMouseButton else (event as InputEventScreenTouch).position
				var in_panel = ui.hud.theme_quick_panel.get_global_rect().has_point(pos)
				var in_btn = views.music_btn != null and views.music_btn.get_global_rect().has_point(pos)
				if not in_panel and not in_btn:
					ui.hud.theme_quick_panel.visible = false
	# Auto-dismiss Chat Commands popup when clicking outside it and outside the Befehle button
	if ui.hud.chat_cmds_panel != null and ui.hud.chat_cmds_panel.visible:
		var is_press_c := (event is InputEventMouseButton and (event as InputEventMouseButton).pressed) or (event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed)
		if is_press_c:
			var pos_c: Vector2 = (event as InputEventMouseButton).position if event is InputEventMouseButton else (event as InputEventScreenTouch).position
			var in_cp = ui.hud.chat_cmds_panel.get_global_rect().has_point(pos_c)
			var in_cb = ui.hud.chat_cmds_btn != null and ui.hud.chat_cmds_btn.get_global_rect().has_point(pos_c)
			if not in_cp and not in_cb:
				ui.hud.chat_cmds_panel.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(ui.dialogs.scenario_editor):
		return
	if session.app_screen == GameSession.AppScreen.MAIN_MENU:
		if event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
			navigation.close_requested.emit()
		return

	if session.app_screen != GameSession.AppScreen.IN_GAME or not session.bridge.has_active_world():
		return

	if event is InputEventKey and event.pressed:
		var k := event as InputEventKey
		if k.keycode == KEY_ESCAPE:
			if navigation.any_modal_open() or ui.hud.is_chat_bar_open() or (ui.hud.theme_quick_panel != null and ui.hud.theme_quick_panel.visible):
				navigation.close_requested.emit()
				return
			if views.renderer.build_ghost_kind >= 0 or not ui.hud.command_mode.is_empty():
				_cancel_build_ghost()
				ui.hud.command_mode = ""
				return
			if not views.renderer.selected_unit_ids.is_empty() or views.renderer.selected_building_id >= 0:
				views.renderer.selected_unit_ids.clear()
				views.renderer.selected_building_id = -1
				ui.hud.delete_confirm_until_ms = 0
				ui.events.rebuild_action_panel_requested.emit(true)
				return
			# Replay mode: ESC pauses/resumes replay cleanly (never triggers game pause or summary!)
			if session.bridge.is_replay_active():
				ui.dialogs.replay_paused = not ui.dialogs.replay_paused
				ui.events.update_replay_bar_requested.emit()
				return
			# Post-game map view: ESC re-opens match summary instead of toggling Pause!
			if session.is_match_ended():
				ui.events.open_summary_panel_requested.emit()
				return
			# No selected unit/building and no open HUD modal -> automatically trigger Pause!
			ui.events.pause_toggle_requested.emit()
			return
		if k.keycode == ui.preferences.get_keybind("pause"):
			ui.events.pause_toggle_requested.emit()
			return
		if k.keycode == ui.preferences.get_keybind("menu_settings"):
			if not ui.hud.is_chat_bar_open():
				ui.events.open_settings_requested.emit()
				return
		if k.keycode == ui.preferences.get_keybind("debug_insights"):
			if not navigation.any_modal_open() and not ui.hud.is_chat_bar_open():
				ui.events.set_debug_overlay_requested.emit(not ui.hud.debug_overlay_visible)
				return
		if (k.keycode == ui.preferences.get_keybind("chat") or k.keycode == KEY_KP_ENTER) and not navigation.any_modal_open() and not ui.hud.is_chat_bar_open():
			ui.events.open_discreet_chat_bar_requested.emit()
			return
		if navigation.any_modal_open() or ui.hud.is_chat_bar_open():
			return

		if k.keycode in [KEY_SPACE, KEY_HOME]:
			var tile := session.alert_location(k.keycode == KEY_HOME)
			if tile.x >= 0:
				views.camera.position = views.renderer.tile_to_iso_elevated(tile.x + 0.5, tile.y + 0.5)
				views.audio_mgr.play_sfx("UiClick")
			elif k.keycode == KEY_SPACE:
				navigation.center_requested.emit()
			return

		# Alt+F: Signal Flare placement mode (left-click map or Alt+Click minimap!)
		if k.keycode == KEY_F and k.alt_pressed:
			ui.hud.command_mode = "flare"
			ui.events.toast_requested.emit("Signal-Flare: Linksklick auf Karte oder Alt+Klick auf Minimap!")
			views.audio_mgr.play_sfx("UiClick")
			return

		# Control Groups (Ctrl+1..9 assign units or building, 1..9 recall, double-tap 1..9 centers camera!)
		if k.keycode >= KEY_1 and k.keycode <= KEY_9:
			var grp := int(k.keycode - KEY_0)
			if k.ctrl_pressed:
				_control_groups[grp] = {
					"units": views.renderer.selected_unit_ids.duplicate(),
					"building": views.renderer.selected_building_id,
				}
				ui.events.toast_requested.emit("Gruppe %d gespeichert" % grp)
				views.audio_mgr.play_sfx("UiClick2")
			elif _control_groups.has(grp):
				var entry = _control_groups[grp]
				var live_ids: Array[int] = []
				var sum_pos := Vector2.ZERO
				var live_count := 0
				var saved_units: Array = entry.get("units", []) if (entry is Dictionary) else (entry as Array)
				var saved_bldg: int = int(entry.get("building", -1)) if (entry is Dictionary) else -1
				if not saved_units.is_empty():
					for u in session.latest_snapshot.get("units", []):
						var uid := int(u["id"])
						if saved_units.has(uid):
							live_ids.append(uid)
							sum_pos += views.renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
							live_count += 1
				if not live_ids.is_empty():
					views.renderer.selected_unit_ids = live_ids
					views.renderer.selected_building_id = -1
					ui.events.rebuild_action_panel_requested.emit(true)
					var now_ms := Time.get_ticks_msec()
					if _last_group_key == grp and (now_ms - _last_group_tap_ms) <= 450 and live_count > 0:
						views.camera.position = sum_pos / float(live_count)
					_last_group_key = grp
					_last_group_tap_ms = now_ms
					_play_selected_unit_select()
				elif saved_bldg >= 0:
					for b in session.latest_snapshot.get("buildings", []):
						if int(b["id"]) == saved_bldg:
							views.renderer.selected_unit_ids.clear()
							views.renderer.selected_building_id = saved_bldg
							ui.events.rebuild_action_panel_requested.emit(true)
							var now_ms := Time.get_ticks_msec()
							if _last_group_key == grp and (now_ms - _last_group_tap_ms) <= 450:
								var bt: Dictionary = b["tile"]
								var fp := float(b.get("footprint", 2))
								views.camera.position = views.renderer.tile_to_iso_elevated(float(bt["x"]) + fp * 0.5, float(bt["y"]) + fp * 0.5)
							_last_group_key = grp
							_last_group_tap_ms = now_ms
							views.audio_mgr.play_building_select(str(b["kind"]))
							break
			return

		if k.keycode == KEY_TAB:
			ui.events.multiplayer_toggle_requested.emit()
		elif k.keycode == ui.preferences.get_keybind("center_base"):
			navigation.center_requested.emit()
		elif k.keycode == ui.preferences.get_keybind("idle_villager"):
			_select_next_idle_villager()
		elif k.keycode == ui.preferences.get_keybind("tech_tree") and ui.selection.selected_villager_ids().is_empty():
			ui.events.open_tech_tree_requested.emit()
		elif k.keycode == ui.preferences.get_keybind("diplomacy"):
			ui.events.open_diplomacy_requested.emit()
		elif k.keycode == ui.preferences.get_keybind("attack_move") and not views.renderer.selected_unit_ids.is_empty():
			ui.hud.command_mode = "attack_move"
		elif k.keycode == ui.preferences.get_keybind("patrol") and not views.renderer.selected_unit_ids.is_empty():
			ui.hud.command_mode = "patrol"
		elif k.keycode == ui.preferences.get_keybind("stop") and not views.renderer.selected_unit_ids.is_empty():
			session.bridge.issue_stop_units(PackedInt32Array(views.renderer.selected_unit_ids))
		elif k.keycode == ui.preferences.get_keybind("delete"):
			var del_ids: Array[int] = []
			if not views.renderer.selected_unit_ids.is_empty():
				del_ids = views.renderer.selected_unit_ids.duplicate()
				views.renderer.selected_unit_ids.clear()
			elif views.renderer.selected_building_id >= 0:
				del_ids = [views.renderer.selected_building_id]
				views.renderer.selected_building_id = -1
			if not del_ids.is_empty():
				session.bridge.issue_delete_entities(PackedInt32Array(del_ids))
				ui.events.rebuild_action_panel_requested.emit(true)
		elif k.keycode == ui.preferences.get_keybind("train_villager"):
			_train_at_selected_or_tc(0)
		elif k.keycode == ui.preferences.get_keybind("advance_age"):
			_advance_age_at_tc()
		elif k.keycode == ui.preferences.get_keybind("speed_up") or k.keycode == KEY_KP_ADD:
			if not session.bridge.is_multiplayer_active():
				session.speed_idx = mini(session.speed_idx + 1, 2)
				ui.events.update_speed_button_label_requested.emit()
		elif k.keycode == ui.preferences.get_keybind("speed_down") or k.keycode == KEY_KP_SUBTRACT:
			if not session.bridge.is_multiplayer_active():
				session.speed_idx = maxi(session.speed_idx - 1, 0)
				ui.events.update_speed_button_label_requested.emit()
		else:
			if not ui.selection.selected_villager_ids().is_empty():
				for binfo in ui.hud.BUILD_ECON + ui.hud.BUILD_MIL:
					if int(binfo["key"]) != 0 and k.keycode == int(binfo["key"]):
						_begin_build_ghost(int(binfo["idx"]), int(binfo["fp"]))
						return
		return

	if navigation.any_modal_open() or ui.hud.is_chat_bar_open():
		return

	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_handle_touch_event(event)
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.device == InputEvent.DEVICE_ID_EMULATION:
			return
		var world_pos := _screen_to_world(mb.position)

		# Attack-Move / Patrol / Transport Unload / Rally target click
		if not ui.hud.command_mode.is_empty():
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				_execute_command_mode_at(world_pos)
			elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
				ui.hud.command_mode = ""
			return

		if views.renderer.build_ghost_kind >= 0:
			if views.renderer.build_ghost_kind == 10:
				# Click-to-click wall chain with corners/branches:
				# 1st left-click sets start point; each subsequent left-click builds the segment & adds a corner/branch;
				# left-clicking the last corner again finishes & exits; ESC or right-click cancels!
				var tile = views.renderer.iso_to_tile_elevated(world_pos)
				if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
					if not _wall_dragging:
						_wall_dragging = true
						_wall_drag_start = tile
						_wall_chain_segments = 0
						views.renderer.wall_anchor_tile = tile
						_update_wall_line_preview(tile)
						if views.hint_label != null:
							views.hint_label.text = "Mauer-Bau: Linksklick = nächster Knick | Klick auf Start/Knick = Fertig | ESC = Abbruch"
					elif tile == _wall_drag_start:
						# Clicking the last placed corner/branch again marks the end!
						if _wall_chain_segments == 0:
							_update_wall_line_preview(tile)
							_commit_wall_line_placement(true)
						else:
							views.audio_mgr.play_sfx("UiClick")
							_cancel_build_ghost()
					else:
						_update_wall_line_preview(tile)
						_commit_wall_line_placement(false)
				elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
					_cancel_build_ghost()
				return
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				var tile = views.renderer.iso_to_tile_elevated(world_pos)
				views.renderer.build_ghost_tile = tile
				views.renderer.build_ghost_valid = session.bridge.can_place_building(views.renderer.build_ghost_kind, tile.x, tile.y)
				_confirm_build_placement(Input.is_key_pressed(KEY_SHIFT))
			elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
				_cancel_build_ghost()
			return

		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging_select = true
				_last_tap_unit_kind = ""
				_double_click_select = mb.double_click
				_drag_start_world = world_pos
				views.renderer.drag_box_active = true
				views.renderer.drag_box_rect = Rect2(world_pos, Vector2.ZERO)
			elif _dragging_select:
				_dragging_select = false
				views.renderer.drag_box_active = false
				_select_in_rect(Rect2(_drag_start_world, world_pos - _drag_start_world).abs(), false, _double_click_select)
				ui.events.rebuild_action_panel_requested.emit(true)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			if not session.bridge.is_replay_active():
				_issue_right_click_command(world_pos)
	elif event is InputEventMouseMotion and _dragging_select:
		var mm := event as InputEventMouseMotion
		if mm.device == InputEvent.DEVICE_ID_EMULATION:
			return
		var cur := _screen_to_world(mm.position)
		views.renderer.drag_box_rect = Rect2(_drag_start_world, cur - _drag_start_world).abs()


func _screen_to_world(screen_pos: Vector2) -> Vector2:
	return views.canvas_layer.get_viewport().get_canvas_transform().affine_inverse() * screen_pos


func _is_screen_pos_over_hud(screen_pos: Vector2) -> bool:
	if views.top_bar_bg != null and views.top_bar_bg.visible and views.top_bar_bg.get_global_rect().has_point(screen_pos):
		return true
	if views.bottom_bar != null and views.bottom_bar.visible and views.bottom_bar.get_global_rect().has_point(screen_pos):
		return true
	if ui.hud.touch_deselect_btn != null and ui.hud.touch_deselect_btn.visible and ui.hud.touch_deselect_btn.get_global_rect().has_point(screen_pos):
		return true
	if ui.hud.touch_attack_btn != null and ui.hud.touch_attack_btn.visible and ui.hud.touch_attack_btn.get_global_rect().has_point(screen_pos):
		return true
	if ui.hud.touch_confirm_bar != null and ui.hud.touch_confirm_bar.visible and ui.hud.touch_confirm_bar.get_global_rect().has_point(screen_pos):
		return true
	if ui.hud.touch_toast_panel != null and ui.hud.touch_toast_panel.visible and ui.hud.touch_toast_panel.mouse_filter != Control.MOUSE_FILTER_IGNORE and ui.hud.touch_toast_panel.get_global_rect().has_point(screen_pos):
		return true
	if ui.hud.chat_bar_panel != null and ui.hud.chat_bar_panel.visible and ui.hud.chat_bar_panel.get_global_rect().has_point(screen_pos):
		return true
	if ui.hud.chat_feed_panel != null and ui.hud.chat_feed_panel.visible and ui.hud.chat_feed_panel.mouse_filter != Control.MOUSE_FILTER_IGNORE and ui.hud.chat_feed_panel.get_global_rect().has_point(screen_pos):
		return true
	if ui.hud.chat_cmds_panel != null and ui.hud.chat_cmds_panel.visible and ui.hud.chat_cmds_panel.get_global_rect().has_point(screen_pos):
		return true
	return false


func _clamp_map_tile(tile: Vector2i) -> Vector2i:
	if views.renderer.map_width <= 0 or views.renderer.map_height <= 0:
		return tile
	return Vector2i(clampi(tile.x, 0, views.renderer.map_width - 1), clampi(tile.y, 0, views.renderer.map_height - 1))


func _execute_command_mode_at(world_pos: Vector2) -> void:
	var raw_tile = views.renderer.iso_to_tile_elevated(world_pos)
	var tile := _clamp_map_tile(raw_tile)
	var marker_pos = world_pos if tile == raw_tile else views.renderer.tile_to_iso_elevated(float(tile.x) + 0.5, float(tile.y) + 0.5)
	var packed := PackedInt32Array(views.renderer.selected_unit_ids)
	if ui.hud.command_mode == "sacrifice":
		ui.hud.command_mode = ""
		var nearest_id := -1
		var distance := ui.selection.touch_unit_hit_radius() if session.is_touch_ui else 28.0
		for unit in session.latest_snapshot.get("units", []):
			var point := views.renderer.tile_to_iso_elevated(float(unit.pos_x_milli) / 1000.0, float(unit.pos_y_milli) / 1000.0)
			var d := point.distance_to(world_pos)
			if d < distance:
				distance = d
				nearest_id = int(unit.id)
		var priest := session.bridge.issue_sacrifice_priest(packed, nearest_id)
		if priest < 0:
			views.audio_mgr.play_sfx("UiError")
			ui.events.toast_requested.emit("Nur sichtbare feindliche Einheiten in Reichweite. Priester sind immun.")
		else:
			views.renderer.selected_unit_ids.erase(priest)
			views.renderer.add_target_flash("unit", nearest_id, Color(1.0, 0.84, 0.25))
			ui.events.rebuild_action_panel_requested.emit(true)
		return
	if ui.hud.command_mode == "flare":
		session.bridge.issue_send_flare(tile.x, tile.y)
		views.minimap.add_ping(tile, Color(1.0, 0.88, 0.22), 5.0)
		views.audio_mgr.play_sfx("Flare")
		ui.hud.command_mode = ""
		return
	if ui.hud.command_mode == "rally" and views.renderer.selected_building_id >= 0:
		session.bridge.issue_set_rally_point(views.renderer.selected_building_id, tile.x, tile.y)
		views.renderer.add_command_marker(marker_pos, Color(0.25, 0.90, 1.0))
		views.audio_mgr.play_sfx("UiClick2")
		ui.hud.command_mode = ""
		return
	if ui.hud.command_mode == "attack_move" and not packed.is_empty():
		session.bridge.issue_attack_move(packed, tile.x, tile.y)
		views.renderer.add_command_marker(marker_pos, Color(1.0, 0.30, 0.25))
	elif ui.hud.command_mode == "patrol" and not packed.is_empty():
		session.bridge.issue_patrol(packed, tile.x, tile.y)
		views.renderer.add_command_marker(marker_pos, Color(0.35, 0.85, 1.0))
	elif ui.hud.command_mode == "unload" and not packed.is_empty():
		session.bridge.issue_unload_transport(packed[0], tile.x, tile.y)
		views.renderer.add_command_marker(marker_pos, Color(0.25, 0.95, 0.85))
	_play_selected_unit_move()
	ui.hud.command_mode = ""


func _confirm_build_placement(keep_walls: bool = false) -> bool:
	if views.renderer.build_ghost_kind < 0:
		return false
	var tile = views.renderer.build_ghost_tile
	if not session.bridge.can_place_building(views.renderer.build_ghost_kind, tile.x, tile.y):
		views.renderer.build_ghost_valid = false
		views.audio_mgr.play_sfx("UiError")
		if views.renderer.build_ghost_kind == 16:
			ui.events.toast_requested.emit("Hafen muss an der Küste (flaches Wasser / Strand) platziert werden.")
		elif session.is_touch_ui:
			ui.events.touch_toast_requested.emit("Hier kann nicht gebaut werden (blockiert / zu wenig Platz)")
		else:
			ui.events.toast_requested.emit("Hier kann nicht gebaut werden (Voraussetzung / Platz / Ressourcen prüfen).")
		return false
	var builders := ui.selection.selected_villager_ids()
	if builders.is_empty():
		_cancel_build_ghost()
		return false
	var shift_held := Input.is_key_pressed(KEY_SHIFT)
	session.bridge.issue_construct_building_queued(PackedInt32Array(builders), views.renderer.build_ghost_kind, tile.x, tile.y, shift_held)
	var fp := float(views.renderer.build_ghost_footprint)
	var center = views.renderer.tile_to_iso_elevated(float(tile.x) + fp * 0.5, float(tile.y) + fp * 0.5)
	views.renderer.add_command_marker(center, Color(0.95, 0.85, 0.30))
	views.audio_mgr.play_sfx("BuildHammer")
	if not (shift_held or views.renderer.build_ghost_kind == 10):
		_cancel_build_ghost()
	else:
		views.renderer.build_ghost_valid = false
	return true


func _handle_touch_event(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			if _is_screen_pos_over_hud(st.position):
				return
			_touches[st.index] = st.position
			if _touches.size() == 1:
				_touch_primary_id = st.index
				_touch_start_screen = st.position
				_touch_start_world = _screen_to_world(st.position)
				_touch_start_ms = Time.get_ticks_msec()
				_touch_dragged = false
				_touch_long_pressed = false
				_touch_was_pinching = false
				_double_tap_box_active = false
				var can_arm_box: bool = (views.renderer.build_ghost_kind < 0 and ui.hud.command_mode.is_empty())
				_double_tap_box_armed = can_arm_box and (_touch_start_ms - _last_touch_release_ms) <= 350 and st.position.distance_to(_last_touch_release_screen) <= 64.0
			elif _touches.size() == 2:
				_touch_was_pinching = true
				_touch_dragged = true
				_touch_long_pressed = false
				_double_tap_box_armed = false
				_double_tap_box_active = false
				views.renderer.drag_box_active = false
				var pts := _touches.values()
				var p0: Vector2 = pts[0]
				var p1: Vector2 = pts[1]
				_pinch_prev_dist = p0.distance_to(p1)
				_pinch_prev_center = (p0 + p1) * 0.5
		else:
			if not _touches.has(st.index):
				return
			var was_single := (_touches.size() == 1 and st.index == _touch_primary_id and not _touch_was_pinching)
			_touches.erase(st.index)
			if _touches.size() < 2:
				_pinch_prev_dist = 0.0
			if was_single:
				var end_world := _screen_to_world(st.position)
				if _double_tap_box_active and views.renderer.drag_box_active:
					_double_tap_box_active = false
					_double_tap_box_armed = false
					views.renderer.drag_box_active = false
					var sel_rect := Rect2(_touch_start_world, end_world - _touch_start_world).abs()
					_select_in_rect(sel_rect, true)
					ui.events.rebuild_action_panel_requested.emit(true)
					_last_touch_release_ms = 0
				elif not _touch_dragged and not _touch_long_pressed:
					_double_tap_box_armed = false
					_last_touch_release_ms = Time.get_ticks_msec()
					_last_touch_release_screen = st.position
					_handle_touch_tap(end_world, st.position)
				else:
					_double_tap_box_armed = false
					_last_touch_release_ms = 0
				_touch_primary_id = -1
			elif _touches.is_empty():
				_touch_primary_id = -1
				_touch_was_pinching = false
				_double_tap_box_armed = false
				_double_tap_box_active = false
				views.renderer.drag_box_active = false

	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if not _touches.has(sd.index):
			return
		_touches[sd.index] = sd.position

		if _touches.size() >= 2:
			_touch_was_pinching = true
			_touch_dragged = true
			_double_tap_box_armed = false
			_double_tap_box_active = false
			views.renderer.drag_box_active = false
			var pts := _touches.values()
			var p0: Vector2 = pts[0]
			var p1: Vector2 = pts[1]
			var cur_dist := p0.distance_to(p1)
			var cur_center := (p0 + p1) * 0.5
			if _pinch_prev_dist > 12.0 and cur_dist > 12.0:
				var factor := cur_dist / _pinch_prev_dist
				views.camera.zoom_by_factor(factor, cur_center)
				views.camera.pan_by_screen_delta(cur_center - _pinch_prev_center)
			_pinch_prev_dist = cur_dist
			_pinch_prev_center = cur_center
			return

		if sd.index != _touch_primary_id or _touch_was_pinching:
			return

		var move_dist := sd.position.distance_to(_touch_start_screen)
		if views.renderer.build_ghost_kind >= 0:
			if move_dist > 12.0:
				_touch_dragged = true
				var world_p := _screen_to_world(sd.position)
				var tile = views.renderer.iso_to_tile_elevated(world_p)
				views.renderer.build_ghost_tile = tile
				views.renderer.build_ghost_valid = session.bridge.can_place_building(views.renderer.build_ghost_kind, tile.x, tile.y)
			return

		# Double-tap + hold + drag -> Rectangle box selection!
		if _double_tap_box_armed and move_dist > 12.0:
			_double_tap_box_armed = false
			_double_tap_box_active = true
			_touch_dragged = true
			views.renderer.drag_box_active = true
			var cur_world0 := _screen_to_world(sd.position)
			views.renderer.drag_box_rect = Rect2(_touch_start_world, cur_world0 - _touch_start_world).abs()
			return

		if _double_tap_box_active and views.renderer.drag_box_active:
			var cur_world := _screen_to_world(sd.position)
			views.renderer.drag_box_rect = Rect2(_touch_start_world, cur_world - _touch_start_world).abs()
			return

		if move_dist > 14.0:
			_double_tap_box_armed = false
			_touch_dragged = true
			views.camera.pan_by_screen_delta(sd.relative)


func _process_touch_timers() -> void:
	var now := Time.get_ticks_msec()
	if ui.hud.touch_toast_panel != null and ui.hud.touch_toast_panel.visible and now >= ui.hud.toast_hide_at_ms:
		ui.hud.touch_toast_panel.visible = false
		ui.hud.touch_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	if _touches.size() == 1 and _touch_primary_id >= 0 and not _touch_dragged and not _touch_long_pressed and not _touch_was_pinching and not _double_tap_box_active:
		if views.renderer.build_ghost_kind < 0 and ui.hud.command_mode.is_empty() and not navigation.any_modal_open():
			if now - _touch_start_ms >= 420:
				_touch_long_pressed = true
				_double_tap_box_armed = false
				var world_pos := _screen_to_world(_touch_start_screen)
				if not views.renderer.selected_unit_ids.is_empty() or views.renderer.selected_building_id >= 0:
					_issue_right_click_command(world_pos, true)
					if views.renderer.selected_unit_ids.is_empty() and views.renderer.selected_building_id >= 0:
						ui.events.touch_toast_requested.emit("Sammelpunkt gesetzt!")
				else:
					var tip = ui.entities.describe_entity_at(world_pos, true)
					if not tip.is_empty():
						ui.events.touch_toast_requested.emit(tip)


# An opaque part of a visible resource can extend over unexplored ground.
# The renderer suppresses proximity hits and hidden objects there.
func _gather_visible_overhang(point: Vector2, tile: Vector2i) -> bool:
	var workers := ui.selection.selected_villager_ids()
	if workers.is_empty():
		return false
	var resource: Dictionary = views.renderer.find_nearest_static_resource(point, 0.0, tile)
	if resource.is_empty():
		return false
	var color := Color(1.0, 0.84, 0.25)
	session.bridge.issue_gather_resource(PackedInt32Array(workers), int(resource.id))
	views.renderer.add_command_marker(resource.world_p, color)
	views.renderer.add_target_flash("resource", int(resource.id), color)
	_play_selected_unit_move()
	return true


func _handle_touch_tap(world_pos: Vector2, screen_pos: Vector2) -> void:
	# 1. Active targeted command mode (Attack-Move, Patrol, Unload, Rally)
	if not ui.hud.command_mode.is_empty():
		_execute_command_mode_at(world_pos)
		return

	# 2. Active build placement mode: 1st tap previews tile, 2nd tap on same valid tile confirms!
	if views.renderer.build_ghost_kind >= 0:
		var tile = views.renderer.iso_to_tile_elevated(world_pos)
		if tile == views.renderer.build_ghost_tile and views.renderer.build_ghost_valid:
			_confirm_build_placement(true)
		else:
			views.renderer.build_ghost_tile = tile
			views.renderer.build_ghost_valid = session.bridge.can_place_building(views.renderer.build_ghost_kind, tile.x, tile.y)
			views.audio_mgr.play_sfx("UiClick" if views.renderer.build_ghost_valid else "UiError")
		return

	var local_pid = session.bridge.get_local_player_id()
	var local_team = session.local_player_team()
	var unit_r := ui.selection.touch_unit_hit_radius()
	var res_r := ui.selection.touch_resource_hit_radius()
	var now := Time.get_ticks_msec()
	var raw_tap_tile = views.renderer.iso_to_tile_elevated(world_pos)
	var tap_tile := _clamp_map_tile(raw_tap_tile)

	# Never reveal or interact with hidden resources, artifacts, units, or buildings under unexplored black shroud!
	if not ui.selection.is_tile_explored(tap_tile):
		if _gather_visible_overhang(world_pos, tap_tile):
			return
		if not views.renderer.selected_unit_ids.is_empty():
			var packed_fog := PackedInt32Array(views.renderer.selected_unit_ids)
			var marker_fog = world_pos if tap_tile == raw_tap_tile else views.renderer.tile_to_iso_elevated(float(tap_tile.x) + 0.5, float(tap_tile.y) + 0.5)
			session.bridge.issue_move_units(packed_fog, tap_tile.x, tap_tile.y)
			views.renderer.add_command_marker(marker_fog, Color(0.30, 1.0, 0.45))
			_play_selected_unit_move()
		return

	# Find nearest unit & building at tap position
	var hit_unit: Dictionary = {}
	var best_u_dist := unit_r
	for u in session.latest_snapshot.get("units", []):
		var upos = views.renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		var d = upos.distance_to(world_pos)
		if d < best_u_dist:
			best_u_dist = d
			hit_unit = u

	var hit_building: Dictionary = {}
	var best_b_dist := 999999.0
	for b in session.latest_snapshot.get("buildings", []):
		if str(b["kind"]) == "Farm" and int(b.get("build_percent", 100)) >= 100:
			continue
		var bt: Dictionary = b["tile"]
		var fp := float(b.get("footprint", 2))
		var b_off := (fp - 1.0) * 0.5
		var bpos = views.renderer.tile_to_iso_elevated(float(bt["x"]) + b_off, float(bt["y"]) + b_off)
		var max_r := maxf(fp * 24.0, unit_r)
		var d = bpos.distance_to(world_pos)
		if d <= max_r and d < best_b_dist:
			best_b_dist = d
			hit_building = b

	# 3. Smart Context Tap when OWN UNITS are currently selected
	if not views.renderer.selected_unit_ids.is_empty():
		var packed := PackedInt32Array(views.renderer.selected_unit_ids)
		var priests := ui.selection.selected_unit_ids_of("Priest")
		var vils := ui.selection.selected_villager_ids()
		var fishers := ui.selection.selected_unit_ids_of("FishingBoat")
		var traders := ui.selection.selected_unit_ids_of("TradeBoat")

		if not hit_unit.is_empty():
			var u_owner := int(hit_unit["owner"])
			var u_id := int(hit_unit["id"])
			var u_kind := str(hit_unit["kind"])
			var is_enemy = session.player_team(u_owner) != local_team
			var upos = views.renderer.tile_to_iso_elevated(float(hit_unit["pos_x_milli"]) / 1000.0, float(hit_unit["pos_y_milli"]) / 1000.0)
			if is_enemy:
				if not priests.is_empty():
					session.bridge.issue_heal_or_convert(PackedInt32Array(priests), u_id)
					views.audio_mgr.play_sfx("PriestConvert")
				else:
					session.bridge.issue_attack_target(packed, u_id)
					_play_selected_unit_move()
				views.renderer.add_command_marker(upos, Color(1.0, 0.28, 0.24))
				views.renderer.add_target_flash("unit", u_id, Color(1.0, 0.28, 0.24))
				return
			elif u_owner == local_pid:
				# Board friendly TransportShip if non-ship units are selected
				if u_kind == "TransportShip" and not views.renderer.selected_unit_ids.has(u_id):
					session.bridge.issue_load_transport(packed, u_id)
					views.renderer.add_command_marker(upos, Color(0.25, 0.95, 0.85))
					_play_selected_unit_move()
					return
				# Heal friendly wounded unit if Priest is selected
				if not priests.is_empty() and int(hit_unit["hp"]) < int(hit_unit["max_hp"]) and not views.renderer.selected_unit_ids.has(u_id):
					session.bridge.issue_heal_or_convert(PackedInt32Array(priests), u_id)
					views.renderer.add_command_marker(upos, Color(0.30, 1.0, 0.45))
					views.audio_mgr.play_sfx("PriestHeal")
					return
				# Double-tap own unit -> select all visible own units of same type!
				if _is_double_tap_same_unit(now, screen_pos, u_kind):
					_select_all_visible_units_of_kind(u_kind)
					return
				_select_single_own_unit(u_id, u_kind, now, screen_pos)
				return

		if not hit_building.is_empty():
			var b_owner := int(hit_building["owner"])
			var b_id := int(hit_building["id"])
			var b_kind := str(hit_building["kind"])
			var is_enemy = session.player_team(b_owner) != local_team
			var bt: Dictionary = hit_building["tile"]
			var fp := float(hit_building.get("footprint", 2))
			var b_off := (fp - 1.0) * 0.5
			var bpos = views.renderer.tile_to_iso_elevated(float(bt["x"]) + b_off, float(bt["y"]) + b_off)
			if is_enemy:
				if not priests.is_empty():
					session.bridge.issue_heal_or_convert(PackedInt32Array(priests), b_id)
					views.audio_mgr.play_sfx("PriestConvert")
				else:
					session.bridge.issue_attack_target(packed, b_id)
					_play_selected_unit_move()
				views.renderer.add_command_marker(bpos, Color(1.0, 0.28, 0.24))
				views.renderer.add_target_flash("building", b_id, Color(1.0, 0.28, 0.24))
				return
			if b_kind == "Dock" and not traders.is_empty():
				session.bridge.issue_trade_dock(PackedInt32Array(traders), b_id)
				views.renderer.add_command_marker(bpos, Color(1.0, 0.82, 0.25))
				views.audio_mgr.play_sfx("MarketTrade")
				return
			if b_owner == local_pid:
				if not vils.is_empty() and (int(hit_building["hp"]) < int(hit_building["max_hp"]) or int(hit_building.get("build_percent", 100)) < 100):
					session.bridge.issue_repair_building(PackedInt32Array(vils), b_id)
					views.renderer.add_command_marker(bpos, Color(0.95, 0.85, 0.30))
					views.audio_mgr.play_sfx("BuildHammer")
					return
				views.renderer.selected_unit_ids.clear()
				views.renderer.selected_building_id = b_id
				ui.hud.delete_confirm_until_ms = 0
				views.audio_mgr.play_building_select(b_kind)
				ui.events.rebuild_action_panel_requested.emit(true)
				return

		# Tap a resource / wild animal (Villagers & FishingBoats gather; Military attacks living wild animals!)
		var gatherers: Array[int] = vils + fishers
		var combat_ids: Array[int] = []
		for sid in views.renderer.selected_unit_ids:
			if not vils.has(sid) and not fishers.has(sid) and not traders.has(sid) and not priests.has(sid):
				combat_ids.append(sid)
		var best_rid := -1
		var best_rpos := world_pos
		var best_dist := res_r
		var best_is_live_animal := false
		var best_is_farm := false
		for r in session.latest_snapshot.get("resources", []):
			var rt: Dictionary = r["tile"]
			var r_tile := Vector2i(int(rt["x"]), int(rt["y"]))
			var r_sp := str(r.get("sprite", ""))
			var r_is_hunt := bool(r.get("is_huntable", false))
			if (r_is_hunt and not ui.selection.is_tile_visible(r_tile)) or (not r_is_hunt and not ui.selection.is_tile_explored(r_tile)):
				continue
			var rx := float(r.get("pos_x_milli", int(rt["x"]) * 1000 + 500)) / 1000.0
			var ry := float(r.get("pos_y_milli", int(rt["y"]) * 1000 + 500)) / 1000.0
			var rpos = views.renderer.tile_to_iso_elevated(rx, ry)
			var d = rpos.distance_to(world_pos)
			var farm_hit := r_sp == "ResourceFarmPlot" and absi(tap_tile.x - int(rt["x"])) <= 1 and absi(tap_tile.y - int(rt["y"])) <= 1
			if farm_hit or d < best_dist:
				best_dist = minf(d, best_dist) if farm_hit else d
				best_rid = int(r["id"])
				best_rpos = rpos
				best_is_live_animal = r_is_hunt and bool(r.get("alive", false))
				best_is_farm = r_sp == "ResourceFarmPlot"
		if best_rid < 0:
			var sr_tap = views.renderer.find_nearest_static_resource(world_pos, res_r)
			if not sr_tap.is_empty() and str(sr_tap.get("sprite", "")) != "ResourceTreeStump":
				best_rid = int(sr_tap.get("id", -1))
				best_rpos = sr_tap["world_p"]
				best_is_live_animal = false
				best_is_farm = false
		if best_rid >= 0:
			var acted := false
			var res_gatherers: Array[int] = vils if best_is_farm else gatherers
			if not res_gatherers.is_empty():
				session.bridge.issue_gather_resource(PackedInt32Array(res_gatherers), best_rid)
				acted = true
			if best_is_live_animal and not combat_ids.is_empty():
				session.bridge.issue_attack_target(PackedInt32Array(combat_ids), best_rid)
				acted = true
			if acted:
				var mcol := Color(1.0, 0.28, 0.24) if (best_is_live_animal and gatherers.is_empty()) else Color(1.0, 0.84, 0.25)
				views.renderer.add_command_marker(best_rpos, mcol)
				views.renderer.add_target_flash("resource", best_rid, mcol)
				_play_selected_unit_move()
				return

		# Tap empty ground/water (or beyond map border -> clamp to edge!)
		var raw_tile = views.renderer.iso_to_tile_elevated(world_pos)
		var tile := _clamp_map_tile(raw_tile)
		var marker_pos = world_pos if tile == raw_tile else views.renderer.tile_to_iso_elevated(float(tile.x) + 0.5, float(tile.y) + 0.5)
		session.bridge.issue_move_units(packed, tile.x, tile.y)
		views.renderer.add_command_marker(marker_pos, Color(0.30, 1.0, 0.45))
		_play_selected_unit_move()
		return

	# 4. Nothing or a building selected -> Select own unit / own Artifact / own building / Deselect or inspect
	if not hit_unit.is_empty() and int(hit_unit["owner"]) == local_pid:
		var u_id := int(hit_unit["id"])
		var u_kind := str(hit_unit["kind"])
		if _is_double_tap_same_unit(now, screen_pos, u_kind):
			_select_all_visible_units_of_kind(u_kind)
			return
		_select_single_own_unit(u_id, u_kind, now, screen_pos)
		return

	for a in session.latest_snapshot.get("artifacts", []):
		if a.get("owner") != null and int(a["owner"]) == local_pid:
			var ax := float(a.get("pos_x_milli", int(a["tile"]["x"]) * 1000 + 500)) / 1000.0
			var ay := float(a.get("pos_y_milli", int(a["tile"]["y"]) * 1000 + 500)) / 1000.0
			var apos = views.renderer.tile_to_iso_elevated(ax, ay)
			if apos.distance_to(world_pos) <= unit_r:
				views.renderer.selected_unit_ids.assign([int(a["id"])])
				views.renderer.selected_building_id = -1
				ui.hud.delete_confirm_until_ms = 0
				views.audio_mgr.play_unit_select("Artifact")
				ui.events.rebuild_action_panel_requested.emit(true)
				return

	if not hit_building.is_empty() and int(hit_building["owner"]) == local_pid:
		views.renderer.selected_unit_ids.clear()
		views.renderer.selected_building_id = int(hit_building["id"])
		ui.hud.delete_confirm_until_ms = 0
		views.audio_mgr.play_building_select(str(hit_building["kind"]))
		ui.events.rebuild_action_panel_requested.emit(true)
		return

	if views.renderer.selected_building_id >= 0:
		views.renderer.selected_building_id = -1
		ui.hud.delete_confirm_until_ms = 0
		ui.events.rebuild_action_panel_requested.emit(true)
		return

	var info = ui.entities.describe_entity_at(world_pos, true)
	if not info.is_empty():
		ui.events.touch_toast_requested.emit(info)


func _is_double_tap_same_unit(now_ms: int, screen_pos: Vector2, kind_name: String) -> bool:
	return (now_ms - _last_tap_ms) <= 380 and screen_pos.distance_to(_last_tap_screen) <= 64.0 and _last_tap_unit_kind == kind_name


func _select_single_own_unit(u_id: int, kind_name: String, now_ms: int, screen_pos: Vector2) -> void:
	views.renderer.selected_unit_ids.assign([u_id])
	views.renderer.selected_building_id = -1
	ui.hud.delete_confirm_until_ms = 0
	_last_tap_ms = now_ms
	_last_tap_screen = screen_pos
	_last_tap_unit_kind = kind_name
	views.audio_mgr.play_unit_select(kind_name)
	ui.events.rebuild_action_panel_requested.emit(true)


func _visible_unit_ids(kind_name: String) -> Array[int]:
	var local_pid := session.bridge.get_local_player_id()
	var viewport := views.renderer.get_viewport_rect()
	var to_screen := views.renderer.get_global_transform_with_canvas()
	var picked: Array[int] = []
	for u in session.latest_snapshot.get("units", []):
		if int(u.owner) != local_pid or str(u.kind) != kind_name:
			continue
		var point := to_screen * views.renderer.tile_to_iso_elevated(float(u.pos_x_milli) / 1000.0, float(u.pos_y_milli) / 1000.0)
		if viewport.has_point(point) and not _is_screen_pos_over_hud(point):
			picked.append(int(u.id))
	return picked


func _select_all_visible_units_of_kind(kind_name: String) -> void:
	var picked := _visible_unit_ids(kind_name)
	if not picked.is_empty():
		views.renderer.selected_unit_ids = picked
		views.renderer.selected_building_id = -1
		ui.hud.delete_confirm_until_ms = 0
		_last_tap_unit_kind = ""
		views.audio_mgr.play_unit_select(kind_name)
		ui.events.rebuild_action_panel_requested.emit(true)
		ui.events.touch_toast_requested.emit("%d× %s ausgewählt" % [picked.size(), kind_name])


func _select_next_idle_villager() -> void:
	var local_pid = session.bridge.get_local_player_id()
	var idles: Array[Dictionary] = []
	for u in session.latest_snapshot.get("units", []):
		if ui.selection.is_idle_worker(u, local_pid):
			idles.append(u)
	if idles.is_empty():
		return
	_idle_cycle_idx = _idle_cycle_idx % idles.size()
	var pick := idles[_idle_cycle_idx]
	_idle_cycle_idx += 1
	views.renderer.selected_unit_ids.assign([int(pick["id"])])
	views.renderer.selected_building_id = -1
	views.camera.position = views.renderer.tile_to_iso_elevated(float(pick["pos_x_milli"]) / 1000.0, float(pick["pos_y_milli"]) / 1000.0)
	views.audio_mgr.play_unit_select(str(pick.kind))
	ui.events.rebuild_action_panel_requested.emit(true)


func _select_in_rect(rect: Rect2, touch_mode: bool = false, double_click: bool = false) -> void:
	var local_pid = session.bridge.get_local_player_id()
	var picked: Array[int] = []
	var click_mode := rect.size.length() < (18.0 if touch_mode else 10.0)
	var unit_r := ui.selection.touch_unit_hit_radius() if touch_mode else 28.0
	var nearest: Dictionary = {}
	var nearest_distance := unit_r

	for u in session.latest_snapshot.get("units", []):
		if int(u["owner"]) != local_pid:
			continue
		var p = views.renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		if click_mode:
			var distance: float = p.distance_to(rect.position)
			if distance < nearest_distance:
				nearest = u
				nearest_distance = distance
		elif rect.has_point(p):
			picked.append(int(u["id"]))

	if not nearest.is_empty():
		if double_click:
			picked = _visible_unit_ids(str(nearest.kind))
		if picked.is_empty():
			picked.append(int(nearest.id))

	# Controllable Ancient Artifacts owned by the local player can be selected just like normal units!
	if picked.is_empty() or not click_mode:
		for a in session.latest_snapshot.get("artifacts", []):
			if a.get("owner") == null or int(a["owner"]) != local_pid:
				continue
			var ax := float(a.get("pos_x_milli", int(a["tile"]["x"]) * 1000 + 500)) / 1000.0
			var ay := float(a.get("pos_y_milli", int(a["tile"]["y"]) * 1000 + 500)) / 1000.0
			var ap = views.renderer.tile_to_iso_elevated(ax, ay)
			if click_mode:
				if ap.distance_to(rect.position) <= unit_r:
					picked.append(int(a["id"]))
					break
			elif rect.has_point(ap):
				picked.append(int(a["id"]))

	if not picked.is_empty():
		views.renderer.selected_unit_ids = picked
		views.renderer.selected_building_id = -1
		ui.hud.delete_confirm_until_ms = 0
		_play_selected_unit_select()
		return

	if click_mode:
		for b in session.latest_snapshot.get("buildings", []):
			if int(b["owner"]) != local_pid:
				continue
			var t: Dictionary = b["tile"]
			var fp := float(b.get("footprint", 2))
			var b_off := (fp - 1.0) * 0.5
			var center = views.renderer.tile_to_iso_elevated(float(t["x"]) + b_off, float(t["y"]) + b_off)
			if center.distance_to(rect.position) <= maxf(fp * 24.0, unit_r):
				views.renderer.selected_unit_ids.clear()
				views.renderer.selected_building_id = int(b["id"])
				ui.hud.delete_confirm_until_ms = 0
				views.audio_mgr.play_building_select(str(b["kind"]))
				return

	views.renderer.selected_unit_ids.clear()
	views.renderer.selected_building_id = -1
	ui.hud.delete_confirm_until_ms = 0


func _issue_right_click_command(world_pos: Vector2, touch_mode: bool = false) -> void:
	var raw_tile = views.renderer.iso_to_tile_elevated(world_pos)
	var tile := _clamp_map_tile(raw_tile)
	var marker_pos = world_pos if tile == raw_tile else views.renderer.tile_to_iso_elevated(float(tile.x) + 0.5, float(tile.y) + 0.5)
	var unit_r := ui.selection.touch_unit_hit_radius() if touch_mode else 28.0
	var res_r := ui.selection.touch_resource_hit_radius() if touch_mode else 44.0

	if views.renderer.selected_unit_ids.is_empty() and views.renderer.selected_building_id >= 0:
		session.bridge.issue_set_rally_point(views.renderer.selected_building_id, tile.x, tile.y)
		views.renderer.add_command_marker(marker_pos, Color(0.25, 0.90, 1.0))
		views.audio_mgr.play_sfx("UiClick2")
		return

	if views.renderer.selected_unit_ids.is_empty():
		return

	var local_pid = session.bridge.get_local_player_id()
	var local_team = session.local_player_team()
	var packed := PackedInt32Array(views.renderer.selected_unit_ids)

	# Never leak hidden trees, mines, artifacts, ruins, or enemies inside unexplored black shroud:
	# simply issue a plain move order to the clicked tile (walks to closest reachable point!).
	if not ui.selection.is_tile_explored(tile):
		if _gather_visible_overhang(world_pos, tile):
			return
		session.bridge.issue_move_units(packed, tile.x, tile.y)
		views.renderer.add_command_marker(marker_pos, Color(0.30, 1.0, 0.45))
		_play_selected_unit_move()
		return

	var priests := ui.selection.selected_unit_ids_of("Priest")
	var vils := ui.selection.selected_unit_ids_of("Villager")
	var fishers := ui.selection.selected_unit_ids_of("FishingBoat")
	var traders := ui.selection.selected_unit_ids_of("TradeBoat")

	# 1. Right-click a unit (Friendly TransportShip -> Board! Priest -> Heal/Convert! Enemy -> Attack!)
	for u in session.latest_snapshot.get("units", []):
		var upos = views.renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		if upos.distance_to(world_pos) <= unit_r:
			var uid_hit := int(u["id"])
			var is_enemy = session.player_team(int(u["owner"])) != local_team
			if not is_enemy and int(u["owner"]) == local_pid and str(u["kind"]) == "TransportShip":
				session.bridge.issue_load_transport(packed, uid_hit)
				views.renderer.add_command_marker(upos, Color(0.25, 0.95, 0.85))
				views.renderer.add_target_flash("unit", uid_hit, Color(0.25, 0.95, 0.85))
				_play_selected_unit_move()
				return
			if not priests.is_empty():
				session.bridge.issue_heal_or_convert(PackedInt32Array(priests), uid_hit)
				var pcol := Color(1.0, 0.30, 0.25) if is_enemy else Color(0.30, 1.0, 0.45)
				views.renderer.add_command_marker(upos, pcol)
				views.renderer.add_target_flash("unit", uid_hit, pcol)
				views.audio_mgr.play_sfx("PriestConvert" if is_enemy else "PriestHeal")
				return
			if is_enemy:
				session.bridge.issue_attack_target(packed, uid_hit)
				views.renderer.add_command_marker(upos, Color(1.0, 0.28, 0.24))
				views.renderer.add_target_flash("unit", uid_hit, Color(1.0, 0.28, 0.24))
				_play_selected_unit_move()
				return

	# 2. Right-click a building (TradeBoat -> Dock trade! Enemy -> Attack/Convert! Damaged/unfinished friendly -> Repair/Build!)
	for b in session.latest_snapshot.get("buildings", []):
		if str(b["kind"]) == "Farm" and int(b.get("build_percent", 100)) >= 100:
			continue
		var t: Dictionary = b["tile"]
		var fp := float(b.get("footprint", 2))
		var b_off := (fp - 1.0) * 0.5
		var bpos = views.renderer.tile_to_iso_elevated(float(t["x"]) + b_off, float(t["y"]) + b_off)
		if bpos.distance_to(world_pos) <= maxf(fp * 24.0, unit_r):
			var bid_hit := int(b["id"])
			var is_enemy = session.player_team(int(b["owner"])) != local_team
			if str(b["kind"]) == "Dock" and not traders.is_empty():
				session.bridge.issue_trade_dock(PackedInt32Array(traders), bid_hit)
				views.renderer.add_command_marker(bpos, Color(1.0, 0.84, 0.25))
				views.renderer.add_target_flash("building", bid_hit, Color(1.0, 0.84, 0.25))
				views.audio_mgr.play_sfx("MarketTrade")
				return
			if is_enemy:
				if not priests.is_empty():
					session.bridge.issue_heal_or_convert(PackedInt32Array(priests), bid_hit)
					views.audio_mgr.play_sfx("PriestConvert")
				else:
					session.bridge.issue_attack_target(packed, bid_hit)
					_play_selected_unit_move()
				views.renderer.add_command_marker(bpos, Color(1.0, 0.28, 0.24))
				views.renderer.add_target_flash("building", bid_hit, Color(1.0, 0.28, 0.24))
				return
			elif not vils.is_empty() and (int(b["hp"]) < int(b["max_hp"]) or int(b.get("build_percent", 100)) < 100):
				var append_rep := Input.is_key_pressed(KEY_SHIFT)
				session.bridge.issue_repair_building_queued(PackedInt32Array(vils), bid_hit, append_rep)
				views.renderer.add_command_marker(bpos, Color(0.95, 0.85, 0.30))
				views.renderer.add_target_flash("building", bid_hit, Color(0.95, 0.85, 0.30))
				views.audio_mgr.play_sfx("BuildHammer")
				return

	# 3. Right-click a resource or living wild animal (Villagers/FishingBoats gather; Military attacks living wild animals!)
	var gatherers: Array[int] = vils + fishers
	var combat_ids: Array[int] = []
	for sid in views.renderer.selected_unit_ids:
		if not vils.has(sid) and not fishers.has(sid) and not traders.has(sid) and not priests.has(sid):
			combat_ids.append(sid)
	var best_rid := -1
	var best_rpos := world_pos
	var best_dist := res_r
	var best_is_live_animal := false
	var best_is_farm := false
	for r in session.latest_snapshot.get("resources", []):
		var rt: Dictionary = r["tile"]
		var r_tile := Vector2i(int(rt["x"]), int(rt["y"]))
		var r_sp := str(r.get("sprite", ""))
		var r_is_hunt := bool(r.get("is_huntable", false))
		if (r_is_hunt and not ui.selection.is_tile_visible(r_tile)) or (not r_is_hunt and not ui.selection.is_tile_explored(r_tile)):
			continue
		var rx := float(r.get("pos_x_milli", int(rt["x"]) * 1000 + 500)) / 1000.0
		var ry := float(r.get("pos_y_milli", int(rt["y"]) * 1000 + 500)) / 1000.0
		var rpos = views.renderer.tile_to_iso_elevated(rx, ry)
		var d = rpos.distance_to(world_pos)
		var farm_hit := r_sp == "ResourceFarmPlot" and absi(tile.x - int(rt["x"])) <= 1 and absi(tile.y - int(rt["y"])) <= 1
		if farm_hit or d < best_dist:
			best_dist = minf(d, best_dist) if farm_hit else d
			best_rid = int(r["id"])
			best_rpos = rpos
			best_is_live_animal = r_is_hunt and bool(r.get("alive", false))
			best_is_farm = r_sp == "ResourceFarmPlot"
	if best_rid < 0:
		var sr_rc = views.renderer.find_nearest_static_resource(world_pos, res_r, tile)
		if not sr_rc.is_empty() and str(sr_rc.get("sprite", "")) != "ResourceTreeStump":
			best_rid = int(sr_rc.get("id", -1))
			best_rpos = sr_rc["world_p"]
			best_is_live_animal = false
			best_is_farm = false
	if best_rid >= 0:
		var acted := false
		var res_gatherers: Array[int] = vils if best_is_farm else gatherers
		if not res_gatherers.is_empty():
			session.bridge.issue_gather_resource(PackedInt32Array(res_gatherers), best_rid)
			acted = true
		if best_is_live_animal and not combat_ids.is_empty():
			session.bridge.issue_attack_target(PackedInt32Array(combat_ids), best_rid)
			acted = true
		if acted:
			var mcol := Color(1.0, 0.28, 0.24) if (best_is_live_animal and gatherers.is_empty()) else Color(1.0, 0.84, 0.25)
			views.renderer.add_command_marker(best_rpos, mcol)
			views.renderer.add_target_flash("resource", best_rid, mcol)
			_play_selected_unit_move()
			return

	# 3b. Right-click a visible Ancient Artifact or explored Ruin with own unit(s) -> walk right to it!
	for a in session.latest_snapshot.get("artifacts", []):
		var ax := float(a.get("pos_x_milli", int(a["tile"]["x"]) * 1000 + 500)) / 1000.0
		var ay := float(a.get("pos_y_milli", int(a["tile"]["y"]) * 1000 + 500)) / 1000.0
		var a_tile := Vector2i(int(floor(ax)), int(floor(ay)))
		var a_own_team = a.get("owner") != null and session.player_team(int(a["owner"])) == local_team
		if not a_own_team and not ui.selection.is_tile_visible(a_tile):
			continue
		var apos = views.renderer.tile_to_iso_elevated(ax, ay)
		if apos.distance_to(world_pos) <= res_r and not views.renderer.selected_unit_ids.has(int(a["id"])):
			var at: Dictionary = a["tile"]
			session.bridge.issue_move_units(packed, int(at["x"]), int(at["y"]))
			views.renderer.add_command_marker(apos, Color(1.0, 0.88, 0.25))
			views.renderer.add_target_flash("artifact", int(a["id"]), Color(1.0, 0.88, 0.25))
			_play_selected_unit_move()
			return
	for rn in session.latest_snapshot.get("ruins", []):
		var rnt: Dictionary = rn["tile"]
		if not ui.selection.is_tile_explored(Vector2i(int(rnt["x"]), int(rnt["y"]))):
			continue
		var rnpos = views.renderer.tile_to_iso_elevated(float(rnt["x"]) + 0.5, float(rnt["y"]) + 0.5)
		if rnpos.distance_to(world_pos) <= res_r:
			session.bridge.issue_move_units(packed, int(rnt["x"]), int(rnt["y"]))
			views.renderer.add_command_marker(rnpos, Color(1.0, 0.88, 0.25))
			views.renderer.add_target_flash("ruin", int(rn["id"]), Color(1.0, 0.88, 0.25))
			_play_selected_unit_move()
			return

	# 4. Otherwise Move / Sail (clamped to map border if clicked outside unexplored edge!)
	session.bridge.issue_move_units(packed, tile.x, tile.y)
	views.renderer.add_command_marker(marker_pos, Color(0.30, 1.0, 0.45))
	_play_selected_unit_move()


func _primary_selected_unit_kind() -> String:
	if views.renderer.selected_unit_ids.is_empty():
		return "Villager"
	var first_id: int = views.renderer.selected_unit_ids[0]
	for u in session.latest_snapshot.get("units", []):
		if int(u["id"]) == first_id:
			return str(u["kind"])
	for a in session.latest_snapshot.get("artifacts", []):
		if int(a["id"]) == first_id:
			return "Artifact"
	return "Villager"


func _play_selected_unit_select() -> void:
	views.audio_mgr.play_unit_select(_primary_selected_unit_kind())


func _play_selected_unit_move() -> void:
	views.audio_mgr.play_unit_move(_primary_selected_unit_kind())


func _begin_build_ghost(kind_idx: int, footprint: int) -> void:
	views.renderer.build_ghost_kind = kind_idx
	views.renderer.build_ghost_footprint = footprint
	ui.hud.command_mode = ""
	if session.is_touch_ui:
		var base_tile = views.renderer.iso_to_tile_elevated(views.camera.position)
		var vils := ui.selection.selected_villager_ids()
		if not vils.is_empty():
			for u in session.latest_snapshot.get("units", []):
				if int(u["id"]) == vils[0]:
					base_tile = Vector2i(int(float(u["pos_x_milli"]) / 1000.0), int(float(u["pos_y_milli"]) / 1000.0))
					break
		# Pick a nearby valid tile automatically for instant preview
		var chosen = base_tile
		var found_valid := false
		for off in [Vector2i(2, 1), Vector2i(-2, 1), Vector2i(1, 2), Vector2i(2, -2), Vector2i(-2, -2), Vector2i(0, 3), Vector2i(3, 0), Vector2i(0, 0)]:
			var cand: Vector2i = base_tile + off
			if session.bridge.can_place_building(kind_idx, cand.x, cand.y):
				chosen = cand
				found_valid = true
				break
		views.renderer.build_ghost_tile = chosen
		views.renderer.build_ghost_valid = found_valid
		views.hint_label.text = "Bauplatz auf Karte antippen/ziehen, dann 'Bauen' tippen"
	else:
		views.hint_label.text = "Bauplatz wählen: Linksklick baut | Rechtsklick/ESC Abbruch | Hafen an Küste platzieren"


func _cancel_build_ghost() -> void:
	var was_active = views.renderer.build_ghost_kind >= 0
	views.renderer.build_ghost_kind = -1
	_wall_dragging = false
	_wall_drag_start = Vector2i(-1, -1)
	_wall_chain_segments = 0
	views.renderer.wall_anchor_tile = Vector2i(-1, -1)
	views.renderer.wall_preview_tiles.clear()
	views.renderer.wall_preview_valid = PackedByteArray()
	if was_active:
		ui.events.rebuild_action_panel_requested.emit(true)


func _trigger_delete_selected_with_confirm() -> void:
	var now := Time.get_ticks_msec()
	if now > ui.hud.delete_confirm_until_ms:
		ui.hud.delete_confirm_until_ms = now + 3500
		if session.is_touch_ui:
			ui.events.touch_toast_requested.emit("Nochmals 'Abreißen / Löschen' tippen zum Bestätigen")
		else:
			ui.events.toast_requested.emit("Nochmals auf das Abriss-Symbol klicken zum Bestätigen")
		ui.events.rebuild_action_panel_requested.emit(true)
		return
	ui.hud.delete_confirm_until_ms = 0
	var del_ids: Array[int] = []
	if not views.renderer.selected_unit_ids.is_empty():
		del_ids = views.renderer.selected_unit_ids.duplicate()
		views.renderer.selected_unit_ids.clear()
	elif views.renderer.selected_building_id >= 0:
		del_ids = [views.renderer.selected_building_id]
		views.renderer.selected_building_id = -1
	if not del_ids.is_empty():
		session.bridge.issue_delete_entities(PackedInt32Array(del_ids))
		ui.events.rebuild_action_panel_requested.emit(true)


func _train_at_selected_or_tc(unit_kind_idx: int) -> void:
	if views.renderer.selected_building_id >= 0:
		session.bridge.issue_train_unit(views.renderer.selected_building_id, unit_kind_idx)
		views.audio_mgr.play_sfx("UiClick")
		return
	var local_pid = session.bridge.get_local_player_id()
	for b in session.latest_snapshot.get("buildings", []):
		if int(b["owner"]) == local_pid and str(b["kind"]) == "TownCenter":
			session.bridge.issue_train_unit(int(b["id"]), unit_kind_idx)
			views.audio_mgr.play_sfx("UiClick")
			return


func _advance_age_at_tc() -> void:
	var message := "Kein freies Dorfzentrum oder letztes Zeitalter erreicht"
	for b in session.latest_snapshot.get("buildings", []):
		if int(b.owner) != session.bridge.get_local_player_id() or str(b.kind) != "TownCenter":
			continue
		for row in ui.production.production_rows(int(b.id)):
			if int(row.index) == -1:
				if row.status == "Ready":
					session.bridge.issue_advance_age(int(b.id))
					return
				message = ui.production.production_tip(row)
	ui.events.toast_requested.emit(message)


func _get_scaled_cursor(cursor_key: String) -> Dictionary:
	var ds = ui.layout.display_scale_factor()
	var scale_f := clampf(ui.layout.effective_hud_zoom(), ui.preferences.HUD_ZOOM_MIN, ui.preferences.HUD_ZOOM_MAX * ds)
	if absf(scale_f - _scaled_cursors_zoom) > 0.02:
		_scaled_cursors.clear()
		_scaled_cursors_zoom = scale_f
	if _scaled_cursors.has(cursor_key):
		return _scaled_cursors[cursor_key]
	var raw = views.theme_loader.get_cursor(cursor_key)
	if raw.is_empty():
		return {}
	var tex: Texture2D = raw["texture"]
	var hot: Vector2 = raw["hotspot"]
	if tex == null:
		return {}
	var img := tex.get_image()
	if img == null or img.is_empty():
		return raw
	var nw := clampi(int(round(float(img.get_width()) * scale_f)), 16, 192)
	var nh := clampi(int(round(float(img.get_height()) * scale_f)), 16, 192)
	var scaled_img := img.duplicate()
	scaled_img.resize(nw, nh, Image.INTERPOLATE_NEAREST)
	var out := {
		"texture": ImageTexture.create_from_image(scaled_img),
		"hotspot": Vector2(
			clampf(hot.x * scale_f, 0.0, float(nw - 1)),
			clampf(hot.y * scale_f, 0.0, float(nh - 1))
		),
	}
	_scaled_cursors[cursor_key] = out
	return out


func _apply_custom_cursors() -> void:
	if session.is_touch_ui:
		return
	_custom_cursor_mode = ""
	if not views.theme_loader.is_original():
		for shape in [
			Input.CURSOR_ARROW,
			Input.CURSOR_POINTING_HAND,
			Input.CURSOR_WAIT,
			Input.CURSOR_BUSY,
			Input.CURSOR_CROSS,
			Input.CURSOR_MOVE,
			Input.CURSOR_HELP,
		]:
			Input.set_custom_mouse_cursor(null, shape)
		return
	var pairs := [
		["cursor_arrow", Input.CURSOR_ARROW],
		["cursor_hand", Input.CURSOR_POINTING_HAND],
		["cursor_wait", Input.CURSOR_WAIT],
		["cursor_wait", Input.CURSOR_BUSY],
		["cursor_target", Input.CURSOR_CROSS],
		["cursor_move", Input.CURSOR_MOVE],
		["cursor_help", Input.CURSOR_HELP],
	]
	for pair in pairs:
		var c := _get_scaled_cursor(str(pair[0]))
		if not c.is_empty():
			Input.set_custom_mouse_cursor(c["texture"], int(pair[1]), c["hotspot"])


func _update_dynamic_cursor() -> void:
	if session.is_touch_ui or not views.theme_loader.is_original():
		return
	var want := "cursor_arrow"
	if not navigation.any_modal_open() and not ui.hud.is_chat_bar_open():
		var mpos = views.canvas_layer.get_viewport().get_mouse_position()
		if not _is_screen_pos_over_hud(mpos):
			var hkind := str(views.renderer.hovered_entity.get("kind", ""))
			if views.renderer.build_ghost_kind >= 0 or not ui.hud.command_mode.is_empty():
				want = "cursor_target"
			elif hkind == "artifact":
				# Authentic 1997 Artifact hover cursor: white circle with inward cross arrows (SLP 51000 frame 5)!
				want = "cursor_target"
			elif not views.renderer.selected_unit_ids.is_empty() and not session.latest_snapshot.is_empty():
				if hkind == "unit":
					var uid_h := int(views.renderer.hovered_entity.get("id", -1))
					var local_team = session.local_player_team()
					for u in session.latest_snapshot.get("units", []):
						if int(u["id"]) == uid_h and session.player_team(int(u["owner"])) != local_team:
							want = "cursor_attack"
							break
				elif hkind == "building":
					var bid_h := int(views.renderer.hovered_entity.get("id", -1))
					var local_team = session.local_player_team()
					for b in session.latest_snapshot.get("buildings", []):
						if int(b["id"]) == bid_h and session.player_team(int(b["owner"])) != local_team:
							want = "cursor_attack"
							break
				elif hkind == "resource":
					var rid_h := int(views.renderer.hovered_entity.get("id", -1))
					var is_live_hunt := false
					for r in session.latest_snapshot.get("resources", []):
						if int(r["id"]) == rid_h and bool(r.get("is_huntable", false)) and bool(r.get("alive", false)):
							is_live_hunt = true
							break
					want = "cursor_attack" if is_live_hunt else "cursor_hand"
				elif hkind == "ruin":
					want = "cursor_hand"
	if want == _custom_cursor_mode:
		return
	_custom_cursor_mode = want
	var c := _get_scaled_cursor(want)
	if not c.is_empty():
		Input.set_custom_mouse_cursor(c["texture"], Input.CURSOR_ARROW, c["hotspot"])
