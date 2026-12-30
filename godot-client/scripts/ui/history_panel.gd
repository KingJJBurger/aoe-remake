extends RefCounted

const UiContext := preload("res://scripts/ui/ui_context.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiNavigation := preload("res://scripts/ui/ui_navigation.gd")
const UiPeers := preload("res://scripts/ui/ui_peers.gd")

const StatsChartScript := preload("res://scripts/stats_chart.gd")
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


var _history_panel: PanelContainer:
	get: return ui.dialogs.history_panel
	set(value): ui.dialogs.history_panel = value
var _history_list: ItemList
var _history_detail_rtl: RichTextLabel
var _history_chart: Control:
	get: return ui.dialogs.history_chart
	set(value): ui.dialogs.history_chart = value
var _history_entries: Array = []
var _history_offline_lbl: Label
func _build_history_panel() -> void:
	_history_panel = navigation.make_modal_panel(460.0, 290.0)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 16)
	m.add_theme_constant_override("margin_right", 16)
	m.add_theme_constant_override("margin_top", 12)
	m.add_theme_constant_override("margin_bottom", 12)
	_history_panel.add_child(m)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	m.add_child(v)

	var t := Label.new()
	t.text = "Statistiken & Spielverlauf"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.set_meta("_modal_title", true)
	t.add_theme_font_size_override("font_size", int(round(21.0 * session.hud_zoom)))
	ui_theme_provider.bind_label(t, UiThemeProviderScript.ROLE_TEXT_HEADING)
	v.add_child(t)

	_history_offline_lbl = Label.new()
	_history_offline_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui_theme_provider.bind_label(_history_offline_lbl, UiThemeProviderScript.ROLE_TEXT_SUCCESS)
	v.add_child(_history_offline_lbl)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(split)

	_history_list = ItemList.new()
	_history_list.custom_minimum_size = Vector2(260, 0)
	_history_list.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < _history_entries.size():
			var e: Dictionary = _history_entries[idx]
			var s_obj = JSON.parse_string(str(e.get("summary_json", "{}")))
			if s_obj is Dictionary:
				_history_chart.set_data(s_obj.get("timeline", []), s_obj.get("players", []), "score")
				var p_lines: Array[String] = ["[b]Match: %s[/b] (%s · %s · %ds)" % [str(e.get("match_id", "")), str(e.get("map_type", "")), str(e.get("map_size", "")), int(e.get("duration_secs", 0))]]
				for p in s_obj.get("players", []):
					p_lines.append("  • %s (%s): %d Pkt | K/D %d/%d | %s" % [str(p.get("username", "?")), str(p.get("civ", "?")), int(p.get("score", 0)), int(p.get("units_killed", 0)), int(p.get("units_lost", 0)), "SIEG" if bool(p.get("won", false)) else "-"])
				_history_detail_rtl.text = "\n".join(p_lines)
	)
	split.add_child(_history_list)

	var right_v := VBoxContainer.new()
	right_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_v.add_theme_constant_override("separation", 6)
	split.add_child(right_v)

	_history_chart = StatsChartScript.new()
	_history_chart.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_history_chart.custom_minimum_size = Vector2(0, 180)
	right_v.add_child(_history_chart)

	_history_detail_rtl = RichTextLabel.new()
	_history_detail_rtl.bbcode_enabled = true
	_history_detail_rtl.custom_minimum_size = Vector2(0, 110)
	right_v.add_child(_history_detail_rtl)

	var close_b := Button.new()
	close_b.text = "Schließen"
	close_b.pressed.connect(func() -> void:
		_history_panel.visible = false
		navigation.backdrop_requested.emit()
	)
	v.add_child(close_b)


func _open_history_panel() -> void:
	if _history_panel == null:
		return
	navigation.close_requested.emit()
	var pt := int(peers.profile_store._offline_profile.get("playtime_secs", 0))
	_history_offline_lbl.text = "Offline-Profil: %d Spiele (%d Siege) | Spielzeit: %d min" % [
		int(peers.profile_store._offline_profile.get("matches_played", 0)),
		int(peers.profile_store._offline_profile.get("wins", 0)),
		pt / 60,
	]
	if peers.lobby_ui._mp_connected and peers.lobby_ui._mp_local_user_id >= 0:
		session.bridge.request_match_history(25)
		_history_detail_rtl.text = "Lade Spielverlauf vom Server..."
	else:
		_history_detail_rtl.text = "Melde dich im Multiplayer an, um den Server-Spielverlauf abzurufen."
	_history_panel.visible = true
	navigation.backdrop_requested.emit()


func _populate_history_panel(entries: Array) -> void:
	_history_entries = entries
	if _history_list == null:
		return
	_history_list.clear()
	for e in entries:
		if e is Dictionary:
			_history_list.add_item("%s  ·  %s (%ds)" % [str(e.get("started_at", "")).substr(0, 16), str(e.get("map_type", "")), int(e.get("duration_secs", 0))])
	if entries.is_empty():
		_history_detail_rtl.text = "Noch keine abgeschlossenen Server-Matches gespeichert."
	else:
		_history_list.select(0)
		_history_list.item_selected.emit(0)
