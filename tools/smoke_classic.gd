# godot --headless --path godot-client --script ../tools/smoke_classic.gd -- --desktop --skip-intro --theme=original
extends SceneTree

var failed := false

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true

func run() -> void:
	var game = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var bridge = game.bridge
	var loader = game.theme_loader
	var renderer = game.renderer
	check(game._classic_maps.filter(func(entry): return not entry.has("local")).size() == 24, "Missing CD templates")
	var villager: Dictionary = loader.get_unit_sheet(100)
	check(villager.has("state_frames") and int(villager.state_frames[1]) == 15, "Walking frames")
	check(int(villager.frame_ms[1]) == 70 and int(villager.replay_ms[0]) == 3000, "Walking and idle timing")
	check(loader.get_unit_sheet(105, 3).texture != loader.get_unit_sheet(105).texture, "Legion upgrade sprite")
	for row in villager.rects.size():
		check(villager.rects[row].size() == int(villager.state_frames[row / 5]), "Atlas row")
	renderer.snapshot = {"tick": 21}
	check(renderer._clip_frame(villager, 1, 0, 0.0) == 0, "Full walk cycle")
	renderer.snapshot = {"tick": 130}
	check(renderer._clip_frame(villager, 0, 0, 0.0) == 0, "Idle replay pause")
	var opts: Dictionary = game._setup_opts
	opts.classic_ai.selected = 1
	game._set_profile_enabled(1)
	check(opts.classic_profile.item_count == 8 and not opts.classic_profile.disabled, "CD profile selection")
	opts.classic_profile.selected = 3
	if OS.get_cmdline_user_args().has("--capture-hud"):
		opts.classic_map.selected = 1
		game._select_template(1)
		game._read_setup_from_ui()
		game._start_skirmish_from_setup()
		game._sandbox_accum = -1000.0
		game._fetch_snapshot()
		for n in 4:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/aoe-classic-start.png")
		game._setup_panel.visible = true
		for n in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/aoe-classic-setup.png")
		game._setup_panel.visible = false
	for i in 24:
		var entry: Dictionary = game._classic_maps[i]
		opts.player_count.selected = 6
		opts.classic_map.selected = i + 1
		game._select_template(i + 1)
		game._read_setup_from_ui()
		check(opts.map_size.disabled and game._current_setup.player_count == entry.players, "Template constraints")
		var config: Dictionary = game._local_config()
		config.seed = 1997
		bridge.start_skirmish_json(JSON.stringify(config))
		check(bridge.get_map_width() == entry.side, "Map width " + entry.id)
		var snap = JSON.parse_string(bridge.get_render_snapshot_json())
		check(snap.players.size() == entry.players, "Player count " + entry.id)
		check(snap.buildings.any(func(b): return b.kind == "TownCenter" and b.owner == 0), "Human town center")
		bridge.step_local_sandbox()
		print(entry.id, " ", entry.title, " ", entry.players)
	var save := "/tmp/aoe-classic-smoke.sav"
	var replay := "/tmp/aoe-classic-smoke.replay"
	check(bridge.save_local_game(save) and bridge.save_replay_file(replay), "Save game and replay")
	var data = JSON.parse_string(FileAccess.get_file_as_string(save))
	check(data.controllers.size() == 7 and data.controllers["1"].Classic.name.begins_with("EGYPT"), "CD AI selection")
	check(data.controllers["1"].Classic.sites.size() == 125, "CTY building slots")
	check(data.controllers["1"].Classic.personality.name == "AGGRES_3", "PER profile")
	check(data.controllers["1"].Classic.personality.attack_max == 7, "PER group limit")
	check(data.resources.size() > 500, "SCN resource placement")
	check(data.map.has("decorations") and data.map.decorations.size() > 100, "Phase 6 classic SCN decorations parsed")
	if loader.is_original():
		check(loader.get_named_original_sprite("resource_gold_mine_6", 302).has("texture"), "Gold mine 7th variant")
		check(loader.get_named_original_sprite("resource_stone_mine_6", 303).has("texture"), "Stone mine 7th variant")
		check(loader.get_named_original_sprite("cliff_10", 303).has("texture"), "Cliff 10 variant")
		check(loader.get_named_original_sprite("decor_grass_clump_1", 0).has("texture"), "Decor grass clump sprite")
		check(loader.get_named_original_sprite("decor_bones_1", 0).has("texture"), "Decor bones sprite")
		check(loader.get_named_original_sprite("decor_cactus_1", 0).has("texture"), "Decor cactus sprite")
		var prev_theme: String = loader.active_theme
		loader.set_theme(ThemeLoader.THEME_PIXEL_CLASSIC)
		renderer._rebuild_decor_spatial_cache(true)
		check(renderer._decor_ground_by_chunk.is_empty() and renderer._decor_tall_by_chunk.is_empty(), "Decor disabled outside Original themes")
		loader.set_theme(prev_theme)
	check(bridge.start_replay_file(replay), "Replay start")
	bridge.step_replay_turn(1)
	check(bridge.get_map_width() == 200 and bridge.get_sim_tick() > 0, "Replay map and clock")
	check(bridge.load_local_game(save), "Save restore")
	opts.classic_map.selected = 0
	opts.classic_ai.selected = 0
	game._set_profile_enabled(0)
	check(opts.classic_profile.disabled, "Unscripted mode")
	game._select_template(0)
	game._read_setup_from_ui()
	check(not opts.map_size.disabled and not game._local_config().has("orders_json"), "Built-in controls")
	print("CLASSIC TEST FAILED" if failed else "CLASSIC TEST OK")
	game.queue_free()
	await process_frame
	await process_frame
	quit(1 if failed else 0)
