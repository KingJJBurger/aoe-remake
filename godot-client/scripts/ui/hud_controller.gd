extends RefCounted

const ScenarioEditor := preload("res://scripts/scenario_editor.gd")
const UiThemeManagerScript := preload("res://scripts/ui_theme_manager.gd")
const UiThemeProviderScript := preload("res://scripts/ui_theme_provider.gd")

var app
var ui_theme_provider: UiThemeProviderScript:
	get: return app.ui_theme_provider


func _init(main: Node2D) -> void:
	app = main


var _debug_overlay_visible: bool = false
var _last_action_context: String = ""
var _build_page: int = 0
var _last_sel_pills_sig: String = ""
var _top_bar_tex: Panel
var _pause_overlay_panel: PanelContainer
var _pause_overlay_lbl: Label
# TopBar Modern QoL controls, Resource Icon Bar, Discreet Chat Bar & Debug Insights Overlay
var _autofarm_btn: Button
var _settings_btn: Button
var _res_bar: HBoxContainer
var _top_zone_res: PanelContainer
var _top_zone_age: PanelContainer
var _top_zone_clock: PanelContainer
var _top_btns_sep: ColorRect
var _top_btn_bar: HBoxContainer
var _top_two_row_mode: bool = false
var _res_val_labels: Dictionary = {}  # "wood","food","gold","stone","pop","age","clock" -> Label
var _res_icon_rects: Dictionary = {}  # key -> TextureRect
var _sel_portrait_row: HBoxContainer
var _sel_portrait: TextureRect
var _sel_hp_bar: ProgressBar
var _sel_stats_lbl: Label
var _chat_bar_panel: PanelContainer
var _chat_bar_input: LineEdit
var _chat_feed_panel: PanelContainer
var _chat_feed_lbl: RichTextLabel
var _debug_panel: PanelContainer
var _debug_lbl: Label
var _theme_drop_btn: Button
var _theme_quick_panel: PanelContainer
var _theme_quick_sfx_opt: OptionButton
var _theme_quick_music_opt: OptionButton
var _theme_quick_hud_opt: OptionButton
var _theme_quick_gfx_opt: OptionButton
var _theme_quick_track_lbl: Label
var _theme_quick_play_btn: Button
var _chat_preview_lbl: Label
var _chat_send_btn: Button
var _chat_cmds_btn: Button
var _chat_cmds_panel: PanelContainer
var _chat_cmds_tabs: TabContainer
var _chat_feed_margin: MarginContainer
var _chat_feed_scroll: ScrollContainer
var _chat_last_msg_ms: int = 0
var _chat_last_count: int = 0
var _desktop_toast_panel: PanelContainer
var _desktop_toast_lbl: Label
var _desktop_toast_until_ms: int = 0

var _hover_rtl: RichTextLabel
var _last_hover_mouse: Vector2 = Vector2(-9999.0, -9999.0)
var _last_hover_ms: int = 0
var _last_hover_shift: bool = false
var _score_panel: PanelContainer
var _score_lbl: RichTextLabel
var _score_toggle_btn: Button
var _score_pinned: bool = false
var _score_hovering: bool = false
var _score_hover_until_ms: int = 0
var _sel_card_panel: PanelContainer
var _sel_hp_lbl: Label
var _sel_icons_row: HFlowContainer
var _sel_title_lbl: Label
var _bot_left_orig_wrap: PanelContainer
var _bot_mid_orig_bg: Control
var _bot_mid_margin: MarginContainer
var _minimap_orig_frame: Control
var _minimap_orig_bg: TextureRect
var _orig_top_clean_tex: ImageTexture
var _orig_bot_left_tex: ImageTexture
var _orig_bot_mid_tex: ImageTexture
var _orig_bot_right_tex: ImageTexture
var _orig_hud_slices_built: bool = false
var _orig_hud_slices_style: int = -1
var _orig_hud_slices_hd: bool = false
const BUILD_ECON := [
	{"idx": 0, "fp": 3, "icon": "bldg_town_center", "label": "Dorfzentrum [N]", "tip": "Dorfbewohner, Ressourcen-Abgabe & Zeitalter (Nomaden-Start / Regierungszentrum)", "key": KEY_N},
	{"idx": 9, "fp": 2, "icon": "bldg_farm", "label": "Feld [F]", "tip": "Liefert Nahrung", "key": KEY_F},
	{"idx": 1, "fp": 2, "icon": "bldg_house", "label": "Haus [Q]", "tip": "+4 Bevölkerungskapazität", "key": KEY_Q},
	{"idx": 2, "fp": 3, "icon": "bldg_granary", "label": "Kornspeicher [G]", "tip": "Für Beeren und Felder. Hier werden Türme und Mauern erforscht.", "key": KEY_G},
	{"idx": 3, "fp": 3, "icon": "bldg_storage_pit", "label": "Lagergrube [E]", "tip": "Für Holz, Jagdbeute, Uferfisch, Gold und Stein.", "key": KEY_E},
	{"idx": 16, "fp": 3, "icon": "bldg_dock", "label": "Hafen [D]", "tip": "Schiffe, Fischerboote & Seehandel", "key": KEY_D},
	{"idx": 8, "fp": 3, "icon": "bldg_market", "label": "Marktplatz [M]", "tip": "Handeln & Wirtschafts-Techs", "key": KEY_M},
	{"idx": 14, "fp": 3, "icon": "bldg_government_center", "label": "Regierungsz.", "tip": "Architektur, Schrift, Ingenieurwesen", "key": 0},
	{"idx": 15, "fp": 4, "icon": "bldg_wonder", "label": "Weltwunder", "tip": "Startet 2000-Jahre-Sieg-Countdown!", "key": 0},
]

const BUILD_MIL := [
	{"idx": 4, "fp": 3, "icon": "bldg_barracks", "label": "Kaserne [B]", "tip": "Keulen, Axt, Schleuderer, Schwertkämpfer", "key": KEY_B},
	{"idx": 5, "fp": 3, "icon": "bldg_archery_range", "label": "Schießanl. [R]", "tip": "Bogenschützen & Streitwagen-Bog.", "key": KEY_R},
	{"idx": 6, "fp": 3, "icon": "bldg_stable", "label": "Stall [T]", "tip": "Späher, Streitwagen, Kavallerie, Kriegselefant", "key": KEY_T},
	{"idx": 7, "fp": 2, "icon": "bldg_watch_tower", "label": "Wachturm [W]", "tip": "Automatische Verteidigung", "key": KEY_W},
	{"idx": 10, "fp": 1, "icon": "bldg_stone_wall", "label": "Mauer [X]", "tip": "Shift für Mauerzug", "key": KEY_X},
	{"idx": 11, "fp": 3, "icon": "bldg_temple", "label": "Tempel", "tip": "Priester (Heilen & Wololo-Bekehrung)", "key": 0},
	{"idx": 12, "fp": 3, "icon": "bldg_academy", "label": "Akademie", "tip": "Hopliten-Phalanx", "key": 0},
	{"idx": 13, "fp": 3, "icon": "bldg_siege_workshop", "label": "Belagerung", "tip": "Katapulte & Ballisten", "key": 0},
]


func _set_ingame_hud_visible(vis: bool) -> void:
	app.top_bar_bg.visible = vis
	app.top_bar.visible = vis
	if _top_btn_bar != null:
		_top_btn_bar.visible = vis and _top_two_row_mode
	app.bottom_bar.visible = vis
	var is_mp = app.bridge.is_multiplayer_active()
	if app.new_game_btn != null:
		app.new_game_btn.visible = false
	if app.mp_toggle_btn != null:
		app.mp_toggle_btn.visible = false
	if _theme_drop_btn != null:
		_theme_drop_btn.visible = false
	if not vis:
		app.objective_label.visible = false
		app.hover_panel.visible = false
		app.banner_label.visible = false
		if _theme_quick_panel != null:
			_theme_quick_panel.visible = false
	if _chat_feed_panel != null and not vis:
		_chat_feed_panel.visible = false
	if _chat_bar_panel != null and not vis:
		_chat_bar_panel.visible = false
	if _chat_cmds_panel != null and not vis:
		_chat_cmds_panel.visible = false
	if _debug_panel != null:
		_debug_panel.visible = vis and _debug_overlay_visible
	if app.mobile_hud._touch_rail != null:
		app.mobile_hud._touch_rail.visible = vis and app._is_touch_ui
	if app.mobile_hud._touch_confirm_bar != null and not vis:
		app.mobile_hud._touch_confirm_bar.visible = false
	if not vis:
		if app.results._replay_bar_panel != null:
			app.results._replay_bar_panel.visible = false
		if app.results._postgame_bar != null:
			app.results._postgame_bar.visible = false
		if _score_panel != null:
			_score_panel.visible = false
		if _pause_overlay_panel != null:
			_pause_overlay_panel.visible = false
		if app.mobile_hud._touch_toast_panel != null:
			app.mobile_hud._touch_toast_panel.visible = false
		if _desktop_toast_panel != null:
			_desktop_toast_panel.visible = false


func _is_chat_bar_open() -> bool:
	return _chat_bar_panel != null and _chat_bar_panel.visible


func _update_speed_button_label() -> void:
	match app._speed_idx:
		0: app.speed_btn.text = "1.0x"
		2: app.speed_btn.text = "2.0x"
		_: app.speed_btn.text = "1.5x"
	app.speed_btn.tooltip_text = "Spielgeschwindigkeit: 1.0x (Langsam) / 1.5x (Normal) / 2.0x (Schnell)\nSteuert das Gesamttempo von Bewegung, Sammeln, Bauen & Kampf."


func _update_hud(snap: Dictionary) -> void:
	var local_pid = app.bridge.get_local_player_id()

	var idle_vils := 0
	for u in snap.get("units", []):
		if int(u["owner"]) == local_pid and str(u["kind"]) == "Villager" and bool(u.get("is_idle", false)):
			idle_vils += 1
	app.idle_btn.text = ("Frei: %d" % idle_vils) if app._is_touch_ui else ("Frei: %d [.]" % idle_vils)

	var is_mp_now = app.bridge.is_multiplayer_active()
	var is_replay_now = app.bridge.is_replay_active()
	if app.idle_btn != null:
		app.idle_btn.visible = (app._app_screen == app.AppScreen.IN_GAME) and not is_replay_now
	if app.speed_btn != null:
		app.speed_btn.visible = (app._app_screen == app.AppScreen.IN_GAME) and not is_replay_now
	if app.pause_btn != null:
		app.pause_btn.visible = (app._app_screen == app.AppScreen.IN_GAME) and not is_replay_now
	if app.diplo_btn != null:
		app.diplo_btn.visible = (app._app_screen == app.AppScreen.IN_GAME) and not is_replay_now and not app._is_touch_ui
	if _autofarm_btn != null:
		_autofarm_btn.visible = (app._app_screen == app.AppScreen.IN_GAME) and not is_replay_now and not app._is_touch_ui
	if app.new_game_btn != null:
		app.new_game_btn.visible = false
	if app.mp_toggle_btn != null:
		app.mp_toggle_btn.visible = false

	var obj_parts: Array[String] = []
	var goal := str(snap.get("scenario_goal", "Standard"))
	if goal != "Standard" and ScenarioEditor.GOALS.has(goal):
		obj_parts.append(ScenarioEditor.GOALS[goal])
	if local_pid >= 0:
		for rule in snap.get("scenario_triggers", []):
			if int(rule.slot) in [0, local_pid + 1] and (int(rule.fired) & (1 << local_pid)) == 0:
				obj_parts.append(ScenarioEditor.rule_label(rule))
				break
	if app._paused:
		obj_parts.append("== PAUSIERT ==")
	if not app.controls._command_mode.is_empty() and not app._is_touch_ui:
		obj_parts.append("MODUS: %s (Linksklick Ziel / Rechtsklick Abbruch)" % app.controls._command_mode.to_upper())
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
	app.objective_label.visible = not obj_parts.is_empty()
	if app.objective_label.visible:
		app.objective_label.text = "  |  ".join(obj_parts)

	# Update live Chat & Cheat notification feed (auto-hide after 8s unless chat bar open!)
	if _chat_feed_panel != null and _chat_feed_lbl != null:
		var feed: Array = snap.get("chat_feed", [])
		var got_new_msg := false
		if feed.size() != _chat_last_count:
			if feed.size() > _chat_last_count:
				_chat_last_msg_ms = Time.get_ticks_msec()
				got_new_msg = true
			_chat_last_count = feed.size()
		var show_full := _is_chat_bar_open()
		if feed.is_empty():
			_chat_feed_panel.visible = show_full
			_chat_feed_lbl.text = "[color=#a89f8c]Noch keine Nachrichten.[/color]"
		else:
			var recent_ok := (_chat_last_msg_ms > 0 and Time.get_ticks_msec() - _chat_last_msg_ms <= 8000)
			_chat_feed_panel.visible = show_full or recent_ok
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
			_chat_feed_lbl.text = "\n".join(styled)
			if got_new_msg:
				_scroll_chat_to_bottom()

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
				_autofarm_btn.visible = af_allowed and not app._is_touch_ui
				_autofarm_btn.text = "Feld:AN" if af else "Feld:AUS"
			if app.mobile_hud._mobile_autofarm_btn != null:
				app.mobile_hud._mobile_autofarm_btn.disabled = not af_allowed
				app.mobile_hud._mobile_autofarm_btn.text = ("Auto-Feld: AN" if af else "Auto-Feld: AUS") if af_allowed else "Auto-Feld: Gesperrt"
			app.settings._settings_autofarm_on = af
			if app.settings._settings_autofarm_btn != null:
				app.settings._settings_autofarm_btn.disabled = not af_allowed
				app.settings._settings_autofarm_btn.text = ("Weizenfelder automatisch neu aussäen: AN" if af else "Weizenfelder automatisch neu aussäen: AUS") if af_allowed else "Weizenfelder automatisch neu aussäen: Gesperrt"

			var badges := ""
			if god:
				badges += " [GOD]"
			if ster:
				badges += " [FAST]"
			if ch_cnt > 0:
				badges += " [CH:%d]" % ch_cnt

			if not _res_val_labels.is_empty():
				var has_ico = app.theme_loader.has_original_assets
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
							age_text = "→ %s %s" % [_age_short_label(str(rt.Advance)), _progress_text(town.research).split(" · ")[0]]
							break
				(_res_val_labels["age"] as Label).text = age_text + badges
				(_res_val_labels["clock"] as Label).text = "%02d:%02d | %d Pkt" % [mm, ss, int(p.get("score", 0))]
			else:
				app.hud_label.text = "H:%d N:%d G:%d S:%d | %d/%d | %s | %02d:%02d" % [
					int(p["wood"]), int(p["food"]), int(p["gold"]), int(p["stone"]),
					int(p["pop_current"]), int(p["pop_capacity"]),
					_age_short_label(str(p["age"])), mm, ss,
				]
			_refresh_selection_portrait()
			if app.theme_loader.is_sandstone_hud():
				var want_hud_s = app.theme_loader.resolve_original_hud_style_index(str(p.get("civ", "Greek")))
				if want_hud_s != _orig_hud_slices_style:
					_apply_hud_theme_styling()
			if bool(snap.get("finished", false)) or bool(p.get("defeated", false)):
				app.banner_label.visible = false
				app.results._sync_postgame_ui()
			return


func _ensure_hover_rich_label() -> void:
	if app.hover_panel == null or app.hover_label == null or _hover_rtl != null:
		return
	var parent = app.hover_label.get_parent()
	app.hover_label.visible = false
	_hover_rtl = RichTextLabel.new()
	_hover_rtl.bbcode_enabled = true
	_hover_rtl.fit_content = true
	_hover_rtl.scroll_active = false
	_hover_rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hover_rtl.custom_minimum_size = Vector2(240.0, 0.0)
	_hover_rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(_hover_rtl)


func _format_hover_bbcode(raw_tip: String) -> String:
	if raw_tip.is_empty():
		return ""
	var orig = app.theme_loader.is_sandstone_hud()
	var hdr_col := "#6b2b04" if orig else "#f6d776"
	var sep_col := "#8a6d43" if orig else "#6b5a3a"
	var cost_col := "#8a4200" if orig else "#ffcb6b"
	var ok_col := "#0f5c1a" if orig else "#6ee787"
	var warn_col := "#9c1c14" if orig else "#ff7a6b"
	var hint_col := "#1d4f78" if orig else "#8fd3ff"
	var body_col := "#2b1c0e" if orig else "#ede6d6"
	var lines := raw_tip.split("\n")
	var out: Array[String] = []
	for i in range(lines.size()):
		var ln := lines[i].strip_edges()
		if ln.is_empty():
			continue
		var esc := ln.replace("[", "[lb]").replace("]", "[rb]")
		if i == 0:
			var pipe_parts := esc.split(" | ")
			var first_part := pipe_parts[0]
			var paren_i := first_part.find(" (")
			if paren_i > 0 and first_part.ends_with(")"):
				var title_s := first_part.substr(0, paren_i)
				var meta_s := first_part.substr(paren_i + 2, first_part.length() - paren_i - 3)
				out.append("[b][color=%s]%s[/color][/b]" % [hdr_col, title_s])
				out.append("[color=%s]──────────[/color]" % sep_col)
				out.append("[color=%s]%s[/color]" % [body_col, meta_s])
			else:
				out.append("[b][color=%s]%s[/color][/b]" % [hdr_col, first_part])
				if lines.size() > 1 or pipe_parts.size() > 1:
					out.append("[color=%s]──────────[/color]" % sep_col)
			for pi in range(1, pipe_parts.size()):
				var pp := pipe_parts[pi]
				var pcol := hint_col if ("Rechtsklick" in pp or "Linksklick" in pp or "Schicke" in pp) else (warn_col if "Feind" in pp else body_col)
				out.append("[color=%s]• %s[/color]" % [pcol, pp])
		else:
			var lcol := body_col
			if "Gesperrt" in ln or "fehlen" in ln or "Zu wenig" in ln or "Benötigt" in ln or "Noch " in ln:
				lcol = warn_col
			elif ln == "Bereit" or ln.begins_with("✓"):
				lcol = ok_col
			elif "Nahrung" in ln or "Holz" in ln or "Gold" in ln or "Stein" in ln or " · " in ln:
				lcol = cost_col
			elif "Klicken" in ln or "Rechtsklick" in ln:
				lcol = hint_col
			out.append("[color=%s]%s[/color]" % [lcol, esc])
	return "\n".join(out)


static func _strip_stat_tags(raw_tip: String) -> String:
	var out: Array[String] = []
	for ln in raw_tip.split("\n"):
		if ln.begins_with("@stat:"):
			var p := ln.substr(6).split("|")
			if p.size() >= 3:
				out.append("%s: %s" % [p[1], p[2]])
			continue
		out.append(ln)
	return "\n".join(out)


func _populate_hover_rich_text(raw_tip: String, z: float) -> void:
	if _hover_rtl == null:
		return
	_hover_rtl.clear()
	if raw_tip.is_empty():
		return
	var orig = app.theme_loader.is_sandstone_hud()
	var hdr_col := "#6b2b04" if orig else "#f6d776"
	var sep_col := "#8a6d43" if orig else "#6b5a3a"
	var cost_col := "#8a4200" if orig else "#ffcb6b"
	var ok_col := "#0f5c1a" if orig else "#6ee787"
	var warn_col := "#9c1c14" if orig else "#ff7a6b"
	var hint_col := "#1d4f78" if orig else "#8fd3ff"
	var body_col := "#2b1c0e" if orig else "#ede6d6"
	var stat_val_col := "#4a2204" if orig else "#fff2c6"
	var ico_w := int(round(20.0 * z))
	var ico_h := int(round(14.0 * z))

	var lines := raw_tip.split("\n")
	var first_out := true
	for i in range(lines.size()):
		var ln := lines[i].strip_edges()
		if ln.is_empty():
			continue
		if not first_out:
			_hover_rtl.append_text("\n")
		first_out = false
		if ln.begins_with("@stat:"):
			var sp := ln.substr(6).split("|")
			if sp.size() >= 3:
				var ikey := sp[0]
				var slbl := sp[1].replace("[", "[lb]").replace("]", "[rb]")
				var sval := sp[2].replace("[", "[lb]").replace("]", "[rb]")
				var tex := _resolve_hud_icon(ikey) if not ikey.is_empty() else null
				if tex != null:
					_hover_rtl.add_image(tex, ico_w, ico_h, Color.WHITE, INLINE_ALIGNMENT_CENTER)
					_hover_rtl.append_text(" ")
				_hover_rtl.append_text("[color=%s]%s:[/color] [b][color=%s]%s[/color][/b]" % [body_col, slbl, stat_val_col, sval])
			continue
		var esc := ln.replace("[", "[lb]").replace("]", "[rb]")
		if i == 0:
			var pipe_parts := esc.split(" | ")
			var first_part := pipe_parts[0]
			var paren_i := first_part.find(" (")
			if paren_i > 0 and first_part.ends_with(")"):
				var title_s := first_part.substr(0, paren_i)
				var meta_s := first_part.substr(paren_i + 2, first_part.length() - paren_i - 3)
				_hover_rtl.append_text("[b][color=%s]%s[/color][/b]\n[color=%s]──────────[/color]\n[color=%s]%s[/color]" % [hdr_col, title_s, sep_col, body_col, meta_s])
			else:
				_hover_rtl.append_text("[b][color=%s]%s[/color][/b]" % [hdr_col, first_part])
				if lines.size() > 1 or pipe_parts.size() > 1:
					_hover_rtl.append_text("\n[color=%s]──────────[/color]" % sep_col)
			for pi in range(1, pipe_parts.size()):
				var pp := pipe_parts[pi]
				var pcol := hint_col if ("Rechtsklick" in pp or "Linksklick" in pp or "Schicke" in pp) else (warn_col if "Feind" in pp else body_col)
				_hover_rtl.append_text("\n[color=%s]• %s[/color]" % [pcol, pp])
		else:
			var lcol := body_col
			if "Gesperrt" in ln or "fehlen" in ln or "Zu wenig" in ln or "Benötigt" in ln or "Noch " in ln:
				lcol = warn_col
			elif ln == "Bereit" or ln.begins_with("✓"):
				lcol = ok_col
			elif "Nahrung" in ln or "Holz" in ln or "Gold" in ln or "Stein" in ln or " · " in ln:
				lcol = cost_col
			elif "Klicken" in ln or "Rechtsklick" in ln:
				lcol = hint_col
			_hover_rtl.append_text("[color=%s]%s[/color]" % [lcol, esc])


func _update_hover_tooltip() -> void:
	if app._is_touch_ui or app._latest_snapshot.is_empty() or app.renderer.build_ghost_kind >= 0 or app._any_modal_open():
		app.renderer.hovered_entity = {}
		app.hover_panel.visible = false
		return
	var mouse_vp = app.get_viewport().get_mouse_position()
	var hovered = app.get_viewport().gui_get_hovered_control()
	var over_action_btn = (hovered is Button and app.action_grid.is_ancestor_of(hovered))
	var shift_held := Input.is_key_pressed(KEY_SHIFT)
	var now_ms := Time.get_ticks_msec()
	# Only throttle map-entity queries when mouse is stationary & Shift state unchanged; HUD action buttons stay instant!
	if not over_action_btn and shift_held == _last_hover_shift and mouse_vp.distance_squared_to(_last_hover_mouse) < 1.0 and (now_ms - _last_hover_ms) < 90:
		return
	_last_hover_mouse = mouse_vp
	_last_hover_ms = now_ms
	_last_hover_shift = shift_held
	app.renderer.hovered_entity = {}
	var z = app._effective_hud_zoom()
	var vp_h = app.get_viewport_rect().size.y
	var top_h = app.top_bar_bg.offset_bottom if app.top_bar_bg != null else roundf(44.0 * app._hud_bar_zoom())
	var bot_h = -app.bottom_bar.offset_top if app.bottom_bar != null else roundf(188.0 * app._hud_bar_zoom())
	var tip := ""
	if over_action_btn:
		if hovered.has_meta("production"):
			tip = _production_tip(hovered.get_meta("production"))
			if hovered.get_meta("cancel", false):
				tip += "\nKlicken zum Abbrechen · volle Erstattung"
		else:
			tip = str(hovered.get_meta("hud_tip", ""))
	elif mouse_vp.y >= top_h and mouse_vp.y <= vp_h - bot_h:
		# Always update hovered_entity (highlight ring & dynamic cursor),
		# but only show floating map-entity help box while holding Shift!
		var map_tip := _describe_entity_at(app.get_global_mouse_position())
		if shift_held:
			tip = map_tip
	if tip.is_empty():
		app.hover_panel.visible = false
	else:
		app.hover_label.text = _strip_stat_tags(tip)
		_ensure_hover_rich_label()
		if _hover_rtl != null:
			var fs := int(round(13.0 * z))
			_hover_rtl.add_theme_font_size_override("normal_font_size", fs)
			_hover_rtl.add_theme_font_size_override("bold_font_size", fs + 2)
			var max_hw := maxf(240.0, app.get_viewport_rect().size.x * 0.65)
			_hover_rtl.custom_minimum_size = Vector2(clampf(roundf(235.0 * z), 210.0, minf(720.0, max_hw)), 0.0)
			_populate_hover_rich_text(tip, z)
		app.hover_panel.visible = true
		app.hover_panel.move_to_front()
		app.hover_panel.reset_size()
		var vp_sz = app.get_viewport_rect().size
		var ps = app.hover_panel.size
		var hx := clampf(mouse_vp.x + 18.0 * z, 8.0, maxf(8.0, vp_sz.x - ps.x - 10.0))
		var hy := clampf(mouse_vp.y + 16.0 * z, top_h + 4.0, maxf(top_h + 4.0, vp_sz.y - bot_h - ps.y - 6.0))
		app.hover_panel.position = Vector2(hx, hy)


func _format_resource_hover_desc(r_id: int, sp: String, r_kind: String, fallback_rem: int, r_alive: bool, r_hp: int, r_mhp: int) -> String:
	var live_rem = app.bridge.get_resource_remaining(r_id)
	var rem = live_rem if live_rem >= 0 else fallback_rem
	match sp:
		"ResourceBerryBush": return "Beerenstrauch (%d Nahrung)" % rem
		"ResourceGazelle":
			return ("Wilde Gazelle (HP %d/%d | %d Nahrung — Speerjagd, flieht!)" % [r_hp, r_mhp, rem]) if r_alive else ("Gazellen-Kadaver (%d Nahrung — Schlachten!)" % rem)
		"ResourceElephant":
			return ("Wilder Elefant (HP %d/%d | %d Nahrung — Großwild, wehrt sich!)" % [r_hp, r_mhp, rem]) if r_alive else ("Elefanten-Kadaver (%d Nahrung — Schlachten!)" % rem)
		"ResourceLion":
			return ("Wilder Löwe (HP %d/%d | %d Nahrung — Raubtier!)" % [r_hp, r_mhp, rem]) if r_alive else ("Löwen-Kadaver (%d Nahrung — Schlachten!)" % rem)
		"ResourceCrocodile":
			return ("Wildes Krokodil (HP %d/%d | %d Nahrung — Küsten-Raubtier!)" % [r_hp, r_mhp, rem]) if r_alive else ("Krokodil-Kadaver (%d Nahrung — Schlachten!)" % rem)
		"ResourceFish": return "Fischschwarm (%d Nahrung — Arbeiter oder Fischerboot!)" % rem
		"ResourceWhale": return "Wal (%d Nahrung — Tiefsee, Fischerboot!)" % rem
		"ResourceFarmPlot": return "Weizenfeld (%d Nahrung)" % rem
		"ResourceTree": return "Wald / Baum (%d Holz)" % rem
		"ResourceTreeStump": return "Baumstumpf — Begehbar & bebaubar"
		"ResourceGoldMine": return "Goldmine (%d Gold)" % rem
		"ResourceStoneMine": return "Steinbruch (%d Stein)" % rem
		_: return "%s (%d)" % [r_kind, rem]


static func _fmt_de_num(val: float) -> String:
	var rounded := snappedf(val, 0.1)
	if absf(rounded - roundf(rounded)) < 0.05:
		return str(int(roundf(rounded)))
	return ("%.1f" % rounded).replace(".", ",")


static func _format_unit_stat_lines(hp_val: String, atk: int, armor: int, r_armor: int, reload_ms: int, range_milli: int, speed_milli: int = 0, los_val: int = 0) -> Array[String]:
	var lines: Array[String] = []
	if not hp_val.is_empty():
		lines.append("@stat:stat_hp|Lebenspunkte|%s" % hp_val)
	if atk > 0:
		lines.append("@stat:stat_attack|Angriff|%d" % atk)
	lines.append("@stat:stat_armor|Abwehr|%d" % armor)
	lines.append("@stat:stat_shield|Schild|%d" % r_armor)
	if atk > 0 and reload_ms > 0:
		lines.append("@stat:stat_time|Schlagfolge|%s s" % _fmt_de_num(float(reload_ms) / 1000.0))
	if range_milli > 1500:
		lines.append("@stat:stat_range|Reichweite|%s" % _fmt_de_num(float(range_milli) / 1000.0))
	if speed_milli > 0:
		lines.append("@stat:stat_speed|Tempo|%s" % _fmt_de_num(float(speed_milli) / 1000.0))
	if los_val > 0:
		lines.append("@stat:stat_los|Sichtweite|%d" % los_val)
	return lines


func _describe_entity_at(world_pos: Vector2, touch_mode: bool = false) -> String:
	var tile = app.renderer.iso_to_tile_elevated(world_pos)
	# Never leak terrain, hills, units, resources, artifacts, or buildings inside unexplored black shroud!
	if not app.controls._is_tile_explored(tile):
		return ""
	var local_team = app._local_player_team()
	var unit_r = app.controls._touch_unit_hit_radius() if touch_mode else 26.0
	var res_r = app.controls._touch_resource_hit_radius() if touch_mode else 32.0
	for u in app._latest_snapshot.get("units", []):
		var u_tx := int(floor(float(u["pos_x_milli"]) / 1000.0))
		var u_ty := int(floor(float(u["pos_y_milli"]) / 1000.0))
		var enemy = app._player_team(int(u["owner"])) != local_team
		if enemy and not app.controls._is_tile_visible(Vector2i(u_tx, u_ty)):
			continue
		var upos = app.renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		if upos.distance_to(world_pos) <= unit_r:
			if not touch_mode:
				app.renderer.hovered_entity = {
					"kind": "unit",
					"id": int(u["id"]),
					"color": Color(1.0, 0.28, 0.22, 0.95) if enemy else Color(0.95, 0.95, 0.45, 0.85),
				}
			var suffix := (" | Feind" if touch_mode else " | Rechtsklick: Angreifen / Bekehren") if enemy else ""
			var extra := ""
			if int(u.get("passengers", 0)) > 0:
				extra += " | Passagiere: %d/5" % int(u["passengers"])
			if u.get("carrying") != null and int(u.get("carry_amount", 0)) > 0:
				extra += " | Trägt %d %s" % [int(u["carry_amount"]), str(u["carrying"])]
			if str(u["kind"]) == "Priest":
				extra += " | Glaube: %d%%" % int(round(float(u.get("faith", 1000)) / 10.0))
			var uname := str(u.get("display_name", str(u["kind"])))
			var u_lines: Array[String] = ["%s (%s)%s%s" % [uname, str(u.get("stance", "Aggressive")), extra, suffix]]
			u_lines.append_array(_format_unit_stat_lines(
				"%d / %d" % [int(u["hp"]), int(u["max_hp"])],
				int(u.get("attack", 0)),
				int(u.get("armor", 0)),
				int(u.get("ranged_armor", 0)),
				int(u.get("reload_ms", 0)),
				int(u.get("range_milli", 0)),
				int(u.get("speed_milli", 0))
			))
			var res_txt := "\n".join(u_lines)
			return _strip_stat_tags(res_txt) if touch_mode else res_txt

	# 1. Dynamic resources (wildlife, fish, whales, farms — tiny list!)
	for r in app._latest_snapshot.get("resources", []):
		var rt: Dictionary = r["tile"]
		var r_tile := Vector2i(int(rt["x"]), int(rt["y"]))
		var sp := str(r.get("sprite", ""))
		var r_is_hunt := bool(r.get("is_huntable", false))
		if (r_is_hunt and not app.controls._is_tile_visible(r_tile)) or (not r_is_hunt and not app.controls._is_tile_explored(r_tile)):
			continue
		var rx := float(r.get("pos_x_milli", int(rt["x"]) * 1000 + 500)) / 1000.0
		var ry := float(r.get("pos_y_milli", int(rt["y"]) * 1000 + 500)) / 1000.0
		var rpos = app.renderer.tile_to_iso_elevated(rx, ry)
		var is_farm_hit := sp == "ResourceFarmPlot" and absi(tile.x - int(rt["x"])) <= 1 and absi(tile.y - int(rt["y"])) <= 1
		if is_farm_hit or rpos.distance_to(world_pos) <= res_r or (int(rt["x"]) == tile.x and int(rt["y"]) == tile.y):
			var r_alive := bool(r.get("alive", false))
			if not touch_mode and sp != "ResourceTreeStump":
				var is_predator := r_alive and sp in ["ResourceLion", "ResourceCrocodile", "ResourceElephant"]
				app.renderer.hovered_entity = {
					"kind": "resource",
					"id": int(r["id"]),
					"color": Color(1.0, 0.34, 0.22, 0.95) if is_predator else Color(1.0, 0.86, 0.28, 0.92),
				}
			return _format_resource_hover_desc(int(r["id"]), sp, str(r.get("kind", "")), int(r.get("remaining", 0)), r_alive, int(r.get("hp", 0)), int(r.get("max_hp", 0)))

	# 2. Static resources via O(1) spatial chunk lookup (eliminates 5,000+ per-frame tree scan on huge maps!)
	var sr = app.renderer.find_nearest_static_resource(world_pos, res_r, tile)
	if not sr.is_empty():
		var sr_sp := str(sr.get("sprite", ""))
		var sr_id := int(sr.get("id", -1))
		if not touch_mode and sr_sp != "ResourceTreeStump" and sr_id >= 0:
			app.renderer.hovered_entity = {
				"kind": "resource",
				"id": sr_id,
				"color": Color(1.0, 0.86, 0.28, 0.92),
			}
		return _format_resource_hover_desc(sr_id, sr_sp, str(sr.get("kind", "")), int(sr.get("remaining", 0)), false, 0, 0)

	for a in app._latest_snapshot.get("artifacts", []):
		var ax := float(a.get("pos_x_milli", int(a["tile"]["x"]) * 1000 + 500)) / 1000.0
		var ay := float(a.get("pos_y_milli", int(a["tile"]["y"]) * 1000 + 500)) / 1000.0
		if not app.controls._is_tile_explored(Vector2i(int(floor(ax)), int(floor(ay)))):
			continue
		var apos = app.renderer.tile_to_iso_elevated(ax, ay)
		if apos.distance_to(world_pos) <= res_r:
			if not touch_mode:
				app.renderer.hovered_entity = {"kind": "artifact", "id": int(a["id"]), "color": Color(1.0, 0.88, 0.25, 0.95)}
			var a_owner = a.get("owner", null)
			if a_owner == null:
				return "Antikes Artefakt (Neutral) — Schicke eine Einheit hin, um es zu übernehmen!"
			var owner_pid := int(a_owner)
			var owner_name := "Spieler %d" % (owner_pid + 1)
			for p in app._latest_snapshot.get("players", []):
				if int(p["player_id"]) == owner_pid:
					owner_name = str(p.get("username", owner_name))
					break
			if owner_pid == app.bridge.get_local_player_id():
				return "Antikes Artefakt (%s) — Linksklick: Auswählen | Rechtsklick: Rollen / Auf Transportschiff verladen" % owner_name
			return "Antikes Artefakt (Besitzer: %s) — Schicke eine Einheit hin zum Erobern!" % owner_name

	for rn in app._latest_snapshot.get("ruins", []):
		var rnt: Dictionary = rn["tile"]
		var rnpos = app.renderer.tile_to_iso_elevated(float(rnt["x"]) + 0.5, float(rnt["y"]) + 0.5)
		if rnpos.distance_to(world_pos) <= res_r:
			if not touch_mode:
				app.renderer.hovered_entity = {"kind": "ruin", "id": int(rn["id"]), "color": Color(1.0, 0.88, 0.25, 0.95)}
			var rn_owner = rn.get("owner", null)
			if rn_owner == null:
				return "Antike Ruine (Neutral) — Schicke eine Einheit hin zum Erobern!"
			var r_pid := int(rn_owner)
			var r_name := "Spieler %d" % (r_pid + 1)
			for p in app._latest_snapshot.get("players", []):
				if int(p["player_id"]) == r_pid:
					r_name = str(p.get("username", r_name))
					break
			return "Antike Ruine (Besitzer: %s) — Alle Ruinen halten startet den Sieg-Countdown!" % r_name

	for b in app._latest_snapshot.get("buildings", []):
		var bt: Dictionary = b["tile"]
		var fp := float(b.get("footprint", 2))
		var b_off := (fp - 1.0) * 0.5
		var bpos = app.renderer.tile_to_iso_elevated(float(bt["x"]) + b_off, float(bt["y"]) + b_off)
		if bpos.distance_to(world_pos) <= maxf(fp * 24.0, unit_r):
			var enemy = app._player_team(int(b["owner"])) != local_team
			if not touch_mode:
				app.renderer.hovered_entity = {
					"kind": "building",
					"id": int(b["id"]),
					"color": Color(1.0, 0.28, 0.22, 0.95) if enemy else Color(0.95, 0.90, 0.35, 0.85),
				}
			var hint := ""
			if not touch_mode:
				hint = " | Rechtsklick: Angreifen" if enemy else (" | Rechtsklick mit Arbeiter: Reparieren" if int(b["hp"]) < int(b["max_hp"]) else "")
			elif enemy:
				hint = " | Feind"
			return "%s (HP %d/%d)%s" % [str(b["kind"]), int(b["hp"]), int(b["max_hp"]), hint]

	var ttype = app.renderer.tile_type_at(tile.x, tile.y)
	if ttype == 5:
		return "Wasserfurt (Flachwasser) — Begehbar für Landtruppen & befahrbar für Schiffe"

	var elev = app.renderer.elevation_at(tile.x, tile.y)
	if elev > 0:
		return "Hügel (Höhe +%d) — +50%% Bergab-Kampfbonus, langsamer bergauf" % elev

	return ""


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
	match app.theme_loader.active_theme:
		ThemeLoader.THEME_ORIGINAL: return "1997"
		ThemeLoader.THEME_ORIGINAL_HD: return "1997 HD"
		ThemeLoader.THEME_HQ: return "HQ"
		_: return "Pixel"


func _rebuild_action_panel(force: bool) -> void:
	var ctx := "none"
	var selected_b: Dictionary = {}
	var production_json := "[]"
	var me = app._local_player_dict()
	var my_techs: Array = me.get("techs", [])

	if app.bridge.is_replay_active():
		ctx = "replay_observer"
	elif not app.renderer.selected_unit_ids.is_empty():
		var sel_art = app.controls._selected_artifact_ids()
		if not app.controls._selected_villager_ids().is_empty():
			var completed := 0
			for b in app._latest_snapshot.get("buildings", []):
				if int(b.owner) == app.bridge.get_local_player_id() and int(b.build_percent) == 100:
					completed += 1
			ctx = "villager:%s:%d:%s:%s:%d:%d:%d:%d:%d" % [str(app.renderer.selected_unit_ids), _build_page, str(me.get("age", "")), str(me.get("civ", "")), completed, my_techs.size(), int(me.get("wood", 0)), int(me.get("stone", 0)), int(me.get("gold", 0))]
		elif not app.controls._selected_unit_ids_of("Priest").is_empty():
			ctx = "priest:%d" % app.renderer.selected_unit_ids.size()
		elif not app.controls._selected_unit_ids_of("TransportShip").is_empty():
			ctx = "transport:%d" % app.renderer.selected_unit_ids.size()
		elif not app.controls._selected_unit_ids_of("TradeBoat").is_empty():
			var tr_res := "Wood"
			var tr_ids = app.controls._selected_unit_ids_of("TradeBoat")
			for u in app._latest_snapshot.get("units", []):
				if int(u["id"]) == tr_ids[0]:
					tr_res = str(u.get("trade_resource", "Wood"))
					break
			ctx = "trader:%d:%s" % [app.renderer.selected_unit_ids.size(), tr_res]
		elif not sel_art.is_empty() and sel_art.size() == app.renderer.selected_unit_ids.size():
			ctx = "artifact:%d" % sel_art.size()
		else:
			ctx = "military:%d" % app.renderer.selected_unit_ids.size()
	elif app.renderer.selected_building_id >= 0:
		for b in app._latest_snapshot.get("buildings", []):
			if int(b["id"]) == app.renderer.selected_building_id:
				selected_b = b
				production_json = app.bridge.get_production_json(int(b.id))
				ctx = "building:%d:%d:%s:%d:%s" % [int(b.id), int(b.build_percent), str(b.train_queue), my_techs.size(), production_json]
				break

	if not force and ctx == _last_action_context:
		return
	_last_action_context = ctx

	for child in app.action_grid.get_children():
		child.queue_free()

	var packed_sel := PackedInt32Array(app.renderer.selected_unit_ids)

	if ctx == "replay_observer":
		app.selection_label.text = "Replay — Beobachter-Modus"
		app.hint_label.text = "Freie Kamera & Einheiten-Inspektion (1x–8x Vorspulen oben)."
		return

	if ctx.begins_with("villager:"):
		app.selection_label.text = "Dorfbewohner (%d) — %s" % [app.renderer.selected_unit_ids.size(), "Wirtschaft & Hafen" if _build_page == 0 else "Militär & Verteidigung"]
		app.hint_label.text = "Tippe Ressource zum Sammeln oder wähle Bauwerk." if app._is_touch_ui else "Rechtsklick: Sammeln/Jagen/Bauen | [Del] Auflösen"
		_add_action_button(
			">> Militär" if _build_page == 0 else "<< Wirtschaft",
			func() -> void:
				_build_page = 1 - _build_page
				_rebuild_action_panel(true),
			"cmd_next" if _build_page == 0 else "cmd_back",
			"Wechselt zwischen Wirtschafts- und Militärgebäuden"
		)
		var menu := BUILD_ECON if _build_page == 0 else BUILD_MIL
		for binfo in menu:
			var idx: int = int(binfo["idx"])
			var fp: int = int(binfo["fp"])
			var base_lbl := _format_action_label(str(binfo["label"]))
			var base_tip := str(binfo.get("tip", ""))
			var status_raw = app.bridge.get_building_status_json(idx)
			var status_obj = JSON.parse_string(status_raw) if not status_raw.is_empty() else {}
			if not (status_obj is Dictionary):
				status_obj = {}
			var real_cost: Dictionary = status_obj.get("cost", {})
			base_lbl += "\n" + _cost_text(real_cost, false, true)
			var can_build := bool(status_obj.get("can_build", true))
			var locked_age := bool(status_obj.get("locked_age", false))
			var locked_prereq := bool(status_obj.get("locked_prereq", false))
			var affordable := bool(status_obj.get("affordable", true))
			var reason := str(status_obj.get("reason", ""))
			var req_age := str(status_obj.get("required_age", ""))
			var miss_pr := str(status_obj.get("missing_prereq", ""))
			var btn := Button.new()
			var tile_sz := _action_tile_size()
			btn.custom_minimum_size = tile_sz
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if app._is_touch_ui else Control.SIZE_SHRINK_BEGIN
			var disp_lbl := base_lbl
			var disp_tip := "%s\n%s\n%s" % [base_lbl.split("\n")[0], _cost_text(real_cost), base_tip]
			if locked_age or locked_prereq:
				var req_parts: Array[String] = []
				if locked_age and not req_age.is_empty():
					req_parts.append(_age_short_label(req_age))
				if locked_prereq and not miss_pr.is_empty():
					req_parts.append(_building_german_name(miss_pr))
				disp_lbl = "✕ " + base_lbl.split("\n")[0] + ("\n" + " + ".join(req_parts) if not req_parts.is_empty() else "")
				disp_tip = "%s\nGesperrt: %s" % [disp_tip, reason if not reason.is_empty() else " + ".join(req_parts)]
			elif not affordable:
				disp_lbl = base_lbl
				disp_tip = "%s\nZu wenig Rohstoffe: %s" % [disp_tip, reason]
			btn.text = disp_lbl
			_style_hud_action_button(btn, str(binfo.get("icon", "")), disp_tip)
			var orig_hud = app.theme_loader.is_sandstone_hud()
			if locked_age or locked_prereq:
				if orig_hud:
					btn.add_theme_stylebox_override("normal", app._make_button_style(Color(0.70, 0.63, 0.50, 0.94), Color(0.42, 0.32, 0.18, 0.92), 2, 4, 4))
					btn.add_theme_stylebox_override("hover", app._make_button_style(Color(0.70, 0.63, 0.50, 0.94), Color(0.42, 0.32, 0.18, 0.92), 2, 4, 4))
					btn.add_theme_color_override("font_color", Color(0.24, 0.17, 0.09))
					btn.modulate = Color(0.84, 0.80, 0.74, 0.92)
				else:
					btn.add_theme_stylebox_override("normal", app._make_button_style(Color(0.16, 0.14, 0.12, 0.90), Color(0.46, 0.40, 0.32, 0.88), 2, 4, 4))
					btn.add_theme_stylebox_override("hover", app._make_button_style(Color(0.22, 0.19, 0.15, 0.95), Color(0.72, 0.58, 0.34, 0.95), 2, 4, 4))
					btn.add_theme_color_override("font_color", Color(0.84, 0.80, 0.72))
					btn.modulate = Color(0.82, 0.80, 0.76, 0.90)
				_add_tile_corner_badge(btn, "✕", Color(0.95, 0.88, 0.72))
			elif not affordable:
				var u_bg := UiThemeManagerScript.unaffordable_bg(orig_hud, app.settings._colorblind_mode)
				var u_bd := UiThemeManagerScript.unaffordable_border(orig_hud, app.settings._colorblind_mode)
				var u_exp := UiThemeManagerScript.HOVER_EXPAND_PX if orig_hud else 0.0
				btn.add_theme_stylebox_override("normal", UiThemeManagerScript.make_flat(u_bg, u_bd, 3, 4, 4, 4, 0.0))
				btn.add_theme_stylebox_override("hover", UiThemeManagerScript.make_flat(u_bg if orig_hud else u_bg.lightened(0.08), u_bd, 3, 4, 4, 4, u_exp))
				btn.add_theme_stylebox_override("pressed", UiThemeManagerScript.make_flat(u_bg.darkened(0.10), u_bd, 3, 4, 4, 4, 0.0))
				btn.add_theme_stylebox_override("focus", UiThemeManagerScript.make_flat(u_bg, u_bd, 3, 4, 4, 4, 0.0))
				btn.add_theme_color_override("font_color", Color(0.06, 0.14, 0.32) if (app.settings._colorblind_mode and orig_hud) else (Color(0.42, 0.06, 0.02) if orig_hud else Color(0.92, 0.96, 1.0)))
				_add_tile_corner_badge(btn, "!", UiThemeManagerScript.unaffordable_badge(app.settings._colorblind_mode))
			if app._is_touch_ui:
				btn.mouse_filter = Control.MOUSE_FILTER_PASS
				_bind_action_help(btn, disp_tip)
			var click_can := can_build
			btn.pressed.connect(func() -> void:
				if btn.get_meta("help_shown", false):
					return
				if click_can:
					app.audio_mgr.play_sfx("UiClick")
					app.controls._begin_build_ghost(idx, fp)
				else:
					app.audio_mgr.play_sfx("UiError")
					_show_toast(disp_tip)
			)
			app.action_grid.add_child(btn)
		if app._is_touch_ui:
			_add_action_button("Stopp", func() -> void: app.bridge.issue_stop_units(packed_sel), "cmd_stop")
			var del_txt := "Sicher?\nLöschen" if Time.get_ticks_msec() <= app.controls._delete_confirm_until_ms else "Löschen"
			_add_action_button(del_txt, func() -> void: app.controls._trigger_delete_selected_with_confirm(), "cmd_delete")
	elif ctx.begins_with("priest:"):
		app.selection_label.text = "Priester (%d)" % app.renderer.selected_unit_ids.size()
		app.hint_label.text = "Tippe verwundeten Freund = Heilen | Feind = Bekehren" if app._is_touch_ui else "Rechtsklick Freund = Heilen | Feind = Bekehren (Wololo!)"
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: app.bridge.issue_stop_units(packed_sel), "cmd_stop")
		_add_action_button(_format_action_label("Patrouille [P]"), func() -> void: app.controls._command_mode = "patrol", "cmd_patrol")
		if app._is_touch_ui:
			var del_txt := "Sicher?\nLöschen" if Time.get_ticks_msec() <= app.controls._delete_confirm_until_ms else "Löschen"
			_add_action_button(del_txt, func() -> void: app.controls._trigger_delete_selected_with_confirm(), "cmd_delete")
	elif ctx.begins_with("transport:"):
		app.selection_label.text = "Transportschiff (%d)" % app.renderer.selected_unit_ids.size()
		app.hint_label.text = "Landeinheit wählen & Schiff antippen zum Einsteigen | 'Ausladen' für Küste" if app._is_touch_ui else "Landeinheiten rechtsklicken auf Schiff | 'Ausladen' für Küste"
		_add_action_button("Truppen\nausladen", func() -> void: app.controls._command_mode = "unload", "cmd_unload")
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: app.bridge.issue_stop_units(packed_sel), "cmd_stop")
		if app._is_touch_ui:
			var del_txt := "Sicher?\nLöschen" if Time.get_ticks_msec() <= app.controls._delete_confirm_until_ms else "Löschen"
			_add_action_button(del_txt, func() -> void: app.controls._trigger_delete_selected_with_confirm(), "cmd_delete")
	elif ctx.begins_with("trader:"):
		var tr_cur := ctx.split(":")[2] if ctx.split(":").size() > 2 else "Wood"
		app.selection_label.text = "Handelsboot (%d)" % app.renderer.selected_unit_ids.size()
		app.hint_label.text = "Tippe fremden/eigenen Hafen für Handelsroute | Fracht wählen" if app._is_touch_ui else "Rechtsklick auf fremden oder zweiten eigenen Hafen = Handelsroute | Fracht wählen"
		_add_action_button(("✓ Holz" if tr_cur == "Wood" else "Holz") + "\nhandeln", func() -> void:
			app.bridge.issue_set_trade_resource(packed_sel, 1)
			_rebuild_action_panel(true), "res_wood", "20 Holz gegen Gold am Zielhafen tauschen (Original 1997)")
		_add_action_button(("✓ Nahrung" if tr_cur == "Food" else "Nahrung") + "\nhandeln", func() -> void:
			app.bridge.issue_set_trade_resource(packed_sel, 0)
			_rebuild_action_panel(true), "res_food", "20 Nahrung gegen Gold am Zielhafen tauschen (Original 1997)")
		_add_action_button(("✓ Stein" if tr_cur == "Stone" else "Stein") + "\nhandeln", func() -> void:
			app.bridge.issue_set_trade_resource(packed_sel, 2)
			_rebuild_action_panel(true), "res_stone", "20 Stein gegen Gold am Zielhafen tauschen (Original 1997)")
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: app.bridge.issue_stop_units(packed_sel), "cmd_stop")
		if app._is_touch_ui:
			var del_txt := "Sicher?\nLöschen" if Time.get_ticks_msec() <= app.controls._delete_confirm_until_ms else "Löschen"
			_add_action_button(del_txt, func() -> void: app.controls._trigger_delete_selected_with_confirm(), "cmd_delete")
	elif ctx.begins_with("artifact:"):
		app.selection_label.text = "Antikes Artefakt (%d)" % app.renderer.selected_unit_ids.size()
		app.hint_label.text = "Tippe Ziel zum Rollen | Tippe eigenes Transportschiff zum Verschiffen!" if app._is_touch_ui else "Rechtsklick: Rollen auf Rädern | Rechtsklick auf Transportschiff: Verschiffen"
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: app.bridge.issue_stop_units(packed_sel), "cmd_stop")
	elif ctx.begins_with("military:"):
		app.selection_label.text = "Militär / Flotte (%d)" % app.renderer.selected_unit_ids.size()
		app.hint_label.text = "Tippe Boden = Marsch | Feind = Angriff | Doppel-Tippen = Alle" if app._is_touch_ui else "[A] Angriff-Marsch | [P] Patrouille | [S] Stopp | [Strg+1..9] Gruppe"
		_add_action_button(_format_action_label("Angriff [A]"), func() -> void: app.controls._command_mode = "attack_move", "cmd_attack", "Angriffs-Marsch: greift Gegner auf dem Weg automatisch an")
		_add_action_button(_format_action_label("Patrouille [P]"), func() -> void: app.controls._command_mode = "patrol", "cmd_patrol", "Patrouille zwischen Startpunkt und Zielpunkt")
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: app.bridge.issue_stop_units(packed_sel), "cmd_stop")
		_add_action_button("Aggressiv", func() -> void: app.bridge.issue_set_stance(packed_sel, 0), "stat_attack", "Haltung: Aggressiv (verfolgt Feinde in Sichtweite)")
		_add_action_button("Defensiv", func() -> void: app.bridge.issue_set_stance(packed_sel, 1), "stat_shield", "Haltung: Defensiv (verteidigt nahe Umgebung)")
		_add_action_button("Standhaft", func() -> void: app.bridge.issue_set_stance(packed_sel, 2), "stat_armor", "Haltung: Standhaft (hält Position)")
		_add_action_button("Kein Angr.", func() -> void: app.bridge.issue_set_stance(packed_sel, 3), "cmd_stop", "Haltung: Kein automatischer Angriff")
		if app._is_touch_ui:
			var del_txt := "Sicher?\nAuflösen" if Time.get_ticks_msec() <= app.controls._delete_confirm_until_ms else "Auflösen"
			_add_action_button(del_txt, func() -> void: app.controls._trigger_delete_selected_with_confirm(), "cmd_delete")
	elif ctx.begins_with("building:") and not selected_b.is_empty():
		var bkind := str(selected_b["kind"])
		var bid := int(selected_b["id"])
		var bpct := int(selected_b.get("build_percent", 100))
		var qlen := int(selected_b.get("queue_len", 0))
		app.selection_label.text = "%s (%d/%d HP | Bau %d%%)" % [
			_building_german_name(bkind), int(selected_b["hp"]), int(selected_b["max_hp"]), bpct
		]
		if bpct < 100:
			app.hint_label.text = "Im Bau — weitere Dorfbewohner beschleunigen den Bau."
			if app._is_touch_ui:
				var del_txt := "Sicher?\nAbreißen" if Time.get_ticks_msec() <= app.controls._delete_confirm_until_ms else "Abreißen"
				_add_action_button(del_txt, func() -> void: app.controls._trigger_delete_selected_with_confirm(), "cmd_delete")
			_sync_action_grid_columns()
			_refresh_selection_portrait()
			return
		app.hint_label.text = "Tippe 'Sammelpunkt' für Zielpunkt." if app._is_touch_ui else "Rechtsklick setzt Sammelpunkt | Queue: %d | [Del] Abreißen" % qlen
		var tq: Array = selected_b.get("train_queue", [])
		if not tq.is_empty():
			var grp_start := 0
			while grp_start < tq.size():
				var qitem: Dictionary = tq[grp_start] if tq[grp_start] is Dictionary else {}
				var qname := str(qitem.get("kind", str(tq[grp_start])))
				var grp_end := grp_start
				while grp_end + 1 < tq.size():
					var nitem: Dictionary = tq[grp_end + 1] if tq[grp_end + 1] is Dictionary else {}
					var nname := str(nitem.get("kind", str(tq[grp_end + 1])))
					if nname != qname:
						break
					grp_end += 1
				var gcnt := grp_end - grp_start + 1
				var prog_txt := ""
				if grp_start == 0:
					var pct := int(selected_b.get("train_percent", qitem.get("percent", 0)))
					if pct > 0:
						prog_txt = " (%d%%)" % pct
				var chip_lbl := ("%dx %s%s" % [gcnt, qname, prog_txt]) if gcnt > 1 else ("%s%s" % [qname, prog_txt])
				var cancel_idx := grp_end
				var q_badge := ("%d" % gcnt) if gcnt > 1 else ""
				_add_action_button(chip_lbl, func() -> void: app.bridge.issue_cancel_train(bid, cancel_idx), _unit_kind_to_icon(qname), "Klick bricht letzte Einheit dieser Gruppe ab (100% Erstattung)", q_badge)
				grp_start = grp_end + 1
		elif qlen > 0:
			_add_action_button("Abbruch\n(100% Zur.)", func() -> void: app.bridge.issue_cancel_train(bid, 0), "cmd_delete", "Bricht aktuelles Training ab und erstattet Rohstoffe")
		var rows: Array = JSON.parse_string(production_json)
		for row in rows:
			if row.status in ["Done", "Unavailable"]:
				continue
			# Show the next step of each line. Later steps are in the full tree.
			if row.has("tech") and not row.missing.is_empty():
				var same_line := rows.any(func(r): return row.missing.has(r.name) and r.has("tech"))
				if same_line:
					continue
			_add_production_button(bid, row)
		if bkind == "Market" and int(selected_b.owner) == app.bridge.get_local_player_id():
			var sale := 85 if my_techs.has("Coinage") else 75
			var purchase := 115 if my_techs.has("Coinage") else 125
			_add_action_button("100H→%dG" % sale, func() -> void: app.bridge.issue_market_trade(1, 2, 100), "trade_wood_gold", "100 Holz für %d Gold verkaufen" % sale)
			_add_action_button("100N→%dG" % sale, func() -> void: app.bridge.issue_market_trade(0, 2, 100), "trade_food_gold", "100 Nahrung für %d Gold verkaufen" % sale)
			_add_action_button("%dG→100N" % purchase, func() -> void: app.bridge.issue_market_trade(2, 0, 100), "trade_gold_food", "100 Nahrung für %d Gold kaufen" % purchase)
			_add_action_button("%dG→100H" % purchase, func() -> void: app.bridge.issue_market_trade(2, 1, 100), "trade_gold_wood", "100 Holz für %d Gold kaufen" % purchase)
		if app._is_touch_ui:
			if bkind in ["TownCenter", "Barracks", "ArcheryRange", "Stable", "Dock", "Academy", "Temple", "SiegeWorkshop"]:
				_add_action_button("Sammelpunkt", func() -> void: app.controls._command_mode = "rally", "cmd_rally")
			var del_b_txt := "Sicher?\nAbreißen" if Time.get_ticks_msec() <= app.controls._delete_confirm_until_ms else "Abreißen"
			_add_action_button(del_b_txt, func() -> void: app.controls._trigger_delete_selected_with_confirm(), "cmd_delete")
	else:
		if app._is_touch_ui:
			app.selection_label.text = "Touch-Steuerung aktiv"
			app.hint_label.text = "1 Finger: Karte | 2 Finger: Zoom | Tippen: Wählen & Befehle"
		else:
			app.selection_label.text = "Bereit — Einheit oder Gebäude anklicken"
			app.hint_label.text = "[.] Freier Arbeiter | [H] Basis | [Enter] Chat | [ESC] Pause"
	_sync_action_grid_columns()
	_refresh_selection_portrait()


func _building_german_name(bkind: String) -> String:
	match bkind:
		"TownCenter": return "Dorfzentrum"
		"House": return "Haus"
		"Granary": return "Kornspeicher"
		"StoragePit": return "Lagergrube"
		"Barracks": return "Kaserne"
		"ArcheryRange": return "Schießanlage"
		"Stable": return "Stall"
		"WatchTower": return "Wachturm"
		"Market": return "Marktplatz"
		"Farm": return "Weizenfeld"
		"StoneWall": return "Steinmauer"
		"Temple": return "Tempel"
		"Academy": return "Akademie"
		"SiegeWorkshop": return "Belagerungswerkstatt"
		"GovernmentCenter": return "Regierungszentrum"
		"Wonder": return "Weltwunder"
		"Dock": return "Hafen"
		_: return bkind


func _format_action_label(raw_label: String) -> String:
	if not app._is_touch_ui:
		return raw_label
	var out := raw_label
	for tag in [" [F]", " [Q]", " [G]", " [E]", " [D]", " [M]", " [B]", " [R]", " [T]", " [W]", " [X]", " [A]", " [P]", " [S]", " [V]", " [U]"]:
		out = out.replace(tag, "")
	return out


func _action_tile_size() -> Vector2:
	if app._is_touch_ui:
		var z = app._effective_hud_zoom()
		return Vector2(roundf(114.0 * z), roundf(48.0 * z))
	# Authentic 1997 proportions: large icon-first square tiles, STRICTLY max 2 rows inside BottomBar!
	# Scales linearly with HUD zoom all the way up to 200% (3.00x) with no premature 114px cap!
	var bar_z = app._hud_bar_zoom()
	var bot_h = -app.bottom_bar.offset_top if (app.bottom_bar != null and app.bottom_bar.offset_top < -100.0) else roundf(188.0 * bar_z)
	var eff_z = bot_h / 188.0
	var s := clampf(floorf((bot_h - roundf(28.0 * eff_z)) * 0.5), 54.0, 260.0)
	return Vector2(s, s)


func _sync_action_grid_columns() -> void:
	if app.action_grid == null:
		return
	if app._is_touch_ui:
		# The mobile layout chooses three or four columns from the safe area.
		return
	# Count live non-queued-for-deletion children so we keep at most 2 stacked rows!
	var cnt := 0
	for ch in app.action_grid.get_children():
		if not ch.is_queued_for_deletion():
			cnt += 1
	app.action_grid.columns = maxi(5, int(ceil(float(cnt) / 2.0)))


func _add_tile_corner_badge(btn: Button, badge_text: String, badge_col: Color) -> void:
	if app._is_touch_ui or badge_text.is_empty():
		return
	var z = app._effective_hud_zoom()
	var b := Label.new()
	b.text = badge_text
	b.set_meta("_tile_badge", true)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.anchor_left = 1.0
	b.anchor_right = 1.0
	b.anchor_top = 0.0
	b.anchor_bottom = 0.0
	b.offset_left = -roundf(42.0 * z)
	b.offset_right = -roundf(3.0 * z)
	b.offset_top = roundf(1.0 * z)
	b.offset_bottom = roundf(30.0 * z)
	b.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	b.add_theme_font_size_override("font_size", int(round(18.0 * z)))
	b.add_theme_color_override("font_color", badge_col)
	b.add_theme_color_override("font_outline_color", Color(0.03, 0.02, 0.01, 0.98))
	b.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.90))
	b.add_theme_constant_override("outline_size", maxi(3, int(round(3.5 * z))))
	b.add_theme_constant_override("shadow_offset_x", 1)
	b.add_theme_constant_override("shadow_offset_y", 1)
	btn.add_child(b)


static func _age_str_to_idx(age_s: String) -> int:
	match age_s:
		"Tool": return 1
		"Bronze": return 2
		"Iron": return 3
		_: return 0


func _resolve_hud_icon(icon_key: String, owner_id: int = -1) -> Texture2D:
	if icon_key.is_empty():
		return null
	if icon_key.begins_with("bldg_"):
		var p: Dictionary = app._local_player_dict()
		if owner_id >= 0:
			for cand in app._latest_snapshot.get("players", []):
				if int(cand.get("player_id", -1)) == owner_id:
					p = cand
					break
		var age_i := _age_str_to_idx(str(p.get("age", "Stone")))
		var civ_s := str(p.get("civ", "Greek"))
		var p_slot := int(p.get("color_id", p.get("color_slot", int(p.get("player_id", 0)) % 8)))
		var tier_ov := -1
		if icon_key == "bldg_watch_tower":
			var ptechs: Array = p.get("techs", [])
			tier_ov = 3 if ptechs.has("BallistaTower") else (2 if ptechs.has("GuardTower") else (1 if ptechs.has("SentryTower") else 0))
		elif icon_key == "bldg_stone_wall":
			var ptechs: Array = p.get("techs", [])
			tier_ov = 2 if ptechs.has("FortifiedWall") else (1 if ptechs.has("MediumWall") else 0)
		return app.theme_loader.get_building_icon(icon_key, age_i, civ_s, p_slot, tier_ov)
	return app.theme_loader.get_icon(icon_key)


func _style_hud_action_button(btn: Button, icon_key: String, tip: String) -> void:
	var has_icon := false
	if not icon_key.is_empty():
		var tex := _resolve_hud_icon(icon_key)
		if tex != null:
			btn.icon = tex
			btn.expand_icon = true
			has_icon = true
	var orig_label := btn.text.strip_edges()
	var full_tip := tip
	if not orig_label.is_empty():
		var clean_lbl := orig_label.replace("\n", " · ")
		if full_tip.is_empty():
			full_tip = clean_lbl
		elif not full_tip.to_lower().contains(clean_lbl.split(" · ")[0].to_lower()):
			full_tip = "%s\n%s" % [clean_lbl, full_tip]
	if not full_tip.is_empty():
		btn.set_meta("hud_tip", full_tip)

	# Desktop: authentic icon-only tiles (full text shown in hover popup tooltip!)
	if not app._is_touch_ui and has_icon:
		btn.text = ""
		btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	else:
		btn.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.add_theme_font_size_override("font_size", 15 if app._is_touch_ui else int(round(12.0 * app._effective_hud_zoom())))
	if app.theme_loader.is_sandstone_hud():
		# 1997 button design: identical brightness on hover, uniform +3px outward expansion on all 4 sides!
		var st_n := UiThemeManagerScript.make_flat(Color(0.90, 0.82, 0.65, 0.99), Color(0.36, 0.24, 0.10, 1.0), 2, 4, 4, 4, 0.0)
		var st_h := UiThemeManagerScript.make_flat(Color(0.90, 0.82, 0.65, 0.99), Color(0.36, 0.24, 0.10, 1.0), 2, 4, 4, 4, UiThemeManagerScript.HOVER_EXPAND_PX)
		var st_p := UiThemeManagerScript.make_flat(Color(0.78, 0.68, 0.50, 1.0), Color(0.26, 0.16, 0.06, 1.0), 2, 4, 4, 4, 0.0)
		btn.add_theme_stylebox_override("normal", st_n)
		btn.add_theme_stylebox_override("hover", st_h)
		btn.add_theme_stylebox_override("focus", st_n)
		btn.add_theme_stylebox_override("pressed", st_p)
		btn.add_theme_color_override("font_color", Color(0.06, 0.03, 0.01))
		btn.add_theme_color_override("font_hover_color", Color(0.06, 0.03, 0.01))
		btn.add_theme_color_override("font_pressed_color", Color(0.04, 0.02, 0.0))
	else:
		var dk_n := UiThemeManagerScript.make_flat(Color(0.16, 0.13, 0.10, 0.95), Color(0.68, 0.54, 0.30, 0.92), 2, 4, 4, 4, 0.0)
		var dk_h := UiThemeManagerScript.make_flat(Color(0.24, 0.19, 0.13, 0.98), Color(0.92, 0.76, 0.40, 1.0), 2, 4, 4, 4, 0.0)
		var dk_p := UiThemeManagerScript.make_flat(Color(0.34, 0.26, 0.15, 1.0), Color(1.0, 0.86, 0.46, 1.0), 2, 4, 4, 4, 0.0)
		btn.add_theme_stylebox_override("normal", dk_n)
		btn.add_theme_stylebox_override("hover", dk_h)
		btn.add_theme_stylebox_override("focus", dk_h)
		btn.add_theme_stylebox_override("pressed", dk_p)
		btn.add_theme_color_override("font_color", Color(0.95, 0.91, 0.82))
		btn.add_theme_color_override("font_hover_color", Color(1.0, 0.96, 0.86))
		btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.94, 0.76))


func _production_rows(bid: int) -> Array:
	var parsed = JSON.parse_string(app.bridge.get_production_json(bid))
	return parsed if parsed is Array else []


func _cost_text(cost: Dictionary, deficit := false, compact := false) -> String:
	var keys := ["food", "wood", "gold", "stone"]
	var labels := ["N", "H", "G", "S"] if compact else [" Nahrung", " Holz", " Gold", " Stein"]
	var me = app._local_player_dict() if deficit else {}
	var parts: Array[String] = []
	for i in range(keys.size()):
		var amount := int(cost.get(keys[i], 0)) - int(me.get(keys[i], 0))
		if amount > 0:
			parts.append(str(amount) + str(labels[i]))
	return " ".join(parts) if compact else " · ".join(parts)


func _production_status(row: Dictionary) -> String:
	match str(row.status):
		"Ready": return "Bereit"
		"Done": return "Erforscht"
		"Running": return "In Forschung"
		"Unavailable": return "Für dieses Volk gesperrt"
		"Population": return "Bevölkerungsgrenze erreicht"
		"MissingAge": return "Ab " + _age_label(str(row.age))
		"MissingTech": return "Benötigt " + " + ".join(row.missing)
		"MissingBuildings":
			if not row.choices.is_empty() and row.built.size() < 2:
				return "Noch %d Gebäudetypen nötig" % (2 - row.built.size()) if row.built.is_empty() else "Noch ein Gebäudetyp nötig"
			return "Benötigt " + _building_german_name(str(row.building))
		"Busy": return "Gebäude belegt"
		"Unaffordable": return "Es fehlen " + _cost_text(row.cost, true)
	return ""


func _production_icon(row: Dictionary) -> String:
	if row.has("unit"):
		return _unit_kind_to_icon(str(row.unit))
	return str(row.icon)


func _production_detail(row: Dictionary) -> String:
	var lines: Array[String] = []
	if not row.get("choices", []).is_empty():
		lines.append("Zwei verschiedene Gebäude fertigstellen (%d/2)" % mini(2, row.built.size()))
		var choices: Array[String] = []
		for kind in row.choices:
			choices.append(("✓ " if row.built.has(kind) else "") + _building_german_name(str(kind)))
		lines.append(" · ".join(choices))
	elif row.has("unit") and row.has("hp"):
		lines.append_array(_format_unit_stat_lines(
			str(int(row.get("hp", 0))),
			int(row.get("attack", 0)),
			int(row.get("armor", 0)),
			int(row.get("ranged_armor", 0)),
			int(row.get("reload_ms", 0)),
			int(row.get("range_milli", 0)),
			int(row.get("speed_milli", 0)),
			int(row.get("los", 0))
		))
	elif row.has("tech"):
		var key := str(row.tech)
		var effect := str(TECH_EFFECTS.get(key, ""))
		if key.begins_with("Leather") or key.begins_with("Scale") or key.begins_with("Chain"):
			effect = "+2 Rüstung für diese Truppengattung"
		if not effect.is_empty():
			lines.append(effect)
		if row.icon == "":
			lines.append("Erweiterung des Remakes")
	if row.status != "MissingTech" and not row.missing.is_empty() and row.status != "Done":
		lines.append("Benötigt " + " + ".join(row.missing))
	return "\n".join(lines)


const TECH_EFFECTS := {
	"SmallWall": "Schaltet den Mauerbau frei", "WatchTower": "Schaltet den Turmbau frei",
	"MediumWall": "+100 LP für Mauern", "FortifiedWall": "+100 LP für Mauern",
	"SentryTower": "Türme +50 LP, +1 Angriff und +1 Reichweite",
	"GuardTower": "Türme +50 LP, +2 Angriff und +1 Reichweite", "BallistaTower": "Türme schießen alle 3 s mit 20 Angriff",
	"Toolworking": "+2 Nahkampfangriff", "Metalworking": "+2 Nahkampfangriff", "Metallurgy": "+3 Nahkampfangriff",
	"BronzeShield": "+1 Fernkampfrüstung für Infanterie", "IronShield": "+1 Fernkampfrüstung für Infanterie",
	"TowerShield": "+1 Fernkampfrüstung für Infanterie", "HuntingDogs": "Schnellere Jagd",
	"Domestication": "+75 Nahrung pro neuem Feld", "Plow": "+75 Nahrung pro neuem Feld", "Irrigation": "+75 Nahrung pro neuem Feld",
	"Woodworking": "+2 Holz pro Gang und +1 Fernkampfreichweite", "Artisanship": "+2 Holz pro Gang und +1 Fernkampfreichweite",
	"Craftsmanship": "+2 Holz pro Gang und +1 Fernkampfreichweite", "GoldMining": "+3 Gold pro Gang", "StoneMining": "+3 Stein pro Gang",
	"Wheel": "Dorfbewohner +0,7 Felder/s und Zugang zu Streitwagen", "Coinage": "Bessere Marktpreise und steuerfreier Tribut",
	"Siegecraft": "Dorfbewohner erhalten +3 Stein pro Gang und beschädigen Mauern und Türme stärker", "Architecture": "Schnellerer Bau und mehr Gebäude-LP",
	"Writing": "Gemeinsame Sicht mit Verbündeten", "Ballistics": "Fernkämpfer halten auf bewegliche Ziele vor",
	"Logistics": "Kaserneneinheiten benötigen nur einen halben Platz", "Fanaticism": "Schnellere Glaubensregeneration",
	"Monotheism": "Priester können Gebäude bekehren", "Axe": "Rüstet Keulenträger zu Axtkämpfern auf",
	"ShortSword": "Schaltet Kurzschwertkämpfer frei", "CompositeBow": "Rüstet Bogenschützen auf",
	"HeavyTransport": "Erhöht den Transportraum auf 10 Einheiten",
	"FishingShip": "Schnellere Fischerboote mit Platz für 10 weitere Fische",
	"MerchantShip": "Schnellere Handelsschiffe mit mehr Laderaum",
	"WarGalleyUpgrade": "Spähschiffe erhalten +40 LP, +3 Angriff und +1 Reichweite",
	"TriremeUpgrade": "Rüstet Kriegsgaleeren zu Triremen auf",
	"CatapultTriremeUpgrade": "Schaltet die Katapult-Trireme frei",
	"Juggernaut": "Vergrößert Reichweite und Explosionsradius der Katapult-Triremen",
	"Mysticism": "Verdoppelt die Lebenspunkte der Priester",
	"Medicine": "Verbessert die Heilung durch Priester",
	"Astrology": "Priester bekehren ihre Ziele schneller",
	"Polytheism": "Priester bewegen sich 40 % schneller",
	"Afterlife": "+3 Reichweite für Priester",
	"Jihad": "Dorfbewohner +40 LP, +7 Angriff, +0,3 Felder/s, −8 Traglast",
	"Martyrdom": "Sterbende Priester bekehren ihr aktuelles Einheitenziel",
	"Nobility": "+15 % LP für Reiterei und Streitwagen",
	"Alchemy": "+1 Angriff für Fernkämpfer",
	"Aristocracy": "Hopliten bewegen sich 0,25 Felder/s schneller",
	"Engineering": "+2 Reichweite für Belagerungswaffen und Katapult-Triremen",
	"ImprovedBowman": "+5 LP, +1 Angriff und +1 Reichweite für Bogenschützen",
	"BroadSwordsman": "Schwertkämpfer erhalten +10 LP und +2 Angriff",
	"LongSwordsman": "Breitschwertkämpfer erhalten +10 LP, +2 Angriff und +1 Rüstung",
	"Legion": "Rüstet Langschwertkämpfer zu Legionären auf",
	"HeavyCavalry": "Reiter erhalten +2 Angriff und +1 Rüstung",
	"Cataphract": "Rüstet die schwere Kavallerie zu Kataphrakten auf",
	"ScytheChariot": "Streitwagen verursachen Flächenschaden",
	"ArmoredElephant": "Stärkere und widerstandsfähigere Kriegselefanten",
	"Phalanx": "Hopliten erhalten +3 Angriff und +2 Rüstung",
	"Centurion": "Rüstet Phalanxen zu Zenturionen auf",
	"CatapultUpgrade": "Steinschleudern erhalten +10 Angriff, +2 Reichweite und +1 Streuradius",
	"HeavyCatapult": "Katapulte erhalten +75 LP und +1 Reichweite",
	"Helepolis": "Ballisten erhalten +1 Reichweite und schießen doppelt so oft",
	"HeavyHorseArcher": "Berittene Bogenschützen erhalten +30 LP, +1 Angriff und +0,3 Felder/s"
}


func _production_tip(row: Dictionary) -> String:
	var title := str(row.name)
	if int(row.index) == -1 and not app._is_touch_ui:
		title += " [U]"
	var lines: Array[String] = [title, "%s  ·  %s s" % [_cost_text(row.cost), str(row.seconds).trim_suffix(".0")]]
	var detail := _production_detail(row)
	if not detail.is_empty():
		lines.append(detail)
	lines.append(_production_status(row))
	if row.status not in ["Ready", "Done", "Running", "Unaffordable"]:
		var deficit := _cost_text(row.cost, true)
		if not deficit.is_empty():
			lines.append("Es fehlen " + deficit)
	return "\n".join(lines)


func _progress_text(order: Dictionary) -> String:
	var left := int(order.remaining)
	return "%d%% · %d s" % [floori(100.0 * (1.0 - float(left) / maxf(1, order.total))), ceili(left / 20.0)]


func _fit_touch_action(btn: Button) -> void:
	var z = app._effective_hud_zoom()
	var font := btn.get_theme_font("font")
	var icon_pad := roundf(36.0 * z) if btn.icon != null else 10.0
	var available := btn.size.x - icon_pad
	var font_size := maxi(14, int(round(14.0 * z)))
	var min_size := maxi(11, int(round(10.5 * z)))
	for line in btn.text.split("\n"):
		while font_size > min_size and font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > available:
			font_size -= 1
	btn.add_theme_font_size_override("font_size", font_size)


# A hold explains even affordable actions without buying or cancelling them.


func _bind_action_help(btn: Button, tip: String) -> void:
	var timer := Timer.new()
	timer.one_shot = true
	timer.wait_time = 0.5
	btn.add_child(timer)
	btn.button_down.connect(func() -> void:
		btn.set_meta("help_shown", false)
		timer.start()
	)
	btn.button_up.connect(timer.stop)
	timer.timeout.connect(func() -> void:
		btn.set_meta("help_shown", true)
		app.mobile_hud._show_touch_toast(tip)
	)


func _add_production_button(bid: int, row: Dictionary) -> void:
	var running_here: bool = row.status == "Running" and int(row.active) == bid
	var ready: bool = row.status == "Ready"
	var btn := Button.new()
	btn.custom_minimum_size = _action_tile_size()
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if app._is_touch_ui else Control.SIZE_SHRINK_BEGIN
	btn.text = str(row.name) + "\n" + ("Abbrechen" if running_here else _cost_text(row.cost, false, true))
	_style_hud_action_button(btn, _production_icon(row), "")
	btn.set_meta("production", row)
	btn.set_meta("cancel", running_here)
	btn.clip_text = true
	if app._is_touch_ui:
		btn.mouse_filter = Control.MOUSE_FILTER_PASS
		btn.add_theme_constant_override("icon_max_width", int(round(28.0 * app._effective_hud_zoom())))
		btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		btn.resized.connect(_fit_touch_action.bind(btn))
		_bind_action_help(btn, _strip_stat_tags(_production_tip(row)))
	elif btn.icon == null:
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	var orig = app.theme_loader.is_sandstone_hud()
	if running_here or (ready and row.has("tech")):
		var col := Color(0.98, 0.65, 0.14) if running_here else UiThemeManagerScript.status_ok_color(orig, app.settings._colorblind_mode)
		for state in ["normal", "hover", "focus"]:
			var sb := btn.get_theme_stylebox(state)
			var style := sb.duplicate() as StyleBoxFlat if sb != null else null
			if style != null:
				style.border_color = col
				style.set_border_width_all(3)
				btn.add_theme_stylebox_override(state, style)
		_add_tile_corner_badge(btn, "×" if running_here else "↑", Color.WHITE)
	elif not ready:
		if row.status == "Unaffordable":
			var col := UiThemeManagerScript.unaffordable_border(orig, app.settings._colorblind_mode)
			for state in ["normal", "hover"]:
				var sb := btn.get_theme_stylebox(state)
				var style := sb.duplicate() as StyleBoxFlat if sb != null else null
				if style != null:
					style.border_color = col
					style.set_border_width_all(3)
					btn.add_theme_stylebox_override(state, style)
			_add_tile_corner_badge(btn, "!", UiThemeManagerScript.unaffordable_badge(app.settings._colorblind_mode))
		else:
			btn.self_modulate = Color(0.67, 0.67, 0.67, 0.88)
			_add_tile_corner_badge(btn, "–", Color.WHITE)
	btn.pressed.connect(func() -> void:
		if btn.get_meta("help_shown", false):
			return
		if running_here:
			app.bridge.issue_cancel_research(bid)
		elif not ready:
			_show_toast(_strip_stat_tags(_production_tip(row)))
			app.audio_mgr.play_sfx("UiError")
			return
		elif row.has("unit"):
			app.bridge.issue_train_unit(bid, int(row.index))
		elif int(row.index) == -1:
			app.bridge.issue_advance_age(bid)
		else:
			app.bridge.issue_research_tech(bid, int(row.index))
		app.audio_mgr.play_sfx("UiClick")
	)
	app.action_grid.add_child(btn)


func _add_action_button(label: String, callback: Callable, icon_key: String = "", tooltip: String = "", badge: String = "") -> void:
	var btn := Button.new()
	btn.text = label
	btn.custom_minimum_size = _action_tile_size()
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if app._is_touch_ui else Control.SIZE_SHRINK_BEGIN
	_style_hud_action_button(btn, icon_key, tooltip)
	if not badge.is_empty():
		_add_tile_corner_badge(btn, badge, Color(1.0, 0.92, 0.55))
	if app._is_touch_ui:
		btn.mouse_filter = Control.MOUSE_FILTER_PASS
	btn.pressed.connect(func() -> void:
		app.audio_mgr.play_sfx("UiClick")
		callback.call()
	)
	app.action_grid.add_child(btn)


# ---------------------------------------------------------------------------
# Full Original AoE 1 Random Map / Skirmish Setup Dialog
# ---------------------------------------------------------------------------


func _on_idle_pressed() -> void:
	app.controls._select_next_idle_villager()


func _on_speed_pressed() -> void:
	app._speed_idx = (app._speed_idx + 1) % 3
	_update_speed_button_label()


func _on_pause_pressed() -> void:
	if app.bridge.is_replay_active():
		app.results._replay_paused = not app.results._replay_paused
		app.results._update_replay_bar()
		return
	if app._is_match_ended():
		app._paused = false
		_sync_pause_ui()
		app.results._open_summary_panel()
		return
	app._paused = not app._paused
	_sync_pause_ui()
	app._update_mouse_confinement()


func _sync_pause_ui() -> void:
	var ended = app._is_match_ended()
	if ended:
		app._paused = false
	if app.pause_btn != null:
		app.pause_btn.visible = (app._app_screen == app.AppScreen.IN_GAME and not ended)
		app.pause_btn.text = "▶" if app._paused else "||"
		app.pause_btn.tooltip_text = "Spiel fortsetzen" if app._paused else "Spiel pausieren"
		if app._paused:
			app.pause_btn.add_theme_stylebox_override("normal", app._make_button_style(Color(0.68, 0.44, 0.08, 0.98), Color(1.0, 0.86, 0.34, 1.0), 2, 10, 4))
			app.pause_btn.add_theme_color_override("font_color", Color(1.0, 0.98, 0.88))
		else:
			_apply_hud_theme_styling()
	if app.speed_btn != null:
		app.speed_btn.visible = (app._app_screen == app.AppScreen.IN_GAME and not ended)
	if _pause_overlay_panel != null:
		_pause_overlay_panel.visible = (app._app_screen == app.AppScreen.IN_GAME and app._paused and not ended and not app._any_modal_open())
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
	app.canvas_layer.add_child(_pause_overlay_panel)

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
	resume_btn.custom_minimum_size = Vector2(210, 44 if app._is_touch_ui else 40)
	resume_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	resume_btn.pressed.connect(func() -> void:
		app._paused = false
		_sync_pause_ui()
		app._update_mouse_confinement()
	)
	v.add_child(resume_btn)


func _on_theme_pressed() -> void:
	app.theme_loader.toggle_theme()
	app._sync_theme_everywhere()
	app.settings._save_encrypted_settings()
	app.audio_mgr.play_sfx("UiClick")


func _make_card_style(bg: Color, border: Color, border_w: int = 2, radius: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	return sb


func _build_modern_topbar_controls() -> void:
	app.top_bar.add_theme_constant_override("separation", 5)
	app.hud_label.visible = false

	# Authentic AoE Top Bar organized into 4 clearly separated visual zones:
	# [1: Rohstoffe]  [2: Zeitalter]  [3: Zeit & Punkte]  |  [4: Aktions- & Einstellungs-Buttons]
	_res_bar = HBoxContainer.new()
	_res_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_res_bar.add_theme_constant_override("separation", 8 if not app._is_touch_ui else 5)
	app.top_bar.add_child(_res_bar)
	app.top_bar.move_child(_res_bar, 0)

	# Zone 1: Resources
	_top_zone_res = PanelContainer.new()
	_top_zone_res.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_res_bar.add_child(_top_zone_res)
	var res_hbox := HBoxContainer.new()
	res_hbox.add_theme_constant_override("separation", 10 if not app._is_touch_ui else 6)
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
		tr.texture = app.theme_loader.get_icon(ikey)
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
	app.top_bar.add_child(_top_btns_sep)
	app.top_bar.move_child(_top_btns_sep, 1)

	app.tech_btn.text = "Tech"
	app.diplo_btn.text = "Diplo"
	app.music_btn.text = "♪ || ▾"
	app.music_btn.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton:
			var mb := ev as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
				app.music_btn.accept_event()
				if _theme_quick_panel != null:
					_theme_quick_panel.visible = not _theme_quick_panel.visible
					if _theme_quick_panel.visible:
						app._refresh_track_labels()
						_apply_hud_zoom()
	)
	if app.new_game_btn != null:
		app.new_game_btn.visible = false
	if app.mp_toggle_btn != null:
		app.mp_toggle_btn.visible = false
	_update_speed_button_label()

	_autofarm_btn = Button.new()
	_autofarm_btn.text = "Feld:AN"
	_autofarm_btn.tooltip_text = "Weizenfelder automatisch neu aussäen (Modern QoL — in Setup/MP sperrbar)"
	_autofarm_btn.pressed.connect(app.settings._on_autofarm_toggled)
	app.top_bar.add_child(_autofarm_btn)
	app.top_bar.move_child(_autofarm_btn, app.tech_btn.get_index())

	_settings_btn = Button.new()
	_settings_btn.text = "Menü ⚙"
	_settings_btn.tooltip_text = "Einstellungen & Spielmenü"
	_settings_btn.pressed.connect(app.settings._on_settings_pressed)
	app.top_bar.add_child(_settings_btn)

	for b in [app.idle_btn, app.speed_btn, app.pause_btn, _autofarm_btn, app.tech_btn, app.diplo_btn, app.theme_btn, app.music_btn, _settings_btn]:
		if b != null:
			b.add_theme_font_size_override("font_size", 13)


func _build_selection_portrait_card() -> void:
	# Framed dark contrasting selection card (inspired by original 1997 left info box, modernized with icons!)
	_sel_card_panel = PanelContainer.new()
	_sel_card_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sel_card_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sel_card_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.065, 0.05, 0.95), Color(0.62, 0.46, 0.24, 1.0), 2, 5))
	app.left_info.add_child(_sel_card_panel)
	app.left_info.move_child(_sel_card_panel, 0)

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
	ui_theme_provider.bind_label(_sel_title_lbl, UiThemeProviderScript.ROLE_TEXT_HEADING)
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
	ui_theme_provider.bind_label(_sel_hp_lbl, UiThemeProviderScript.ROLE_TEXT_PRIMARY)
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
	ui_theme_provider.bind_label(_sel_stats_lbl, UiThemeProviderScript.ROLE_TEXT_SECONDARY)
	_sel_stats_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	stat_col.add_child(_sel_stats_lbl)

	# Move scene's selection_label & hint_label inside the framed card for idle state only
	if app.selection_label != null and app.selection_label.get_parent() == app.left_info:
		app.left_info.remove_child(app.selection_label)
		cv.add_child(app.selection_label)
		app.selection_label.visible = false
	if app.hint_label != null and app.hint_label.get_parent() == app.left_info:
		app.left_info.remove_child(app.hint_label)
		cv.add_child(app.hint_label)
		ui_theme_provider.bind_label(app.hint_label, UiThemeProviderScript.ROLE_TEXT_SECONDARY)
		app.hint_label.add_theme_font_size_override("font_size", 13)


func _add_sel_stat_pill(icon_key: String, val_text: String, tip: String = "") -> void:
	if _sel_icons_row == null:
		return
	var pill := HBoxContainer.new()
	pill.add_theme_constant_override("separation", 4)
	if not tip.is_empty():
		pill.tooltip_text = tip
	var tex := _resolve_hud_icon(icon_key) if not icon_key.is_empty() else null
	if tex != null:
		var tr := TextureRect.new()
		var isz := roundf(19.0 * app._effective_hud_zoom())
		tr.custom_minimum_size = Vector2(isz, isz)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.texture = tex
		pill.add_child(tr)
	var lbl := Label.new()
	lbl.text = val_text
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", int(round(12.5 * app._effective_hud_zoom())))
	ui_theme_provider.bind_label(lbl, UiThemeProviderScript.ROLE_TEXT_PRIMARY)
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
	var sig := "|".join(sig_parts) + ("@%.2f" % app._effective_hud_zoom())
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
	var sel_cnt = app.renderer.selected_unit_ids.size()
	if sel_cnt > 0:
		var uid = app.renderer.selected_unit_ids[0]
		for u in app._latest_snapshot.get("units", []):
			if int(u["id"]) == uid:
				_sel_portrait_row.visible = true
				if app.selection_label != null:
					app.selection_label.visible = false
				if app.hint_label != null:
					app.hint_label.visible = false
				var ukind := str(u["kind"])
				var ikey := _unit_kind_to_icon(ukind)
				_sel_portrait.texture = app.theme_loader.get_icon(ikey)
				if _sel_portrait.get_parent() is Control:
					(_sel_portrait.get_parent() as Control).visible = (_sel_portrait.texture != null)
				var hp := int(u["hp"])
				var mhp := maxi(int(u["max_hp"]), 1)
				_sel_hp_bar.max_value = float(mhp)
				_sel_hp_bar.value = float(hp)
				var hpc := UiThemeManagerScript.hp_bar_color(float(hp) / float(mhp), app.settings._colorblind_mode)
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
					pills.append(["stat_time", "%ss" % _fmt_de_num(float(u_rel) / 1000.0), "Schlagfolge (Angriffsintervall)"])
				if u_rng > 1500:
					pills.append(["stat_range", _fmt_de_num(float(u_rng) / 1000.0), "Reichweite (Felder)"])
				if u_spd > 0:
					pills.append(["stat_speed", _fmt_de_num(float(u_spd) / 1000.0), "Bewegungstempo (Felder/s)"])
				if ukind == "Priest":
					var faith_pct := clampi(int(u.get("faith", 1000)) / 10, 0, 100)
					pills.append(["unit_priest", "%d%%" % faith_pct, "Glaube (Bekehrungskraft)"])
				if ukind == "TransportShip":
					var me_d = app._local_player_dict()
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
		for a in app._latest_snapshot.get("artifacts", []):
			if int(a["id"]) == uid:
				_sel_portrait_row.visible = true
				if app.selection_label != null:
					app.selection_label.visible = false
				if app.hint_label != null:
					app.hint_label.visible = false
				_sel_portrait.texture = app.theme_loader.get_icon("res_artifact")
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
	elif app.renderer.selected_building_id >= 0:
		for b in app._latest_snapshot.get("buildings", []):
			if int(b["id"]) == app.renderer.selected_building_id:
				_sel_portrait_row.visible = true
				if app.selection_label != null:
					app.selection_label.visible = false
				if app.hint_label != null:
					app.hint_label.visible = false
				_sel_portrait.texture = _resolve_hud_icon(_building_kind_to_icon(str(b["kind"])), int(b.get("owner", -1)))
				if _sel_portrait.get_parent() is Control:
					(_sel_portrait.get_parent() as Control).visible = (_sel_portrait.texture != null)
				var hp := int(b["hp"])
				var mhp := maxi(int(b["max_hp"]), 1)
				_sel_hp_bar.max_value = float(mhp)
				_sel_hp_bar.value = float(hp)
				var hpc := UiThemeManagerScript.hp_bar_color(float(hp) / float(mhp), app.settings._colorblind_mode)
				_sel_hp_bar.add_theme_stylebox_override("fill", _make_card_style(hpc, hpc.lightened(0.18), 0, 3))
				if _sel_hp_lbl != null:
					_sel_hp_lbl.text = "%d / %d" % [hp, mhp]
				if _sel_title_lbl != null:
					_sel_title_lbl.text = _building_german_name(str(b["kind"]))
				var bpills: Array = []
				if b.get("research") is Dictionary and int(b.owner) == app.bridge.get_local_player_id():
					var order: Dictionary = b.research
					bpills.append(["stat_time", _progress_text(order), "Forschungsfortschritt und verbleibende Spielzeit"])
					for tile in app.action_grid.get_children():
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
	if app.selection_label != null:
		app.selection_label.visible = false
	if app.hint_label != null:
		app.hint_label.visible = true
		app.hint_label.text = "Einheit oder Gebäude anklicken" if not app._is_touch_ui else "Tippe Einheit oder Gebäude"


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
	var me = app._local_player_dict()
	var civ_s := str(me.get("civ", "Egyptian")) if not me.is_empty() else "Egyptian"
	return app.theme_loader.resolve_original_hud_style_index(civ_s)


func _ensure_orig_hud_slices(style_idx: int = -1) -> void:
	var si := _current_orig_hud_style_index() if style_idx < 0 else clampi(style_idx, 0, 3)
	var want_hd = app.theme_loader.is_original_hd()
	if _orig_hud_slices_built and _orig_hud_slices_style == si and _orig_hud_slices_hd == want_hd:
		return
	_orig_top_clean_tex = null
	_orig_bot_left_tex = null
	_orig_bot_mid_tex = null
	_orig_bot_right_tex = null
	if want_hd:
		var hd_top = app.theme_loader.get_hud_hd_slice("top", si)
		var hd_left = app.theme_loader.get_hud_hd_slice("left", si)
		var hd_mid = app.theme_loader.get_hud_hd_slice("mid", si)
		var hd_right = app.theme_loader.get_hud_hd_slice("right", si)
		if hd_top is ImageTexture: _orig_top_clean_tex = hd_top
		if hd_left is ImageTexture: _orig_bot_left_tex = hd_left
		if hd_mid is ImageTexture: _orig_bot_mid_tex = hd_mid
		if hd_right is ImageTexture: _orig_bot_right_tex = hd_right
	var top_tex = app.theme_loader.get_hud_style_texture("top", si)
	var bot_tex = app.theme_loader.get_hud_style_texture("bottom", si)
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
	if app.bottom_bar == null or app.left_info == null or app.action_scroll == null or app.minimap == null:
		return
	var hbox := app.bottom_bar.get_node_or_null("HBox") as HBoxContainer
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
		app.bottom_bar.add_child(_bot_mid_orig_bg)
		app.bottom_bar.move_child(_bot_mid_orig_bg, 0)
		app.bottom_bar.resized.connect(func() -> void:
			if _bot_mid_orig_bg != null:
				_bot_mid_orig_bg.queue_redraw()
		)
	if _bot_left_orig_wrap == null:
		_bot_left_orig_wrap = PanelContainer.new()
		_bot_left_orig_wrap.name = "LeftOrigWrap"
		_bot_left_orig_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var l_idx = app.left_info.get_index()
		hbox.remove_child(app.left_info)
		app.left_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		app.left_info.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_bot_left_orig_wrap.add_child(app.left_info)
		hbox.add_child(_bot_left_orig_wrap)
		hbox.move_child(_bot_left_orig_wrap, l_idx)
	if _bot_mid_margin == null:
		_bot_mid_margin = MarginContainer.new()
		_bot_mid_margin.name = "MidActionMargin"
		_bot_mid_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_bot_mid_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var a_idx = app.action_scroll.get_index()
		hbox.remove_child(app.action_scroll)
		app.action_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		app.action_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		app.action_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		app.action_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		app.action_scroll.custom_minimum_size = Vector2(120.0, 0.0)
		_bot_mid_margin.add_child(app.action_scroll)
		hbox.add_child(_bot_mid_margin)
		hbox.move_child(_bot_mid_margin, a_idx)
	if _minimap_orig_frame == null:
		_minimap_orig_frame = Control.new()
		_minimap_orig_frame.name = "MinimapOrigFrame"
		_minimap_orig_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_minimap_orig_frame.clip_contents = true
		var m_idx = app.minimap.get_index()
		hbox.remove_child(app.minimap)
		_minimap_orig_bg = TextureRect.new()
		_minimap_orig_bg.name = "MinimapOrigBg"
		_minimap_orig_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		_minimap_orig_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_minimap_orig_bg.stretch_mode = TextureRect.STRETCH_SCALE
		_minimap_orig_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_minimap_orig_bg.visible = false
		_minimap_orig_frame.add_child(_minimap_orig_bg)
		_minimap_orig_frame.add_child(app.minimap)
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
			app.audio_mgr.play_sfx("UiClick")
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
	var orig = app.theme_loader.is_sandstone_hud()
	_ensure_bottom_hud_segments()
	if app.minimap != null:
		app.minimap.is_original_theme = orig
	if _top_bar_tex == null and app.top_bar_bg != null:
		_top_bar_tex = Panel.new()
		_top_bar_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
		_top_bar_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		app.top_bar_bg.add_child(_top_bar_tex)
	var hbox := app.bottom_bar.get_node_or_null("HBox") as HBoxContainer if app.bottom_bar != null else null
	if orig:
		var hud_si := _current_orig_hud_style_index()
		var is_dark_orig := (hud_si == 2 or hud_si == 3)  # Babylonian Dark Stone & Asian Timber need bright text!
		_ensure_orig_hud_slices(hud_si)
		var top_tex: Texture2D = _orig_top_clean_tex if _orig_top_clean_tex != null else app.theme_loader.get_hud_style_texture("top", hud_si)
		var btn_tex = app.theme_loader.get_hud_style_texture("btn", hud_si)
		var btn_p_tex = app.theme_loader.get_hud_style_texture("btn_pressed", hud_si)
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
		app.top_bar_bg.color = Color(0.22, 0.21, 0.20, 0.99) if hud_si == 2 else (Color(0.42, 0.30, 0.16, 0.99) if hud_si == 3 else (Color(0.80, 0.81, 0.82, 0.99) if hud_si == 1 else Color(0.88, 0.79, 0.62, 0.99)))
		if hbox != null:
			hbox.add_theme_constant_override("separation", 0)
		if _orig_bot_mid_tex != null and _bot_mid_orig_bg != null:
			var empty_bot := StyleBoxEmpty.new()
			app.bottom_bar.add_theme_stylebox_override("panel", empty_bot)
			_bot_mid_orig_bg.visible = true
			_bot_mid_orig_bg.queue_redraw()
		elif _orig_bot_mid_tex != null:
			var bot_sb := StyleBoxTexture.new()
			bot_sb.texture = _orig_bot_mid_tex
			bot_sb.modulate_color = tex_mod
			bot_sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
			bot_sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
			app.bottom_bar.add_theme_stylebox_override("panel", bot_sb)
		else:
			if _bot_mid_orig_bg != null:
				_bot_mid_orig_bg.visible = false
			app.bottom_bar.add_theme_stylebox_override("panel", _make_card_style(Color(0.88, 0.79, 0.62, 0.99), Color(0.42, 0.30, 0.14, 1.0), 3, 2))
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
		if app.minimap != null:
			if _orig_bot_right_tex != null:
				app.minimap.anchor_left = 12.0 / 240.0
				app.minimap.anchor_right = 231.0 / 240.0
				app.minimap.anchor_top = 7.0 / 126.0
				app.minimap.anchor_bottom = 116.0 / 126.0
				app.minimap.offset_left = 0.0
				app.minimap.offset_right = 0.0
				app.minimap.offset_top = 0.0
				app.minimap.offset_bottom = 0.0
			else:
				app.minimap.set_anchors_preset(Control.PRESET_FULL_RECT)
			app.minimap.queue_redraw()
		var orig_txt_col := Color(0.97, 0.93, 0.80) if is_dark_orig else Color(0.05, 0.02, 0.0)
		var orig_shd_col := Color(0.0, 0.0, 0.0, 0.92) if is_dark_orig else Color(1.0, 0.97, 0.86, 0.90)
		var orig_out_col := Color(0.04, 0.03, 0.02, 0.90) if is_dark_orig else Color(0.97, 0.92, 0.79, 0.88)
		for k in _res_val_labels:
			var rlbl := _res_val_labels[k] as Label
			ui_theme_provider.bind_label(rlbl, UiThemeProviderScript.ROLE_TEXT_PRIMARY)
			rlbl.add_theme_color_override("font_shadow_color", orig_shd_col)
			rlbl.add_theme_color_override("font_outline_color", orig_out_col)
			rlbl.add_theme_constant_override("outline_size", 2)
			rlbl.add_theme_constant_override("shadow_offset_x", 1)
			rlbl.add_theme_constant_override("shadow_offset_y", 1)
		ui_theme_provider.bind_label(app.selection_label, UiThemeProviderScript.ROLE_TEXT_HEADING)
		app.selection_label.add_theme_constant_override("outline_size", 0)
		ui_theme_provider.bind_label(app.hint_label, UiThemeProviderScript.ROLE_TEXT_SECONDARY)
		app.hint_label.add_theme_constant_override("outline_size", 0)
		if _sel_stats_lbl != null:
			ui_theme_provider.bind_label(_sel_stats_lbl, UiThemeProviderScript.ROLE_TEXT_PRIMARY)
			_sel_stats_lbl.add_theme_constant_override("outline_size", 0)
		for b in [app.idle_btn, app.speed_btn, app.pause_btn, _autofarm_btn, app.tech_btn, app.diplo_btn, app.theme_btn, _theme_drop_btn, app.music_btn, app.new_game_btn, app.mp_toggle_btn, _settings_btn]:
			if b != null and not app._is_touch_ui:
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
				b.add_theme_color_override("font_color", orig_txt_col)
				b.add_theme_color_override("font_hover_color", orig_txt_col)
				b.add_theme_color_override("font_pressed_color", orig_txt_col)
				b.add_theme_color_override("font_focus_color", orig_txt_col)
		if app.hover_panel != null and app.hover_label != null:
			app.hover_panel.add_theme_stylebox_override("panel", app._make_button_style(Color(0.14, 0.13, 0.12, 0.97) if is_dark_orig else Color(0.93, 0.87, 0.72, 0.98), z_bd_col, 2, 8, 5))
			ui_theme_provider.bind_label(app.hover_label, UiThemeProviderScript.ROLE_TEXT_PRIMARY)
	else:
		# Sleek dark ancient bronze-gold palette for 0 A.D. / Enhanced HQ / Classic Pixel (strictly zero 1997 leftovers!)
		if _top_bar_tex != null:
			_top_bar_tex.visible = false
		if _bot_mid_orig_bg != null:
			_bot_mid_orig_bg.visible = false
		app.top_bar_bg.color = Color(0.09, 0.075, 0.06, 0.96)
		var z_sb_dk := UiThemeManagerScript.make_flat(Color(0.14, 0.115, 0.085, 0.92), Color(0.58, 0.46, 0.24, 0.85), 1, 9, 2, 4)
		for zp in [_top_zone_res, _top_zone_age, _top_zone_clock]:
			if zp != null:
				zp.add_theme_stylebox_override("panel", z_sb_dk)
		if _top_btns_sep != null:
			_top_btns_sep.color = Color(0.68, 0.54, 0.28, 0.75)
		if hbox != null:
			hbox.add_theme_constant_override("separation", 10)
		app.bottom_bar.add_theme_stylebox_override("panel", app._make_button_style(Color(0.09, 0.075, 0.06, 0.96), Color(0.76, 0.60, 0.30, 1.0), 2, 10, 8))
		if _bot_left_orig_wrap != null:
			_bot_left_orig_wrap.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		if _sel_card_panel != null:
			_sel_card_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.065, 0.05, 0.95), Color(0.62, 0.46, 0.24, 1.0), 2, 5))
		if _minimap_orig_bg != null:
			_minimap_orig_bg.visible = false
		if app.minimap != null:
			app.minimap.set_anchors_preset(Control.PRESET_FULL_RECT)
			app.minimap.queue_redraw()
		for k in _res_val_labels:
			var rlbl := _res_val_labels[k] as Label
			ui_theme_provider.bind_label(rlbl, UiThemeProviderScript.ROLE_TEXT_PRIMARY)
			rlbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.80))
			rlbl.add_theme_constant_override("outline_size", 0)
		ui_theme_provider.bind_label(app.selection_label, UiThemeProviderScript.ROLE_TEXT_HEADING)
		app.selection_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.80))
		app.selection_label.add_theme_constant_override("outline_size", 0)
		ui_theme_provider.bind_label(app.hint_label, UiThemeProviderScript.ROLE_TEXT_SECONDARY)
		app.hint_label.add_theme_constant_override("outline_size", 0)
		if _sel_stats_lbl != null:
			ui_theme_provider.bind_label(_sel_stats_lbl, UiThemeProviderScript.ROLE_TEXT_PRIMARY)
			_sel_stats_lbl.add_theme_constant_override("outline_size", 0)
		for b in [app.idle_btn, app.speed_btn, app.pause_btn, _autofarm_btn, app.tech_btn, app.diplo_btn, app.theme_btn, _theme_drop_btn, app.music_btn, app.new_game_btn, app.mp_toggle_btn, _settings_btn]:
			if b != null and not app._is_touch_ui:
				UiThemeManagerScript.clear_stale_control_overrides(b)
				var hpad := 7 if b == _theme_drop_btn else 11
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
		if app.hover_panel != null and app.hover_label != null:
			app.hover_panel.add_theme_stylebox_override("panel", app._make_button_style(Color(0.10, 0.09, 0.07, 0.95), Color(0.76, 0.62, 0.32, 0.95), 2, 8, 5))
			ui_theme_provider.bind_label(app.hover_label, UiThemeProviderScript.ROLE_TEXT_PRIMARY)
	if app._is_touch_ui:
		var stone_tex = app.theme_loader.get_hud_texture("hud_btn_1997") if orig else null
		for b in [app.mobile_hud._mobile_base_btn, app.mobile_hud._mobile_menu_btn, app.idle_btn, app.speed_btn, app.pause_btn]:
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
	if app._paused and app.pause_btn != null:
		app.pause_btn.add_theme_stylebox_override("normal", app._make_button_style(Color(0.68, 0.44, 0.08, 0.98), Color(1.0, 0.86, 0.34, 1.0), 2, 10, 4))
		app.pause_btn.add_theme_color_override("font_color", Color(1.0, 0.98, 0.88))


func _build_discreet_chat_bar() -> void:
	_chat_bar_panel = PanelContainer.new()
	_chat_bar_panel.visible = false
	_chat_bar_panel.anchor_left = 0.0
	_chat_bar_panel.anchor_right = 0.0
	_chat_bar_panel.anchor_top = 1.0
	_chat_bar_panel.anchor_bottom = 1.0
	_chat_bar_panel.offset_left = 12.0
	_chat_bar_panel.offset_right = 560.0
	_chat_bar_panel.offset_top = -268.0
	_chat_bar_panel.offset_bottom = -188.0
	_chat_bar_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.08, 0.07, 0.05, 0.94), Color(0.78, 0.62, 0.32, 0.95), 2, 5))
	app.canvas_layer.add_child(_chat_bar_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	_chat_bar_panel.add_child(v)

	# Row 1: Chat input + Senden button (fixed top row — never jumps when taunt preview updates!)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	v.add_child(h)

	var lbl := Label.new()
	lbl.text = "Chat:"
	ui_theme_provider.bind_label(lbl, UiThemeProviderScript.ROLE_TEXT_ACCENT)
	h.add_child(lbl)

	_chat_bar_input = LineEdit.new()
	_chat_bar_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_bar_input.placeholder_text = "Nachricht oder Taunt (1–25) eingeben…" if app._is_touch_ui else "Nachricht oder Taunt (1–25) eingeben… [Enter]"
	_chat_bar_input.text_changed.connect(func(txt: String) -> void:
		var t := txt.strip_edges()
		if t.is_valid_int():
			var tid := int(t)
			if app.TAUNT_TEXTS.has(tid):
				_chat_preview_lbl.text = "Taunt #%d: „%s“" % [tid, str(app.TAUNT_TEXTS[tid])]
				ui_theme_provider.bind_label(_chat_preview_lbl, UiThemeProviderScript.ROLE_TEXT_INFO)
				return
		_chat_preview_lbl.text = "Tipp: 1–25 für Taunts"
		ui_theme_provider.bind_label(_chat_preview_lbl, UiThemeProviderScript.ROLE_TEXT_MUTED)
	)
	_chat_bar_input.text_submitted.connect(func(txt: String) -> void:
		app.cheat_dialog._submit_cheat_code(txt)
		_chat_bar_input.text = ""
		_reset_chat_preview_label()
		_chat_bar_panel.visible = false
		if _chat_cmds_panel != null:
			_chat_cmds_panel.visible = false
		_chat_last_msg_ms = Time.get_ticks_msec()
		_sync_chat_feed_layout()
		_scroll_chat_to_bottom()
	)
	h.add_child(_chat_bar_input)

	_chat_send_btn = Button.new()
	_chat_send_btn.text = "Senden"
	_chat_send_btn.pressed.connect(func() -> void:
		app.cheat_dialog._submit_cheat_code(_chat_bar_input.text)
		_chat_bar_input.text = ""
		_reset_chat_preview_label()
		_chat_bar_panel.visible = false
		if _chat_cmds_panel != null:
			_chat_cmds_panel.visible = false
		_chat_last_msg_ms = Time.get_ticks_msec()
		_sync_chat_feed_layout()
		_scroll_chat_to_bottom()
	)
	h.add_child(_chat_send_btn)

	# Row 2 (BELOW input row so chat input never shifts!): Taunt preview left + Commands Popup button right under Senden!
	var sub_row := HBoxContainer.new()
	sub_row.add_theme_constant_override("separation", 6)
	v.add_child(sub_row)

	_chat_preview_lbl = Label.new()
	_chat_preview_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_preview_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_chat_preview_lbl.clip_text = true
	_chat_preview_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_reset_chat_preview_label()
	sub_row.add_child(_chat_preview_lbl)

	_chat_cmds_btn = Button.new()
	_chat_cmds_btn.text = "Befehle ▾"
	_chat_cmds_btn.tooltip_text = "Verfügbare Chat-Befehle nach Kategorie anzeigen"
	_chat_cmds_btn.pressed.connect(func() -> void:
		if _chat_cmds_panel != null:
			_chat_cmds_panel.visible = not _chat_cmds_panel.visible
			if _chat_cmds_panel.visible:
				_sync_chat_feed_layout()
				_chat_cmds_panel.move_to_front()
	)
	sub_row.add_child(_chat_cmds_btn)

	_build_chat_commands_popup()


func _reset_chat_preview_label() -> void:
	if _chat_preview_lbl == null:
		return
	_chat_preview_lbl.text = "Tipp: 1–25 für Taunts"
	ui_theme_provider.bind_label(_chat_preview_lbl, UiThemeProviderScript.ROLE_TEXT_MUTED)


func _build_chat_commands_popup() -> void:
	_chat_cmds_panel = PanelContainer.new()
	_chat_cmds_panel.visible = false
	_chat_cmds_panel.anchor_left = 0.0
	_chat_cmds_panel.anchor_right = 0.0
	_chat_cmds_panel.anchor_top = 1.0
	_chat_cmds_panel.anchor_bottom = 1.0
	_chat_cmds_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.09, 0.08, 0.06, 0.97), Color(0.84, 0.68, 0.34, 0.98), 2, 6))
	app.canvas_layer.add_child(_chat_cmds_panel)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 10)
	m.add_theme_constant_override("margin_right", 10)
	m.add_theme_constant_override("margin_top", 8)
	m.add_theme_constant_override("margin_bottom", 8)
	_chat_cmds_panel.add_child(m)

	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 6)
	m.add_child(pv)

	var hdr := HBoxContainer.new()
	pv.add_child(hdr)
	var title := Label.new()
	title.text = "Chat-Befehle"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title)
	var xbtn := Button.new()
	xbtn.text = "✕"
	xbtn.pressed.connect(func() -> void: _chat_cmds_panel.visible = false)
	hdr.add_child(xbtn)

	_chat_cmds_tabs = TabContainer.new()
	_chat_cmds_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_cmds_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pv.add_child(_chat_cmds_tabs)

	# Kategorie 1: Taunts (weitere Kategorien lassen sich hier einfach als weitere Tabs ergänzen)
	var t_scroll := ScrollContainer.new()
	t_scroll.name = "Taunts"
	t_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	t_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat_cmds_tabs.add_child(t_scroll)

	var t_list := VBoxContainer.new()
	t_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t_list.add_theme_constant_override("separation", 3)
	t_scroll.add_child(t_list)

	var ids = app.TAUNT_TEXTS.keys()
	ids.sort()
	for tid in ids:
		var tbtn := Button.new()
		tbtn.text = "%2d — %s" % [int(tid), str(app.TAUNT_TEXTS[tid])]
		tbtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		tbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tbtn.clip_text = true
		tbtn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tbtn.tooltip_text = "Klicken zum Senden von Taunt #%d" % int(tid)
		var captured_id := int(tid)
		tbtn.pressed.connect(func() -> void:
			app.cheat_dialog._submit_cheat_code(str(captured_id))
			_chat_cmds_panel.visible = false
			if _chat_bar_input != null:
				_chat_bar_input.text = ""
				_chat_bar_input.grab_focus()
			_reset_chat_preview_label()
			_chat_last_msg_ms = Time.get_ticks_msec()
			_scroll_chat_to_bottom()
		)
		t_list.add_child(tbtn)


func _open_discreet_chat_bar() -> void:
	if _chat_bar_panel == null or _chat_bar_input == null:
		return
	app._close_all_modals()
	_chat_bar_panel.visible = true
	_chat_bar_input.text = ""
	_reset_chat_preview_label()
	_sync_chat_feed_layout()
	if _chat_feed_panel != null:
		_chat_feed_panel.visible = true
	_scroll_chat_to_bottom()
	_chat_bar_input.grab_focus()


func _scroll_chat_to_bottom() -> void:
	if _chat_feed_scroll == null:
		return
	call_deferred("_do_scroll_chat_to_bottom")


func _do_scroll_chat_to_bottom() -> void:
	if _chat_feed_scroll == null or not is_instance_valid(_chat_feed_scroll):
		return
	var vbar := _chat_feed_scroll.get_v_scroll_bar()
	if vbar != null:
		_chat_feed_scroll.scroll_vertical = int(ceil(vbar.max_value))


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
	app.canvas_layer.add_child(_debug_panel)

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
	ui_theme_provider.bind_label(_debug_lbl, UiThemeProviderScript.ROLE_TEXT_INFO)
	m.add_child(_debug_lbl)


func _set_debug_overlay(enabled: bool) -> void:
	_debug_overlay_visible = enabled
	if _debug_panel != null:
		_debug_panel.visible = enabled and (app._app_screen == app.AppScreen.IN_GAME)
	if app.settings._settings_debug_btn != null:
		UiThemeManagerScript.set_toggle_state(app.settings._settings_debug_btn, enabled)


func _update_debug_insights(delta: float) -> void:
	if _debug_lbl == null:
		return
	var fps := Engine.get_frames_per_second()
	var frame_ms := delta * 1000.0
	var mem_mb := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
	var u_cnt: int = app._latest_snapshot.get("units", []).size()
	var b_cnt: int = app._latest_snapshot.get("buildings", []).size()
	var r_cnt: int = app._latest_snapshot.get("resources", []).size() + app._latest_snapshot.get("static_resources", []).size()
	var mgen := str(app._latest_snapshot.get("map_generator", "ModernNoise"))
	var insights_hdr := "PERFORMANCE INSIGHTS"
	_debug_lbl.text = "%s\nFPS: %d  (%.1f ms/Frame)\nDraw: %.2f ms | Snap: %.2f ms\nChunks: %d sichtbar / %d Cache (%d neu)\nEntities: %d gez. (U:%d B:%d R:%d)\nSim-Tick: %d | Zoom: %.2fx\nMap: %dx%d (%s)\nTheme: %s | RAM: %.1f MB" % [
		insights_hdr,
		fps, frame_ms,
		app.renderer.perf_draw_ms, app._perf_parse_ms,
		app.renderer.perf_chunks_drawn, app.renderer.perf_chunks_cached, app.renderer.perf_chunks_baked_last,
		app.renderer.perf_entities_drawn, u_cnt, b_cnt, r_cnt,
		app._last_fetched_tick, app.camera.zoom.x,
		app.renderer.map_width, app.renderer.map_height, mgen,
		app.theme_loader.active_theme, mem_mb,
	]


func _build_chat_feed_overlay() -> void:
	_chat_feed_panel = PanelContainer.new()
	_chat_feed_panel.visible = false
	_chat_feed_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_feed_panel.anchor_left = 0.0
	_chat_feed_panel.anchor_right = 0.0
	_chat_feed_panel.anchor_top = 0.0
	_chat_feed_panel.anchor_bottom = 0.0
	_chat_feed_panel.offset_left = 12.0
	_chat_feed_panel.offset_top = 48.0
	_chat_feed_panel.offset_right = 560.0
	_chat_feed_panel.offset_bottom = 178.0
	_chat_feed_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.06, 0.05, 0.04, 0.78), Color(0.66, 0.52, 0.28, 0.60), 1, 6))
	app.canvas_layer.add_child(_chat_feed_panel)

	_chat_feed_margin = MarginContainer.new()
	_chat_feed_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_feed_margin.add_theme_constant_override("margin_left", 10)
	_chat_feed_margin.add_theme_constant_override("margin_right", 10)
	_chat_feed_margin.add_theme_constant_override("margin_top", 6)
	_chat_feed_margin.add_theme_constant_override("margin_bottom", 6)
	_chat_feed_panel.add_child(_chat_feed_margin)

	_chat_feed_scroll = ScrollContainer.new()
	_chat_feed_scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_feed_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_chat_feed_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_chat_feed_scroll.scroll_deadzone = 6
	_chat_feed_scroll.gui_input.connect(func(ev: InputEvent) -> void:
		if not _is_chat_bar_open():
			return
		var vbar := _chat_feed_scroll.get_v_scroll_bar()
		if vbar == null:
			return
		if ev is InputEventMouseButton:
			var mb := ev as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_chat_feed_scroll.scroll_vertical = maxi(0, _chat_feed_scroll.scroll_vertical - int(round(36.0 * app._effective_hud_zoom())))
				_chat_feed_scroll.accept_event()
			elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_chat_feed_scroll.scroll_vertical = mini(int(ceil(vbar.max_value)), _chat_feed_scroll.scroll_vertical + int(round(36.0 * app._effective_hud_zoom())))
				_chat_feed_scroll.accept_event()
		elif ev is InputEventScreenDrag:
			var sd := ev as InputEventScreenDrag
			_chat_feed_scroll.scroll_vertical = clampi(_chat_feed_scroll.scroll_vertical - int(round(sd.relative.y)), 0, int(ceil(vbar.max_value)))
			_chat_feed_scroll.accept_event()
	)
	_chat_feed_margin.add_child(_chat_feed_scroll)

	_chat_feed_lbl = RichTextLabel.new()
	_chat_feed_lbl.bbcode_enabled = true
	_chat_feed_lbl.fit_content = true
	_chat_feed_lbl.scroll_active = false
	_chat_feed_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_feed_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	_chat_feed_lbl.add_theme_font_size_override("normal_font_size", 14)
	_chat_feed_scroll.add_child(_chat_feed_lbl)


func _build_score_overlay() -> void:
	_score_panel = PanelContainer.new()
	_score_panel.visible = false
	_score_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_score_panel.anchor_left = 1.0
	_score_panel.anchor_right = 1.0
	_score_panel.anchor_top = 1.0
	_score_panel.anchor_bottom = 1.0
	_score_panel.add_theme_stylebox_override("panel", _make_card_style(Color(0.05, 0.04, 0.03, 0.84), Color(0.84, 0.68, 0.34, 0.85), 1, 6))
	app.canvas_layer.add_child(_score_panel)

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
	var show_now = app._app_screen == app.AppScreen.IN_GAME and not app._latest_snapshot.is_empty() and (_score_pinned or _score_hovering or Time.get_ticks_msec() < _score_hover_until_ms)
	_score_panel.visible = show_now
	if _score_toggle_btn != null:
		_score_toggle_btn.text = "★" if _score_pinned else "☆"
	if not show_now:
		return
	var players: Array = app._latest_snapshot.get("players", []).duplicate()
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
	var z = app._effective_hud_zoom()
	var sfs := int(round(12.5 * z))
	var fnt: Font = _score_lbl.get_theme_font("normal_font")
	var max_line_w := roundf(180.0 * z)
	if fnt != null:
		for pl in plain_lines:
			max_line_w = maxf(max_line_w, fnt.get_string_size(pl, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs + 1).x)
	var bot_h = -app.bottom_bar.offset_top if app.bottom_bar != null else roundf(188.0 * app._hud_bar_zoom())
	var max_sw := maxf(260.0, app.get_viewport_rect().size.x * 0.72)
	var pw := clampf(ceilf(max_line_w + roundf(36.0 * z)), roundf(220.0 * z), max_sw)
	_score_panel.custom_minimum_size = Vector2(pw, 0.0)
	_score_panel.reset_size()
	var ph := maxf(_score_panel.size.y, 40.0)
	_score_panel.offset_right = -10.0
	_score_panel.offset_left = -(pw + 10.0)
	_score_panel.offset_bottom = -(bot_h + 8.0)
	_score_panel.offset_top = -(bot_h + 8.0 + ph)


func _sync_chat_feed_layout() -> void:
	if _chat_feed_panel == null or _chat_feed_scroll == null or _chat_feed_lbl == null:
		return
	var z = app._effective_hud_zoom()
	var top_h = app.top_bar_bg.offset_bottom if app.top_bar_bg != null else roundf(44.0 * app._hud_bar_zoom())
	var bot_h = -app.bottom_bar.offset_top if app.bottom_bar != null else roundf(188.0 * app._hud_bar_zoom())
	var vp_sz = app.get_viewport_rect().size
	var chat_w := clampf(roundf(440.0 * z), 320.0, maxf(320.0, vp_sz.x - 24.0))
	var bar_h := roundf(74.0 * z)
	_chat_feed_panel.offset_left = 12.0
	_chat_feed_panel.offset_right = 12.0 + chat_w
	_chat_feed_lbl.add_theme_font_size_override("normal_font_size", int(round(13.0 * z)))
	if _chat_bar_panel != null:
		_chat_bar_panel.offset_left = 12.0
		_chat_bar_panel.offset_right = 12.0 + chat_w
		_chat_bar_panel.offset_bottom = -(bot_h + 6.0)
		_chat_bar_panel.offset_top = -(bot_h + 6.0 + bar_h)
		if _chat_bar_input != null:
			_chat_bar_input.add_theme_font_size_override("font_size", int(round(13.0 * z)))
		if _chat_preview_lbl != null:
			_chat_preview_lbl.add_theme_font_size_override("font_size", int(round(12.0 * z)))
		var act_btn_w := roundf(88.0 * z)
		if _chat_send_btn != null:
			_chat_send_btn.custom_minimum_size = Vector2(act_btn_w, 0.0)
			_chat_send_btn.add_theme_font_size_override("font_size", int(round(13.0 * z)))
		if _chat_cmds_btn != null:
			_chat_cmds_btn.custom_minimum_size = Vector2(act_btn_w, 0.0)
			_chat_cmds_btn.add_theme_font_size_override("font_size", int(round(12.0 * z)))
	if _chat_cmds_panel != null:
		var cw := clampf(roundf(340.0 * z), 260.0, maxf(260.0, vp_sz.x - 24.0))
		var ch := clampf(roundf(290.0 * z), 200.0, maxf(200.0, vp_sz.y - top_h - bot_h - bar_h - 24.0))
		var cleft := minf(12.0 + chat_w - cw, maxf(12.0, vp_sz.x - cw - 12.0))
		cleft = maxf(12.0, cleft)
		_chat_cmds_panel.offset_left = cleft
		_chat_cmds_panel.offset_right = cleft + cw
		_chat_cmds_panel.offset_bottom = -(bot_h + 10.0 + bar_h)
		_chat_cmds_panel.offset_top = -(bot_h + 10.0 + bar_h + ch)
	var expanded := _is_chat_bar_open()
	if expanded:
		var feed_h := clampf(roundf(200.0 * z), 140.0, maxf(140.0, vp_sz.y - top_h - bot_h - bar_h - 32.0))
		_chat_feed_panel.anchor_top = 1.0
		_chat_feed_panel.anchor_bottom = 1.0
		_chat_feed_panel.offset_bottom = -(bot_h + 10.0 + bar_h)
		_chat_feed_panel.offset_top = -(bot_h + 10.0 + bar_h + feed_h)
		_chat_feed_panel.mouse_filter = Control.MOUSE_FILTER_STOP
		if _chat_feed_margin != null:
			_chat_feed_margin.mouse_filter = Control.MOUSE_FILTER_PASS
		_chat_feed_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
		_chat_feed_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
		_chat_feed_lbl.scroll_active = false
		_chat_feed_lbl.fit_content = true
		_chat_feed_lbl.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_scroll_chat_to_bottom()
	else:
		_chat_feed_panel.anchor_top = 0.0
		_chat_feed_panel.anchor_bottom = 0.0
		_chat_feed_panel.offset_top = top_h + 6.0
		_chat_feed_panel.offset_bottom = top_h + 6.0 + roundf(120.0 * z)
		_chat_feed_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if _chat_feed_margin != null:
			_chat_feed_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_chat_feed_scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_chat_feed_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_chat_feed_lbl.scroll_active = false
		_chat_feed_lbl.fit_content = true
		_scroll_chat_to_bottom()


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
	app.canvas_layer.add_child(_theme_quick_panel)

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
	for tkey in app.theme_loader.available_themes():
		match tkey:
			ThemeLoader.THEME_ORIGINAL: _theme_quick_gfx_opt.add_item("Original 1997")
			ThemeLoader.THEME_ORIGINAL_HD: _theme_quick_gfx_opt.add_item("Original 1997 HD (4×)")
			ThemeLoader.THEME_HQ: _theme_quick_gfx_opt.add_item("Enhanced HQ")
			_: _theme_quick_gfx_opt.add_item("Classic Pixel")
	_theme_quick_gfx_opt.item_selected.connect(func(idx: int) -> void:
		var list = app.theme_loader.available_themes()
		if idx >= 0 and idx < list.size():
			app.theme_loader.set_theme(list[idx])
			app._sync_theme_everywhere()
			app.settings._save_encrypted_settings()
	)
	g.add_child(_theme_quick_gfx_opt)

	var ls := Label.new(); ls.text = "SFX:"; g.add_child(ls)
	_theme_quick_sfx_opt = OptionButton.new()
	_prep_opt.call(_theme_quick_sfx_opt)
	for sm in app.SFX_MODES:
		_theme_quick_sfx_opt.add_item(str(sm["label"]))
	_theme_quick_sfx_opt.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < app.SFX_MODES.size():
			app.audio_mgr.set_sfx_theme(str(app.SFX_MODES[idx]["key"]))
			app._sync_theme_everywhere()
			app.settings._save_encrypted_settings()
	)
	g.add_child(_theme_quick_sfx_opt)

	var lm := Label.new(); lm.text = "Musik:"; g.add_child(lm)
	_theme_quick_music_opt = OptionButton.new()
	_prep_opt.call(_theme_quick_music_opt)
	for mm in app.MUSIC_MODES:
		_theme_quick_music_opt.add_item(str(mm["label"]))
	_theme_quick_music_opt.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < app.MUSIC_MODES.size():
			app.audio_mgr.set_music_theme(str(app.MUSIC_MODES[idx]["key"]))
			app._sync_theme_everywhere()
			app.settings._save_encrypted_settings()
	)
	g.add_child(_theme_quick_music_opt)

	var lh := Label.new(); lh.text = "HUD:"; g.add_child(lh)
	_theme_quick_hud_opt = OptionButton.new()
	_prep_opt.call(_theme_quick_hud_opt)
	_theme_quick_hud_opt.add_item("Auto (1997)")
	_theme_quick_hud_opt.add_item("Original 1997")
	_theme_quick_hud_opt.add_item("Modern Dunkel")
	_theme_quick_hud_opt.item_selected.connect(func(idx: int) -> void:
		app.theme_loader.hud_style = "auto" if idx == 0 else ("original_1997" if idx == 1 else "modern_dark")
		app._sync_theme_everywhere()
		app.settings._save_encrypted_settings()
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
	b_prev.pressed.connect(func() -> void: app.audio_mgr.prev_music_track(); app._refresh_track_labels())
	tr.add_child(b_prev)
	var b_play := Button.new(); b_play.text = "||" if app.audio_mgr.music_enabled else "▶"; b_play.tooltip_text = "Musik pausieren / fortsetzen"; b_play.clip_text = true; b_play.custom_minimum_size = Vector2(0, 28); b_play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_play.pressed.connect(app._on_music_pressed)
	_theme_quick_play_btn = b_play
	tr.add_child(b_play)
	var b_next := Button.new(); b_next.text = "⏭ Titel"; b_next.tooltip_text = "Nächster Titel"; b_next.clip_text = true; b_next.custom_minimum_size = Vector2(0, 28); b_next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_next.pressed.connect(func() -> void: app.audio_mgr.next_music_track(); app._refresh_track_labels())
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
	app.canvas_layer.add_child(_desktop_toast_panel)
	_desktop_toast_lbl = Label.new()
	_desktop_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_desktop_toast_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_desktop_toast_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ui_theme_provider.bind_label(_desktop_toast_lbl, UiThemeProviderScript.ROLE_TEXT_PRIMARY)
	_desktop_toast_panel.add_child(_desktop_toast_lbl)


func _sync_desktop_toast_layout() -> void:
	if _desktop_toast_panel == null or _desktop_toast_lbl == null:
		return
	var z = app._effective_hud_zoom()
	var vp_w = app.get_viewport().get_visible_rect().size.x if app.get_viewport() != null else 1280.0
	var top_h = app.top_bar_bg.offset_bottom if (app.top_bar_bg != null and app.top_bar_bg.visible) else roundf(44.0 * app._hud_bar_zoom())
	if app.results._replay_bar_panel != null and app.results._replay_bar_panel.visible:
		top_h = maxf(top_h, app.results._replay_bar_panel.offset_bottom + 4.0)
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
	_desktop_toast_panel.custom_minimum_size = Vector2(tw, roundf(36.0 * z))
	_desktop_toast_panel.offset_left = -tw * 0.5
	_desktop_toast_panel.offset_right = tw * 0.5
	_desktop_toast_panel.offset_top = top_h + roundf(10.0 * z)
	_desktop_toast_panel.offset_bottom = _desktop_toast_panel.offset_top + roundf(36.0 * z)
	_desktop_toast_panel.reset_size()
	var rh := maxf(_desktop_toast_panel.size.y, roundf(36.0 * z))
	_desktop_toast_panel.offset_bottom = _desktop_toast_panel.offset_top + rh


func _show_toast(msg: String) -> void:
	if app._is_touch_ui:
		app.mobile_hud._show_touch_toast(msg)
		return
	if _desktop_toast_panel == null or _desktop_toast_lbl == null:
		return
	_desktop_toast_lbl.text = msg
	_sync_desktop_toast_layout()
	_desktop_toast_panel.visible = true
	_desktop_toast_until_ms = Time.get_ticks_msec() + 3600


func _top_bar_action_buttons() -> Array[Button]:
	var out: Array[Button] = []
	for b in [app.idle_btn, app.speed_btn, app.pause_btn, _autofarm_btn, app.tech_btn, app.diplo_btn, app.theme_btn, app.music_btn, _settings_btn]:
		if b != null:
			out.append(b)
	return out


func _sync_top_bar_rows(two_row: bool) -> void:
	if app._is_touch_ui or app.top_bar == null:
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
		_top_btn_bar.theme = app.top_bar.theme
		app.canvas_layer.add_child(_top_btn_bar)
		app.canvas_layer.move_child(_top_btn_bar, app.top_bar.get_index() + 1)
	if _top_two_row_mode == two_row:
		if _top_btn_bar != null:
			_top_btn_bar.visible = app.top_bar.visible and two_row
		return
	_top_two_row_mode = two_row
	var target_parent: Node = _top_btn_bar if two_row else app.top_bar
	for b in _top_bar_action_buttons():
		if b.get_parent() != target_parent:
			b.reparent(target_parent, false)
	if _top_btns_sep != null:
		_top_btns_sep.visible = not two_row
	if _top_btn_bar != null:
		_top_btn_bar.visible = app.top_bar.visible and two_row


func _apply_hud_zoom() -> void:
	var z = app._effective_hud_zoom()
	var bar_z = app._hud_bar_zoom()
	if app._last_built_theme_zoom > 0.0 and absf(z - app._last_built_theme_zoom) > 0.02:
		app._apply_unified_ui_theme()
	if app.settings._settings_hud_zoom_slider != null and absf(app.settings._settings_hud_zoom_slider.value - app._hud_zoom) > 0.01:
		app.settings._settings_hud_zoom_slider.set_value_no_signal(app._hud_zoom)

	# Always zoom Startscreen, Modals, Charts, Map Builder & Tech/Stats tables on BOTH Desktop and Android!
	app.menu_screens._apply_startscreen_zoom(z)
	app._apply_modal_zoom(z)
	if is_instance_valid(app.setup_dialog._scenario_editor):
		app.setup_dialog._scenario_editor.set_hud_zoom(z)

	if app._is_touch_ui:
		app.mobile_hud._apply_responsive_layout()
		return

	var vp_sz = app.get_viewport().get_visible_rect().size if app.get_viewport() != null else Vector2(1280.0, 720.0)
	var vp_w_now = vp_sz.x
	var vp_h_now = vp_sz.y

	# Adaptive 1-row / 2-row TopBar so fonts, icons & buttons zoom smoothly up to 200% without clipping!
	var two_row = (1050.0 * z > vp_w_now)
	_sync_top_bar_rows(two_row)

	var res_fit = z if not two_row else minf(z, clampf((vp_w_now - 36.0) / 580.0, 0.60, app.settings.HUD_ZOOM_MAX))
	var btn_fit = z if not two_row else minf(z, clampf((vp_w_now - 36.0) / 580.0, 0.60, app.settings.HUD_ZOOM_MAX))

	var row1_h := roundf(44.0 * bar_z) if not two_row else roundf(40.0 * res_fit)
	var row2_h := 0.0 if not two_row else roundf(36.0 * btn_fit)
	var top_h := row1_h if not two_row else (row1_h + row2_h + 6.0)
	var bot_h := roundf(188.0 * bar_z)
	if vp_h_now > 100.0 and (top_h + bot_h) > vp_h_now * 0.76:
		var avail_bot := maxf(roundf(140.0), vp_h_now * 0.76 - top_h)
		bot_h = minf(bot_h, avail_bot)

	if app.top_bar_bg != null:
		app.top_bar_bg.offset_bottom = top_h
	if app.top_bar != null:
		app.top_bar.offset_top = roundf(3.0 * minf(bar_z, res_fit))
		app.top_bar.offset_bottom = row1_h - roundf(2.0 * minf(bar_z, res_fit))
		app.top_bar.add_theme_constant_override("separation", maxi(4, int(round(5.0 * res_fit))))
	if _top_btn_bar != null and two_row:
		_top_btn_bar.offset_top = row1_h + 2.0
		_top_btn_bar.offset_bottom = top_h - 3.0
		_top_btn_bar.add_theme_constant_override("separation", maxi(3, int(round(4.0 * btn_fit))))
		_top_btn_bar.visible = app.top_bar.visible
	if app.results._postgame_bar != null:
		app.results._postgame_bar.offset_top = top_h + 8.0
		app.results._postgame_bar.offset_bottom = top_h + 8.0 + roundf(44.0 * z)
	app.results._apply_replay_bar_zoom(z, top_h, vp_w_now)
	if _theme_quick_panel != null:
		var qw := clampf(roundf(340.0 * z), 300.0, maxf(260.0, vp_w_now - 24.0))
		_theme_quick_panel.custom_minimum_size = Vector2(qw, 0.0)
		_theme_quick_panel.offset_right = -12.0
		_theme_quick_panel.offset_left = -(qw + 12.0)
		_theme_quick_panel.offset_top = top_h + 4.0
		_theme_quick_panel.offset_bottom = top_h + 4.0
		_theme_quick_panel.reset_size()
	_ensure_bottom_hud_segments()
	var orig_hud = app.theme_loader.is_sandstone_hud()
	if app.bottom_bar != null:
		app.bottom_bar.offset_top = -bot_h
	var eff_bot_z := bot_h / 188.0
	var max_left_w := roundf(vp_w_now * 0.25)
	var max_mm_w := roundf(vp_w_now * 0.30)
	if _bot_left_orig_wrap != null:
		# Keep original 1997 left box generous & readable while guaranteeing >=45% width for ActionGrid!
		var left_w := minf(roundf(256.0 * eff_bot_z) if orig_hud else roundf(265.0 * eff_bot_z), max_left_w)
		_bot_left_orig_wrap.custom_minimum_size = Vector2(left_w, 0.0)
		if app.left_info != null:
			app.left_info.custom_minimum_size = Vector2.ZERO
	elif app.left_info != null:
		app.left_info.custom_minimum_size = Vector2(minf(roundf(265.0 * eff_bot_z), max_left_w), 0.0)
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
		if app.minimap != null:
			app.minimap.custom_minimum_size = Vector2.ZERO
	elif app.minimap != null:
		var fb_mm_w := minf(roundf(320.0 * eff_bot_z), max_mm_w)
		app.minimap.custom_minimum_size = Vector2(fb_mm_w, roundf(fb_mm_w * 168.0 / 320.0))
	if _bot_mid_orig_bg != null:
		_bot_mid_orig_bg.queue_redraw()
	if app.objective_label != null:
		app.objective_label.offset_top = top_h + 6.0
		app.objective_label.offset_bottom = top_h + 34.0 * z
		app.objective_label.add_theme_font_size_override("font_size", int(round(16.0 * z)))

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
		app.idle_btn: roundf(94.0 * btn_fit),
		app.speed_btn: roundf(52.0 * btn_fit),
		app.pause_btn: roundf(38.0 * btn_fit),
		_autofarm_btn: roundf(80.0 * btn_fit),
		app.tech_btn: roundf(54.0 * btn_fit),
		app.diplo_btn: roundf(58.0 * btn_fit),
		app.theme_btn: roundf(62.0 * btn_fit),
		app.music_btn: roundf(68.0 * btn_fit),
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
	if app.selection_label != null:
		app.selection_label.add_theme_font_size_override("font_size", int(round(15.0 * z)))
	if app.hint_label != null:
		app.hint_label.add_theme_font_size_override("font_size", int(round(14.0 * z)))
	if _sel_stats_lbl != null:
		_sel_stats_lbl.add_theme_font_size_override("font_size", int(round(14.0 * z)))

	# Scale all existing ActionGrid tiles, labels & corner badges live with HUD zoom (max 2 rows!)
	if app.action_grid != null:
		var gsep := maxi(4, int(round(4.0 * eff_bot_z)))
		app.action_grid.add_theme_constant_override("h_separation", gsep)
		app.action_grid.add_theme_constant_override("v_separation", gsep)
		var tsz := _action_tile_size()
		var tile_fs := int(round(12.0 * z))
		for ch in app.action_grid.get_children():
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
		_sync_action_grid_columns()
	_refresh_selection_portrait()

	# Scale Desktop Toast dynamically below TopBar / ReplayBar (never overlaps status bar!)
	_sync_desktop_toast_layout()

	# Scale Chat Feed + Chat Bar dynamically above bottom HUD (never overlaps!)
	_sync_chat_feed_layout()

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
	app.controls._apply_custom_cursors()
