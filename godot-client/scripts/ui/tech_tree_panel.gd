extends RefCounted

const L10n := preload("res://scripts/ui/l10n.gd")
const UiContext := preload("res://scripts/ui/ui_context.gd")
const UiFormat := preload("res://scripts/ui/ui_format.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiNavigation := preload("res://scripts/ui/ui_navigation.gd")

const UiThemeManagerScript := preload("res://scripts/ui_theme_manager.gd")
const UiThemeProviderScript := preload("res://scripts/ui_theme_provider.gd")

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


var _tech_refresh_at := 0
var _tech_context := ""
var _tech_tabs: TabContainer
var _tech_hdr_lbl: Label
var _tech_age_bar: HBoxContainer
var _tech_bldg_vbox: VBoxContainer
var _tech_list_vbox: VBoxContainer
func _build_tech_tree_panel() -> void:
	ui.dialogs.tech_panel = navigation.make_modal_panel(540.0, 315.0)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	ui.dialogs.tech_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	margin.add_child(vbox)

	var title := Label.new()
	ui_theme_provider.bind_label(title, UiThemeProviderScript.ROLE_TEXT_HEADING)
	title.text = "Technologiebaum & Gebäude-Ketten"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", int(round(22.0 * session.hud_zoom)))
	ui.dialogs.tech_title_lbl = title
	vbox.add_child(title)

	_tech_hdr_lbl = Label.new()
	_tech_hdr_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tech_hdr_lbl.add_theme_font_size_override("font_size", int(round(16.0 * session.hud_zoom)))
	vbox.add_child(_tech_hdr_lbl)

	# 4-Age visual progression bar
	_tech_age_bar = HBoxContainer.new()
	_tech_age_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	_tech_age_bar.add_theme_constant_override("separation", 8)
	vbox.add_child(_tech_age_bar)

	_tech_tabs = TabContainer.new()
	_tech_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_tech_tabs)

	# Tab 1: Gebäude-Ketten (Visual icon progression!)
	var bldg_scroll := ScrollContainer.new()
	bldg_scroll.name = "Gebäude-Ketten"
	bldg_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tech_tabs.add_child(bldg_scroll)
	var bm := MarginContainer.new()
	bm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bm.add_theme_constant_override("margin_left", 10)
	bm.add_theme_constant_override("margin_right", 10)
	bm.add_theme_constant_override("margin_top", 10)
	bm.add_theme_constant_override("margin_bottom", 10)
	bldg_scroll.add_child(bm)
	_tech_bldg_vbox = VBoxContainer.new()
	_tech_bldg_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tech_bldg_vbox.add_theme_constant_override("separation", 10)
	bm.add_child(_tech_bldg_vbox)

	# Tab 2: Technologien nach Gebäude (Visual tech cards!)
	var tech_scroll := ScrollContainer.new()
	tech_scroll.name = "Technologien"
	tech_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tech_tabs.add_child(tech_scroll)
	var tm := MarginContainer.new()
	tm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tm.add_theme_constant_override("margin_left", 10)
	tm.add_theme_constant_override("margin_right", 10)
	tm.add_theme_constant_override("margin_top", 10)
	tm.add_theme_constant_override("margin_bottom", 10)
	tech_scroll.add_child(tm)
	_tech_list_vbox = VBoxContainer.new()
	_tech_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tech_list_vbox.add_theme_constant_override("separation", 12)
	tm.add_child(_tech_list_vbox)

	var close := Button.new()
	close.text = "Schließen"
	close.custom_minimum_size = Vector2(0, 48 if session.is_touch_ui else 38)
	close.pressed.connect(func() -> void:
		ui.dialogs.tech_panel.visible = false
		navigation.backdrop_requested.emit()
	)
	vbox.add_child(close)


func _make_tech_visual_card(icon_key: String, title_txt: String, sub_txt: String, state_txt: String, card_bg: Color, card_bd: Color, title_col: Color, sub_col: Color, state_col: Color) -> PanelContainer:
	var z = ui.layout.effective_hud_zoom()
	var pc := PanelContainer.new()
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pc.add_theme_stylebox_override("panel", UiThemeManagerScript.make_flat(card_bg, card_bd, 2, int(round(8.0 * z)), int(round(6.0 * z)), 5))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", int(round(8.0 * z)))
	pc.add_child(h)
	var tex = ui.production.resolve_hud_icon(icon_key) if not icon_key.is_empty() else null
	if tex != null:
		var ico := TextureRect.new()
		var isz := roundf(40.0 * z)
		ico.custom_minimum_size = Vector2(isz, isz)
		ico.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ico.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ico.texture = tex
		h.add_child(ico)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 2)
	h.add_child(v)
	var tl := Label.new()
	tl.text = title_txt
	tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tl.add_theme_font_size_override("font_size", int(round(16.0 * z)))
	tl.add_theme_color_override("font_color", title_col)
	v.add_child(tl)
	if not sub_txt.is_empty():
		var sl := Label.new()
		sl.text = sub_txt
		sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sl.add_theme_font_size_override("font_size", int(round(14.5 * z)))
		sl.add_theme_color_override("font_color", sub_col)
		v.add_child(sl)
	if not state_txt.is_empty():
		var st := Label.new()
		st.text = state_txt
		st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		st.add_theme_font_size_override("font_size", int(round(14.5 * z)))
		st.add_theme_color_override("font_color", state_col)
		v.add_child(st)
	return pc


func _refresh_tech_tree_panel() -> void:
	if _tech_bldg_vbox == null or _tech_list_vbox == null or _tech_age_bar == null:
		return
	for box in [_tech_age_bar, _tech_bldg_vbox, _tech_list_vbox]:
		for ch in box.get_children():
			ch.queue_free()

	var me = session.local_player_dict()
	var done: Array = me.get("techs", [])
	var cur_age := str(me.get("age", "Stone"))
	var age_order := ["Stone", "Tool", "Bronze", "Iron"]
	var age_names := [L10n.age_name("Stone"), L10n.age_name("Tool"), L10n.age_name("Bronze"), L10n.age_name("Iron")]
	var cur_age_idx := maxi(age_order.find(cur_age), 0)
	var orig = views.theme_loader.is_sandstone_hud()

	var c_title: Color = ui_theme_provider.color(UiThemeProviderScript.ROLE_TEXT_PRIMARY)
	var c_sub: Color = ui_theme_provider.color(UiThemeProviderScript.ROLE_TEXT_SECONDARY)
	var c_ok: Color = ui_theme_provider.color(UiThemeProviderScript.ROLE_TEXT_SUCCESS)
	var c_lock: Color = ui_theme_provider.color(UiThemeProviderScript.ROLE_TEXT_MUTED)
	var c_card_ok_bg := Color(0.96, 0.92, 0.82, 0.98) if orig else Color(0.14, 0.12, 0.09, 0.96)
	var c_card_done_bg := (Color(0.84, 0.91, 0.98, 0.98) if ui.preferences.colorblind_mode else Color(0.86, 0.95, 0.84, 0.98)) if orig else (Color(0.08, 0.20, 0.30, 0.96) if ui.preferences.colorblind_mode else Color(0.10, 0.22, 0.13, 0.96))
	var c_card_lock_bg := Color(0.84, 0.78, 0.66, 0.88) if orig else Color(0.09, 0.085, 0.075, 0.88)
	var c_bd_norm := Color(0.48, 0.34, 0.16, 0.95) if orig else Color(0.56, 0.45, 0.24, 0.90)

	var civ_id := str(me.get("civ", "Greek"))
	var civ_disp := L10n.civ_name(civ_id)
	var full_tt := bool(session.latest_snapshot.get("full_tech_tree", false))
	var rest_raw = session.bridge.get_civ_restrictions_json(civ_id, full_tt)
	var rest_parsed = JSON.parse_string(rest_raw) if not rest_raw.is_empty() else {}
	var locked_techs: Array = rest_parsed.get("locked_techs", []) if (rest_parsed is Dictionary) else []
	var locked_units: Array = rest_parsed.get("locked_units", []) if (rest_parsed is Dictionary) else []
	var c_civ_lock: Color = ui_theme_provider.color(UiThemeProviderScript.ROLE_TEXT_DANGER)
	var tt_mode_note := L10n.t("tt.all_techs") if full_tt else L10n.t("tt.civ_locks", [locked_techs.size() + locked_units.size()])
	var z = ui.layout.effective_hud_zoom()
	if ui.dialogs.tech_title_lbl != null:
		ui.dialogs.tech_title_lbl.text = L10n.t("tt.title")
		ui.dialogs.tech_title_lbl.add_theme_font_size_override("font_size", int(round(22.0 * z)))
	_tech_hdr_lbl.text = L10n.t("tt.header", [civ_disp, L10n.age_name(cur_age), done.size(), tt_mode_note])
	_tech_hdr_lbl.add_theme_font_size_override("font_size", int(round(16.0 * z)))
	ui_theme_provider.bind_label(_tech_hdr_lbl, UiThemeProviderScript.ROLE_TEXT_SECONDARY)

	for i in range(4):
		var reached := i <= cur_age_idx
		var is_cur := i == cur_age_idx
		var pill := PanelContainer.new()
		var pbg := c_card_done_bg if is_cur else (c_card_ok_bg if reached else c_card_lock_bg)
		var pbd := c_ok if is_cur else c_bd_norm
		pill.add_theme_stylebox_override("panel", UiThemeManagerScript.make_flat(pbg, pbd, 2 if is_cur else 1, int(round(12.0 * z)), int(round(5.0 * z)), 4))
		var pl := Label.new()
		pl.text = ("★ " + age_names[i]) if is_cur else (("✓ " + age_names[i]) if reached else age_names[i])
		pl.add_theme_font_size_override("font_size", int(round(16.0 * z)))
		ui_theme_provider.bind_label(pl, UiThemeProviderScript.ROLE_TEXT_SUCCESS if reached else UiThemeProviderScript.ROLE_TEXT_MUTED)
		pill.add_child(pl)
		_tech_age_bar.add_child(pill)
		if i < 3:
			var arr := Label.new()
			arr.text = "→"
			arr.add_theme_font_size_override("font_size", int(round(16.0 * z)))
			ui_theme_provider.bind_label(arr, UiThemeProviderScript.ROLE_TEXT_SECONDARY)
			_tech_age_bar.add_child(arr)

	var bldg_groups := [
		{
			"name": L10n.t("tt.group_econ"),
			"items": [
				[2, "Granary", "bldg_granary"],
				[8, "Market", "bldg_market"],
				[9, "Farm", "bldg_farm"],
				[3, "StoragePit", "bldg_storage_pit"],
				[16, "Dock", "bldg_dock"],
			],
		},
		{
			"name": L10n.t("tt.group_mil"),
			"items": [
				[4, "Barracks", "bldg_barracks"],
				[5, "ArcheryRange", "bldg_archery_range"],
				[6, "Stable", "bldg_stable"],
				[7, "WatchTower", "bldg_watch_tower"],
				[10, "StoneWall", "bldg_stone_wall"],
			],
		},
		{
			"name": L10n.t("tt.group_endgame"),
			"items": [
				[11, "Temple", "bldg_temple"],
				[12, "Academy", "bldg_academy"],
				[13, "SiegeWorkshop", "bldg_siege_workshop"],
				[14, "GovernmentCenter", "bldg_government_center"],
				[15, "Wonder", "bldg_wonder"],
			],
		},
	]
	for grp in bldg_groups:
		var gh := Label.new()
		gh.text = str(grp["name"])
		gh.add_theme_font_size_override("font_size", int(round(18.0 * z)))
		ui_theme_provider.bind_label(gh, UiThemeProviderScript.ROLE_TEXT_HEADING)
		_tech_bldg_vbox.add_child(gh)
		var ggrid := GridContainer.new()
		ggrid.columns = 2 if session.is_touch_ui else 3
		ggrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ggrid.add_theme_constant_override("h_separation", 8)
		ggrid.add_theme_constant_override("v_separation", 8)
		_tech_bldg_vbox.add_child(ggrid)
		for it in grp["items"]:
			var bidx: int = int(it[0])
			var raw = session.bridge.get_building_status_json(bidx)
			var st = JSON.parse_string(raw) if not raw.is_empty() else {}
			var locked := not bool(st.get("can_build", false))
			var req_age_disp := L10n.age_name(str(st.get("required_age_key", st.get("required_age", ""))))
			var b_reason := ""
			if locked:
				var r_parts: Array[String] = []
				if bool(st.get("locked_age", false)):
					r_parts.append(L10n.t("prod.missing_age", [req_age_disp]))
				if bool(st.get("locked_prereq", false)):
					var pkey := str(st.get("missing_prereq_key", ""))
					if pkey == "civ_unavailable":
						r_parts.append(L10n.t("prod.unavailable"))
					else:
						r_parts.append(L10n.t("prod.missing_tech", [L10n.prereq_key_label(pkey, str(st.get("missing_prereq", "")))]))
				if not bool(st.get("affordable", true)):
					var m_cost: Dictionary = st.get("missing_resources_map", {})
					var miss_txt := ui.production.cost_text(m_cost, false, true) if not m_cost.is_empty() else str(st.get("missing_resources", ""))
					if not miss_txt.is_empty():
						r_parts.append(L10n.t("prod.unaffordable", [miss_txt]))
				b_reason = " · ".join(r_parts) if not r_parts.is_empty() else str(st.get("reason", ""))
			var card := _make_tech_visual_card(
				str(it[2]),
				L10n.building_name(str(it[1])),
				req_age_disp + " · " + ui.production.cost_text(st.get("cost", {}), false, true),
				b_reason if locked else L10n.t("tt.buildable"),
				c_card_lock_bg if locked else c_card_ok_bg,
				c_bd_norm if locked else c_ok,
				c_lock if locked else c_title,
				c_sub,
				c_lock if locked else c_ok,
			)
			ggrid.add_child(card)

	var ror_on := bool(session.latest_snapshot.get("ror_techs", true))
	var custom_on := bool(session.latest_snapshot.get("custom_techs", true))
	var tech_groups := {}
	for row in ui.production.production_rows(-1):
		if row.has("tech") and row.tech != null:
			if bool(row.get("ror", false)) and not ror_on:
				continue
			if bool(row.get("custom", false)) and not custom_on:
				continue
			if not bool(row.get("original", true)) and not bool(row.get("ror", false)) and not bool(row.get("custom", false)) and not (ror_on or custom_on):
				continue
		var group := str(row.building)
		if not tech_groups.has(group):
			tech_groups[group] = []
		tech_groups[group].append(row)
	if not locked_units.is_empty():
		var uh := Label.new()
		uh.text = L10n.t("tt.locked_units", [civ_disp])
		uh.add_theme_font_size_override("font_size", int(round(18.0 * z)))
		ui_theme_provider.bind_label(uh, UiThemeProviderScript.ROLE_TEXT_DANGER)
		_tech_bldg_vbox.add_child(uh)
		var ulbl := Label.new()
		var u_names: PackedStringArray = PackedStringArray()
		for lu in locked_units:
			u_names.append("✕ " + L10n.unit_name(str(lu)))
		ulbl.text = "   ".join(u_names)
		ulbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ulbl.add_theme_font_size_override("font_size", int(round(16.0 * z)))
		ui_theme_provider.bind_label(ulbl, UiThemeProviderScript.ROLE_TEXT_DANGER)
		_tech_bldg_vbox.add_child(ulbl)

	for tgrp in tech_groups:
		var th := Label.new()
		th.text = L10n.building_name(str(tgrp))
		th.add_theme_font_size_override("font_size", int(round(18.0 * z)))
		ui_theme_provider.bind_label(th, UiThemeProviderScript.ROLE_TEXT_HEADING)
		_tech_list_vbox.add_child(th)
		var tgrid := GridContainer.new()
		tgrid.columns = 2 if session.is_touch_ui else 3
		tgrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tgrid.add_theme_constant_override("h_separation", 8)
		tgrid.add_theme_constant_override("v_separation", 8)
		_tech_list_vbox.add_child(tgrid)
		for row in tech_groups[tgrp]:
			var ready: bool = row.status == "Ready"
			var finished: bool = row.status == "Done"
			var blocked: bool = row.status in ["Unavailable", "Unaffordable"]
			var accent := c_ok if ready or finished else (c_civ_lock if blocked else c_lock)
			var details := "%s · %s s" % [ui.production.cost_text(row.cost, false, true), str(row.seconds).trim_suffix(".0")]
			var extra = UiFormat.strip_stat_tags(ui.production.production_detail(row))
			if not extra.is_empty():
				details += "\n" + extra
			var card := _make_tech_visual_card(ui.production.production_icon(row), L10n.production_row_name(row), details,
				UiFormat.strip_stat_tags(ui.production.production_status(row)), c_card_done_bg if finished else (c_card_ok_bg if ready else c_card_lock_bg),
				accent, c_title, c_sub, accent)
			tgrid.add_child(card)


# --- Top Bar & Multiplayer Callbacks ---

func _on_tech_tree_pressed() -> void:
	var opening := not ui.dialogs.tech_panel.visible
	navigation.close_requested.emit()
	ui.dialogs.tech_panel.visible = opening
	if opening:
		_refresh_tech_tree_panel()
	navigation.backdrop_requested.emit()
