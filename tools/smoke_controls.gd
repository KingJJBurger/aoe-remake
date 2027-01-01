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
	game.queue_free()
	await process_frame
	print("CONTROLS TEST FAILED" if failed else "CONTROLS TEST OK")
	quit(1 if failed else 0)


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
