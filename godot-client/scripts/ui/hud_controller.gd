extends RefCounted

const UiContext := preload("res://scripts/ui/ui_context.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiNavigation := preload("res://scripts/ui/ui_navigation.gd")
const UiPeers := preload("res://scripts/ui/ui_peers.gd")

const ScenarioEditor := preload("res://scripts/scenario_editor.gd")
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


var _debug_overlay_visible: bool:
	get: return ui.hud.debug_overlay_visible
	set(value): ui.hud.debug_overlay_visible = value
var _last_sel_pills_sig: String = ""
var _top_bar_tex: Panel
var _pause_overlay_panel: PanelContainer:
	get: return ui.hud.pause_overlay_panel
	set(value): ui.hud.pause_overlay_panel = value
var _pause_overlay_lbl: Label
# TopBar Modern QoL controls, Resource Icon Bar, Discreet Chat Bar & Debug Insights Overlay
var _autofarm_btn: Button:
	get: return ui.hud.autofarm_btn
	set(value): ui.hud.autofarm_btn = value
var _settings_btn: Button:
	get: return ui.hud.settings_btn
	set(value): ui.hud.settings_btn = value
var _res_bar: HBoxContainer
var _top_zone_res: PanelContainer
var _top_zone_age: PanelContainer
var _top_zone_clock: PanelContainer
var _top_btns_sep: ColorRect
var _top_btn_bar: HBoxContainer:
	get: return ui.hud.top_btn_bar
	set(value): ui.hud.top_btn_bar = value
var _top_two_row_mode: bool = false
var _res_val_labels: Dictionary:
	get: return ui.hud.res_val_labels
	set(value): ui.hud.res_val_labels = value
var _res_icon_rects: Dictionary:
	get: return ui.hud.res_icon_rects
	set(value): ui.hud.res_icon_rects = value
var _sel_portrait_row: HBoxContainer
var _sel_portrait: TextureRect:
	get: return ui.hud.sel_portrait
	set(value): ui.hud.sel_portrait = value
var _sel_hp_bar: ProgressBar
var _sel_stats_lbl: Label
var _debug_panel: PanelContainer
var _debug_lbl: Label
var _theme_drop_btn: Button:
	get: return ui.hud.theme_drop_btn
	set(value): ui.hud.theme_drop_btn = value
var _theme_quick_panel: PanelContainer:
	get: return ui.hud.theme_quick_panel
	set(value): ui.hud.theme_quick_panel = value
var _theme_quick_sfx_opt: OptionButton:
	get: return ui.hud.theme_quick_sfx_opt
	set(value): ui.hud.theme_quick_sfx_opt = value
var _theme_quick_music_opt: OptionButton:
	get: return ui.hud.theme_quick_music_opt
	set(value): ui.hud.theme_quick_music_opt = value
var _theme_quick_hud_opt: OptionButton:
	get: return ui.hud.theme_quick_hud_opt
	set(value): ui.hud.theme_quick_hud_opt = value
var _theme_quick_gfx_opt: OptionButton:
	get: return ui.hud.theme_quick_gfx_opt
	set(value): ui.hud.theme_quick_gfx_opt = value
var _theme_quick_track_lbl: Label:
	get: return ui.hud.theme_quick_track_lbl
	set(value): ui.hud.theme_quick_track_lbl = value
var _theme_quick_play_btn: Button:
	get: return ui.hud.theme_quick_play_btn
	set(value): ui.hud.theme_quick_play_btn = value
var _desktop_toast_panel: PanelContainer
var _desktop_toast_lbl: Label
var _desktop_toast_until_ms: int = 0

var _score_panel: PanelContainer
var _score_lbl: RichTextLabel
var _score_toggle_btn: Button
var _score_pinned: bool = false
var _score_hovering: bool = false
var _score_hover_until_ms: int = 0
var _sel_card_panel: PanelContainer
var _sel_hp_lbl: Label:
	get: return ui.hud.sel_hp_lbl
	set(value): ui.hud.sel_hp_lbl = value
var _sel_icons_row: HFlowContainer
var _sel_title_lbl: Label:
	get: return ui.hud.sel_title_lbl
	set(value): ui.hud.sel_title_lbl = value
var _bot_left_orig_wrap: PanelContainer:
	get: return ui.hud.bot_left_orig_wrap
	set(value): ui.hud.bot_left_orig_wrap = value
var _bot_mid_orig_bg: Control:
	get: return ui.hud.bot_mid_orig_bg
	set(value): ui.hud.bot_mid_orig_bg = value
var _bot_mid_margin: MarginContainer
var _minimap_orig_frame: Control:
	get: return ui.hud.minimap_orig_frame
	set(value): ui.hud.minimap_orig_frame = value
var _minimap_orig_bg: TextureRect
var _orig_top_clean_tex: ImageTexture
var _orig_bot_left_tex: ImageTexture
var _orig_bot_mid_tex: ImageTexture
var _orig_bot_right_tex: ImageTexture:
	get: return ui.hud.orig_bot_right_tex
	set(value): ui.hud.orig_bot_right_tex = value
var _orig_hud_slices_built: bool = false
var _orig_hud_slices_style: int = -1
var light_hud_surface: bool:
	get: return ui.hud.light_hud_surface
	set(value): ui.hud.light_hud_surface = value
var _orig_hud_slices_hd: bool = false


func _set_ingame_hud_visible(vis: bool) -> void:
	views.top_bar_bg.visible = vis
	views.top_bar.visible = vis
	if _top_btn_bar != null:
		_top_btn_bar.visible = vis and _top_two_row_mode
	views.bottom_bar.visible = vis
	var is_mp = session.bridge.is_multiplayer_active()
	if views.new_game_btn != null:
		views.new_game_btn.visible = false
	if views.mp_toggle_btn != null:
		views.mp_toggle_btn.visible = false
	if _theme_drop_btn != null:
		_theme_drop_btn.visible = false
	if not vis:
		views.objective_label.visible = false
		views.hover_panel.visible = false
		views.banner_label.visible = false
		if _theme_quick_panel != null:
			_theme_quick_panel.visible = false
	if peers.chat_ui._chat_feed_panel != null and not vis:
		peers.chat_ui._chat_feed_panel.visible = false
	if peers.chat_ui._chat_bar_panel != null and not vis:
		peers.chat_ui._chat_bar_panel.visible = false
	if peers.chat_ui._chat_cmds_panel != null and not vis:
		peers.chat_ui._chat_cmds_panel.visible = false
	if _debug_panel != null:
		_debug_panel.visible = vis and _debug_overlay_visible
	if peers.mobile_hud._touch_rail != null:
		peers.mobile_hud._touch_rail.visible = vis and session.is_touch_ui
	if peers.mobile_hud._touch_confirm_bar != null and not vis:
		peers.mobile_hud._touch_confirm_bar.visible = false
	if not vis:
		if peers.results._replay_bar_panel != null:
			peers.results._replay_bar_panel.visible = false
		if peers.results._postgame_bar != null:
			peers.results._postgame_bar.visible = false
		if _score_panel != null:
			_score_panel.visible = false
		if _pause_overlay_panel != null:
			_pause_overlay_panel.visible = false
		if peers.mobile_hud._touch_toast_panel != null:
			peers.mobile_hud._touch_toast_panel.visible = false
		if _desktop_toast_panel != null:
			_desktop_toast_panel.visible = false


func _update_speed_button_label() -> void:
	match session.speed_idx:
		0: views.speed_btn.text = "1.0x"
		2: views.speed_btn.text = "2.0x"
		_: views.speed_btn.text = "1.5x"
	views.speed_btn.tooltip_text = "Spielgeschwindigkeit: 1.0x (Langsam) / 1.5x (Normal) / 2.0x (Schnell)\nSteuert das Gesamttempo von Bewegung, Sammeln, Bauen & Kampf."


func _update_hud(snap: Dictionary) -> void:
	var local_pid = session.bridge.get_local_player_id()

	var idle_vils := 0
	for u in snap.get("units", []):
		if int(u["owner"]) == local_pid and str(u["kind"]) == "Villager" and bool(u.get("is_idle", false)):
			idle_vils += 1
	views.idle_btn.text = ("Frei: %d" % idle_vils) if session.is_touch_ui else ("Frei: %d [.]" % idle_vils)

	var is_mp_now = session.bridge.is_multiplayer_active()
	var is_replay_now = session.bridge.is_replay_active()
	if views.idle_btn != null:
		views.idle_btn.visible = (session.app_screen == GameSession.AppScreen.IN_GAME) and not is_replay_now
	if views.speed_btn != null:
		views.speed_btn.visible = (session.app_screen == GameSession.AppScreen.IN_GAME) and not is_replay_now
	if views.pause_btn != null:
		views.pause_btn.visible = (session.app_screen == GameSession.AppScreen.IN_GAME) and not is_replay_now
	if views.diplo_btn != null:
		views.diplo_btn.visible = (session.app_screen == GameSession.AppScreen.IN_GAME) and not is_replay_now and not session.is_touch_ui
	if _autofarm_btn != null:
		_autofarm_btn.visible = (session.app_screen == GameSession.AppScreen.IN_GAME) and not is_replay_now and not session.is_touch_ui
	if views.new_game_btn != null:
		views.new_game_btn.visible = false
	if views.mp_toggle_btn != null:
		views.mp_toggle_btn.visible = false

	var obj_parts: Array[String] = []
	var goal := str(snap.get("scenario_goal", "Standard"))
	if goal != "Standard" and ScenarioEditor.GOALS.has(goal):
		obj_parts.append(ScenarioEditor.GOALS[goal])
	if local_pid >= 0:
		for rule in snap.get("scenario_triggers", []):
			if int(rule.slot) in [0, local_pid + 1] and (int(rule.fired) & (1 << local_pid)) == 0:
				obj_parts.append(ScenarioEditor.rule_label(rule))
				break
	if session.paused:
		obj_parts.append("== PAUSIERT ==")
	if not peers.controls._command_mode.is_empty() and not session.is_touch_ui:
		obj_parts.append("MODUS: %s (Linksklick Ziel / Rechtsklick Abbruch)" % peers.controls._command_mode.to_upper())
	if int(snap.get("speed_cheat_mult", 1)) > 1:
		obj_parts.append("⚡ SPEEDX%d AKTIV" % int(snap.get("speed_cheat_mult", 1)))
	if snap.get("ruins_victory_team") != null:
		var r_secs := int(snap.get("ruins_remaining_secs", 0))
		var r_years := int(ceil(float(r_secs) * 2000.0 / 600.0))
		obj_parts.append("RUINEN-SIEG (Team %d): %d Jahre (%02d:%02d)" % [int(snap["ruins_victory_team"]), r_years, r_secs / 60, r_secs % 60])
	if snap.get("wonder_countdown_team") != null:
		var w_secs := int(snap.get("wonder_remaining_secs", 0))
		var w_years := int(ceil(float(w_secs) * 2000.0 / 600.0))
		obj_parts.append("WELTWUNDER-COUNTDOWN (Team %d): %d Jahre (%02d:%02d)" % [int(snap["wonder_countdown_team"]), w_years, w_secs / 60, w_secs % 60])
	var art_arr: Array = snap.get("artifacts", [])
	var total_arts := maxi(art_arr.size(), 5)
	var team_art_counts: Dictionary = {}
	var art_rem_secs: int = -1
	for a in art_arr:
		var ct = a.get("controller_team")
		if ct != null:
			var tkey := int(ct)
			team_art_counts[tkey] = int(team_art_counts.get(tkey, 0)) + 1
			var rs := int(a.get("remaining_secs", -1))
			if rs >= 0 and (art_rem_secs < 0 or rs < art_rem_secs):
				art_rem_secs = rs
	for tkey in team_art_counts:
		var cnt: int = int(team_art_counts[tkey])
		if cnt >= total_arts and art_rem_secs >= 0:
			var a_years := int(ceil(float(art_rem_secs) * 2000.0 / 600.0))
			obj_parts.append("ARTEFAKTE: Team %d hält %d/%d — Sieg in %d Jahren (%02d:%02d)!" % [tkey, cnt, total_arts, a_years, art_rem_secs / 60, art_rem_secs % 60])
		else:
			obj_parts.append("ARTEFAKTE: Team %d hält %d/%d (Alle %d nötig)" % [tkey, cnt, total_arts, total_arts])
	views.objective_label.visible = not obj_parts.is_empty()
	if views.objective_label.visible:
		views.objective_label.text = "  |  ".join(obj_parts)

	# Update live Chat & Cheat notification feed (auto-hide after 8s unless chat bar open!)
	if peers.chat_ui._chat_feed_panel != null and peers.chat_ui._chat_feed_lbl != null:
		var feed: Array = snap.get("chat_feed", [])
		var got_new_msg := false
		if feed.size() != peers.chat_ui._chat_last_count:
			if feed.size() > peers.chat_ui._chat_last_count:
				peers.chat_ui._chat_last_msg_ms = Time.get_ticks_msec()
				got_new_msg = true
			peers.chat_ui._chat_last_count = feed.size()
		var show_full = peers.chat_ui._is_chat_bar_open()
		if feed.is_empty():
			peers.chat_ui._chat_feed_panel.visible = show_full
			peers.chat_ui._chat_feed_lbl.text = "[color=#a89f8c]Noch keine Nachrichten.[/color]"
		else:
			var recent_ok = (peers.chat_ui._chat_last_msg_ms > 0 and Time.get_ticks_msec() - peers.chat_ui._chat_last_msg_ms <= 8000)
			peers.chat_ui._chat_feed_panel.visible = show_full or recent_ok
			var slice_from := 0 if show_full else maxi(0, feed.size() - 5)
			var shown := feed.slice(slice_from, feed.size())
			var styled: Array[String] = []
			for line in shown:
				var s := str(line)
				if s.contains("[CHEAT") or s.contains("CHEAT"):
					styled.append("[color=#ffd25c]%s[/color]" % s)
				elif s.contains("Taunt") or s.contains("[T"):
					styled.append("[color=#9ee6ff]%s[/color]" % s)
				else:
					styled.append("[color=#e8e4d8]%s[/color]" % s)
			peers.chat_ui._chat_feed_lbl.text = "\n".join(styled)
			if got_new_msg:
				peers.chat_ui._scroll_chat_to_bottom()

	var elapsed := int(snap.get("elapsed_secs", 0))
	var mm := elapsed / 60
	var ss := elapsed % 60

	for p in snap.get("players", []):
		if int(p["player_id"]) == local_pid:
			var wf := int(p.get("workers_food", 0))
			var ww := int(p.get("workers_wood", 0))
			var wg := int(p.get("workers_gold", 0))
			var ws := int(p.get("workers_stone", 0))
			var af := bool(p.get("auto_reseed_farms", true))
			var af_allowed := bool(snap.get("auto_reseed_allowed", true))
			var ch_cnt := int(p.get("cheats_count", 0))
			var god := bool(p.get("god_mode", false))
			var ster := bool(p.get("steroids_mode", false))

			if _autofarm_btn != null:
				_autofarm_btn.visible = af_allowed and not session.is_touch_ui
				_autofarm_btn.text = "Feld:AN" if af else "Feld:AUS"
			if peers.mobile_hud._mobile_autofarm_btn != null:
				peers.mobile_hud._mobile_autofarm_btn.disabled = not af_allowed
				peers.mobile_hud._mobile_autofarm_btn.text = ("Auto-Feld: AN" if af else "Auto-Feld: AUS") if af_allowed else "Auto-Feld: Gesperrt"
			peers.settings._settings_autofarm_on = af
			if peers.settings._settings_autofarm_btn != null:
				peers.settings._settings_autofarm_btn.disabled = not af_allowed
				peers.settings._settings_autofarm_btn.text = ("Weizenfelder automatisch neu aussäen: AN" if af else "Weizenfelder automatisch neu aussäen: AUS") if af_allowed else "Weizenfelder automatisch neu aussäen: Gesperrt"

			var badges := ""
			if god:
				badges += " [GOD]"
			if ster:
				badges += " [FAST]"
			if ch_cnt > 0:
				badges += " [CH:%d]" % ch_cnt

			if not _res_val_labels.is_empty():
				var has_ico = views.theme_loader.has_original_assets
				(_res_val_labels["wood"] as Label).text = ("" if has_ico else "H:") + ("%d" % int(p["wood"]) if ww == 0 else "%d (%d)" % [int(p["wood"]), ww])
				(_res_val_labels["food"] as Label).text = ("" if has_ico else "N:") + ("%d" % int(p["food"]) if wf == 0 else "%d (%d)" % [int(p["food"]), wf])
				(_res_val_labels["gold"] as Label).text = ("" if has_ico else "G:") + ("%d" % int(p["gold"]) if wg == 0 else "%d (%d)" % [int(p["gold"]), wg])
				(_res_val_labels["stone"] as Label).text = ("" if has_ico else "S:") + ("%d" % int(p["stone"]) if ws == 0 else "%d (%d)" % [int(p["stone"]), ws])
				(_res_val_labels["pop"] as Label).text = ("" if has_ico else "Bev:") + "%d/%d" % [int(p["pop_current"]), int(p["pop_capacity"])]
				var age_text := _age_label(str(p.age))
				for town in snap.get("buildings", []):
					if int(town.owner) == int(p.player_id) and town.kind == "TownCenter" and town.get("research") is Dictionary:
						var rt = town.research.get("target")
						if rt is Dictionary and rt.has("Advance"):
							age_text = "→ %s %s" % [_age_short_label(str(rt.Advance)), peers.action_panel._progress_text(town.research).split(" · ")[0]]
							break
				(_res_val_labels["age"] as Label).text = age_text + badges
				(_res_val_labels["clock"] as Label).text = "%02d:%02d | %d Pkt" % [mm, ss, int(p.get("score", 0))]
			else:
				views.hud_label.text = "H:%d N:%d G:%d S:%d | %d/%d | %s | %02d:%02d" % [
					int(p["wood"]), int(p["food"]), int(p["gold"]), int(p["stone"]),
					int(p["pop_current"]), int(p["pop_capacity"]),
					_age_short_label(str(p["age"])), mm, ss,
				]
			_refresh_selection_portrait()
			if views.theme_loader.is_sandstone_hud():
				var want_hud_s = views.theme_loader.resolve_original_hud_style_index(str(p.get("civ", "Greek")))
				if want_hud_s != _orig_hud_slices_style:
					_apply_hud_theme_styling()
			if bool(snap.get("finished", false)) or bool(p.get("defeated", false)):
				views.banner_label.visible = false
				peers.results._sync_postgame_ui()
			return


func _age_label(age_str: String) -> String:
	match age_str:
		"Stone": return "Altsteinzeit"
		"Tool": return "Jungsteinzeit"
		"Bronze": return "Bronzezeit"
		"Iron": return "Eisenzeit"
		_: return age_str


func _age_short_label(age_str: String) -> String:
	match age_str:
		"Stone": return "Stein"
		"Tool": return "Werkz."
		"Bronze": return "Bronze"
		"Iron": return "Eisen"
		_: return age_str


func _compact_theme_btn_label() -> String:
	match views.theme_loader.active_theme:
		ThemeLoader.THEME_ORIGINAL: return "1997"
		ThemeLoader.THEME_ORIGINAL_HD: return "1997 HD"
		ThemeLoader.THEME_HQ: return "HQ"
		_: return "Pixel"


func _on_idle_pressed() -> void:
	peers.controls._select_next_idle_villager()


func _on_speed_pressed() -> void:
	session.speed_idx = (session.speed_idx + 1) % 3
	_update_speed_button_label()


func _on_pause_pressed() -> void:
	if session.bridge.is_replay_active():
		peers.results._replay_paused = not peers.results._replay_paused
		peers.results._update_replay_bar()
		return
	if session.is_match_ended():
		session.paused = false
		_sync_pause_ui()
		peers.results._open_summary_panel()
		return
	session.paused = not session.paused
	_sync_pause_ui()
	navigation.confinement_requested.emit()


func _sync_pause_ui() -> void:
	var ended = session.is_match_ended()
	if ended:
		session.paused = false
	if views.pause_btn != null:
		views.pause_btn.visible = (session.app_screen == GameSession.AppScreen.IN_GAME and not ended)
		views.pause_btn.text = "▶" if session.paused else "||"
		views.pause_btn.tooltip_text = "Spiel fortsetzen" if session.paused else "Spiel pausieren"
		if session.paused:
			views.pause_btn.add_theme_stylebox_override("normal", peers.theme_ui._make_button_style(Color(0.68, 0.44, 0.08, 0.98), Color(1.0, 0.86, 0.34, 1.0), 2, 10, 4))
			views.pause_btn.add_theme_color_override("font_color", Color(1.0, 0.98, 0.88))
		else:
			_apply_hud_theme_styling()
	if views.speed_btn != null:
		views.speed_btn.visible = (session.app_screen == GameSession.AppScreen.IN_GAME and not ended)
	if _pause_overlay_panel != null:
		_pause_overlay_panel.visible = (session.app_screen == GameSession.AppScreen.IN_GAME and session.paused and not ended and not navigation.any_modal_open())
	if _pause_overlay_lbl != null:
		_pause_overlay_lbl.text = "SPIEL PAUSIERT"


func _build_pause_overlay() -> void:
	_pause_overlay_panel = PanelContainer.new()
	_pause_overlay_panel.visible = false
	_pause_overlay_panel.anchor_left = 0.5
	_pause_overlay_panel.anchor_right = 0.5
	_pause_overlay_panel.anchor_top = 0.5
	_pause_overlay_panel.anchor_bottom = 0.5
	_pause_overlay_panel.offset_left = -220.0
	_pause_overlay_panel.offset_right = 220.0
	_pause_overlay_panel.offset_top = -82.0
	_pause_overlay_panel.offset_bottom = 82.0
	views.canvas_layer.add_child(_pause_overlay_panel)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 22)
	m.add_theme_constant_override("margin_right", 22)
	m.add_theme_constant_override("margin_top", 16)
	m.add_theme_constant_override("margin_bottom", 16)
	_pause_overlay_panel.add_child(m)

	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 14)
	m.add_child(v)

	_pause_overlay_lbl = Label.new()
	_pause_overlay_lbl.text = "SPIEL PAUSIERT"
	_pause_overlay_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_overlay_lbl.add_theme_font_size_override("font_size", 24)
	v.add_child(_pause_overlay_lbl)

	var resume_btn := Button.new()
	resume_btn.text = "▶  Fortsetzen"
	resume_btn.custom_minimum_size = Vector2(210, 44 if session.is_touch_ui else 40)
	resume_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	resume_btn.pressed.connect(func() -> void:
		session.paused = false
		_sync_pause_ui()
		navigation.confinement_requested.emit()
	)
	v.add_child(resume_btn)


func _on_theme_pressed() -> void:
	views.theme_loader.toggle_theme()
	peers.theme_ui._sync_theme_everywhere()
	peers.settings._save_encrypted_settings()
	views.audio_mgr.play_sfx("UiClick")


func _make_card_style(bg: Color, border: Color, border_w: int = 2, radius: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	return sb


func _build_modern_topbar_controls() -> void:
	views.top_bar.add_theme_constant_override("separation", 5)
	views.hud_label.visible = false

	# Authentic AoE Top Bar organized into 4 clearly separated visual zones:
	# [1: Rohstoffe]  [2: Zeitalter]  [3: Zeit & Punkte]  |  [4: Aktions- & Einstellungs-Buttons]
	_res_bar = HBoxContainer.new()
	_res_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_res_bar.add_theme_constant_override("separation", 8 if not session.is_touch_ui else 5)
	views.top_bar.add_child(_res_bar)
	views.top_bar.move_child(_res_bar, 0)

	# Zone 1: Resources
	_top_zone_res = PanelContainer.new()
	_top_zone_res.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_res_bar.add_child(_top_zone_res)
	var res_hbox := HBoxContainer.new()
	res_hbox.add_theme_constant_override("separation", 10 if not session.is_touch_ui else 6)
	_top_zone_res.add_child(res_hbox)

	var res_defs := [
		["wood", "res_wood", "Holz (Arbeiter)"],
		["food", "res_food", "Nahrung (Arbeiter)"],
		["gold", "res_gold", "Gold (Arbeiter)"],
		["stone", "res_stone", "Stein (Arbeiter)"],
		["pop", "res_pop", "Bevölkerung / Limit"],
	]
	for rd in res_defs:
		var rkey: String = rd[0]
		var ikey: String = rd[1]
		var tip: String = rd[2]
		var slot := HBoxContainer.new()
		slot.add_theme_constant_override("separation", 4)
		slot.tooltip_text = tip
		var tr := TextureRect.new()
		tr.custom_minimum_size = Vector2(22, 22)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.texture = views.theme_loader.get_icon(ikey)
		tr.visible = (tr.texture != null)
		slot.add_child(tr)
		_res_icon_rects[rkey] = tr
		var vl := Label.new()
		vl.text = "0"
		vl.add_theme_font_size_override("font_size", 14)
		vl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		slot.add_child(vl)
		_res_val_labels[rkey] = vl
		res_hbox.add_child(slot)

	# Zone 2: Age (centered banner pill)
	_top_zone_age = PanelContainer.new()
	_top_zone_age.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_zone_age.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_res_bar.add_child(_top_zone_age)
	var age_lbl := Label.new()
	age_lbl.text = "Altsteinzeit"
	age_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	age_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	age_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	age_lbl.add_theme_font_size_override("font_size", 15)
	_top_zone_age.add_child(age_lbl)
	_res_val_labels["age"] = age_lbl

	# Zone 3: Clock & Score
	_top_zone_clock = PanelContainer.new()
	_top_zone_clock.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_res_bar.add_child(_top_zone_clock)
	var clk_lbl := Label.new()
	clk_lbl.text = "00:00"
	clk_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	clk_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	clk_lbl.add_theme_font_size_override("font_size", 13)
	_top_zone_clock.add_child(clk_lbl)
	_res_val_labels["clock"] = clk_lbl

	# Visual vertical divider between Info Zones and Zone 4 (Buttons)
	_top_btns_sep = ColorRect.new()
	_top_btns_sep.custom_minimum_size = Vector2(2.0, 0.0)
	_top_btns_sep.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_top_btns_sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	views.top_bar.add_child(_top_btns_sep)
	views.top_bar.move_child(_top_btns_sep, 1)

	views.tech_btn.text = "Tech"
	views.diplo_btn.text = "Diplo"
	views.music_btn.text = "♪ || ▾"
	views.music_btn.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton:
			var mb := ev as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
				views.music_btn.accept_event()
				if _theme_quick_panel != null:
					_theme_quick_panel.visible = not _theme_quick_panel.visible
					if _theme_quick_panel.visible:
						peers.theme_ui._refresh_track_labels()
						_apply_hud_zoom()
	)
	if views.new_game_btn != null:
		views.new_game_btn.visible = false
	if views.mp_toggle_btn != null:
		views.mp_toggle_btn.visible = false
	_update_speed_button_label()

	_autofarm_btn = Button.new()
	_autofarm_btn.text = "Feld:AN"
	_autofarm_btn.tooltip_text = "Weizenfelder automatisch neu aussäen (Modern QoL — in Setup/MP sperrbar)"
	_autofarm_btn.pressed.connect(peers.settings._on_autofarm_toggled)
	views.top_bar.add_child(_autofarm_btn)
	views.top_bar.move_child(_autofarm_btn, views.tech_btn.get_index())

	_settings_btn = Button.new()
	_settings_btn.text = "Menü ⚙"
	_settings_btn.tooltip_text = "Einstellungen & Spielmenü"
	_settings_btn.pressed.connect(peers.settings._on_settings_pressed)
	views.top_bar.add_child(_settings_btn)

	for b in [views.idle_btn, views.speed_btn, views.pause_btn, _autofarm_btn, views.tech_btn, views.diplo_btn, views.theme_btn, views.music_btn, _settings_btn]:
		if b != null:
			b.add_theme_font_size_override("font_size", 13)


func _build_selection_portrait_card() -> void:
	# Framed dark contrasting selection card (inspired by original 1997 left info box, modernized with icons!)
	_sel_card_panel = PanelContainer.new()
	_sel_card_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sel_card_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sel_card_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.065, 0.05, 0.95), Color(0.62, 0.46, 0.24, 1.0), 2, 5))
	views.left_info.add_child(_sel_card_panel)
	views.left_info.move_child(_sel_card_panel, 0)

	var cm := MarginContainer.new()
	cm.add_theme_constant_override("margin_left", 10)
	cm.add_theme_constant_override("margin_right", 10)
	cm.add_theme_constant_override("margin_top", 8)
	cm.add_theme_constant_override("margin_bottom", 8)
	_sel_card_panel.add_child(cm)

	var cv := VBoxContainer.new()
	cv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cv.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cv.add_theme_constant_override("separation", 6)
	cm.add_child(cv)

	_sel_title_lbl = Label.new()
	_sel_title_lbl.text = "Bereit"
	_sel_title_lbl.add_theme_font_size_override("font_size", 17)
	ui_theme_provider.bind_label(_sel_title_lbl, UiThemeProviderScript.ROLE_OVERLAY_SUBHEADING)
	_sel_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	cv.add_child(_sel_title_lbl)

	_sel_portrait_row = HBoxContainer.new()
	_sel_portrait_row.add_theme_constant_override("separation", 10)
	_sel_portrait_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cv.add_child(_sel_portrait_row)

	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(68, 68)
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	frame.add_theme_stylebox_override("panel", _make_card_style(Color(0.04, 0.035, 0.03, 0.98), Color(0.76, 0.58, 0.28, 1.0), 2, 4))
	_sel_portrait_row.add_child(frame)

	_sel_portrait = TextureRect.new()
	_sel_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sel_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	frame.add_child(_sel_portrait)

	var stat_col := VBoxContainer.new()
	stat_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stat_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stat_col.alignment = BoxContainer.ALIGNMENT_CENTER
	stat_col.add_theme_constant_override("separation", 6)
	_sel_portrait_row.add_child(stat_col)

	var hp_wrap := Control.new()
	hp_wrap.custom_minimum_size = Vector2(0, 20)
	hp_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stat_col.add_child(hp_wrap)

	_sel_hp_bar = ProgressBar.new()
	_sel_hp_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sel_hp_bar.min_value = 0.0
	_sel_hp_bar.max_value = 100.0
	_sel_hp_bar.value = 100.0
	_sel_hp_bar.show_percentage = false
	_sel_hp_bar.add_theme_stylebox_override("background", _make_card_style(Color(0.28, 0.05, 0.05, 1.0), Color(0.45, 0.34, 0.18, 1.0), 1, 3))
	_sel_hp_bar.add_theme_stylebox_override("fill", _make_card_style(Color(0.16, 0.78, 0.22, 1.0), Color(0.32, 0.94, 0.38, 1.0), 0, 3))
	hp_wrap.add_child(_sel_hp_bar)

	_sel_hp_lbl = Label.new()
	_sel_hp_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sel_hp_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sel_hp_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_sel_hp_lbl.add_theme_font_size_override("font_size", 13)
	ui_theme_provider.bind_label(_sel_hp_lbl, UiThemeProviderScript.ROLE_HEALTH_VALUE)
	_sel_hp_lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
	_sel_hp_lbl.add_theme_constant_override("outline_size", 3)
	hp_wrap.add_child(_sel_hp_lbl)

	# Modern wrapping icon-stat pill grid (Attack, Armor, Shield, Attack Speed, Range, Move Speed, Carry, Passengers)
	_sel_icons_row = HFlowContainer.new()
	_sel_icons_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sel_icons_row.add_theme_constant_override("h_separation", 8)
	_sel_icons_row.add_theme_constant_override("v_separation", 3)
	stat_col.add_child(_sel_icons_row)

	_sel_stats_lbl = Label.new()
	_sel_stats_lbl.text = ""
	_sel_stats_lbl.visible = false
	_sel_stats_lbl.add_theme_font_size_override("font_size", 13)
	ui_theme_provider.bind_label(_sel_stats_lbl, UiThemeProviderScript.ROLE_OVERLAY_PRIMARY)
	_sel_stats_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	stat_col.add_child(_sel_stats_lbl)

	# Move scene's selection_label & hint_label inside the framed card for idle state only
	if views.selection_label != null and views.selection_label.get_parent() == views.left_info:
		views.left_info.remove_child(views.selection_label)
		cv.add_child(views.selection_label)
		ui_theme_provider.bind_label(views.selection_label, UiThemeProviderScript.ROLE_OVERLAY_HEADING)
		views.selection_label.visible = false
	if views.hint_label != null and views.hint_label.get_parent() == views.left_info:
		views.left_info.remove_child(views.hint_label)
		cv.add_child(views.hint_label)
		ui_theme_provider.bind_label(views.hint_label, UiThemeProviderScript.ROLE_OVERLAY_SECONDARY)
		views.hint_label.add_theme_font_size_override("font_size", 13)


func _add_sel_stat_pill(icon_key: String, val_text: String, tip: String = "") -> void:
	if _sel_icons_row == null:
		return
	var pill := HBoxContainer.new()
	pill.add_theme_constant_override("separation", 4)
	if not tip.is_empty():
		pill.tooltip_text = tip
	var tex = peers.action_panel._resolve_hud_icon(icon_key) if not icon_key.is_empty() else null
	if tex != null:
		var tr := TextureRect.new()
		var isz := roundf(19.0 * peers.theme_ui._effective_hud_zoom())
		tr.custom_minimum_size = Vector2(isz, isz)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.texture = tex
		pill.add_child(tr)
	var lbl := Label.new()
	lbl.text = val_text
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", int(round(12.5 * peers.theme_ui._effective_hud_zoom())))
	ui_theme_provider.bind_label(lbl, UiThemeProviderScript.ROLE_HUD_ON_DARK)
	pill.add_child(lbl)
	_sel_icons_row.add_child(pill)


func _clear_sel_stat_pills() -> void:
	if _sel_icons_row == null:
		return
	for ch in _sel_icons_row.get_children():
		_sel_icons_row.remove_child(ch)
		ch.queue_free()


func _set_sel_stat_pills(pills: Array) -> void:
	var sig_parts: PackedStringArray = PackedStringArray()
	for p in pills:
		sig_parts.append("%s=%s" % [str(p[0]), str(p[1])])
	var sig := "|".join(sig_parts) + ("@%.2f" % peers.theme_ui._effective_hud_zoom())
	if sig == _last_sel_pills_sig and _sel_icons_row != null and _sel_icons_row.get_child_count() == pills.size():
		return
	_last_sel_pills_sig = sig
	_clear_sel_stat_pills()
	for p in pills:
		_add_sel_stat_pill(str(p[0]), str(p[1]), str(p[2]) if p.size() > 2 else "")


func _carry_kind_to_icon(ckind: String) -> String:
	match ckind:
		"Wood": return "res_wood"
		"Food", "Berries", "Meat", "Fish": return "res_food"
		"Gold": return "res_gold"
		"Stone": return "res_stone"
		_: return "res_food"


func _unit_german_name(ukind: String) -> String:
	match ukind:
		"Villager": return "Dorfbewohner"
		"Clubman": return "Keulenträger"
		"Axeman": return "Axtkämpfer"
		"Bowman": return "Bogenschütze"
		"Scout": return "Späher"
		"Swordsman": return "Schwertkämpfer"
		"Cavalry": return "Kavallerie"
		"Slinger": return "Schleuderer"
		"Hoplite": return "Hoplit"
		"Priest": return "Priester"
		"Catapult": return "Katapult"
		"Ballista": return "Ballista"
		"CompositeBowman": return "Kompositbogen"
		"Chariot": return "Streitwagen"
		"ChariotArcher": return "Streitwagen-Bog."
		"HorseArcher": return "Beritt. Bogensch."
		"WarElephant": return "Kriegselefant"
		"FishingBoat": return "Fischerboot"
		"TradeBoat": return "Handelsboot"
		"WarGalley": return "Kriegsgaleere"
		"Trireme": return "Trireme"
		"TransportShip": return "Transportschiff"
		"CamelRider": return "Kamelreiter"
		"ElephantArcher": return "Elefantenbogensch."
		"CatapultTrireme": return "Katapult-Trireme"
		_: return ukind


func _refresh_selection_portrait() -> void:
	if _sel_portrait == null or _sel_portrait_row == null:
		return
	var sel_cnt = views.renderer.selected_unit_ids.size()
	if sel_cnt > 0:
		var uid = views.renderer.selected_unit_ids[0]
		for u in session.latest_snapshot.get("units", []):
			if int(u["id"]) == uid:
				_sel_portrait_row.visible = true
				if views.selection_label != null:
					views.selection_label.visible = false
				if views.hint_label != null:
					views.hint_label.visible = false
				var ukind := str(u["kind"])
				var ikey := _unit_kind_to_icon(ukind)
				_sel_portrait.texture = views.theme_loader.get_icon(ikey)
				if _sel_portrait.get_parent() is Control:
					(_sel_portrait.get_parent() as Control).visible = (_sel_portrait.texture != null)
				var hp := int(u["hp"])
				var mhp := maxi(int(u["max_hp"]), 1)
				_sel_hp_bar.max_value = float(mhp)
				_sel_hp_bar.value = float(hp)
				var hpc := UiThemeManagerScript.hp_bar_color(float(hp) / float(mhp), peers.settings._colorblind_mode)
				_sel_hp_bar.add_theme_stylebox_override("fill", _make_card_style(hpc, hpc.lightened(0.18), 0, 3))
				if _sel_hp_lbl != null:
					_sel_hp_lbl.text = "%d / %d" % [hp, mhp]
				var title_txt := str(u.get("display_name", ""))
				if title_txt.is_empty():
					title_txt = _unit_german_name(ukind)
				if ukind == "Villager":
					var rlbl := _villager_role_label(str(u.get("villager_role", "Default")))
					if rlbl != "Bewohner":
						title_txt = rlbl
				if sel_cnt > 1:
					title_txt += "  (×%d)" % sel_cnt
				if _sel_title_lbl != null:
					_sel_title_lbl.text = title_txt
				var pills: Array = []
				if u.get("carrying") != null and int(u.get("carry_amount", 0)) > 0:
					var ck := str(u["carrying"])
					pills.append([_carry_kind_to_icon(ck), str(int(u["carry_amount"])), "Getragene Rohstoffe: %s" % ck])
				var u_atk := int(u.get("attack", 0))
				var u_arm := int(u.get("armor", 0))
				var u_rarm := int(u.get("ranged_armor", 0))
				var u_rel := int(u.get("reload_ms", 0))
				var u_rng := int(u.get("range_milli", 0))
				var u_spd := int(u.get("speed_milli", 0))
				var is_civilian := ukind in ["Villager", "FishingBoat", "TradeBoat", "TransportShip"]
				if u_atk > 0:
					pills.append(["stat_attack", str(u_atk), "Angriffskraft"])
				if u_arm > 0 or not is_civilian:
					pills.append(["stat_armor", str(u_arm), "Abwehr (Nahkampfrüstung)"])
				if u_rarm > 0 or not is_civilian:
					pills.append(["stat_shield", str(u_rarm), "Schild (Fernkampfrüstung)"])
				if u_atk > 0 and u_rel > 0:
					pills.append(["stat_time", "%ss" % peers.tooltips._fmt_de_num(float(u_rel) / 1000.0), "Schlagfolge (Angriffsintervall)"])
				if u_rng > 1500:
					pills.append(["stat_range", peers.tooltips._fmt_de_num(float(u_rng) / 1000.0), "Reichweite (Felder)"])
				if u_spd > 0:
					pills.append(["stat_speed", peers.tooltips._fmt_de_num(float(u_spd) / 1000.0), "Bewegungstempo (Felder/s)"])
				if ukind == "Priest":
					var faith_pct := clampi(int(u.get("faith", 1000)) / 10, 0, 100)
					pills.append(["unit_priest", "%d%%" % faith_pct, "Glaube (Bekehrungskraft)"])
				if ukind == "TransportShip":
					var me_d = session.local_player_dict()
					var my_t: Array = me_d.get("techs", [])
					var t_cap := 10 if my_t.has("HeavyTransport") else 5
					pills.append(["res_pop", "%d/%d" % [int(u.get("passengers", 0)), t_cap], "Passagiere an Bord"])
				elif ukind == "TradeBoat":
					var tr_r := str(u.get("trade_resource", "Wood"))
					var tr_icon := "res_food" if tr_r == "Food" else ("res_stone" if tr_r == "Stone" else "res_wood")
					var tr_de := "Nahrung" if tr_r == "Food" else ("Stein" if tr_r == "Stone" else "Holz")
					pills.append([tr_icon, tr_de, "Ausgewählte Handelsfracht (20 Einheiten)"])
					var tg := int(u.get("trade_gold", 0))
					if tg > 0:
						pills.append(["res_gold", "+%d" % tg, "Gold an Bord für Heimathafen"])
				if sel_cnt > 1:
					pills.append(["res_pop", "×%d" % sel_cnt, "Ausgewählte Einheiten"])
				_set_sel_stat_pills(pills)
				return
		for a in session.latest_snapshot.get("artifacts", []):
			if int(a["id"]) == uid:
				_sel_portrait_row.visible = true
				if views.selection_label != null:
					views.selection_label.visible = false
				if views.hint_label != null:
					views.hint_label.visible = false
				_sel_portrait.texture = views.theme_loader.get_icon("res_artifact")
				if _sel_portrait.get_parent() is Control:
					(_sel_portrait.get_parent() as Control).visible = (_sel_portrait.texture != null)
				_sel_hp_bar.max_value = 100.0
				_sel_hp_bar.value = 100.0
				if _sel_hp_lbl != null:
					_sel_hp_lbl.text = "∞"
				if _sel_title_lbl != null:
					_sel_title_lbl.text = "Antikes Artefakt"
				_set_sel_stat_pills([["res_artifact", "Steuerbar", "Auf Rädern — Rechtsklick zum Bewegen oder Verschiffen"]])
				return
	elif views.renderer.selected_building_id >= 0:
		for b in session.latest_snapshot.get("buildings", []):
			if int(b["id"]) == views.renderer.selected_building_id:
				_sel_portrait_row.visible = true
				if views.selection_label != null:
					views.selection_label.visible = false
				if views.hint_label != null:
					views.hint_label.visible = false
				_sel_portrait.texture = peers.action_panel._resolve_hud_icon(_building_kind_to_icon(str(b["kind"])), int(b.get("owner", -1)))
				if _sel_portrait.get_parent() is Control:
					(_sel_portrait.get_parent() as Control).visible = (_sel_portrait.texture != null)
				var hp := int(b["hp"])
				var mhp := maxi(int(b["max_hp"]), 1)
				_sel_hp_bar.max_value = float(mhp)
				_sel_hp_bar.value = float(hp)
				var hpc := UiThemeManagerScript.hp_bar_color(float(hp) / float(mhp), peers.settings._colorblind_mode)
				_sel_hp_bar.add_theme_stylebox_override("fill", _make_card_style(hpc, hpc.lightened(0.18), 0, 3))
				if _sel_hp_lbl != null:
					_sel_hp_lbl.text = "%d / %d" % [hp, mhp]
				if _sel_title_lbl != null:
					_sel_title_lbl.text = peers.action_panel._building_german_name(str(b["kind"]))
				var bpills: Array = []
				if b.get("research") is Dictionary and int(b.owner) == session.bridge.get_local_player_id():
					var order: Dictionary = b.research
					bpills.append(["stat_time", peers.action_panel._progress_text(order), "Forschungsfortschritt und verbleibende Spielzeit"])
					for tile in views.action_grid.get_children():
						if tile.get_meta("cancel", false) and not tile.is_queued_for_deletion():
							var row: Dictionary = tile.get_meta("production")
							_sel_title_lbl.text = str(row.name)
							break
				var bpct := int(b.get("build_percent", 100))
				if bpct < 100:
					bpills.append(["bldg_house", "%d%%" % bpct, "Baufortschritt"])
				var qlen := int(b.get("queue_len", 0))
				if qlen > 0:
					var tpct := int(b.get("train_percent", 0))
					bpills.append(["res_pop", "%d (%d%%)" % [qlen, tpct], "Ausbildungswarteschlange"])
				_set_sel_stat_pills(bpills)
				return
	_set_sel_stat_pills([])
	_sel_portrait_row.visible = false
	if _sel_title_lbl != null:
		_sel_title_lbl.text = "Bereit"
	if views.selection_label != null:
		views.selection_label.visible = false
	if views.hint_label != null:
		views.hint_label.visible = true
		views.hint_label.text = "Einheit oder Gebäude anklicken" if not session.is_touch_ui else "Tippe Einheit oder Gebäude"


func _villager_role_label(role_name: String) -> String:
	match role_name:
		"Builder": return "Baumeister"
		"Lumberjack": return "Holzfäller"
		"Miner": return "Bergarbeiter"
		"Forager": return "Sammler"
		"Hunter": return "Jäger"
		"Butcher": return "Schlachter"
		"Farmer": return "Bauer"
		_: return "Bewohner"


func _unit_kind_to_icon(ukind: String) -> String:
	match ukind:
		"Villager": return "unit_villager"
		"Clubman": return "unit_clubman"
		"Axeman": return "unit_axeman"
		"Bowman": return "unit_bowman"
		"Scout": return "unit_scout"
		"Swordsman": return "unit_swordsman"
		"Cavalry": return "unit_cavalry"
		"Slinger": return "unit_slinger"
		"Hoplite": return "unit_hoplite"
		"Priest": return "unit_priest"
		"Catapult": return "unit_catapult"
		"Ballista": return "unit_ballista"
		"CompositeBowman": return "unit_composite_bowman"
		"Chariot": return "unit_chariot"
		"ChariotArcher": return "unit_chariot_archer"
		"HorseArcher": return "unit_horse_archer"
		"WarElephant": return "unit_war_elephant"
		"FishingBoat": return "unit_fishing_boat"
		"TradeBoat": return "unit_trade_boat"
		"WarGalley": return "unit_war_galley"
		"Trireme": return "unit_trireme"
		"TransportShip": return "unit_transport_ship"
		"CamelRider": return "unit_cavalry"
		"ElephantArcher": return "unit_war_elephant"
		"CatapultTrireme": return "unit_trireme"
		"BigDaddy": return "unit_bigdaddy"
		"PhotonMan": return "unit_photon_man"
		"NukeTrooper": return "unit_nuke_trooper"
		"BigMomma": return "unit_big_momma"
		"Stormbilly": return "unit_stormbilly"
		"Pow": return "unit_pow"
		"SaintFrancis": return "unit_saint_francis"
		"DragonBird": return "unit_dragon_bird"
		"LaserBear": return "unit_laser_bear"
		_: return "unit_villager"


func _building_kind_to_icon(bkind: String) -> String:
	match bkind:
		"TownCenter": return "bldg_town_center"
		"House": return "bldg_house"
		"Granary": return "bldg_granary"
		"StoragePit": return "bldg_storage_pit"
		"Barracks": return "bldg_barracks"
		"ArcheryRange": return "bldg_archery_range"
		"Stable": return "bldg_stable"
		"WatchTower": return "bldg_watch_tower"
		"Market": return "bldg_market"
		"Farm": return "bldg_farm"
		"StoneWall": return "bldg_stone_wall"
		"Temple": return "bldg_temple"
		"Academy": return "bldg_academy"
		"SiegeWorkshop": return "bldg_siege_workshop"
		"GovernmentCenter": return "bldg_government_center"
		"Wonder": return "bldg_wonder"
		"Dock": return "bldg_dock"
		_: return "bldg_town_center"


func _current_orig_hud_style_index() -> int:
	var me = session.local_player_dict()
	var civ_s := str(me.get("civ", "Egyptian")) if not me.is_empty() else "Egyptian"
	return views.theme_loader.resolve_original_hud_style_index(civ_s)


func _ensure_orig_hud_slices(style_idx: int = -1) -> void:
	var si := _current_orig_hud_style_index() if style_idx < 0 else clampi(style_idx, 0, 3)
	var want_hd = views.theme_loader.is_original_hd()
	if _orig_hud_slices_built and _orig_hud_slices_style == si and _orig_hud_slices_hd == want_hd:
		return
	_orig_top_clean_tex = null
	_orig_bot_left_tex = null
	_orig_bot_mid_tex = null
	_orig_bot_right_tex = null
	if want_hd:
		var hd_top = views.theme_loader.get_hud_hd_slice("top", si)
		var hd_left = views.theme_loader.get_hud_hd_slice("left", si)
		var hd_mid = views.theme_loader.get_hud_hd_slice("mid", si)
		var hd_right = views.theme_loader.get_hud_hd_slice("right", si)
		if hd_top is ImageTexture: _orig_top_clean_tex = hd_top
		if hd_left is ImageTexture: _orig_bot_left_tex = hd_left
		if hd_mid is ImageTexture: _orig_bot_mid_tex = hd_mid
		if hd_right is ImageTexture: _orig_bot_right_tex = hd_right
	var top_tex = views.theme_loader.get_hud_style_texture("top", si)
	var bot_tex = views.theme_loader.get_hud_style_texture("bottom", si)
	if top_tex == null and bot_tex == null and _orig_bot_mid_tex == null:
		return
	_orig_hud_slices_built = true
	_orig_hud_slices_style = si
	_orig_hud_slices_hd = want_hd
	if _orig_top_clean_tex == null and top_tex != null:
		var timg = top_tex.get_image()
		if timg != null and timg.get_width() >= 512:
			# Right 768px (x=256..1024) of hud_top_s0..s3.png is 100% pure border texture with ZERO baked-in icons!
			var sx := mini(256, timg.get_width() - 256)
			var sw = timg.get_width() - sx
			var clean_top = timg.get_region(Rect2i(sx, 0, sw, timg.get_height()))
			_orig_top_clean_tex = ImageTexture.create_from_image(clean_top)
	if bot_tex != null and (_orig_bot_left_tex == null or _orig_bot_mid_tex == null or _orig_bot_right_tex == null):
		var bimg = bot_tex.get_image()
		if bimg != null and bimg.get_width() >= 1024 and bimg.get_height() >= 126:
			var bh = bimg.get_height()
			if _orig_bot_left_tex == null:
				var left_img = bimg.get_region(Rect2i(0, 0, 136, bh))
				_orig_bot_left_tex = ImageTexture.create_from_image(left_img)
			if _orig_bot_mid_tex == null:
				var mid_img = bimg.get_region(Rect2i(136, 0, 648, bh))
				_orig_bot_mid_tex = ImageTexture.create_from_image(mid_img)
			if _orig_bot_right_tex == null:
				var right_img = bimg.get_region(Rect2i(784, 0, 240, bh))
				if right_img.get_format() != Image.FORMAT_RGBA8:
					right_img.convert(Image.FORMAT_RGBA8)
				var dark_backing := Color(0.02, 0.02, 0.03, 1.0)
				for py in range(right_img.get_height()):
					for px in range(right_img.get_width()):
						var c = right_img.get_pixel(px, py)
						if c.r > 0.55 and c.b > 0.55 and c.g < 0.35:
							right_img.set_pixel(px, py, dark_backing)
				_orig_bot_right_tex = ImageTexture.create_from_image(right_img)


func _ensure_bottom_hud_segments() -> void:
	if views.bottom_bar == null or views.left_info == null or views.action_scroll == null or views.minimap == null:
		return
	var hbox := views.bottom_bar.get_node_or_null("HBox") as HBoxContainer
	if hbox == null:
		return
	if _bot_mid_orig_bg == null:
		# Uniform aspect-preserving 1997 Pharaoh relief background (tiles horizontally using the EXACT same
		# uniform scale factor s = height / 126.0 as the Minimap so Pharaohs never stretch/squash!)
		_bot_mid_orig_bg = Control.new()
		_bot_mid_orig_bg.name = "BotMidOrigBg"
		_bot_mid_orig_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		_bot_mid_orig_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bot_mid_orig_bg.clip_contents = true
		_bot_mid_orig_bg.visible = false
		_bot_mid_orig_bg.draw.connect(_draw_bot_mid_orig_bg)
		views.bottom_bar.add_child(_bot_mid_orig_bg)
		views.bottom_bar.move_child(_bot_mid_orig_bg, 0)
		views.bottom_bar.resized.connect(func() -> void:
			if _bot_mid_orig_bg != null:
				_bot_mid_orig_bg.queue_redraw()
		)
	if _bot_left_orig_wrap == null:
		_bot_left_orig_wrap = PanelContainer.new()
		_bot_left_orig_wrap.name = "LeftOrigWrap"
		_bot_left_orig_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var l_idx = views.left_info.get_index()
		hbox.remove_child(views.left_info)
		views.left_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		views.left_info.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_bot_left_orig_wrap.add_child(views.left_info)
		hbox.add_child(_bot_left_orig_wrap)
		hbox.move_child(_bot_left_orig_wrap, l_idx)
	if _bot_mid_margin == null:
		_bot_mid_margin = MarginContainer.new()
		_bot_mid_margin.name = "MidActionMargin"
		_bot_mid_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_bot_mid_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var a_idx = views.action_scroll.get_index()
		hbox.remove_child(views.action_scroll)
		views.action_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		views.action_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		views.action_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		views.action_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		views.action_scroll.custom_minimum_size = Vector2(120.0, 0.0)
		_bot_mid_margin.add_child(views.action_scroll)
		hbox.add_child(_bot_mid_margin)
		hbox.move_child(_bot_mid_margin, a_idx)
	if _minimap_orig_frame == null:
		_minimap_orig_frame = Control.new()
		_minimap_orig_frame.name = "MinimapOrigFrame"
		_minimap_orig_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_minimap_orig_frame.clip_contents = true
		var m_idx = views.minimap.get_index()
		hbox.remove_child(views.minimap)
		_minimap_orig_bg = TextureRect.new()
		_minimap_orig_bg.name = "MinimapOrigBg"
		_minimap_orig_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		_minimap_orig_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_minimap_orig_bg.stretch_mode = TextureRect.STRETCH_SCALE
		_minimap_orig_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_minimap_orig_bg.visible = false
		_minimap_orig_frame.add_child(_minimap_orig_bg)
		_minimap_orig_frame.add_child(views.minimap)
		# Scoreboard Toggle Button tucked right at bottom-left of the Minimap frame (click = pin, hover = 4s afterglow!)
		_score_toggle_btn = Button.new()
		_score_toggle_btn.name = "ScoreToggleBtn"
		_score_toggle_btn.text = "★"
		_score_toggle_btn.tooltip_text = "Punktzahl aller Spieler ein-/ausblenden (Hovern = Vorschau)"
		_score_toggle_btn.anchor_left = 0.0
		_score_toggle_btn.anchor_right = 0.0
		_score_toggle_btn.anchor_top = 1.0
		_score_toggle_btn.anchor_bottom = 1.0
		_score_toggle_btn.offset_left = 6.0
		_score_toggle_btn.offset_right = 38.0
		_score_toggle_btn.offset_top = -36.0
		_score_toggle_btn.offset_bottom = -6.0
		_score_toggle_btn.pressed.connect(func() -> void:
			_score_pinned = not _score_pinned
			views.audio_mgr.play_sfx("UiClick")
			_update_score_overlay()
		)
		_score_toggle_btn.mouse_entered.connect(func() -> void:
			_score_hovering = true
			_score_hover_until_ms = Time.get_ticks_msec() + 4000
			_update_score_overlay()
		)
		_score_toggle_btn.mouse_exited.connect(func() -> void:
			_score_hovering = false
			_score_hover_until_ms = Time.get_ticks_msec() + 4000
		)
		_minimap_orig_frame.add_child(_score_toggle_btn)
		hbox.add_child(_minimap_orig_frame)
		hbox.move_child(_minimap_orig_frame, m_idx)


func _draw_bot_mid_orig_bg() -> void:
	if _bot_mid_orig_bg == null or _orig_bot_mid_tex == null:
		return
	var sz := _bot_mid_orig_bg.size
	if sz.x <= 1.0 or sz.y <= 1.0:
		return
	# Exact uniform aspect-preserving scale factor shared identically with Minimap (s = bot_h / 126.0)!
	var src_w := float(_orig_bot_mid_tex.get_width())
	var src_h := maxf(float(_orig_bot_mid_tex.get_height()), 1.0)
	var s := sz.y / src_h
	var tile_w := src_w * s
	var tile_h := sz.y
	var start_x := _bot_left_orig_wrap.size.x if (_bot_left_orig_wrap != null and _bot_left_orig_wrap.size.x > 1.0) else 0.0
	var mod := Color(1.10, 1.07, 1.02, 1.0)
	# Cover any narrow gap on the far left just in case
	var x := start_x
	while x > 0.0:
		x -= tile_w
	while x < sz.x:
		_bot_mid_orig_bg.draw_texture_rect(_orig_bot_mid_tex, Rect2(x, 0.0, tile_w, tile_h), false, mod)
		x += tile_w


func _apply_hud_theme_styling() -> void:
	var orig = views.theme_loader.is_sandstone_hud()
	_ensure_bottom_hud_segments()
	if views.minimap != null:
		views.minimap.is_original_theme = orig
	if _top_bar_tex == null and views.top_bar_bg != null:
		_top_bar_tex = Panel.new()
		_top_bar_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
		_top_bar_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		views.top_bar_bg.add_child(_top_bar_tex)
	var hbox := views.bottom_bar.get_node_or_null("HBox") as HBoxContainer if views.bottom_bar != null else null
	var hud_si := _current_orig_hud_style_index() if orig else -1
	light_hud_surface = hud_si in [0, 1]  # Sandstone and marble, unlike dark stone and wood.
	var ink_role := UiThemeProviderScript.ROLE_HUD_ON_LIGHT if light_hud_surface else UiThemeProviderScript.ROLE_HUD_ON_DARK
	if orig:
		var is_dark_orig := not light_hud_surface
		_ensure_orig_hud_slices(hud_si)
		var top_tex: Texture2D = _orig_top_clean_tex if _orig_top_clean_tex != null else views.theme_loader.get_hud_style_texture("top", hud_si)
		var btn_tex = views.theme_loader.get_hud_style_texture("btn", hud_si)
		var btn_p_tex = views.theme_loader.get_hud_style_texture("btn_pressed", hud_si)
		var tex_mod := Color(1.06, 1.05, 1.03, 1.0) if hud_si == 1 else (Color(1.08, 1.06, 1.04, 1.0) if is_dark_orig else Color(1.10, 1.07, 1.02, 1.0))
		if _top_bar_tex != null:
			if top_tex != null:
				# Pure cropped 1997 strip: tile horizontally, stretch vertically -> ZERO stripe lines & ZERO ghost icons!
				var top_sb := StyleBoxTexture.new()
				top_sb.texture = top_tex
				var top_m := 12.0 if top_tex.get_height() >= 60 else 3.0
				top_sb.texture_margin_top = top_m
				top_sb.texture_margin_bottom = top_m
				top_sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
				top_sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
				top_sb.modulate_color = tex_mod
				_top_bar_tex.add_theme_stylebox_override("panel", top_sb)
			_top_bar_tex.visible = (top_tex != null)
		views.top_bar_bg.color = Color(0.22, 0.21, 0.20, 0.99) if hud_si == 2 else (Color(0.42, 0.30, 0.16, 0.99) if hud_si == 3 else (Color(0.80, 0.81, 0.82, 0.99) if hud_si == 1 else Color(0.88, 0.79, 0.62, 0.99)))
		if hbox != null:
			hbox.add_theme_constant_override("separation", 0)
		if _orig_bot_mid_tex != null and _bot_mid_orig_bg != null:
			var empty_bot := StyleBoxEmpty.new()
			views.bottom_bar.add_theme_stylebox_override("panel", empty_bot)
			_bot_mid_orig_bg.visible = true
			_bot_mid_orig_bg.queue_redraw()
		elif _orig_bot_mid_tex != null:
			var bot_sb := StyleBoxTexture.new()
			bot_sb.texture = _orig_bot_mid_tex
			bot_sb.modulate_color = tex_mod
			bot_sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
			bot_sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
			views.bottom_bar.add_theme_stylebox_override("panel", bot_sb)
		else:
			if _bot_mid_orig_bg != null:
				_bot_mid_orig_bg.visible = false
			views.bottom_bar.add_theme_stylebox_override("panel", _make_card_style(Color(0.88, 0.79, 0.62, 0.99), Color(0.42, 0.30, 0.14, 1.0), 3, 2))
		# TopBar 4-zone visual separation matching active 1997 culture/age palette!
		var z_bg_col := Color(0.14, 0.14, 0.15, 0.72) if hud_si == 2 else (Color(0.24, 0.16, 0.09, 0.68) if hud_si == 3 else (Color(0.76, 0.77, 0.79, 0.62) if hud_si == 1 else Color(0.84, 0.74, 0.54, 0.62)))
		var z_bd_col := Color(0.54, 0.46, 0.34, 0.90) if is_dark_orig else (Color(0.32, 0.34, 0.38, 0.90) if hud_si == 1 else Color(0.42, 0.29, 0.13, 0.90))
		var z_sb_sand := UiThemeManagerScript.make_flat(z_bg_col, z_bd_col, 1, 9, 2, 3)
		for zp in [_top_zone_res, _top_zone_age, _top_zone_clock]:
			if zp != null:
				zp.add_theme_stylebox_override("panel", z_sb_sand)
		if _top_btns_sep != null:
			_top_btns_sep.color = z_bd_col
		# Segment 1: Authentic 1997 carved left selection frame wrapping _sel_card_panel pixel-exact inside the recess!
		if _bot_left_orig_wrap != null:
			if _orig_bot_left_tex != null:
				var lsb := StyleBoxTexture.new()
				lsb.texture = _orig_bot_left_tex
				lsb.modulate_color = tex_mod
				var lm_scale := 4.0 if _orig_bot_left_tex.get_width() >= 400 else 1.0
				lsb.texture_margin_left = 8.0 * lm_scale
				lsb.texture_margin_right = 8.0 * lm_scale
				lsb.texture_margin_top = 9.0 * lm_scale
				lsb.texture_margin_bottom = 9.0 * lm_scale
				lsb.content_margin_left = 7.0
				lsb.content_margin_right = 6.0
				lsb.content_margin_top = 8.0
				lsb.content_margin_bottom = 7.0
				_bot_left_orig_wrap.add_theme_stylebox_override("panel", lsb)
			else:
				_bot_left_orig_wrap.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		if _sel_card_panel != null:
			# Recessed dark obsidian card sitting flush inside the carved 1997 stone bevels (zero double border!)
			var inset_sb := StyleBoxFlat.new()
			inset_sb.bg_color = Color(0.045, 0.04, 0.035, 0.97)
			inset_sb.set_border_width_all(0)
			inset_sb.set_corner_radius_all(0)
			_sel_card_panel.add_theme_stylebox_override("panel", inset_sb)
		# Segment 3: Authentic 1997 right minimap housing (240x126 aspect locked, cutout anchored at exact 12..231, 7..116!)
		if _minimap_orig_bg != null:
			_minimap_orig_bg.texture = _orig_bot_right_tex
			_minimap_orig_bg.modulate = tex_mod
			_minimap_orig_bg.visible = (_orig_bot_right_tex != null)
		if views.minimap != null:
			if _orig_bot_right_tex != null:
				views.minimap.anchor_left = 12.0 / 240.0
				views.minimap.anchor_right = 231.0 / 240.0
				views.minimap.anchor_top = 7.0 / 126.0
				views.minimap.anchor_bottom = 116.0 / 126.0
				views.minimap.offset_left = 0.0
				views.minimap.offset_right = 0.0
				views.minimap.offset_top = 0.0
				views.minimap.offset_bottom = 0.0
			else:
				views.minimap.set_anchors_preset(Control.PRESET_FULL_RECT)
			views.minimap.queue_redraw()
		var button_ink := ui_theme_provider.color(ink_role if btn_tex != null else UiThemeProviderScript.ROLE_HUD_ON_LIGHT)
		var orig_shd_col := Color(0.0, 0.0, 0.0, 0.92) if is_dark_orig else Color(1.0, 0.97, 0.86, 0.90)
		var orig_out_col := Color(0.04, 0.03, 0.02, 0.90) if is_dark_orig else Color(0.97, 0.92, 0.79, 0.88)
		for k in _res_val_labels:
			var rlbl := _res_val_labels[k] as Label
			ui_theme_provider.bind_label(rlbl, ink_role)
			rlbl.add_theme_color_override("font_shadow_color", orig_shd_col)
			rlbl.add_theme_color_override("font_outline_color", orig_out_col)
			rlbl.add_theme_constant_override("outline_size", 2)
			rlbl.add_theme_constant_override("shadow_offset_x", 1)
			rlbl.add_theme_constant_override("shadow_offset_y", 1)
		views.selection_label.add_theme_constant_override("outline_size", 0)
		views.hint_label.add_theme_constant_override("outline_size", 0)
		if _sel_stats_lbl != null:
			_sel_stats_lbl.add_theme_constant_override("outline_size", 0)
		for b in [views.idle_btn, views.speed_btn, views.pause_btn, _autofarm_btn, views.tech_btn, views.diplo_btn, views.theme_btn, _theme_drop_btn, views.music_btn, views.new_game_btn, views.mp_toggle_btn, _settings_btn]:
			if b != null and not session.is_touch_ui:
				UiThemeManagerScript.clear_stale_control_overrides(b)
				var hpad := 7 if b == _theme_drop_btn else 11
				if btn_tex != null:
					# Authentic 1997 design: hover keeps identical brightness & expands uniformly by +3px on ALL 4 sides!
					var bm := 16 if btn_tex.get_height() >= 60 else 4
					var st_n := UiThemeManagerScript.make_tex(btn_tex, tex_mod, bm, hpad, 3, 0.0)
					var st_h := UiThemeManagerScript.make_tex(btn_tex, tex_mod, bm, hpad, 3, UiThemeManagerScript.HOVER_EXPAND_PX)
					var st_p := UiThemeManagerScript.make_tex(btn_p_tex if btn_p_tex != null else btn_tex, Color(0.92, 0.88, 0.82, 1.0), bm, hpad, 3, 0.0)
					b.add_theme_stylebox_override("normal", st_n)
					b.add_theme_stylebox_override("hover", st_h)
					b.add_theme_stylebox_override("focus", st_n)
					b.add_theme_stylebox_override("pressed", st_p)
				else:
					var st_f := UiThemeManagerScript.make_flat(Color(0.88, 0.79, 0.60, 0.99), Color(0.38, 0.26, 0.12, 1.0), 2, hpad, 3, 3, 0.0)
					var st_fh := UiThemeManagerScript.make_flat(Color(0.88, 0.79, 0.60, 0.99), Color(0.38, 0.26, 0.12, 1.0), 2, hpad, 3, 3, UiThemeManagerScript.HOVER_EXPAND_PX)
					var st_fp := UiThemeManagerScript.make_flat(Color(0.76, 0.66, 0.48, 1.0), Color(0.28, 0.18, 0.08, 1.0), 2, hpad, 3, 3, 0.0)
					b.add_theme_stylebox_override("normal", st_f)
					b.add_theme_stylebox_override("hover", st_fh)
					b.add_theme_stylebox_override("focus", st_f)
					b.add_theme_stylebox_override("pressed", st_fp)
				# The grain can be brighter than the glyphs even on a dark wood button.
				b.add_theme_constant_override("outline_size", 3 if is_dark_orig and btn_tex != null else 0)
				b.add_theme_color_override("font_outline_color", orig_out_col)
				b.add_theme_color_override("font_color", button_ink)
				b.add_theme_color_override("font_hover_color", button_ink)
				b.add_theme_color_override("font_pressed_color", button_ink)
				b.add_theme_color_override("font_focus_color", button_ink)
		if views.hover_panel != null and views.hover_label != null:
			views.hover_panel.add_theme_stylebox_override("panel", peers.theme_ui._make_button_style(Color(0.14, 0.13, 0.12, 0.97) if is_dark_orig else Color(0.93, 0.87, 0.72, 0.98), z_bd_col, 2, 8, 5))
			ui_theme_provider.bind_label(views.hover_label, ink_role)
	else:
		# Sleek dark ancient bronze-gold palette for 0 A.D. / Enhanced HQ / Classic Pixel (strictly zero 1997 leftovers!)
		if _top_bar_tex != null:
			_top_bar_tex.visible = false
		if _bot_mid_orig_bg != null:
			_bot_mid_orig_bg.visible = false
		views.top_bar_bg.color = Color(0.09, 0.075, 0.06, 0.96)
		var z_sb_dk := UiThemeManagerScript.make_flat(Color(0.14, 0.115, 0.085, 0.92), Color(0.58, 0.46, 0.24, 0.85), 1, 9, 2, 4)
		for zp in [_top_zone_res, _top_zone_age, _top_zone_clock]:
			if zp != null:
				zp.add_theme_stylebox_override("panel", z_sb_dk)
		if _top_btns_sep != null:
			_top_btns_sep.color = Color(0.68, 0.54, 0.28, 0.75)
		if hbox != null:
			hbox.add_theme_constant_override("separation", 10)
		views.bottom_bar.add_theme_stylebox_override("panel", peers.theme_ui._make_button_style(Color(0.09, 0.075, 0.06, 0.96), Color(0.76, 0.60, 0.30, 1.0), 2, 10, 8))
		if _bot_left_orig_wrap != null:
			_bot_left_orig_wrap.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		if _sel_card_panel != null:
			_sel_card_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.065, 0.05, 0.95), Color(0.62, 0.46, 0.24, 1.0), 2, 5))
		if _minimap_orig_bg != null:
			_minimap_orig_bg.visible = false
		if views.minimap != null:
			views.minimap.set_anchors_preset(Control.PRESET_FULL_RECT)
			views.minimap.queue_redraw()
		for k in _res_val_labels:
			var rlbl := _res_val_labels[k] as Label
			ui_theme_provider.bind_label(rlbl, ink_role)
			rlbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.80))
			rlbl.add_theme_constant_override("outline_size", 0)
		views.selection_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.80))
		views.selection_label.add_theme_constant_override("outline_size", 0)
		views.hint_label.add_theme_constant_override("outline_size", 0)
		if _sel_stats_lbl != null:
			_sel_stats_lbl.add_theme_constant_override("outline_size", 0)
		for b in [views.idle_btn, views.speed_btn, views.pause_btn, _autofarm_btn, views.tech_btn, views.diplo_btn, views.theme_btn, _theme_drop_btn, views.music_btn, views.new_game_btn, views.mp_toggle_btn, _settings_btn]:
			if b != null and not session.is_touch_ui:
				UiThemeManagerScript.clear_stale_control_overrides(b)
				var hpad := 7 if b == _theme_drop_btn else 11
				b.remove_theme_constant_override("outline_size")
				b.remove_theme_color_override("font_outline_color")
				var dk_n := UiThemeManagerScript.make_flat(Color(0.17, 0.14, 0.10, 0.96), Color(0.70, 0.56, 0.30, 0.95), 2, hpad, 3, 4)
				var dk_h := UiThemeManagerScript.make_flat(Color(0.28, 0.22, 0.15, 0.98), Color(0.96, 0.80, 0.40, 1.0), 2, hpad, 3, 4)
				var dk_p := UiThemeManagerScript.make_flat(Color(0.36, 0.28, 0.16, 1.0), Color(1.0, 0.88, 0.48, 1.0), 2, hpad, 3, 4)
				b.add_theme_stylebox_override("normal", dk_n)
				b.add_theme_stylebox_override("hover", dk_h)
				b.add_theme_stylebox_override("focus", dk_h)
				b.add_theme_stylebox_override("pressed", dk_p)
				b.add_theme_color_override("font_color", Color(0.96, 0.93, 0.85))
				b.add_theme_color_override("font_hover_color", Color(1.0, 0.98, 0.90))
				b.add_theme_color_override("font_pressed_color", Color(1.0, 0.95, 0.78))
				b.add_theme_color_override("font_focus_color", Color(0.96, 0.93, 0.85))
		if views.hover_panel != null and views.hover_label != null:
			views.hover_panel.add_theme_stylebox_override("panel", peers.theme_ui._make_button_style(Color(0.10, 0.09, 0.07, 0.95), Color(0.76, 0.62, 0.32, 0.95), 2, 8, 5))
			ui_theme_provider.bind_label(views.hover_label, ink_role)
	if session.is_touch_ui:
		var stone_tex = views.theme_loader.get_hud_texture("hud_btn_1997") if orig else null
		for b in [peers.mobile_hud._mobile_base_btn, peers.mobile_hud._mobile_menu_btn, views.idle_btn, views.speed_btn, views.pause_btn]:
			if b == null:
				continue
			UiThemeManagerScript.clear_stale_control_overrides(b)
			if orig and stone_tex != null:
				var st_n := UiThemeManagerScript.make_tex(stone_tex, Color(1.10, 1.06, 0.98, 1.0), 4, 10, 6)
				b.add_theme_stylebox_override("normal", st_n)
				b.add_theme_stylebox_override("hover", st_n)
				b.add_theme_stylebox_override("pressed", st_n)
				b.add_theme_stylebox_override("focus", st_n)
				b.add_theme_color_override("font_color", Color(0.05, 0.02, 0.0))
			else:
				var dk_m := UiThemeManagerScript.make_flat(Color(0.16, 0.13, 0.10, 0.94), Color(0.72, 0.58, 0.30, 0.95), 2, 12, 8, 4)
				b.add_theme_stylebox_override("normal", dk_m)
				b.add_theme_stylebox_override("hover", dk_m)
				b.add_theme_stylebox_override("pressed", dk_m)
				b.add_theme_stylebox_override("focus", dk_m)
				b.add_theme_color_override("font_color", Color(0.96, 0.93, 0.86))
	if session.paused and views.pause_btn != null:
		views.pause_btn.add_theme_stylebox_override("normal", peers.theme_ui._make_button_style(Color(0.68, 0.44, 0.08, 0.98), Color(1.0, 0.86, 0.34, 1.0), 2, 10, 4))
		views.pause_btn.add_theme_color_override("font_color", Color(1.0, 0.98, 0.88))


func _build_debug_insights_overlay() -> void:
	_debug_panel = PanelContainer.new()
	_debug_panel.visible = false
	_debug_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_debug_panel.anchor_left = 1.0
	_debug_panel.anchor_right = 1.0
	_debug_panel.anchor_top = 0.0
	_debug_panel.anchor_bottom = 0.0
	_debug_panel.offset_left = -310.0
	_debug_panel.offset_right = -10.0
	_debug_panel.offset_top = 48.0
	_debug_panel.offset_bottom = 228.0
	_debug_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.03, 0.05, 0.07, 0.84), Color(0.32, 0.78, 0.92, 0.80), 1, 5))
	views.canvas_layer.add_child(_debug_panel)

	var m := MarginContainer.new()
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_theme_constant_override("margin_left", 10)
	m.add_theme_constant_override("margin_right", 10)
	m.add_theme_constant_override("margin_top", 6)
	m.add_theme_constant_override("margin_bottom", 6)
	_debug_panel.add_child(m)

	_debug_lbl = Label.new()
	_debug_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_debug_lbl.add_theme_font_size_override("font_size", 12)
	ui_theme_provider.bind_label(_debug_lbl, UiThemeProviderScript.ROLE_OVERLAY_INFO)
	m.add_child(_debug_lbl)


func _set_debug_overlay(enabled: bool) -> void:
	_debug_overlay_visible = enabled
	if _debug_panel != null:
		_debug_panel.visible = enabled and (session.app_screen == GameSession.AppScreen.IN_GAME)
	if peers.settings._settings_debug_btn != null:
		UiThemeManagerScript.set_toggle_state(peers.settings._settings_debug_btn, enabled)


func _update_debug_insights(delta: float) -> void:
	if _debug_lbl == null:
		return
	var fps := Engine.get_frames_per_second()
	var frame_ms := delta * 1000.0
	var mem_mb := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
	var u_cnt: int = session.latest_snapshot.get("units", []).size()
	var b_cnt: int = session.latest_snapshot.get("buildings", []).size()
	var r_cnt: int = session.latest_snapshot.get("resources", []).size() + session.latest_snapshot.get("static_resources", []).size()
	var mgen := str(session.latest_snapshot.get("map_generator", "ModernNoise"))
	var insights_hdr := "PERFORMANCE INSIGHTS"
	_debug_lbl.text = "%s\nFPS: %d  (%.1f ms/Frame)\nDraw: %.2f ms | Snap: %.2f ms\nChunks: %d sichtbar / %d Cache (%d neu)\nEntities: %d gez. (U:%d B:%d R:%d)\nSim-Tick: %d | Zoom: %.2fx\nMap: %dx%d (%s)\nTheme: %s | RAM: %.1f MB" % [
		insights_hdr,
		fps, frame_ms,
		views.renderer.perf_draw_ms, session.perf_parse_ms,
		views.renderer.perf_chunks_drawn, views.renderer.perf_chunks_cached, views.renderer.perf_chunks_baked_last,
		views.renderer.perf_entities_drawn, u_cnt, b_cnt, r_cnt,
		session.last_fetched_tick, views.camera.zoom.x,
		views.renderer.map_width, views.renderer.map_height, mgen,
		views.theme_loader.active_theme, mem_mb,
	]


func _build_score_overlay() -> void:
	_score_panel = PanelContainer.new()
	_score_panel.visible = false
	_score_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_score_panel.anchor_left = 1.0
	_score_panel.anchor_right = 1.0
	_score_panel.anchor_top = 1.0
	_score_panel.anchor_bottom = 1.0
	_score_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.05, 0.04, 0.03, 0.84), Color(0.84, 0.68, 0.34, 0.85), 1, 6))
	views.canvas_layer.add_child(_score_panel)

	var m := MarginContainer.new()
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_theme_constant_override("margin_left", 10)
	m.add_theme_constant_override("margin_right", 10)
	m.add_theme_constant_override("margin_top", 6)
	m.add_theme_constant_override("margin_bottom", 6)
	_score_panel.add_child(m)

	_score_lbl = RichTextLabel.new()
	_score_lbl.bbcode_enabled = true
	_score_lbl.fit_content = true
	_score_lbl.scroll_active = false
	_score_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	_score_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(_score_lbl)


func _update_score_overlay() -> void:
	if _score_panel == null or _score_lbl == null:
		return
	var show_now = session.app_screen == GameSession.AppScreen.IN_GAME and not session.latest_snapshot.is_empty() and (_score_pinned or _score_hovering or Time.get_ticks_msec() < _score_hover_until_ms)
	_score_panel.visible = show_now
	if _score_toggle_btn != null:
		_score_toggle_btn.text = "★" if _score_pinned else "☆"
	if not show_now:
		return
	var players: Array = session.latest_snapshot.get("players", []).duplicate()
	players.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("score", 0)) > int(b.get("score", 0))
	)
	var lines: Array[String] = ["[b][color=#f6d776]Punktestand[/color][/b]"]
	var plain_lines: Array[String] = ["Punktestand"]
	for p in players:
		var rgb: Array = p.get("color_rgb", [220, 220, 220])
		var col := Color(float(rgb[0]) / 255.0, float(rgb[1]) / 255.0, float(rgb[2]) / 255.0)
		var hex := col.to_html(false)
		var raw_name := str(p.get("username", "Spieler"))
		var pname := raw_name.replace("[", "[lb]").replace("]", "[rb]")
		var sc := int(p.get("score", 0))
		var def := bool(p.get("defeated", false))
		var team := int(p.get("team", 1))
		if def:
			lines.append("[color=#777777]✕ %s (T%d): %d[/color]" % [pname, team, sc])
			plain_lines.append("✕ %s (T%d): %d" % [raw_name, team, sc])
		else:
			lines.append("[color=#%s]■[/color] [b]%s[/b] [color=#c8bfa8](T%d)[/color]  [color=#f6d776]%d[/color]" % [hex, pname, team, sc])
			plain_lines.append("■ %s (T%d)  %d" % [raw_name, team, sc])
	_score_lbl.text = "\n".join(lines)
	var z = peers.theme_ui._effective_hud_zoom()
	var sfs := int(round(12.5 * z))
	var fnt: Font = _score_lbl.get_theme_font("normal_font")
	var max_line_w := roundf(180.0 * z)
	if fnt != null:
		for pl in plain_lines:
			max_line_w = maxf(max_line_w, fnt.get_string_size(pl, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs + 1).x)
	var bot_h = -views.bottom_bar.offset_top if views.bottom_bar != null else roundf(188.0 * peers.theme_ui._hud_bar_zoom())
	var max_sw := maxf(260.0, views.renderer.get_viewport_rect().size.x * 0.72)
	var pw := clampf(ceilf(max_line_w + roundf(36.0 * z)), roundf(220.0 * z), max_sw)
	_score_panel.custom_minimum_size = Vector2(pw, 0.0)
	_score_panel.reset_size()
	var ph := maxf(_score_panel.size.y, 40.0)
	_score_panel.offset_right = -10.0
	_score_panel.offset_left = -(pw + 10.0)
	_score_panel.offset_bottom = -(bot_h + 8.0)
	_score_panel.offset_top = -(bot_h + 8.0 + ph)


func _build_theme_quick_panel() -> void:
	_theme_quick_panel = PanelContainer.new()
	_theme_quick_panel.visible = false
	_theme_quick_panel.anchor_left = 1.0
	_theme_quick_panel.anchor_right = 1.0
	_theme_quick_panel.anchor_top = 0.0
	_theme_quick_panel.anchor_bottom = 0.0
	_theme_quick_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_theme_quick_panel.grow_vertical = Control.GROW_DIRECTION_END
	_theme_quick_panel.clip_contents = true
	_theme_quick_panel.offset_left = -352.0
	_theme_quick_panel.offset_right = -12.0
	_theme_quick_panel.offset_top = 46.0
	_theme_quick_panel.offset_bottom = 46.0
	_theme_quick_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.07, 0.055, 0.96), Color(0.84, 0.68, 0.34, 0.98), 2, 8))
	views.canvas_layer.add_child(_theme_quick_panel)

	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_theme_constant_override("margin_left", 12)
	m.add_theme_constant_override("margin_right", 12)
	m.add_theme_constant_override("margin_top", 10)
	m.add_theme_constant_override("margin_bottom", 10)
	_theme_quick_panel.add_child(m)

	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 6)
	m.add_child(v)

	var g := GridContainer.new()
	g.columns = 2
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 5)
	v.add_child(g)

	var _prep_opt := func(opt: OptionButton) -> void:
		opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		opt.fit_to_longest_item = false
		opt.clip_text = true
		opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		opt.custom_minimum_size = Vector2(0, 28)

	var lg := Label.new(); lg.text = "Grafik:"; g.add_child(lg)
	_theme_quick_gfx_opt = OptionButton.new()
	_prep_opt.call(_theme_quick_gfx_opt)
	for tkey in views.theme_loader.available_themes():
		match tkey:
			ThemeLoader.THEME_ORIGINAL: _theme_quick_gfx_opt.add_item("Original 1997")
			ThemeLoader.THEME_ORIGINAL_HD: _theme_quick_gfx_opt.add_item("Original 1997 HD (4×)")
			ThemeLoader.THEME_HQ: _theme_quick_gfx_opt.add_item("Enhanced HQ")
			_: _theme_quick_gfx_opt.add_item("Classic Pixel")
	_theme_quick_gfx_opt.item_selected.connect(func(idx: int) -> void:
		var list = views.theme_loader.available_themes()
		if idx >= 0 and idx < list.size():
			views.theme_loader.set_theme(list[idx])
			peers.theme_ui._sync_theme_everywhere()
			peers.settings._save_encrypted_settings()
	)
	g.add_child(_theme_quick_gfx_opt)

	var ls := Label.new(); ls.text = "SFX:"; g.add_child(ls)
	_theme_quick_sfx_opt = OptionButton.new()
	_prep_opt.call(_theme_quick_sfx_opt)
	for sm in GameSession.SFX_MODES:
		_theme_quick_sfx_opt.add_item(str(sm["label"]))
	_theme_quick_sfx_opt.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < GameSession.SFX_MODES.size():
			views.audio_mgr.set_sfx_theme(str(GameSession.SFX_MODES[idx]["key"]))
			peers.theme_ui._sync_theme_everywhere()
			peers.settings._save_encrypted_settings()
	)
	g.add_child(_theme_quick_sfx_opt)

	var lm := Label.new(); lm.text = "Musik:"; g.add_child(lm)
	_theme_quick_music_opt = OptionButton.new()
	_prep_opt.call(_theme_quick_music_opt)
	for mm in GameSession.MUSIC_MODES:
		_theme_quick_music_opt.add_item(str(mm["label"]))
	_theme_quick_music_opt.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < GameSession.MUSIC_MODES.size():
			views.audio_mgr.set_music_theme(str(GameSession.MUSIC_MODES[idx]["key"]))
			peers.theme_ui._sync_theme_everywhere()
			peers.settings._save_encrypted_settings()
	)
	g.add_child(_theme_quick_music_opt)

	var lh := Label.new(); lh.text = "HUD:"; g.add_child(lh)
	_theme_quick_hud_opt = OptionButton.new()
	_prep_opt.call(_theme_quick_hud_opt)
	_theme_quick_hud_opt.add_item("Auto (1997)")
	_theme_quick_hud_opt.add_item("Original 1997")
	_theme_quick_hud_opt.add_item("Modern Dunkel")
	_theme_quick_hud_opt.item_selected.connect(func(idx: int) -> void:
		views.theme_loader.hud_style = "auto" if idx == 0 else ("original_1997" if idx == 1 else "modern_dark")
		peers.theme_ui._sync_theme_everywhere()
		peers.settings._save_encrypted_settings()
	)
	g.add_child(_theme_quick_hud_opt)

	_theme_quick_track_lbl = Label.new()
	_theme_quick_track_lbl.text = "♪ -"
	_theme_quick_track_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_theme_quick_track_lbl.clip_text = true
	_theme_quick_track_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ui_theme_provider.bind_label(_theme_quick_track_lbl, UiThemeProviderScript.ROLE_TEXT_SECONDARY)
	v.add_child(_theme_quick_track_lbl)

	var tr := HBoxContainer.new()
	tr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tr.add_theme_constant_override("separation", 6)
	v.add_child(tr)
	var b_prev := Button.new(); b_prev.text = "⏮"; b_prev.tooltip_text = "Vorheriger Titel"; b_prev.clip_text = true; b_prev.custom_minimum_size = Vector2(0, 28); b_prev.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_prev.pressed.connect(func() -> void: views.audio_mgr.prev_music_track(); peers.theme_ui._refresh_track_labels())
	tr.add_child(b_prev)
	var b_play := Button.new(); b_play.text = "||" if views.audio_mgr.music_enabled else "▶"; b_play.tooltip_text = "Musik pausieren / fortsetzen"; b_play.clip_text = true; b_play.custom_minimum_size = Vector2(0, 28); b_play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_play.pressed.connect(peers.theme_ui._on_music_pressed)
	_theme_quick_play_btn = b_play
	tr.add_child(b_play)
	var b_next := Button.new(); b_next.text = "⏭ Titel"; b_next.tooltip_text = "Nächster Titel"; b_next.clip_text = true; b_next.custom_minimum_size = Vector2(0, 28); b_next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_next.pressed.connect(func() -> void: views.audio_mgr.next_music_track(); peers.theme_ui._refresh_track_labels())
	tr.add_child(b_next)


func _build_desktop_toast() -> void:
	_desktop_toast_panel = PanelContainer.new()
	_desktop_toast_panel.visible = false
	_desktop_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_desktop_toast_panel.anchor_left = 0.5
	_desktop_toast_panel.anchor_right = 0.5
	_desktop_toast_panel.anchor_top = 0.0
	_desktop_toast_panel.anchor_bottom = 0.0
	_desktop_toast_panel.offset_left = -280.0
	_desktop_toast_panel.offset_right = 280.0
	_desktop_toast_panel.offset_top = 56.0
	_desktop_toast_panel.offset_bottom = 94.0
	_desktop_toast_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.07, 0.05, 0.92), Color(0.95, 0.78, 0.34, 0.95), 2, 8))
	views.canvas_layer.add_child(_desktop_toast_panel)
	_desktop_toast_lbl = Label.new()
	_desktop_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_desktop_toast_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_desktop_toast_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ui_theme_provider.bind_label(_desktop_toast_lbl, UiThemeProviderScript.ROLE_OVERLAY_SUBHEADING)
	_desktop_toast_panel.add_child(_desktop_toast_lbl)


func _sync_desktop_toast_layout() -> void:
	if _desktop_toast_panel == null or _desktop_toast_lbl == null:
		return
	var z = peers.theme_ui._effective_hud_zoom()
	var vp_w = views.canvas_layer.get_viewport().get_visible_rect().size.x if views.canvas_layer.get_viewport() != null else 1280.0
	var top_h = views.top_bar_bg.offset_bottom if (views.top_bar_bg != null and views.top_bar_bg.visible) else roundf(44.0 * peers.theme_ui._hud_bar_zoom())
	if peers.results._replay_bar_panel != null and peers.results._replay_bar_panel.visible:
		top_h = maxf(top_h, peers.results._replay_bar_panel.offset_bottom + 4.0)
	var tw := clampf(roundf(560.0 * z), 320.0, maxf(300.0, vp_w - 24.0))
	var pad_x := maxi(10, int(round(14.0 * z)))
	var pad_y := maxi(6, int(round(8.0 * z)))
	_desktop_toast_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.07, 0.05, 0.94), Color(0.95, 0.78, 0.34, 0.96), maxi(2, int(round(2.0 * z))), pad_x))
	var sb := _desktop_toast_panel.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		sb.content_margin_left = float(pad_x)
		sb.content_margin_right = float(pad_x)
		sb.content_margin_top = float(pad_y)
		sb.content_margin_bottom = float(pad_y)
	_desktop_toast_lbl.add_theme_font_size_override("font_size", int(round(14.5 * z)))
	# A hidden label has no layout yet. Measure wrapping at its actual content width.
	_desktop_toast_lbl.size.x = tw - 2 * pad_x
	_desktop_toast_panel.custom_minimum_size = Vector2(tw, roundf(36.0 * z))
	_desktop_toast_panel.offset_left = -tw * 0.5
	_desktop_toast_panel.offset_right = tw * 0.5
	_desktop_toast_panel.offset_top = top_h + roundf(10.0 * z)
	_desktop_toast_panel.offset_bottom = _desktop_toast_panel.offset_top + roundf(36.0 * z)
	_desktop_toast_panel.reset_size()
	var rh := maxf(_desktop_toast_panel.size.y, roundf(36.0 * z))
	_desktop_toast_panel.offset_bottom = _desktop_toast_panel.offset_top + rh


func _show_toast(msg: String) -> void:
	if session.is_touch_ui:
		peers.mobile_hud._show_touch_toast(msg)
		return
	if _desktop_toast_panel == null or _desktop_toast_lbl == null:
		return
	_desktop_toast_lbl.text = msg
	_sync_desktop_toast_layout()
	_desktop_toast_panel.visible = true
	_desktop_toast_until_ms = Time.get_ticks_msec() + 3600


func _top_bar_action_buttons() -> Array[Button]:
	var out: Array[Button] = []
	for b in [views.idle_btn, views.speed_btn, views.pause_btn, _autofarm_btn, views.tech_btn, views.diplo_btn, views.theme_btn, views.music_btn, _settings_btn]:
		if b != null:
			out.append(b)
	return out


func _sync_top_bar_rows(two_row: bool) -> void:
	if session.is_touch_ui or views.top_bar == null:
		return
	if two_row and _top_btn_bar == null:
		_top_btn_bar = HBoxContainer.new()
		_top_btn_bar.name = "TopBtnBar"
		_top_btn_bar.anchor_left = 0.0
		_top_btn_bar.anchor_right = 1.0
		_top_btn_bar.anchor_top = 0.0
		_top_btn_bar.anchor_bottom = 0.0
		_top_btn_bar.offset_left = 8.0
		_top_btn_bar.offset_right = -8.0
		_top_btn_bar.alignment = BoxContainer.ALIGNMENT_END
		_top_btn_bar.add_theme_constant_override("separation", 6)
		_top_btn_bar.theme = views.top_bar.theme
		views.canvas_layer.add_child(_top_btn_bar)
		views.canvas_layer.move_child(_top_btn_bar, views.top_bar.get_index() + 1)
	if _top_two_row_mode == two_row:
		if _top_btn_bar != null:
			_top_btn_bar.visible = views.top_bar.visible and two_row
		return
	_top_two_row_mode = two_row
	var target_parent: Node = _top_btn_bar if two_row else views.top_bar
	for b in _top_bar_action_buttons():
		if b.get_parent() != target_parent:
			b.reparent(target_parent, false)
	if _top_btns_sep != null:
		_top_btns_sep.visible = not two_row
	if _top_btn_bar != null:
		_top_btn_bar.visible = views.top_bar.visible and two_row


func _apply_hud_zoom() -> void:
	var z = peers.theme_ui._effective_hud_zoom()
	var bar_z = peers.theme_ui._hud_bar_zoom()
	if peers.theme_ui._last_built_theme_zoom > 0.0 and absf(z - peers.theme_ui._last_built_theme_zoom) > 0.02:
		peers.theme_ui._apply_unified_ui_theme()
	if peers.settings._settings_hud_zoom_slider != null and absf(peers.settings._settings_hud_zoom_slider.value - session.hud_zoom) > 0.01:
		peers.settings._settings_hud_zoom_slider.set_value_no_signal(session.hud_zoom)

	# Always zoom Startscreen, Modals, Charts, Map Builder & Tech/Stats tables on BOTH Desktop and Android!
	peers.menu_screens._apply_startscreen_zoom(z)
	peers.theme_ui._apply_modal_zoom(z)
	if is_instance_valid(peers.setup_dialog._scenario_editor):
		peers.setup_dialog._scenario_editor.set_hud_zoom(z)

	if session.is_touch_ui:
		peers.mobile_hud._apply_responsive_layout()
		return

	var vp_sz = views.canvas_layer.get_viewport().get_visible_rect().size if views.canvas_layer.get_viewport() != null else Vector2(1280.0, 720.0)
	var vp_w_now = vp_sz.x
	var vp_h_now = vp_sz.y

	# Adaptive 1-row / 2-row TopBar so fonts, icons & buttons zoom smoothly up to 200% without clipping!
	var two_row = (1050.0 * z > vp_w_now)
	_sync_top_bar_rows(two_row)

	var res_fit = z if not two_row else minf(z, clampf((vp_w_now - 36.0) / 580.0, 0.60, peers.settings.HUD_ZOOM_MAX))
	var btn_fit = z if not two_row else minf(z, clampf((vp_w_now - 36.0) / 580.0, 0.60, peers.settings.HUD_ZOOM_MAX))

	var row1_h := roundf(44.0 * bar_z) if not two_row else roundf(40.0 * res_fit)
	var row2_h := 0.0 if not two_row else roundf(36.0 * btn_fit)
	var top_h := row1_h if not two_row else (row1_h + row2_h + 6.0)
	var bot_h := roundf(188.0 * bar_z)
	if vp_h_now > 100.0 and (top_h + bot_h) > vp_h_now * 0.76:
		var avail_bot := maxf(roundf(140.0), vp_h_now * 0.76 - top_h)
		bot_h = minf(bot_h, avail_bot)

	if views.top_bar_bg != null:
		views.top_bar_bg.offset_bottom = top_h
	if views.top_bar != null:
		views.top_bar.offset_top = roundf(3.0 * minf(bar_z, res_fit))
		views.top_bar.offset_bottom = row1_h - roundf(2.0 * minf(bar_z, res_fit))
		views.top_bar.add_theme_constant_override("separation", maxi(4, int(round(5.0 * res_fit))))
	if _top_btn_bar != null and two_row:
		_top_btn_bar.offset_top = row1_h + 2.0
		_top_btn_bar.offset_bottom = top_h - 3.0
		_top_btn_bar.add_theme_constant_override("separation", maxi(3, int(round(4.0 * btn_fit))))
		_top_btn_bar.visible = views.top_bar.visible
	if peers.results._postgame_bar != null:
		peers.results._postgame_bar.offset_top = top_h + 8.0
		peers.results._postgame_bar.offset_bottom = top_h + 8.0 + roundf(44.0 * z)
	peers.results._apply_replay_bar_zoom(z, top_h, vp_w_now)
	if _theme_quick_panel != null:
		var qw := clampf(roundf(340.0 * z), 300.0, maxf(260.0, vp_w_now - 24.0))
		_theme_quick_panel.custom_minimum_size = Vector2(qw, 0.0)
		_theme_quick_panel.offset_right = -12.0
		_theme_quick_panel.offset_left = -(qw + 12.0)
		_theme_quick_panel.offset_top = top_h + 4.0
		_theme_quick_panel.offset_bottom = top_h + 4.0
		_theme_quick_panel.reset_size()
	_ensure_bottom_hud_segments()
	var orig_hud = views.theme_loader.is_sandstone_hud()
	if views.bottom_bar != null:
		views.bottom_bar.offset_top = -bot_h
	var eff_bot_z := bot_h / 188.0
	var max_left_w := roundf(vp_w_now * 0.25)
	var max_mm_w := roundf(vp_w_now * 0.30)
	if _bot_left_orig_wrap != null:
		# Keep original 1997 left box generous & readable while guaranteeing >=45% width for ActionGrid!
		var left_w := minf(roundf(256.0 * eff_bot_z) if orig_hud else roundf(265.0 * eff_bot_z), max_left_w)
		_bot_left_orig_wrap.custom_minimum_size = Vector2(left_w, 0.0)
		if views.left_info != null:
			views.left_info.custom_minimum_size = Vector2.ZERO
	elif views.left_info != null:
		views.left_info.custom_minimum_size = Vector2(minf(roundf(265.0 * eff_bot_z), max_left_w), 0.0)
	if _bot_mid_margin != null:
		var m_pad := int(round(10.0 * eff_bot_z)) if orig_hud else 0
		_bot_mid_margin.add_theme_constant_override("margin_left", m_pad)
		_bot_mid_margin.add_theme_constant_override("margin_right", m_pad)
		_bot_mid_margin.add_theme_constant_override("margin_top", m_pad)
		_bot_mid_margin.add_theme_constant_override("margin_bottom", m_pad)
	if _minimap_orig_frame != null:
		if orig_hud and _orig_bot_right_tex != null:
			# Exact 240:126 aspect ratio lock so the 2:1 diamond minimap fits the original 1997 cutout pixel-accurately at ANY zoom!
			var mm_w := minf(roundf(240.0 * bot_h / 126.0), max_mm_w)
			var mm_h := minf(bot_h, roundf(mm_w * 126.0 / 240.0))
			_minimap_orig_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER if mm_h < bot_h - 1.0 else Control.SIZE_EXPAND_FILL
			_minimap_orig_frame.custom_minimum_size = Vector2(mm_w, mm_h)
		else:
			var dk_mm_w := minf(roundf(320.0 * eff_bot_z), max_mm_w)
			var dk_mm_h := minf(roundf(168.0 * eff_bot_z), roundf(dk_mm_w * 168.0 / 320.0))
			_minimap_orig_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER if dk_mm_h < bot_h - 1.0 else Control.SIZE_EXPAND_FILL
			_minimap_orig_frame.custom_minimum_size = Vector2(dk_mm_w, dk_mm_h)
		if views.minimap != null:
			views.minimap.custom_minimum_size = Vector2.ZERO
	elif views.minimap != null:
		var fb_mm_w := minf(roundf(320.0 * eff_bot_z), max_mm_w)
		views.minimap.custom_minimum_size = Vector2(fb_mm_w, roundf(fb_mm_w * 168.0 / 320.0))
	if _bot_mid_orig_bg != null:
		_bot_mid_orig_bg.queue_redraw()
	if views.objective_label != null:
		views.objective_label.offset_top = top_h + 6.0
		views.objective_label.offset_bottom = top_h + 34.0 * z
		views.objective_label.add_theme_font_size_override("font_size", int(round(16.0 * z)))

	# Resource icons & text scale smoothly all the way to 200% (3.00x)!
	var res_fs := int(round(15.0 * res_fit))
	var ico_sz := roundf(27.0 * res_fit)
	for k in _res_val_labels:
		var lbl: Label = _res_val_labels[k]
		if lbl != null:
			lbl.add_theme_font_size_override("font_size", res_fs + (1 if k == "age" else (-1 if k == "clock" else 0)))
	if _top_zone_clock != null:
		_top_zone_clock.custom_minimum_size = Vector2(roundf(104.0 * res_fit), 0.0)
	for k in _res_icon_rects:
		var tr: TextureRect = _res_icon_rects[k]
		if tr != null:
			tr.custom_minimum_size = Vector2(ico_sz, ico_sz)
	# TopBar action buttons scale smoothly with btn_fit
	var fixed_btn_widths := {
		views.idle_btn: roundf(94.0 * btn_fit),
		views.speed_btn: roundf(52.0 * btn_fit),
		views.pause_btn: roundf(38.0 * btn_fit),
		_autofarm_btn: roundf(80.0 * btn_fit),
		views.tech_btn: roundf(54.0 * btn_fit),
		views.diplo_btn: roundf(58.0 * btn_fit),
		views.theme_btn: roundf(62.0 * btn_fit),
		views.music_btn: roundf(68.0 * btn_fit),
		_settings_btn: roundf(78.0 * btn_fit),
	}
	for b in _top_bar_action_buttons():
		b.add_theme_font_size_override("font_size", int(round(13.5 * btn_fit)))
		b.custom_minimum_size = Vector2(float(fixed_btn_widths.get(b, 52.0 * btn_fit)), 0.0)

	# Scale framed Left Selection Card portrait, HP bar & typography
	if _sel_portrait != null and _sel_portrait.get_parent() is Control:
		var ps := roundf(66.0 * eff_bot_z)
		(_sel_portrait.get_parent() as Control).custom_minimum_size = Vector2(ps, ps)
	if _sel_title_lbl != null:
		_sel_title_lbl.add_theme_font_size_override("font_size", int(round(17.0 * z)))
	if _sel_hp_bar != null and _sel_hp_bar.get_parent() is Control:
		(_sel_hp_bar.get_parent() as Control).custom_minimum_size = Vector2(0.0, roundf(20.0 * eff_bot_z))
	if _sel_hp_lbl != null:
		_sel_hp_lbl.add_theme_font_size_override("font_size", int(round(13.0 * z)))
	if views.selection_label != null:
		views.selection_label.add_theme_font_size_override("font_size", int(round(15.0 * z)))
	if views.hint_label != null:
		views.hint_label.add_theme_font_size_override("font_size", int(round(14.0 * z)))
	if _sel_stats_lbl != null:
		_sel_stats_lbl.add_theme_font_size_override("font_size", int(round(14.0 * z)))

	# Scale all existing ActionGrid tiles, labels & corner badges live with HUD zoom (max 2 rows!)
	if views.action_grid != null:
		var gsep := maxi(4, int(round(4.0 * eff_bot_z)))
		views.action_grid.add_theme_constant_override("h_separation", gsep)
		views.action_grid.add_theme_constant_override("v_separation", gsep)
		var tsz = peers.action_panel._action_tile_size()
		var tile_fs := int(round(12.0 * z))
		for ch in views.action_grid.get_children():
			if ch is Button:
				var ab := ch as Button
				ab.custom_minimum_size = tsz
				ab.add_theme_font_size_override("font_size", tile_fs)
				for sub in ab.get_children():
					if sub is Label and sub.has_meta("_tile_badge"):
						var bl := sub as Label
						bl.offset_left = -roundf(42.0 * z)
						bl.offset_right = -roundf(3.0 * z)
						bl.offset_top = roundf(1.0 * z)
						bl.offset_bottom = roundf(30.0 * z)
						bl.add_theme_font_size_override("font_size", int(round(18.0 * z)))
						bl.add_theme_constant_override("outline_size", maxi(3, int(round(3.5 * z))))
		peers.action_panel._sync_action_grid_columns()
	_refresh_selection_portrait()

	# Scale Desktop Toast dynamically below TopBar / ReplayBar (never overlaps status bar!)
	_sync_desktop_toast_layout()

	# Scale Chat Feed + Chat Bar dynamically above bottom HUD (never overlaps!)
	peers.chat_ui._sync_chat_feed_layout()

	# Scale Debug Insights overlay with HUD zoom
	if _debug_panel != null and _debug_lbl != null:
		var dw := roundf(280.0 * z)
		_debug_panel.offset_right = -10.0
		_debug_panel.offset_left = -(dw + 10.0)
		_debug_panel.offset_top = top_h + 6.0
		_debug_panel.offset_bottom = top_h + 6.0 + roundf(165.0 * z)
		_debug_lbl.add_theme_font_size_override("font_size", int(round(11.0 * z)))

	# Scale Pause overlay with HUD zoom
	if _pause_overlay_panel != null:
		var pw_p := roundf(210.0 * z)
		var ph_p := roundf(74.0 * z)
		_pause_overlay_panel.offset_left = -pw_p
		_pause_overlay_panel.offset_right = pw_p
		_pause_overlay_panel.offset_top = -ph_p
		_pause_overlay_panel.offset_bottom = ph_p
		if _pause_overlay_lbl != null:
			_pause_overlay_lbl.add_theme_font_size_override("font_size", int(round(22.0 * z)))

	# Scale Scoreboard toggle button & overlay with HUD zoom
	if _score_toggle_btn != null:
		var sb := roundf(28.0 * z)
		_score_toggle_btn.offset_left = roundf(6.0 * z)
		_score_toggle_btn.offset_right = roundf(6.0 * z) + sb
		_score_toggle_btn.offset_bottom = -roundf(6.0 * z)
		_score_toggle_btn.offset_top = -(roundf(6.0 * z) + sb)
		_score_toggle_btn.add_theme_font_size_override("font_size", int(round(14.0 * z)))
	if _score_lbl != null:
		var sfs := int(round(12.5 * z))
		_score_lbl.add_theme_font_size_override("normal_font_size", sfs)
		_score_lbl.add_theme_font_size_override("bold_font_size", sfs + 1)
	_update_score_overlay()

	# Scale Mouse Cursors cleanly with HUD zoom!
	peers.controls._apply_custom_cursors()
