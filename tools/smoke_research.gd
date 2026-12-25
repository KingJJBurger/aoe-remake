# Run from the repository root with a debug bridge:
# godot --headless --path godot-client --script ../tools/smoke_research.gd -- --skip-intro --theme=original
extends SceneTree

var game
var failed := false

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true

func select_building(bid: int) -> void:
	game.renderer.selected_building_id = bid
	game.renderer.selected_unit_ids.clear()
	game._fetch_snapshot()
	game._rebuild_action_panel(true)
	await process_frame
	await process_frame

func hover_age() -> void:
	if game._is_touch_ui:
		return
	for btn in game.action_grid.get_children():
		if btn.get_meta("production", {}).get("index", 0) != -1:
			continue
		var event := InputEventMouseMotion.new()
		event.position = btn.get_global_rect().get_center()
		event.global_position = event.position
		root.push_input(event)
		for i in 6:
			await process_frame
			game._update_hover_tooltip()
			check(game.hover_panel.visible and "500 Nahrung" in game.hover_label.text, "Stable cost tooltip")
		if OS.get_cmdline_user_args().has("--capture-hud"):
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("/tmp/aoe-age-test.png")
		return
	check(false, "Missing age button")


func run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1366, 800)
	game = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game._current_setup.seed = 1997
	game._current_setup.player_count = 2
	game._start_skirmish_from_setup()
	game._paused = false
	game._sandbox_accum = -1000.0
	var bridge = game.bridge
	var snap = game._fetch_snapshot()
	var tc = snap.buildings[0]
	await select_building(int(tc.id))
	var rows: Array = game._production_rows(int(tc.id))
	check(rows.size() == 2 and rows[1].status == "MissingBuildings", "Stone Age town center")
	check(game._production_rows(-1).size() == 78, "Complete overview")
	if OS.get_cmdline_user_args().has("--dump-production"):
		var dump := FileAccess.open("/tmp/aoe-production.json", FileAccess.WRITE)
		dump.store_string(bridge.get_production_json(-1))
		dump.close()
	print(game._production_tip(rows[1]))
	await hover_age()
	if game.theme_loader.is_original():
		check(game.theme_loader.get_icon("tech_65") != null, "Tool age icon")
		check(game.theme_loader.get_fx_strip("whale_swim").get("count", 0) == 34, "Complete whale strip")
	var builder := int(snap.units[0].id)
	var renderer = game.renderer
	var original_snapshot = renderer.snapshot
	var cues := 0
	for tick in range(4, 1807, 4):
		renderer.snapshot = {"tick": tick}
		renderer._previous_tick = tick - 4
		cues += int(renderer.whale_sound_due(100))
	check(cues == 5, "Five whale sounds in 90 game seconds")
	renderer.snapshot = original_snapshot
	game.renderer.selected_unit_ids.append(builder)
	game._rebuild_action_panel(true)
	await process_frame
	bridge.issue_trigger_cheat("GIFTALL")
	bridge.issue_trigger_cheat("STEROIDS")
	for idx in [2, 3]:
		var placed := false
		for x in range(int(tc.tile.x) - 5, int(tc.tile.x) + 6):
			for y in range(int(tc.tile.y) - 5, int(tc.tile.y) + 6):
				if bridge.can_place_building(idx, x, y):
					bridge.issue_construct_building(PackedInt32Array([builder]), idx, x, y)
					placed = true
					break
			if placed:
				break
		check(placed, "Place building")
		for i in 120:
			bridge.step_local_sandbox()
	bridge.issue_trigger_cheat("STEROIDS")
	await select_building(int(tc.id))
	rows = game._production_rows(int(tc.id))
	print(game._production_tip(rows[1]))
	check(rows[1].status == "Ready", "Two different buildings")
	for btn in game.action_grid.get_children():
		if btn.get_meta("production", {}).get("index", 0) == -1:
			if game._is_touch_ui:
				btn.button_down.emit()
				await create_timer(0.65).timeout
				btn.button_up.emit()
				btn.pressed.emit()
				check("500 Nahrung" in game._touch_toast_lbl.text, "Hold for full costs")
				check(game._production_rows(int(tc.id))[1].status == "Ready", "Hold does not buy")
				btn.button_down.emit()
				btn.button_up.emit()
			btn.pressed.emit()
	await select_building(int(tc.id))
	check(game._production_rows(int(tc.id))[1].status == "Running", "Start age from action button")
	bridge.issue_cancel_research(int(tc.id))
	check(game._production_rows(int(tc.id))[1].status == "Ready", "Cancel age")
	bridge.issue_trigger_cheat("AGEUP")
	for b in game._fetch_snapshot().buildings:
		if int(b.owner) == 0 and b.kind in ["Granary", "StoragePit"]:
			await select_building(int(b.id))
			print(b.kind, " ", game.action_grid.get_child_count(), " actions")
			if OS.get_cmdline_user_args().has("--capture-hud"):
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png("/tmp/aoe-" + str(b.kind) + ".png")
			check(game.action_grid.get_child_count() >= 2, "Action grid")
	game._on_tech_tree_pressed()
	game._tech_tabs.current_tab = 1
	if OS.get_cmdline_user_args().has("--capture-hud"):
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/aoe-tech-test.png")
	await process_frame
	game.queue_free()
	# Let the audio mixer release active playbacks before shutting down Godot.
	await create_timer(0.35).timeout
	await process_frame
	print("HUD TEST ", "FAIL" if failed else "OK")
	quit(int(failed))
