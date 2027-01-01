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


var _diplo_refresh_accum: float = 0.0
var _diplo_list_vbox: VBoxContainer
func _build_diplomacy_panel() -> void:
	ui.dialogs.diplo_panel = navigation.make_modal_panel(350.0, 220.0)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	ui.dialogs.diplo_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	margin.add_child(vbox)

	var title := Label.new()
	ui_theme_provider.bind_label(title, UiThemeProviderScript.ROLE_TEXT_HEADING)
	L10n.bind_text(title, "diplo.title")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var diplo_scroll := ScrollContainer.new()
	diplo_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	diplo_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(diplo_scroll)

	_diplo_list_vbox = VBoxContainer.new()
	_diplo_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_diplo_list_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_diplo_list_vbox.add_theme_constant_override("separation", 8 if session.is_touch_ui else 4)
	diplo_scroll.add_child(_diplo_list_vbox)

	var close := Button.new()
	L10n.bind_text(close, "common.close")
	if session.is_touch_ui:
		close.custom_minimum_size = Vector2(0, 48)
	close.pressed.connect(func() -> void:
		ui.dialogs.diplo_panel.visible = false
		navigation.backdrop_requested.emit()
	)
	vbox.add_child(close)


func _refresh_diplomacy_panel() -> void:
	for c in _diplo_list_vbox.get_children():
		c.queue_free()
	var local_pid = session.bridge.get_local_player_id()
	var me = session.local_player_dict()
	var my_diplo: Dictionary = me.get("diplomacy", {})
	var fee := int(me.get("tribute_fee_pct", 25))

	for p in session.latest_snapshot.get("players", []):
		var pid := int(p["player_id"])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		_diplo_list_vbox.add_child(row)

		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var status_txt := L10n.t("diplo.defeated") if bool(p["defeated"]) else L10n.t("diplo.team_score", [int(p["team"]), int(p["score"])])
		lbl.text = "%s (%s) — %s" % [str(p["username"]), UiFormat.age_label(str(p["age"])), status_txt]
		row.add_child(lbl)

		if pid != local_pid and not bool(p["defeated"]):
			var cur_st := str(my_diplo.get(str(pid), "Enemy"))
			var ally_bg := Color(0.10, 0.34, 0.62, 0.98) if ui.preferences.colorblind_mode else Color(0.14, 0.44, 0.20, 0.98)
			var ally_bd := Color(0.38, 0.80, 1.0, 1.0) if ui.preferences.colorblind_mode else Color(0.45, 0.96, 0.52, 1.0)
			var enemy_bg := Color(0.64, 0.30, 0.04, 0.98) if ui.preferences.colorblind_mode else Color(0.50, 0.14, 0.14, 0.98)
			var enemy_bd := Color(1.0, 0.68, 0.20, 1.0) if ui.preferences.colorblind_mode else Color(1.0, 0.42, 0.38, 1.0)
			var st_defs := [
				[0, L10n.t("diplo.ally"), ally_bg, ally_bd],
				[1, L10n.t("diplo.neutral"), Color(0.46, 0.34, 0.10, 0.98), Color(0.98, 0.80, 0.34, 1.0)],
				[2, L10n.t("diplo.enemy"), enemy_bg, enemy_bd],
			]
			var cur_idx := 0 if cur_st == "Ally" else (1 if cur_st == "Neutral" else 2)
			for sd in st_defs:
				var sidx: int = int(sd[0])
				var sname: String = str(sd[1])
				var active := (sidx == cur_idx)
				var sb_btn := Button.new()
				sb_btn.text = ("● " + sname) if active else sname
				sb_btn.custom_minimum_size = Vector2(90 if session.is_touch_ui else 82, 42 if session.is_touch_ui else 30)
				if active:
					var act_sb := UiThemeManagerScript.make_flat(sd[2], sd[3], 2, 6, 4, 4)
					sb_btn.add_theme_stylebox_override("normal", act_sb)
					sb_btn.add_theme_stylebox_override("hover", act_sb)
					sb_btn.add_theme_stylebox_override("pressed", act_sb)
					sb_btn.add_theme_stylebox_override("focus", act_sb)
					sb_btn.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
					sb_btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
					sb_btn.add_theme_color_override("font_pressed_color", Color(1.0, 1.0, 1.0))
				sb_btn.pressed.connect(func() -> void:
					views.audio_mgr.play_sfx("UiClick")
					session.bridge.issue_set_diplomacy(pid, sidx)
					if not session.bridge.is_multiplayer_active():
						session.bridge.step_local_sandbox()
					session.force_snapshot_refresh = true
					session.fetch_snapshot()
					_refresh_diplomacy_panel()
				)
				row.add_child(sb_btn)

			var trib_f := "+100F" if L10n.is_english() else "+100N"
			var trib_w := "+100W" if L10n.is_english() else "+100H"
			for res_pair in [[0, trib_f], [1, trib_w], [2, "+100G"]]:
				var ridx: int = int(res_pair[0])
				var tbtn := Button.new()
				tbtn.text = str(res_pair[1])
				tbtn.disabled = not me.get("has_market", false)
				if tbtn.disabled:
					tbtn.tooltip_text = L10n.t("diplo.tribute_need_market")
				else:
					tbtn.tooltip_text = L10n.t("diplo.tribute_free") if fee == 0 else L10n.t("diplo.tribute_fee", [fee, 100 + fee])
				if session.is_touch_ui:
					tbtn.custom_minimum_size = Vector2(72, 42)
				tbtn.pressed.connect(func() -> void:
					session.bridge.issue_send_tribute(pid, ridx, 100)
					views.audio_mgr.play_sfx("MarketTrade")
				)
				row.add_child(tbtn)


func _on_diplomacy_pressed() -> void:
	var opening := not ui.dialogs.diplo_panel.visible
	navigation.close_requested.emit()
	ui.dialogs.diplo_panel.visible = opening
	if opening:
		_diplo_refresh_accum = 0.0
		_refresh_diplomacy_panel()
	navigation.backdrop_requested.emit()
