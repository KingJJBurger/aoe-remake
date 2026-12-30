extends "res://scripts/editor/editor_view.gd"

const PlayerSettings := preload("res://scripts/editor/player_settings.gd")
const BrushCatalog := preload("res://scripts/editor/brush_catalog.gd")
const EditHistory := preload("res://scripts/editor/edit_history.gd")
const ObjectPlacement := preload("res://scripts/editor/object_placement.gd")
const EditorCanvasScript := preload("res://scripts/editor/editor_canvas.gd")

const ScnCodecScript := preload("res://scripts/editor/scn_codec.gd")

## Modular Scenario & Map Builder with HUD-Zoom support and clean public interfaces.
## A copy of the playable layer is saved separately (`user://scenarios/`). The source SCN remains immutable.

signal saved(path: String)
signal scenario_saved(path: String, meta: Dictionary)
signal exported_scn(path: String)
signal data_changed(summary: Dictionary)
signal closed()


# Backwards-compatible brush tables (indices 0..9 match legacy callers of paint(tile, tool, r))
const BRUSHES := [
	"Gras", "Wasser", "Sand", "Furt", "Wald",
	"Beeren", "Gold", "Stein", "Fisch", "Entfernen",
	"Erde / Steppe", "Höhe +1 (Hügel)", "Höhe −1 (Tal)", "Ebnen (Höhe 0)",
	"Gazelle", "Elefant", "Löwe", "Ruine", "Artefakt",
]
const OBJECTS := [0, 0, 0, 80, 365, 59, 66, 102, 53, 0, 0, 0, 0, 0, 65, 48, 126, 158, 159]
const TERRAINS := [0, 1, 6, 4, 10]
const TERRAIN_NAMES := {
	0: "Gras", 1: "Wasser", 2: "Strand", 3: "Furt", 4: "Furt",
	6: "Sand", 10: "Wald", 13: "Wald", 19: "Wald", 20: "Gras", 22: "Steppe",
}
const COLORS := BrushCatalog.COLORS
const MARKERS := BrushCatalog.MARKERS
const MARKER_NAMES := {
	59: "Beeren", 66: "Goldmine", 102: "Steinbruch", 53: "Fisch", 52: "Fisch",
	80: "Furt-Stein", 365: "Wald", 366: "Wald", 367: "Wald",
	65: "Gazelle", 48: "Elefant", 126: "Löwe", 158: "Ruine", 159: "Artefakt",
}
const PLAYER_COLORS := EditorCanvasScript.PLAYER_COLORS

var document := ScenarioDocument.new()
var player_settings := PlayerSettings.new(self, document)
var data: Dictionary:
	get: return document.data
	set(value): document.data = value
var source_id: String:
	get: return document.source_id
	set(value): document.source_id = value
var side: int:
	get: return document.side
	set(value): document.side = value
var rules: Array:
	get: return document.rules
	set(value): document.rules = value
var protected_cells: Dictionary:
	get: return document.protected_cells
	set(value): document.protected_cells = value
var cells: Dictionary:
	get: return document.cells
	set(value): document.cells = value
var source_root: String = ""

# Extensible Brush Registry (Interface)
var brushes := BrushCatalog.new()

# Editing state
var edits := EditHistory.new(document)
var placement := ObjectPlacement.new(document, edits)
var history: Array[Dictionary]:
	get: return edits.history
var redo_stack: Array[Dictionary]:
	get: return edits.redo_stack
var stroke := {}
var painting := false
var rmb_panning := false


static func rule_label(rule: Dictionary) -> String:
	return PlayerSettings.rule_label(rule)


## Public Interface: Create a clean, Rust-valid blank scenario dictionary (48..200, 2..8 players).
static func create_blank_template(side_len: int = 96, player_count: int = 2, base_terrain: int = 0, title: String = "Neue Karte") -> Dictionary:
	return ScenarioDocument.create_blank_template(side_len, player_count, base_terrain, title)


## Public Interface: Introspect editor capabilities (sizes, brushes, goals, limits).
func get_editor_capabilities() -> Dictionary:
	return {
		"valid_sides": VALID_SIDES.duplicate(),
		"min_players": 2,
		"max_players": 8,
		"max_triggers": 24,
		"max_height": 8,
		"brushes": get_registered_brushes(),
		"goals": GOALS.keys(),
		"conditions": CONDITIONS.keys(),
		"effects": EFFECTS.keys(),
		"hud_zoom": hud_zoom,
	}


## Public Interface: Register or override a custom brush in the editor toolbar.
func register_brush(id: String, spec: Dictionary) -> void:
	brushes.register_brush(id, spec)
	_sync_brush_dropdown()


## Public Interface: Return all registered brushes.
func get_registered_brushes() -> Array[Dictionary]:
	return brushes.get_registered_brushes()


func _sync_brush_dropdown() -> void:
	if brush == null:
		return
	var prev := brush.selected
	brush.clear()
	for spec in brushes.entries:
		brush.add_item(str(spec["label"]))
	if brush.item_count > 0:
		brush.selected = clampi(prev, 0, brush.item_count - 1)
	_update_brush_swatch()


func _update_brush_swatch() -> void:
	if _brush_swatch == null or brush == null:
		return
	var idx := brush.selected
	if idx >= 0 and idx < brushes.entries.size():
		_brush_swatch.color = brushes.entries[idx]["color"]


## Public Interface: Open a brand-new blank custom scenario.
func open_new(side_len: int = 96, player_count: int = 2, original_root: String = "", p_hud_zoom: float = 1.0, orig_theme: bool = false, base_terrain: int = 0) -> void:
	var tmpl := create_blank_template(side_len, player_count, base_terrain, "Neue Karte (%d×%d)" % [side_len, side_len])
	open(tmpl, original_root, p_hud_zoom, orig_theme)


## Public Interface: Open an existing template dictionary in the Map Builder.
func open(template: Dictionary, original_root: String, p_hud_zoom: float = 1.0, orig_theme: bool = false) -> void:
	if brushes.entries.is_empty():
		brushes.init_defaults()
	hud_zoom = clampf(p_hud_zoom, 0.60, 2.00)
	is_original_theme = orig_theme
	source_root = original_root
	_load_template_into_state(template)
	if _body == null:
		_build_ui(data.players.size())
		_sync_brush_dropdown()
	_refresh_all_ui_from_state()
	_apply_editor_theme()
	_apply_editor_layout()
	_redraw()


## Public Interface: Validate the current scenario against exact Rust `Scenario::valid()` invariants.
func validate_scenario() -> Dictionary:
	return document.validate_scenario(str(title_input.text if title_input != null else data.get("title", "")))


## Public Interface: Export clean Rust-compatible Scenario dictionary.
func export_scenario_dict() -> Dictionary:
	var goal_key: String = str(GOALS.keys()[objective.selected]) if (objective != null and objective.selected >= 0 and objective.selected < GOALS.size()) else str(data.get("goal", "Standard"))
	return document.export_scenario_dict((title_input.text.strip_edges() if title_input != null else str(data.get("title", "Eigene Karte"))), goal_key)


## Public Interface: Import a Scenario dictionary and return validation result.
func import_scenario_dict(dict: Dictionary) -> Dictionary:
	var s := int(dict.get("side", 0))
	if s not in VALID_SIDES or not (dict.get("players") is Array) or not (dict.get("terrain") is Array):
		return {"ok": false, "errors": ["Ungültiges Szenario-Format (side/players/terrain fehlen)."]}
	_load_template_into_state(dict)
	_refresh_all_ui_from_state()
	_redraw()
	var rep := validate_scenario()
	data_changed.emit(rep.get("stats", {}))
	return rep


## Public Interface: Export current scenario JSON to an explicit path.
func export_json_file(path: String) -> bool:
	var v := validate_scenario()
	if not bool(v["ok"]):
		if status != null:
			status.text = "Validierungsfehler: " + "; ".join(v["errors"])
		return false
	var abs_dir := ProjectSettings.globalize_path(path.get_base_dir())
	if not abs_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(abs_dir)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(export_scenario_dict()))
	file.close()
	return true


## Public Interface: Import a scenario JSON file from disk.
func import_json_file(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		if status != null:
			status.text = "JSON-Datei konnte nicht gelesen werden."
		return false
	var rep := import_scenario_dict(parsed)
	if status != null:
		status.text = "Karte importiert (%d×%d, %d Spieler)." % [side, side, data.players.size()] if bool(rep["ok"]) else ("Import-Fehler: " + "; ".join(rep["errors"]))
	return bool(rep["ok"])


func _load_template_into_state(template: Dictionary) -> void:
	document.load_template(template)
	history.clear()
	redo_stack.clear()
	stroke.clear()
	focus_point = Vector2.ZERO
	zoom = 1.0
	place_mode = false


func _refresh_all_ui_from_state() -> void:
	if _header_lbl != null:
		_header_lbl.text = "KARTENEDITOR · %d × %d (%d Sp.)" % [side, side, data.players.size()]
	if title_input != null:
		title_input.text = str(data.get("title", "Eigene Karte")).left(48)
	player_settings.rebuild_formation_list()
	player_settings.rebuild_player_selectors()
	if objective != null:
		objective.selected = maxi(0, GOALS.keys().find(data.get("goal", "Standard")))
	player_settings.refresh_rules()
	player_settings.refresh_stockpile_inputs()
	_update_history_buttons()
	_update_brush_swatch()
	_update_hover_hud()


func _on_create_new_map() -> void:
	var s: int = VALID_SIDES[clampi(_new_side_opt.selected, 0, VALID_SIDES.size() - 1)]
	var pcount: int = _new_players_opt.selected + 2
	var bt: int = [0, 6, 1][clampi(_new_terrain_opt.selected, 0, 2)]
	var t_name := "Neue Karte (%d×%d)" % [s, s]
	var tmpl := create_blank_template(s, pcount, bt, t_name)
	_load_template_into_state(tmpl)
	_refresh_all_ui_from_state()
	_redraw()
	status.text = "Neue Karte %d×%d mit %d Spielern erstellt." % [s, s, pcount]
	data_changed.emit({"side": side, "players": pcount})


func _on_validate_clicked() -> void:
	var v := validate_scenario()
	if bool(v["ok"]):
		var w_txt := (" Hinweise: " + "; ".join(v["warnings"])) if not v["warnings"].is_empty() else ""
		var st: Dictionary = v["stats"]
		status.text = "✓ Gültig (%d×%d, %d Sp., %d Gaia, %d Regeln).%s" % [st["side"], st["side"], st["players"], st["gaia"], st["triggers"], w_txt]
	else:
		status.text = "✗ Fehler: " + "; ".join(v["errors"])


func _close_editor() -> void:
	closed.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).keycode
		var ctrl := (event as InputEventKey).ctrl_pressed
		if k == KEY_ESCAPE:
			_close_editor()
			get_viewport().set_input_as_handled()
		elif ctrl and k == KEY_Z:
			if (event as InputEventKey).shift_pressed:
				redo()
			else:
				undo()
			get_viewport().set_input_as_handled()
		elif ctrl and k == KEY_Y:
			redo()
			get_viewport().set_input_as_handled()


func _add_rule() -> void:
	player_settings.add_rule()


func _remove_rule(index: int) -> void:
	player_settings.remove_rule(index)


func _select_object(index: int) -> void:
	if index > 0:
		place_mode = false
		if _place_mode_btn != null:
			_place_mode_btn.set_pressed_no_signal(false)
	brush.disabled = index != 0 or place_mode
	radius.disabled = index != 0 or place_mode
	status.text = "Ziel auf der Karte antippen. Der weiße Ring zeigt das gewählte Objekt." if index else "Die Umgebung der Startobjekte ist geschützt."
	surface.queue_redraw()


func _place_player_object(owner_idx: int, kind: int, tile: Vector2i) -> bool:
	if not placement.place(owner_idx, kind, tile):
		return false
	player_settings.rebuild_formation_list()
	surface.queue_redraw()
	return true


func _delete_selected_player_object() -> void:
	if formation == null or formation.selected <= 0:
		status.text = "Zuerst ein Spieler-Objekt im Werkzeugmenü auswählen."
		return
	var which: Vector2i = formation.get_selected_metadata()
	if not placement.remove(which):
		status.text = "Spieler %d benötigt mindestens ein Dorfzentrum oder einen Arbeiter." % (which.x + 1)
		return
	formation.selected = 0
	player_settings.rebuild_formation_list()
	surface.queue_redraw()
	status.text = "Objekt von Spieler %d entfernt." % (which.x + 1)


func _move_object(which: Vector2i, tile: Vector2i) -> bool:
	if not placement.move(which, tile):
		return false
	surface.queue_redraw()
	return true


func _init() -> void:
	draw_map_requested.connect(_draw_map)
	canvas_input.connect(_paint_event)
	hover_changed.connect(_update_hover_hud)
	create_requested.connect(_on_create_new_map)
	object_selected.connect(_select_object)
	brush_selected.connect(_update_brush_swatch)
	undo_requested.connect(undo)
	redo_requested.connect(redo)
	delete_requested.connect(_delete_selected_player_object)
	validation_requested.connect(_on_validate_clicked)
	export_requested.connect(export_scn)
	save_requested.connect(save_copy)
	close_requested.connect(_close_editor)
	import_requested.connect(import_json_file)
	edits.changed.connect(_update_history_buttons)
	edits.tiles_changed.connect(_redraw)
	edits.objects_changed.connect(_on_objects_changed)


func _on_objects_changed(rebuild_list: bool) -> void:
	if rebuild_list:
		player_settings.rebuild_formation_list()
	surface.queue_redraw()


func _update_history_buttons() -> void:
	if _undo_btn != null:
		_undo_btn.disabled = history.is_empty()
	if _redo_btn != null:
		_redo_btn.disabled = redo_stack.is_empty()


func _projection() -> Transform2D:
	return EditorCanvasScript.projection(surface.size, side, zoom, focus_point)


func _draw_map() -> void:
	if not texture:
		return
	var moving := pan_mode or rmb_panning
	var preview := Vector2i(-1, -1) if moving else hover_tile
	var r := 0 if (place_mode or (formation != null and formation.selected > 0)) else (radius.selected if radius != null else 0)
	EditorCanvasScript.draw_map(surface, texture, _projection(), data, side, preview, r, place_mode, formation, hud_zoom)


func _redraw() -> void:
	var img := EditorCanvasScript.map_image(side, data, cells, COLORS, MARKERS)
	if texture == null or texture.get_width() != side or texture.get_height() != side:
		texture = ImageTexture.create_from_image(img)
	else:
		texture.update(img)
	if surface != null:
		surface.queue_redraw()


func _update_hover_hud() -> void:
	if _hover_lbl == null:
		return
	if hover_tile.x < 0 or hover_tile.x >= side or hover_tile.y < 0 or hover_tile.y >= side:
		_hover_lbl.text = "Zoom %.1f× · Rechtsklick: Verschieben · Mausrad: Zoom · Strg+Z/Y: Rückgängig" % zoom
		return
	var idx := hover_tile.y * side + hover_tile.x
	var t_name: String = TERRAIN_NAMES.get(int(data.terrain[idx]), "Gelände %d" % int(data.terrain[idx]))
	var h_val := int(data.height[idx])
	var obj_names: PackedStringArray = []
	for k in cells.get(idx, []):
		obj_names.append(str(MARKER_NAMES.get(int(k), "Obj #%d" % int(k))))
	var prot := " · Geschützt" if protected_cells.has(idx) else ""
	var obj_s := (" · " + ", ".join(obj_names)) if not obj_names.is_empty() else ""
	_hover_lbl.text = "Feld (%d, %d) · %s · Höhe %d%s%s · %.1f×" % [hover_tile.x, hover_tile.y, t_name, h_val, obj_s, prot, zoom]


func _paint_event(event: InputEvent) -> void:
	var pos: Vector2
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_zoom(1.5 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else (1.0 / 1.5), mb.position)
			_update_hover_hud()
			accept_event()
			return
		if mb.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			rmb_panning = mb.pressed
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		painting = mb.pressed
		pos = mb.position
	elif event is InputEventScreenTouch:
		painting = (event as InputEventScreenTouch).pressed
		pos = (event as InputEventScreenTouch).position
	elif event is InputEventMouseMotion or event is InputEventScreenDrag:
		pos = event.position
	else:
		return

	if (rmb_panning or (painting and pan_mode)):
		if event is InputEventMouseMotion or event is InputEventScreenDrag:
			focus_point -= event.relative / zoom
			focus_point = focus_point.clamp(-surface.size * 0.48, surface.size * 0.48)
			surface.queue_redraw()
		accept_event()
		return

	var tile := Vector2i((_projection().affine_inverse() * pos).floor())
	if tile != hover_tile:
		hover_tile = tile
		_update_hover_hud()
		surface.queue_redraw()

	if painting:
		if place_mode:
			painting = false
			var owner_i := _place_owner_opt.selected if _place_owner_opt != null else 0
			var kind_id: int = int(PLACEABLE_PLAYER_OBJECTS[clampi(_place_kind_opt.selected, 0, PLACEABLE_PLAYER_OBJECTS.size() - 1)]["id"])
			if _place_player_object(owner_i, kind_id, tile):
				status.text = "Objekt für Spieler %d bei (%d, %d) platziert." % [owner_i + 1, tile.x, tile.y]
			else:
				status.text = "Platzierung nicht möglich (Gelände oder Feld belegt)."
		elif formation != null and formation.selected > 0:
			painting = false
			if _move_object(formation.get_selected_metadata(), tile):
				status.text = "Verschoben auf Feld %d, %d." % [tile.x, tile.y]
			else:
				status.text = "Hier fehlt freier Platz oder das Gelände passt nicht."
		else:
			paint(tile, brush.selected, radius.selected)
	elif not stroke.is_empty():
		edits.remember({"tiles": stroke})
		stroke = {}
	accept_event()


## Paints a brush (index into `brushes.entries`) with radius `r` (0=1x1, 1=3x3, 2=5x5, 3=7x7).
func paint(center: Vector2i, tool: int, r: int) -> void:
	if brushes.paint(document, stroke, center, tool, r):
		_redraw()


func undo() -> void:
	edits.undo()


func redo() -> void:
	edits.redo()


func _copy_path(extension: String) -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var raw_title := (title_input.text if title_input != null else str(data.get("title", "karte"))).strip_edges().validate_filename().left(48)
	if raw_title.is_empty():
		raw_title = "karte"
	var prefix := DIR + raw_title + "_"
	var path := prefix + str(Time.get_ticks_usec()) + extension
	while FileAccess.file_exists(path):
		path = prefix + str(Time.get_ticks_usec()) + extension
	return path


func save_copy() -> void:
	var v := validate_scenario()
	if not bool(v["ok"]):
		status.text = "Speichern blockiert: " + "; ".join(v["errors"])
		return
	var path := _copy_path(".json")
	var exported := export_scenario_dict()
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		status.text = "Kopie konnte nicht angelegt werden."
		return
	file.store_string(JSON.stringify(exported))
	file.close()
	var meta := {
		"title": exported["title"],
		"side": exported["side"],
		"players": exported["players"].size(),
		"local": path.get_file(),
	}
	saved.emit(path)
	scenario_saved.emit(path, meta)
	_close_editor()


func export_scn() -> void:
	var path := _copy_path(".scn")
	if write_scn(path):
		exported_scn.emit(path)
		status.text = "Exportiert nach " + ProjectSettings.globalize_path(path)
	else:
		status.text = "SCN-Export benötigt eine klassische 1997-CD-Vorlage (ohne neu hinzugefügte Spielerobjekte)."


func write_scn(path: String) -> bool:
	# Keep the scenario header, AI and objectives intact. Copy
	# unchanged Gaia records byte-for-byte, assigning fresh IDs to new objects.
	if source_id.is_empty():
		return false
	var origin := source_root + "classic/" + source_id + ".source.json"
	if source_id.ends_with(".scn-source"):
		origin = DIR + source_id
	return ScnCodecScript.write_scn(path, origin, side, data, cells)
