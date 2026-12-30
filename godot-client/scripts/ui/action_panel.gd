extends RefCounted

const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiPeers := preload("res://scripts/ui/ui_peers.gd")

const UiThemeManagerScript := preload("res://scripts/ui_theme_manager.gd")

var session: GameSession
var views: SceneViews
var peers: UiPeers


func _init(p_session: GameSession, p_views: SceneViews, p_peers: UiPeers) -> void:
	session = p_session
	views = p_views
	peers = p_peers


var _last_action_context: String = ""
var _build_page: int = 0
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


func _rebuild_action_panel(force: bool) -> void:
	var ctx := "none"
	var selected_b: Dictionary = {}
	var production_json := "[]"
	var me = session.local_player_dict()
	var my_techs: Array = me.get("techs", [])

	if session.bridge.is_replay_active():
		ctx = "replay_observer"
	elif not views.renderer.selected_unit_ids.is_empty():
		var sel_art = peers.controls._selected_artifact_ids()
		if not peers.controls._selected_villager_ids().is_empty():
			var completed := 0
			for b in session.latest_snapshot.get("buildings", []):
				if int(b.owner) == session.bridge.get_local_player_id() and int(b.build_percent) == 100:
					completed += 1
			ctx = "villager:%s:%d:%s:%s:%d:%d:%d:%d:%d" % [str(views.renderer.selected_unit_ids), _build_page, str(me.get("age", "")), str(me.get("civ", "")), completed, my_techs.size(), int(me.get("wood", 0)), int(me.get("stone", 0)), int(me.get("gold", 0))]
		elif not peers.controls._selected_unit_ids_of("Priest").is_empty():
			ctx = "priest:%d" % views.renderer.selected_unit_ids.size()
		elif not peers.controls._selected_unit_ids_of("TransportShip").is_empty():
			ctx = "transport:%d" % views.renderer.selected_unit_ids.size()
		elif not peers.controls._selected_unit_ids_of("TradeBoat").is_empty():
			var tr_res := "Wood"
			var tr_ids = peers.controls._selected_unit_ids_of("TradeBoat")
			for u in session.latest_snapshot.get("units", []):
				if int(u["id"]) == tr_ids[0]:
					tr_res = str(u.get("trade_resource", "Wood"))
					break
			ctx = "trader:%d:%s" % [views.renderer.selected_unit_ids.size(), tr_res]
		elif not sel_art.is_empty() and sel_art.size() == views.renderer.selected_unit_ids.size():
			ctx = "artifact:%d" % sel_art.size()
		else:
			ctx = "military:%d" % views.renderer.selected_unit_ids.size()
	elif views.renderer.selected_building_id >= 0:
		for b in session.latest_snapshot.get("buildings", []):
			if int(b["id"]) == views.renderer.selected_building_id:
				selected_b = b
				production_json = session.bridge.get_production_json(int(b.id))
				ctx = "building:%d:%d:%s:%d:%s" % [int(b.id), int(b.build_percent), str(b.train_queue), my_techs.size(), production_json]
				break

	if not force and ctx == _last_action_context:
		return
	_last_action_context = ctx

	for child in views.action_grid.get_children():
		child.queue_free()

	var packed_sel := PackedInt32Array(views.renderer.selected_unit_ids)

	if ctx == "replay_observer":
		views.selection_label.text = "Replay — Beobachter-Modus"
		views.hint_label.text = "Freie Kamera & Einheiten-Inspektion (1x–8x Vorspulen oben)."
		return

	if ctx.begins_with("villager:"):
		views.selection_label.text = "Dorfbewohner (%d) — %s" % [views.renderer.selected_unit_ids.size(), "Wirtschaft & Hafen" if _build_page == 0 else "Militär & Verteidigung"]
		views.hint_label.text = "Tippe Ressource zum Sammeln oder wähle Bauwerk." if session.is_touch_ui else "Rechtsklick: Sammeln/Jagen/Bauen | [Del] Auflösen"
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
			var status_raw = session.bridge.get_building_status_json(idx)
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
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if session.is_touch_ui else Control.SIZE_SHRINK_BEGIN
			var disp_lbl := base_lbl
			var disp_tip := "%s\n%s\n%s" % [base_lbl.split("\n")[0], _cost_text(real_cost), base_tip]
			if locked_age or locked_prereq:
				var req_parts: Array[String] = []
				if locked_age and not req_age.is_empty():
					req_parts.append(peers.hud._age_short_label(req_age))
				if locked_prereq and not miss_pr.is_empty():
					req_parts.append(_building_german_name(miss_pr))
				disp_lbl = "✕ " + base_lbl.split("\n")[0] + ("\n" + " + ".join(req_parts) if not req_parts.is_empty() else "")
				disp_tip = "%s\nGesperrt: %s" % [disp_tip, reason if not reason.is_empty() else " + ".join(req_parts)]
			elif not affordable:
				disp_lbl = base_lbl
				disp_tip = "%s\nZu wenig Rohstoffe: %s" % [disp_tip, reason]
			btn.text = disp_lbl
			_style_hud_action_button(btn, str(binfo.get("icon", "")), disp_tip)
			var orig_hud = views.theme_loader.is_sandstone_hud()
			if locked_age or locked_prereq:
				if orig_hud:
					btn.add_theme_stylebox_override("normal", peers.theme_ui._make_button_style(Color(0.70, 0.63, 0.50, 0.94), Color(0.42, 0.32, 0.18, 0.92), 2, 4, 4))
					btn.add_theme_stylebox_override("hover", peers.theme_ui._make_button_style(Color(0.70, 0.63, 0.50, 0.94), Color(0.42, 0.32, 0.18, 0.92), 2, 4, 4))
					btn.add_theme_color_override("font_color", Color(0.24, 0.17, 0.09))
					btn.modulate = Color(0.84, 0.80, 0.74, 0.92)
				else:
					btn.add_theme_stylebox_override("normal", peers.theme_ui._make_button_style(Color(0.16, 0.14, 0.12, 0.90), Color(0.46, 0.40, 0.32, 0.88), 2, 4, 4))
					btn.add_theme_stylebox_override("hover", peers.theme_ui._make_button_style(Color(0.22, 0.19, 0.15, 0.95), Color(0.72, 0.58, 0.34, 0.95), 2, 4, 4))
					btn.add_theme_color_override("font_color", Color(0.84, 0.80, 0.72))
					btn.modulate = Color(0.82, 0.80, 0.76, 0.90)
				_add_tile_corner_badge(btn, "✕", Color(0.95, 0.88, 0.72))
			elif not affordable:
				var u_bg := UiThemeManagerScript.unaffordable_bg(orig_hud, peers.settings._colorblind_mode)
				var u_bd := UiThemeManagerScript.unaffordable_border(orig_hud, peers.settings._colorblind_mode)
				var u_exp := UiThemeManagerScript.HOVER_EXPAND_PX if orig_hud else 0.0
				btn.add_theme_stylebox_override("normal", UiThemeManagerScript.make_flat(u_bg, u_bd, 3, 4, 4, 4, 0.0))
				btn.add_theme_stylebox_override("hover", UiThemeManagerScript.make_flat(u_bg if orig_hud else u_bg.lightened(0.08), u_bd, 3, 4, 4, 4, u_exp))
				btn.add_theme_stylebox_override("pressed", UiThemeManagerScript.make_flat(u_bg.darkened(0.10), u_bd, 3, 4, 4, 4, 0.0))
				btn.add_theme_stylebox_override("focus", UiThemeManagerScript.make_flat(u_bg, u_bd, 3, 4, 4, 4, 0.0))
				btn.add_theme_color_override("font_color", Color(0.06, 0.14, 0.32) if (peers.settings._colorblind_mode and orig_hud) else (Color(0.42, 0.06, 0.02) if orig_hud else Color(0.92, 0.96, 1.0)))
				_add_tile_corner_badge(btn, "!", UiThemeManagerScript.unaffordable_badge(peers.settings._colorblind_mode))
			if session.is_touch_ui:
				btn.mouse_filter = Control.MOUSE_FILTER_PASS
				_bind_action_help(btn, disp_tip)
			var click_can := can_build
			btn.pressed.connect(func() -> void:
				if btn.get_meta("help_shown", false):
					return
				if click_can:
					views.audio_mgr.play_sfx("UiClick")
					peers.controls._begin_build_ghost(idx, fp)
				else:
					views.audio_mgr.play_sfx("UiError")
					peers.hud._show_toast(disp_tip)
			)
			views.action_grid.add_child(btn)
		if session.is_touch_ui:
			_add_action_button("Stopp", func() -> void: session.bridge.issue_stop_units(packed_sel), "cmd_stop")
			var del_txt := "Sicher?\nLöschen" if Time.get_ticks_msec() <= peers.controls._delete_confirm_until_ms else "Löschen"
			_add_action_button(del_txt, func() -> void: peers.controls._trigger_delete_selected_with_confirm(), "cmd_delete")
	elif ctx.begins_with("priest:"):
		views.selection_label.text = "Priester (%d)" % views.renderer.selected_unit_ids.size()
		views.hint_label.text = "Tippe verwundeten Freund = Heilen | Feind = Bekehren" if session.is_touch_ui else "Rechtsklick Freund = Heilen | Feind = Bekehren (Wololo!)"
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: session.bridge.issue_stop_units(packed_sel), "cmd_stop")
		_add_action_button(_format_action_label("Patrouille [P]"), func() -> void: peers.controls._command_mode = "patrol", "cmd_patrol")
		if session.is_touch_ui:
			var del_txt := "Sicher?\nLöschen" if Time.get_ticks_msec() <= peers.controls._delete_confirm_until_ms else "Löschen"
			_add_action_button(del_txt, func() -> void: peers.controls._trigger_delete_selected_with_confirm(), "cmd_delete")
	elif ctx.begins_with("transport:"):
		views.selection_label.text = "Transportschiff (%d)" % views.renderer.selected_unit_ids.size()
		views.hint_label.text = "Landeinheit wählen & Schiff antippen zum Einsteigen | 'Ausladen' für Küste" if session.is_touch_ui else "Landeinheiten rechtsklicken auf Schiff | 'Ausladen' für Küste"
		_add_action_button("Truppen\nausladen", func() -> void: peers.controls._command_mode = "unload", "cmd_unload")
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: session.bridge.issue_stop_units(packed_sel), "cmd_stop")
		if session.is_touch_ui:
			var del_txt := "Sicher?\nLöschen" if Time.get_ticks_msec() <= peers.controls._delete_confirm_until_ms else "Löschen"
			_add_action_button(del_txt, func() -> void: peers.controls._trigger_delete_selected_with_confirm(), "cmd_delete")
	elif ctx.begins_with("trader:"):
		var tr_cur := ctx.split(":")[2] if ctx.split(":").size() > 2 else "Wood"
		views.selection_label.text = "Handelsboot (%d)" % views.renderer.selected_unit_ids.size()
		views.hint_label.text = "Tippe fremden/eigenen Hafen für Handelsroute | Fracht wählen" if session.is_touch_ui else "Rechtsklick auf fremden oder zweiten eigenen Hafen = Handelsroute | Fracht wählen"
		_add_action_button(("✓ Holz" if tr_cur == "Wood" else "Holz") + "\nhandeln", func() -> void:
			session.bridge.issue_set_trade_resource(packed_sel, 1)
			_rebuild_action_panel(true), "res_wood", "20 Holz gegen Gold am Zielhafen tauschen (Original 1997)")
		_add_action_button(("✓ Nahrung" if tr_cur == "Food" else "Nahrung") + "\nhandeln", func() -> void:
			session.bridge.issue_set_trade_resource(packed_sel, 0)
			_rebuild_action_panel(true), "res_food", "20 Nahrung gegen Gold am Zielhafen tauschen (Original 1997)")
		_add_action_button(("✓ Stein" if tr_cur == "Stone" else "Stein") + "\nhandeln", func() -> void:
			session.bridge.issue_set_trade_resource(packed_sel, 2)
			_rebuild_action_panel(true), "res_stone", "20 Stein gegen Gold am Zielhafen tauschen (Original 1997)")
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: session.bridge.issue_stop_units(packed_sel), "cmd_stop")
		if session.is_touch_ui:
			var del_txt := "Sicher?\nLöschen" if Time.get_ticks_msec() <= peers.controls._delete_confirm_until_ms else "Löschen"
			_add_action_button(del_txt, func() -> void: peers.controls._trigger_delete_selected_with_confirm(), "cmd_delete")
	elif ctx.begins_with("artifact:"):
		views.selection_label.text = "Antikes Artefakt (%d)" % views.renderer.selected_unit_ids.size()
		views.hint_label.text = "Tippe Ziel zum Rollen | Tippe eigenes Transportschiff zum Verschiffen!" if session.is_touch_ui else "Rechtsklick: Rollen auf Rädern | Rechtsklick auf Transportschiff: Verschiffen"
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: session.bridge.issue_stop_units(packed_sel), "cmd_stop")
	elif ctx.begins_with("military:"):
		views.selection_label.text = "Militär / Flotte (%d)" % views.renderer.selected_unit_ids.size()
		views.hint_label.text = "Tippe Boden = Marsch | Feind = Angriff | Doppel-Tippen = Alle" if session.is_touch_ui else "[A] Angriff-Marsch | [P] Patrouille | [S] Stopp | [Strg+1..9] Gruppe"
		_add_action_button(_format_action_label("Angriff [A]"), func() -> void: peers.controls._command_mode = "attack_move", "cmd_attack", "Angriffs-Marsch: greift Gegner auf dem Weg automatisch an")
		_add_action_button(_format_action_label("Patrouille [P]"), func() -> void: peers.controls._command_mode = "patrol", "cmd_patrol", "Patrouille zwischen Startpunkt und Zielpunkt")
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: session.bridge.issue_stop_units(packed_sel), "cmd_stop")
		_add_action_button("Aggressiv", func() -> void: session.bridge.issue_set_stance(packed_sel, 0), "stat_attack", "Haltung: Aggressiv (verfolgt Feinde in Sichtweite)")
		_add_action_button("Defensiv", func() -> void: session.bridge.issue_set_stance(packed_sel, 1), "stat_shield", "Haltung: Defensiv (verteidigt nahe Umgebung)")
		_add_action_button("Standhaft", func() -> void: session.bridge.issue_set_stance(packed_sel, 2), "stat_armor", "Haltung: Standhaft (hält Position)")
		_add_action_button("Kein Angr.", func() -> void: session.bridge.issue_set_stance(packed_sel, 3), "cmd_stop", "Haltung: Kein automatischer Angriff")
		if session.is_touch_ui:
			var del_txt := "Sicher?\nAuflösen" if Time.get_ticks_msec() <= peers.controls._delete_confirm_until_ms else "Auflösen"
			_add_action_button(del_txt, func() -> void: peers.controls._trigger_delete_selected_with_confirm(), "cmd_delete")
	elif ctx.begins_with("building:") and not selected_b.is_empty():
		var bkind := str(selected_b["kind"])
		var bid := int(selected_b["id"])
		var bpct := int(selected_b.get("build_percent", 100))
		var qlen := int(selected_b.get("queue_len", 0))
		views.selection_label.text = "%s (%d/%d HP | Bau %d%%)" % [
			_building_german_name(bkind), int(selected_b["hp"]), int(selected_b["max_hp"]), bpct
		]
		if bpct < 100:
			views.hint_label.text = "Im Bau — weitere Dorfbewohner beschleunigen den Bau."
			if session.is_touch_ui:
				var del_txt := "Sicher?\nAbreißen" if Time.get_ticks_msec() <= peers.controls._delete_confirm_until_ms else "Abreißen"
				_add_action_button(del_txt, func() -> void: peers.controls._trigger_delete_selected_with_confirm(), "cmd_delete")
			_sync_action_grid_columns()
			peers.hud._refresh_selection_portrait()
			return
		views.hint_label.text = "Tippe 'Sammelpunkt' für Zielpunkt." if session.is_touch_ui else "Rechtsklick setzt Sammelpunkt | Queue: %d | [Del] Abreißen" % qlen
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
				_add_action_button(chip_lbl, func() -> void: session.bridge.issue_cancel_train(bid, cancel_idx), peers.hud._unit_kind_to_icon(qname), "Klick bricht letzte Einheit dieser Gruppe ab (100% Erstattung)", q_badge)
				grp_start = grp_end + 1
		elif qlen > 0:
			_add_action_button("Abbruch\n(100% Zur.)", func() -> void: session.bridge.issue_cancel_train(bid, 0), "cmd_delete", "Bricht aktuelles Training ab und erstattet Rohstoffe")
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
		if bkind == "Market" and int(selected_b.owner) == session.bridge.get_local_player_id():
			var sale := 85 if my_techs.has("Coinage") else 75
			var purchase := 115 if my_techs.has("Coinage") else 125
			_add_action_button("100H→%dG" % sale, func() -> void: session.bridge.issue_market_trade(1, 2, 100), "trade_wood_gold", "100 Holz für %d Gold verkaufen" % sale)
			_add_action_button("100N→%dG" % sale, func() -> void: session.bridge.issue_market_trade(0, 2, 100), "trade_food_gold", "100 Nahrung für %d Gold verkaufen" % sale)
			_add_action_button("%dG→100N" % purchase, func() -> void: session.bridge.issue_market_trade(2, 0, 100), "trade_gold_food", "100 Nahrung für %d Gold kaufen" % purchase)
			_add_action_button("%dG→100H" % purchase, func() -> void: session.bridge.issue_market_trade(2, 1, 100), "trade_gold_wood", "100 Holz für %d Gold kaufen" % purchase)
		if session.is_touch_ui:
			if bkind in ["TownCenter", "Barracks", "ArcheryRange", "Stable", "Dock", "Academy", "Temple", "SiegeWorkshop"]:
				_add_action_button("Sammelpunkt", func() -> void: peers.controls._command_mode = "rally", "cmd_rally")
			var del_b_txt := "Sicher?\nAbreißen" if Time.get_ticks_msec() <= peers.controls._delete_confirm_until_ms else "Abreißen"
			_add_action_button(del_b_txt, func() -> void: peers.controls._trigger_delete_selected_with_confirm(), "cmd_delete")
	else:
		if session.is_touch_ui:
			views.selection_label.text = "Touch-Steuerung aktiv"
			views.hint_label.text = "1 Finger: Karte | 2 Finger: Zoom | Tippen: Wählen & Befehle"
		else:
			views.selection_label.text = "Bereit — Einheit oder Gebäude anklicken"
			views.hint_label.text = "[.] Freier Arbeiter | [H] Basis | [Enter] Chat | [ESC] Pause"
	_sync_action_grid_columns()
	peers.hud._refresh_selection_portrait()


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
	if not session.is_touch_ui:
		return raw_label
	var out := raw_label
	for tag in [" [F]", " [Q]", " [G]", " [E]", " [D]", " [M]", " [B]", " [R]", " [T]", " [W]", " [X]", " [A]", " [P]", " [S]", " [V]", " [U]"]:
		out = out.replace(tag, "")
	return out


func _action_tile_size() -> Vector2:
	if session.is_touch_ui:
		var z = peers.theme_ui._effective_hud_zoom()
		return Vector2(roundf(114.0 * z), roundf(48.0 * z))
	# Authentic 1997 proportions: large icon-first square tiles, STRICTLY max 2 rows inside BottomBar!
	# Scales linearly with HUD zoom all the way up to 200% (3.00x) with no premature 114px cap!
	var bar_z = peers.theme_ui._hud_bar_zoom()
	var bot_h = -views.bottom_bar.offset_top if (views.bottom_bar != null and views.bottom_bar.offset_top < -100.0) else roundf(188.0 * bar_z)
	var eff_z = bot_h / 188.0
	var s := clampf(floorf((bot_h - roundf(28.0 * eff_z)) * 0.5), 54.0, 260.0)
	return Vector2(s, s)


func _sync_action_grid_columns() -> void:
	if views.action_grid == null:
		return
	if session.is_touch_ui:
		# The mobile layout chooses three or four columns from the safe area.
		return
	# Count live non-queued-for-deletion children so we keep at most 2 stacked rows!
	var cnt := 0
	for ch in views.action_grid.get_children():
		if not ch.is_queued_for_deletion():
			cnt += 1
	views.action_grid.columns = maxi(5, int(ceil(float(cnt) / 2.0)))


func _add_tile_corner_badge(btn: Button, badge_text: String, badge_col: Color) -> void:
	if session.is_touch_ui or badge_text.is_empty():
		return
	var z = peers.theme_ui._effective_hud_zoom()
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
		var p: Dictionary = session.local_player_dict()
		if owner_id >= 0:
			for cand in session.latest_snapshot.get("players", []):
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
		return views.theme_loader.get_building_icon(icon_key, age_i, civ_s, p_slot, tier_ov)
	return views.theme_loader.get_icon(icon_key)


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
	if not session.is_touch_ui and has_icon:
		btn.text = ""
		btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	else:
		btn.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.add_theme_font_size_override("font_size", 15 if session.is_touch_ui else int(round(12.0 * peers.theme_ui._effective_hud_zoom())))
	if views.theme_loader.is_sandstone_hud():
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
	var parsed = JSON.parse_string(session.bridge.get_production_json(bid))
	return parsed if parsed is Array else []


func _cost_text(cost: Dictionary, deficit := false, compact := false) -> String:
	var keys := ["food", "wood", "gold", "stone"]
	var labels := ["N", "H", "G", "S"] if compact else [" Nahrung", " Holz", " Gold", " Stein"]
	var me = session.local_player_dict() if deficit else {}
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
		"MissingAge": return "Ab " + peers.hud._age_label(str(row.age))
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
		return peers.hud._unit_kind_to_icon(str(row.unit))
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
		lines.append_array(peers.tooltips._format_unit_stat_lines(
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
	if int(row.index) == -1 and not session.is_touch_ui:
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
	var z = peers.theme_ui._effective_hud_zoom()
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
		peers.mobile_hud._show_touch_toast(tip)
	)


func _add_production_button(bid: int, row: Dictionary) -> void:
	var running_here: bool = row.status == "Running" and int(row.active) == bid
	var ready: bool = row.status == "Ready"
	var btn := Button.new()
	btn.custom_minimum_size = _action_tile_size()
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if session.is_touch_ui else Control.SIZE_SHRINK_BEGIN
	btn.text = str(row.name) + "\n" + ("Abbrechen" if running_here else _cost_text(row.cost, false, true))
	_style_hud_action_button(btn, _production_icon(row), "")
	btn.set_meta("production", row)
	btn.set_meta("cancel", running_here)
	btn.clip_text = true
	if session.is_touch_ui:
		btn.mouse_filter = Control.MOUSE_FILTER_PASS
		btn.add_theme_constant_override("icon_max_width", int(round(28.0 * peers.theme_ui._effective_hud_zoom())))
		btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		btn.resized.connect(_fit_touch_action.bind(btn))
		_bind_action_help(btn, peers.tooltips._strip_stat_tags(_production_tip(row)))
	elif btn.icon == null:
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	var orig = views.theme_loader.is_sandstone_hud()
	if running_here or (ready and row.has("tech")):
		var col := Color(0.98, 0.65, 0.14) if running_here else UiThemeManagerScript.status_ok_color(orig, peers.settings._colorblind_mode)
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
			var col := UiThemeManagerScript.unaffordable_border(orig, peers.settings._colorblind_mode)
			for state in ["normal", "hover"]:
				var sb := btn.get_theme_stylebox(state)
				var style := sb.duplicate() as StyleBoxFlat if sb != null else null
				if style != null:
					style.border_color = col
					style.set_border_width_all(3)
					btn.add_theme_stylebox_override(state, style)
			_add_tile_corner_badge(btn, "!", UiThemeManagerScript.unaffordable_badge(peers.settings._colorblind_mode))
		else:
			btn.self_modulate = Color(0.67, 0.67, 0.67, 0.88)
			_add_tile_corner_badge(btn, "–", Color.WHITE)
	btn.pressed.connect(func() -> void:
		if btn.get_meta("help_shown", false):
			return
		if running_here:
			session.bridge.issue_cancel_research(bid)
		elif not ready:
			peers.hud._show_toast(peers.tooltips._strip_stat_tags(_production_tip(row)))
			views.audio_mgr.play_sfx("UiError")
			return
		elif row.has("unit"):
			session.bridge.issue_train_unit(bid, int(row.index))
		elif int(row.index) == -1:
			session.bridge.issue_advance_age(bid)
		else:
			session.bridge.issue_research_tech(bid, int(row.index))
		views.audio_mgr.play_sfx("UiClick")
	)
	views.action_grid.add_child(btn)


func _add_action_button(label: String, callback: Callable, icon_key: String = "", tooltip: String = "", badge: String = "") -> void:
	var btn := Button.new()
	btn.text = label
	btn.custom_minimum_size = _action_tile_size()
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if session.is_touch_ui else Control.SIZE_SHRINK_BEGIN
	_style_hud_action_button(btn, icon_key, tooltip)
	if not badge.is_empty():
		_add_tile_corner_badge(btn, badge, Color(1.0, 0.92, 0.55))
	if session.is_touch_ui:
		btn.mouse_filter = Control.MOUSE_FILTER_PASS
	btn.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		callback.call()
	)
	views.action_grid.add_child(btn)


# ---------------------------------------------------------------------------
# Full Original AoE 1 Random Map / Skirmish Setup Dialog
# ---------------------------------------------------------------------------
