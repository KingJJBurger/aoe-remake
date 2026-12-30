extends RefCounted

const UiContext := preload("res://scripts/ui/ui_context.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiNavigation := preload("res://scripts/ui/ui_navigation.gd")
const UiPeers := preload("res://scripts/ui/ui_peers.gd")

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


var _toast_hide_at_ms: int:
	get: return ui.hud.toast_hide_at_ms
	set(value): ui.hud.toast_hide_at_ms = value
var _android_back_quit_until_ms: int = 0

# Mobile HUD widgets
var _mobile_base_btn: Button:
	get: return ui.hud.mobile_base_btn
	set(value): ui.hud.mobile_base_btn = value
var _mobile_menu_btn: Button:
	get: return ui.hud.mobile_menu_btn
	set(value): ui.hud.mobile_menu_btn = value
var _mobile_menu_panel: PanelContainer
var _mobile_theme_btn: Button:
	get: return ui.hud.mobile_theme_btn
	set(value): ui.hud.mobile_theme_btn = value
var _mobile_music_btn: Button:
	get: return ui.hud.mobile_music_btn
	set(value): ui.hud.mobile_music_btn = value
var _mobile_autofarm_btn: Button:
	get: return ui.hud.mobile_autofarm_btn
	set(value): ui.hud.mobile_autofarm_btn = value
var _touch_rail: VBoxContainer:
	get: return ui.hud.touch_rail
	set(value): ui.hud.touch_rail = value
var _box_select_btn: Button
var _deselect_btn: Button
var _touch_confirm_bar: PanelContainer:
	get: return ui.hud.touch_confirm_bar
	set(value): ui.hud.touch_confirm_bar = value
var _touch_confirm_lbl: Label
var _touch_confirm_ok_btn: Button
var _touch_toast_panel: PanelContainer:
	get: return ui.hud.touch_toast_panel
	set(value): ui.hud.touch_toast_panel = value
var _touch_toast_lbl: Label
var _mobile_btn_style_normal: StyleBoxFlat
var _mobile_btn_style_active: StyleBoxFlat
var _mobile_btn_style_ok: StyleBoxFlat
var _mobile_btn_style_danger: StyleBoxFlat


func _detect_touch_environment() -> bool:
	var user_args := OS.get_cmdline_user_args()
	if user_args.has("--desktop"):
		return false
	if user_args.has("--touch"):
		return true
	return OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()


func _handle_android_back_button() -> void:
	if is_instance_valid(peers.setup_dialog._scenario_editor):
		peers.setup_dialog._scenario_editor.queue_free()
		return
	if session.app_screen == GameSession.AppScreen.INTRO_VIDEO:
		peers.menu_screens._finish_intro_video()
		return
	if session.app_screen == GameSession.AppScreen.LOADING and not session.cli_show_loading:
		peers.menu_screens._complete_loading_screen()
		return
	if navigation.any_modal_open() or peers.chat_ui._is_chat_bar_open() or (peers.hud._theme_quick_panel != null and peers.hud._theme_quick_panel.visible):
		navigation.close_requested.emit()
		return
	if session.app_screen == GameSession.AppScreen.IN_GAME:
		if views.renderer.build_ghost_kind >= 0 or not peers.controls._command_mode.is_empty():
			peers.controls._cancel_build_ghost()
			peers.controls._command_mode = ""
			_update_touch_controls_ui()
			return
		if not views.renderer.selected_unit_ids.is_empty() or views.renderer.selected_building_id >= 0:
			views.renderer.selected_unit_ids.clear()
			views.renderer.selected_building_id = -1
			peers.action_panel._rebuild_action_panel(true)
			_update_touch_controls_ui()
			return
		if session.bridge.is_replay_active():
			peers.results._replay_paused = not peers.results._replay_paused
			peers.results._update_replay_bar()
			return
		if session.is_match_ended():
			peers.results._open_summary_panel()
			return
		_on_toggle_mobile_menu()
		return
	# Main Menu: require double-back within 2.2s so accidental back gestures never exit the app!
	var now_ms := Time.get_ticks_msec()
	if now_ms <= _android_back_quit_until_ms:
		views.canvas_layer.get_tree().quit()
	else:
		_android_back_quit_until_ms = now_ms + 2200
		peers.hud._show_toast("Erneut Zurück tippen zum Beenden")


func _show_touch_toast(msg: String) -> void:
	if _touch_toast_panel == null or _touch_toast_lbl == null or msg.is_empty():
		return
	_touch_toast_lbl.text = msg
	_touch_toast_panel.visible = true
	_toast_hide_at_ms = Time.get_ticks_msec() + (5500 if msg.count("\n") >= 2 else 2600)


func _create_mobile_theme() -> Theme:
	var th := Theme.new()
	th.default_font_size = 21

	_mobile_btn_style_normal = peers.theme_ui._make_button_style(Color(0.16, 0.13, 0.10, 0.94), Color(0.68, 0.55, 0.30, 0.90), 2, 12, 8)
	var sb_hover = peers.theme_ui._make_button_style(Color(0.22, 0.18, 0.13, 0.96), Color(0.85, 0.70, 0.38, 1.0), 2, 12, 8)
	var sb_pressed = peers.theme_ui._make_button_style(Color(0.32, 0.25, 0.14, 0.98), Color(1.0, 0.84, 0.42, 1.0), 2, 12, 8)
	var sb_disabled = peers.theme_ui._make_button_style(Color(0.11, 0.10, 0.09, 0.72), Color(0.35, 0.30, 0.24, 0.65), 1, 12, 8)
	_mobile_btn_style_active = peers.theme_ui._make_button_style(Color(0.45, 0.33, 0.11, 0.98), Color(1.0, 0.86, 0.35, 1.0), 3, 12, 8)
	_mobile_btn_style_ok = peers.theme_ui._make_button_style(Color(0.14, 0.42, 0.18, 0.96), Color(0.42, 0.95, 0.48, 1.0), 2, 16, 10)
	_mobile_btn_style_danger = peers.theme_ui._make_button_style(Color(0.42, 0.13, 0.12, 0.96), Color(0.95, 0.40, 0.36, 1.0), 2, 16, 10)

	for cls in ["Button", "OptionButton"]:
		th.set_stylebox("normal", cls, _mobile_btn_style_normal)
		th.set_stylebox("hover", cls, sb_hover)
		th.set_stylebox("pressed", cls, sb_pressed)
		th.set_stylebox("focus", cls, sb_hover)
		th.set_stylebox("disabled", cls, sb_disabled)
		th.set_font_size("font_size", cls, 20)
		th.set_color("font_color", cls, Color(0.96, 0.93, 0.86))
		th.set_color("font_hover_color", cls, Color(1.0, 0.98, 0.90))
		th.set_color("font_pressed_color", cls, Color(1.0, 0.95, 0.75))
		th.set_color("font_disabled_color", cls, Color(0.55, 0.52, 0.46))

	var panel_sb = peers.theme_ui._make_button_style(Color(0.10, 0.09, 0.07, 0.95), Color(0.72, 0.58, 0.32, 0.95), 2, 8, 8)
	th.set_stylebox("panel", "PanelContainer", panel_sb)
	th.set_font_size("font_size", "Label", 20)
	th.set_font_size("normal_font_size", "RichTextLabel", 20)
	th.set_font_size("bold_font_size", "RichTextLabel", 21)
	th.set_font_size("font_size", "LineEdit", 20)
	th.set_font_size("font_size", "ItemList", 20)
	th.set_font_size("font_size", "PopupMenu", 22)
	return th


func _build_mobile_ui() -> void:
	var mobile_theme := _create_mobile_theme()

	# 1. Simplify TopBar for touch: keep resource HUD + Idle + Base + Speed + Pause + Menu drawer
	views.tech_btn.visible = false
	views.diplo_btn.visible = false
	views.theme_btn.visible = false
	views.music_btn.visible = false
	views.new_game_btn.visible = false
	views.mp_toggle_btn.visible = false
	if peers.hud._theme_drop_btn != null: peers.hud._theme_drop_btn.visible = false
	if peers.hud._autofarm_btn != null: peers.hud._autofarm_btn.visible = false
	if peers.hud._settings_btn != null: peers.hud._settings_btn.visible = false

	_mobile_base_btn = Button.new()
	_mobile_base_btn.text = "Basis"
	_mobile_base_btn.custom_minimum_size = Vector2(88, 50)
	_mobile_base_btn.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		navigation.center_requested.emit()
	)
	views.top_bar.add_child(_mobile_base_btn)
	views.top_bar.move_child(_mobile_base_btn, views.idle_btn.get_index() + 1)

	_mobile_menu_btn = Button.new()
	_mobile_menu_btn.text = "Menü"
	_mobile_menu_btn.custom_minimum_size = Vector2(96, 50)
	_mobile_menu_btn.pressed.connect(_on_toggle_mobile_menu)
	views.top_bar.add_child(_mobile_menu_btn)

	for b in [views.idle_btn, _mobile_base_btn, views.speed_btn, views.pause_btn, _mobile_menu_btn]:
		b.custom_minimum_size = Vector2(92, 50)
		b.add_theme_font_size_override("font_size", 18)
	views.idle_btn.custom_minimum_size = Vector2(108, 50)
	_mobile_menu_btn.custom_minimum_size = Vector2(96, 50)
	for k in peers.hud._res_val_labels:
		var rlbl := peers.hud._res_val_labels[k] as Label
		if rlbl != null:
			rlbl.add_theme_font_size_override("font_size", 17)
	views.top_bar.add_theme_constant_override("separation", 8)
	views.hud_label.clip_text = true

	# 2. Build Mobile Menu Drawer Modal (scrollable so it NEVER overflows on any phone height!)
	_mobile_menu_panel = navigation.make_modal_panel(360.0, 290.0)
	var m_margin := MarginContainer.new()
	m_margin.add_theme_constant_override("margin_left", 16)
	m_margin.add_theme_constant_override("margin_right", 16)
	m_margin.add_theme_constant_override("margin_top", 12)
	m_margin.add_theme_constant_override("margin_bottom", 12)
	_mobile_menu_panel.add_child(m_margin)

	var m_vbox := VBoxContainer.new()
	m_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	m_vbox.add_theme_constant_override("separation", 10)
	m_margin.add_child(m_vbox)

	var m_title := Label.new()
	ui_theme_provider.bind_label(m_title, UiThemeProviderScript.ROLE_TEXT_HEADING)
	m_title.text = "Spiel-Menü & Touch-Hilfe"
	m_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	m_vbox.add_child(m_title)

	var m_scroll := ScrollContainer.new()
	m_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	m_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	m_vbox.add_child(m_scroll)

	var m_grid := GridContainer.new()
	m_grid.columns = 2
	m_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_grid.add_theme_constant_override("h_separation", 10)
	m_grid.add_theme_constant_override("v_separation", 8)
	m_scroll.add_child(m_grid)

	var add_menu_btn := func(txt: String, cb: Callable) -> Button:
		var btn := Button.new()
		btn.text = txt
		btn.custom_minimum_size = Vector2(0, 48)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func() -> void:
			views.audio_mgr.play_sfx("UiClick")
			cb.call()
		)
		m_grid.add_child(btn)
		return btn

	add_menu_btn.call("Gefecht Setup / Neu", func() -> void:
		_mobile_menu_panel.visible = false
		peers.setup_dialog._on_new_skirmish_pressed()
	)
	add_menu_btn.call("Technologiebaum", func() -> void:
		_mobile_menu_panel.visible = false
		peers.tech_tree._on_tech_tree_pressed()
	)
	add_menu_btn.call("Diplomatie & Tribut", func() -> void:
		_mobile_menu_panel.visible = false
		peers.diplomacy._on_diplomacy_pressed()
	)
	add_menu_btn.call("Multiplayer (LAN)", func() -> void:
		_mobile_menu_panel.visible = false
		peers.lobby_ui._on_toggle_mp_pressed()
	)
	_mobile_theme_btn = add_menu_btn.call(views.theme_loader.theme_display_label(), func() -> void:
		peers.hud._on_theme_pressed()
	)
	_mobile_music_btn = add_menu_btn.call("Musik: AN ||" if views.audio_mgr.music_enabled else "Musik: AUS ▶", func() -> void:
		peers.theme_ui._on_music_pressed()
	)
	add_menu_btn.call("Nächster Musiktitel", func() -> void:
		views.audio_mgr.next_music_track()
		peers.theme_ui._refresh_track_labels()
		_show_touch_toast("Titel: " + views.audio_mgr.current_track_label())
	)
	add_menu_btn.call("Spiel speichern", func() -> void:
		_mobile_menu_panel.visible = false
		peers.saves._open_save_load_panel(true)
	)
	add_menu_btn.call("Verlauf & Statistiken", func() -> void:
		_mobile_menu_panel.visible = false
		peers.history._open_history_panel()
	)
	add_menu_btn.call("1997-Assets importieren", func() -> void:
		_mobile_menu_panel.visible = false
		peers.assets_importer._open_assets_import_panel()
	)
	add_menu_btn.call("Cheats & Taunts", func() -> void:
		_mobile_menu_panel.visible = false
		peers.cheat_dialog._on_cheat_panel_pressed()
	)
	_mobile_autofarm_btn = add_menu_btn.call("Auto-Feld: AN", func() -> void:
		peers.settings._on_autofarm_toggled()
	)
	add_menu_btn.call("Einstellungen", func() -> void:
		_mobile_menu_panel.visible = false
		peers.settings._on_settings_pressed()
	)
	add_menu_btn.call("Aufgeben", func() -> void:
		_mobile_menu_panel.visible = false
		peers.settings._open_resign_confirm_panel(session.bridge.is_multiplayer_active())
	)

	var help_lbl := Label.new()
	help_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	help_lbl.add_theme_font_size_override("font_size", 14)
	help_lbl.text = "Touch: 1 Finger = Kamera | 2 Finger = Zoom | Tippen = Wählen/Befehl | Doppel-Tippen = Alle gleichen Typs | 'Rahmen' = Auswahlbox."
	m_vbox.add_child(help_lbl)

	var m_close := Button.new()
	m_close.text = "Zurück zum Spiel"
	m_close.custom_minimum_size = Vector2(0, 48)
	m_close.pressed.connect(func() -> void: _mobile_menu_panel.visible = false)
	m_vbox.add_child(m_close)

	# 3. Right-side Touch Quick-Action Rail (Box Select, Zoom +/-, Deselect)
	# Always grow inward (left) so toggling "Rahmen: AN" can never clip past the right screen edge.
	_touch_rail = VBoxContainer.new()
	_touch_rail.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_touch_rail.add_theme_constant_override("separation", 10)
	views.canvas_layer.add_child(_touch_rail)

	_box_select_btn = Button.new()
	_box_select_btn.text = "Rahmen"
	_box_select_btn.custom_minimum_size = Vector2(148, 56)
	_box_select_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box_select_btn.pressed.connect(func() -> void:
		peers.controls._touch_box_mode = not peers.controls._touch_box_mode
		views.audio_mgr.play_sfx("UiClick")
		if peers.controls._touch_box_mode:
			_show_touch_toast("Rahmen-Auswahl aktiv: Ziehe über Einheiten")
		_update_touch_controls_ui()
	)
	_touch_rail.add_child(_box_select_btn)

	var zoom_row := HBoxContainer.new()
	zoom_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	zoom_row.add_theme_constant_override("separation", 8)
	_touch_rail.add_child(zoom_row)

	var zoom_in_btn := Button.new()
	zoom_in_btn.text = "+"
	zoom_in_btn.custom_minimum_size = Vector2(68, 52)
	zoom_in_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	zoom_in_btn.pressed.connect(func() -> void: views.camera.zoom_by_factor(1.22))
	zoom_row.add_child(zoom_in_btn)

	var zoom_out_btn := Button.new()
	zoom_out_btn.text = "−"
	zoom_out_btn.custom_minimum_size = Vector2(68, 52)
	zoom_out_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	zoom_out_btn.pressed.connect(func() -> void: views.camera.zoom_by_factor(1.0 / 1.22))
	zoom_row.add_child(zoom_out_btn)

	_deselect_btn = Button.new()
	_deselect_btn.text = "Abwählen"
	_deselect_btn.custom_minimum_size = Vector2(148, 52)
	_deselect_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deselect_btn.visible = false
	_deselect_btn.pressed.connect(func() -> void:
		peers.controls._cancel_build_ghost()
		peers.controls._command_mode = ""
		peers.controls._touch_box_mode = false
		peers.controls._delete_confirm_until_ms = 0
		views.renderer.selected_unit_ids.clear()
		views.renderer.selected_building_id = -1
		views.audio_mgr.play_sfx("UiClick")
		peers.action_panel._rebuild_action_panel(true)
		_update_touch_controls_ui()
	)
	_touch_rail.add_child(_deselect_btn)

	# 4. Floating Build / Command Mode Confirm Bar (above BottomBar)
	_touch_confirm_bar = PanelContainer.new()
	_touch_confirm_bar.visible = false
	views.canvas_layer.add_child(_touch_confirm_bar)

	var c_hbox := HBoxContainer.new()
	c_hbox.add_theme_constant_override("separation", 12)
	_touch_confirm_bar.add_child(c_hbox)

	_touch_confirm_lbl = Label.new()
	_touch_confirm_lbl.text = "Bauplatz wählen"
	_touch_confirm_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	c_hbox.add_child(_touch_confirm_lbl)

	_touch_confirm_ok_btn = Button.new()
	_touch_confirm_ok_btn.text = "✓ Bauen"
	_touch_confirm_ok_btn.custom_minimum_size = Vector2(130, 52)
	_touch_confirm_ok_btn.add_theme_stylebox_override("normal", _mobile_btn_style_ok)
	_touch_confirm_ok_btn.pressed.connect(func() -> void:
		peers.controls._confirm_build_placement(true)
		_update_touch_controls_ui()
	)
	c_hbox.add_child(_touch_confirm_ok_btn)

	var c_cancel_btn := Button.new()
	c_cancel_btn.text = "✕ Abbruch"
	c_cancel_btn.custom_minimum_size = Vector2(130, 52)
	c_cancel_btn.add_theme_stylebox_override("normal", _mobile_btn_style_danger)
	c_cancel_btn.pressed.connect(func() -> void:
		peers.controls._cancel_build_ghost()
		peers.controls._command_mode = ""
		views.audio_mgr.play_sfx("UiClick")
		_update_touch_controls_ui()
	)
	c_hbox.add_child(c_cancel_btn)

	# 5. Floating Touch Info Toast (non-blocking)
	_touch_toast_panel = PanelContainer.new()
	_touch_toast_panel.visible = false
	_touch_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	views.canvas_layer.add_child(_touch_toast_panel)

	_touch_toast_lbl = Label.new()
	_touch_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_touch_toast_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_touch_toast_panel.add_child(_touch_toast_lbl)

	# 6. Apply mobile theme cleanly across all HUD & Modal controls
	for ctrl in [
		views.top_bar,
		views.bottom_bar,
		views.objective_label,
		views.banner_label,
		views.mp_panel,
		peers.setup_dialog._setup_panel,
		peers.diplomacy._diplo_panel,
		peers.tech_tree._tech_panel,
		peers.cheat_dialog._cheat_panel,
		peers.settings._settings_panel,
		peers.results._summary_panel,
		peers.menu_screens._menu_layer,
		peers.menu_screens._loading_layer,
		_mobile_menu_panel,
		_touch_rail,
		_touch_confirm_bar,
		_touch_toast_panel,
	]:
		if ctrl != null:
			ctrl.theme = mobile_theme

	# Slightly smaller info text in LeftInfo so hints fit neatly on 3-4 lines
	views.selection_label.add_theme_font_size_override("font_size", 19)
	views.hint_label.add_theme_font_size_override("font_size", 16)
	views.action_grid.add_theme_constant_override("h_separation", 8)
	views.action_grid.add_theme_constant_override("v_separation", 8)
	views.action_scroll.scroll_deadzone = 16


func _on_toggle_mobile_menu() -> void:
	if _mobile_menu_panel == null:
		return
	var opening := not _mobile_menu_panel.visible
	navigation.close_requested.emit()
	_mobile_menu_panel.visible = opening


func _get_safe_insets_viewport() -> Dictionary:
	# Rounded corners on modern smartphones (e.g. Pixel 8a/10) are not always covered on the
	# non-cutout edge by `get_display_safe_area()`, so enforce corner-safe minimums scaled for 1.5x Android stretch.
	var min_l := 18.0
	var min_r := 22.0
	var min_t := 6.0
	var min_b := 8.0
	var vp_size = views.renderer.get_viewport_rect().size
	var win_size := Vector2(DisplayServer.window_get_size())
	if win_size.x <= 0.0 or win_size.y <= 0.0 or vp_size.x <= 0.0 or vp_size.y <= 0.0:
		return {"left": min_l, "right": min_r, "top": min_t, "bottom": min_b}
	var safe := DisplayServer.get_display_safe_area()
	if safe.size.x <= 0 or safe.size.y <= 0:
		return {"left": min_l, "right": min_r, "top": min_t, "bottom": min_b}
	var sx = vp_size.x / win_size.x
	var sy = vp_size.y / win_size.y
	var inset_l := maxf(float(safe.position.x) * sx, min_l)
	var inset_t := maxf(float(safe.position.y) * sy, min_t)
	var inset_r := maxf((win_size.x - float(safe.position.x + safe.size.x)) * sx, min_r)
	var inset_b := maxf((win_size.y - float(safe.position.y + safe.size.y)) * sy, min_b)
	return {"left": inset_l, "right": inset_r, "top": inset_t, "bottom": inset_b}


func _apply_responsive_layout() -> void:
	if not session.is_touch_ui:
		return
	var z = peers.theme_ui._effective_hud_zoom()
	var vp = views.renderer.get_viewport_rect().size
	var ins := _get_safe_insets_viewport()
	var ins_l: float = ins["left"]
	var ins_r: float = ins["right"]
	var ins_t: float = ins["top"]
	var ins_b: float = ins["bottom"]
	var safe_w := maxf(vp.x - ins_l - ins_r, 480.0)
	var safe_h := maxf(vp.y - ins_t - ins_b, 320.0)
	var top_fit := minf(z, clampf(safe_w / 920.0, 0.72, 2.20))

	# TopBar scaled smoothly with _hud_zoom!
	var top_h := clampf(roundf(44.0 * z), 34.0, safe_h * 0.16)
	views.top_bar_bg.anchor_left = 0.0
	views.top_bar_bg.anchor_right = 1.0
	views.top_bar_bg.anchor_top = 0.0
	views.top_bar_bg.anchor_bottom = 0.0
	views.top_bar_bg.offset_left = 0.0
	views.top_bar_bg.offset_right = 0.0
	views.top_bar_bg.offset_top = 0.0
	views.top_bar_bg.offset_bottom = ins_t + top_h

	views.top_bar.anchor_left = 0.0
	views.top_bar.anchor_right = 1.0
	views.top_bar.anchor_top = 0.0
	views.top_bar.anchor_bottom = 0.0
	views.top_bar.offset_left = ins_l + 4.0
	views.top_bar.offset_right = -(ins_r + 4.0)
	views.top_bar.offset_top = ins_t + 3.0
	views.top_bar.offset_bottom = ins_t + top_h - 3.0
	views.top_bar.add_theme_constant_override("separation", int(round(5.0 * top_fit)))

	var m_btn_h := maxf(top_h - 8.0, 28.0)
	var m_btn_fs := int(round(14.5 * top_fit))
	var m_btn_widths := {
		views.idle_btn: roundf(88.0 * top_fit),
		_mobile_base_btn: roundf(66.0 * top_fit),
		views.speed_btn: roundf(58.0 * top_fit),
		views.pause_btn: roundf(44.0 * top_fit),
		_mobile_menu_btn: roundf(74.0 * top_fit),
	}
	for b in [views.idle_btn, _mobile_base_btn, views.speed_btn, views.pause_btn, _mobile_menu_btn]:
		if b != null:
			b.custom_minimum_size = Vector2(float(m_btn_widths.get(b, 64.0 * top_fit)), m_btn_h)
			b.add_theme_font_size_override("font_size", m_btn_fs)
	var m_res_fs := int(round(14.0 * top_fit))
	var m_ico_sz := roundf(22.0 * top_fit)
	for k in peers.hud._res_val_labels:
		var rlbl := peers.hud._res_val_labels[k] as Label
		if rlbl != null:
			rlbl.add_theme_font_size_override("font_size", m_res_fs)
	for k in peers.hud._res_icon_rects:
		var tr := peers.hud._res_icon_rects[k] as TextureRect
		if tr != null:
			tr.custom_minimum_size = Vector2(m_ico_sz, m_ico_sz)

	# BottomBar scaled smoothly with _hud_zoom!
	var bottom_h := clampf(roundf(130.0 * z), 96.0, safe_h * 0.36)
	views.bottom_bar.anchor_left = 0.0
	views.bottom_bar.anchor_right = 1.0
	views.bottom_bar.anchor_top = 1.0
	views.bottom_bar.anchor_bottom = 1.0
	views.bottom_bar.offset_left = ins_l
	views.bottom_bar.offset_right = -ins_r
	views.bottom_bar.offset_top = -(ins_b + bottom_h)
	views.bottom_bar.offset_bottom = -ins_b

	var left_w := clampf(roundf(204.0 * z), 156.0, safe_w * 0.27)
	if peers.hud._bot_left_orig_wrap != null:
		peers.hud._bot_left_orig_wrap.custom_minimum_size = Vector2(left_w, 0.0)
		views.left_info.custom_minimum_size = Vector2.ZERO
	else:
		views.left_info.custom_minimum_size = Vector2(left_w, 0.0)
	var orig_hud = views.theme_loader.is_sandstone_hud()
	if peers.hud._minimap_orig_frame != null:
		if orig_hud and peers.hud._orig_bot_right_tex != null:
			var mm_w := clampf(roundf(240.0 * bottom_h / 126.0), 150.0, safe_w * 0.30)
			peers.hud._minimap_orig_frame.custom_minimum_size = Vector2(mm_w, bottom_h)
		else:
			var map_h := clampf(bottom_h - 14.0, 84.0, 176.0)
			peers.hud._minimap_orig_frame.custom_minimum_size = Vector2(clampf(map_h * 1.65, 145.0, safe_w * 0.28), map_h)
		views.minimap.custom_minimum_size = Vector2.ZERO
	else:
		var map_h2 := clampf(bottom_h - 14.0, 84.0, 176.0)
		views.minimap.custom_minimum_size = Vector2(clampf(map_h2 * 1.65, 145.0, safe_w * 0.28), map_h2)
	views.action_grid.columns = 3 if safe_w < 880.0 else 4
	if views.action_grid != null:
		var tsz = peers.action_panel._action_tile_size()
		for ch in views.action_grid.get_children():
			if ch is Button:
				(ch as Button).custom_minimum_size = tsz
				if ch.has_meta("production"):
					peers.action_panel._fit_touch_action(ch)
				else:
					(ch as Button).add_theme_font_size_override("font_size", int(round(13.5 * z)))
	if peers.hud._sel_portrait != null and peers.hud._sel_portrait.get_parent() is Control:
		var ps := roundf(46.0 * z)
		(peers.hud._sel_portrait.get_parent() as Control).custom_minimum_size = Vector2(ps, ps)
	if peers.hud._sel_title_lbl != null:
		peers.hud._sel_title_lbl.add_theme_font_size_override("font_size", int(round(15.0 * z)))
	if peers.hud._sel_hp_lbl != null:
		peers.hud._sel_hp_lbl.add_theme_font_size_override("font_size", int(round(12.0 * z)))
	if views.selection_label != null:
		views.selection_label.add_theme_font_size_override("font_size", int(round(15.0 * z)))
	if views.hint_label != null:
		views.hint_label.add_theme_font_size_override("font_size", int(round(13.5 * z)))
	if peers.hud._bot_mid_orig_bg != null:
		peers.hud._bot_mid_orig_bg.queue_redraw()

	# Right-side Touch Rail (above BottomBar, growing inward to the left, clear of rounded corners)
	var rail_w := roundf(114.0 * top_fit)
	var rail_h := roundf(148.0 * top_fit)
	if _touch_rail != null:
		_touch_rail.anchor_left = 1.0
		_touch_rail.anchor_right = 1.0
		_touch_rail.anchor_top = 1.0
		_touch_rail.anchor_bottom = 1.0
		_touch_rail.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_touch_rail.offset_left = -(ins_r + rail_w + 8.0)
		_touch_rail.offset_right = -(ins_r + 6.0)
		_touch_rail.offset_top = -(ins_b + bottom_h + rail_h + 10.0)
		_touch_rail.offset_bottom = -(ins_b + bottom_h + 8.0)
	if _box_select_btn != null:
		_box_select_btn.custom_minimum_size = Vector2(rail_w, roundf(42.0 * top_fit))
	if _deselect_btn != null:
		_deselect_btn.custom_minimum_size = Vector2(rail_w, roundf(38.0 * top_fit))

	# Floating Confirm Bar (centered above BottomBar)
	if _touch_confirm_bar != null:
		var bar_half_w := minf(safe_w * 0.38, roundf(270.0 * top_fit))
		_touch_confirm_bar.anchor_left = 0.5
		_touch_confirm_bar.anchor_right = 0.5
		_touch_confirm_bar.anchor_top = 1.0
		_touch_confirm_bar.anchor_bottom = 1.0
		_touch_confirm_bar.offset_left = -bar_half_w
		_touch_confirm_bar.offset_right = bar_half_w
		_touch_confirm_bar.offset_top = -(ins_b + bottom_h + roundf(58.0 * top_fit))
		_touch_confirm_bar.offset_bottom = -(ins_b + bottom_h + 8.0)

	# Floating Toast & Objective Label (below TopBar)
	views.objective_label.offset_top = ins_t + top_h + 6.0
	views.objective_label.offset_bottom = ins_t + top_h + 32.0
	if _touch_toast_panel != null:
		var toast_hw := minf(safe_w * 0.40, 320.0)
		_touch_toast_panel.anchor_left = 0.5
		_touch_toast_panel.anchor_right = 0.5
		_touch_toast_panel.anchor_top = 0.0
		_touch_toast_panel.anchor_bottom = 0.0
		_touch_toast_panel.offset_left = -toast_hw
		_touch_toast_panel.offset_right = toast_hw
		_touch_toast_panel.offset_top = ins_t + top_h + 6.0
		_touch_toast_panel.offset_bottom = ins_t + top_h + 42.0

	# Responsive Modals sized inside Safe Area
	var mod_hw := minf(safe_w * 0.45, 480.0)
	var mod_hh := minf(safe_h * 0.44, 320.0)
	for modal in [peers.setup_dialog._setup_panel, peers.diplomacy._diplo_panel, peers.tech_tree._tech_panel, peers.cheat_dialog._cheat_panel, peers.settings._settings_panel, peers.results._summary_panel, views.mp_panel, peers.saves._save_panel, peers.history._history_panel, peers.password_dialog._pwd_panel, peers.assets_importer._assets_import_panel, _mobile_menu_panel]:
		if modal != null:
			modal.anchor_left = 0.5
			modal.anchor_right = 0.5
			modal.anchor_top = 0.5
			modal.anchor_bottom = 0.5
			modal.offset_left = -mod_hw
			modal.offset_right = mod_hw
			modal.offset_top = -mod_hh
			modal.offset_bottom = mod_hh
	if _mobile_menu_panel != null:
		var menu_hh := minf(safe_h * 0.44, 310.0)
		_mobile_menu_panel.anchor_left = 0.5
		_mobile_menu_panel.anchor_right = 0.5
		_mobile_menu_panel.anchor_top = 0.5
		_mobile_menu_panel.anchor_bottom = 0.5
		_mobile_menu_panel.offset_left = -mod_hw
		_mobile_menu_panel.offset_right = mod_hw
		_mobile_menu_panel.offset_top = -menu_hh
		_mobile_menu_panel.offset_bottom = menu_hh


func _update_touch_controls_ui() -> void:
	if not session.is_touch_ui:
		return
	if _box_select_btn != null:
		_box_select_btn.text = "Rahmen: AN" if peers.controls._touch_box_mode else "Rahmen"
		var box_style := _mobile_btn_style_active if peers.controls._touch_box_mode else _mobile_btn_style_normal
		if _box_select_btn.get_theme_stylebox("normal") != box_style:
			_box_select_btn.add_theme_stylebox_override("normal", box_style)
			_box_select_btn.add_theme_color_override("font_color", Color(1.0, 0.95, 0.81))

	var has_active = (not views.renderer.selected_unit_ids.is_empty()) or (views.renderer.selected_building_id >= 0) or (views.renderer.build_ghost_kind >= 0) or (not peers.controls._command_mode.is_empty()) or peers.controls._touch_box_mode
	if _deselect_btn != null:
		_deselect_btn.visible = has_active

	if _touch_confirm_bar != null:
		if views.renderer.build_ghost_kind >= 0:
			_touch_confirm_bar.visible = true
			_touch_confirm_ok_btn.visible = true
			_touch_confirm_ok_btn.disabled = not views.renderer.build_ghost_valid
			_touch_confirm_lbl.text = "Bauplatz OK — Tippe Bauen" if views.renderer.build_ghost_valid else "Ungültig — Anderen Platz tippen"
		elif not peers.controls._command_mode.is_empty():
			_touch_confirm_bar.visible = true
			_touch_confirm_ok_btn.visible = false
			var mode_txt = peers.controls._command_mode.to_upper()
			match peers.controls._command_mode:
				"attack_move": mode_txt = "ANGRIFF-MARSCH"
				"patrol": mode_txt = "PATROUILLE"
				"unload": mode_txt = "AUSLADEN"
				"rally": mode_txt = "SAMMELPUNKT"
			_touch_confirm_lbl.text = "Ziel auf Karte tippen: %s" % mode_txt
		else:
			_touch_confirm_bar.visible = false


# ---------------------------------------------------------------------------
# Modern QoL TopBar, Live Chat/Cheat Feed & Full Game Lifecycle Screens
# ---------------------------------------------------------------------------
