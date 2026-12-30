extends RefCounted

const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiNavigation := preload("res://scripts/ui/ui_navigation.gd")
const UiPeers := preload("res://scripts/ui/ui_peers.gd")


var session: GameSession
var views: SceneViews
var navigation: UiNavigation
var peers: UiPeers


func _init(p_session: GameSession, p_views: SceneViews, p_navigation: UiNavigation, p_peers: UiPeers) -> void:
	session = p_session
	views = p_views
	navigation = p_navigation
	peers = p_peers


var _hover_rtl: RichTextLabel
var _last_hover_mouse: Vector2 = Vector2(-9999.0, -9999.0)
var _last_hover_ms: int = 0
var _last_hover_shift: bool = false


func _ensure_hover_rich_label() -> void:
	if views.hover_panel == null or views.hover_label == null or _hover_rtl != null:
		return
	var parent = views.hover_label.get_parent()
	views.hover_label.visible = false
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
	var light: bool = peers.hud.light_hud_surface
	var hdr_col := "#6b2b04" if light else "#f6d776"
	var sep_col := "#8a6d43" if light else "#6b5a3a"
	var cost_col := "#8a4200" if light else "#ffcb6b"
	var ok_col := "#0f5c1a" if light else "#6ee787"
	var warn_col := "#9c1c14" if light else "#ff7a6b"
	var hint_col := "#1d4f78" if light else "#8fd3ff"
	var body_col := "#2b1c0e" if light else "#ede6d6"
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
	var light: bool = peers.hud.light_hud_surface
	var hdr_col := "#6b2b04" if light else "#f6d776"
	var sep_col := "#8a6d43" if light else "#6b5a3a"
	var cost_col := "#8a4200" if light else "#ffcb6b"
	var ok_col := "#0f5c1a" if light else "#6ee787"
	var warn_col := "#9c1c14" if light else "#ff7a6b"
	var hint_col := "#1d4f78" if light else "#8fd3ff"
	var body_col := "#2b1c0e" if light else "#ede6d6"
	var stat_val_col := "#4a2204" if light else "#fff2c6"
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
				var tex = peers.action_panel._resolve_hud_icon(ikey) if not ikey.is_empty() else null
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
	if session.is_touch_ui or session.latest_snapshot.is_empty() or views.renderer.build_ghost_kind >= 0 or navigation.any_modal_open():
		views.renderer.hovered_entity = {}
		views.hover_panel.visible = false
		return
	var mouse_vp = views.canvas_layer.get_viewport().get_mouse_position()
	var hovered = views.canvas_layer.get_viewport().gui_get_hovered_control()
	var over_action_btn = (hovered is Button and views.action_grid.is_ancestor_of(hovered))
	var shift_held := Input.is_key_pressed(KEY_SHIFT)
	var now_ms := Time.get_ticks_msec()
	# Only throttle map-entity queries when mouse is stationary & Shift state unchanged; HUD action buttons stay instant!
	if not over_action_btn and shift_held == _last_hover_shift and mouse_vp.distance_squared_to(_last_hover_mouse) < 1.0 and (now_ms - _last_hover_ms) < 90:
		return
	_last_hover_mouse = mouse_vp
	_last_hover_ms = now_ms
	_last_hover_shift = shift_held
	views.renderer.hovered_entity = {}
	var z = peers.theme_ui._effective_hud_zoom()
	var vp_h = views.renderer.get_viewport_rect().size.y
	var top_h = views.top_bar_bg.offset_bottom if views.top_bar_bg != null else roundf(44.0 * peers.theme_ui._hud_bar_zoom())
	var bot_h = -views.bottom_bar.offset_top if views.bottom_bar != null else roundf(188.0 * peers.theme_ui._hud_bar_zoom())
	var tip := ""
	if over_action_btn:
		if hovered.has_meta("production"):
			tip = peers.action_panel._production_tip(hovered.get_meta("production"))
			if hovered.get_meta("cancel", false):
				tip += "\nKlicken zum Abbrechen · volle Erstattung"
		else:
			tip = str(hovered.get_meta("hud_tip", ""))
	elif mouse_vp.y >= top_h and mouse_vp.y <= vp_h - bot_h:
		# Always update hovered_entity (highlight ring & dynamic cursor),
		# but only show floating map-entity help box while holding Shift!
		var map_tip := _describe_entity_at(views.renderer.get_global_mouse_position())
		if shift_held:
			tip = map_tip
	if tip.is_empty():
		views.hover_panel.visible = false
	else:
		views.hover_label.text = _strip_stat_tags(tip)
		_ensure_hover_rich_label()
		if _hover_rtl != null:
			var fs := int(round(13.0 * z))
			_hover_rtl.add_theme_font_size_override("normal_font_size", fs)
			_hover_rtl.add_theme_font_size_override("bold_font_size", fs + 2)
			var max_hw := maxf(240.0, views.renderer.get_viewport_rect().size.x * 0.65)
			_hover_rtl.custom_minimum_size = Vector2(clampf(roundf(235.0 * z), 210.0, minf(720.0, max_hw)), 0.0)
			_populate_hover_rich_text(tip, z)
		views.hover_panel.visible = true
		views.hover_panel.move_to_front()
		views.hover_panel.reset_size()
		var vp_sz = views.renderer.get_viewport_rect().size
		var ps = views.hover_panel.size
		var hx := clampf(mouse_vp.x + 18.0 * z, 8.0, maxf(8.0, vp_sz.x - ps.x - 10.0))
		var hy := clampf(mouse_vp.y + 16.0 * z, top_h + 4.0, maxf(top_h + 4.0, vp_sz.y - bot_h - ps.y - 6.0))
		views.hover_panel.position = Vector2(hx, hy)


func _format_resource_hover_desc(r_id: int, sp: String, r_kind: String, fallback_rem: int, r_alive: bool, r_hp: int, r_mhp: int) -> String:
	var live_rem = session.bridge.get_resource_remaining(r_id)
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
	var tile = views.renderer.iso_to_tile_elevated(world_pos)
	# Never leak terrain, hills, units, resources, artifacts, or buildings inside unexplored black shroud!
	if not peers.controls._is_tile_explored(tile):
		var visible: Dictionary = views.renderer.find_nearest_static_resource(world_pos, 0.0, tile)
		return _static_resource_tip(visible, touch_mode) if not visible.is_empty() else ""
	var local_team = session.local_player_team()
	var unit_r = peers.controls._touch_unit_hit_radius() if touch_mode else 26.0
	var res_r = peers.controls._touch_resource_hit_radius() if touch_mode else 32.0
	for u in session.latest_snapshot.get("units", []):
		var u_tx := int(floor(float(u["pos_x_milli"]) / 1000.0))
		var u_ty := int(floor(float(u["pos_y_milli"]) / 1000.0))
		var enemy = session.player_team(int(u["owner"])) != local_team
		if enemy and not peers.controls._is_tile_visible(Vector2i(u_tx, u_ty)):
			continue
		var upos = views.renderer.tile_to_iso_elevated(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		if upos.distance_to(world_pos) <= unit_r:
			if not touch_mode:
				views.renderer.hovered_entity = {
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
	for r in session.latest_snapshot.get("resources", []):
		var rt: Dictionary = r["tile"]
		var r_tile := Vector2i(int(rt["x"]), int(rt["y"]))
		var sp := str(r.get("sprite", ""))
		var r_is_hunt := bool(r.get("is_huntable", false))
		if (r_is_hunt and not peers.controls._is_tile_visible(r_tile)) or (not r_is_hunt and not peers.controls._is_tile_explored(r_tile)):
			continue
		var rx := float(r.get("pos_x_milli", int(rt["x"]) * 1000 + 500)) / 1000.0
		var ry := float(r.get("pos_y_milli", int(rt["y"]) * 1000 + 500)) / 1000.0
		var rpos = views.renderer.tile_to_iso_elevated(rx, ry)
		var is_farm_hit := sp == "ResourceFarmPlot" and absi(tile.x - int(rt["x"])) <= 1 and absi(tile.y - int(rt["y"])) <= 1
		if is_farm_hit or rpos.distance_to(world_pos) <= res_r or (int(rt["x"]) == tile.x and int(rt["y"]) == tile.y):
			var r_alive := bool(r.get("alive", false))
			if not touch_mode and sp != "ResourceTreeStump":
				var is_predator := r_alive and sp in ["ResourceLion", "ResourceCrocodile", "ResourceElephant"]
				views.renderer.hovered_entity = {
					"kind": "resource",
					"id": int(r["id"]),
					"color": Color(1.0, 0.34, 0.22, 0.95) if is_predator else Color(1.0, 0.86, 0.28, 0.92),
				}
			return _format_resource_hover_desc(int(r["id"]), sp, str(r.get("kind", "")), int(r.get("remaining", 0)), r_alive, int(r.get("hp", 0)), int(r.get("max_hp", 0)))

	# 2. Static resources via O(1) spatial chunk lookup (eliminates 5,000+ per-frame tree scan on huge maps!)
	var sr = views.renderer.find_nearest_static_resource(world_pos, res_r, tile)
	if not sr.is_empty():
		return _static_resource_tip(sr, touch_mode)

	for a in session.latest_snapshot.get("artifacts", []):
		var ax := float(a.get("pos_x_milli", int(a["tile"]["x"]) * 1000 + 500)) / 1000.0
		var ay := float(a.get("pos_y_milli", int(a["tile"]["y"]) * 1000 + 500)) / 1000.0
		if not peers.controls._is_tile_explored(Vector2i(int(floor(ax)), int(floor(ay)))):
			continue
		var apos = views.renderer.tile_to_iso_elevated(ax, ay)
		if apos.distance_to(world_pos) <= res_r:
			if not touch_mode:
				views.renderer.hovered_entity = {"kind": "artifact", "id": int(a["id"]), "color": Color(1.0, 0.88, 0.25, 0.95)}
			var a_owner = a.get("owner", null)
			if a_owner == null:
				return "Antikes Artefakt (Neutral) — Schicke eine Einheit hin, um es zu übernehmen!"
			var owner_pid := int(a_owner)
			var owner_name := "Spieler %d" % (owner_pid + 1)
			for p in session.latest_snapshot.get("players", []):
				if int(p["player_id"]) == owner_pid:
					owner_name = str(p.get("username", owner_name))
					break
			if owner_pid == session.bridge.get_local_player_id():
				return "Antikes Artefakt (%s) — Linksklick: Auswählen | Rechtsklick: Rollen / Auf Transportschiff verladen" % owner_name
			return "Antikes Artefakt (Besitzer: %s) — Schicke eine Einheit hin zum Erobern!" % owner_name

	for rn in session.latest_snapshot.get("ruins", []):
		var rnt: Dictionary = rn["tile"]
		var rnpos = views.renderer.tile_to_iso_elevated(float(rnt["x"]) + 0.5, float(rnt["y"]) + 0.5)
		if rnpos.distance_to(world_pos) <= res_r:
			if not touch_mode:
				views.renderer.hovered_entity = {"kind": "ruin", "id": int(rn["id"]), "color": Color(1.0, 0.88, 0.25, 0.95)}
			var rn_owner = rn.get("owner", null)
			if rn_owner == null:
				return "Antike Ruine (Neutral) — Schicke eine Einheit hin zum Erobern!"
			var r_pid := int(rn_owner)
			var r_name := "Spieler %d" % (r_pid + 1)
			for p in session.latest_snapshot.get("players", []):
				if int(p["player_id"]) == r_pid:
					r_name = str(p.get("username", r_name))
					break
			return "Antike Ruine (Besitzer: %s) — Alle Ruinen halten startet den Sieg-Countdown!" % r_name

	for b in session.latest_snapshot.get("buildings", []):
		var bt: Dictionary = b["tile"]
		var fp := float(b.get("footprint", 2))
		var b_off := (fp - 1.0) * 0.5
		var bpos = views.renderer.tile_to_iso_elevated(float(bt["x"]) + b_off, float(bt["y"]) + b_off)
		if bpos.distance_to(world_pos) <= maxf(fp * 24.0, unit_r):
			var enemy = session.player_team(int(b["owner"])) != local_team
			if not touch_mode:
				views.renderer.hovered_entity = {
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

	var ttype = views.renderer.tile_type_at(tile.x, tile.y)
	if ttype == 5:
		return "Wasserfurt (Flachwasser) — Begehbar für Landtruppen & befahrbar für Schiffe"

	var elev = views.renderer.elevation_at(tile.x, tile.y)
	if elev > 0:
		return "Hügel (Höhe +%d) — +50%% Bergab-Kampfbonus, langsamer bergauf" % elev

	return ""


func _static_resource_tip(sr: Dictionary, touch_mode: bool) -> String:
	var sr_sp := str(sr.get("sprite", ""))
	var sr_id := int(sr.get("id", -1))
	if not touch_mode and sr_sp != "ResourceTreeStump" and sr_id >= 0:
		views.renderer.hovered_entity = {
			"kind": "resource",
			"id": sr_id,
			"color": Color(1.0, 0.86, 0.28, 0.92),
		}
	return _format_resource_hover_desc(sr_id, sr_sp, str(sr.get("kind", "")), int(sr.get("remaining", 0)), false, 0, 0)
