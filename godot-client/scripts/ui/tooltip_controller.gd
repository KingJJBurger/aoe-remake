extends RefCounted

const L10n := preload("res://scripts/ui/l10n.gd")
const UiContext := preload("res://scripts/ui/ui_context.gd")
const UiFormat := preload("res://scripts/ui/ui_format.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiNavigation := preload("res://scripts/ui/ui_navigation.gd")


var ui: UiContext
var session: GameSession
var views: SceneViews
var navigation: UiNavigation


func _init(p_ui: UiContext, p_session: GameSession, p_views: SceneViews, p_navigation: UiNavigation) -> void:
	ui = p_ui
	session = p_session
	views = p_views
	navigation = p_navigation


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


static func _extract_semantic_tag(ln: String) -> Array:
	for tag in ["@warn:", "@ok:", "@cost:", "@hint:", "@enemy:"]:
		if ln.begins_with(tag):
			return [tag, ln.substr(tag.length())]
	return ["", ln]


static func _pick_line_color(tag: String, ln: String, body_col: String, warn_col: String, ok_col: String, cost_col: String, hint_col: String) -> String:
	match tag:
		"@warn:", "@enemy:": return warn_col
		"@ok:": return ok_col
		"@cost:": return cost_col
		"@hint:": return hint_col
	if "Gesperrt" in ln or "Locked" in ln or "fehlen" in ln or "Missing" in ln or "Zu wenig" in ln or "Insufficient" in ln or "Benötigt" in ln or "Requires" in ln or "Noch " in ln:
		return warn_col
	if ln == "Bereit" or ln == "Ready" or ln.begins_with("✓"):
		return ok_col
	if "Nahrung" in ln or "Holz" in ln or "Gold" in ln or "Stein" in ln or "Food" in ln or "Wood" in ln or "Stone" in ln or " · " in ln:
		return cost_col
	if "Klicken" in ln or "Click" in ln or "Rechtsklick" in ln or "Right-click" in ln:
		return hint_col
	return body_col


func _format_hover_bbcode(raw_tip: String) -> String:
	if raw_tip.is_empty():
		return ""
	var light: bool = ui.hud.light_hud_surface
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
		var raw_ln := lines[i].strip_edges()
		if raw_ln.is_empty():
			continue
		var parsed_tag := _extract_semantic_tag(raw_ln)
		var tag := str(parsed_tag[0])
		var ln := str(parsed_tag[1])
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
				var pp_parsed := _extract_semantic_tag(pipe_parts[pi])
				var pp_tag := str(pp_parsed[0])
				var pp := str(pp_parsed[1])
				var pcol := _pick_line_color(pp_tag, pp, body_col, warn_col, ok_col, cost_col, hint_col)
				if pp_tag.is_empty():
					if "Rechtsklick" in pp or "Linksklick" in pp or "Schicke" in pp or "Right-click" in pp or "Left-click" in pp or "Send" in pp:
						pcol = hint_col
					elif "Feind" in pp or "Enemy" in pp:
						pcol = warn_col
				out.append("[color=%s]• %s[/color]" % [pcol, pp])
		else:
			var lcol := _pick_line_color(tag, ln, body_col, warn_col, ok_col, cost_col, hint_col)
			out.append("[color=%s]%s[/color]" % [lcol, esc])
	return "\n".join(out)


func _populate_hover_rich_text(raw_tip: String, z: float) -> void:
	if _hover_rtl == null:
		return
	_hover_rtl.clear()
	if raw_tip.is_empty():
		return
	var light: bool = ui.hud.light_hud_surface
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
		var raw_ln := lines[i].strip_edges()
		if raw_ln.is_empty():
			continue
		if not first_out:
			_hover_rtl.append_text("\n")
		first_out = false
		if raw_ln.begins_with("@stat:"):
			var sp := raw_ln.substr(6).split("|")
			if sp.size() >= 3:
				var ikey := sp[0]
				var slbl := sp[1].replace("[", "[lb]").replace("]", "[rb]")
				var sval := sp[2].replace("[", "[lb]").replace("]", "[rb]")
				var tex = ui.production.resolve_hud_icon(ikey) if not ikey.is_empty() else null
				if tex != null:
					_hover_rtl.add_image(tex, ico_w, ico_h, Color.WHITE, INLINE_ALIGNMENT_CENTER)
					_hover_rtl.append_text(" ")
				_hover_rtl.append_text("[color=%s]%s:[/color] [b][color=%s]%s[/color][/b]" % [body_col, slbl, stat_val_col, sval])
			continue
		var parsed_tag := _extract_semantic_tag(raw_ln)
		var tag := str(parsed_tag[0])
		var ln := str(parsed_tag[1])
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
				var pp_parsed := _extract_semantic_tag(pipe_parts[pi])
				var pp_tag := str(pp_parsed[0])
				var pp := str(pp_parsed[1])
				var pcol := _pick_line_color(pp_tag, pp, body_col, warn_col, ok_col, cost_col, hint_col)
				if pp_tag.is_empty():
					if "Rechtsklick" in pp or "Linksklick" in pp or "Schicke" in pp or "Right-click" in pp or "Left-click" in pp or "Send" in pp:
						pcol = hint_col
					elif "Feind" in pp or "Enemy" in pp:
						pcol = warn_col
				_hover_rtl.append_text("\n[color=%s]• %s[/color]" % [pcol, pp])
		else:
			var lcol := _pick_line_color(tag, ln, body_col, warn_col, ok_col, cost_col, hint_col)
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
	var z = ui.layout.effective_hud_zoom()
	var vp_h = views.renderer.get_viewport_rect().size.y
	var top_h = views.top_bar_bg.offset_bottom if views.top_bar_bg != null else roundf(44.0 * ui.layout.hud_bar_zoom())
	var bot_h = -views.bottom_bar.offset_top if views.bottom_bar != null else roundf(188.0 * ui.layout.hud_bar_zoom())
	var tip := ""
	if over_action_btn:
		if hovered.has_meta("production"):
			tip = ui.production.production_tip(hovered.get_meta("production"))
			if hovered.get_meta("cancel", false):
				tip += "\n@hint:" + L10n.t("prod.cancel_research_tip")
		else:
			tip = str(hovered.get_meta("hud_tip", ""))
	elif mouse_vp.y >= top_h and mouse_vp.y <= vp_h - bot_h:
		# Always update hovered_entity (highlight ring & dynamic cursor),
		# but only show floating map-entity help box while holding Shift!
		var map_tip := ui.entities.describe_entity_at(views.renderer.get_global_mouse_position())
		if shift_held:
			tip = map_tip
	if tip.is_empty():
		views.hover_panel.visible = false
	else:
		views.hover_label.text = UiFormat.strip_stat_tags(tip)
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


# Read-only access for the scene smoke tests.
func _describe_entity_at(world_pos: Vector2, touch_mode: bool = false) -> String:
	return ui.entities.describe_entity_at(world_pos, touch_mode)
