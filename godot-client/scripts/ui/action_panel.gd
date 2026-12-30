extends RefCounted

const UiContext := preload("res://scripts/ui/ui_context.gd")
const UiFormat := preload("res://scripts/ui/ui_format.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")

const UiThemeManagerScript := preload("res://scripts/ui_theme_manager.gd")

var ui: UiContext
var session: GameSession
var views: SceneViews


func _init(p_ui: UiContext, p_session: GameSession, p_views: SceneViews) -> void:
	ui = p_ui
	session = p_session
	views = p_views


var _last_action_context: String = ""
var _build_page: int = 0


func _rebuild_action_panel(force: bool) -> void:
	var ctx := "none"
	var selected_b: Dictionary = {}
	var production_json := "[]"
	var me = session.local_player_dict()
	var my_techs: Array = me.get("techs", [])

	if session.bridge.is_replay_active():
		ctx = "replay_observer"
	elif not views.renderer.selected_unit_ids.is_empty():
		var sel_art = ui.selection.selected_artifact_ids()
		if not ui.selection.selected_villager_ids().is_empty():
			var completed := 0
			for b in session.latest_snapshot.get("buildings", []):
				if int(b.owner) == session.bridge.get_local_player_id() and int(b.build_percent) == 100:
					completed += 1
			ctx = "villager:%s:%d:%s:%s:%d:%d:%d:%d:%d" % [str(views.renderer.selected_unit_ids), _build_page, str(me.get("age", "")), str(me.get("civ", "")), completed, my_techs.size(), int(me.get("wood", 0)), int(me.get("stone", 0)), int(me.get("gold", 0))]
		elif not ui.selection.selected_unit_ids_of("Priest").is_empty():
			ctx = "priest:%d" % views.renderer.selected_unit_ids.size()
		elif not ui.selection.selected_unit_ids_of("TransportShip").is_empty():
			ctx = "transport:%d" % views.renderer.selected_unit_ids.size()
		elif not ui.selection.selected_unit_ids_of("TradeBoat").is_empty():
			var tr_res := "Wood"
			var tr_ids = ui.selection.selected_unit_ids_of("TradeBoat")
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
		var menu := ui.hud.BUILD_ECON if _build_page == 0 else ui.hud.BUILD_MIL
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
			base_lbl += "\n" + ui.production.cost_text(real_cost, false, true)
			var can_build := bool(status_obj.get("can_build", true))
			var locked_age := bool(status_obj.get("locked_age", false))
			var locked_prereq := bool(status_obj.get("locked_prereq", false))
			var affordable := bool(status_obj.get("affordable", true))
			var reason := str(status_obj.get("reason", ""))
			var req_age := str(status_obj.get("required_age", ""))
			var miss_pr := str(status_obj.get("missing_prereq", ""))
			var btn := Button.new()
			var tile_sz := ui.layout.action_tile_size()
			btn.custom_minimum_size = tile_sz
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if session.is_touch_ui else Control.SIZE_SHRINK_BEGIN
			var disp_lbl := base_lbl
			var disp_tip := "%s\n%s\n%s" % [base_lbl.split("\n")[0], ui.production.cost_text(real_cost), base_tip]
			if locked_age or locked_prereq:
				var req_parts: Array[String] = []
				if locked_age and not req_age.is_empty():
					req_parts.append(UiFormat.age_short_label(req_age))
				if locked_prereq and not miss_pr.is_empty():
					req_parts.append(UiFormat.building_german_name(miss_pr))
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
					btn.add_theme_stylebox_override("normal", UiFormat.make_button_style(Color(0.70, 0.63, 0.50, 0.94), Color(0.42, 0.32, 0.18, 0.92), 2, 4, 4))
					btn.add_theme_stylebox_override("hover", UiFormat.make_button_style(Color(0.70, 0.63, 0.50, 0.94), Color(0.42, 0.32, 0.18, 0.92), 2, 4, 4))
					btn.add_theme_color_override("font_color", Color(0.24, 0.17, 0.09))
					btn.modulate = Color(0.84, 0.80, 0.74, 0.92)
				else:
					btn.add_theme_stylebox_override("normal", UiFormat.make_button_style(Color(0.16, 0.14, 0.12, 0.90), Color(0.46, 0.40, 0.32, 0.88), 2, 4, 4))
					btn.add_theme_stylebox_override("hover", UiFormat.make_button_style(Color(0.22, 0.19, 0.15, 0.95), Color(0.72, 0.58, 0.34, 0.95), 2, 4, 4))
					btn.add_theme_color_override("font_color", Color(0.84, 0.80, 0.72))
					btn.modulate = Color(0.82, 0.80, 0.76, 0.90)
				_add_tile_corner_badge(btn, "✕", Color(0.95, 0.88, 0.72))
			elif not affordable:
				var u_bg := UiThemeManagerScript.unaffordable_bg(orig_hud, ui.preferences.colorblind_mode)
				var u_bd := UiThemeManagerScript.unaffordable_border(orig_hud, ui.preferences.colorblind_mode)
				var u_exp := UiThemeManagerScript.HOVER_EXPAND_PX if orig_hud else 0.0
				btn.add_theme_stylebox_override("normal", UiThemeManagerScript.make_flat(u_bg, u_bd, 3, 4, 4, 4, 0.0))
				btn.add_theme_stylebox_override("hover", UiThemeManagerScript.make_flat(u_bg if orig_hud else u_bg.lightened(0.08), u_bd, 3, 4, 4, 4, u_exp))
				btn.add_theme_stylebox_override("pressed", UiThemeManagerScript.make_flat(u_bg.darkened(0.10), u_bd, 3, 4, 4, 4, 0.0))
				btn.add_theme_stylebox_override("focus", UiThemeManagerScript.make_flat(u_bg, u_bd, 3, 4, 4, 4, 0.0))
				btn.add_theme_color_override("font_color", Color(0.06, 0.14, 0.32) if (ui.preferences.colorblind_mode and orig_hud) else (Color(0.42, 0.06, 0.02) if orig_hud else Color(0.92, 0.96, 1.0)))
				_add_tile_corner_badge(btn, "!", UiThemeManagerScript.unaffordable_badge(ui.preferences.colorblind_mode))
			if session.is_touch_ui:
				btn.mouse_filter = Control.MOUSE_FILTER_PASS
				_bind_action_help(btn, disp_tip)
			var click_can := can_build
			btn.pressed.connect(func() -> void:
				if btn.get_meta("help_shown", false):
					return
				if click_can:
					views.audio_mgr.play_sfx("UiClick")
					ui.events.begin_build_ghost_requested.emit(idx, fp)
				else:
					views.audio_mgr.play_sfx("UiError")
					ui.events.toast_requested.emit(disp_tip)
			)
			views.action_grid.add_child(btn)
		if session.is_touch_ui:
			_add_action_button("Stopp", func() -> void: session.bridge.issue_stop_units(packed_sel), "cmd_stop")
			var del_txt := "Sicher?\nLöschen" if Time.get_ticks_msec() <= ui.hud.delete_confirm_until_ms else "Löschen"
			_add_action_button(del_txt, func() -> void: ui.events.trigger_delete_selected_with_confirm_requested.emit(), "cmd_delete")
	elif ctx.begins_with("priest:"):
		views.selection_label.text = "Priester (%d)" % views.renderer.selected_unit_ids.size()
		views.hint_label.text = "Tippe verwundeten Freund = Heilen | Feind = Bekehren" if session.is_touch_ui else "Rechtsklick Freund = Heilen | Feind = Bekehren (Wololo!)"
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: session.bridge.issue_stop_units(packed_sel), "cmd_stop")
		_add_action_button(_format_action_label("Patrouille [P]"), func() -> void: ui.hud.command_mode = "patrol", "cmd_patrol")
		if session.is_touch_ui:
			var del_txt := "Sicher?\nLöschen" if Time.get_ticks_msec() <= ui.hud.delete_confirm_until_ms else "Löschen"
			_add_action_button(del_txt, func() -> void: ui.events.trigger_delete_selected_with_confirm_requested.emit(), "cmd_delete")
	elif ctx.begins_with("transport:"):
		views.selection_label.text = "Transportschiff (%d)" % views.renderer.selected_unit_ids.size()
		views.hint_label.text = "Landeinheit wählen & Schiff antippen zum Einsteigen | 'Ausladen' für Küste" if session.is_touch_ui else "Landeinheiten rechtsklicken auf Schiff | 'Ausladen' für Küste"
		_add_action_button("Truppen\nausladen", func() -> void: ui.hud.command_mode = "unload", "cmd_unload")
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: session.bridge.issue_stop_units(packed_sel), "cmd_stop")
		if session.is_touch_ui:
			var del_txt := "Sicher?\nLöschen" if Time.get_ticks_msec() <= ui.hud.delete_confirm_until_ms else "Löschen"
			_add_action_button(del_txt, func() -> void: ui.events.trigger_delete_selected_with_confirm_requested.emit(), "cmd_delete")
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
			var del_txt := "Sicher?\nLöschen" if Time.get_ticks_msec() <= ui.hud.delete_confirm_until_ms else "Löschen"
			_add_action_button(del_txt, func() -> void: ui.events.trigger_delete_selected_with_confirm_requested.emit(), "cmd_delete")
	elif ctx.begins_with("artifact:"):
		views.selection_label.text = "Antikes Artefakt (%d)" % views.renderer.selected_unit_ids.size()
		views.hint_label.text = "Tippe Ziel zum Rollen | Tippe eigenes Transportschiff zum Verschiffen!" if session.is_touch_ui else "Rechtsklick: Rollen auf Rädern | Rechtsklick auf Transportschiff: Verschiffen"
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: session.bridge.issue_stop_units(packed_sel), "cmd_stop")
	elif ctx.begins_with("military:"):
		views.selection_label.text = "Militär / Flotte (%d)" % views.renderer.selected_unit_ids.size()
		views.hint_label.text = "Tippe Boden = Marsch | Feind = Angriff | Doppel-Tippen = Alle" if session.is_touch_ui else "[A] Angriff-Marsch | [P] Patrouille | [S] Stopp | [Strg+1..9] Gruppe"
		_add_action_button(_format_action_label("Angriff [A]"), func() -> void: ui.hud.command_mode = "attack_move", "cmd_attack", "Angriffs-Marsch: greift Gegner auf dem Weg automatisch an")
		_add_action_button(_format_action_label("Patrouille [P]"), func() -> void: ui.hud.command_mode = "patrol", "cmd_patrol", "Patrouille zwischen Startpunkt und Zielpunkt")
		_add_action_button(_format_action_label("Stopp [S]"), func() -> void: session.bridge.issue_stop_units(packed_sel), "cmd_stop")
		_add_action_button("Aggressiv", func() -> void: session.bridge.issue_set_stance(packed_sel, 0), "stat_attack", "Haltung: Aggressiv (verfolgt Feinde in Sichtweite)")
		_add_action_button("Defensiv", func() -> void: session.bridge.issue_set_stance(packed_sel, 1), "stat_shield", "Haltung: Defensiv (verteidigt nahe Umgebung)")
		_add_action_button("Standhaft", func() -> void: session.bridge.issue_set_stance(packed_sel, 2), "stat_armor", "Haltung: Standhaft (hält Position)")
		_add_action_button("Kein Angr.", func() -> void: session.bridge.issue_set_stance(packed_sel, 3), "cmd_stop", "Haltung: Kein automatischer Angriff")
		if session.is_touch_ui:
			var del_txt := "Sicher?\nAuflösen" if Time.get_ticks_msec() <= ui.hud.delete_confirm_until_ms else "Auflösen"
			_add_action_button(del_txt, func() -> void: ui.events.trigger_delete_selected_with_confirm_requested.emit(), "cmd_delete")
	elif ctx.begins_with("building:") and not selected_b.is_empty():
		var bkind := str(selected_b["kind"])
		var bid := int(selected_b["id"])
		var bpct := int(selected_b.get("build_percent", 100))
		var qlen := int(selected_b.get("queue_len", 0))
		views.selection_label.text = "%s (%d/%d HP | Bau %d%%)" % [
			UiFormat.building_german_name(bkind), int(selected_b["hp"]), int(selected_b["max_hp"]), bpct
		]
		if bpct < 100:
			views.hint_label.text = "Im Bau — weitere Dorfbewohner beschleunigen den Bau."
			if session.is_touch_ui:
				var del_txt := "Sicher?\nAbreißen" if Time.get_ticks_msec() <= ui.hud.delete_confirm_until_ms else "Abreißen"
				_add_action_button(del_txt, func() -> void: ui.events.trigger_delete_selected_with_confirm_requested.emit(), "cmd_delete")
			_sync_action_grid_columns()
			ui.events.refresh_selection_portrait_requested.emit()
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
				_add_action_button(chip_lbl, func() -> void: session.bridge.issue_cancel_train(bid, cancel_idx), UiFormat.unit_kind_to_icon(qname), "Klick bricht letzte Einheit dieser Gruppe ab (100% Erstattung)", q_badge)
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
				_add_action_button("Sammelpunkt", func() -> void: ui.hud.command_mode = "rally", "cmd_rally")
			var del_b_txt := "Sicher?\nAbreißen" if Time.get_ticks_msec() <= ui.hud.delete_confirm_until_ms else "Abreißen"
			_add_action_button(del_b_txt, func() -> void: ui.events.trigger_delete_selected_with_confirm_requested.emit(), "cmd_delete")
	else:
		if session.is_touch_ui:
			views.selection_label.text = "Touch-Steuerung aktiv"
			views.hint_label.text = "1 Finger: Karte | 2 Finger: Zoom | Tippen: Wählen & Befehle"
		else:
			views.selection_label.text = "Bereit — Einheit oder Gebäude anklicken"
			views.hint_label.text = "[.] Freier Arbeiter | [H] Basis | [Enter] Chat | [ESC] Pause"
	_sync_action_grid_columns()
	ui.events.refresh_selection_portrait_requested.emit()


func _format_action_label(raw_label: String) -> String:
	if not session.is_touch_ui:
		return raw_label
	var out := raw_label
	for tag in [" [F]", " [Q]", " [G]", " [E]", " [D]", " [M]", " [B]", " [R]", " [T]", " [W]", " [X]", " [A]", " [P]", " [S]", " [V]", " [U]"]:
		out = out.replace(tag, "")
	return out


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
	var z = ui.layout.effective_hud_zoom()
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


func _style_hud_action_button(btn: Button, icon_key: String, tip: String) -> void:
	var has_icon := false
	if not icon_key.is_empty():
		var tex := ui.production.resolve_hud_icon(icon_key)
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
	btn.add_theme_font_size_override("font_size", 15 if session.is_touch_ui else int(round(12.0 * ui.layout.effective_hud_zoom())))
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


func _fit_touch_action(btn: Button) -> void:
	var z = ui.layout.effective_hud_zoom()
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
		ui.events.touch_toast_requested.emit(tip)
	)


func _add_production_button(bid: int, row: Dictionary) -> void:
	var running_here: bool = row.status == "Running" and int(row.active) == bid
	var ready: bool = row.status == "Ready"
	var btn := Button.new()
	btn.custom_minimum_size = ui.layout.action_tile_size()
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if session.is_touch_ui else Control.SIZE_SHRINK_BEGIN
	btn.text = str(row.name) + "\n" + ("Abbrechen" if running_here else ui.production.cost_text(row.cost, false, true))
	_style_hud_action_button(btn, ui.production.production_icon(row), "")
	btn.set_meta("production", row)
	btn.set_meta("cancel", running_here)
	btn.clip_text = true
	if session.is_touch_ui:
		btn.mouse_filter = Control.MOUSE_FILTER_PASS
		btn.add_theme_constant_override("icon_max_width", int(round(28.0 * ui.layout.effective_hud_zoom())))
		btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		btn.resized.connect(_fit_touch_action.bind(btn))
		_bind_action_help(btn, UiFormat.strip_stat_tags(ui.production.production_tip(row)))
	elif btn.icon == null:
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	var orig = views.theme_loader.is_sandstone_hud()
	if running_here or (ready and row.has("tech")):
		var col := Color(0.98, 0.65, 0.14) if running_here else UiThemeManagerScript.status_ok_color(orig, ui.preferences.colorblind_mode)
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
			var col := UiThemeManagerScript.unaffordable_border(orig, ui.preferences.colorblind_mode)
			for state in ["normal", "hover"]:
				var sb := btn.get_theme_stylebox(state)
				var style := sb.duplicate() as StyleBoxFlat if sb != null else null
				if style != null:
					style.border_color = col
					style.set_border_width_all(3)
					btn.add_theme_stylebox_override(state, style)
			_add_tile_corner_badge(btn, "!", UiThemeManagerScript.unaffordable_badge(ui.preferences.colorblind_mode))
		else:
			btn.self_modulate = Color(0.67, 0.67, 0.67, 0.88)
			_add_tile_corner_badge(btn, "–", Color.WHITE)
	btn.pressed.connect(func() -> void:
		if btn.get_meta("help_shown", false):
			return
		if running_here:
			session.bridge.issue_cancel_research(bid)
		elif not ready:
			ui.events.toast_requested.emit(UiFormat.strip_stat_tags(ui.production.production_tip(row)))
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
	btn.custom_minimum_size = ui.layout.action_tile_size()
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
