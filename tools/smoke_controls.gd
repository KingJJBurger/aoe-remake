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


func click(pos: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	# Deliberately omit mouse motion: use the coordinates carried by the click.
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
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
	game._current_setup.seed = 1997
	game._current_setup.player_count = 2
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
	game.pause_btn.pressed.emit()
	check(game._paused, "Pause button")
	game.pause_btn.pressed.emit()
	check(not game._paused, "Resume button")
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

	game.queue_free()
	await process_frame
	print("CONTROLS TEST FAILED" if failed else "CONTROLS TEST OK")
	quit(1 if failed else 0)
