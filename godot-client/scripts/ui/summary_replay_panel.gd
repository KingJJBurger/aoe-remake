extends RefCounted

const UiContext := preload("res://scripts/ui/ui_context.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiNavigation := preload("res://scripts/ui/ui_navigation.gd")
const UiPeers := preload("res://scripts/ui/ui_peers.gd")

const StatsChartScript := preload("res://scripts/stats_chart.gd")
const UiThemeManagerScript := preload("res://scripts/ui_theme_manager.gd")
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


var _summary_shown_for_match: bool:
	get: return ui.dialogs.summary_shown_for_match
	set(value): ui.dialogs.summary_shown_for_match = value
var _replay_bar_panel: PanelContainer:
	get: return ui.dialogs.replay_bar_panel
	set(value): ui.dialogs.replay_bar_panel = value
var _replay_status_lbl: Label
var _replay_time_lbl: Label
var _replay_slider: HSlider
var _replay_back_btn: Button
var _replay_play_btn: Button
var _replay_fwd_btn: Button
var _replay_speed_btn: Button
var _replay_stop_btn: Button
var _replay_speed_mult: float = 1.0  # 0.5, 1.0, 2.0, 4.0, 8.0
var _replay_paused: bool:
	get: return ui.dialogs.replay_paused
	set(value): ui.dialogs.replay_paused = value
var _replay_scrubbing: bool = false
var _replay_accum: float = 0.0
var _replay_total_turns: int = 0
var _replay_total_secs: int = 0
var _replay_ticks_per_turn: int = 4
var _replay_ticks_per_sec: int = 20
var _summary_replay_btn: Button
var _summary_save_replay_btn: Button
var _postgame_bar: PanelContainer:
	get: return ui.dialogs.postgame_bar
	set(value): ui.dialogs.postgame_bar = value
var _postgame_lbl: Label
var _summary_panel: PanelContainer:
	get: return ui.dialogs.summary_panel
	set(value): ui.dialogs.summary_panel = value
var _summary_bg: TextureRect:
	get: return ui.dialogs.summary_bg
	set(value): ui.dialogs.summary_bg = value
var _summary_header_lbl: Label:
	get: return ui.dialogs.summary_header_lbl
	set(value): ui.dialogs.summary_header_lbl = value
var _summary_sub_lbl: Label:
	get: return ui.dialogs.summary_sub_lbl
	set(value): ui.dialogs.summary_sub_lbl = value
var _summary_tabs: TabContainer
var _summary_chart: Control:
	get: return ui.dialogs.summary_chart
	set(value): ui.dialogs.summary_chart = value
var _summary_metric_opt: OptionButton
var _summary_table_grid: GridContainer
var _summary_table_scroll: ScrollContainer
var _summary_cheats_rtl: RichTextLabel
var _summary_rematch_btn: Button
var _summary_return_lobby_btn: Button
var _summary_main_menu_btn: Button
var _summary_view_map_btn: Button
var _cached_summary: Dictionary = {}
func _build_postgame_bar() -> void:
	_postgame_bar = PanelContainer.new()
	_postgame_bar.visible = false
	_postgame_bar.anchor_left = 0.5
	_postgame_bar.anchor_right = 0.5
	_postgame_bar.anchor_top = 0.0
	_postgame_bar.anchor_bottom = 0.0
	_postgame_bar.offset_left = -350.0
	_postgame_bar.offset_right = 350.0
	_postgame_bar.offset_top = 58.0
	_postgame_bar.offset_bottom = 104.0
	views.canvas_layer.add_child(_postgame_bar)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 14)
	m.add_theme_constant_override("margin_right", 14)
	m.add_theme_constant_override("margin_top", 6)
	m.add_theme_constant_override("margin_bottom", 6)
	_postgame_bar.add_child(m)

	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 10)
	m.add_child(h)

	_postgame_lbl = Label.new()
	_postgame_lbl.text = "GEFECHT BEENDET — Kartenansicht"
	_postgame_lbl.add_theme_font_size_override("font_size", 15)
	h.add_child(_postgame_lbl)

	var b_stats := Button.new()
	b_stats.text = "Statistik"
	b_stats.pressed.connect(func() -> void: _open_summary_panel())
	h.add_child(b_stats)

	var b_new := Button.new()
	b_new.text = "Neues Gefecht"
	b_new.pressed.connect(func() -> void:
		navigation.close_requested.emit()
		peers.setup_dialog._setup_panel.visible = true
		navigation.backdrop_requested.emit()
	)
	h.add_child(b_new)

	var b_menu := Button.new()
	b_menu.text = "Hauptmenü"
	b_menu.pressed.connect(func() -> void:
		navigation.close_requested.emit()
		if session.bridge.is_multiplayer_active():
			session.bridge.return_to_lobby()
		navigation.screen_requested.emit(GameSession.AppScreen.MAIN_MENU)
	)
	h.add_child(b_menu)


func _sync_postgame_ui() -> void:
	var ended = (session.app_screen == GameSession.AppScreen.IN_GAME and session.is_match_ended())
	if _postgame_bar != null:
		_postgame_bar.visible = ended and not navigation.any_modal_open()
		if ended and _postgame_lbl != null:
			var lp = session.local_player_dict()
			var won = bool(session.latest_snapshot.get("finished", false)) and not lp.is_empty() and (int(session.latest_snapshot.get("winner_team", -1)) == int(lp.get("team", -2))) and not bool(lp.get("defeated", false))
			_postgame_lbl.text = "★ SIEG — Kartenansicht" if won else "NIEDERLAGE — Kartenansicht"
	if views.pause_btn != null and session.app_screen == GameSession.AppScreen.IN_GAME:
		views.pause_btn.visible = not ended
	if views.speed_btn != null and session.app_screen == GameSession.AppScreen.IN_GAME:
		views.speed_btn.visible = not ended


func _build_summary_panel() -> void:
	_summary_panel = navigation.make_modal_panel(590.0, 335.0)

	_summary_bg = TextureRect.new()
	_summary_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_summary_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_summary_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_summary_bg.modulate = Color(1.0, 1.0, 1.0, 0.14)
	_summary_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_summary_panel.add_child(_summary_bg)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 22)
	m.add_theme_constant_override("margin_right", 22)
	m.add_theme_constant_override("margin_top", 16)
	m.add_theme_constant_override("margin_bottom", 16)
	_summary_panel.add_child(m)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	m.add_child(vbox)

	_summary_header_lbl = Label.new()
	_summary_header_lbl.text = "GEFECHTS-ZUSAMMENFASSUNG"
	_summary_header_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary_header_lbl.add_theme_font_size_override("font_size", int(round(24.0 * session.hud_zoom)))
	vbox.add_child(_summary_header_lbl)

	_summary_sub_lbl = Label.new()
	_summary_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary_sub_lbl.add_theme_font_size_override("font_size", int(round(16.0 * session.hud_zoom)))
	vbox.add_child(_summary_sub_lbl)

	_summary_tabs = TabContainer.new()
	_summary_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_summary_tabs)

	# Tab 1: Verlaufskurven (Original AoE 1 Timeline Chart!)
	var chart_tab := MarginContainer.new()
	chart_tab.name = "Verlaufskurven"
	chart_tab.add_theme_constant_override("margin_left", 10)
	chart_tab.add_theme_constant_override("margin_right", 10)
	chart_tab.add_theme_constant_override("margin_top", 10)
	chart_tab.add_theme_constant_override("margin_bottom", 10)
	_summary_tabs.add_child(chart_tab)

	var chart_v := VBoxContainer.new()
	chart_v.add_theme_constant_override("separation", 8)
	chart_tab.add_child(chart_v)

	var m_row := HBoxContainer.new()
	m_row.add_theme_constant_override("separation", 10)
	chart_v.add_child(m_row)
	var mlbl := Label.new()
	mlbl.text = "Kennzahl:"
	m_row.add_child(mlbl)
	_summary_metric_opt = OptionButton.new()
	_summary_metric_opt.custom_minimum_size = Vector2(200, 32)
	for md in ["Gesamtpunkte", "Wirtschaft", "Militär", "Technologie", "Bevölkerung", "Rohstoffe gesamt"]:
		_summary_metric_opt.add_item(md)
	_summary_metric_opt.item_selected.connect(func(_i: int) -> void: _update_summary_chart())
	m_row.add_child(_summary_metric_opt)

	_summary_chart = StatsChartScript.new()
	_summary_chart.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_summary_chart.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_chart.custom_minimum_size = Vector2(0, 280)
	chart_v.add_child(_summary_chart)

	# Tab 2: Detaillierte Tabelle (True structured multi-column table!)
	var table_tab := MarginContainer.new()
	table_tab.name = "Detaillierte Tabelle"
	table_tab.add_theme_constant_override("margin_left", 8)
	table_tab.add_theme_constant_override("margin_right", 8)
	table_tab.add_theme_constant_override("margin_top", 8)
	table_tab.add_theme_constant_override("margin_bottom", 8)
	_summary_tabs.add_child(table_tab)

	_summary_table_scroll = ScrollContainer.new()
	_summary_table_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_table_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	table_tab.add_child(_summary_table_scroll)

	_summary_table_grid = GridContainer.new()
	_summary_table_grid.columns = 13
	_summary_table_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_table_grid.add_theme_constant_override("h_separation", 2)
	_summary_table_grid.add_theme_constant_override("v_separation", 2)
	_summary_table_scroll.add_child(_summary_table_grid)

	# Tab 3: Cheat-Protokoll
	var cheat_tab := MarginContainer.new()
	cheat_tab.name = "Cheat-Protokoll"
	cheat_tab.add_theme_constant_override("margin_left", 10)
	cheat_tab.add_theme_constant_override("margin_right", 10)
	cheat_tab.add_theme_constant_override("margin_top", 10)
	cheat_tab.add_theme_constant_override("margin_bottom", 10)
	_summary_tabs.add_child(cheat_tab)
	_summary_cheats_rtl = RichTextLabel.new()
	_summary_cheats_rtl.bbcode_enabled = true
	_summary_cheats_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cheat_tab.add_child(_summary_cheats_rtl)

	var btn_pad := MarginContainer.new()
	btn_pad.add_theme_constant_override("margin_top", 6)
	vbox.add_child(btn_pad)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 14)
	btn_pad.add_child(btn_row)

	_summary_return_lobby_btn = Button.new()
	_summary_return_lobby_btn.text = "↩ Zurück in die Lobby"
	_summary_return_lobby_btn.custom_minimum_size = Vector2(0, 40)
	_summary_return_lobby_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_return_lobby_btn.pressed.connect(func() -> void:
		navigation.close_requested.emit()
		session.bridge.return_to_lobby()
		navigation.screen_requested.emit(GameSession.AppScreen.MAIN_MENU)
		views.mp_panel.visible = true
		peers.lobby_ui._refresh_mp_view_visibility()
		navigation.backdrop_requested.emit()
	)
	btn_row.add_child(_summary_return_lobby_btn)

	_summary_rematch_btn = Button.new()
	_summary_rematch_btn.text = "Neues Gefecht (Setup)"
	_summary_rematch_btn.custom_minimum_size = Vector2(0, 40)
	_summary_rematch_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_rematch_btn.pressed.connect(func() -> void:
		_summary_panel.visible = false
		peers.setup_dialog._setup_panel.visible = true
		navigation.backdrop_requested.emit()
	)
	btn_row.add_child(_summary_rematch_btn)

	_summary_main_menu_btn = Button.new()
	_summary_main_menu_btn.text = "Hauptmenü"
	_summary_main_menu_btn.custom_minimum_size = Vector2(0, 40)
	_summary_main_menu_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_main_menu_btn.pressed.connect(func() -> void:
		navigation.close_requested.emit()
		if session.bridge.is_multiplayer_active():
			session.bridge.return_to_lobby()
		navigation.screen_requested.emit(GameSession.AppScreen.MAIN_MENU)
	)
	btn_row.add_child(_summary_main_menu_btn)

	_summary_view_map_btn = Button.new()
	_summary_view_map_btn.text = "Karte ansehen"
	_summary_view_map_btn.custom_minimum_size = Vector2(0, 40)
	_summary_view_map_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_view_map_btn.pressed.connect(func() -> void:
		_summary_panel.visible = false
		navigation.backdrop_requested.emit()
	)
	btn_row.add_child(_summary_view_map_btn)

	_summary_replay_btn = Button.new()
	_summary_replay_btn.text = "▶ Replay ansehen"
	_summary_replay_btn.custom_minimum_size = Vector2(0, 40)
	_summary_replay_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_replay_btn.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		if session.bridge.has_recorded_replay():
			_save_latest_replay()
		_start_latest_replay()
	)
	btn_row.add_child(_summary_replay_btn)


func _latest_replay_abs_path() -> String:
	return ProjectSettings.globalize_path("user://replays/latest_replay.aoerep")


func _save_latest_replay() -> bool:
	if not session.bridge.has_recorded_replay():
		return false
	return session.bridge.save_replay_file(_latest_replay_abs_path())


static func _format_replay_time(total_secs: int) -> String:
	var s := maxi(0, total_secs)
	var h := s / 3600
	var m := (s % 3600) / 60
	var sec := s % 60
	if h > 0:
		return "%d:%02d:%02d" % [h, m, sec]
	return "%02d:%02d" % [m, sec]


func _turn_to_replay_secs(turn_idx: int) -> int:
	var tps := maxi(_replay_ticks_per_sec, 1)
	var tpt := maxi(_replay_ticks_per_turn, 1)
	return int((maxi(0, turn_idx) * tpt) / tps)


func _seek_replay_to_turn(target_turn: int) -> void:
	if not session.bridge.is_replay_active():
		return
	var clamped := clampi(target_turn, 0, maxi(_replay_total_turns, 0))
	if session.bridge.seek_replay_turn(clamped):
		_replay_accum = 0.0
		session.last_fetched_tick = -1
		session.force_snapshot_refresh = true
		var snap = session.fetch_snapshot()
		var fog = session.bridge.get_fog_of_war()
		if not snap.is_empty():
			views.renderer.update_state(snap, fog)
			views.minimap.update_minimap(snap, fog, 0.0)
			peers.hud._update_hud(snap)
		_update_replay_bar()


func _ensure_replay_bar() -> void:
	if _replay_bar_panel != null:
		return
	_replay_bar_panel = PanelContainer.new()
	_replay_bar_panel.anchor_left = 0.5
	_replay_bar_panel.anchor_right = 0.5
	_replay_bar_panel.anchor_top = 0.0
	_replay_bar_panel.anchor_bottom = 0.0
	_replay_bar_panel.offset_left = -320.0
	_replay_bar_panel.offset_right = 320.0
	_replay_bar_panel.offset_top = 48.0
	_replay_bar_panel.offset_bottom = 122.0
	_replay_bar_panel.visible = false
	_replay_bar_panel.add_theme_stylebox_override("panel", UiThemeManagerScript.make_flat(Color(0.10, 0.08, 0.05, 0.94), Color(0.86, 0.72, 0.34, 0.95), 2, 12, 6, 8))
	views.canvas_layer.add_child(_replay_bar_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	_replay_bar_panel.add_child(vb)

	# Row 1: Status + Controls
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(hb)

	_replay_status_lbl = Label.new()
	_replay_status_lbl.text = "REPLAY · Runde 0 / 0"
	_replay_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_replay_status_lbl.clip_text = true
	_replay_status_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_replay_status_lbl.add_theme_font_size_override("font_size", 14)
	ui_theme_provider.bind_label(_replay_status_lbl, UiThemeProviderScript.ROLE_OVERLAY_SUBHEADING)
	hb.add_child(_replay_status_lbl)

	_replay_back_btn = Button.new()
	_replay_back_btn.text = "⏮ −15s"
	_replay_back_btn.tooltip_text = "15 Sekunden zurückspringen"
	_replay_back_btn.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		var step_15s := maxi(1, int(round(15.0 * float(_replay_ticks_per_sec) / float(maxi(_replay_ticks_per_turn, 1)))))
		var cur_t := int(_replay_slider.value) if _replay_slider != null else 0
		_seek_replay_to_turn(cur_t - step_15s)
	)
	hb.add_child(_replay_back_btn)

	_replay_play_btn = Button.new()
	_replay_play_btn.text = "|| Pause"
	_replay_play_btn.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		_replay_paused = not _replay_paused
		_update_replay_bar()
	)
	hb.add_child(_replay_play_btn)

	_replay_fwd_btn = Button.new()
	_replay_fwd_btn.text = "+15s ⏭"
	_replay_fwd_btn.tooltip_text = "15 Sekunden vorspringen"
	_replay_fwd_btn.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		var step_15s := maxi(1, int(round(15.0 * float(_replay_ticks_per_sec) / float(maxi(_replay_ticks_per_turn, 1)))))
		var cur_t := int(_replay_slider.value) if _replay_slider != null else 0
		_seek_replay_to_turn(cur_t + step_15s)
	)
	hb.add_child(_replay_fwd_btn)

	_replay_speed_btn = Button.new()
	_replay_speed_btn.text = "1x"
	_replay_speed_btn.tooltip_text = "Wiedergabegeschwindigkeit umschalten (0.5x – 8x)"
	_replay_speed_btn.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		if _replay_speed_mult < 0.75:
			_replay_speed_mult = 1.0
		elif _replay_speed_mult < 1.5:
			_replay_speed_mult = 2.0
		elif _replay_speed_mult < 3.0:
			_replay_speed_mult = 4.0
		elif _replay_speed_mult < 6.0:
			_replay_speed_mult = 8.0
		else:
			_replay_speed_mult = 0.5
		_update_replay_bar()
	)
	hb.add_child(_replay_speed_btn)

	_replay_stop_btn = Button.new()
	_replay_stop_btn.text = "⏹ Beenden"
	_replay_stop_btn.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		session.bridge.stop_replay_mode()
		_replay_scrubbing = false
		_replay_bar_panel.visible = false
		navigation.screen_requested.emit(GameSession.AppScreen.MAIN_MENU)
	)
	hb.add_child(_replay_stop_btn)

	# Row 2: Interactive Timeline Slider + Live Timestamp Display (MM:SS / MM:SS)
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 10)
	row2.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(row2)

	_replay_slider = HSlider.new()
	_replay_slider.min_value = 0.0
	_replay_slider.max_value = 1.0
	_replay_slider.step = 1.0
	_replay_slider.scrollable = false
	_replay_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_replay_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_replay_slider.tooltip_text = "Ziehen oder anklicken, um zu einem beliebigen Zeitpunkt zu springen"
	_replay_slider.drag_started.connect(func() -> void:
		_replay_scrubbing = true
	)
	_replay_slider.value_changed.connect(func(v: float) -> void:
		if _replay_scrubbing and _replay_time_lbl != null:
			var t_idx := int(round(v))
			_replay_time_lbl.text = "%s / %s" % [_format_replay_time(_turn_to_replay_secs(t_idx)), _format_replay_time(_replay_total_secs)]
			if _replay_status_lbl != null:
				_replay_status_lbl.text = "REPLAY (Sprung…) · Runde %d / %d" % [t_idx, _replay_total_turns]
	)
	_replay_slider.drag_ended.connect(func(value_changed: bool) -> void:
		_replay_scrubbing = false
		if value_changed:
			_seek_replay_to_turn(int(round(_replay_slider.value)))
	)
	_replay_slider.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and not (ev as InputEventMouseButton).pressed:
			if not _replay_scrubbing:
				_seek_replay_to_turn(int(round(_replay_slider.value)))
	)
	row2.add_child(_replay_slider)

	_replay_time_lbl = Label.new()
	_replay_time_lbl.text = "00:00 / 00:00"
	_replay_time_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_replay_time_lbl.add_theme_font_size_override("font_size", 14)
	ui_theme_provider.bind_label(_replay_time_lbl, UiThemeProviderScript.ROLE_OVERLAY_HEADING)
	row2.add_child(_replay_time_lbl)

	_apply_replay_bar_zoom(peers.theme_ui._effective_hud_zoom(), views.top_bar_bg.offset_bottom if views.top_bar_bg != null else 44.0, views.canvas_layer.get_viewport().get_visible_rect().size.x if views.canvas_layer.get_viewport() != null else 1280.0)


func _apply_replay_bar_zoom(z: float, top_h: float, vp_w: float) -> void:
	if _replay_bar_panel == null:
		return
	var bar_w := clampf(roundf(660.0 * z), 380.0, maxf(340.0, vp_w - 24.0))
	var bar_h := roundf(74.0 * z)
	_replay_bar_panel.offset_left = -bar_w * 0.5
	_replay_bar_panel.offset_right = bar_w * 0.5
	_replay_bar_panel.offset_top = top_h + 6.0
	_replay_bar_panel.offset_bottom = top_h + 6.0 + bar_h
	var fs := maxi(10, int(round(13.0 * z)))
	if _replay_status_lbl != null:
		_replay_status_lbl.add_theme_font_size_override("font_size", fs)
	if _replay_time_lbl != null:
		_replay_time_lbl.add_theme_font_size_override("font_size", fs)
		_replay_time_lbl.custom_minimum_size = Vector2(roundf(108.0 * z), 0.0)
	for b in [_replay_back_btn, _replay_play_btn, _replay_fwd_btn, _replay_speed_btn, _replay_stop_btn]:
		if b != null:
			b.add_theme_font_size_override("font_size", fs)
			b.custom_minimum_size = Vector2(0.0, roundf(28.0 * z))
	if _replay_slider != null:
		_replay_slider.custom_minimum_size = Vector2(0.0, roundf(22.0 * z))


func _update_replay_bar() -> void:
	if _replay_bar_panel == null:
		return
	var active = session.bridge.is_replay_active()
	_replay_bar_panel.visible = active and session.app_screen == GameSession.AppScreen.IN_GAME
	if not active:
		return
	var raw = session.bridge.get_replay_progress_json()
	var d = JSON.parse_string(raw) if not raw.is_empty() else {}
	var cur := int(d.get("turn", 0)) if (d is Dictionary) else 0
	var tot := int(d.get("total", 0)) if (d is Dictionary) else 0
	var elapsed_s := int(d.get("elapsed_secs", 0)) if (d is Dictionary) else 0
	var total_s := int(d.get("total_secs", 0)) if (d is Dictionary) else 0
	_replay_total_turns = tot
	_replay_total_secs = total_s
	_replay_ticks_per_turn = int(d.get("ticks_per_turn", 4)) if (d is Dictionary) else 4
	_replay_ticks_per_sec = int(d.get("ticks_per_sec", 20)) if (d is Dictionary) else 20
	if not _replay_scrubbing:
		if _replay_slider != null:
			_replay_slider.max_value = float(maxi(tot, 1))
			_replay_slider.set_value_no_signal(float(clampi(cur, 0, maxi(tot, 1))))
		if _replay_time_lbl != null:
			_replay_time_lbl.text = "%s / %s" % [_format_replay_time(elapsed_s), _format_replay_time(total_s)]
		if _replay_status_lbl != null:
			_replay_status_lbl.text = "REPLAY (Beobachter) · Runde %d / %d" % [cur, tot]
	if _replay_play_btn != null:
		_replay_play_btn.text = "▶ Weiter" if _replay_paused else "|| Pause"
	if _replay_speed_btn != null:
		_replay_speed_btn.text = "0.5x" if _replay_speed_mult < 0.75 else ("%dx" % int(round(_replay_speed_mult)))


func _start_latest_replay() -> void:
	var p := _latest_replay_abs_path()
	if not FileAccess.file_exists(p):
		peers.hud._show_toast("Noch kein gespeichertes Replay vorhanden — spiele zuerst ein Gefecht!")
		return
	if not session.bridge.start_replay_file(p):
		peers.hud._show_toast("Replay konnte nicht geladen werden.")
		return
	navigation.close_requested.emit()
	if _postgame_bar != null:
		_postgame_bar.visible = false
	if peers.hud._pause_overlay_panel != null:
		peers.hud._pause_overlay_panel.visible = false
	views.renderer.selected_unit_ids.clear()
	views.renderer.selected_building_id = -1
	peers.controls._cancel_build_ghost()
	peers.controls._command_mode = ""
	_ensure_replay_bar()
	_replay_paused = false
	_replay_scrubbing = false
	_replay_speed_mult = 1.0
	_replay_accum = 0.0
	session.paused = false
	session.last_fetched_tick = -1
	session.force_snapshot_refresh = true
	navigation.map_sync_requested.emit()
	navigation.screen_requested.emit(GameSession.AppScreen.IN_GAME)
	navigation.center_requested.emit()
	peers.hud._apply_hud_zoom()
	_update_replay_bar()
	peers.hud._show_toast("Replay gestartet — Freie Beobachter-Sicht (Zeitleiste + 0.5x–8x)!")


func _open_summary_panel() -> void:
	if _summary_panel == null or session.bridge.is_replay_active():
		return
	if session.bridge.has_recorded_replay():
		_save_latest_replay()
	navigation.close_requested.emit()
	# Fit generously to viewport width so graphs & 13-column stats table shine!
	var vp = views.renderer.get_viewport_rect().size
	if not session.is_touch_ui and vp.x > 640.0 and vp.y > 480.0:
		var hw := clampf(vp.x * 0.45, 480.0, 740.0)
		var hh := clampf(vp.y * 0.42, 290.0, 420.0)
		_summary_panel.offset_left = -hw
		_summary_panel.offset_right = hw
		_summary_panel.offset_top = -hh
		_summary_panel.offset_bottom = hh
	_refresh_summary_panel()
	var is_mp = session.bridge.is_multiplayer_active()
	if _summary_return_lobby_btn != null:
		_summary_return_lobby_btn.visible = is_mp
	if _summary_rematch_btn != null:
		_summary_rematch_btn.visible = not is_mp
	_summary_panel.visible = true
	navigation.backdrop_requested.emit()


func _add_stats_table_cell(text_val: String, bg: Color, fg: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, bold: bool = false, swatch: Color = Color(0, 0, 0, 0)) -> void:
	if _summary_table_grid == null:
		return
	var z = peers.theme_ui._effective_hud_zoom()
	var cell := PanelContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.content_margin_left = int(round(8.0 * z))
	sb.content_margin_right = int(round(8.0 * z))
	sb.content_margin_top = int(round(5.0 * z))
	sb.content_margin_bottom = int(round(5.0 * z))
	cell.add_theme_stylebox_override("panel", sb)

	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", int(round(6.0 * z)))
	if align == HORIZONTAL_ALIGNMENT_RIGHT:
		h.alignment = BoxContainer.ALIGNMENT_END
	elif align == HORIZONTAL_ALIGNMENT_CENTER:
		h.alignment = BoxContainer.ALIGNMENT_CENTER
	cell.add_child(h)

	if swatch.a > 0.1:
		var dot := ColorRect.new()
		var dsz := roundf(11.0 * z)
		dot.custom_minimum_size = Vector2(dsz, dsz)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.color = swatch
		h.add_child(dot)

	var lbl := Label.new()
	lbl.text = text_val
	lbl.horizontal_alignment = align
	lbl.add_theme_color_override("font_color", fg)
	lbl.add_theme_font_size_override("font_size", int(round((16.5 if bold else 16.0) * z)))
	h.add_child(lbl)
	_summary_table_grid.add_child(cell)


func _update_summary_chart() -> void:
	if _summary_chart == null or _summary_metric_opt == null:
		return
	const METRICS := ["score", "economy_score", "military_score", "tech_score", "population", "resources_total"]
	var m_idx := clampi(_summary_metric_opt.selected, 0, METRICS.size() - 1)
	if _summary_chart.has_method("set_ui_scale"):
		_summary_chart.set_ui_scale(peers.theme_ui._effective_hud_zoom())
	_summary_chart.set_data(_cached_summary.get("timeline", []), _cached_summary.get("players", []), METRICS[m_idx])


func _age_index_label(idx: int) -> String:
	match idx:
		0: return "Altsteinzeit"
		1: return "Jungsteinzeit"
		2: return "Bronzezeit"
		3: return "Eisenzeit"
		_: return "Zeitalter %d" % idx


func _fmt_opt_time(v) -> String:
	if v == null:
		return "-"
	var s := int(v)
	return "%02d:%02d" % [s / 60, s % 60]


func _refresh_summary_panel() -> void:
	var summary: Dictionary = {}
	var snap_sum = session.latest_snapshot.get("summary", null)
	if snap_sum is Dictionary and not snap_sum.is_empty():
		summary = snap_sum
	else:
		var raw = session.bridge.get_match_summary_json()
		var parsed = JSON.parse_string(raw)
		if parsed is Dictionary:
			summary = parsed

	_cached_summary = summary
	if _summary_table_grid != null:
		for ch in _summary_table_grid.get_children():
			ch.queue_free()
	var orig_s = views.theme_loader.is_sandstone_hud()
	if summary.is_empty():
		_summary_header_lbl.text = "GEFECHTS-STATISTIK"
		ui_theme_provider.bind_label(_summary_header_lbl, UiThemeProviderScript.ROLE_TEXT_HEADING)
		_summary_sub_lbl.text = "Keine laufende Partie vorhanden."
		ui_theme_provider.bind_label(_summary_sub_lbl, UiThemeProviderScript.ROLE_TEXT_SECONDARY)
		_summary_cheats_rtl.text = ""
		_update_summary_chart()
		return

	var local_pid = session.bridge.get_local_player_id()
	var dur := int(summary.get("duration_secs", 0))
	var mm := dur / 60
	var ss := dur % 60
	var players: Array = summary.get("players", [])
	var cheats: Array = summary.get("cheats_used", [])

	var local_won := false
	var local_defeated := bool(session.local_player_dict().get("defeated", false))
	for p in players:
		if int(p.get("player_id", -1)) == local_pid:
			local_won = bool(p.get("won", false))
			break

	if bool(session.latest_snapshot.get("finished", false)):
		_summary_header_lbl.text = "★  SIEG! DEIN IMPERIUM HERRSCHT!  ★" if local_won else "NIEDERLAGE — ZUSAMMENFASSUNG"


		ui_theme_provider.bind_label(_summary_header_lbl, UiThemeProviderScript.ROLE_TEXT_SUCCESS if local_won else UiThemeProviderScript.ROLE_TEXT_DANGER)
	elif local_defeated:
		_summary_header_lbl.text = "AUFGEGEBEN — GEFECHTS-ZUSAMMENFASSUNG"
		ui_theme_provider.bind_label(_summary_header_lbl, UiThemeProviderScript.ROLE_TEXT_DANGER)
	else:
		_summary_header_lbl.text = "ZWISCHENSTAND & GEFECHTS-STATISTIK"
		ui_theme_provider.bind_label(_summary_header_lbl, UiThemeProviderScript.ROLE_TEXT_HEADING)

	_summary_sub_lbl.text = "Spieldauer: %02d:%02d   |   Spieler: %d   |   Cheats: %d" % [mm, ss, players.size(), cheats.size()]
	ui_theme_provider.bind_label(_summary_sub_lbl, UiThemeProviderScript.ROLE_TEXT_SECONDARY)
	_update_summary_chart()

	# Build real structured 13-column Table!
	var hdr_bg := Color(0.68, 0.56, 0.38, 1.0) if orig_s else Color(0.20, 0.16, 0.11, 1.0)
	var hdr_fg := Color(0.08, 0.04, 0.01, 1.0) if orig_s else Color(0.98, 0.88, 0.52, 1.0)
	var row_a := Color(0.96, 0.91, 0.80, 1.0) if orig_s else Color(0.11, 0.10, 0.08, 1.0)
	var row_b := Color(0.90, 0.84, 0.71, 1.0) if orig_s else Color(0.15, 0.13, 0.10, 1.0)
	var row_fg := Color(0.08, 0.04, 0.01, 1.0) if orig_s else Color(0.95, 0.92, 0.84, 1.0)
	var c_fair := UiThemeManagerScript.status_ok_color(orig_s, peers.settings._colorblind_mode)
	var c_warn := Color(0.64, 0.24, 0.02, 1.0) if orig_s else Color(1.0, 0.72, 0.32, 1.0)

	var headers := [
		["Spieler", HORIZONTAL_ALIGNMENT_LEFT],
		["Volk", HORIZONTAL_ALIGNMENT_LEFT],
		["Zeitalter", HORIZONTAL_ALIGNMENT_LEFT],
		["Punkte", HORIZONTAL_ALIGNMENT_RIGHT],
		["Wirtsch.", HORIZONTAL_ALIGNMENT_RIGHT],
		["Militär", HORIZONTAL_ALIGNMENT_RIGHT],
		["Tech", HORIZONTAL_ALIGNMENT_RIGHT],
		["Rel.", HORIZONTAL_ALIGNMENT_RIGHT],
		["Rohstoffe", HORIZONTAL_ALIGNMENT_RIGHT],
		["K / D", HORIZONTAL_ALIGNMENT_RIGHT],
		["Bekehrt", HORIZONTAL_ALIGNMENT_RIGHT],
		["Geb. +/-", HORIZONTAL_ALIGNMENT_RIGHT],
		["Status", HORIZONTAL_ALIGNMENT_CENTER],
	]
	for hdef in headers:
		_add_stats_table_cell(str(hdef[0]), hdr_bg, hdr_fg, int(hdef[1]), true)

	var pcolor_map: Dictionary = {}
	for sp in session.latest_snapshot.get("players", []):
		var rgb: Array = sp.get("color_rgb", [180, 180, 180])
		pcolor_map[int(sp["player_id"])] = Color(float(rgb[0]) / 255.0, float(rgb[1]) / 255.0, float(rgb[2]) / 255.0, 1.0)

	var row_idx := 0
	for p in players:
		var pid := int(p.get("player_id", -1))
		var rbg := row_a if (row_idx % 2 == 0) else row_b
		row_idx += 1
		var uname := str(p.get("username", "Spieler"))
		var civ := str(p.get("civ", "Greek"))
		var won := bool(p.get("won", false))
		var score := int(p.get("score", 0))
		var ec_s := int(p.get("economy_score", 0))
		var mil_s := int(p.get("military_score", 0))
		var tch_s := int(p.get("tech_score", 0))
		var rel_s := int(p.get("religion_score", 0))
		var age_txt := _age_index_label(int(p.get("age_reached", 0)))
		var kills := int(p.get("units_killed", 0))
		var losses := int(p.get("units_lost", 0))
		var conv := int(p.get("units_converted", 0))
		var b_built := int(p.get("buildings_constructed", 0))
		var b_razed := int(p.get("buildings_razed", 0))
		var ch := int(p.get("cheats_count", 0))
		var fg := int(p.get("food_gathered", 0))
		var wg := int(p.get("wood_gathered", 0))
		var gg := int(p.get("gold_gathered", 0))
		var sg := int(p.get("stone_gathered", 0))
		var total_res := int(p.get("resources_gathered", fg + wg + gg + sg))

		var sw: Color = pcolor_map.get(pid, Color(0.55, 0.55, 0.55, 1.0))
		var name_disp := ("★ " + uname) if won else uname
		_add_stats_table_cell(name_disp, rbg, row_fg, HORIZONTAL_ALIGNMENT_LEFT, won, sw)
		_add_stats_table_cell(civ, rbg, row_fg, HORIZONTAL_ALIGNMENT_LEFT)
		_add_stats_table_cell(age_txt, rbg, row_fg, HORIZONTAL_ALIGNMENT_LEFT)
		_add_stats_table_cell(str(score), rbg, row_fg, HORIZONTAL_ALIGNMENT_RIGHT, true)
		_add_stats_table_cell(str(ec_s), rbg, row_fg, HORIZONTAL_ALIGNMENT_RIGHT)
		_add_stats_table_cell(str(mil_s), rbg, row_fg, HORIZONTAL_ALIGNMENT_RIGHT)
		_add_stats_table_cell(str(tch_s), rbg, row_fg, HORIZONTAL_ALIGNMENT_RIGHT)
		_add_stats_table_cell(str(rel_s), rbg, row_fg, HORIZONTAL_ALIGNMENT_RIGHT)
		_add_stats_table_cell(str(total_res), rbg, row_fg, HORIZONTAL_ALIGNMENT_RIGHT)
		_add_stats_table_cell("%d / %d" % [kills, losses], rbg, row_fg, HORIZONTAL_ALIGNMENT_RIGHT)
		_add_stats_table_cell(str(conv), rbg, row_fg, HORIZONTAL_ALIGNMENT_RIGHT)
		_add_stats_table_cell("%d / %d" % [b_built, b_razed], rbg, row_fg, HORIZONTAL_ALIGNMENT_RIGHT)
		var st_txt := ("⚠ %d Cheat" % ch) if ch > 0 else "✓ Fair"
		_add_stats_table_cell(st_txt, rbg, c_warn if ch > 0 else c_fair, HORIZONTAL_ALIGNMENT_CENTER, true)

	var orig_c = views.theme_loader.is_sandstone_hud()
	if cheats.is_empty():
		_summary_cheats_rtl.text = "[color=%s][b]✓ Ehrenhaftes Gefecht — Es wurden keine Cheats eingesetzt![/b][/color]" % ("#0e5c22" if orig_c else "#66ee88")
	else:
		var clines: Array[String] = []
		for c in cheats:
			var csec := int(c.get("match_seconds", 0))
			var cmm := csec / 60
			var css := csec % 60
			var pname := str(c.get("player_name", "Spieler"))
			var cat := str(c.get("category", "Original 1997"))
			var code := str(c.get("code", ""))
			var eff := str(c.get("effect", ""))
			var cat_col := ("#7d3e00" if orig_c else "#ffbe55") if cat.contains("Original") else ("#124f7c" if orig_c else "#78d8ff")
			var ts_col := "#5c4d3a" if orig_c else "#b5ad9c"
			var code_col := "#6e2b00" if orig_c else "#ffe066"
			clines.append("[color=%s][%02d:%02d][/color]  [b]%s[/b]  [color=%s][%s][/color]  [b][color=%s]%s[/color][/b]  →  %s" % [
				ts_col, cmm, css, pname, cat_col, cat, code_col, code, eff
			])
		_summary_cheats_rtl.text = "\n".join(clines)


# ---------------------------------------------------------------------------
# v0.5.0 Quick Theme/Audio/HUD Dropdown, Toast, Save/Load, History, Password & Encryption
# ---------------------------------------------------------------------------
