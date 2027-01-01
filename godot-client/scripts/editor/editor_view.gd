extends Control

## Widget construction, layout and theme. Edit operations are handled by ScenarioEditor.
const L10n := preload("res://scripts/ui/l10n.gd")
const UiThemeProviderScript := preload("res://scripts/ui_theme_provider.gd")
const UiThemeManagerScript := preload("res://scripts/ui_theme_manager.gd")

const ScenarioDocument := preload("res://scripts/editor/scenario_document.gd")
const DIR := "user://scenarios/"
const VALID_SIDES := ScenarioDocument.VALID_SIDES
const SIDE_LABELS := {
	48: "48 × 48 (Winzig)",
	72: "72 × 72 (Klein)",
	96: "96 × 96 (Mittel)",
	120: "120 × 120 (Groß)",
	144: "144 × 144 (Riesig)",
	200: "200 × 200 (Gigantisch)",
}

const GOALS := ScenarioDocument.GOALS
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
const CONDITIONS := {
	"Seconds": "Spielsekunden", "Food": "Nahrung gesammelt", "Wood": "Holz gesammelt",
	"Gold": "Gold gesammelt", "Stone": "Stein gesammelt", "Kills": "Einheiten besiegt",
	"Buildings": "Gebäude errichtet", "Razed": "Gebäude zerstört",
	"Conversions": "Einheiten bekehrt", "Age": "Zeitalter (1–4)",
}
const EFFECTS := {"Victory": "Teamsieg", "Food": "Nahrung", "Wood": "Holz", "Gold": "Gold", "Stone": "Stein"}


signal draw_map_requested
signal canvas_input(event: InputEvent)
signal hover_changed
signal create_requested
signal object_selected(index: int)
signal brush_selected
signal undo_requested
signal redo_requested
signal delete_requested
signal stock_owner_changed
signal stock_changed(index: int, value: int)
signal validation_requested
signal export_requested
signal save_requested
signal close_requested
signal import_requested(path: String)
signal rule_requested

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


var pan_mode := false
var place_mode := false
var hover_tile := Vector2i(-1, -1)
var focus_point := Vector2.ZERO
var zoom := 1.0


## Public Interface: Live HUD-Zoom update (applied on zoom and resize).
func set_hud_zoom(z: float) -> void:
	hud_zoom = clampf(z, 0.60, 2.00)
	_apply_editor_layout()


## Public Interface: Synchronize editor chrome palette with Original 1997 vs Modern Dark UI.
func set_ui_theme(orig_theme: bool) -> void:
	is_original_theme = orig_theme
	_apply_editor_theme()


func _open_import_dialog() -> void:
	if _import_dialog == null:
		return
	var def_dir := ProjectSettings.globalize_path(DIR)
	DirAccess.make_dir_recursive_absolute(def_dir)
	_import_dialog.current_dir = def_dir
	_import_dialog.popup_centered_ratio(0.65)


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


func _zoom(factor: float, point := Vector2.INF) -> void:
	if point != Vector2.INF and factor > 1.0:
		focus_point += (point - surface.size * 0.5) / zoom
	zoom = clampf(zoom * factor, 1.0, 12.0)
	if zoom <= 1.01:
		zoom = 1.0
		focus_point = Vector2.ZERO
	surface.queue_redraw()


func _build_ui(player_count: int) -> void:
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
	surface.draw.connect(draw_map_requested.emit)
	surface.gui_input.connect(canvas_input.emit)
	surface.mouse_exited.connect(func() -> void:
		hover_tile = Vector2i(-1, -1)
		hover_changed.emit()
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
	L10n.bind_text(_hover_lbl, "editor.hover_help")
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
	var editor_touch: bool = OS.get_cmdline_user_args().has("--touch") or OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()
	UiThemeManagerScript.enable_touch_scroll(_scroll, editor_touch)

	_sidebar = VBoxContainer.new()
	_sidebar.size_flags_horizontal = SIZE_EXPAND_FILL
	_sidebar.add_theme_constant_override("separation", 8)
	_scroll.add_child(_sidebar)

	_header_lbl = _label(_sidebar, L10n.t("editor.heading"))
	L10n.bind_text(_header_lbl, "editor.heading")
	_header_lbl.set_meta("_editor_heading", true)

	title_input = LineEdit.new()
	title_input.max_length = 48
	L10n.bind_placeholder(title_input, "editor.title_ph")
	_sidebar.add_child(title_input)

	# Section 1: New Map / Import JSON collapsible
	_new_map_toggle = _toggle_btn(_sidebar, L10n.t("editor.new_toggle"))
	L10n.bind_text(_new_map_toggle, "editor.new_toggle")
	_new_map_panel = VBoxContainer.new()
	_new_map_panel.visible = false
	_new_map_panel.add_theme_constant_override("separation", 6)
	_sidebar.add_child(_new_map_panel)
	_new_map_toggle.toggled.connect(func(on: bool) -> void: _new_map_panel.visible = on)

	L10n.bind_text(_label(_new_map_panel, ""), "editor.map_size")
	var size_labels: Array = []
	for sv in VALID_SIDES:
		size_labels.append(SIDE_LABELS[sv])
	_new_side_opt = _options(_new_map_panel, size_labels)
	_new_side_opt.selected = 2  # 96x96 default
	L10n.bind_text(_label(_new_map_panel, ""), "editor.players")
	_new_players_opt = _options(_new_map_panel, [
		L10n.t("common.players_n", [2]), L10n.t("common.players_n", [3]), L10n.t("common.players_n", [4]),
		L10n.t("common.players_n", [5]), L10n.t("common.players_n", [6]), L10n.t("common.players_n", [7]), L10n.t("common.players_n", [8]),
	])
	_new_players_opt.selected = 2  # 4 players
	L10n.bind_text(_label(_new_map_panel, ""), "editor.base_terrain")
	_new_terrain_opt = _options(_new_map_panel, [L10n.t("editor.terr_grass"), L10n.t("editor.terr_sand"), L10n.t("editor.terr_water")])
	L10n.bind_option_keys(_new_terrain_opt, ["editor.terr_grass", "editor.terr_sand", "editor.terr_water"])
	var new_row := HBoxContainer.new()
	new_row.add_theme_constant_override("separation", 6)
	_new_map_panel.add_child(new_row)
	L10n.bind_text(_button(new_row, "", create_requested.emit), "editor.create_new")
	L10n.bind_text(_button(new_row, "", _open_import_dialog), "editor.load_json")

	# Section 2: Brush & Tool Selection
	L10n.bind_text(_label(_sidebar, ""), "editor.tools_hdr")
	formation = _options(_sidebar, [L10n.t("editor.terrain_res")])
	formation.set_item_metadata(0, Vector2i(-1, -1))
	formation.item_selected.connect(object_selected.emit)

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
		brush_selected.emit()
		surface.queue_redraw()
	)

	radius = _options(_sidebar, [L10n.t("editor.rad_1"), L10n.t("editor.rad_3"), L10n.t("editor.rad_5"), L10n.t("editor.rad_7")])
	L10n.bind_option_keys(radius, ["editor.rad_1", "editor.rad_3", "editor.rad_5", "editor.rad_7"])

	# View & History Controls
	var view_row := HBoxContainer.new()
	view_row.add_theme_constant_override("separation", 6)
	_sidebar.add_child(view_row)
	_button(view_row, "−", func(): _zoom(0.5))
	_button(view_row, "+", func(): _zoom(2.0))
	_button(view_row, "1:1", func(): zoom = 1.0; focus_point = Vector2.ZERO; surface.queue_redraw())

	_pan_btn = _toggle_btn(_sidebar, L10n.t("editor.pan_btn"))
	L10n.bind_text(_pan_btn, "editor.pan_btn")
	_pan_btn.toggled.connect(func(enabled: bool) -> void: pan_mode = enabled)

	var hist_row := HBoxContainer.new()
	hist_row.add_theme_constant_override("separation", 6)
	_sidebar.add_child(hist_row)
	_undo_btn = _button(hist_row, L10n.t("editor.undo"), undo_requested.emit)
	L10n.bind_text(_undo_btn, "editor.undo")
	_redo_btn = _button(hist_row, L10n.t("editor.redo"), redo_requested.emit)
	L10n.bind_text(_redo_btn, "editor.redo")

	# Section 3: Player Objects (Place / Remove)
	_place_toggle = _toggle_btn(_sidebar, L10n.t("editor.place_toggle"))
	L10n.bind_text(_place_toggle, "editor.place_toggle")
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
	_place_mode_btn = _toggle_btn(place_row, L10n.t("editor.place_btn"))
	L10n.bind_text(_place_mode_btn, "editor.place_btn")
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
	_delete_obj_btn = _button(place_row, L10n.t("editor.delete_sel"), delete_requested.emit)
	L10n.bind_text(_delete_obj_btn, "editor.delete_sel")

	# Section 4: Starting Stockpiles per Player (Rust Scenario.stockpiles interface!)
	_stock_toggle = _toggle_btn(_sidebar, L10n.t("editor.stock_toggle"))
	L10n.bind_text(_stock_toggle, "editor.stock_toggle")
	_stock_panel = VBoxContainer.new()
	_stock_panel.visible = false
	_stock_panel.add_theme_constant_override("separation", 6)
	_sidebar.add_child(_stock_panel)
	_stock_toggle.toggled.connect(func(on: bool) -> void: _stock_panel.visible = on)
	_stock_owner_opt = _options(_stock_panel, [])
	_stock_owner_opt.item_selected.connect(func(_idx: int) -> void: stock_owner_changed.emit())
	var stock_grid := GridContainer.new()
	stock_grid.columns = 2
	stock_grid.add_theme_constant_override("h_separation", 6)
	stock_grid.add_theme_constant_override("v_separation", 4)
	_stock_panel.add_child(stock_grid)
	_stock_spins.clear()
	for r_idx in range(4):
		var rname: String = [L10n.t("res.food") + ":", L10n.t("res.wood") + ":", L10n.t("res.gold") + ":", L10n.t("res.stone") + ":"][r_idx]
		_label(stock_grid, rname)
		var spb := SpinBox.new()
		spb.min_value = 0
		spb.max_value = 50000
		spb.step = 50
		spb.size_flags_horizontal = SIZE_EXPAND_FILL
		var cap_i := r_idx
		spb.value_changed.connect(func(val: float) -> void: stock_changed.emit(cap_i, int(val)))
		stock_grid.add_child(spb)
		_stock_spins.append(spb)

	# Section 5: Victory Objective & Declarative Rules
	L10n.bind_text(_label(_sidebar, ""), "editor.extra_goal")
	objective = _options(_sidebar, GOALS.values())
	_build_rules(_sidebar, player_count)

	# Section 6: Validate, Save, Export, Close
	var save_row := HBoxContainer.new()
	save_row.add_theme_constant_override("separation", 6)
	_sidebar.add_child(save_row)
	L10n.bind_text(_button(save_row, "", validation_requested.emit), "editor.validate")
	L10n.bind_text(_button(save_row, "", export_requested.emit), "editor.export_scn")

	L10n.bind_text(_button(_sidebar, "", save_requested.emit), "editor.save_copy")
	L10n.bind_text(_button(_sidebar, "", close_requested.emit), "editor.close_esc")

	status = _label(_sidebar, "Tipp: Rechtsklick zieht die Ansicht, Mausrad zoomt, Strg+Z/Y macht Schritte rückgängig.")

	_import_dialog = FileDialog.new()
	_import_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_import_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_import_dialog.filters = PackedStringArray(["*.json ; AoE Remake Szenario"])
	_import_dialog.file_selected.connect(func(path: String) -> void: import_requested.emit(path))
	add_child(_import_dialog)

	resized.connect(_apply_editor_layout)


func _number(parent: Control, limit: int, initial: int) -> SpinBox:
	var input := SpinBox.new()
	input.min_value = 1
	input.max_value = limit
	input.value = initial
	input.custom_minimum_size.y = 34
	parent.add_child(input)
	return input


func _build_rules(parent: Control, player_count: int) -> void:
	rule_toggle = _toggle_btn(parent, L10n.t("editor.rules_toggle", [0]))
	rule_panel = VBoxContainer.new()
	rule_panel.visible = false
	rule_panel.add_theme_constant_override("separation", 5)
	parent.add_child(rule_panel)
	rule_toggle.toggled.connect(func(on: bool): rule_panel.visible = on)
	L10n.bind_text(_label(rule_panel, ""), "editor.rules_note")
	rule_list = VBoxContainer.new()
	rule_panel.add_child(rule_list)
	var slots := [L10n.t("editor.all_players")]
	for i in player_count:
		slots.append(L10n.t("ent.player_n", [i + 1]))
	rule_slot = _options(rule_panel, slots)
	L10n.bind_text(_label(rule_panel, ""), "editor.when_at_least")
	rule_condition = _options(rule_panel, CONDITIONS.values())
	rule_threshold = _number(rule_panel, 999999, 60)
	rule_condition.item_selected.connect(func(index: int):
		rule_threshold.max_value = 4 if CONDITIONS.keys()[index] == "Age" else 999999)
	L10n.bind_text(_label(rule_panel, ""), "editor.then_grant")
	rule_effect = _options(rule_panel, EFFECTS.values())
	rule_amount = _number(rule_panel, 99999, 100)
	rule_amount.visible = false
	rule_effect.item_selected.connect(func(index: int): rule_amount.visible = index != 0)
	L10n.bind_text(_button(rule_panel, "", rule_requested.emit), "editor.add_rule")
