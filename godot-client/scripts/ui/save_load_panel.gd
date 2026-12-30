extends RefCounted

const UiContext := preload("res://scripts/ui/ui_context.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiNavigation := preload("res://scripts/ui/ui_navigation.gd")
const UiPeers := preload("res://scripts/ui/ui_peers.gd")

const UiThemeProviderScript := preload("res://scripts/ui_theme_provider.gd")

var ui: UiContext
var session: GameSession
var views: SceneViews
var navigation: UiNavigation
var peers: UiPeers
var ui_theme_provider: UiThemeProviderScript:
	get: return views.ui_theme_provider


func _init(p_ui: UiContext, p_session: GameSession, p_views: SceneViews, p_navigation: UiNavigation, p_peers: UiPeers) -> void:
	ui = p_ui
	session = p_session
	views = p_views
	navigation = p_navigation
	peers = p_peers


var _save_panel: PanelContainer:
	get: return ui.dialogs.save_panel
	set(value): ui.dialogs.save_panel = value
var _save_list: ItemList
var _save_name_input: LineEdit
var _save_status_lbl: Label
var _save_files: Array[String] = []
var _save_load_btn: Button
var _save_save_btn: Button
func _build_save_load_panel() -> void:
	_save_panel = navigation.make_modal_panel(300.0, 225.0)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 16)
	m.add_theme_constant_override("margin_right", 16)
	m.add_theme_constant_override("margin_top", 12)
	m.add_theme_constant_override("margin_bottom", 12)
	_save_panel.add_child(m)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	m.add_child(v)

	var t := Label.new()
	t.text = "Lokales Spiel speichern / laden"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.set_meta("_modal_title", true)
	t.add_theme_font_size_override("font_size", int(round(20.0 * session.hud_zoom)))
	ui_theme_provider.bind_label(t, UiThemeProviderScript.ROLE_TEXT_HEADING)
	v.add_child(t)

	_save_list = ItemList.new()
	_save_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_save_list.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < _save_files.size():
			_save_name_input.text = _save_files[idx]
	)
	v.add_child(_save_list)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	_save_name_input = LineEdit.new()
	_save_name_input.placeholder_text = "Spielstand-Name..."
	_save_name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_save_name_input)

	var save_b := Button.new()
	save_b.text = "Speichern"
	save_b.pressed.connect(func() -> void:
		if not session.bridge.has_active_world() or session.bridge.is_multiplayer_active():
			_save_status_lbl.text = "Speichern ist nur im Einzelspieler möglich."
			return
		var nm := _save_name_input.text.strip_edges().replace("/", "_").replace("\\", "_")
		if nm.is_empty():
			nm = "spielstand_%d" % int(Time.get_unix_time_from_system())
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(GameSession.SAVES_DIR))
		var p_save = GameSession.SAVES_DIR + "/" + nm + ".aoesave"
		var ok = session.bridge.save_local_game(ProjectSettings.globalize_path(p_save))
		if ok:
			var meta := {"name": nm, "time": Time.get_datetime_string_from_system(false, true), "tick": session.last_fetched_tick}
			var mf := FileAccess.open(GameSession.SAVES_DIR + "/" + nm + ".meta.json", FileAccess.WRITE)
			if mf != null:
				mf.store_string(JSON.stringify(meta))
			_save_status_lbl.text = "✓ Gespeichert als '%s'!" % nm
			_refresh_save_list()
		else:
			_save_status_lbl.text = "Fehler beim Speichern."
	)
	_save_save_btn = save_b
	row.add_child(save_b)

	var load_b := Button.new()
	load_b.text = "Laden"
	load_b.pressed.connect(func() -> void:
		if session.app_screen != GameSession.AppScreen.MAIN_MENU:
			_save_status_lbl.text = "Spielstände können nur über das Hauptmenü geladen werden."
			return
		var nm := _save_name_input.text.strip_edges()
		if nm.is_empty() and _save_list.get_selected_items().size() > 0:
			nm = _save_files[_save_list.get_selected_items()[0]]
		if nm.is_empty():
			return
		var p_save = GameSession.SAVES_DIR + "/" + nm + ".aoesave"
		if session.bridge.load_local_game(ProjectSettings.globalize_path(p_save)):
			session.paused = false
			peers.results._summary_shown_for_match = false
			session.last_seen_turn = -1
			session.last_fetched_tick = -1
			session.force_snapshot_refresh = true
			navigation.close_requested.emit()
			navigation.screen_requested.emit(GameSession.AppScreen.IN_GAME)
			navigation.map_sync_requested.emit()
			navigation.center_requested.emit()
			peers.hud._show_toast("Spielstand '%s' geladen!" % nm)
		else:
			_save_status_lbl.text = "Spielstand konnte nicht geladen werden."
	)
	_save_load_btn = load_b
	row.add_child(load_b)

	_save_status_lbl = Label.new()
	v.add_child(_save_status_lbl)

	var close_b := Button.new()
	close_b.text = "Schließen"
	close_b.pressed.connect(func() -> void:
		_save_panel.visible = false
		navigation.backdrop_requested.emit()
	)
	v.add_child(close_b)


func _open_save_load_panel(save_mode: bool) -> void:
	if _save_panel == null:
		return
	navigation.close_requested.emit()
	_refresh_save_list()
	var from_main_menu = (session.app_screen == GameSession.AppScreen.MAIN_MENU)
	if _save_save_btn != null:
		_save_save_btn.visible = save_mode and not from_main_menu
	if _save_load_btn != null:
		_save_load_btn.visible = from_main_menu
	if save_mode and not from_main_menu:
		_save_name_input.text = "aoe_%s" % Time.get_date_string_from_system()
		_save_status_lbl.text = "Aktuelles Gefecht speichern (Laden über den Startscreen)."
	else:
		_save_status_lbl.text = "Wähle einen Spielstand zum Laden."
	_save_panel.visible = true
	navigation.backdrop_requested.emit()


func _refresh_save_list() -> void:
	_save_files.clear()
	_save_list.clear()
	var abs_dir := ProjectSettings.globalize_path(GameSession.SAVES_DIR)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var d := DirAccess.open(abs_dir)
	if d == null:
		return
	d.list_dir_begin()
	var fn := d.get_next()
	while not fn.is_empty():
		if not d.current_is_dir() and fn.ends_with(".aoesave"):
			var stem := fn.substr(0, fn.length() - 8)
			_save_files.append(stem)
			var meta_lbl := stem
			var mp = GameSession.SAVES_DIR + "/" + stem + ".meta.json"
			if FileAccess.file_exists(mp):
				var parsed = JSON.parse_string(FileAccess.get_file_as_string(mp))
				if parsed is Dictionary:
					meta_lbl = "%s  (%s)" % [stem, str(parsed.get("time", ""))]
			_save_list.add_item(meta_lbl)
		fn = d.get_next()
	d.list_dir_end()
