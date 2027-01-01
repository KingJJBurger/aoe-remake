# Run headless with a debug bridge, --skip-intro and either --desktop or --touch.
extends SceneTree

var game
var failed := false


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func click(pos: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT, double := false) -> void:
	# Deliberately omit mouse motion: use the coordinates carried by the click.
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.double_click = double and down
		event.position = pos
		event.global_position = pos
		event.pressed = down
		root.push_input(event)


func tap(pos: Vector2) -> void:
	for down in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = pos
		event.pressed = down
		root.push_input(event)


func press_key(key: Key, ctrl := false) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.ctrl_pressed = ctrl
		event.pressed = down
		root.push_input(event)


func run() -> void:
	root.size = Vector2i(1366, 800)
	var scene: PackedScene = load("res://scenes/Main.tscn")
	game = scene.instantiate()
	var state := scene.get_state()
	for i in state.get_connection_count():
		if state.get_connection_target(i) == NodePath("."):
			var method := state.get_connection_method(i)
			check(game.has_method(method), "Missing Main.tscn callback: %s" % method)
	root.add_child(game)
	await process_frame
	game.audio_mgr.sfx_enabled = false
	game._current_setup = {
		"map_size": 1,
		"map_type": 1,
		"player_count": 2,
		"player_civ": 0,
		"player_color": 0,
		"ai_difficulty": 2,
		"starting_age": 0,
		"starting_resources": 0,
		"victory": 0,
		"reveal_map": 0,
		"game_speed": 1,
		"pop_limit": 75,
		"teams_mode": 0,
		"seed": 1997,
		"full_tech_tree": false,
		"cheats_enabled": true,
		"auto_reseed_allowed": true,
		"map_generator": 0,
		"fixed_positions": false,
		"extended_techs": true,
		"ror_techs": not OS.get_cmdline_user_args().has("--no-ror"),
		"custom_techs": true,
		"classic_map": 0,
	}
	game._start_skirmish_from_setup()
	game._paused = false
	game._sandbox_accum = -1000.0
	# Keep edge scrolling and camera smoothing out of the coordinate conversion.
	game.camera.set_process(false)
	game.camera.reset_smoothing()
	for i in 4:
		await process_frame

	var snap: Dictionary = game._fetch_snapshot()
	var tc: Dictionary = snap.buildings[0]
	var worker: Dictionary = snap.units[0]
	var r = game.renderer
	var view := root.get_canvas_transform()
	var offset := (float(tc.footprint) - 1.0) / 2.0
	var center: Vector2 = view * r.tile_to_iso_elevated(tc.tile.x + offset, tc.tile.y + offset)
	var start := Vector2(worker.pos_x_milli, worker.pos_y_milli) / 1000.0
	var villager: Vector2 = view * r.tile_to_iso_elevated(start.x, start.y)
	var ground: Vector2 = view * r.tile_to_iso_elevated(start.x + 3, start.y)
	click(center)
	check(r.selected_building_id == int(tc.id), "Select town center")
	click(ground)
	check(r.selected_building_id == -1, "Deselect town center on empty ground")
	click(center)
	press_key(KEY_ESCAPE)
	check(r.selected_building_id == -1 and not game._paused, "Escape clears building first")
	press_key(KEY_ESCAPE)
	check(game._paused, "Escape pauses without selection")
	press_key(KEY_ESCAPE)
	check(not game._paused, "Escape resumes")

	var speed: int = game._speed_idx
	game.speed_btn.pressed.emit()
	check(game._speed_idx == (speed + 1) % 3, "Speed button cycles once")
	if game._is_touch_ui:
		game.ui.hud.mobile_menu_btn.pressed.emit()
		check(game._paused, "Mobile menu button pauses SP")
		game._close_all_modals()
		check(not game._paused, "Closing mobile menu resumes SP")
	else:
		game.ui.hud.settings_btn.pressed.emit()
		check(game._paused, "Settings/Menu button pauses SP")
		game._close_all_modals()
		check(not game._paused, "Closing Settings/Menu resumes SP")
	game.idle_btn.pressed.emit()
	check(r.selected_unit_ids.size() == 1, "Select idle worker")
	game._handle_android_back_button()
	game._center_camera_on_player_base()
	game.camera.reset_smoothing()
	game.camera.force_update_scroll()
	check(r.selected_unit_ids.is_empty() and not game._paused, "Back clears selection")
	tap(villager)
	check(r.selected_unit_ids == [int(worker.id)], "Touch selects a single worker")
	if game._is_touch_ui:
		game.mobile_hud._deselect_btn.pressed.emit()
	else:
		press_key(KEY_ESCAPE)
	check(r.selected_unit_ids.is_empty(), "Deselect worker")
	click(villager)
	check(r.selected_unit_ids == [int(worker.id)], "Mouse selects worker")
	var own_workers: Array = snap.units.filter(func(u): return u.owner == worker.owner and u.kind == "Villager")
	var expected: Array = own_workers.map(func(u): return int(u.id))
	check(expected.size() == 3, "Three starting workers")
	# Place extra units at the click point and outside the viewport.
	var test_units: Array = snap.units.duplicate(true)
	for i in 3:
		var extra: Dictionary = worker.duplicate()
		extra.id = 9000 + i
		if i == 0:
			extra.owner = 1
		elif i == 1:
			extra.kind = "FishingBoat"
		else:
			extra.pos_x_milli += 100000
		test_units.append(extra)
	game._latest_snapshot.units = test_units
	click(villager, MOUSE_BUTTON_LEFT, true)
	check(r.selected_unit_ids == expected and not r.drag_box_active, "Double click selects only visible owned workers")
	tap(villager)
	tap(villager)
	check(r.selected_unit_ids == expected, "Double tap uses same visibility rules")
	game._fetch_snapshot()
	click(villager)
	check(r.selected_unit_ids == [int(worker.id)], "Single click after double click")
	press_key(KEY_1, true)
	click(center)
	check(r.selected_unit_ids.is_empty() and r.selected_building_id == int(tc.id), "Switch to building")
	press_key(KEY_1)
	check(r.selected_unit_ids == [int(worker.id)] and r.selected_building_id == -1, "Recall group")
	if game._is_touch_ui:
		tap(ground)
	else:
		click(ground, MOUSE_BUTTON_RIGHT)
	for i in 50:
		game.bridge.step_local_sandbox()
	var moved: Dictionary = game._fetch_snapshot().units[0]
	var end := Vector2(moved.pos_x_milli, moved.pos_y_milli) / 1000.0
	check(moved.id == worker.id and end.distance_to(start + Vector2(3, 0)) < 0.6,
		"Worker reaches ordered tile (%s -> %s)" % [start, end])

	# Seed 1997 has a berry bush and a palm on the edge of the explored area.
	# Prove the assigned task is performed, not just that a marker was drawn.
	for target in [Vector2(8.5, 46.5), Vector2(6.5, 40.5)]:
		var base: Vector2 = r.tile_to_iso_elevated(target.x, target.y)
		var resource: Dictionary = r.find_nearest_static_resource(base, 1.0)
		if resource.is_empty():
			check(false, "Missing visible resource at %s" % target)
			continue
		var point := base
		if target.x == 6.5 and game.theme_loader.is_original() and not game.theme_loader.is_original_hd():
			point.y -= 55.0
			var fog: PackedByteArray = r.fog_grid
			r.fog_grid = fog.duplicate()
			r.fog_grid.fill(0)
			check(r.find_nearest_static_resource(point, 44.0).is_empty(), "Hidden canopy stays hidden")
			r.fog_grid = fog
			check(not game.tooltips._describe_entity_at(point).is_empty(), "Visible canopy has a tooltip")
		var before: int = game.bridge.get_resource_remaining(resource.id)
		if game._is_touch_ui:
			tap(view * point)
		else:
			click(view * point, MOUSE_BUTTON_RIGHT)
		for i in 200:
			game.bridge.step_local_sandbox()
		game._fetch_snapshot()
		check(game.bridge.get_resource_remaining(resource.id) < before,
			"Worker gathers %s at %s" % [resource.kind, target])

	# Regression: a solid unexplored chunk must tightly bound its actual elevation,
	# never extruding by MAX_ELEV_LEVEL (144 px) over flat explored chunks to its north.
	var saved_fog: PackedByteArray = r.fog_grid
	var saved_elev: PackedByteArray = r.map_elevation
	var flat_elev := PackedByteArray()
	flat_elev.resize(r.map_width * r.map_height)
	flat_elev.fill(0)
	var test_fog := PackedByteArray()
	test_fog.resize(r.map_width * r.map_height)
	test_fog.fill(0)
	test_fog[15 * r.map_width + 15] = 2
	r.map_elevation = flat_elev
	r.fog_grid = test_fog
	r._fog_chunks.clear()
	var solid_chunk: Dictionary = r.fog_pass._get_or_update_fog_chunk(1, 1)
	check(solid_chunk.get("mode", "") == "solid", "Unexplored chunk (1,1) uses solid mode")
	var solid_poly: PackedVector2Array = solid_chunk.get("poly", PackedVector2Array())
	var expected_top_y: float = r.tile_to_iso(16.0, 16.0).y - r.HALF_H
	check(not solid_poly.is_empty() and solid_poly[0].y >= expected_top_y - 4.0,
		"Flat solid chunk must not overhang north (top_y=%s, expected>=%s)" % [
			solid_poly[0].y if not solid_poly.is_empty() else 0.0, expected_top_y - 4.0
		])
	r.map_elevation = saved_elev
	r.fog_grid = saved_fog
	r._fog_chunks.clear()

	await check_training(int(tc.id))
	check_navigation(worker)
	await check_phase4_performance(worker)
	if game._is_touch_ui:
		await check_touch_phase3(worker, view)
	game.queue_free()
	await process_frame
	print("CONTROLS TEST FAILED" if failed else "CONTROLS TEST OK")
	quit(1 if failed else 0)


func check_phase4_performance(worker: Dictionary) -> void:
	var r = game.renderer
	# 1. Mixed fog chunk uses GPU ArrayMesh (no 2.8 MB RGBA8 CPU texture baking!)
	r._fog_chunks.clear()
	var mixed_found := false
	for cy in range(mini(4, (r.map_height + 15) / 16)):
		for cx in range(mini(4, (r.map_width + 15) / 16)):
			var fchunk: Dictionary = r.fog_pass._get_or_update_fog_chunk(cx, cy)
			if str(fchunk.get("mode", "")) == "mesh":
				check(fchunk.get("mesh", null) is ArrayMesh, "Mixed fog chunk builds valid GPU ArrayMesh")
				mixed_found = true
				break
		if mixed_found:
			break
	check(mixed_found, "At least one mixed fog chunk rendered via GPU ArrayMesh")

	# 2. Client-side interpolation blends unit positions cleanly at alpha=0.5
	var uid := int(worker.id)
	var saved_prev: Dictionary = r._interp_prev_units
	var saved_cur: Dictionary = r._interp_cur_units
	var saved_alpha: float = r._interp_alpha
	r._interp_prev_units = {uid: Vector2(10.0, 10.0)}
	r._interp_cur_units = {uid: Vector2(12.0, 10.0)}
	r._interp_alpha = 0.5
	var mid: Vector2 = r.interp_unit_pos(uid, Vector2(12.0, 10.0))
	check(mid.distance_to(Vector2(11.0, 10.0)) < 0.01, "Unit interpolation returns smooth midpoint (%s)" % mid)
	# Teleport guard (> 4 tiles jumps immediately without smearing)
	r._interp_cur_units = {uid: Vector2(30.0, 30.0)}
	var tele: Vector2 = r.interp_unit_pos(uid, Vector2(30.0, 30.0))
	check(tele.distance_to(Vector2(30.0, 30.0)) < 0.01, "Interpolation skips large teleports (%s)" % tele)
	r._interp_prev_units = saved_prev
	r._interp_cur_units = saved_cur
	r._interp_alpha = saved_alpha

	# 3. Villager resource change updates ActionGrid affordability in-place (no button churn!)
	game._fetch_snapshot()
	r.selected_building_id = -1
	r.selected_unit_ids.clear()
	r.selected_unit_ids.append(uid)
	game._rebuild_action_panel(true)
	await process_frame
	var first_btn_before: Node = game.action_grid.get_child(0)
	var snap_ref: Dictionary = game._latest_snapshot
	if snap_ref.has("players") and not snap_ref.players.is_empty():
		snap_ref.players[0]["wood"] = int(snap_ref.players[0].get("wood", 0)) + 10
		game._rebuild_action_panel(false)
		check(game.action_grid.get_child(0) == first_btn_before and not first_btn_before.is_queued_for_deletion(),
			"Villager resource dropoff updates ActionGrid in-place without recreating buttons")


func check_touch_phase3(_old_worker: Dictionary, _old_view: Transform2D) -> void:
	var r = game.renderer
	var fresh_snap: Dictionary = game._fetch_snapshot()
	var worker: Dictionary = fresh_snap.units[0]
	game._center_camera_on_player_base()
	game.camera.reset_smoothing()
	game.camera.force_update_scroll()
	await process_frame
	var view: Transform2D = root.get_canvas_transform()
	# 1. Square PC-style icon-only tiles in BottomBar ActionGrid on touch
	var tiles: Array = game.action_grid.get_children().filter(func(n): return n is Button and not n.is_queued_for_deletion())
	check(not tiles.is_empty(), "Touch ActionGrid has buttons")
	if not tiles.is_empty():
		var first_btn: Button = tiles[0]
		check(absf(first_btn.custom_minimum_size.x - first_btn.custom_minimum_size.y) <= 1.0 and first_btn.custom_minimum_size.x >= 48.0,
			"Touch ActionGrid uses >=48px square tiles (%s)" % first_btn.custom_minimum_size)
		if first_btn.icon != null:
			check(first_btn.text.is_empty(), "Touch icon tile omits side text (PC design)")

	# 2. Conditional Deselect button is on the LEFT and only visible when something is selected
	r.selected_unit_ids.clear()
	r.selected_building_id = -1
	game.mobile_hud._update_touch_controls_ui()
	check(not game.mobile_hud._deselect_btn.visible, "Deselect button hidden without selection")
	r.selected_unit_ids.clear()
	r.selected_unit_ids.append(int(worker.id))
	game.mobile_hud._update_touch_controls_ui()
	check(game.mobile_hud._deselect_btn.visible, "Deselect button visible with selection")
	check(game.mobile_hud._deselect_btn.anchor_left == 0.0 and game.mobile_hud._deselect_btn.offset_left < 200.0,
		"Deselect button positioned on the left side")
	game.mobile_hud._deselect_btn.pressed.emit()
	check(r.selected_unit_ids.is_empty() and not game.mobile_hud._deselect_btn.visible, "Deselect clears selection and hides")

	# 3. Double-tap + hold + drag triggers rectangle box selection on touch
	var start := Vector2(worker.pos_x_milli, worker.pos_y_milli) / 1000.0
	var worker_scr: Vector2 = view * r.tile_to_iso_elevated(start.x, start.y)
	var p_a := worker_scr - Vector2(60, 60)
	var p_b := worker_scr + Vector2(60, 60)
	# Tap 1 (quick release at p_a)
	tap(p_a)
	# Tap 2 down at p_a -> drag to p_b -> release
	var st_down := InputEventScreenTouch.new()
	st_down.index = 0
	st_down.position = p_a
	st_down.pressed = true
	root.push_input(st_down)
	var sd := InputEventScreenDrag.new()
	sd.index = 0
	sd.position = p_b
	sd.relative = p_b - p_a
	root.push_input(sd)
	check(r.drag_box_active, "Double-tap + hold + drag activates box select")
	var st_up := InputEventScreenTouch.new()
	st_up.index = 0
	st_up.position = p_b
	st_up.pressed = false
	root.push_input(st_up)
	check(not r.drag_box_active and r.selected_unit_ids.has(int(worker.id)),
		"Double-tap + hold + drag selects units in rect (%s)" % str(r.selected_unit_ids))

	# 4. Dedicated TopBar Chat button toggles chat bar cleanly
	check(game.ui.hud.mobile_chat_btn != null and game.ui.hud.mobile_chat_btn.visible, "Mobile TopBar chat button present")
	game.ui.hud.mobile_chat_btn.pressed.emit()
	await process_frame
	check(game.ui.hud.is_chat_bar_open(), "Mobile chat button opens chat bar")
	game.ui.hud.mobile_chat_btn.pressed.emit()
	await process_frame
	check(not game.ui.hud.is_chat_bar_open(), "Mobile chat button closes chat bar")

	# 5. Attack jump button & clickable attack toast
	var atk_tile := Vector2i(22, 18)
	game.session.record_attack_alert(atk_tile)
	game.mobile_hud._show_attack_toast("⚔ Angriff! Tippen zum Hinspringen", atk_tile)
	game.mobile_hud._update_touch_controls_ui()
	check(game.ui.hud.touch_attack_btn != null and game.ui.hud.touch_attack_btn.visible, "Pulsing attack-jump button visible on UnderAttack")
	check(game.ui.hud.touch_toast_panel.visible and game.ui.hud.touch_toast_panel.mouse_filter == Control.MOUSE_FILTER_STOP,
		"Attack toast is clickable on touch")
	game.ui.hud.touch_attack_btn.pressed.emit()
	var atk_world: Vector2 = r.tile_to_iso_elevated(22.5, 18.5)
	check(game.camera.position.distance_to(atk_world) < 2.0, "Attack-jump button centers camera on attack tile")

	# 6. Scoreboard scales with HUD zoom and stays strictly inside viewport right edge
	game.hud._score_pinned = true
	game.session.hud_zoom = 1.30
	game.hud._apply_hud_zoom()
	await process_frame
	var sp: PanelContainer = game.hud._score_panel
	var vp_w: float = r.get_viewport_rect().size.x
	check(sp.visible and sp.grow_horizontal == Control.GROW_DIRECTION_BEGIN, "Score panel visible and grows inward")
	check(sp.get_global_rect().end.x <= vp_w + 1.0 and sp.get_global_rect().position.x >= 0.0,
		"Score panel stays inside viewport (%s, vp_w=%s)" % [sp.get_global_rect(), vp_w])
	game.session.hud_zoom = 1.00
	game.hud._apply_hud_zoom()

	# 7. Native touch scrolling wired across menus (scroll_deadzone=16 & children MOUSE_FILTER_PASS)
	for modal_node in [game.ui.preferences.settings_panel, game.ui.dialogs.setup_panel, game.mobile_hud._mobile_menu_panel]:
		var scrolls: Array = modal_node.find_children("*", "ScrollContainer", true, false)
		check(not scrolls.is_empty(), "Modal %s has ScrollContainer" % modal_node.name)
		for sc in scrolls:
			check((sc as ScrollContainer).scroll_deadzone == 16, "ScrollContainer deadzone=16 in %s" % modal_node.name)
			for btn in sc.find_children("*", "Button", true, false):
				check((btn as Button).mouse_filter == Control.MOUSE_FILTER_PASS,
					"Button inside ScrollContainer uses MOUSE_FILTER_PASS (%s)" % (btn as Button).text)


func check_training(bid: int) -> void:
	game.bridge.issue_trigger_cheat("GIFTALL")
	game.bridge.issue_trigger_cheat("MAXPOP")
	var snap: Dictionary = game._fetch_snapshot()
	check(snap.ror_techs == game._current_setup.ror_techs, "Expansion switch reached the simulation")
	var initial_food := int(snap.players[0].food)
	game.renderer.selected_unit_ids.clear()
	game.renderer.selected_building_id = bid
	game._rebuild_action_panel(true)
	await process_frame
	await process_frame
	var pos: Vector2 = game.action_grid.get_child(0).get_global_rect().get_center()
	for count in [1, 2]:
		click(pos)
		await process_frame
		await process_frame
		var button: Button = game.action_grid.get_child(0)
		var row: Dictionary = button.get_meta("production", {})
		check(row.get("unit") == "Villager" and int(row.get("queued", 0)) == count, "Repeated click adds order %d" % count)
		check(button.get_children().any(func(n): return n.has_meta("_tile_badge") and n.text == str(count)), "Count on training button")
		check(int(game._fetch_snapshot().players[0].food) == initial_food - 50 * count, "Charge each order")
	for button in game.action_grid.get_children():
		if "Ausbildungsauftrag" in button.get_meta("hud_tip", ""):
			button.pressed.emit()
			break
	snap = game._fetch_snapshot()
	check(snap.buildings[0].queue_len == 1 and int(snap.players[0].food) == initial_food - 50, "Cancel last and refund once")


func check_navigation(worker: Dictionary) -> void:
	var boat := worker.duplicate()
	boat.kind = "FishingBoat"
	boat.id = 9001
	boat.is_idle = true
	game._latest_snapshot.units = [boat]
	press_key(KEY_PERIOD)
	check(game.renderer.selected_unit_ids == [9001], "Period includes idle fishing boats")
	game.session.record_alert(Vector2i(12, 14))
	game.session.record_alert(Vector2i(24, 21))
	var latest: Vector2 = game.renderer.tile_to_iso_elevated(24.5, 21.5)
	var previous: Vector2 = game.renderer.tile_to_iso_elevated(12.5, 14.5)
	press_key(KEY_HOME)
	check(game.camera.position == latest, "Home jumps to latest alert")
	press_key(KEY_HOME)
	check(game.camera.position == previous, "Home cycles to earlier alert")
	press_key(KEY_SPACE)
	check(game.camera.position == latest, "Space always jumps to latest alert")
