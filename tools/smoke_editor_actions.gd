# Run with godot --headless --path godot-client --script ../tools/smoke_editor_actions.gd
extends SceneTree

const ScenarioEditor := preload("res://scripts/scenario_editor.gd")

var editor := ScenarioEditor.new()
var failed := false


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func click_tile(tile: Vector2i) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = editor._projection() * (Vector2(tile) + Vector2(0.5, 0.5))
		event.pressed = down
		editor.surface.gui_input.emit(event)


func run() -> void:
	root.size = Vector2i(1366, 800)
	root.add_child(editor)
	editor.open_new(48, 2)
	await process_frame
	await process_frame
	editor.register_brush("test", {"kind": "terrain", "terrain": 6})
	editor.brush.selected = editor.brush.item_count - 1
	editor.brush.item_selected.emit(editor.brush.selected)
	var tile := Vector2i(24, 24)
	var index := tile.y * editor.side + tile.x
	click_tile(tile)
	check(editor.data.terrain[index] == 6 and editor.history.size() == 1, "Custom brush stroke")
	editor._undo_btn.pressed.emit()
	check(editor.data.terrain[index] == 0 and not editor._redo_btn.disabled, "Undo terrain")
	editor._redo_btn.pressed.emit()
	check(editor.data.terrain[index] == 6, "Redo terrain")

	editor._place_kind_opt.selected = 1
	editor._place_mode_btn.button_pressed = true
	click_tile(tile)
	var units: Array = editor.data.players[0]
	check(units.size() == 5 and editor.protected_cells.has(index), "Place worker and protect tile")
	editor.formation.selected = 5
	editor.formation.item_selected.emit(5)
	editor._delete_obj_btn.pressed.emit()
	check(units.size() == 4 and not editor.protected_cells.has(index), "Remove worker")
	editor._undo_btn.pressed.emit()
	check(units.size() == 5 and editor.protected_cells.has(index), "Undo removal")
	editor._redo_btn.pressed.emit()
	check(units.size() == 4 and not editor.protected_cells.has(index), "Redo removal")

	editor._stock_owner_opt.selected = 1
	editor._stock_owner_opt.item_selected.emit(1)
	editor._stock_spins[0].value = 350
	await process_frame
	editor.rule_slot.selected = 2
	editor.rule_requested.emit()
	var scenario := editor.export_scenario_dict()
	check(scenario.stockpiles[1][0] == 350 and scenario.stockpiles[0][0] == 200, "Player stockpiles")
	check(scenario.triggers.size() == 1 and scenario.triggers[0].slot == 2, "Rule owner")
	editor.open_new(72, 3)
	check(editor.history.is_empty() and editor.redo_stack.is_empty() and editor.rules.is_empty(), "Fresh map")
	check(editor.rule_slot.item_count == 4 and editor._stock_owner_opt.item_count == 3, "Rebuild player selectors")
	check(editor.import_scenario_dict(scenario).ok and editor.export_scenario_dict() == scenario, "Scenario round trip")
	editor.queue_free()
	await process_frame
	if not failed:
		print("EDITOR ACTIONS TEST OK")
	quit(1 if failed else 0)
