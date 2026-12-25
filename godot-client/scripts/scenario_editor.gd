extends Control

# A copy of the playable layer is saved separately. The source SCN remains immutable.
signal saved(path: String)
const DIR := "user://scenarios/"
const GOALS := {
	"Standard": "Normale Siegbedingung",
	"Bronze": "Zuerst Bronzezeit erreichen",
	"Iron": "Zuerst Eisenzeit erreichen",
	"Food": "5.000 Nahrung sammeln",
	"Gold": "2.000 Gold sammeln",
	"Kills": "20 Gegner besiegen"
}
const BRUSHES := ["Gras", "Wasser", "Sand", "Furt", "Wald", "Beeren", "Gold", "Stein", "Fisch", "Entfernen"]
const OBJECTS := [0, 0, 0, 80, 365, 59, 66, 102, 53, 0]
const TERRAINS := [0, 1, 6, 4, 10]
const COLORS := {0: "91a458", 1: "245a8b", 2: "dbbc79", 3: "70afc3", 4: "70afc3",
	6: "cfac6d", 10: "315735", 13: "46622e", 19: "305536", 20: "476a33", 22: "3c652c"}
const MARKERS := {59: "e56352", 66: "ffde42", 102: "ddd9cd", 53: "97e4ff", 52: "97e4ff",
	80: "79bfc8", 365: "1c4529", 366: "1c4529", 367: "1c4529", 65: "f3b46b", 48: "bba592"}
var data: Dictionary
var source_id: String
var source_root: String
var side: int
var surface: Control
var texture: ImageTexture
var status: Label
var brush: OptionButton
var radius: OptionButton
var objective: OptionButton
var formation: OptionButton
var title_input: LineEdit
var protected_cells := {}
var cells := {}
var history: Array[Dictionary] = []
var stroke := {}
var painting := false
var pan_mode := false
var focus_point := Vector2.ZERO
var zoom := 1.0

const CONDITIONS := {
	"Seconds": "Spielsekunden", "Food": "Nahrung gesammelt", "Wood": "Holz gesammelt",
	"Gold": "Gold gesammelt", "Stone": "Stein gesammelt", "Kills": "Einheiten besiegt",
	"Buildings": "Gebäude errichtet", "Razed": "Gebäude zerstört",
	"Conversions": "Einheiten bekehrt", "Age": "Zeitalter (1–4)"
}
const EFFECTS := {"Victory": "Teamsieg", "Food": "Nahrung", "Wood": "Holz", "Gold": "Gold", "Stone": "Stein"}
var rule_slot: OptionButton
var rule_condition: OptionButton
var rule_effect: OptionButton
var rule_threshold: SpinBox
var rule_amount: SpinBox
var rule_list: VBoxContainer
var rule_toggle: Button
var rule_panel: VBoxContainer
var rules: Array = []

static func rule_label(rule: Dictionary) -> String:
	var reward := "Teamsieg" if rule.effect == "Victory" else "+%d %s" % [rule.amount, EFFECTS[rule.effect]]
	return "%s ≥ %d → %s" % [CONDITIONS[rule.condition], rule.threshold, reward]

func _number(parent: Control, limit: int, initial: int) -> SpinBox:
	var input := SpinBox.new()
	input.min_value = 1
	input.max_value = limit
	input.value = initial
	input.custom_minimum_size.y = 42
	parent.add_child(input)
	return input

func _build_rules(parent: Control) -> void:
	rule_toggle = Button.new()
	rule_toggle.custom_minimum_size.y = 42
	rule_toggle.toggle_mode = true
	parent.add_child(rule_toggle)
	rule_panel = VBoxContainer.new()
	rule_panel.visible = false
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
	for rule in data.get("triggers", []):
		rules.append({"slot": int(rule.slot), "condition": rule.condition, "threshold": int(rule.threshold),
			"effect": rule.effect, "amount": int(rule.amount)})
	_refresh_rules()

func _add_rule() -> void:
	if rules.size() >= 24:
		status.text = "Maximal 24 Regeln pro Karte."
		return
	rules.append({"slot": rule_slot.selected, "condition": CONDITIONS.keys()[rule_condition.selected],
		"threshold": int(rule_threshold.value), "effect": EFFECTS.keys()[rule_effect.selected],
		"amount": int(rule_amount.value) if rule_effect.selected else 0})
	_refresh_rules()

func _refresh_rules() -> void:
	rule_toggle.text = "Eigene Regeln (%d)  ▾" % rules.size()
	for child in rule_list.get_children():
		child.queue_free()
	for i in rules.size():
		var row := HBoxContainer.new()
		rule_list.add_child(row)
		var who := rule_slot.get_item_text(int(rules[i].slot))
		var label := _label(row, who + "\n" + rule_label(rules[i]))
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		var remove := Button.new()
		remove.text = "×"
		remove.tooltip_text = "Regel entfernen"
		remove.custom_minimum_size = Vector2(42, 42)
		remove.pressed.connect(_remove_rule.bind(i))
		row.add_child(remove)

func _remove_rule(index: int) -> void:
	rules.remove_at(index)
	_refresh_rules()

func open(template: Dictionary, original_root: String) -> void:
	data = template.duplicate(true)
	side = int(data.side)
	source_id = str(data.source).get_file()
	source_root = original_root
	for o in data.gaia:
		var key := int(o[2]) * side + int(o[1])
		if not cells.has(key):
			cells[key] = []
		cells[key].append(int(o[0]))
	_protect_starts()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 80
	var back := ColorRect.new()
	back.color = Color("101917")
	add_child(back)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var body := HBoxContainer.new()
	add_child(body)
	body.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 16)
	body.add_theme_constant_override("separation", 20)
	surface = Control.new()
	surface.size_flags_horizontal = SIZE_EXPAND_FILL
	surface.clip_contents = true
	surface.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	body.add_child(surface)
	surface.draw.connect(_draw_map)
	surface.gui_input.connect(_paint_event)
	surface.resized.connect(surface.queue_redraw)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = 326
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	var sidebar := VBoxContainer.new()
	sidebar.size_flags_horizontal = SIZE_EXPAND_FILL
	sidebar.add_theme_constant_override("separation", 9)
	scroll.add_child(sidebar)
	_label(sidebar, "KARTENEDITOR   /   %d × %d" % [side, side])
	title_input = LineEdit.new()
	title_input.text = str(data.title).left(44)
	title_input.max_length = 48
	sidebar.add_child(title_input)
	_label(sidebar, "Werkzeug")
	formation = _options(sidebar, ["Gelände und Rohstoffe"])
	formation.set_item_metadata(0, Vector2i(-1, -1))
	var labels := {109: "Dorfzentrum", 83: "Arbeiter", 70: "Haus", 162: "Haus", 299: "Späher", 17: "Transporter"}
	for owner in data.players.size():
		var counts := {}
		for j in data.players[owner].size():
			var kind := int(data.players[owner][j][0])
			if labels.has(kind):
				counts[kind] = counts.get(kind, 0) + 1
				formation.add_item("Spieler %d · %s %d" % [owner + 1, labels[kind], counts[kind]])
				formation.set_item_metadata(formation.item_count - 1, Vector2i(owner, j))
	formation.item_selected.connect(_select_object)
	brush = _options(sidebar, BRUSHES)
	radius = _options(sidebar, ["1 Feld", "3 × 3 Felder", "5 × 5 Felder"])
	var row := HBoxContainer.new()
	sidebar.add_child(row)
	_button(row, "−", func(): _zoom(0.5))
	_button(row, "+", func(): _zoom(2.0))
	_button(row, "Zurücksetzen", func(): zoom = 1.0; focus_point = Vector2.ZERO; surface.queue_redraw())
	var pan := Button.new()
	pan.toggle_mode = true
	pan.custom_minimum_size.y = 42
	pan.text = "Ansicht verschieben"
	pan.toggled.connect(func(enabled: bool) -> void: pan_mode = enabled)
	sidebar.add_child(pan)
	_button(sidebar, "Rückgängig", undo)
	_label(sidebar, "Zusätzliches Siegesziel")
	objective = _options(sidebar, GOALS.values())
	objective.selected = maxi(0, GOALS.keys().find(data.get("goal", "Standard")))
	_build_rules(sidebar)
	_button(sidebar, "Kopie speichern und auswählen", save_copy)
	_button(sidebar, "SCN exportieren", export_scn)
	_button(sidebar, "Schließen", queue_free)
	status = _label(sidebar, "Ein Startobjekt im Werkzeugmenü wählen und sein neues Feld antippen. Eigene Siegziele gelten nur im Remake.")
	_redraw()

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
	brush.disabled = index != 0
	radius.disabled = index != 0
	status.text = "Ziel auf der Karte antippen. Der weiße Ring zeigt das gewählte Objekt." if index else "Die Umgebung der Startobjekte ist geschützt."
	surface.queue_redraw()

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
			var size := _width(int(other[0]))
			var corner := Vector2i(int(other[1]), int(other[2])) - Vector2i.ONE * (size / 2)
			if rect.intersects(Rect2i(corner, Vector2i.ONE * size)):
				return false
	_remember({"object": which, "before": obj.duplicate()})
	obj[1] = tile.x
	obj[2] = tile.y
	_protect_starts()
	surface.queue_redraw()
	return true

func _width(kind: int) -> int:
	return 3 if kind == 109 else (2 if kind in [70, 162] else 1)

func _remember(change: Dictionary) -> void:
	history.append(change)
	if history.size() > 25:
		history.pop_front()

func _label(parent: Control, text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Color("e8d8ad"))
	parent.add_child(label)
	return label

func _options(parent: Control, values: Array) -> OptionButton:
	var option := OptionButton.new()
	for item in values:
		option.add_item(item)
	option.custom_minimum_size.y = 42
	parent.add_child(option)
	return option

func _button(parent: Control, text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 42
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.pressed.connect(action)
	parent.add_child(button)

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
	for i in data.players.size():
		var group: Array = data.players[i]
		var start: Array = group[0]
		for obj in group:
			surface.draw_circle(proj * Vector2(obj[1]+0.5, obj[2]+0.5), 3, Color("f0cf84"))
		for o in group:
			if int(o[0]) == 109:
				start = o
				break
		var point := proj * Vector2(start[1]+0.5, start[2]+0.5)
		surface.draw_circle(point, 11, Color("172427"))
		surface.draw_arc(point, 11, 0, TAU, 30, Color("f0cf84"), 2)
		surface.draw_string(ThemeDB.fallback_font, point + Vector2(-5, 6), str(i+1), HORIZONTAL_ALIGNMENT_LEFT, -1, 15)

	if formation.selected > 0:
		var which: Vector2i = formation.get_selected_metadata()
		var obj: Array = data.players[which.x][which.y]
		surface.draw_arc(proj * Vector2(obj[1]+0.5, obj[2]+0.5), 15, 0, TAU, 40, Color.WHITE, 2)

func _redraw() -> void:
	var img := Image.create(side, side, false, Image.FORMAT_RGBA8)
	for i in side * side:
		var color := Color(COLORS.get(int(data.terrain[i]), "82734e"))
		for kind in cells.get(i, []):
			if MARKERS.has(kind):
				color = Color(MARKERS[kind])
		img.set_pixel(i % side, i / side, color.lightened(float(data.height[i]) * 0.036))
	if texture == null:
		texture = ImageTexture.create_from_image(img)
	else:
		texture.update(img)
	surface.queue_redraw()

func _zoom(factor: float, point := Vector2.INF) -> void:
	if point != Vector2.INF and factor > 1.0:
		focus_point += (point - surface.size * 0.5) / zoom
	zoom = clampf(zoom * factor, 1.0, 8.0)
	if zoom == 1.0:
		focus_point = Vector2.ZERO
	surface.queue_redraw()

func _paint_event(event: InputEvent) -> void:
	var pos: Vector2
	if event is InputEventMouseButton:
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_zoom(2.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.5, event.position)
			return
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
		painting = event.pressed
		pos = event.position
	elif event is InputEventScreenTouch:
		painting = event.pressed
		pos = event.position
	elif event is InputEventMouseMotion or event is InputEventScreenDrag:
		pos = event.position
	else:
		return
	if painting and pan_mode:
		if event is InputEventMouseMotion or event is InputEventScreenDrag:
			focus_point -= event.relative / zoom
			focus_point = focus_point.clamp(-surface.size * 0.45, surface.size * 0.45)
			surface.queue_redraw()
	elif painting:
		var tile := Vector2i((_projection().affine_inverse() * pos).floor())
		if formation.selected > 0:
			painting = false
			if _move_object(formation.get_selected_metadata(), tile):
				status.text = "Verschoben auf Feld %d, %d." % [tile.x, tile.y]
			else:
				status.text = "Hier fehlt freier Platz oder das Gelände passt nicht."
		else:
			paint(tile, brush.selected, radius.selected)
	elif not stroke.is_empty():
		_remember(stroke)
		stroke = {}
	accept_event()

func paint(center: Vector2i, tool: int, r: int) -> void:
	for y in range(maxi(0, center.y - r), mini(side, center.y + r + 1)):
		for x in range(maxi(0, center.x - r), mini(side, center.x + r + 1)):
			var i := y * side + x
			if protected_cells.has(i):
				continue
			if not stroke.has(i):
				stroke[i] = [data.terrain[i], data.height[i], cells.get(i, [])]
			if tool < TERRAINS.size():
				data.terrain[i] = TERRAINS[tool]
			elif tool == 8:
				data.terrain[i] = 1
			elif int(data.terrain[i]) in [1, 4, 10]:
				data.terrain[i] = 0
			if int(data.terrain[i]) in [1, 4]:
				data.height[i] = 0
			cells[i] = [] if OBJECTS[tool] == 0 else [OBJECTS[tool]]
	_redraw()

func undo() -> void:
	if history.is_empty():
		return
	var changes: Dictionary = history.pop_back()
	if changes.has("object"):
		var which: Vector2i = changes.object
		data.players[which.x][which.y] = changes.before
		_protect_starts()
		surface.queue_redraw()
		return
	for i in changes:
		data.terrain[i] = changes[i][0]
		data.height[i] = changes[i][1]
		cells[i] = changes[i][2]
	_redraw()

func _copy_path(extension: String) -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var prefix := DIR + title_input.text.strip_edges().validate_filename().left(48) + "_"
	var path := prefix + str(Time.get_ticks_usec()) + extension
	while FileAccess.file_exists(path):
		path = prefix + str(Time.get_ticks_usec()) + extension
	return path

func save_copy() -> void:
	var path := _copy_path(".json")
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		status.text = "Kopie konnte nicht angelegt werden."
		return
	data.side = side
	data.terrain = Array(PackedInt32Array(data.terrain))
	data.height = Array(PackedInt32Array(data.height))
	for group in data.players:
		for j in group.size():
			group[j] = Array(PackedInt32Array(group[j]))
	data.goal = GOALS.keys()[objective.selected]
	data.triggers = rules
	data.title = title_input.text.strip_edges()
	data.gaia = []
	for i in cells:
		for kind in cells[i]:
			data.gaia.append([kind, i % side, i / side])
	file.store_string(JSON.stringify(data))
	file.close()
	saved.emit(path)
	queue_free()

func export_scn() -> void:
	var path := _copy_path(".scn")
	if write_scn(path):
		status.text = "Exportiert nach " + ProjectSettings.globalize_path(path)
	else:
		status.text = "Export fehlgeschlagen. Die passende CD-Vorlage wird benötigt."

func write_scn(path: String) -> bool:
	# Keep the scenario header, AI and objectives intact. Copy
	# unchanged Gaia records byte-for-byte, assigning fresh IDs to new objects.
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
		raw[start + 3*i] = int(data.terrain[i])
		raw[start + 3*i + 1] = int(data.height[i])
	var pending := cells.duplicate(true)
	var records := PackedByteArray()
	var pos := offset + 4
	for j in count:
		var i := int(raw.decode_float(pos+4)) * side + int(raw.decode_float(pos))
		var kind := raw.decode_u16(pos+16)
		if pending.has(i) and pending[i].has(kind):
			pending[i].erase(kind)
			records.append_array(raw.slice(pos, pos+23))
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
			var y := raw.decode_float(cursor+4)
			if x >= 0 and y >= 0 and x < side and y < side:
				positions.append(cursor)
				if raw.decode_u16(cursor+16) in [83, 109]:
					playable = true
			cursor += 23
		if not playable:
			continue
		var group: Array = data.players[owner]
		if group.size() != positions.size():
			return false
		for j in group.size():
			var p := int(positions[j])
			if raw.decode_u16(p+16) != int(group[j][0]):
				return false
			for axis in 2:
				var previous := raw.decode_float(p + axis * 4)
				raw.encode_float(p + axis * 4, int(group[j][axis+1]) + (previous - floorf(previous)))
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
