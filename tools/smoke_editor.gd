# Run with a disposable XDG_DATA_HOME. Writes one custom map and a new SCN.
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
	game._setup_panel.visible = true
	game._setup_opts.classic_map.selected = 1
	game._select_template(1)
	game._open_editor()
	await process_frame
	var editor = game._scenario_editor
	check(editor.side == 200, "Editor missing map")
	var cell := Vector2i(81, 82)
	var key := 82 * 200 + 81
	var previous := int(editor.data.terrain[key])
	editor.paint(cell, 1, 0)
	check(int(editor.data.terrain[key]) == 1, "Water placement")
	editor.history.append(editor.stroke)
	editor.stroke = {}
	editor.undo()
	check(int(editor.data.terrain[key]) == previous, "Undo stroke")
	var worker := Vector2i(0, 1)
	editor.formation.selected = 2
	editor._select_object(2)
	check(editor.brush.disabled and editor.formation.get_selected_metadata() == worker, "Worker picker")
	check(not editor._move_object(worker, Vector2i(105, 198)), "No town center overlap")
	check(not editor._move_object(worker, Vector2i(-1, 200)), "No off-map placement")
	check(editor._move_object(worker, Vector2i(108, 193)), "Move worker")
	editor.undo()
	check(int(editor.data.players[0][1][2]) == 195, "Undo worker")
	check(editor._move_object(worker, Vector2i(108, 193)), "Place worker")
	editor.paint(Vector2i(108, 193), 1, 0)
	check(int(editor.data.terrain[193 * 200 + 108]) == 0, "New worker position protected")
	editor.paint(cell, 6, 0)
	editor.objective.selected = 4
	editor.rule_slot.selected = 1
	editor.rule_condition.selected = 0
	editor.rule_threshold.value = 1
	editor.rule_effect.selected = 2
	editor.rule_amount.value = 123
	editor._add_rule()
	editor._add_rule()
	editor._remove_rule(1)
	check(editor.rules.size() == 1 and editor.rules[0].effect == "Wood", "Rule editor")
	editor.title_input.text = "Gold am Scheideweg"
	var path: String = editor._copy_path(".scn")
	check(editor.write_scn(path), "SCN export")
	check(not editor.write_scn(path), "Export must not overwrite existing files")
	print("SCN_FILE ", ProjectSettings.globalize_path(path))
	if OS.get_cmdline_user_args().has("--capture-hud"):
		for i in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/aoe-editor.png")
		editor.rule_toggle.button_pressed = true
		editor.rule_amount.visible = true
		for i in 4:
			await process_frame
		editor.rule_panel.get_parent().get_parent().scroll_vertical = 9999
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/tmp/aoe-rules.png")
	editor.save_copy()
	await process_frame
	game._read_setup_from_ui()
	check(game._current_setup.classic_map > 24, "Saved map selected")
	game._open_editor()
	await process_frame
	check(game._scenario_editor.rules.size() == 1, "Rule restored when reopening")
	game._handle_android_back_button()
	await process_frame
	check(not is_instance_valid(game._scenario_editor), "Android editor back")
	var config = game._local_config()
	game.bridge.start_skirmish_json(JSON.stringify(config))
	var world = JSON.parse_string(game.bridge.get_render_snapshot_json())
	check(world.map_width == 200 and world.scenario_goal == "Gold", "Editor goal in simulation")
	check(world.scenario_triggers.size() == 1, "Custom rule in simulation")
	var stock := int(world.players[0].wood)
	for n in 20:
		game.bridge.step_local_sandbox()
	var after = JSON.parse_string(game.bridge.get_render_snapshot_json())
	check(int(after.scenario_triggers[0].fired) == 1, "Rule applied to player one")
	check(int(after.players[0].wood) == stock + 123, "Wood reward")
	var save := "/tmp/aoe-editor.sav"
	check(game.bridge.save_local_game(save), "Save")
	var state = JSON.parse_string(FileAccess.get_file_as_string(save))
	check(state.resources.values().any(func(r): return r.tile.x == 81 and r.tile.y == 82 and r.kind == "Gold"), "Gold placement")
	var replay := "/tmp/aoe-editor.replay"
	check(game.bridge.save_replay_file(replay) and game.bridge.start_replay_file(replay), "Rule replay")
	game.bridge.step_replay_turn(16)
	game.bridge.step_replay_turn(4)
	var playback = JSON.parse_string(game.bridge.get_render_snapshot_json())
	check(playback.scenario_triggers == after.scenario_triggers and int(playback.players[0].wood) == stock + 123, "Replay reward")
	check(game.bridge.load_local_game(save), "Load after reward")
	game.bridge.step_local_sandbox()
	var restored = JSON.parse_string(game.bridge.get_render_snapshot_json())
	check(int(restored.players[0].wood) == stock + 123, "Reward only once")
	print("EDITOR TEST FAILED" if failed else "EDITOR TEST OK")
	game.queue_free()
	await process_frame
	await process_frame
	quit(1 if failed else 0)
