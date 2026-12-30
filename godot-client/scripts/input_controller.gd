extends RefCounted


var app


func _init(main: Node2D) -> void:
	app = main


var _drag_start_world: Vector2 = Vector2.ZERO
var _dragging_select: bool = false
var _idle_cycle_idx: int = 0
var _command_mode: String = ""  # "", "attack_move", "patrol", "unload", "rally", "flare"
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
var _touch_box_mode: bool = false
var _pinch_prev_dist: float = 0.0
var _pinch_prev_center: Vector2 = Vector2.ZERO
var _last_tap_ms: int = 0
var _last_tap_screen: Vector2 = Vector2.ZERO
var _last_tap_unit_kind: String = ""
var _delete_confirm_until_ms: int = 0
var _wall_dragging: bool = false
var _wall_drag_start: Vector2i = Vector2i(-1, -1)
var _wall_chain_segments: int = 0
var _scaled_cursors: Dictionary = {}
var _scaled_cursors_zoom: float = -1.0
var _custom_cursor_mode: String = ""


func _is_tile_explored(tile: Vector2i) -> bool:
	return app.renderer.fog_grid.is_empty() or app.renderer.fog_at(tile.x, tile.y) > 0


func _is_tile_visible(tile: Vector2i) -> bool:
	return app.renderer.fog_grid.is_empty() or app.renderer.fog_at(tile.x, tile.y) == 2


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
	if not _wall_dragging or app.renderer.build_ghost_kind != 10:
		app.renderer.wall_preview_tiles.clear()
		app.renderer.wall_preview_valid = PackedByteArray()
		return
	var line := _compute_wall_line(_wall_drag_start, cur_tile)
	app.renderer.wall_preview_tiles = line
	var valids := PackedByteArray()
	valids.resize(line.size())
	for i in range(line.size()):
		valids[i] = 1 if app.bridge.can_place_building(10, line[i].x, line[i].y) else 0
	app.renderer.wall_preview_valid = valids


func _commit_wall_line_placement(end_chain: bool = false) -> void:
	var builders := _selected_villager_ids()
	if builders.is_empty():
		_cancel_build_ghost()
		return
	var placed := 0
	var packed := PackedInt32Array(builders)
	var last_tile := _wall_drag_start
	for i in range(app.renderer.wall_preview_tiles.size()):
		var wt = app.renderer.wall_preview_tiles[i]
		last_tile = wt
		# Skip the already-placed corner anchor tile on continuation segments
		if _wall_chain_segments > 0 and i == 0 and wt == _wall_drag_start:
			continue
		if app.bridge.can_place_building(10, wt.x, wt.y):
			app.bridge.issue_construct_building_queued(packed, 10, wt.x, wt.y, _wall_chain_segments > 0 or placed > 0 or Input.is_key_pressed(KEY_SHIFT))
			var c = app.renderer.tile_to_iso_elevated(float(wt.x), float(wt.y))
			app.renderer.add_command_marker(c, Color(0.95, 0.85, 0.30))
			placed += 1
	if placed > 0:
		app.audio_mgr.play_sfx("BuildHammer")
		_wall_chain_segments += 1
	elif not end_chain:
		app.audio_mgr.play_sfx("UiError")
	if end_chain:
		_cancel_build_ghost()
		return
	# Keep wall mode active & advance corner/branch anchor to the snapped segment end!
	_wall_dragging = true
	_wall_drag_start = last_tile
	app.renderer.wall_anchor_tile = last_tile
	_update_wall_line_preview(last_tile)
	if app.hint_label != null:
		app.hint_label.text = "Mauer-Bau: Linksklick = nächster Knick | Klick auf letzten Knick = Fertig | ESC = Abbruch"


func _update_build_ghost_hover() -> void:
	if app.renderer.build_ghost_kind < 0 or app._is_touch_ui:
		return
	var tile = app.renderer.iso_to_tile_elevated(app.get_global_mouse_position())
	app.renderer.build_ghost_tile = tile
	app.renderer.build_ghost_valid = app.bridge.can_place_building(app.renderer.build_ghost_kind, tile.x, tile.y)
	if _wall_dragging and app.renderer.build_ghost_kind == 10:
		_update_wall_line_preview(tile)


func _input(event: InputEvent) -> void:
	if is_instance_valid(app.setup_dialog._scenario_editor):
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			app.setup_dialog._scenario_editor.queue_free()
			app.get_viewport().set_input_as_handled()
		return
	# Keybinding capture inside Settings -> Tastenbelegung
	if not app.settings._rebinding_action.is_empty() and event is InputEventKey:
		var rk := event as InputEventKey
		if rk.pressed and not rk.echo:
			if rk.keycode == KEY_ESCAPE:
				app.settings._rebinding_action = ""
				app.settings._refresh_keybind_buttons()
			elif rk.keycode != KEY_SHIFT and rk.keycode != KEY_CTRL and rk.keycode != KEY_ALT and rk.keycode != KEY_META:
				app.settings._keybindings[app.settings._rebinding_action] = int(rk.keycode)
				app.settings._rebinding_action = ""
				app.settings._refresh_keybind_buttons()
				app.settings._save_encrypted_settings()
				app.audio_mgr.play_sfx("UiClick")
			app.get_viewport().set_input_as_handled()
		return

	# Allow skipping Intro Video or Loading Screen with ANY key, click, or touch immediately!
	if app._app_screen == app.AppScreen.INTRO_VIDEO:
		if (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
			app.menu_screens._finish_intro_video()
			app.get_viewport().set_input_as_handled()
		return
	if app._app_screen == app.AppScreen.LOADING and not app._cli_show_loading:
		if (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
			app.menu_screens._complete_loading_screen()
			app.get_viewport().set_input_as_handled()
		return
	# Auto-dismiss Quick Design/Theme/Audio dropdown whenever clicking back into the game
	if app.hud._theme_quick_panel != null and app.hud._theme_quick_panel.visible:
		var is_press := (event is InputEventMouseButton and (event as InputEventMouseButton).pressed) or (event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed)
		if is_press:
			var opt_popup_open := false
			for opt in [app.hud._theme_quick_gfx_opt, app.hud._theme_quick_sfx_opt, app.hud._theme_quick_music_opt, app.hud._theme_quick_hud_opt]:
				if opt != null and opt.get_popup().visible:
					opt_popup_open = true
					break
			if not opt_popup_open:
				var pos: Vector2 = (event as InputEventMouseButton).position if event is InputEventMouseButton else (event as InputEventScreenTouch).position
				var in_panel = app.hud._theme_quick_panel.get_global_rect().has_point(pos)
				var in_btn = app.music_btn != null and app.music_btn.get_global_rect().has_point(pos)
				if not in_panel and not in_btn:
					app.hud._theme_quick_panel.visible = false
	# Auto-dismiss Chat Commands popup when clicking outside it and outside the Befehle button
	if app.chat_ui._chat_cmds_panel != null and app.chat_ui._chat_cmds_panel.visible:
		var is_press_c := (event is InputEventMouseButton and (event as InputEventMouseButton).pressed) or (event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed)
		if is_press_c:
			var pos_c: Vector2 = (event as InputEventMouseButton).position if event is InputEventMouseButton else (event as InputEventScreenTouch).position
			var in_cp = app.chat_ui._chat_cmds_panel.get_global_rect().has_point(pos_c)
			var in_cb = app.chat_ui._chat_cmds_btn != null and app.chat_ui._chat_cmds_btn.get_global_rect().has_point(pos_c)
			if not in_cp and not in_cb:
				app.chat_ui._chat_cmds_panel.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(app.setup_dialog._scenario_editor):
		return
	if app._app_screen == app.AppScreen.MAIN_MENU:
		if event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
			app._close_all_modals()
		return

	if app._app_screen != app.AppScreen.IN_GAME or not app.bridge.has_active_world():
		return

	if event is InputEventKey and event.pressed:
		var k := event as InputEventKey
		if k.keycode == KEY_ESCAPE:
			if app._any_modal_open() or app.chat_ui._is_chat_bar_open() or (app.hud._theme_quick_panel != null and app.hud._theme_quick_panel.visible):
				app._close_all_modals()
				return
			if app.renderer.build_ghost_kind >= 0 or not _command_mode.is_empty():
				_cancel_build_ghost()
				_command_mode = ""
				return
			if not app.renderer.selected_unit_ids.is_empty() or app.renderer.selected_building_id >= 0:
				app.renderer.selected_unit_ids.clear()
				app.renderer.selected_building_id = -1
				_delete_confirm_until_ms = 0
				app.action_panel._rebuild_action_panel(true)
				return
			# Replay mode: ESC pauses/resumes replay cleanly (never triggers game pause or summary!)
			if app.bridge.is_replay_active():
				app.results._replay_paused = not app.results._replay_paused
				app.results._update_replay_bar()
				return
			# Post-game map view: ESC re-opens match summary instead of toggling Pause!
			if app._is_match_ended():
				app.results._open_summary_panel()
				return
			# No selected unit/building and no open HUD modal -> automatically trigger Pause!
			app.hud._on_pause_pressed()
			return
		if k.keycode == app.settings._get_keybind("pause"):
			app.hud._on_pause_pressed()
			return
		if k.keycode == app.settings._get_keybind("menu_settings"):
			if not app.chat_ui._is_chat_bar_open():
				app.settings._on_settings_pressed()
				return
		if k.keycode == app.settings._get_keybind("debug_insights"):
			if not app._any_modal_open() and not app.chat_ui._is_chat_bar_open():
				app.hud._set_debug_overlay(not app.hud._debug_overlay_visible)
				return
		if (k.keycode == app.settings._get_keybind("chat") or k.keycode == KEY_KP_ENTER) and not app._any_modal_open() and not app.chat_ui._is_chat_bar_open():
			app.chat_ui._open_discreet_chat_bar()
			return
		if app._any_modal_open() or app.chat_ui._is_chat_bar_open():
			return

		# Spacebar: Jump camera to last alert/attack/event (authentic AoE 1 shortcut!)
		if k.keycode == KEY_SPACE:
			if app._last_alert_tile.x >= 0:
				app.camera.position = app.renderer.tile_to_iso_elevated(float(app._last_alert_tile.x) + 0.5, float(app._last_alert_tile.y) + 0.5)
				app.audio_mgr.play_sfx("UiClick")
			else:
				app._center_camera_on_player_base()
			return

		# Alt+F: Signal Flare placement mode (left-click map or Alt+Click minimap!)
		if k.keycode == KEY_F and k.alt_pressed:
			_command_mode = "flare"
			app.hud._show_toast("Signal-Flare: Linksklick auf Karte oder Alt+Klick auf Minimap!")
			app.audio_mgr.play_sfx("UiClick")
			return

		# Control Groups (Ctrl+1..9 assign units or building, 1..9 recall, double-tap 1..9 centers camera!)
		if k.keycode >= KEY_1 and k.keycode <= KEY_9:
			var grp := int(k.keycode - KEY_0)
			if k.ctrl_pressed:
				_control_groups[grp] = {
					"units": app.renderer.selected_unit_ids.duplicate(),
					"building": app.renderer.selected_building_id,
				}
				app.hud._show_toast("Gruppe %d gespeichert" % grp)
				app.audio_mgr.play_sfx("UiClick2")
			elif _control_groups.has(grp):
				var entry = _control_groups[grp]
				var live_ids: Array[int] = []
				var sum_pos := Vector2.ZERO
				var live_count := 0
				var saved_units: Array = entry.get("units", []) if (entry is Dictionary) else (entry as Array)
				var saved_bldg: int = int(entry.get("building", -1)) if (entry is Dictionary) else -1
				if not saved_units.is_empty():
					for u in app._latest_snapshot.get("units", []):
						var uid := int(u["id"])
						if saved_units.has(uid):
							live_ids.append(uid)
							sum_pos += app.renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
							live_count += 1
				if not live_ids.is_empty():
					app.renderer.selected_unit_ids = live_ids
					app.renderer.selected_building_id = -1
					app.action_panel._rebuild_action_panel(true)
					var now_ms := Time.get_ticks_msec()
					if _last_group_key == grp and (now_ms - _last_group_tap_ms) <= 450 and live_count > 0:
						app.camera.position = sum_pos / float(live_count)
					_last_group_key = grp
					_last_group_tap_ms = now_ms
					_play_selected_unit_select()
				elif saved_bldg >= 0:
					for b in app._latest_snapshot.get("buildings", []):
						if int(b["id"]) == saved_bldg:
							app.renderer.selected_unit_ids.clear()
							app.renderer.selected_building_id = saved_bldg
							app.action_panel._rebuild_action_panel(true)
							var now_ms := Time.get_ticks_msec()
							if _last_group_key == grp and (now_ms - _last_group_tap_ms) <= 450:
								var bt: Dictionary = b["tile"]
								var fp := float(b.get("footprint", 2))
								app.camera.position = app.renderer.tile_to_iso_elevated(float(bt["x"]) + fp * 0.5, float(bt["y"]) + fp * 0.5)
							_last_group_key = grp
							_last_group_tap_ms = now_ms
							app.audio_mgr.play_building_select(str(b["kind"]))
							break
			return

		if k.keycode == KEY_TAB:
			app.lobby_ui._on_toggle_mp_pressed()
		elif k.keycode == app.settings._get_keybind("center_base"):
			app._center_camera_on_player_base()
		elif k.keycode == app.settings._get_keybind("idle_villager"):
			_select_next_idle_villager()
		elif k.keycode == app.settings._get_keybind("tech_tree") and _selected_villager_ids().is_empty():
			app.tech_tree._on_tech_tree_pressed()
		elif k.keycode == app.settings._get_keybind("diplomacy"):
			app.diplomacy._on_diplomacy_pressed()
		elif k.keycode == app.settings._get_keybind("attack_move") and not app.renderer.selected_unit_ids.is_empty():
			_command_mode = "attack_move"
		elif k.keycode == app.settings._get_keybind("patrol") and not app.renderer.selected_unit_ids.is_empty():
			_command_mode = "patrol"
		elif k.keycode == app.settings._get_keybind("stop") and not app.renderer.selected_unit_ids.is_empty():
			app.bridge.issue_stop_units(PackedInt32Array(app.renderer.selected_unit_ids))
		elif k.keycode == app.settings._get_keybind("delete"):
			var del_ids: Array[int] = []
			if not app.renderer.selected_unit_ids.is_empty():
				del_ids = app.renderer.selected_unit_ids.duplicate()
				app.renderer.selected_unit_ids.clear()
			elif app.renderer.selected_building_id >= 0:
				del_ids = [app.renderer.selected_building_id]
				app.renderer.selected_building_id = -1
			if not del_ids.is_empty():
				app.bridge.issue_delete_entities(PackedInt32Array(del_ids))
				app.action_panel._rebuild_action_panel(true)
		elif k.keycode == app.settings._get_keybind("train_villager"):
			_train_at_selected_or_tc(0)
		elif k.keycode == app.settings._get_keybind("advance_age"):
			_advance_age_at_tc()
		elif k.keycode == app.settings._get_keybind("speed_up") or k.keycode == KEY_KP_ADD:
			app._speed_idx = mini(app._speed_idx + 1, 2)
			app.hud._update_speed_button_label()
		elif k.keycode == app.settings._get_keybind("speed_down") or k.keycode == KEY_KP_SUBTRACT:
			app._speed_idx = maxi(app._speed_idx - 1, 0)
			app.hud._update_speed_button_label()
		else:
			if not _selected_villager_ids().is_empty():
				for binfo in app.action_panel.BUILD_ECON + app.action_panel.BUILD_MIL:
					if int(binfo["key"]) != 0 and k.keycode == int(binfo["key"]):
						_begin_build_ghost(int(binfo["idx"]), int(binfo["fp"]))
						return
		return

	if app._any_modal_open() or app.chat_ui._is_chat_bar_open():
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
		if not _command_mode.is_empty():
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				_execute_command_mode_at(world_pos)
			elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
				_command_mode = ""
			return

		if app.renderer.build_ghost_kind >= 0:
			if app.renderer.build_ghost_kind == 10:
				# Click-to-click wall chain with corners/branches:
				# 1st left-click sets start point; each subsequent left-click builds the segment & adds a corner/branch;
				# left-clicking the last corner again finishes & exits; ESC or right-click cancels!
				var tile = app.renderer.iso_to_tile_elevated(world_pos)
				if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
					if not _wall_dragging:
						_wall_dragging = true
						_wall_drag_start = tile
						_wall_chain_segments = 0
						app.renderer.wall_anchor_tile = tile
						_update_wall_line_preview(tile)
						if app.hint_label != null:
							app.hint_label.text = "Mauer-Bau: Linksklick = nächster Knick | Klick auf Start/Knick = Fertig | ESC = Abbruch"
					elif tile == _wall_drag_start:
						# Clicking the last placed corner/branch again marks the end!
						if _wall_chain_segments == 0:
							_update_wall_line_preview(tile)
							_commit_wall_line_placement(true)
						else:
							app.audio_mgr.play_sfx("UiClick")
							_cancel_build_ghost()
					else:
						_update_wall_line_preview(tile)
						_commit_wall_line_placement(false)
				elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
					_cancel_build_ghost()
				return
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				var tile = app.renderer.iso_to_tile_elevated(world_pos)
				app.renderer.build_ghost_tile = tile
				app.renderer.build_ghost_valid = app.bridge.can_place_building(app.renderer.build_ghost_kind, tile.x, tile.y)
				_confirm_build_placement(Input.is_key_pressed(KEY_SHIFT))
			elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
				_cancel_build_ghost()
			return

		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging_select = true
				_drag_start_world = world_pos
				app.renderer.drag_box_active = true
				app.renderer.drag_box_rect = Rect2(world_pos, Vector2.ZERO)
			elif _dragging_select:
				_dragging_select = false
				app.renderer.drag_box_active = false
				_select_in_rect(Rect2(_drag_start_world, world_pos - _drag_start_world).abs())
				app.action_panel._rebuild_action_panel(true)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			if not app.bridge.is_replay_active():
				_issue_right_click_command(world_pos)
	elif event is InputEventMouseMotion and _dragging_select:
		var mm := event as InputEventMouseMotion
		if mm.device == InputEvent.DEVICE_ID_EMULATION:
			return
		var cur := _screen_to_world(mm.position)
		app.renderer.drag_box_rect = Rect2(_drag_start_world, cur - _drag_start_world).abs()


func _screen_to_world(screen_pos: Vector2) -> Vector2:
	return app.get_viewport().get_canvas_transform().affine_inverse() * screen_pos


func _is_screen_pos_over_hud(screen_pos: Vector2) -> bool:
	if app.top_bar_bg != null and app.top_bar_bg.visible and app.top_bar_bg.get_global_rect().has_point(screen_pos):
		return true
	if app.bottom_bar != null and app.bottom_bar.visible and app.bottom_bar.get_global_rect().has_point(screen_pos):
		return true
	if app.mobile_hud._touch_rail != null and app.mobile_hud._touch_rail.visible and app.mobile_hud._touch_rail.get_global_rect().has_point(screen_pos):
		return true
	if app.mobile_hud._touch_confirm_bar != null and app.mobile_hud._touch_confirm_bar.visible and app.mobile_hud._touch_confirm_bar.get_global_rect().has_point(screen_pos):
		return true
	return false


func _clamp_map_tile(tile: Vector2i) -> Vector2i:
	if app.renderer.map_width <= 0 or app.renderer.map_height <= 0:
		return tile
	return Vector2i(clampi(tile.x, 0, app.renderer.map_width - 1), clampi(tile.y, 0, app.renderer.map_height - 1))


func _execute_command_mode_at(world_pos: Vector2) -> void:
	var raw_tile = app.renderer.iso_to_tile_elevated(world_pos)
	var tile := _clamp_map_tile(raw_tile)
	var marker_pos = world_pos if tile == raw_tile else app.renderer.tile_to_iso_elevated(float(tile.x) + 0.5, float(tile.y) + 0.5)
	var packed := PackedInt32Array(app.renderer.selected_unit_ids)
	if _command_mode == "flare":
		app.bridge.issue_send_flare(tile.x, tile.y)
		app.minimap.add_ping(tile, Color(1.0, 0.88, 0.22), 5.0)
		app.audio_mgr.play_sfx("Flare")
		_command_mode = ""
		return
	if _command_mode == "rally" and app.renderer.selected_building_id >= 0:
		app.bridge.issue_set_rally_point(app.renderer.selected_building_id, tile.x, tile.y)
		app.renderer.add_command_marker(marker_pos, Color(0.25, 0.90, 1.0))
		app.audio_mgr.play_sfx("UiClick2")
		_command_mode = ""
		return
	if _command_mode == "attack_move" and not packed.is_empty():
		app.bridge.issue_attack_move(packed, tile.x, tile.y)
		app.renderer.add_command_marker(marker_pos, Color(1.0, 0.30, 0.25))
	elif _command_mode == "patrol" and not packed.is_empty():
		app.bridge.issue_patrol(packed, tile.x, tile.y)
		app.renderer.add_command_marker(marker_pos, Color(0.35, 0.85, 1.0))
	elif _command_mode == "unload" and not packed.is_empty():
		app.bridge.issue_unload_transport(packed[0], tile.x, tile.y)
		app.renderer.add_command_marker(marker_pos, Color(0.25, 0.95, 0.85))
	_play_selected_unit_move()
	_command_mode = ""


func _confirm_build_placement(keep_walls: bool = false) -> bool:
	if app.renderer.build_ghost_kind < 0:
		return false
	var tile = app.renderer.build_ghost_tile
	if not app.bridge.can_place_building(app.renderer.build_ghost_kind, tile.x, tile.y):
		app.renderer.build_ghost_valid = false
		app.audio_mgr.play_sfx("UiError")
		if app.renderer.build_ghost_kind == 16:
			app.hud._show_toast("Hafen muss an der Küste (flaches Wasser / Strand) platziert werden.")
		elif app._is_touch_ui:
			app.mobile_hud._show_touch_toast("Hier kann nicht gebaut werden (blockiert / zu wenig Platz)")
		else:
			app.hud._show_toast("Hier kann nicht gebaut werden (Voraussetzung / Platz / Ressourcen prüfen).")
		return false
	var builders := _selected_villager_ids()
	if builders.is_empty():
		_cancel_build_ghost()
		return false
	var shift_held := Input.is_key_pressed(KEY_SHIFT)
	app.bridge.issue_construct_building_queued(PackedInt32Array(builders), app.renderer.build_ghost_kind, tile.x, tile.y, shift_held)
	var fp := float(app.renderer.build_ghost_footprint)
	var center = app.renderer.tile_to_iso_elevated(float(tile.x) + fp * 0.5, float(tile.y) + fp * 0.5)
	app.renderer.add_command_marker(center, Color(0.95, 0.85, 0.30))
	app.audio_mgr.play_sfx("BuildHammer")
	if not (shift_held or app.renderer.build_ghost_kind == 10):
		_cancel_build_ghost()
	else:
		app.renderer.build_ghost_valid = false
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
				if _touch_box_mode and app.renderer.build_ghost_kind < 0 and _command_mode.is_empty():
					app.renderer.drag_box_active = true
					app.renderer.drag_box_rect = Rect2(_touch_start_world, Vector2.ZERO)
			elif _touches.size() == 2:
				_touch_was_pinching = true
				_touch_dragged = true
				_touch_long_pressed = false
				app.renderer.drag_box_active = false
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
				if _touch_box_mode and app.renderer.drag_box_active:
					app.renderer.drag_box_active = false
					var sel_rect := Rect2(_touch_start_world, end_world - _touch_start_world).abs()
					_select_in_rect(sel_rect, true)
					_touch_box_mode = false
					app.action_panel._rebuild_action_panel(true)
				elif not _touch_dragged and not _touch_long_pressed:
					_handle_touch_tap(end_world, st.position)
				_touch_primary_id = -1
			elif _touches.is_empty():
				_touch_primary_id = -1
				_touch_was_pinching = false
				app.renderer.drag_box_active = false

	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if not _touches.has(sd.index):
			return
		_touches[sd.index] = sd.position

		if _touches.size() >= 2:
			_touch_was_pinching = true
			_touch_dragged = true
			app.renderer.drag_box_active = false
			var pts := _touches.values()
			var p0: Vector2 = pts[0]
			var p1: Vector2 = pts[1]
			var cur_dist := p0.distance_to(p1)
			var cur_center := (p0 + p1) * 0.5
			if _pinch_prev_dist > 12.0 and cur_dist > 12.0:
				var factor := cur_dist / _pinch_prev_dist
				app.camera.zoom_by_factor(factor, cur_center)
				app.camera.pan_by_screen_delta(cur_center - _pinch_prev_center)
			_pinch_prev_dist = cur_dist
			_pinch_prev_center = cur_center
			return

		if sd.index != _touch_primary_id or _touch_was_pinching:
			return

		var move_dist := sd.position.distance_to(_touch_start_screen)
		if app.renderer.build_ghost_kind >= 0:
			if move_dist > 12.0:
				_touch_dragged = true
				var world_p := _screen_to_world(sd.position)
				var tile = app.renderer.iso_to_tile_elevated(world_p)
				app.renderer.build_ghost_tile = tile
				app.renderer.build_ghost_valid = app.bridge.can_place_building(app.renderer.build_ghost_kind, tile.x, tile.y)
			return

		if _touch_box_mode and app.renderer.drag_box_active:
			if move_dist > 8.0:
				_touch_dragged = true
			var cur_world := _screen_to_world(sd.position)
			app.renderer.drag_box_rect = Rect2(_touch_start_world, cur_world - _touch_start_world).abs()
			return

		if move_dist > 14.0:
			_touch_dragged = true
			app.camera.pan_by_screen_delta(sd.relative)


func _process_touch_timers() -> void:
	var now := Time.get_ticks_msec()
	if app.mobile_hud._touch_toast_panel != null and app.mobile_hud._touch_toast_panel.visible and now >= app.mobile_hud._toast_hide_at_ms:
		app.mobile_hud._touch_toast_panel.visible = false

	if _touches.size() == 1 and _touch_primary_id >= 0 and not _touch_dragged and not _touch_long_pressed and not _touch_was_pinching:
		if app.renderer.build_ghost_kind < 0 and _command_mode.is_empty() and not _touch_box_mode and not app._any_modal_open():
			if now - _touch_start_ms >= 420:
				_touch_long_pressed = true
				var world_pos := _screen_to_world(_touch_start_screen)
				if not app.renderer.selected_unit_ids.is_empty() or app.renderer.selected_building_id >= 0:
					_issue_right_click_command(world_pos, true)
					if app.renderer.selected_unit_ids.is_empty() and app.renderer.selected_building_id >= 0:
						app.mobile_hud._show_touch_toast("Sammelpunkt gesetzt!")
				else:
					var tip = app.tooltips._describe_entity_at(world_pos, true)
					if not tip.is_empty():
						app.mobile_hud._show_touch_toast(tip)


# An opaque part of a visible resource can extend over unexplored ground.
# The renderer suppresses proximity hits and hidden objects there.
func _gather_visible_overhang(point: Vector2, tile: Vector2i) -> bool:
	var workers := _selected_villager_ids()
	if workers.is_empty():
		return false
	var resource: Dictionary = app.renderer.find_nearest_static_resource(point, 0.0, tile)
	if resource.is_empty():
		return false
	var color := Color(1.0, 0.84, 0.25)
	app.bridge.issue_gather_resource(PackedInt32Array(workers), int(resource.id))
	app.renderer.add_command_marker(resource.world_p, color)
	app.renderer.add_target_flash("resource", int(resource.id), color)
	_play_selected_unit_move()
	return true


func _handle_touch_tap(world_pos: Vector2, screen_pos: Vector2) -> void:
	# 1. Active targeted command mode (Attack-Move, Patrol, Unload, Rally)
	if not _command_mode.is_empty():
		_execute_command_mode_at(world_pos)
		return

	# 2. Active build placement mode: 1st tap previews tile, 2nd tap on same valid tile confirms!
	if app.renderer.build_ghost_kind >= 0:
		var tile = app.renderer.iso_to_tile_elevated(world_pos)
		if tile == app.renderer.build_ghost_tile and app.renderer.build_ghost_valid:
			_confirm_build_placement(true)
		else:
			app.renderer.build_ghost_tile = tile
			app.renderer.build_ghost_valid = app.bridge.can_place_building(app.renderer.build_ghost_kind, tile.x, tile.y)
			app.audio_mgr.play_sfx("UiClick" if app.renderer.build_ghost_valid else "UiError")
		return

	var local_pid = app.bridge.get_local_player_id()
	var local_team = app._local_player_team()
	var unit_r := _touch_unit_hit_radius()
	var res_r := _touch_resource_hit_radius()
	var now := Time.get_ticks_msec()
	var raw_tap_tile = app.renderer.iso_to_tile_elevated(world_pos)
	var tap_tile := _clamp_map_tile(raw_tap_tile)

	# Never reveal or interact with hidden resources, artifacts, units, or buildings under unexplored black shroud!
	if not _is_tile_explored(tap_tile):
		if _gather_visible_overhang(world_pos, tap_tile):
			return
		if not app.renderer.selected_unit_ids.is_empty():
			var packed_fog := PackedInt32Array(app.renderer.selected_unit_ids)
			var marker_fog = world_pos if tap_tile == raw_tap_tile else app.renderer.tile_to_iso_elevated(float(tap_tile.x) + 0.5, float(tap_tile.y) + 0.5)
			app.bridge.issue_move_units(packed_fog, tap_tile.x, tap_tile.y)
			app.renderer.add_command_marker(marker_fog, Color(0.30, 1.0, 0.45))
			_play_selected_unit_move()
		return

	# Find nearest unit & building at tap position
	var hit_unit: Dictionary = {}
	var best_u_dist := unit_r
	for u in app._latest_snapshot.get("units", []):
		var upos = app.renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		var d = upos.distance_to(world_pos)
		if d < best_u_dist:
			best_u_dist = d
			hit_unit = u

	var hit_building: Dictionary = {}
	var best_b_dist := 999999.0
	for b in app._latest_snapshot.get("buildings", []):
		if str(b["kind"]) == "Farm" and int(b.get("build_percent", 100)) >= 100:
			continue
		var bt: Dictionary = b["tile"]
		var fp := float(b.get("footprint", 2))
		var b_off := (fp - 1.0) * 0.5
		var bpos = app.renderer.tile_to_iso_elevated(float(bt["x"]) + b_off, float(bt["y"]) + b_off)
		var max_r := maxf(fp * 24.0, unit_r)
		var d = bpos.distance_to(world_pos)
		if d <= max_r and d < best_b_dist:
			best_b_dist = d
			hit_building = b

	# 3. Smart Context Tap when OWN UNITS are currently selected
	if not app.renderer.selected_unit_ids.is_empty():
		var packed := PackedInt32Array(app.renderer.selected_unit_ids)
		var priests := _selected_unit_ids_of("Priest")
		var vils := _selected_villager_ids()
		var fishers := _selected_unit_ids_of("FishingBoat")
		var traders := _selected_unit_ids_of("TradeBoat")

		if not hit_unit.is_empty():
			var u_owner := int(hit_unit["owner"])
			var u_id := int(hit_unit["id"])
			var u_kind := str(hit_unit["kind"])
			var is_enemy = app._player_team(u_owner) != local_team
			var upos = app.renderer.tile_to_iso_elevated(float(hit_unit["pos_x_milli"]) / 1000.0, float(hit_unit["pos_y_milli"]) / 1000.0)
			if is_enemy:
				if not priests.is_empty():
					app.bridge.issue_heal_or_convert(PackedInt32Array(priests), u_id)
					app.audio_mgr.play_sfx("PriestConvert")
				else:
					app.bridge.issue_attack_target(packed, u_id)
					_play_selected_unit_move()
				app.renderer.add_command_marker(upos, Color(1.0, 0.28, 0.24))
				app.renderer.add_target_flash("unit", u_id, Color(1.0, 0.28, 0.24))
				return
			elif u_owner == local_pid:
				# Board friendly TransportShip if non-ship units are selected
				if u_kind == "TransportShip" and not app.renderer.selected_unit_ids.has(u_id):
					app.bridge.issue_load_transport(packed, u_id)
					app.renderer.add_command_marker(upos, Color(0.25, 0.95, 0.85))
					_play_selected_unit_move()
					return
				# Heal friendly wounded unit if Priest is selected
				if not priests.is_empty() and int(hit_unit["hp"]) < int(hit_unit["max_hp"]) and not app.renderer.selected_unit_ids.has(u_id):
					app.bridge.issue_heal_or_convert(PackedInt32Array(priests), u_id)
					app.renderer.add_command_marker(upos, Color(0.30, 1.0, 0.45))
					app.audio_mgr.play_sfx("PriestHeal")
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
			var is_enemy = app._player_team(b_owner) != local_team
			var bt: Dictionary = hit_building["tile"]
			var fp := float(hit_building.get("footprint", 2))
			var b_off := (fp - 1.0) * 0.5
			var bpos = app.renderer.tile_to_iso_elevated(float(bt["x"]) + b_off, float(bt["y"]) + b_off)
			if is_enemy:
				if not priests.is_empty():
					app.bridge.issue_heal_or_convert(PackedInt32Array(priests), b_id)
					app.audio_mgr.play_sfx("PriestConvert")
				else:
					app.bridge.issue_attack_target(packed, b_id)
					_play_selected_unit_move()
				app.renderer.add_command_marker(bpos, Color(1.0, 0.28, 0.24))
				app.renderer.add_target_flash("building", b_id, Color(1.0, 0.28, 0.24))
				return
			if b_kind == "Dock" and not traders.is_empty():
				app.bridge.issue_trade_dock(PackedInt32Array(traders), b_id)
				app.renderer.add_command_marker(bpos, Color(1.0, 0.82, 0.25))
				app.audio_mgr.play_sfx("MarketTrade")
				return
			if b_owner == local_pid:
				if not vils.is_empty() and (int(hit_building["hp"]) < int(hit_building["max_hp"]) or int(hit_building.get("build_percent", 100)) < 100):
					app.bridge.issue_repair_building(PackedInt32Array(vils), b_id)
					app.renderer.add_command_marker(bpos, Color(0.95, 0.85, 0.30))
					app.audio_mgr.play_sfx("BuildHammer")
					return
				app.renderer.selected_unit_ids.clear()
				app.renderer.selected_building_id = b_id
				_delete_confirm_until_ms = 0
				app.audio_mgr.play_building_select(b_kind)
				app.action_panel._rebuild_action_panel(true)
				return

		# Tap a resource / wild animal (Villagers & FishingBoats gather; Military attacks living wild animals!)
		var gatherers: Array[int] = vils + fishers
		var combat_ids: Array[int] = []
		for sid in app.renderer.selected_unit_ids:
			if not vils.has(sid) and not fishers.has(sid) and not traders.has(sid) and not priests.has(sid):
				combat_ids.append(sid)
		var best_rid := -1
		var best_rpos := world_pos
		var best_dist := res_r
		var best_is_live_animal := false
		var best_is_farm := false
		for r in app._latest_snapshot.get("resources", []):
			var rt: Dictionary = r["tile"]
			var r_tile := Vector2i(int(rt["x"]), int(rt["y"]))
			var r_sp := str(r.get("sprite", ""))
			var r_is_hunt := bool(r.get("is_huntable", false))
			if (r_is_hunt and not _is_tile_visible(r_tile)) or (not r_is_hunt and not _is_tile_explored(r_tile)):
				continue
			var rx := float(r.get("pos_x_milli", int(rt["x"]) * 1000 + 500)) / 1000.0
			var ry := float(r.get("pos_y_milli", int(rt["y"]) * 1000 + 500)) / 1000.0
			var rpos = app.renderer.tile_to_iso_elevated(rx, ry)
			var d = rpos.distance_to(world_pos)
			var farm_hit := r_sp == "ResourceFarmPlot" and absi(tap_tile.x - int(rt["x"])) <= 1 and absi(tap_tile.y - int(rt["y"])) <= 1
			if farm_hit or d < best_dist:
				best_dist = minf(d, best_dist) if farm_hit else d
				best_rid = int(r["id"])
				best_rpos = rpos
				best_is_live_animal = r_is_hunt and bool(r.get("alive", false))
				best_is_farm = r_sp == "ResourceFarmPlot"
		if best_rid < 0:
			var sr_tap = app.renderer.find_nearest_static_resource(world_pos, res_r)
			if not sr_tap.is_empty() and str(sr_tap.get("sprite", "")) != "ResourceTreeStump":
				best_rid = int(sr_tap.get("id", -1))
				best_rpos = sr_tap["world_p"]
				best_is_live_animal = false
				best_is_farm = false
		if best_rid >= 0:
			var acted := false
			var res_gatherers: Array[int] = vils if best_is_farm else gatherers
			if not res_gatherers.is_empty():
				app.bridge.issue_gather_resource(PackedInt32Array(res_gatherers), best_rid)
				acted = true
			if best_is_live_animal and not combat_ids.is_empty():
				app.bridge.issue_attack_target(PackedInt32Array(combat_ids), best_rid)
				acted = true
			if acted:
				var mcol := Color(1.0, 0.28, 0.24) if (best_is_live_animal and gatherers.is_empty()) else Color(1.0, 0.84, 0.25)
				app.renderer.add_command_marker(best_rpos, mcol)
				app.renderer.add_target_flash("resource", best_rid, mcol)
				_play_selected_unit_move()
				return

		# Tap empty ground/water (or beyond map border -> clamp to edge!)
		var raw_tile = app.renderer.iso_to_tile_elevated(world_pos)
		var tile := _clamp_map_tile(raw_tile)
		var marker_pos = world_pos if tile == raw_tile else app.renderer.tile_to_iso_elevated(float(tile.x) + 0.5, float(tile.y) + 0.5)
		app.bridge.issue_move_units(packed, tile.x, tile.y)
		app.renderer.add_command_marker(marker_pos, Color(0.30, 1.0, 0.45))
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

	for a in app._latest_snapshot.get("artifacts", []):
		if a.get("owner") != null and int(a["owner"]) == local_pid:
			var ax := float(a.get("pos_x_milli", int(a["tile"]["x"]) * 1000 + 500)) / 1000.0
			var ay := float(a.get("pos_y_milli", int(a["tile"]["y"]) * 1000 + 500)) / 1000.0
			var apos = app.renderer.tile_to_iso_elevated(ax, ay)
			if apos.distance_to(world_pos) <= unit_r:
				app.renderer.selected_unit_ids.assign([int(a["id"])])
				app.renderer.selected_building_id = -1
				_delete_confirm_until_ms = 0
				app.audio_mgr.play_unit_select("Artifact")
				app.action_panel._rebuild_action_panel(true)
				return

	if not hit_building.is_empty() and int(hit_building["owner"]) == local_pid:
		app.renderer.selected_unit_ids.clear()
		app.renderer.selected_building_id = int(hit_building["id"])
		_delete_confirm_until_ms = 0
		app.audio_mgr.play_building_select(str(hit_building["kind"]))
		app.action_panel._rebuild_action_panel(true)
		return

	if app.renderer.selected_building_id >= 0:
		app.renderer.selected_building_id = -1
		_delete_confirm_until_ms = 0
		app.action_panel._rebuild_action_panel(true)
		return

	var info = app.tooltips._describe_entity_at(world_pos, true)
	if not info.is_empty():
		app.mobile_hud._show_touch_toast(info)


func _touch_unit_hit_radius() -> float:
	return clampf(38.0 / maxf(app.camera.zoom.x, 0.45), 28.0, 62.0)


func _touch_resource_hit_radius() -> float:
	return clampf(50.0 / maxf(app.camera.zoom.x, 0.45), 40.0, 74.0)


func _is_double_tap_same_unit(now_ms: int, screen_pos: Vector2, kind_name: String) -> bool:
	return (now_ms - _last_tap_ms) <= 380 and screen_pos.distance_to(_last_tap_screen) <= 64.0 and _last_tap_unit_kind == kind_name


func _select_single_own_unit(u_id: int, kind_name: String, now_ms: int, screen_pos: Vector2) -> void:
	app.renderer.selected_unit_ids.assign([u_id])
	app.renderer.selected_building_id = -1
	_delete_confirm_until_ms = 0
	_last_tap_ms = now_ms
	_last_tap_screen = screen_pos
	_last_tap_unit_kind = kind_name
	app.audio_mgr.play_unit_select(kind_name)
	app.action_panel._rebuild_action_panel(true)


func _select_all_visible_units_of_kind(kind_name: String) -> void:
	var local_pid = app.bridge.get_local_player_id()
	var vp_size = app.get_viewport_rect().size / maxf(app.camera.zoom.x, 0.01)
	var vis := Rect2(app.camera.position - vp_size * 0.5, vp_size)
	var picked: Array[int] = []
	for u in app._latest_snapshot.get("units", []):
		if int(u["owner"]) == local_pid and str(u["kind"]) == kind_name:
			var upos = app.renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
			if vis.has_point(upos):
				picked.append(int(u["id"]))
	if not picked.is_empty():
		app.renderer.selected_unit_ids = picked
		app.renderer.selected_building_id = -1
		_delete_confirm_until_ms = 0
		_last_tap_ms = 0
		app.audio_mgr.play_unit_select(kind_name)
		app.action_panel._rebuild_action_panel(true)
		app.mobile_hud._show_touch_toast("%d× %s ausgewählt" % [picked.size(), kind_name])


func _select_next_idle_villager() -> void:
	var local_pid = app.bridge.get_local_player_id()
	var idles: Array[Dictionary] = []
	for u in app._latest_snapshot.get("units", []):
		if int(u["owner"]) == local_pid and str(u["kind"]) == "Villager" and bool(u.get("is_idle", false)):
			idles.append(u)
	if idles.is_empty():
		return
	_idle_cycle_idx = _idle_cycle_idx % idles.size()
	var pick := idles[_idle_cycle_idx]
	_idle_cycle_idx += 1
	app.renderer.selected_unit_ids.assign([int(pick["id"])])
	app.renderer.selected_building_id = -1
	app.camera.position = app.renderer.tile_to_iso_elevated(float(pick["pos_x_milli"]) / 1000.0, float(pick["pos_y_milli"]) / 1000.0)
	app.audio_mgr.play_unit_select("Villager")
	app.action_panel._rebuild_action_panel(true)


func _select_in_rect(rect: Rect2, touch_mode: bool = false) -> void:
	var local_pid = app.bridge.get_local_player_id()
	var picked: Array[int] = []
	var click_mode := rect.size.length() < (18.0 if touch_mode else 10.0)
	var unit_r := _touch_unit_hit_radius() if touch_mode else 28.0

	for u in app._latest_snapshot.get("units", []):
		if int(u["owner"]) != local_pid:
			continue
		var p = app.renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		if click_mode:
			if p.distance_to(rect.position) <= unit_r:
				picked.append(int(u["id"]))
				break
		elif rect.has_point(p):
			picked.append(int(u["id"]))

	# Controllable Ancient Artifacts owned by the local player can be selected just like normal units!
	if picked.is_empty() or not click_mode:
		for a in app._latest_snapshot.get("artifacts", []):
			if a.get("owner") == null or int(a["owner"]) != local_pid:
				continue
			var ax := float(a.get("pos_x_milli", int(a["tile"]["x"]) * 1000 + 500)) / 1000.0
			var ay := float(a.get("pos_y_milli", int(a["tile"]["y"]) * 1000 + 500)) / 1000.0
			var ap = app.renderer.tile_to_iso_elevated(ax, ay)
			if click_mode:
				if ap.distance_to(rect.position) <= unit_r:
					picked.append(int(a["id"]))
					break
			elif rect.has_point(ap):
				picked.append(int(a["id"]))

	if not picked.is_empty():
		app.renderer.selected_unit_ids = picked
		app.renderer.selected_building_id = -1
		_delete_confirm_until_ms = 0
		_play_selected_unit_select()
		return

	if click_mode:
		for b in app._latest_snapshot.get("buildings", []):
			if int(b["owner"]) != local_pid:
				continue
			var t: Dictionary = b["tile"]
			var fp := float(b.get("footprint", 2))
			var b_off := (fp - 1.0) * 0.5
			var center = app.renderer.tile_to_iso_elevated(float(t["x"]) + b_off, float(t["y"]) + b_off)
			if center.distance_to(rect.position) <= maxf(fp * 24.0, unit_r):
				app.renderer.selected_unit_ids.clear()
				app.renderer.selected_building_id = int(b["id"])
				_delete_confirm_until_ms = 0
				app.audio_mgr.play_building_select(str(b["kind"]))
				return

	app.renderer.selected_unit_ids.clear()
	app.renderer.selected_building_id = -1
	_delete_confirm_until_ms = 0


func _issue_right_click_command(world_pos: Vector2, touch_mode: bool = false) -> void:
	var raw_tile = app.renderer.iso_to_tile_elevated(world_pos)
	var tile := _clamp_map_tile(raw_tile)
	var marker_pos = world_pos if tile == raw_tile else app.renderer.tile_to_iso_elevated(float(tile.x) + 0.5, float(tile.y) + 0.5)
	var unit_r := _touch_unit_hit_radius() if touch_mode else 28.0
	var res_r := _touch_resource_hit_radius() if touch_mode else 44.0

	if app.renderer.selected_unit_ids.is_empty() and app.renderer.selected_building_id >= 0:
		app.bridge.issue_set_rally_point(app.renderer.selected_building_id, tile.x, tile.y)
		app.renderer.add_command_marker(marker_pos, Color(0.25, 0.90, 1.0))
		app.audio_mgr.play_sfx("UiClick2")
		return

	if app.renderer.selected_unit_ids.is_empty():
		return

	var local_pid = app.bridge.get_local_player_id()
	var local_team = app._local_player_team()
	var packed := PackedInt32Array(app.renderer.selected_unit_ids)

	# Never leak hidden trees, mines, artifacts, ruins, or enemies inside unexplored black shroud:
	# simply issue a plain move order to the clicked tile (walks to closest reachable point!).
	if not _is_tile_explored(tile):
		if _gather_visible_overhang(world_pos, tile):
			return
		app.bridge.issue_move_units(packed, tile.x, tile.y)
		app.renderer.add_command_marker(marker_pos, Color(0.30, 1.0, 0.45))
		_play_selected_unit_move()
		return

	var priests := _selected_unit_ids_of("Priest")
	var vils := _selected_unit_ids_of("Villager")
	var fishers := _selected_unit_ids_of("FishingBoat")
	var traders := _selected_unit_ids_of("TradeBoat")

	# 1. Right-click a unit (Friendly TransportShip -> Board! Priest -> Heal/Convert! Enemy -> Attack!)
	for u in app._latest_snapshot.get("units", []):
		var upos = app.renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		if upos.distance_to(world_pos) <= unit_r:
			var uid_hit := int(u["id"])
			var is_enemy = app._player_team(int(u["owner"])) != local_team
			if not is_enemy and int(u["owner"]) == local_pid and str(u["kind"]) == "TransportShip":
				app.bridge.issue_load_transport(packed, uid_hit)
				app.renderer.add_command_marker(upos, Color(0.25, 0.95, 0.85))
				app.renderer.add_target_flash("unit", uid_hit, Color(0.25, 0.95, 0.85))
				_play_selected_unit_move()
				return
			if not priests.is_empty():
				app.bridge.issue_heal_or_convert(PackedInt32Array(priests), uid_hit)
				var pcol := Color(1.0, 0.30, 0.25) if is_enemy else Color(0.30, 1.0, 0.45)
				app.renderer.add_command_marker(upos, pcol)
				app.renderer.add_target_flash("unit", uid_hit, pcol)
				app.audio_mgr.play_sfx("PriestConvert" if is_enemy else "PriestHeal")
				return
			if is_enemy:
				app.bridge.issue_attack_target(packed, uid_hit)
				app.renderer.add_command_marker(upos, Color(1.0, 0.28, 0.24))
				app.renderer.add_target_flash("unit", uid_hit, Color(1.0, 0.28, 0.24))
				_play_selected_unit_move()
				return

	# 2. Right-click a building (TradeBoat -> Dock trade! Enemy -> Attack/Convert! Damaged/unfinished friendly -> Repair/Build!)
	for b in app._latest_snapshot.get("buildings", []):
		if str(b["kind"]) == "Farm" and int(b.get("build_percent", 100)) >= 100:
			continue
		var t: Dictionary = b["tile"]
		var fp := float(b.get("footprint", 2))
		var b_off := (fp - 1.0) * 0.5
		var bpos = app.renderer.tile_to_iso_elevated(float(t["x"]) + b_off, float(t["y"]) + b_off)
		if bpos.distance_to(world_pos) <= maxf(fp * 24.0, unit_r):
			var bid_hit := int(b["id"])
			var is_enemy = app._player_team(int(b["owner"])) != local_team
			if str(b["kind"]) == "Dock" and not traders.is_empty():
				app.bridge.issue_trade_dock(PackedInt32Array(traders), bid_hit)
				app.renderer.add_command_marker(bpos, Color(1.0, 0.84, 0.25))
				app.renderer.add_target_flash("building", bid_hit, Color(1.0, 0.84, 0.25))
				app.audio_mgr.play_sfx("MarketTrade")
				return
			if is_enemy:
				if not priests.is_empty():
					app.bridge.issue_heal_or_convert(PackedInt32Array(priests), bid_hit)
					app.audio_mgr.play_sfx("PriestConvert")
				else:
					app.bridge.issue_attack_target(packed, bid_hit)
					_play_selected_unit_move()
				app.renderer.add_command_marker(bpos, Color(1.0, 0.28, 0.24))
				app.renderer.add_target_flash("building", bid_hit, Color(1.0, 0.28, 0.24))
				return
			elif not vils.is_empty() and (int(b["hp"]) < int(b["max_hp"]) or int(b.get("build_percent", 100)) < 100):
				var append_rep := Input.is_key_pressed(KEY_SHIFT)
				app.bridge.issue_repair_building_queued(PackedInt32Array(vils), bid_hit, append_rep)
				app.renderer.add_command_marker(bpos, Color(0.95, 0.85, 0.30))
				app.renderer.add_target_flash("building", bid_hit, Color(0.95, 0.85, 0.30))
				app.audio_mgr.play_sfx("BuildHammer")
				return

	# 3. Right-click a resource or living wild animal (Villagers/FishingBoats gather; Military attacks living wild animals!)
	var gatherers: Array[int] = vils + fishers
	var combat_ids: Array[int] = []
	for sid in app.renderer.selected_unit_ids:
		if not vils.has(sid) and not fishers.has(sid) and not traders.has(sid) and not priests.has(sid):
			combat_ids.append(sid)
	var best_rid := -1
	var best_rpos := world_pos
	var best_dist := res_r
	var best_is_live_animal := false
	var best_is_farm := false
	for r in app._latest_snapshot.get("resources", []):
		var rt: Dictionary = r["tile"]
		var r_tile := Vector2i(int(rt["x"]), int(rt["y"]))
		var r_sp := str(r.get("sprite", ""))
		var r_is_hunt := bool(r.get("is_huntable", false))
		if (r_is_hunt and not _is_tile_visible(r_tile)) or (not r_is_hunt and not _is_tile_explored(r_tile)):
			continue
		var rx := float(r.get("pos_x_milli", int(rt["x"]) * 1000 + 500)) / 1000.0
		var ry := float(r.get("pos_y_milli", int(rt["y"]) * 1000 + 500)) / 1000.0
		var rpos = app.renderer.tile_to_iso_elevated(rx, ry)
		var d = rpos.distance_to(world_pos)
		var farm_hit := r_sp == "ResourceFarmPlot" and absi(tile.x - int(rt["x"])) <= 1 and absi(tile.y - int(rt["y"])) <= 1
		if farm_hit or d < best_dist:
			best_dist = minf(d, best_dist) if farm_hit else d
			best_rid = int(r["id"])
			best_rpos = rpos
			best_is_live_animal = r_is_hunt and bool(r.get("alive", false))
			best_is_farm = r_sp == "ResourceFarmPlot"
	if best_rid < 0:
		var sr_rc = app.renderer.find_nearest_static_resource(world_pos, res_r, tile)
		if not sr_rc.is_empty() and str(sr_rc.get("sprite", "")) != "ResourceTreeStump":
			best_rid = int(sr_rc.get("id", -1))
			best_rpos = sr_rc["world_p"]
			best_is_live_animal = false
			best_is_farm = false
	if best_rid >= 0:
		var acted := false
		var res_gatherers: Array[int] = vils if best_is_farm else gatherers
		if not res_gatherers.is_empty():
			app.bridge.issue_gather_resource(PackedInt32Array(res_gatherers), best_rid)
			acted = true
		if best_is_live_animal and not combat_ids.is_empty():
			app.bridge.issue_attack_target(PackedInt32Array(combat_ids), best_rid)
			acted = true
		if acted:
			var mcol := Color(1.0, 0.28, 0.24) if (best_is_live_animal and gatherers.is_empty()) else Color(1.0, 0.84, 0.25)
			app.renderer.add_command_marker(best_rpos, mcol)
			app.renderer.add_target_flash("resource", best_rid, mcol)
			_play_selected_unit_move()
			return

	# 3b. Right-click a visible Ancient Artifact or explored Ruin with own unit(s) -> walk right to it!
	for a in app._latest_snapshot.get("artifacts", []):
		var ax := float(a.get("pos_x_milli", int(a["tile"]["x"]) * 1000 + 500)) / 1000.0
		var ay := float(a.get("pos_y_milli", int(a["tile"]["y"]) * 1000 + 500)) / 1000.0
		var a_tile := Vector2i(int(floor(ax)), int(floor(ay)))
		var a_own_team = a.get("owner") != null and app._player_team(int(a["owner"])) == local_team
		if not a_own_team and not _is_tile_visible(a_tile):
			continue
		var apos = app.renderer.tile_to_iso_elevated(ax, ay)
		if apos.distance_to(world_pos) <= res_r and not app.renderer.selected_unit_ids.has(int(a["id"])):
			var at: Dictionary = a["tile"]
			app.bridge.issue_move_units(packed, int(at["x"]), int(at["y"]))
			app.renderer.add_command_marker(apos, Color(1.0, 0.88, 0.25))
			app.renderer.add_target_flash("artifact", int(a["id"]), Color(1.0, 0.88, 0.25))
			_play_selected_unit_move()
			return
	for rn in app._latest_snapshot.get("ruins", []):
		var rnt: Dictionary = rn["tile"]
		if not _is_tile_explored(Vector2i(int(rnt["x"]), int(rnt["y"]))):
			continue
		var rnpos = app.renderer.tile_to_iso_elevated(float(rnt["x"]) + 0.5, float(rnt["y"]) + 0.5)
		if rnpos.distance_to(world_pos) <= res_r:
			app.bridge.issue_move_units(packed, int(rnt["x"]), int(rnt["y"]))
			app.renderer.add_command_marker(rnpos, Color(1.0, 0.88, 0.25))
			app.renderer.add_target_flash("ruin", int(rn["id"]), Color(1.0, 0.88, 0.25))
			_play_selected_unit_move()
			return

	# 4. Otherwise Move / Sail (clamped to map border if clicked outside unexplored edge!)
	app.bridge.issue_move_units(packed, tile.x, tile.y)
	app.renderer.add_command_marker(marker_pos, Color(0.30, 1.0, 0.45))
	_play_selected_unit_move()


func _primary_selected_unit_kind() -> String:
	if app.renderer.selected_unit_ids.is_empty():
		return "Villager"
	var first_id: int = app.renderer.selected_unit_ids[0]
	for u in app._latest_snapshot.get("units", []):
		if int(u["id"]) == first_id:
			return str(u["kind"])
	for a in app._latest_snapshot.get("artifacts", []):
		if int(a["id"]) == first_id:
			return "Artifact"
	return "Villager"


func _play_selected_unit_select() -> void:
	app.audio_mgr.play_unit_select(_primary_selected_unit_kind())


func _play_selected_unit_move() -> void:
	app.audio_mgr.play_unit_move(_primary_selected_unit_kind())


func _selected_unit_ids_of(kind_name: String) -> Array[int]:
	var out: Array[int] = []
	for u in app._latest_snapshot.get("units", []):
		if app.renderer.selected_unit_ids.has(int(u["id"])) and str(u["kind"]) == kind_name:
			out.append(int(u["id"]))
	return out


func _selected_villager_ids() -> Array[int]:
	return _selected_unit_ids_of("Villager")


func _begin_build_ghost(kind_idx: int, footprint: int) -> void:
	app.renderer.build_ghost_kind = kind_idx
	app.renderer.build_ghost_footprint = footprint
	_command_mode = ""
	if app._is_touch_ui:
		var base_tile = app.renderer.iso_to_tile_elevated(app.camera.position)
		var vils := _selected_villager_ids()
		if not vils.is_empty():
			for u in app._latest_snapshot.get("units", []):
				if int(u["id"]) == vils[0]:
					base_tile = Vector2i(int(float(u["pos_x_milli"]) / 1000.0), int(float(u["pos_y_milli"]) / 1000.0))
					break
		# Pick a nearby valid tile automatically for instant preview
		var chosen = base_tile
		var found_valid := false
		for off in [Vector2i(2, 1), Vector2i(-2, 1), Vector2i(1, 2), Vector2i(2, -2), Vector2i(-2, -2), Vector2i(0, 3), Vector2i(3, 0), Vector2i(0, 0)]:
			var cand: Vector2i = base_tile + off
			if app.bridge.can_place_building(kind_idx, cand.x, cand.y):
				chosen = cand
				found_valid = true
				break
		app.renderer.build_ghost_tile = chosen
		app.renderer.build_ghost_valid = found_valid
		app.hint_label.text = "Bauplatz auf Karte antippen/ziehen, dann 'Bauen' tippen"
	else:
		app.hint_label.text = "Bauplatz wählen: Linksklick baut | Rechtsklick/ESC Abbruch | Hafen an Küste platzieren"


func _cancel_build_ghost() -> void:
	var was_active = app.renderer.build_ghost_kind >= 0
	app.renderer.build_ghost_kind = -1
	_wall_dragging = false
	_wall_drag_start = Vector2i(-1, -1)
	_wall_chain_segments = 0
	app.renderer.wall_anchor_tile = Vector2i(-1, -1)
	app.renderer.wall_preview_tiles.clear()
	app.renderer.wall_preview_valid = PackedByteArray()
	if was_active:
		app.action_panel._rebuild_action_panel(true)


func _trigger_delete_selected_with_confirm() -> void:
	var now := Time.get_ticks_msec()
	if app._is_touch_ui and now > _delete_confirm_until_ms:
		_delete_confirm_until_ms = now + 3500
		app.mobile_hud._show_touch_toast("Nochmals 'Löschen' tippen zum Bestätigen")
		app.action_panel._rebuild_action_panel(true)
		return
	_delete_confirm_until_ms = 0
	var del_ids: Array[int] = []
	if not app.renderer.selected_unit_ids.is_empty():
		del_ids = app.renderer.selected_unit_ids.duplicate()
		app.renderer.selected_unit_ids.clear()
	elif app.renderer.selected_building_id >= 0:
		del_ids = [app.renderer.selected_building_id]
		app.renderer.selected_building_id = -1
	if not del_ids.is_empty():
		app.bridge.issue_delete_entities(PackedInt32Array(del_ids))
		app.action_panel._rebuild_action_panel(true)


func _train_at_selected_or_tc(unit_kind_idx: int) -> void:
	if app.renderer.selected_building_id >= 0:
		app.bridge.issue_train_unit(app.renderer.selected_building_id, unit_kind_idx)
		app.audio_mgr.play_sfx("UiClick")
		return
	var local_pid = app.bridge.get_local_player_id()
	for b in app._latest_snapshot.get("buildings", []):
		if int(b["owner"]) == local_pid and str(b["kind"]) == "TownCenter":
			app.bridge.issue_train_unit(int(b["id"]), unit_kind_idx)
			app.audio_mgr.play_sfx("UiClick")
			return


func _advance_age_at_tc() -> void:
	var message := "Kein freies Dorfzentrum oder letztes Zeitalter erreicht"
	for b in app._latest_snapshot.get("buildings", []):
		if int(b.owner) != app.bridge.get_local_player_id() or str(b.kind) != "TownCenter":
			continue
		for row in app.action_panel._production_rows(int(b.id)):
			if int(row.index) == -1:
				if row.status == "Ready":
					app.bridge.issue_advance_age(int(b.id))
					return
				message = app.action_panel._production_tip(row)
	app.hud._show_toast(message)


func _selected_artifact_ids() -> Array[int]:
	var out: Array[int] = []
	for a in app._latest_snapshot.get("artifacts", []):
		if app.renderer.selected_unit_ids.has(int(a["id"])):
			out.append(int(a["id"]))
	return out


func _get_scaled_cursor(cursor_key: String) -> Dictionary:
	var ds = app.theme_ui._display_scale_factor()
	var scale_f := clampf(app.theme_ui._effective_hud_zoom(), app.settings.HUD_ZOOM_MIN, app.settings.HUD_ZOOM_MAX * ds)
	if absf(scale_f - _scaled_cursors_zoom) > 0.02:
		_scaled_cursors.clear()
		_scaled_cursors_zoom = scale_f
	if _scaled_cursors.has(cursor_key):
		return _scaled_cursors[cursor_key]
	var raw = app.theme_loader.get_cursor(cursor_key)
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
	if app._is_touch_ui:
		return
	_custom_cursor_mode = ""
	if not app.theme_loader.is_original():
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
	if app._is_touch_ui or not app.theme_loader.is_original():
		return
	var want := "cursor_arrow"
	if not app._any_modal_open() and not app.chat_ui._is_chat_bar_open():
		var mpos = app.get_viewport().get_mouse_position()
		if not _is_screen_pos_over_hud(mpos):
			var hkind := str(app.renderer.hovered_entity.get("kind", ""))
			if app.renderer.build_ghost_kind >= 0 or not _command_mode.is_empty():
				want = "cursor_target"
			elif hkind == "artifact":
				# Authentic 1997 Artifact hover cursor: white circle with inward cross arrows (SLP 51000 frame 5)!
				want = "cursor_target"
			elif not app.renderer.selected_unit_ids.is_empty() and not app._latest_snapshot.is_empty():
				if hkind == "unit":
					var uid_h := int(app.renderer.hovered_entity.get("id", -1))
					var local_team = app._local_player_team()
					for u in app._latest_snapshot.get("units", []):
						if int(u["id"]) == uid_h and app._player_team(int(u["owner"])) != local_team:
							want = "cursor_attack"
							break
				elif hkind == "building":
					var bid_h := int(app.renderer.hovered_entity.get("id", -1))
					var local_team = app._local_player_team()
					for b in app._latest_snapshot.get("buildings", []):
						if int(b["id"]) == bid_h and app._player_team(int(b["owner"])) != local_team:
							want = "cursor_attack"
							break
				elif hkind == "resource":
					var rid_h := int(app.renderer.hovered_entity.get("id", -1))
					var is_live_hunt := false
					for r in app._latest_snapshot.get("resources", []):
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
