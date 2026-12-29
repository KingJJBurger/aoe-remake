extends Control

const UiThemeProviderScript := preload("res://scripts/ui_theme_provider.gd")

## Modular Scenario & Map Builder with HUD-Zoom support and clean public interfaces.
## A copy of the playable layer is saved separately (`user://scenarios/`). The source SCN remains immutable.

signal saved(path: String)
signal scenario_saved(path: String, meta: Dictionary)
signal exported_scn(path: String)
signal data_changed(summary: Dictionary)
signal closed()

const DIR := "user://scenarios/"
const VALID_SIDES := [48, 72, 96, 120, 144, 200]
const SIDE_LABELS := {
	48: "48 × 48 (Winzig)",
	72: "72 × 72 (Klein)",
	96: "96 × 96 (Mittel)",
	120: "120 × 120 (Groß)",
	144: "144 × 144 (Riesig)",
	200: "200 × 200 (Gigantisch)",
}

const GOALS := {
	"Standard": "Normale Siegbedingung",
	"Bronze": "Zuerst Bronzezeit erreichen",
	"Iron": "Zuerst Eisenzeit erreichen",
	"Food": "5.000 Nahrung sammeln",
	"Gold": "2.000 Gold sammeln",
	"Kills": "20 Gegner besiegen",
}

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
const COLORS := {
	0: "91a458", 1: "245a8b", 2: "dbbc79", 3: "70afc3", 4: "70afc3",
	6: "cfac6d", 10: "315735", 13: "46622e", 19: "305536", 20: "476a33", 22: "9c8353",
}
const MARKERS := {
	59: "e56352", 66: "ffde42", 102: "ddd9cd", 53: "97e4ff", 52: "97e4ff",
	80: "79bfc8", 365: "1c4529", 366: "1c4529", 367: "1c4529",
	65: "f3b46b", 48: "bba592", 126: "d9843b", 158: "d6d2c4", 159: "67e8f9",
}
const MARKER_NAMES := {
	59: "Beeren", 66: "Goldmine", 102: "Steinbruch", 53: "Fisch", 52: "Fisch",
	80: "Furt-Stein", 365: "Wald", 366: "Wald", 367: "Wald",
	65: "Gazelle", 48: "Elefant", 126: "Löwe", 158: "Ruine", 159: "Artefakt",
}
const PLACEABLE_PLAYER_OBJECTS := [
	{"id": 109, "label": "Dorfzentrum (3×3)"},
	{"id": 83, "label": "Dorfbewohner (1×1)"},
	{"id": 70, "label": "Haus (2×2)"},
	{"id": 299, "label": "Späher (1×1)"},
	{"id": 12, "label": "Kaserne (3×3)"},
	{"id": 79, "label": "Wachturm (2×2)"},
	{"id": 45, "label": "Hafen (3×3, Küste)"},
	{"id": 17, "label": "Transporter (Wasser)"},
]
const PLAYER_COLORS := [
	Color("3b82f6"), Color("ef4444"), Color("facc15"), Color("a855f7"),
	Color("f97316"), Color("06b6d4"), Color("22c55e"), Color("ec4899"),
]

const CONDITIONS := {
	"Seconds": "Spielsekunden", "Food": "Nahrung gesammelt", "Wood": "Holz gesammelt",
	"Gold": "Gold gesammelt", "Stone": "Stein gesammelt", "Kills": "Einheiten besiegt",
	"Buildings": "Gebäude errichtet", "Razed": "Gebäude zerstört",
	"Conversions": "Einheiten bekehrt", "Age": "Zeitalter (1–4)",
}
const EFFECTS := {"Victory": "Teamsieg", "Food": "Nahrung", "Wood": "Holz", "Gold": "Gold", "Stone": "Stein"}

var data: Dictionary = {}
var source_id: String = ""
var source_root: String = ""
var side: int = 96
var hud_zoom: float = 1.0
var is_original_theme: bool = false

# UI nodes
var _back_rect: ColorRect
var _body: HBoxContainer
var _scroll: ScrollContainer
var _sidebar: VBoxContainer
var _sidebar_panel: PanelContainer
var _header_lbl: Label
var _hover_panel: PanelContainer
var _hover_lbl: Label
var _brush_swatch: ColorRect
var surface: Control
var texture: ImageTexture
var status: Label
var brush: OptionButton
var radius: OptionButton
var objective: OptionButton
var formation: OptionButton
var title_input: LineEdit
var _undo_btn: Button
var _redo_btn: Button
var _pan_btn: Button
var _new_map_toggle: Button
var _new_map_panel: VBoxContainer
var _new_side_opt: OptionButton
var _new_players_opt: OptionButton
var _new_terrain_opt: OptionButton
var _place_toggle: Button
var _place_panel: VBoxContainer
var _place_owner_opt: OptionButton
var _place_kind_opt: OptionButton
var _place_mode_btn: Button
var _delete_obj_btn: Button
var _stock_toggle: Button
var _stock_panel: VBoxContainer
var _stock_owner_opt: OptionButton
var _stock_spins: Array[SpinBox] = []
var _import_dialog: FileDialog

# Rules UI
var rule_slot: OptionButton
var rule_condition: OptionButton
var rule_effect: OptionButton
var rule_threshold: SpinBox
var rule_amount: SpinBox
var rule_list: VBoxContainer
var rule_toggle: Button
var rule_panel: VBoxContainer
var rules: Array = []

# Extensible Brush Registry (Interface)
var _brush_registry: Array[Dictionary] = []

# Editing state
var protected_cells := {}
var cells := {}
var history: Array[Dictionary] = []
var redo_stack: Array[Dictionary] = []
var stroke := {}
var painting := false
var rmb_panning := false
var pan_mode := false
var place_mode := false
var hover_tile := Vector2i(-1, -1)
var focus_point := Vector2.ZERO
var zoom := 1.0


static func rule_label(rule: Dictionary) -> String:
	var reward := "Teamsieg" if rule.effect == "Victory" else "+%d %s" % [rule.amount, EFFECTS[rule.effect]]
	return "%s ≥ %d → %s" % [CONDITIONS[rule.condition], rule.threshold, reward]


## Public Interface: Create a clean, Rust-valid blank scenario dictionary (48..200, 2..8 players).
static func create_blank_template(side_len: int = 96, player_count: int = 2, base_terrain: int = 0, title: String = "Neue Karte") -> Dictionary:
	var s := side_len if side_len in VALID_SIDES else 96
	var pcount := clampi(player_count, 2, 8)
	var total := s * s
	var terrain := PackedInt32Array()
	terrain.resize(total)
	terrain.fill(base_terrain)
	var height := PackedInt32Array()
	height.resize(total)
	height.fill(0)

	var players: Array = []
	var stockpiles: Array = []
	var cameras: Array = []
	var gaia: Array = []
	var cx := float(s) * 0.5
	var cy := float(s) * 0.5
	var ring_r := float(s) * 0.32

	for i in range(pcount):
		var ang := TAU * float(i) / float(pcount) - PI * 0.25
		var px := clampi(int(round(cx + cos(ang) * ring_r)), 8, s - 9)
		var py := clampi(int(round(cy + sin(ang) * ring_r)), 8, s - 9)
		# Ensure dry land island around start if base_terrain is Water (1)
		if base_terrain == 1:
			for dy in range(-8, 9):
				for dx in range(-8, 9):
					if dx * dx + dy * dy <= 58:
						var tx := clampi(px + dx, 1, s - 2)
						var ty := clampi(py + dy, 1, s - 2)
						terrain[ty * s + tx] = 0 if (dx * dx + dy * dy <= 42) else 6
		var group: Array = [
			[109, px, py],
			[83, clampi(px + 2, 1, s - 2), clampi(py + 2, 1, s - 2)],
			[83, clampi(px - 2, 1, s - 2), clampi(py + 2, 1, s - 2)],
			[83, clampi(px, 1, s - 2), clampi(py + 3, 1, s - 2)],
		]
		players.append(group)
		stockpiles.append([200, 200, 0, 0])
		cameras.append([px, py])
		# Starter resources near each base (berries, gold, stone, small wood cluster)
		for bo in [Vector2i(4, -3), Vector2i(5, -3), Vector2i(4, -2), Vector2i(5, -2)]:
			gaia.append([59, clampi(px + bo.x, 1, s - 2), clampi(py + bo.y, 1, s - 2)])
		for go in [Vector2i(-5, -3), Vector2i(-6, -3), Vector2i(-5, -2)]:
			gaia.append([66, clampi(px + go.x, 1, s - 2), clampi(py + go.y, 1, s - 2)])
		for so in [Vector2i(-5, 4), Vector2i(-4, 4)]:
			gaia.append([102, clampi(px + so.x, 1, s - 2), clampi(py + so.y, 1, s - 2)])
		for wo in [Vector2i(5, 4), Vector2i(6, 4), Vector2i(5, 5), Vector2i(6, 5), Vector2i(7, 5)]:
			var wx := clampi(px + wo.x, 1, s - 2)
			var wy := clampi(py + wo.y, 1, s - 2)
			terrain[wy * s + wx] = 10
			gaia.append([365, wx, wy])

	return {
		"title": title,
		"source": "",
		"side": s,
		"goal": "Standard",
		"triggers": [],
		"terrain": Array(terrain),
		"height": Array(height),
		"gaia": gaia,
		"players": players,
		"stockpiles": stockpiles,
		"diplomacy": [],
		"cameras": cameras,
	}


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
	var entry := {
		"id": id,
		"label": str(spec.get("label", id)),
		"kind": str(spec.get("kind", "terrain")),
		"terrain": int(spec.get("terrain", -1)),
		"object": int(spec.get("object", 0)),
		"elev_delta": int(spec.get("elev_delta", 0)),
		"color": spec.get("color", Color("82734e")),
	}
	for i in range(_brush_registry.size()):
		if str(_brush_registry[i]["id"]) == id:
			_brush_registry[i] = entry
			_sync_brush_dropdown()
			return
	_brush_registry.append(entry)
	_sync_brush_dropdown()


## Public Interface: Return all registered brushes.
func get_registered_brushes() -> Array[Dictionary]:
	if _brush_registry.is_empty():
		_init_default_brushes()
	var out: Array[Dictionary] = []
	for b in _brush_registry:
		out.append(b.duplicate(true))
	return out


func _init_default_brushes() -> void:
	_brush_registry.clear()
	var defs: Array[Dictionary] = [
		{"id": "grass", "label": "Gras", "kind": "terrain", "terrain": 0, "object": 0, "color": Color(COLORS[0])},
		{"id": "water", "label": "Wasser", "kind": "terrain", "terrain": 1, "object": 0, "color": Color(COLORS[1])},
		{"id": "sand", "label": "Sand", "kind": "terrain", "terrain": 6, "object": 0, "color": Color(COLORS[6])},
		{"id": "shallows", "label": "Furt", "kind": "terrain", "terrain": 4, "object": 80, "color": Color(COLORS[4])},
		{"id": "forest", "label": "Wald", "kind": "terrain", "terrain": 10, "object": 365, "color": Color(COLORS[10])},
		{"id": "berries", "label": "Beeren", "kind": "gaia", "terrain": -1, "object": 59, "color": Color(MARKERS[59])},
		{"id": "gold", "label": "Gold", "kind": "gaia", "terrain": -1, "object": 66, "color": Color(MARKERS[66])},
		{"id": "stone", "label": "Stein", "kind": "gaia", "terrain": -1, "object": 102, "color": Color(MARKERS[102])},
		{"id": "fish", "label": "Fisch", "kind": "gaia", "terrain": 1, "object": 53, "color": Color(MARKERS[53])},
		{"id": "clear", "label": "Entfernen", "kind": "clear", "terrain": -1, "object": 0, "color": Color("6a7280")},
		{"id": "dirt", "label": "Erde / Steppe", "kind": "terrain", "terrain": 22, "object": 0, "color": Color(COLORS[22])},
		{"id": "elev_up", "label": "Höhe +1 (Hügel)", "kind": "elev", "terrain": -1, "object": 0, "elev_delta": 1, "color": Color("d4c49a")},
		{"id": "elev_down", "label": "Höhe −1 (Tal)", "kind": "elev", "terrain": -1, "object": 0, "elev_delta": -1, "color": Color("6b624b")},
		{"id": "elev_flat", "label": "Ebnen (Höhe 0)", "kind": "elev", "terrain": -1, "object": 0, "elev_delta": -99, "color": Color("9b9582")},
		{"id": "gazelle", "label": "Gazelle", "kind": "gaia", "terrain": -1, "object": 65, "color": Color(MARKERS[65])},
		{"id": "elephant", "label": "Elefant", "kind": "gaia", "terrain": -1, "object": 48, "color": Color(MARKERS[48])},
		{"id": "lion", "label": "Löwe", "kind": "gaia", "terrain": -1, "object": 126, "color": Color(MARKERS[126])},
		{"id": "ruin", "label": "Ruine", "kind": "gaia", "terrain": -1, "object": 158, "color": Color(MARKERS[158])},
		{"id": "artifact", "label": "Artefakt", "kind": "gaia", "terrain": -1, "object": 159, "color": Color(MARKERS[159])},
	]
	for d in defs:
		_brush_registry.append(d)


func _sync_brush_dropdown() -> void:
	if brush == null:
		return
	var prev := brush.selected
	brush.clear()
	for spec in _brush_registry:
		brush.add_item(str(spec["label"]))
	if brush.item_count > 0:
		brush.selected = clampi(prev, 0, brush.item_count - 1)
	_update_brush_swatch()


func _update_brush_swatch() -> void:
	if _brush_swatch == null or brush == null:
		return
	var idx := brush.selected
	if idx >= 0 and idx < _brush_registry.size():
		_brush_swatch.color = _brush_registry[idx]["color"]


## Public Interface: Live HUD-Zoom update (called automatically by main.gd on zoom/resize changes).
func set_hud_zoom(z: float) -> void:
	hud_zoom = clampf(z, 0.60, 2.00)
	_apply_editor_layout()


## Public Interface: Synchronize editor chrome palette with Original 1997 vs Modern Dark UI.
func set_ui_theme(orig_theme: bool) -> void:
	is_original_theme = orig_theme
	_apply_editor_theme()


## Public Interface: Open a brand-new blank custom scenario.
func open_new(side_len: int = 96, player_count: int = 2, original_root: String = "", p_hud_zoom: float = 1.0, orig_theme: bool = false, base_terrain: int = 0) -> void:
	var tmpl := create_blank_template(side_len, player_count, base_terrain, "Neue Karte (%d×%d)" % [side_len, side_len])
	open(tmpl, original_root, p_hud_zoom, orig_theme)


## Public Interface: Open an existing template dictionary in the Map Builder.
func open(template: Dictionary, original_root: String, p_hud_zoom: float = 1.0, orig_theme: bool = false) -> void:
	if _brush_registry.is_empty():
		_init_default_brushes()
	hud_zoom = clampf(p_hud_zoom, 0.60, 2.00)
	is_original_theme = orig_theme
	source_root = original_root
	_load_template_into_state(template)
	if _body == null:
		_build_ui()
	_refresh_all_ui_from_state()
	_apply_editor_theme()
	_apply_editor_layout()
	_redraw()


## Public Interface: Validate the current scenario against exact Rust `Scenario::valid()` invariants.
func validate_scenario() -> Dictionary:
	var errors: Array[String] = []
	var warnings: Array[String] = []
	if side not in VALID_SIDES:
		errors.append("Ungültige Kartengröße %d (erlaubt: 48, 72, 96, 120, 144, 200)." % side)
	var n := side * side
	if data.get("terrain", []).size() != n:
		errors.append("Terrain-Länge stimmt nicht mit %d×%d überein." % [side, side])
	if data.get("height", []).size() != n:
		errors.append("Höhenkarten-Länge stimmt nicht mit %d×%d überein." % [side, side])
	else:
		for h in data.height:
			if int(h) < 0 or int(h) > 8:
				errors.append("Höhenwert außerhalb 0..8 gefunden.")
				break
	var players_arr: Array = data.get("players", [])
	if players_arr.size() < 2 or players_arr.size() > 8:
		errors.append("Spieleranzahl muss zwischen 2 und 8 liegen (aktuell: %d)." % players_arr.size())
	for pi in range(players_arr.size()):
		var grp: Array = players_arr[pi]
		var has_core := false
		for obj in grp:
			var k := int(obj[0])
			var ox := int(obj[1])
			var oy := int(obj[2])
			if k in [83, 109]:
				has_core = true
			if ox < 0 or ox >= side or oy < 0 or oy >= side:
				errors.append("Spieler %d hat Objekt außerhalb der Karte (%d,%d)." % [pi + 1, ox, oy])
		if not has_core:
			errors.append("Spieler %d benötigt mindestens ein Dorfzentrum oder einen Arbeiter." % (pi + 1))
	if rules.size() > 24:
		errors.append("Maximal 24 Regeln erlaubt (aktuell: %d)." % rules.size())
	if str(title_input.text if title_input != null else data.get("title", "")).strip_edges().is_empty():
		warnings.append("Kein Kartentitel gesetzt.")
	var gaia_count := 0
	for k in cells:
		gaia_count += cells[k].size()
	if gaia_count == 0:
		warnings.append("Keine Rohstoffe/Wälder (Gaia) auf der Karte platziert.")
	return {
		"ok": errors.is_empty(),
		"errors": errors,
		"warnings": warnings,
		"stats": {
			"side": side,
			"players": players_arr.size(),
			"gaia": gaia_count,
			"triggers": rules.size(),
		},
	}


## Public Interface: Export clean Rust-compatible Scenario dictionary.
func export_scenario_dict() -> Dictionary:
	var out := data.duplicate(true)
	out["side"] = side
	out["title"] = (title_input.text.strip_edges() if title_input != null else str(data.get("title", "Eigene Karte")))
	if str(out["title"]).is_empty():
		out["title"] = "Eigene Karte"
	out["source"] = source_id
	out["terrain"] = Array(PackedInt32Array(data.terrain))
	out["height"] = Array(PackedInt32Array(data.height))
	var p_clean: Array = []
	for group in data.players:
		var g_clean: Array = []
		for obj in group:
			g_clean.append(Array(PackedInt32Array(obj)))
		p_clean.append(g_clean)
	out["players"] = p_clean
	var sp_clean: Array = []
	for sp in data.get("stockpiles", []):
		if sp is Array and sp.size() >= 4:
			sp_clean.append([int(sp[0]), int(sp[1]), int(sp[2]), int(sp[3])])
	if sp_clean.size() == p_clean.size():
		out["stockpiles"] = sp_clean
	var goal_key: String = str(GOALS.keys()[objective.selected]) if (objective != null and objective.selected >= 0 and objective.selected < GOALS.size()) else str(data.get("goal", "Standard"))
	out["goal"] = goal_key
	var trig_clean: Array = []
	for r in rules:
		trig_clean.append({
			"slot": int(r.slot),
			"condition": str(r.condition),
			"threshold": int(r.threshold),
			"effect": str(r.effect),
			"amount": int(r.amount),
		})
	out["triggers"] = trig_clean
	var gaia_out: Array = []
	for i in cells:
		for kind in cells[i]:
			gaia_out.append([int(kind), int(i) % side, int(i) / side])
	out["gaia"] = gaia_out
	return out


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
	data = template.duplicate(true)
	side = int(data.get("side", 96))
	source_id = str(data.get("source", "")).get_file()
	cells.clear()
	history.clear()
	redo_stack.clear()
	stroke.clear()
	rules.clear()
	focus_point = Vector2.ZERO
	zoom = 1.0
	place_mode = false
	for o in data.get("gaia", []):
		var key := int(o[2]) * side + int(o[1])
		if not cells.has(key):
			cells[key] = []
		cells[key].append(int(o[0]))
	# Normalize stockpiles so every player slot has [food, wood, gold, stone]
	var sp: Array = data.get("stockpiles", [])
	if sp.size() < data.players.size():
		var fixed_sp: Array = []
		for i in range(data.players.size()):
			if i < sp.size() and sp[i] is Array and sp[i].size() >= 4:
				fixed_sp.append([int(sp[i][0]), int(sp[i][1]), int(sp[i][2]), int(sp[i][3])])
			else:
				fixed_sp.append([200, 200, 0, 0])
		data["stockpiles"] = fixed_sp
	for rule in data.get("triggers", []):
		rules.append({
			"slot": int(rule.slot),
			"condition": str(rule.condition),
			"threshold": int(rule.threshold),
			"effect": str(rule.effect),
			"amount": int(rule.amount),
		})
	_protect_starts()


func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 80
	focus_mode = Control.FOCUS_ALL

	_back_rect = ColorRect.new()
	_back_rect.color = Color("101917")
	add_child(_back_rect)
	_back_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_body = HBoxContainer.new()
	add_child(_body)
	_body.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 14)
	_body.add_theme_constant_override("separation", 14)

	# Left: Map Canvas + Floating Hover Coordinate HUD
	var canvas_wrap := Control.new()
	canvas_wrap.size_flags_horizontal = SIZE_EXPAND_FILL
	canvas_wrap.size_flags_vertical = SIZE_EXPAND_FILL
	canvas_wrap.clip_contents = true
	_body.add_child(canvas_wrap)

	surface = Control.new()
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.clip_contents = true
	surface.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	canvas_wrap.add_child(surface)
	surface.draw.connect(_draw_map)
	surface.gui_input.connect(_paint_event)
	surface.mouse_exited.connect(func() -> void:
		hover_tile = Vector2i(-1, -1)
		_update_hover_hud()
		surface.queue_redraw()
	)
	surface.resized.connect(surface.queue_redraw)

	_hover_panel = PanelContainer.new()
	_hover_panel.anchor_left = 0.0
	_hover_panel.anchor_right = 0.0
	_hover_panel.anchor_top = 1.0
	_hover_panel.anchor_bottom = 1.0
	_hover_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hover_panel.offset_left = 10.0
	_hover_panel.offset_bottom = -10.0
	_hover_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas_wrap.add_child(_hover_panel)
	_hover_lbl = Label.new()
	_hover_lbl.text = "Rechtsklick/Mittelklick: Verschieben · Mausrad: Zoom · Strg+Z/Y: Rückgängig"
	_hover_lbl.set_meta("_theme_role", UiThemeProviderScript.ROLE_TEXT_PRIMARY)
	_hover_lbl.add_theme_color_override("font_color", UiThemeProviderScript.color_for(UiThemeProviderScript.ROLE_TEXT_PRIMARY, is_original_theme))
	_hover_panel.add_child(_hover_lbl)

	# Right: Scrollable HUD-zoomed Sidebar inside PanelContainer
	_sidebar_panel = PanelContainer.new()
	_sidebar_panel.size_flags_vertical = SIZE_EXPAND_FILL
	_body.add_child(_sidebar_panel)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_sidebar_panel.add_child(_scroll)

	_sidebar = VBoxContainer.new()
	_sidebar.size_flags_horizontal = SIZE_EXPAND_FILL
	_sidebar.add_theme_constant_override("separation", 8)
	_scroll.add_child(_sidebar)

	_header_lbl = _label(_sidebar, "KARTENEDITOR")
	_header_lbl.set_meta("_editor_heading", true)

	title_input = LineEdit.new()
	title_input.max_length = 48
	title_input.placeholder_text = "Kartentitel eingeben..."
	_sidebar.add_child(title_input)

	# Section 1: New Map / Import JSON collapsible
	_new_map_toggle = _toggle_btn(_sidebar, "Neue Karte / Import  ▾")
	_new_map_panel = VBoxContainer.new()
	_new_map_panel.visible = false
	_new_map_panel.add_theme_constant_override("separation", 6)
	_sidebar.add_child(_new_map_panel)
	_new_map_toggle.toggled.connect(func(on: bool) -> void: _new_map_panel.visible = on)

	_label(_new_map_panel, "Kartengröße")
	var size_labels: Array = []
	for sv in VALID_SIDES:
		size_labels.append(SIDE_LABELS[sv])
	_new_side_opt = _options(_new_map_panel, size_labels)
	_new_side_opt.selected = 2  # 96x96 default
	_label(_new_map_panel, "Spieleranzahl")
	_new_players_opt = _options(_new_map_panel, ["2 Spieler", "3 Spieler", "4 Spieler", "5 Spieler", "6 Spieler", "7 Spieler", "8 Spieler"])
	_new_players_opt.selected = 2  # 4 players
	_label(_new_map_panel, "Grundgelände")
	_new_terrain_opt = _options(_new_map_panel, ["Grasland", "Wüste (Sand)", "Inseln (Wasser)"])
	var new_row := HBoxContainer.new()
	new_row.add_theme_constant_override("separation", 6)
	_new_map_panel.add_child(new_row)
	_button(new_row, "Neu erzeugen", _on_create_new_map)
	_button(new_row, "JSON laden", _open_import_dialog)

	# Section 2: Brush & Tool Selection
	_label(_sidebar, "Werkzeug & Pinsel")
	formation = _options(_sidebar, ["Gelände und Rohstoffe"])
	formation.set_item_metadata(0, Vector2i(-1, -1))
	formation.item_selected.connect(_select_object)

	var brush_row := HBoxContainer.new()
	brush_row.add_theme_constant_override("separation", 6)
	_sidebar.add_child(brush_row)
	_brush_swatch = ColorRect.new()
	_brush_swatch.custom_minimum_size = Vector2(26, 26)
	_brush_swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brush_row.add_child(_brush_swatch)
	brush = _options(brush_row, [])
	brush.size_flags_horizontal = SIZE_EXPAND_FILL
	brush.item_selected.connect(func(_idx: int) -> void:
		place_mode = false
		if _place_mode_btn != null:
			_place_mode_btn.set_pressed_no_signal(false)
		_update_brush_swatch()
		surface.queue_redraw()
	)
	_sync_brush_dropdown()

	radius = _options(_sidebar, ["1 × 1 Feld", "3 × 3 Felder", "5 × 5 Felder", "7 × 7 Felder"])

	# View & History Controls
	var view_row := HBoxContainer.new()
	view_row.add_theme_constant_override("separation", 6)
	_sidebar.add_child(view_row)
	_button(view_row, "−", func(): _zoom(0.5))
	_button(view_row, "+", func(): _zoom(2.0))
	_button(view_row, "1:1", func(): zoom = 1.0; focus_point = Vector2.ZERO; surface.queue_redraw())

	_pan_btn = _toggle_btn(_sidebar, "Ansicht verschieben (od. Rechtsklick)")
	_pan_btn.toggled.connect(func(enabled: bool) -> void: pan_mode = enabled)

	var hist_row := HBoxContainer.new()
	hist_row.add_theme_constant_override("separation", 6)
	_sidebar.add_child(hist_row)
	_undo_btn = _button(hist_row, "↶ Rückgängig", undo)
	_redo_btn = _button(hist_row, "↷ Wiederholen", redo)

	# Section 3: Player Objects (Place / Remove)
	_place_toggle = _toggle_btn(_sidebar, "Spieler-Objekte platzieren  ▾")
	_place_panel = VBoxContainer.new()
	_place_panel.visible = false
	_place_panel.add_theme_constant_override("separation", 6)
	_sidebar.add_child(_place_panel)
	_place_toggle.toggled.connect(func(on: bool) -> void: _place_panel.visible = on)

	_place_owner_opt = _options(_place_panel, [])
	var obj_labels: Array = []
	for po in PLACEABLE_PLAYER_OBJECTS:
		obj_labels.append(str(po["label"]))
	_place_kind_opt = _options(_place_panel, obj_labels)
	var place_row := HBoxContainer.new()
	place_row.add_theme_constant_override("separation", 6)
	_place_panel.add_child(place_row)
	_place_mode_btn = _toggle_btn(place_row, "Auf Karte setzen")
	_place_mode_btn.size_flags_horizontal = SIZE_EXPAND_FILL
	_place_mode_btn.toggled.connect(func(on: bool) -> void:
		place_mode = on
		if on:
			formation.selected = 0
			brush.disabled = true
			radius.disabled = true
			status.text = "Feld auf der Karte anklicken, um das Objekt für Spieler %d zu platzieren." % (_place_owner_opt.selected + 1)
		else:
			brush.disabled = formation.selected != 0
			radius.disabled = formation.selected != 0
		surface.queue_redraw()
	)
	_delete_obj_btn = _button(place_row, "Auswahl löschen", _delete_selected_player_object)

	# Section 4: Starting Stockpiles per Player (Rust Scenario.stockpiles interface!)
	_stock_toggle = _toggle_btn(_sidebar, "Start-Rohstoffe pro Spieler  ▾")
	_stock_panel = VBoxContainer.new()
	_stock_panel.visible = false
	_stock_panel.add_theme_constant_override("separation", 6)
	_sidebar.add_child(_stock_panel)
	_stock_toggle.toggled.connect(func(on: bool) -> void: _stock_panel.visible = on)
	_stock_owner_opt = _options(_stock_panel, [])
	_stock_owner_opt.item_selected.connect(func(_idx: int) -> void: _refresh_stockpile_inputs())
	var stock_grid := GridContainer.new()
	stock_grid.columns = 2
	stock_grid.add_theme_constant_override("h_separation", 6)
	stock_grid.add_theme_constant_override("v_separation", 4)
	_stock_panel.add_child(stock_grid)
	_stock_spins.clear()
	for r_idx in range(4):
		var rname: String = ["Nahrung:", "Holz:", "Gold:", "Stein:"][r_idx]
		_label(stock_grid, rname)
		var spb := SpinBox.new()
		spb.min_value = 0
		spb.max_value = 50000
		spb.step = 50
		spb.size_flags_horizontal = SIZE_EXPAND_FILL
		var cap_i := r_idx
		spb.value_changed.connect(func(val: float) -> void: _on_stockpile_changed(cap_i, int(val)))
		stock_grid.add_child(spb)
		_stock_spins.append(spb)

	# Section 5: Victory Objective & Declarative Rules
	_label(_sidebar, "Zusätzliches Siegesziel")
	objective = _options(_sidebar, GOALS.values())
	_build_rules(_sidebar)

	# Section 6: Validate, Save, Export, Close
	var save_row := HBoxContainer.new()
	save_row.add_theme_constant_override("separation", 6)
	_sidebar.add_child(save_row)
	_button(save_row, "Prüfen", _on_validate_clicked)
	_button(save_row, "SCN Export", export_scn)

	_button(_sidebar, "Kopie speichern & auswählen", save_copy)
	_button(_sidebar, "Schließen (Esc)", _close_editor)

	status = _label(_sidebar, "Tipp: Rechtsklick zieht die Ansicht, Mausrad zoomt, Strg+Z/Y macht Schritte rückgängig.")

	_import_dialog = FileDialog.new()
	_import_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_import_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_import_dialog.filters = PackedStringArray(["*.json ; AoE Remake Szenario"])
	_import_dialog.file_selected.connect(func(path: String) -> void: import_json_file(path))
	add_child(_import_dialog)

	resized.connect(_apply_editor_layout)


func _refresh_all_ui_from_state() -> void:
	if _header_lbl != null:
		_header_lbl.text = "KARTENEDITOR · %d × %d (%d Sp.)" % [side, side, data.players.size()]
	if title_input != null:
		title_input.text = str(data.get("title", "Eigene Karte")).left(48)
	_rebuild_formation_list()
	_rebuild_player_selectors()
	if objective != null:
		objective.selected = maxi(0, GOALS.keys().find(data.get("goal", "Standard")))
	_refresh_rules()
	_refresh_stockpile_inputs()
	_update_history_buttons()
	_update_brush_swatch()
	_update_hover_hud()


func _rebuild_formation_list() -> void:
	if formation == null:
		return
	var prev := formation.selected
	formation.clear()
	formation.add_item("Gelände und Rohstoffe")
	formation.set_item_metadata(0, Vector2i(-1, -1))
	var labels := {
		109: "Dorfzentrum", 83: "Arbeiter", 70: "Haus", 162: "Haus",
		299: "Späher", 17: "Transporter", 12: "Kaserne", 79: "Turm", 45: "Hafen",
	}
	for owner in data.players.size():
		var counts := {}
		for j in data.players[owner].size():
			var kind := int(data.players[owner][j][0])
			var lname: String = labels.get(kind, "Obj #%d" % kind)
			counts[lname] = counts.get(lname, 0) + 1
			formation.add_item("Spieler %d · %s %d" % [owner + 1, lname, counts[lname]])
			formation.set_item_metadata(formation.item_count - 1, Vector2i(owner, j))
	formation.selected = clampi(prev, 0, formation.item_count - 1)
	if brush != null:
		brush.disabled = (formation.selected != 0) or place_mode
	if radius != null:
		radius.disabled = (formation.selected != 0) or place_mode


func _rebuild_player_selectors() -> void:
	var pcount: int = data.players.size()
	if _place_owner_opt != null:
		var prev := _place_owner_opt.selected
		_place_owner_opt.clear()
		for i in range(pcount):
			_place_owner_opt.add_item("Spieler %d" % (i + 1))
		_place_owner_opt.selected = clampi(prev, 0, maxi(pcount - 1, 0))
	if _stock_owner_opt != null:
		var prev2 := _stock_owner_opt.selected
		_stock_owner_opt.clear()
		for i in range(pcount):
			_stock_owner_opt.add_item("Spieler %d" % (i + 1))
		_stock_owner_opt.selected = clampi(prev2, 0, maxi(pcount - 1, 0))
	if rule_slot != null:
		var prev3 := rule_slot.selected
		rule_slot.clear()
		rule_slot.add_item("Alle Spieler einzeln")
		for i in range(pcount):
			rule_slot.add_item("Spieler %d" % (i + 1))
		rule_slot.selected = clampi(prev3, 0, pcount)


func _refresh_stockpile_inputs() -> void:
	if _stock_owner_opt == null or _stock_spins.size() < 4:
		return
	var pi := clampi(_stock_owner_opt.selected, 0, maxi(data.players.size() - 1, 0))
	var sp: Array = data.get("stockpiles", [])
	var row: Array = sp[pi] if pi < sp.size() else [200, 200, 0, 0]
	for i in range(4):
		_stock_spins[i].set_value_no_signal(float(row[i]))


func _on_stockpile_changed(res_idx: int, value: int) -> void:
	if _stock_owner_opt == null:
		return
	var pi := clampi(_stock_owner_opt.selected, 0, maxi(data.players.size() - 1, 0))
	var sp: Array = data.get("stockpiles", [])
	while sp.size() <= pi:
		sp.append([200, 200, 0, 0])
	sp[pi][res_idx] = maxi(0, value)
	data["stockpiles"] = sp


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


func _open_import_dialog() -> void:
	if _import_dialog == null:
		return
	var def_dir := ProjectSettings.globalize_path(DIR)
	DirAccess.make_dir_recursive_absolute(def_dir)
	_import_dialog.current_dir = def_dir
	_import_dialog.popup_centered_ratio(0.65)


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


func _apply_editor_theme() -> void:
	if _back_rect == null:
		return
	var prov := UiThemeProviderScript.new()
	prov.set_tone_direct(is_original_theme, false)
	_back_rect.color = Color(0.16, 0.13, 0.09, 1.0) if is_original_theme else Color("101917")
	var panel_bg := Color(0.91, 0.84, 0.69, 0.99) if is_original_theme else Color(0.08, 0.12, 0.12, 0.95)
	var border_col := Color(0.38, 0.25, 0.11, 1.0) if is_original_theme else Color(0.32, 0.44, 0.40, 0.85)
	var sb := StyleBoxFlat.new()
	sb.bg_color = panel_bg
	sb.border_color = border_col
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 10.0
	sb.content_margin_bottom = 10.0
	if _sidebar_panel != null:
		_sidebar_panel.add_theme_stylebox_override("panel", sb)
		prov.apply_to_tree(_sidebar_panel)
	if _hover_panel != null:
		var hsb := StyleBoxFlat.new()
		hsb.bg_color = Color(0.95, 0.89, 0.75, 0.96) if is_original_theme else Color(0.06, 0.07, 0.08, 0.86)
		hsb.border_color = border_col
		hsb.set_border_width_all(1)
		hsb.set_corner_radius_all(5)
		hsb.content_margin_left = 10.0
		hsb.content_margin_right = 10.0
		hsb.content_margin_top = 4.0
		hsb.content_margin_bottom = 4.0
		_hover_panel.add_theme_stylebox_override("panel", hsb)
		prov.apply_to_tree(_hover_panel)


func _apply_editor_layout() -> void:
	if _body == null or _sidebar_panel == null:
		return
	var z := hud_zoom
	var vp := size if size.x > 100.0 else (get_viewport().get_visible_rect().size if get_viewport() != null else Vector2(1280.0, 720.0))
	var margin := int(round(12.0 * z))
	_body.offset_left = margin
	_body.offset_top = margin
	_body.offset_right = -margin
	_body.offset_bottom = -margin
	_body.add_theme_constant_override("separation", maxi(8, int(round(14.0 * z))))

	var side_w := clampf(roundf(340.0 * z), 240.0, maxf(260.0, vp.x * 0.44))
	_sidebar_panel.custom_minimum_size = Vector2(side_w, 0.0)
	if _sidebar != null:
		_sidebar.add_theme_constant_override("separation", maxi(4, int(round(7.0 * z))))
	if _brush_swatch != null:
		var sw := roundf(26.0 * z)
		_brush_swatch.custom_minimum_size = Vector2(sw, sw)
	if _hover_lbl != null:
		_hover_lbl.add_theme_font_size_override("font_size", maxi(10, int(round(12.5 * z))))

	var base_fs := maxi(10, int(round(13.5 * z)))
	var head_fs := maxi(12, int(round(16.0 * z)))
	var ctrl_h := roundf(34.0 * z)
	_scale_controls_recursive(_sidebar, base_fs, head_fs, ctrl_h)
	if surface != null:
		surface.queue_redraw()


func _scale_controls_recursive(node: Node, base_fs: int, head_fs: int, ctrl_h: float) -> void:
	if node == null:
		return
	if node is Label:
		var lbl := node as Label
		lbl.add_theme_font_size_override("font_size", head_fs if lbl.has_meta("_editor_heading") else base_fs)
	elif node is OptionButton:
		var ob := node as OptionButton
		ob.add_theme_font_size_override("font_size", base_fs)
		ob.custom_minimum_size.y = ctrl_h
		ob.fit_to_longest_item = false
		ob.clip_text = true
		ob.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var pop := ob.get_popup()
		if pop != null:
			pop.add_theme_font_size_override("font_size", base_fs)
	elif node is Button:
		var btn := node as Button
		btn.add_theme_font_size_override("font_size", base_fs)
		btn.custom_minimum_size.y = ctrl_h
		if btn.has_meta("_square_btn"):
			btn.custom_minimum_size.x = ctrl_h
	elif node is LineEdit:
		var le := node as LineEdit
		le.add_theme_font_size_override("font_size", base_fs)
		le.custom_minimum_size.y = ctrl_h
	elif node is SpinBox:
		var sp := node as SpinBox
		sp.custom_minimum_size.y = ctrl_h
		var sle := sp.get_line_edit()
		if sle != null:
			sle.add_theme_font_size_override("font_size", base_fs)
	for ch in node.get_children():
		_scale_controls_recursive(ch, base_fs, head_fs, ctrl_h)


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


func _number(parent: Control, limit: int, initial: int) -> SpinBox:
	var input := SpinBox.new()
	input.min_value = 1
	input.max_value = limit
	input.value = initial
	input.custom_minimum_size.y = 34
	parent.add_child(input)
	return input


func _build_rules(parent: Control) -> void:
	rule_toggle = _toggle_btn(parent, "Eigene Regeln (0)  ▾")
	rule_panel = VBoxContainer.new()
	rule_panel.visible = false
	rule_panel.add_theme_constant_override("separation", 5)
	parent.add_child(rule_panel)
	rule_toggle.toggled.connect(func(on: bool): rule_panel.visible = on)
	_label(rule_panel, "Jede Regel gilt einmal je Spieler im Remake. Beim SCN-Export entfällt sie.")
	rule_list = VBoxContainer.new()
	rule_panel.add_child(rule_list)
	var slots := ["Alle Spieler einzeln"]
	for i in data.players.size():
		slots.append("Spieler %d" % (i + 1))
	rule_slot = _options(rule_panel, slots)
	_label(rule_panel, "Wenn mindestens")
	rule_condition = _options(rule_panel, CONDITIONS.values())
	rule_threshold = _number(rule_panel, 999999, 60)
	rule_condition.item_selected.connect(func(index: int):
		rule_threshold.max_value = 4 if CONDITIONS.keys()[index] == "Age" else 999999)
	_label(rule_panel, "Dann gewähren")
	rule_effect = _options(rule_panel, EFFECTS.values())
	rule_amount = _number(rule_panel, 99999, 100)
	rule_amount.visible = false
	rule_effect.item_selected.connect(func(index: int): rule_amount.visible = index != 0)
	_button(rule_panel, "Regel hinzufügen", _add_rule)


func _add_rule() -> void:
	if rules.size() >= 24:
		status.text = "Maximal 24 Regeln pro Karte."
		return
	rules.append({
		"slot": rule_slot.selected,
		"condition": CONDITIONS.keys()[rule_condition.selected],
		"threshold": int(rule_threshold.value),
		"effect": EFFECTS.keys()[rule_effect.selected],
		"amount": int(rule_amount.value) if rule_effect.selected else 0,
	})
	_refresh_rules()
	_apply_editor_layout()


func _refresh_rules() -> void:
	if rule_toggle == null or rule_list == null:
		return
	rule_toggle.text = "Eigene Regeln (%d)  ▾" % rules.size()
	for child in rule_list.get_children():
		child.queue_free()
	for i in rules.size():
		var row := HBoxContainer.new()
		rule_list.add_child(row)
		var slot_i := clampi(int(rules[i].slot), 0, maxi(rule_slot.item_count - 1, 0))
		var who := rule_slot.get_item_text(slot_i) if rule_slot.item_count > 0 else "Alle"
		var lbl := _label(row, who + "\n" + rule_label(rules[i]))
		lbl.size_flags_horizontal = SIZE_EXPAND_FILL
		var remove := Button.new()
		remove.text = "×"
		remove.tooltip_text = "Regel entfernen"
		remove.set_meta("_square_btn", true)
		remove.custom_minimum_size = Vector2(34, 34)
		remove.pressed.connect(_remove_rule.bind(i))
		row.add_child(remove)


func _remove_rule(index: int) -> void:
	rules.remove_at(index)
	_refresh_rules()
	_apply_editor_layout()


func _protect_starts() -> void:
	protected_cells.clear()
	for group in data.players:
		for o in group:
			var x := int(o[1])
			var y := int(o[2])
			for row in range(maxi(0, y - 2), mini(side, y + 3)):
				for col in range(maxi(0, x - 2), mini(side, x + 3)):
					protected_cells[row * side + col] = true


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
	if owner_idx < 0 or owner_idx >= data.players.size():
		return false
	var ship := kind == 17
	var dock := kind == 45
	var w := _width(kind)
	var rect := Rect2i(tile - Vector2i.ONE * (w / 2), Vector2i.ONE * w)
	if not Rect2i(0, 0, side, side).encloses(rect):
		return false
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var i := y * side + x
			if not dock and ((int(data.terrain[i]) == 1) != ship):
				return false
			if not cells.get(i, []).is_empty():
				return false
	var new_obj := [kind, tile.x, tile.y]
	data.players[owner_idx].append(new_obj)
	var new_idx: int = int(data.players[owner_idx].size()) - 1
	_remember({"added_object": Vector2i(owner_idx, new_idx), "obj": new_obj.duplicate()})
	_protect_starts()
	_rebuild_formation_list()
	surface.queue_redraw()
	return true


func _delete_selected_player_object() -> void:
	if formation == null or formation.selected <= 0:
		status.text = "Zuerst ein Spieler-Objekt im Werkzeugmenü auswählen."
		return
	var which: Vector2i = formation.get_selected_metadata()
	var grp: Array = data.players[which.x]
	var obj: Array = grp[which.y]
	# Guarantee player retains at least one Town Center (109) or Villager (83)
	var core_count := 0
	for o in grp:
		if int(o[0]) in [83, 109]:
			core_count += 1
	if int(obj[0]) in [83, 109] and core_count <= 1:
		status.text = "Spieler %d benötigt mindestens ein Dorfzentrum oder einen Arbeiter." % (which.x + 1)
		return
	_remember({"removed_object": which, "obj": obj.duplicate()})
	grp.remove_at(which.y)
	_protect_starts()
	formation.selected = 0
	_rebuild_formation_list()
	surface.queue_redraw()
	status.text = "Objekt von Spieler %d entfernt." % (which.x + 1)


func _move_object(which: Vector2i, tile: Vector2i) -> bool:
	var obj: Array = data.players[which.x][which.y]
	var ship := int(obj[0]) == 17
	var width := _width(int(obj[0]))
	var rect := Rect2i(tile - Vector2i.ONE * (width / 2), Vector2i.ONE * width)
	if not Rect2i(0, 0, side, side).encloses(rect):
		return false
	var level := int(data.height[tile.y * side + tile.x])
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var i := y * side + x
			if (int(data.terrain[i]) == 1) != ship or not cells.get(i, []).is_empty():
				return false
			if width > 1 and (int(data.height[i]) != level or int(data.terrain[i]) in [3, 4]):
				return false
	for owner in data.players.size():
		for j in data.players[owner].size():
			if which == Vector2i(owner, j):
				continue
			var other: Array = data.players[owner][j]
			var sz_o := _width(int(other[0]))
			var corner := Vector2i(int(other[1]), int(other[2])) - Vector2i.ONE * (sz_o / 2)
			if rect.intersects(Rect2i(corner, Vector2i.ONE * sz_o)):
				return false
	_remember({"object": which, "before": obj.duplicate(), "after": [obj[0], tile.x, tile.y]})
	obj[1] = tile.x
	obj[2] = tile.y
	_protect_starts()
	surface.queue_redraw()
	return true


func _width(kind: int) -> int:
	if kind in [109, 12, 45]:
		return 3
	if kind in [70, 162, 79]:
		return 2
	return 1


func _remember(change: Dictionary) -> void:
	history.append(change)
	redo_stack.clear()
	if history.size() > 40:
		history.pop_front()
	_update_history_buttons()


func _update_history_buttons() -> void:
	if _undo_btn != null:
		_undo_btn.disabled = history.is_empty()
	if _redo_btn != null:
		_redo_btn.disabled = redo_stack.is_empty()


func _label(parent: Control, text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.set_meta("_theme_role", UiThemeProviderScript.ROLE_TEXT_PRIMARY)
	label.add_theme_color_override("font_color", UiThemeProviderScript.color_for(UiThemeProviderScript.ROLE_TEXT_PRIMARY, is_original_theme))
	parent.add_child(label)
	return label


func _options(parent: Control, values: Array) -> OptionButton:
	var option := OptionButton.new()
	for item in values:
		option.add_item(str(item))
	option.custom_minimum_size.y = 34
	option.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(option)
	return option


func _button(parent: Control, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 34
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _toggle_btn(parent: Control, text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.custom_minimum_size.y = 34
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(button)
	return button


func _projection() -> Transform2D:
	var unit := minf(surface.size.x * 0.48, surface.size.y * 0.93) / side * zoom
	var axis := Vector2(unit, unit * 0.5)
	return Transform2D(axis, Vector2(-axis.x, axis.y),
		surface.size * 0.5 - Vector2(0, side * axis.y) - focus_point * zoom)


func _draw_map() -> void:
	if not texture:
		return
	var proj := _projection()
	surface.draw_set_transform_matrix(proj)
	surface.draw_texture(texture, Vector2.ZERO)
	surface.draw_set_transform_matrix(Transform2D.IDENTITY)

	# Draw brush footprint preview when hovering map
	if hover_tile.x >= 0 and hover_tile.x < side and hover_tile.y >= 0 and hover_tile.y < side and not pan_mode and not rmb_panning:
		var r := 0 if (place_mode or (formation != null and formation.selected > 0)) else (radius.selected if radius != null else 0)
		var x0 := float(maxi(0, hover_tile.x - r))
		var y0 := float(maxi(0, hover_tile.y - r))
		var x1 := float(mini(side, hover_tile.x + r + 1))
		var y1 := float(mini(side, hover_tile.y + r + 1))
		var poly := PackedVector2Array([
			proj * Vector2(x0, y0),
			proj * Vector2(x1, y0),
			proj * Vector2(x1, y1),
			proj * Vector2(x0, y1),
			proj * Vector2(x0, y0),
		])
		var prev_col := Color(0.45, 0.95, 1.0, 0.90) if place_mode else Color(1.0, 0.95, 0.55, 0.85)
		surface.draw_polyline(poly, prev_col, maxf(1.5, 2.0 * hud_zoom))

	# Draw player start markers scaled cleanly with HUD zoom
	var badge_r := roundf(11.0 * clampf(hud_zoom, 0.80, 1.65))
	var badge_fs := int(round(14.0 * clampf(hud_zoom, 0.80, 1.65)))
	for i in data.players.size():
		var group: Array = data.players[i]
		if group.is_empty():
			continue
		var pcol: Color = PLAYER_COLORS[i % PLAYER_COLORS.size()]
		var start: Array = group[0]
		for obj in group:
			surface.draw_circle(proj * Vector2(obj[1] + 0.5, obj[2] + 0.5), maxf(3.0, 3.2 * hud_zoom), pcol)
		for o in group:
			if int(o[0]) == 109:
				start = o
				break
		var point := proj * Vector2(start[1] + 0.5, start[2] + 0.5)
		surface.draw_circle(point, badge_r, Color("172427"))
		surface.draw_arc(point, badge_r, 0, TAU, 30, pcol, maxf(2.0, 2.2 * hud_zoom))
		surface.draw_string(ThemeDB.fallback_font, point + Vector2(-badge_fs * 0.30, badge_fs * 0.36), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, badge_fs)

	if formation != null and formation.selected > 0:
		var which: Vector2i = formation.get_selected_metadata()
		if which.x >= 0 and which.x < data.players.size() and which.y >= 0 and which.y < data.players[which.x].size():
			var obj: Array = data.players[which.x][which.y]
			surface.draw_arc(proj * Vector2(obj[1] + 0.5, obj[2] + 0.5), badge_r + 5.0, 0, TAU, 40, Color.WHITE, 2.2)


func _redraw() -> void:
	var img := Image.create(side, side, false, Image.FORMAT_RGBA8)
	for i in side * side:
		var color := Color(COLORS.get(int(data.terrain[i]), "82734e"))
		for kind in cells.get(i, []):
			if MARKERS.has(kind):
				color = Color(MARKERS[kind])
		var h_val := float(data.height[i])
		img.set_pixel(i % side, i / side, color.lightened(h_val * 0.045))
	if texture == null or texture.get_width() != side or texture.get_height() != side:
		texture = ImageTexture.create_from_image(img)
	else:
		texture.update(img)
	if surface != null:
		surface.queue_redraw()


func _zoom(factor: float, point := Vector2.INF) -> void:
	if point != Vector2.INF and factor > 1.0:
		focus_point += (point - surface.size * 0.5) / zoom
	zoom = clampf(zoom * factor, 1.0, 12.0)
	if zoom <= 1.01:
		zoom = 1.0
		focus_point = Vector2.ZERO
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
		_remember({"tiles": stroke})
		stroke = {}
	accept_event()


## Paints a brush (index into `_brush_registry`) with radius `r` (0=1x1, 1=3x3, 2=5x5, 3=7x7).
func paint(center: Vector2i, tool: int, r: int) -> void:
	if _brush_registry.is_empty():
		_init_default_brushes()
	if tool < 0 or tool >= _brush_registry.size():
		return
	var spec: Dictionary = _brush_registry[tool]
	var kind: String = str(spec["kind"])
	var terr: int = int(spec["terrain"])
	var obj_id: int = int(spec["object"])
	var elev_delta: int = int(spec.get("elev_delta", 0))

	for y in range(maxi(0, center.y - r), mini(side, center.y + r + 1)):
		for x in range(maxi(0, center.x - r), mini(side, center.x + r + 1)):
			var i := y * side + x
			if protected_cells.has(i):
				continue
			if not stroke.has(i):
				stroke[i] = [int(data.terrain[i]), int(data.height[i]), cells.get(i, []).duplicate()]
			if kind == "elev":
				if int(data.terrain[i]) in [1, 4]:
					data.height[i] = 0
				elif elev_delta <= -90:
					data.height[i] = 0
				else:
					data.height[i] = clampi(int(data.height[i]) + elev_delta, 0, 8)
				continue
			if terr >= 0:
				data.terrain[i] = terr
			elif int(data.terrain[i]) in [1, 4, 10]:
				data.terrain[i] = 0
			if int(data.terrain[i]) in [1, 4]:
				data.height[i] = 0
			cells[i] = [] if obj_id == 0 else [obj_id]
	_redraw()


func undo() -> void:
	if history.is_empty():
		return
	var change: Dictionary = history.pop_back()
	if change.has("object"):
		var which: Vector2i = change.object
		var cur: Array = data.players[which.x][which.y].duplicate()
		data.players[which.x][which.y] = change.before.duplicate()
		redo_stack.append({"object": which, "before": change.before, "after": cur})
		_protect_starts()
		surface.queue_redraw()
	elif change.has("added_object"):
		var which: Vector2i = change.added_object
		if which.x < data.players.size() and which.y < data.players[which.x].size():
			data.players[which.x].remove_at(which.y)
		redo_stack.append(change)
		_protect_starts()
		_rebuild_formation_list()
		surface.queue_redraw()
	elif change.has("removed_object"):
		var which: Vector2i = change.removed_object
		data.players[which.x].insert(mini(which.y, data.players[which.x].size()), change.obj.duplicate())
		redo_stack.append(change)
		_protect_starts()
		_rebuild_formation_list()
		surface.queue_redraw()
	else:
		var tiles: Dictionary = change.get("tiles", change)
		var redo_tiles := {}
		for i in tiles:
			redo_tiles[i] = [int(data.terrain[i]), int(data.height[i]), cells.get(i, []).duplicate()]
			data.terrain[i] = tiles[i][0]
			data.height[i] = tiles[i][1]
			cells[i] = tiles[i][2].duplicate()
		redo_stack.append({"tiles": redo_tiles})
		_redraw()
	_update_history_buttons()


func redo() -> void:
	if redo_stack.is_empty():
		return
	var change: Dictionary = redo_stack.pop_back()
	if change.has("object"):
		var which: Vector2i = change.object
		var cur: Array = data.players[which.x][which.y].duplicate()
		data.players[which.x][which.y] = change.after.duplicate()
		history.append({"object": which, "before": cur, "after": change.after})
		_protect_starts()
		surface.queue_redraw()
	elif change.has("added_object"):
		var which: Vector2i = change.added_object
		data.players[which.x].insert(mini(which.y, data.players[which.x].size()), change.obj.duplicate())
		history.append(change)
		_protect_starts()
		_rebuild_formation_list()
		surface.queue_redraw()
	elif change.has("removed_object"):
		var which: Vector2i = change.removed_object
		if which.x < data.players.size() and which.y < data.players[which.x].size():
			data.players[which.x].remove_at(which.y)
		history.append(change)
		_protect_starts()
		_rebuild_formation_list()
		surface.queue_redraw()
	else:
		var tiles: Dictionary = change.get("tiles", change)
		var undo_tiles := {}
		for i in tiles:
			undo_tiles[i] = [int(data.terrain[i]), int(data.height[i]), cells.get(i, []).duplicate()]
			data.terrain[i] = tiles[i][0]
			data.height[i] = tiles[i][1]
			cells[i] = tiles[i][2].duplicate()
		history.append({"tiles": undo_tiles})
		_redraw()
	_update_history_buttons()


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
	if not FileAccess.file_exists(origin):
		return false
	var meta = JSON.parse_string(FileAccess.get_file_as_string(origin))
	if not meta is Dictionary or int(meta.size) > 4000000:
		return false
	var raw := Marshalls.base64_to_raw(meta.body).decompress(int(meta.size), FileAccess.COMPRESSION_DEFLATE)
	var start := int(meta.start)
	var offset := start + side * side * 3 + 132
	if start < 8 or offset + 4 > raw.size() or raw.decode_u32(start - 8) != side:
		return false
	var count := raw.decode_u32(offset)
	if offset + 4 + 23 * count > raw.size():
		return false
	for i in side * side:
		raw[start + 3 * i] = int(data.terrain[i])
		raw[start + 3 * i + 1] = int(data.height[i])
	var pending := cells.duplicate(true)
	var records := PackedByteArray()
	var pos := offset + 4
	for j in count:
		var i := int(raw.decode_float(pos + 4)) * side + int(raw.decode_float(pos))
		var kind := raw.decode_u16(pos + 16)
		if pending.has(i) and pending[i].has(kind):
			pending[i].erase(kind)
			records.append_array(raw.slice(pos, pos + 23))
		pos += 23
	var next_id := raw.decode_u32(0)
	for i in pending:
		for kind in pending[i]:
			var rec := PackedByteArray()
			rec.resize(23)
			rec.encode_float(0, i % side + 0.5)
			rec.encode_float(4, i / side + 0.5)
			rec.encode_u32(12, next_id)
			rec.encode_u16(16, kind)
			rec[18] = 2
			next_id += 1
			records.append_array(rec)
	# Match the same playable lists as the importer. Keep each object's
	# original id, facing and fractional position when moving it by whole tiles.
	var cursor := pos
	var owner := 0
	for slot in 8:
		if owner >= data.players.size():
			break
		if cursor + 4 > raw.size():
			return false
		var amount := raw.decode_u32(cursor)
		cursor += 4
		if cursor + amount * 23 > raw.size():
			return false
		var positions := []
		var playable := false
		for j in amount:
			var x := raw.decode_float(cursor)
			var y := raw.decode_float(cursor + 4)
			if x >= 0 and y >= 0 and x < side and y < side:
				positions.append(cursor)
				if raw.decode_u16(cursor + 16) in [83, 109]:
					playable = true
			cursor += 23
		if not playable:
			continue
		var group: Array = data.players[owner]
		if group.size() != positions.size():
			return false
		for j in group.size():
			var p := int(positions[j])
			if raw.decode_u16(p + 16) != int(group[j][0]):
				return false
			for axis in 2:
				var previous := raw.decode_float(p + axis * 4)
				raw.encode_float(p + axis * 4, int(group[j][axis + 1]) + (previous - floorf(previous)))
		owner += 1
	if owner != data.players.size():
		return false
	raw.encode_u32(0, next_id)
	raw.encode_u32(offset, records.size() / 23)
	var body := raw.slice(0, offset + 4)
	body.append_array(records)
	body.append_array(raw.slice(pos))
	# Classic SCN embeds the raw DEFLATE payload without zlib framing.
	var compressed := body.compress(FileAccess.COMPRESSION_DEFLATE)
	if compressed.size() < 7 or FileAccess.file_exists(path):
		return false
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		return false
	file.store_buffer(Marshalls.base64_to_raw(meta.header))
	file.store_buffer(compressed.slice(2, compressed.size() - 4))
	file.close()
	return true
