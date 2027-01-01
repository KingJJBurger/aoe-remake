extends RefCounted

const L10n := preload("res://scripts/ui/l10n.gd")
const UiContext := preload("res://scripts/ui/ui_context.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiNavigation := preload("res://scripts/ui/ui_navigation.gd")

const UiThemeProviderScript := preload("res://scripts/ui_theme_provider.gd")
signal start_skirmish_requested

var ui: UiContext
var session: GameSession
var views: SceneViews
var navigation: UiNavigation
var ui_theme_provider: UiThemeProviderScript:
	get: return views.ui_theme_provider


func _init(p_ui: UiContext, p_session: GameSession, p_views: SceneViews, p_navigation: UiNavigation) -> void:
	ui = p_ui
	session = p_session
	views = p_views
	navigation = p_navigation


# Dynamic Setup / Diplomacy / TechTree / Cheat / Settings / Summary Panels
var _setup_opts: Dictionary = {}
var _classic_maps: Array = []
var _classic_profiles: Dictionary = {}
const PROFILE_LABELS := {
	"AGGRES_1": "Angriff ab 3 Einheiten", "AGGRES_2": "Angriff ab 4 Einheiten",
	"AGGRES_3": "Angriff mit Reserve", "DEFENS_1": "Defensiv",
	"PASSIVE": "Passiv", "PASSIV_1": "Passiv (Variante)", "SUPERA_1": "Schnelle Angriffswellen"
}
const ScenarioEditor := preload("res://scripts/scenario_editor.gd")
var _editor_button: Button
var _setup_civ_bonus_lbl: Label
var _setup_seed_input: LineEdit
var _setup_ror_techs_chk: CheckBox
var _setup_custom_techs_chk: CheckBox
func _local_config() -> Dictionary:
	# Keep CD data out of persisted preferences and multiplayer setup messages.
	var config = session.current_setup.duplicate()
	for ck in config:
		if config[ck] is float:
			config[ck] = int(config[ck])
	var base = views.theme_loader.original_assets_root
	var index := int(config.get("classic_map", 0)) - 1
	if index >= 0 and index < _classic_maps.size():
		var entry: Dictionary = _classic_maps[index]
		config["template_json"] = FileAccess.get_file_as_string(_template_path(entry))
		config["player_count"] = mini(int(config.player_count), int(entry.players))
	if int(config.get("classic_ai", 0)) == 1 and not base.is_empty() and FileAccess.file_exists(base + "classic/orders.json"):
		config["orders_json"] = FileAccess.get_file_as_string(base + "classic/orders.json")
		var profile_name := str(config.get("classic_profile", ""))
		if _classic_profiles.has(profile_name):
			config["personality"] = _classic_profiles[profile_name].duplicate(true)
			# JSON.parse_string produces floats. Rust expects integer strategic numbers.
			for key in config.personality:
				var v = config.personality[key]
				if key == "raw_params" and v is Dictionary:
					var clean_raw := {}
					for rk in v:
						clean_raw[str(rk)] = int(v[rk])
					config.personality[key] = clean_raw
				elif key != "name" and (v is float or v is int):
					config.personality[key] = int(v)
	return config


func _template_path(entry: Dictionary) -> String:
	if entry.has("local"):
		return ScenarioEditor.DIR + str(entry.local).get_file()
	return views.theme_loader.original_assets_root + "classic/" + str(entry.id).get_file() + ".json"


func _open_editor() -> void:
	if is_instance_valid(ui.dialogs.scenario_editor):
		return
	var index: int = _setup_opts.classic_map.selected - 1
	var editor := ScenarioEditor.new()
	ui.dialogs.scenario_editor = editor
	views.canvas_layer.add_child(editor)
	if index >= 0 and index < _classic_maps.size():
		var info: Dictionary = _classic_maps[index]
		var template = JSON.parse_string(FileAccess.get_file_as_string(_template_path(info)))
		if not template is Dictionary:
			editor.queue_free()
			ui.dialogs.scenario_editor = null
			return
		template.source = info.id
		template.title = info.title
		editor.open(template, views.theme_loader.original_assets_root, ui.layout.effective_hud_zoom(), views.theme_loader.is_sandstone_hud())
	else:
		# Open brand-new blank custom map matching current setup size & player count!
		var size_map := [72, 96, 120, 144, 200, 200, 200]
		var sz_idx := clampi((_setup_opts.map_size as OptionButton).selected, 0, size_map.size() - 1)
		var pcount := clampi((_setup_opts.player_count as OptionButton).selected + 2, 2, 8)
		editor.open_new(size_map[sz_idx], pcount, views.theme_loader.original_assets_root, ui.layout.effective_hud_zoom(), views.theme_loader.is_sandstone_hud())
	editor.saved.connect(func(path: String) -> void:
		var ai: int = _setup_opts.classic_ai.selected
		var personality: int = _setup_opts.classic_profile.selected
		_refresh_classic_setup()
		_setup_opts.classic_ai.selected = ai
		_setup_opts.classic_profile.selected = personality
		_set_profile_enabled(ai)
		for i in _classic_maps.size():
			if _classic_maps[i].get("local", "") == path.get_file():
				_setup_opts.classic_map.selected = i + 1
				_setup_opts.classic_map.tooltip_text = _setup_opts.classic_map.text
				_select_template(i + 1)
				break
	)


func _select_template(idx: int) -> void:
	if _editor_button != null:
		_editor_button.disabled = false
		_editor_button.text = L10n.t("setup.edit_map") if idx > 0 else L10n.t("setup.new_map")
		_editor_button.tooltip_text = L10n.t("setup.edit_map_tip") if idx > 0 else L10n.t("setup.new_map_tip")
	for key in ["map_type", "map_size", "map_generator"]:
		_setup_opts[key].disabled = idx > 0
	var size: OptionButton = _setup_opts.map_size
	if idx > 0:
		if not size.has_meta("random_size"):
			size.set_meta("random_size", size.selected)
		var side_to_idx := {48: 0, 72: 0, 96: 1, 120: 2, 144: 3, 200: 4}
		size.selected = int(side_to_idx.get(int(_classic_maps[idx - 1].side), 2))
	elif size.has_meta("random_size"):
		size.selected = size.get_meta("random_size")
		size.remove_meta("random_size")
	var count: OptionButton = _setup_opts.player_count
	var limit := int(_classic_maps[idx - 1].players) if idx > 0 else 8
	count.selected = mini(count.selected, limit - 2)
	for i in count.item_count:
		count.set_item_disabled(i, i + 2 > limit)


func _set_profile_enabled(ai: int) -> void:
	_setup_opts.classic_profile.disabled = ai != 1 or _classic_profiles.is_empty()


func _refresh_classic_setup() -> void:
	var base = views.theme_loader.original_assets_root
	_classic_maps.clear()
	var map_opt: OptionButton = _setup_opts.classic_map
	var ai_opt: OptionButton = _setup_opts.classic_ai
	map_opt.clear()
	map_opt.add_item(L10n.t("setup.random_map"))
	if not base.is_empty() and FileAccess.file_exists(base + "classic/index.json"):
		var data = JSON.parse_string(FileAccess.get_file_as_string(base + "classic/index.json"))
		if data is Array:
			_classic_maps = data
			for info in data:
				map_opt.add_item(L10n.t("setup.map_up_to", [info.title, info.players]))
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(ScenarioEditor.DIR)):
		for filename in DirAccess.get_files_at(ScenarioEditor.DIR):
			if filename.get_extension() != "json":
				continue
			var copy = JSON.parse_string(FileAccess.get_file_as_string(ScenarioEditor.DIR + filename))
			if not copy is Dictionary or not copy.get("players") is Array or int(copy.get("side", 0)) not in ScenarioEditor.VALID_SIDES:
				continue
			var name := str(copy.get("title", filename))
			_classic_maps.append({"id": copy.get("source", ""), "local": filename, "title": name, "side": copy.side, "players": copy.players.size()})
			map_opt.add_item(L10n.t("setup.custom_prefix") + name)
	map_opt.disabled = _classic_maps.is_empty()
	map_opt.selected = clampi(int(session.current_setup.get("classic_map", 0)), 0, _classic_maps.size())
	map_opt.tooltip_text = map_opt.text
	_select_template(map_opt.selected)
	ai_opt.disabled = base.is_empty() or not FileAccess.file_exists(base + "classic/orders.json")
	ai_opt.selected = 0 if ai_opt.disabled else int(session.current_setup.get("classic_ai", int(views.theme_loader.is_original())))
	ai_opt.tooltip_text = ai_opt.text
	var profiles: OptionButton = _setup_opts.classic_profile
	profiles.clear()
	profiles.add_item(L10n.t("common.standard"))
	profiles.set_item_metadata(0, "")
	_classic_profiles.clear()
	if not base.is_empty() and FileAccess.file_exists(base + "classic/personalities.json"):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(base + "classic/personalities.json"))
		if parsed is Dictionary:
			_classic_profiles = parsed
			for key in PROFILE_LABELS:
				if parsed.has(key):
					profiles.add_item(L10n.t("prof." + str(key), [], PROFILE_LABELS[key]))
					profiles.set_item_metadata(profiles.item_count - 1, key)
					if session.current_setup.get("classic_profile", "") == key:
						profiles.selected = profiles.item_count - 1
	_set_profile_enabled(ai_opt.selected)


func _build_setup_panel() -> void:
	ui.dialogs.setup_panel = navigation.make_modal_panel(460.0, 305.0)
	ui.dialogs.setup_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	ui.dialogs.setup_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10 if session.is_touch_ui else 8)
	margin.add_child(vbox)

	var title := Label.new()
	ui_theme_provider.bind_label(title, UiThemeProviderScript.ROLE_TEXT_HEADING)
	L10n.bind_text(title, "setup.title")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if session.is_touch_ui:
		scroll.scroll_deadzone = 16
	vbox.add_child(scroll)

	var grid := GridContainer.new()
	grid.columns = 2 if session.is_touch_ui else 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 12 if session.is_touch_ui else 10)
	grid.add_theme_constant_override("v_separation", 10 if session.is_touch_ui else 6)
	scroll.add_child(grid)

	var civ_opt := OptionButton.new()
	civ_opt.fit_to_longest_item = false
	civ_opt.clip_text = true
	civ_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	civ_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if session.is_touch_ui:
		civ_opt.custom_minimum_size = Vector2(0, 46)
		civ_opt.mouse_filter = Control.MOUSE_FILTER_PASS
		civ_opt.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
	var civ_lbl := Label.new()
	L10n.bind_text(civ_lbl, "setup.civ")
	grid.add_child(civ_lbl)
	ui.events.populate_civ_option_requested.emit(civ_opt, bool(session.current_setup.get("ror_techs", true)), false)
	civ_opt.tooltip_text = civ_opt.text
	civ_opt.item_selected.connect(func(_idx: int) -> void: civ_opt.tooltip_text = civ_opt.text)
	grid.add_child(civ_opt)
	_setup_opts["player_civ"] = civ_opt
	_add_setup_dropdown_keys(grid, "setup.color", "player_color", ["color.0", "color.1", "color.2", "color.3", "color.4", "color.5", "color.6", "color.7"], 0)
	_add_setup_dropdown_keys(grid, "setup.diff", "ai_difficulty", ["diff.0", "diff.1", "diff.2", "diff.3", "diff.4"], 2)
	_add_setup_dropdown(grid, "setup.players", "player_count", [
		L10n.t("common.players_n", [2]), L10n.t("common.players_n", [3]), L10n.t("common.players_n", [4]),
		L10n.t("common.players_n", [5]), L10n.t("common.players_n", [6]), L10n.t("common.players_n", [7]), L10n.t("common.players_n", [8]),
	], 2)
	_add_setup_dropdown_keys(grid, "setup.ai_plan", "classic_ai", ["setup.ai_builtin", "setup.ai_cd"], 0)
	_add_setup_dropdown(grid, "setup.ai_profile", "classic_profile", [L10n.t("common.standard")], 0)
	_add_setup_dropdown(grid, "setup.template", "classic_map", [L10n.t("setup.random_map")], 0)
	_add_setup_dropdown_keys(grid, "setup.tech_tree", "full_tech_tree", ["setup.tt_civ", "setup.tt_all"], 0)
	var ext_lbl := Label.new()
	L10n.bind_text(ext_lbl, "setup.extensions")
	grid.add_child(ext_lbl)
	var ext_box := HBoxContainer.new()
	ext_box.add_theme_constant_override("separation", 12)
	ext_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(ext_box)
	_setup_ror_techs_chk = CheckBox.new()
	_setup_ror_techs_chk.text = "RoR"
	L10n.bind_tooltip(_setup_ror_techs_chk, "setup.ror_tip")
	_setup_ror_techs_chk.button_pressed = bool(session.current_setup.get("ror_techs", true))
	_setup_ror_techs_chk.toggled.connect(func(enabled: bool) -> void:
		if _setup_opts.has("player_civ"):
			var co: OptionButton = _setup_opts["player_civ"]
			ui.events.populate_civ_option_requested.emit(co, enabled, false)
			co.tooltip_text = co.text
			_refresh_civ_bonus_label(co.selected)
	)
	ext_box.add_child(_setup_ror_techs_chk)
	_setup_custom_techs_chk = CheckBox.new()
	L10n.bind_text(_setup_custom_techs_chk, "setup.custom_ext")
	L10n.bind_tooltip(_setup_custom_techs_chk, "setup.custom_tip")
	_setup_custom_techs_chk.button_pressed = bool(session.current_setup.get("custom_techs", true))
	ext_box.add_child(_setup_custom_techs_chk)
	_add_setup_dropdown_keys(grid, "setup.start_age", "starting_age", ["start_age.0", "start_age.1", "start_age.2", "start_age.3", "start_age.4", "start_age.5"], 0)
	_add_setup_dropdown_keys(grid, "setup.start_res", "starting_resources", ["start_res.0", "start_res.1", "start_res.2", "start_res.3", "start_res.4"], 0)
	_add_setup_dropdown_keys(grid, "setup.map_type", "map_type", ["map_type.0", "map_type.1", "map_type.2", "map_type.3", "map_type.4", "map_type.5", "map_type.6", "map_type.7", "map_type.8"], int(session.current_setup.get("map_type", 1)))
	_add_setup_dropdown_keys(grid, "setup.map_size", "map_size", ["map_size.0", "map_size.1", "map_size.2", "map_size.3", "map_size.4", "map_size.5", "map_size.6"], int(session.current_setup.get("map_size", 1)))
	_add_setup_dropdown_keys(grid, "setup.victory", "victory", ["victory.0", "victory.1", "victory.2", "victory.3"], 0)
	_add_setup_dropdown_keys(grid, "setup.reveal", "reveal_map", ["reveal.0", "reveal.1", "reveal.2"], 0)
	_add_setup_dropdown_keys(grid, "setup.speed", "game_speed", ["speed.0", "speed.1", "speed.2"], 1)
	_add_setup_dropdown(grid, "setup.pop_limit", "pop_limit", ["25", "50", "75", "100", "150", "200"], 2)
	_add_setup_dropdown_keys(grid, "setup.teams", "teams_mode", ["teams.0", "teams.1", "teams.2"], 0)
	_add_setup_dropdown_keys(grid, "setup.fixed_pos", "fixed_positions", ["setup.pos_rand", "setup.pos_fixed"], 1 if bool(session.current_setup.get("fixed_positions", false)) else 0)
	_add_setup_dropdown_keys(grid, "setup.cheats", "cheats_enabled", ["setup.cheats_yes", "setup.cheats_no"], 0)
	_add_setup_dropdown_keys(grid, "setup.map_gen", "map_generator", ["map_gen.0", "map_gen.1"], 0 if views.theme_loader.is_original() else 1)
	_add_setup_dropdown_keys(grid, "setup.autofarm", "auto_reseed_allowed", ["setup.autofarm_yes", "setup.autofarm_no"], 0)

	_setup_opts.classic_ai.item_selected.connect(_set_profile_enabled)
	_setup_opts.classic_map.item_selected.connect(_select_template)
	_refresh_classic_setup()
	var seed_lbl := Label.new()
	L10n.bind_text(seed_lbl, "setup.seed")
	grid.add_child(seed_lbl)
	_setup_seed_input = LineEdit.new()
	_setup_seed_input.text = "0"
	L10n.bind_placeholder(_setup_seed_input, "setup.seed_ph")
	grid.add_child(_setup_seed_input)

	_setup_civ_bonus_lbl = Label.new()
	_setup_civ_bonus_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	vbox.add_child(_setup_civ_bonus_lbl)
	_refresh_civ_bonus_label(0)

	civ_opt.item_selected.connect(_refresh_civ_bonus_label)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	vbox.add_child(btn_row)

	var start_btn := Button.new()
	L10n.bind_text(start_btn, "setup.start")
	start_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if session.is_touch_ui:
		start_btn.custom_minimum_size = Vector2(0, 50)
	start_btn.pressed.connect(_on_apply_setup_and_start)
	btn_row.add_child(start_btn)

	_editor_button = Button.new()
	_editor_button.text = L10n.t("setup.edit_map") if _setup_opts.classic_map.selected > 0 else L10n.t("setup.new_map")
	_editor_button.tooltip_text = L10n.t("setup.edit_map_tip") if _setup_opts.classic_map.selected > 0 else L10n.t("setup.new_map_tip")
	_editor_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if session.is_touch_ui:
		_editor_button.custom_minimum_size = Vector2(0, 50)
	_editor_button.pressed.connect(_open_editor)
	btn_row.add_child(_editor_button)

	var close_btn := Button.new()
	L10n.bind_text(close_btn, "common.cancel")
	close_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if session.is_touch_ui:
		close_btn.custom_minimum_size = Vector2(0, 50)
	close_btn.pressed.connect(func() -> void: ui.dialogs.setup_panel.visible = false)
	btn_row.add_child(close_btn)


func _add_setup_dropdown(grid: GridContainer, label_key: String, key: String, items: Array, default_idx: int) -> OptionButton:
	var lbl := Label.new()
	L10n.bind_text(lbl, label_key)
	grid.add_child(lbl)
	var opt := OptionButton.new()
	opt.fit_to_longest_item = false
	opt.clip_text = true
	opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	opt.item_selected.connect(func(_idx: int) -> void: opt.tooltip_text = opt.text)
	for it in items:
		opt.add_item(str(it))
	opt.selected = default_idx
	opt.tooltip_text = opt.text
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if session.is_touch_ui:
		opt.custom_minimum_size = Vector2(0, 46)
		opt.mouse_filter = Control.MOUSE_FILTER_PASS
		opt.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
	grid.add_child(opt)
	_setup_opts[key] = opt
	return opt


func _add_setup_dropdown_keys(grid: GridContainer, label_key: String, key: String, item_keys: Array, default_idx: int) -> void:
	var items: Array = []
	for k in item_keys:
		items.append(L10n.t(str(k)))
	var opt := _add_setup_dropdown(grid, label_key, key, items, default_idx)
	L10n.bind_option_keys(opt, item_keys)


func _refresh_locale() -> void:
	if _setup_opts.has("player_count"):
		var pc_opt: OptionButton = _setup_opts["player_count"]
		for i in range(pc_opt.item_count):
			pc_opt.set_item_text(i, L10n.t("common.players_n", [i + 2]))
	if _setup_opts.has("classic_map"):
		var prev_map := (_setup_opts["classic_map"] as OptionButton).selected
		var prev_ai := (_setup_opts["classic_ai"] as OptionButton).selected
		var prev_prof := (_setup_opts["classic_profile"] as OptionButton).selected
		_refresh_classic_setup()
		(_setup_opts["classic_map"] as OptionButton).selected = clampi(prev_map, 0, (_setup_opts["classic_map"] as OptionButton).item_count - 1)
		(_setup_opts["classic_ai"] as OptionButton).selected = prev_ai
		(_setup_opts["classic_profile"] as OptionButton).selected = clampi(prev_prof, 0, (_setup_opts["classic_profile"] as OptionButton).item_count - 1)
		_select_template((_setup_opts["classic_map"] as OptionButton).selected)
	if _setup_opts.has("player_civ"):
		_refresh_civ_bonus_label((_setup_opts["player_civ"] as OptionButton).selected)


func _refresh_civ_bonus_label(idx: int) -> void:
	var civ_id := idx
	if _setup_opts.has("player_civ"):
		var co: OptionButton = _setup_opts["player_civ"]
		if idx >= 0 and idx < co.item_count:
			civ_id = co.get_item_id(idx)
	if civ_id >= 0 and civ_id < session.civ_catalog.size():
		var c: Dictionary = session.civ_catalog[civ_id]
		var cname := L10n.civ_name(str(c.get("enum_name", c.get("name", ""))))
		_setup_civ_bonus_lbl.text = L10n.t("setup.civ_bonus", [cname, str(c["bonus"])])
	else:
		_setup_civ_bonus_lbl.text = L10n.t("setup.civ_bonus_active")


func _read_setup_from_ui() -> void:
	var pop_vals := [25, 50, 75, 100, 150, 200]
	var raw_seed := int(_setup_seed_input.text) if _setup_seed_input.text.is_valid_int() else 0
	if raw_seed <= 0:
		raw_seed = int(Time.get_ticks_usec() ^ (int(Time.get_unix_time_from_system()) * 2654435761)) & 0x7FFFFFFF
		if raw_seed == 0:
			raw_seed = 1997
	var p_civ_opt: OptionButton = _setup_opts["player_civ"]
	var p_civ_id := p_civ_opt.get_selected_id() if p_civ_opt.selected >= 0 else 0
	session.current_setup = {
		"player_civ": p_civ_id,
		"player_color": (_setup_opts["player_color"] as OptionButton).selected,
		"ai_difficulty": (_setup_opts["ai_difficulty"] as OptionButton).selected,
		"player_count": (_setup_opts["player_count"] as OptionButton).selected + 2,
		"starting_age": (_setup_opts["starting_age"] as OptionButton).selected,
		"starting_resources": (_setup_opts["starting_resources"] as OptionButton).selected,
		"map_type": (_setup_opts["map_type"] as OptionButton).selected,
		"map_size": (_setup_opts["map_size"] as OptionButton).selected,
		"victory": (_setup_opts["victory"] as OptionButton).selected,
		"reveal_map": (_setup_opts["reveal_map"] as OptionButton).selected,
		"game_speed": (_setup_opts["game_speed"] as OptionButton).selected,
		"pop_limit": pop_vals[(_setup_opts["pop_limit"] as OptionButton).selected],
		"teams_mode": (_setup_opts["teams_mode"] as OptionButton).selected,
		"seed": raw_seed,
		"full_tech_tree": _setup_opts.full_tech_tree.selected == 1,
		"classic_map": _setup_opts.classic_map.selected,
		"classic_ai": _setup_opts.classic_ai.selected,
		"classic_profile": _setup_opts.classic_profile.get_item_metadata(_setup_opts.classic_profile.selected),
		"cheats_enabled": (_setup_opts["cheats_enabled"] as OptionButton).selected == 0,
		"map_generator": (_setup_opts["map_generator"] as OptionButton).selected,
		"auto_reseed_allowed": (_setup_opts["auto_reseed_allowed"] as OptionButton).selected == 0,
		"fixed_positions": _setup_opts.has("fixed_positions") and (_setup_opts["fixed_positions"] as OptionButton).selected == 1,
		"ror_techs": _setup_ror_techs_chk.button_pressed if _setup_ror_techs_chk != null else true,
		"custom_techs": _setup_custom_techs_chk.button_pressed if _setup_custom_techs_chk != null else true,
		"extended_techs": (_setup_ror_techs_chk.button_pressed if _setup_ror_techs_chk != null else true) or (_setup_custom_techs_chk.button_pressed if _setup_custom_techs_chk != null else true),
	}


func _on_apply_setup_and_start() -> void:
	_read_setup_from_ui()
	ui.dialogs.setup_panel.visible = false
	start_skirmish_requested.emit()


func _on_new_skirmish_pressed() -> void:
	var opening := not ui.dialogs.setup_panel.visible
	navigation.close_requested.emit()
	ui.dialogs.setup_panel.visible = opening
	navigation.backdrop_requested.emit()
