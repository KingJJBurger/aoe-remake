extends RefCounted

const L10n := preload("res://scripts/ui/l10n.gd")
const UiContext := preload("res://scripts/ui/ui_context.gd")
const UiFormat := preload("res://scripts/ui/ui_format.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiNavigation := preload("res://scripts/ui/ui_navigation.gd")

const UiThemeProviderScript := preload("res://scripts/ui_theme_provider.gd")
const UiThemeManagerScript := preload("res://scripts/ui_theme_manager.gd")
const ProceduralIconsScript := preload("res://scripts/theme/procedural_icons.gd")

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


var _android_back_quit_until_ms: int = 0

# Mobile HUD widgets
var _mobile_menu_panel: PanelContainer
var _deselect_btn: Button
var _attack_jump_btn: Button
var _touch_confirm_lbl: Label
var _touch_confirm_ok_btn: Button
var _touch_toast_lbl: Label
var _toast_jump_tile: Vector2i = Vector2i(-1, -1)
var _mobile_btn_style_normal: StyleBoxFlat
var _mobile_btn_style_active: StyleBoxFlat
var _mobile_btn_style_ok: StyleBoxFlat
var _mobile_btn_style_danger: StyleBoxFlat
var _toast_style_normal: StyleBoxFlat
var _toast_style_attack: StyleBoxFlat
var _attack_btn_style: StyleBoxFlat


func _detect_touch_environment() -> bool:
	var user_args := OS.get_cmdline_user_args()
	if user_args.has("--desktop"):
		return false
	if user_args.has("--touch"):
		return true
	return OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()


func _handle_android_back_button() -> void:
	if is_instance_valid(ui.dialogs.scenario_editor):
		ui.dialogs.scenario_editor.queue_free()
		return
	if session.app_screen == GameSession.AppScreen.INTRO_VIDEO:
		ui.events.finish_intro_video_requested.emit()
		return
	if session.app_screen == GameSession.AppScreen.LOADING and not session.cli_show_loading:
		ui.events.complete_loading_screen_requested.emit()
		return
	if navigation.any_modal_open() or ui.hud.is_chat_bar_open() or (ui.hud.theme_quick_panel != null and ui.hud.theme_quick_panel.visible):
		navigation.close_requested.emit()
		return
	if session.app_screen == GameSession.AppScreen.IN_GAME:
		if views.renderer.build_ghost_kind >= 0 or not ui.hud.command_mode.is_empty():
			ui.events.cancel_build_ghost_requested.emit()
			ui.hud.command_mode = ""
			_update_touch_controls_ui()
			return
		if not views.renderer.selected_unit_ids.is_empty() or views.renderer.selected_building_id >= 0:
			views.renderer.selected_unit_ids.clear()
			views.renderer.selected_building_id = -1
			ui.events.rebuild_action_panel_requested.emit(true)
			_update_touch_controls_ui()
			return
		if session.bridge.is_replay_active():
			ui.dialogs.replay_paused = not ui.dialogs.replay_paused
			ui.events.update_replay_bar_requested.emit()
			return
		if session.is_match_ended():
			ui.events.open_summary_panel_requested.emit()
			return
		_on_toggle_mobile_menu()
		return
	# Main Menu: require double-back within 2.2s so accidental back gestures never exit the app!
	var now_ms := Time.get_ticks_msec()
	if now_ms <= _android_back_quit_until_ms:
		views.canvas_layer.get_tree().quit()
	else:
		_android_back_quit_until_ms = now_ms + 2200
		ui.events.toast_requested.emit("Erneut Zurück tippen zum Beenden")


func _show_touch_toast(msg: String) -> void:
	if ui.hud.touch_toast_panel == null or _touch_toast_lbl == null or msg.is_empty():
		return
	_toast_jump_tile = Vector2i(-1, -1)
	ui.hud.touch_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _toast_style_normal != null:
		ui.hud.touch_toast_panel.add_theme_stylebox_override("panel", _toast_style_normal)
	_touch_toast_lbl.text = msg
	ui.hud.touch_toast_panel.visible = true
	ui.hud.toast_hide_at_ms = Time.get_ticks_msec() + (5500 if msg.count("\n") >= 2 else 2600)


func _show_attack_toast(msg: String, tile: Vector2i) -> void:
	if ui.hud.touch_toast_panel == null or _touch_toast_lbl == null or msg.is_empty():
		return
	_toast_jump_tile = tile
	ui.hud.touch_toast_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var border_col := Color(0.98, 0.54, 0.08, 1.0) if ui.preferences.colorblind_mode else Color(1.0, 0.28, 0.22, 1.0)
	_toast_style_attack = UiFormat.make_button_style(Color(0.24, 0.07, 0.06, 0.96), border_col, 2, 12, 8)
	ui.hud.touch_toast_panel.add_theme_stylebox_override("panel", _toast_style_attack)
	_touch_toast_lbl.text = msg
	ui.hud.touch_toast_panel.visible = true
	ui.hud.toast_hide_at_ms = Time.get_ticks_msec() + 5200
	_update_touch_controls_ui()


func _jump_camera_to_tile(tile: Vector2i) -> void:
	if tile.x < 0 or views.camera == null or views.renderer == null:
		return
	views.camera.position = views.renderer.tile_to_iso_elevated(float(tile.x) + 0.5, float(tile.y) + 0.5)
	views.audio_mgr.play_sfx("UiClick")


func _create_mobile_theme() -> Theme:
	var th := Theme.new()
	th.default_font_size = 21

	_mobile_btn_style_normal = UiFormat.make_button_style(Color(0.16, 0.13, 0.10, 0.94), Color(0.68, 0.55, 0.30, 0.90), 2, 12, 8)
	var sb_hover = UiFormat.make_button_style(Color(0.22, 0.18, 0.13, 0.96), Color(0.85, 0.70, 0.38, 1.0), 2, 12, 8)
	var sb_pressed = UiFormat.make_button_style(Color(0.32, 0.25, 0.14, 0.98), Color(1.0, 0.84, 0.42, 1.0), 2, 12, 8)
	var sb_disabled = UiFormat.make_button_style(Color(0.11, 0.10, 0.09, 0.72), Color(0.35, 0.30, 0.24, 0.65), 1, 12, 8)
	_mobile_btn_style_active = UiFormat.make_button_style(Color(0.45, 0.33, 0.11, 0.98), Color(1.0, 0.86, 0.35, 1.0), 3, 12, 8)
	_mobile_btn_style_ok = UiFormat.make_button_style(Color(0.14, 0.42, 0.18, 0.96), Color(0.42, 0.95, 0.48, 1.0), 2, 16, 10)
	_mobile_btn_style_danger = UiFormat.make_button_style(Color(0.42, 0.13, 0.12, 0.96), Color(0.95, 0.40, 0.36, 1.0), 2, 16, 10)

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

	var panel_sb = UiFormat.make_button_style(Color(0.10, 0.09, 0.07, 0.95), Color(0.72, 0.58, 0.32, 0.95), 2, 8, 8)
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

	# 1. Simplify TopBar for touch: keep resource HUD + Idle + Base + Speed + Menu icon
	views.tech_btn.visible = false
	views.diplo_btn.visible = false
	views.theme_btn.visible = false
	views.music_btn.visible = false
	views.new_game_btn.visible = false
	views.mp_toggle_btn.visible = false
	if ui.hud.theme_drop_btn != null: ui.hud.theme_drop_btn.visible = false
	if ui.hud.settings_btn != null: ui.hud.settings_btn.visible = false

	ui.hud.mobile_base_btn = Button.new()
	ui.hud.mobile_base_btn.text = L10n.t("hud.base")
	ui.hud.mobile_base_btn.custom_minimum_size = Vector2(88, 50)
	ui.hud.mobile_base_btn.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		navigation.center_requested.emit()
	)
	views.top_bar.add_child(ui.hud.mobile_base_btn)
	views.top_bar.move_child(ui.hud.mobile_base_btn, views.idle_btn.get_index() + 1)

	ui.hud.mobile_chat_btn = Button.new()
	ui.hud.mobile_chat_btn.text = ""
	ui.hud.mobile_chat_btn.icon = ProceduralIconsScript.make_chat_icon(28)
	ui.hud.mobile_chat_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui.hud.mobile_chat_btn.expand_icon = true
	ui.hud.mobile_chat_btn.tooltip_text = L10n.t("hud.mobile_chat_tip")
	ui.hud.mobile_chat_btn.custom_minimum_size = Vector2(54, 50)
	ui.hud.mobile_chat_btn.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		if ui.hud.is_chat_bar_open():
			ui.hud.chat_bar_panel.visible = false
			if ui.hud.chat_cmds_panel != null:
				ui.hud.chat_cmds_panel.visible = false
			if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
				DisplayServer.virtual_keyboard_hide()
			ui.events.sync_chat_feed_layout_requested.emit()
		else:
			ui.events.open_discreet_chat_bar_requested.emit()
	)
	views.top_bar.add_child(ui.hud.mobile_chat_btn)

	ui.hud.mobile_menu_btn = Button.new()
	ui.hud.mobile_menu_btn.text = ""
	ui.hud.mobile_menu_btn.icon = ProceduralIconsScript.make_menu_icon(28)
	ui.hud.mobile_menu_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui.hud.mobile_menu_btn.expand_icon = true
	ui.hud.mobile_menu_btn.tooltip_text = L10n.t("hud.mobile_menu_tip")
	ui.hud.mobile_menu_btn.custom_minimum_size = Vector2(54, 50)
	ui.hud.mobile_menu_btn.pressed.connect(_on_toggle_mobile_menu)
	views.top_bar.add_child(ui.hud.mobile_menu_btn)

	for b in [views.idle_btn, ui.hud.mobile_base_btn, views.speed_btn, ui.hud.mobile_chat_btn, ui.hud.mobile_menu_btn]:
		b.custom_minimum_size = Vector2(92, 50)
		b.add_theme_font_size_override("font_size", 18)
	views.idle_btn.custom_minimum_size = Vector2(108, 50)
	ui.hud.mobile_chat_btn.custom_minimum_size = Vector2(54, 50)
	ui.hud.mobile_menu_btn.custom_minimum_size = Vector2(54, 50)
	for k in ui.hud.res_val_labels:
		var rlbl := ui.hud.res_val_labels[k] as Label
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
		ui.events.open_skirmish_setup_requested.emit()
	)
	add_menu_btn.call("Technologiebaum", func() -> void:
		_mobile_menu_panel.visible = false
		ui.events.open_tech_tree_requested.emit()
	)
	add_menu_btn.call("Diplomatie & Tribut", func() -> void:
		_mobile_menu_panel.visible = false
		ui.events.open_diplomacy_requested.emit()
	)
	add_menu_btn.call("Multiplayer (LAN)", func() -> void:
		_mobile_menu_panel.visible = false
		ui.events.multiplayer_toggle_requested.emit()
	)
	ui.hud.mobile_theme_btn = add_menu_btn.call(views.theme_loader.theme_display_label(), func() -> void:
		ui.events.theme_toggle_requested.emit()
	)
	ui.hud.mobile_music_btn = add_menu_btn.call("Musik: AN ||" if views.audio_mgr.music_enabled else "Musik: AUS ▶", func() -> void:
		ui.events.music_toggle_requested.emit()
	)
	add_menu_btn.call("Nächster Musiktitel", func() -> void:
		views.audio_mgr.next_music_track()
		ui.events.refresh_track_labels_requested.emit()
		_show_touch_toast("Titel: " + views.audio_mgr.current_track_label())
	)
	add_menu_btn.call("Spiel speichern", func() -> void:
		_mobile_menu_panel.visible = false
		ui.events.open_save_load_panel_requested.emit(true)
	)
	add_menu_btn.call("Verlauf & Statistiken", func() -> void:
		_mobile_menu_panel.visible = false
		ui.events.open_history_panel_requested.emit()
	)
	add_menu_btn.call("1997-Assets importieren", func() -> void:
		_mobile_menu_panel.visible = false
		ui.events.open_assets_import_panel_requested.emit()
	)
	add_menu_btn.call("Cheats & Taunts", func() -> void:
		_mobile_menu_panel.visible = false
		ui.events.open_cheat_panel_requested.emit()
	)
	add_menu_btn.call("Einstellungen", func() -> void:
		_mobile_menu_panel.visible = false
		ui.events.open_settings_requested.emit()
	)
	add_menu_btn.call("Aufgeben", func() -> void:
		_mobile_menu_panel.visible = false
		ui.events.open_resign_confirm_panel_requested.emit(session.bridge.is_multiplayer_active())
	)

	var help_lbl := Label.new()
	help_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	help_lbl.add_theme_font_size_override("font_size", 14)
	help_lbl.text = "Touch: 1 Finger = Kamera | 2 Finger = Zoom | Tippen = Wählen/Befehl | Doppeltippen = Alle gleichen Typs | Doppeltippen + Ziehen = Rahmen."
	m_vbox.add_child(help_lbl)

	var m_close := Button.new()
	m_close.text = "Zurück zum Spiel"
	m_close.custom_minimum_size = Vector2(0, 48)
	m_close.pressed.connect(func() -> void:
		_mobile_menu_panel.visible = false
		navigation.backdrop_requested.emit()
	)
	m_vbox.add_child(m_close)
	UiThemeManagerScript.enable_touch_scroll(_mobile_menu_panel, true)

	# 3. Conditional Left-Side Deselect Button (appears ONLY when an object/mode is active, leaves right side clear for Scoreboard!)
	_deselect_btn = Button.new()
	_deselect_btn.text = L10n.t("hud.deselect")
	_deselect_btn.custom_minimum_size = Vector2(118, 44)
	_deselect_btn.grow_horizontal = Control.GROW_DIRECTION_END
	_deselect_btn.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_deselect_btn.visible = false
	_deselect_btn.pressed.connect(func() -> void:
		ui.events.cancel_build_ghost_requested.emit()
		ui.hud.command_mode = ""
		ui.hud.delete_confirm_until_ms = 0
		views.renderer.selected_unit_ids.clear()
		views.renderer.selected_building_id = -1
		views.audio_mgr.play_sfx("UiClick")
		ui.events.rebuild_action_panel_requested.emit(true)
		_update_touch_controls_ui()
	)
	views.canvas_layer.add_child(_deselect_btn)
	ui.hud.touch_deselect_btn = _deselect_btn

	# 3b. Compact Pulsing Attack-Jump Button (top-right below TopBar, shown ~15s after UnderAttack)
	_attack_jump_btn = Button.new()
	_attack_jump_btn.text = "⚔"
	_attack_jump_btn.tooltip_text = L10n.t("hud.attack_jump_tip")
	_attack_jump_btn.custom_minimum_size = Vector2(52, 52)
	_attack_jump_btn.visible = false
	_attack_btn_style = UiFormat.make_button_style(Color(0.46, 0.10, 0.09, 0.96), Color(1.0, 0.36, 0.28, 1.0), 3, 10, 8)
	_attack_btn_style.set_corner_radius_all(24)
	_attack_jump_btn.add_theme_stylebox_override("normal", _attack_btn_style)
	_attack_jump_btn.add_theme_stylebox_override("hover", _attack_btn_style)
	_attack_jump_btn.add_theme_stylebox_override("pressed", _mobile_btn_style_danger)
	_attack_jump_btn.add_theme_stylebox_override("focus", _attack_btn_style)
	_attack_jump_btn.add_theme_color_override("font_color", Color(1.0, 0.95, 0.85))
	_attack_jump_btn.pressed.connect(func() -> void:
		var tile := session.attack_alert_location(true)
		if tile.x >= 0:
			_jump_camera_to_tile(tile)
	)
	views.canvas_layer.add_child(_attack_jump_btn)
	ui.hud.touch_attack_btn = _attack_jump_btn

	# 4. Floating Build / Command Mode Confirm Bar (above BottomBar)
	ui.hud.touch_confirm_bar = PanelContainer.new()
	ui.hud.touch_confirm_bar.visible = false
	views.canvas_layer.add_child(ui.hud.touch_confirm_bar)

	var c_hbox := HBoxContainer.new()
	c_hbox.add_theme_constant_override("separation", 12)
	ui.hud.touch_confirm_bar.add_child(c_hbox)

	_touch_confirm_lbl = Label.new()
	_touch_confirm_lbl.text = "Bauplatz wählen"
	_touch_confirm_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	c_hbox.add_child(_touch_confirm_lbl)

	_touch_confirm_ok_btn = Button.new()
	_touch_confirm_ok_btn.text = "✓ Bauen"
	_touch_confirm_ok_btn.custom_minimum_size = Vector2(130, 52)
	_touch_confirm_ok_btn.add_theme_stylebox_override("normal", _mobile_btn_style_ok)
	_touch_confirm_ok_btn.pressed.connect(func() -> void:
		ui.events.confirm_build_placement_requested.emit(true)
		_update_touch_controls_ui()
	)
	c_hbox.add_child(_touch_confirm_ok_btn)

	var c_cancel_btn := Button.new()
	c_cancel_btn.text = "✕ Abbruch"
	c_cancel_btn.custom_minimum_size = Vector2(130, 52)
	c_cancel_btn.add_theme_stylebox_override("normal", _mobile_btn_style_danger)
	c_cancel_btn.pressed.connect(func() -> void:
		ui.events.cancel_build_ghost_requested.emit()
		ui.hud.command_mode = ""
		views.audio_mgr.play_sfx("UiClick")
		_update_touch_controls_ui()
	)
	c_hbox.add_child(c_cancel_btn)

	# 5. Floating Touch Info / Clickable Attack Toast
	_toast_style_normal = UiFormat.make_button_style(Color(0.10, 0.09, 0.07, 0.95), Color(0.72, 0.58, 0.32, 0.95), 2, 12, 8)
	ui.hud.touch_toast_panel = PanelContainer.new()
	ui.hud.touch_toast_panel.visible = false
	ui.hud.touch_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.hud.touch_toast_panel.gui_input.connect(func(ev: InputEvent) -> void:
		if _toast_jump_tile.x < 0:
			return
		var tapped := false
		if ev is InputEventScreenTouch and (ev as InputEventScreenTouch).pressed:
			tapped = true
		elif ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and (ev as InputEventMouseButton).device != InputEvent.DEVICE_ID_EMULATION:
			tapped = true
		if tapped:
			var target := _toast_jump_tile
			_toast_jump_tile = Vector2i(-1, -1)
			ui.hud.touch_toast_panel.visible = false
			ui.hud.touch_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_jump_camera_to_tile(target)
			ui.hud.touch_toast_panel.accept_event()
	)
	views.canvas_layer.add_child(ui.hud.touch_toast_panel)

	_touch_toast_lbl = Label.new()
	_touch_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_touch_toast_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.hud.touch_toast_panel.add_child(_touch_toast_lbl)

	# 6. Apply mobile theme cleanly across all HUD & Modal controls
	for ctrl in [
		views.top_bar,
		views.bottom_bar,
		views.objective_label,
		views.banner_label,
		views.mp_panel,
		ui.dialogs.setup_panel,
		ui.dialogs.diplo_panel,
		ui.dialogs.tech_panel,
		ui.dialogs.cheat_panel,
		ui.preferences.settings_panel,
		ui.dialogs.summary_panel,
		ui.dialogs.menu_layer,
		ui.dialogs.loading_layer,
		_mobile_menu_panel,
		_deselect_btn,
		ui.hud.touch_confirm_bar,
		ui.hud.touch_toast_panel,
	]:
		if ctrl != null:
			ctrl.theme = mobile_theme

	# Slightly smaller info text in LeftInfo so hints fit neatly on 3-4 lines
	views.selection_label.add_theme_font_size_override("font_size", 19)
	views.hint_label.add_theme_font_size_override("font_size", 16)
	views.action_grid.add_theme_constant_override("h_separation", 6)
	views.action_grid.add_theme_constant_override("v_separation", 6)
	UiThemeManagerScript.enable_touch_scroll(views.action_scroll, true)


func _on_toggle_mobile_menu() -> void:
	if _mobile_menu_panel == null:
		return
	var opening := not _mobile_menu_panel.visible
	navigation.close_requested.emit()
	_mobile_menu_panel.visible = opening
	if opening and session.app_screen == GameSession.AppScreen.IN_GAME and not session.bridge.is_multiplayer_active() and not session.bridge.is_replay_active() and not session.is_match_ended():
		if not session.paused:
			session.paused = true
			session.paused_by_menu = true
			ui.events.sync_pause_ui_requested.emit()
	navigation.backdrop_requested.emit()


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
	var z = ui.layout.effective_hud_zoom()
	var vp = views.renderer.get_viewport_rect().size
	var ins := _get_safe_insets_viewport()
	var ins_l: float = ins["left"]
	var ins_r: float = ins["right"]
	var ins_t: float = ins["top"]
	var ins_b: float = ins["bottom"]
	ui.hud.safe_inset_left = ins_l
	ui.hud.safe_inset_right = ins_r
	ui.hud.safe_inset_top = ins_t
	ui.hud.safe_inset_bottom = ins_b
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
	var m_icon_w := roundf(46.0 * top_fit)
	var m_btn_widths := {
		views.idle_btn: roundf(80.0 * top_fit),
		ui.hud.mobile_base_btn: roundf(62.0 * top_fit),
		views.speed_btn: roundf(54.0 * top_fit),
		ui.hud.mobile_chat_btn: m_icon_w,
		ui.hud.mobile_menu_btn: m_icon_w,
	}
	for b in [views.idle_btn, ui.hud.mobile_base_btn, views.speed_btn, ui.hud.mobile_chat_btn, ui.hud.mobile_menu_btn]:
		if b != null:
			b.custom_minimum_size = Vector2(float(m_btn_widths.get(b, 62.0 * top_fit)), m_btn_h)
			b.add_theme_font_size_override("font_size", m_btn_fs)
	var m_res_fs := int(round(14.0 * top_fit))
	var m_ico_sz := roundf(22.0 * top_fit)
	for k in ui.hud.res_val_labels:
		var rlbl := ui.hud.res_val_labels[k] as Label
		if rlbl != null:
			rlbl.add_theme_font_size_override("font_size", m_res_fs)
	for k in ui.hud.res_icon_rects:
		var tr := ui.hud.res_icon_rects[k] as TextureRect
		if tr != null:
			tr.custom_minimum_size = Vector2(m_ico_sz, m_ico_sz)

	# BottomBar scaled smoothly with _hud_zoom! Guarantees 2 clean rows of >=48px square icon tiles!
	var bottom_h := clampf(roundf(132.0 * z), 116.0, safe_h * 0.38)
	views.bottom_bar.anchor_left = 0.0
	views.bottom_bar.anchor_right = 1.0
	views.bottom_bar.anchor_top = 1.0
	views.bottom_bar.anchor_bottom = 1.0
	views.bottom_bar.offset_left = ins_l
	views.bottom_bar.offset_right = -ins_r
	views.bottom_bar.offset_top = -(ins_b + bottom_h)
	views.bottom_bar.offset_bottom = -ins_b

	var left_w := clampf(roundf(204.0 * z), 156.0, safe_w * 0.27)
	if ui.hud.bot_left_orig_wrap != null:
		ui.hud.bot_left_orig_wrap.custom_minimum_size = Vector2(left_w, 0.0)
		views.left_info.custom_minimum_size = Vector2.ZERO
	else:
		views.left_info.custom_minimum_size = Vector2(left_w, 0.0)
	var orig_hud = views.theme_loader.is_sandstone_hud()
	if ui.hud.bot_mid_margin != null:
		var m_pad := maxi(4, int(round(6.0 * clampf(z, 0.85, 1.8)))) if orig_hud else 2
		ui.hud.bot_mid_margin.add_theme_constant_override("margin_left", m_pad)
		ui.hud.bot_mid_margin.add_theme_constant_override("margin_right", m_pad)
		ui.hud.bot_mid_margin.add_theme_constant_override("margin_top", m_pad)
		ui.hud.bot_mid_margin.add_theme_constant_override("margin_bottom", m_pad)
	if ui.hud.minimap_orig_frame != null:
		if orig_hud and ui.hud.orig_bot_right_tex != null:
			var mm_w := clampf(roundf(240.0 * bottom_h / 126.0), 150.0, safe_w * 0.30)
			ui.hud.minimap_orig_frame.custom_minimum_size = Vector2(mm_w, bottom_h)
		else:
			var map_h := clampf(bottom_h - 14.0, 84.0, 176.0)
			ui.hud.minimap_orig_frame.custom_minimum_size = Vector2(clampf(map_h * 1.65, 145.0, safe_w * 0.28), map_h)
		views.minimap.custom_minimum_size = Vector2.ZERO
	else:
		var map_h2 := clampf(bottom_h - 14.0, 84.0, 176.0)
		views.minimap.custom_minimum_size = Vector2(clampf(map_h2 * 1.65, 145.0, safe_w * 0.28), map_h2)
	if views.action_grid != null:
		var gsep := maxi(4, int(round(5.0 * clampf(z, 0.85, 1.6))))
		views.action_grid.add_theme_constant_override("h_separation", gsep)
		views.action_grid.add_theme_constant_override("v_separation", gsep)
		var tsz := ui.layout.action_tile_size()
		var tile_fs := int(round(11.0 * z))
		for ch in views.action_grid.get_children():
			if ch is Button:
				var ab := ch as Button
				ab.custom_minimum_size = tsz
				if ab.icon == null and ab.has_meta("production"):
					ui.events.fit_touch_action_requested.emit(ab)
				else:
					ab.add_theme_font_size_override("font_size", tile_fs)
				for sub in ab.get_children():
					if sub is Label and sub.has_meta("_tile_badge"):
						var bl := sub as Label
						bl.offset_left = -roundf(42.0 * z)
						bl.offset_right = -roundf(3.0 * z)
						bl.offset_top = roundf(1.0 * z)
						bl.offset_bottom = roundf(30.0 * z)
						bl.add_theme_font_size_override("font_size", int(round(15.5 * z)))
						bl.add_theme_constant_override("outline_size", maxi(3, int(round(3.5 * z))))
		ui.events.sync_action_grid_columns_requested.emit()
	if ui.hud.sel_portrait != null and ui.hud.sel_portrait.get_parent() is Control:
		var ps := roundf(46.0 * z)
		(ui.hud.sel_portrait.get_parent() as Control).custom_minimum_size = Vector2(ps, ps)
	if ui.hud.sel_title_lbl != null:
		ui.hud.sel_title_lbl.add_theme_font_size_override("font_size", int(round(15.0 * z)))
	if ui.hud.sel_hp_lbl != null:
		ui.hud.sel_hp_lbl.add_theme_font_size_override("font_size", int(round(12.0 * z)))
	if views.selection_label != null:
		views.selection_label.add_theme_font_size_override("font_size", int(round(15.0 * z)))
	if views.hint_label != null:
		views.hint_label.add_theme_font_size_override("font_size", int(round(13.5 * z)))
	if ui.hud.bot_mid_orig_bg != null:
		ui.hud.bot_mid_orig_bg.queue_redraw()

	# Left-side Conditional Deselect Button (above BottomBar on the LEFT, keeping right side free for Scoreboard!)
	if _deselect_btn != null:
		var desel_w := roundf(114.0 * top_fit)
		var desel_h := maxf(44.0, roundf(42.0 * top_fit))
		_deselect_btn.anchor_left = 0.0
		_deselect_btn.anchor_right = 0.0
		_deselect_btn.anchor_top = 1.0
		_deselect_btn.anchor_bottom = 1.0
		_deselect_btn.offset_left = ins_l + 8.0
		_deselect_btn.offset_right = ins_l + 8.0 + desel_w
		_deselect_btn.offset_bottom = -(ins_b + bottom_h + 8.0)
		_deselect_btn.offset_top = -(ins_b + bottom_h + 8.0 + desel_h)
		_deselect_btn.custom_minimum_size = Vector2(desel_w, desel_h)
		_deselect_btn.add_theme_font_size_override("font_size", int(round(14.5 * top_fit)))

	# Top-right Pulsing Attack-Jump Button (clear of Scoreboard at bottom-right and Toast at top-center!)
	if _attack_jump_btn != null:
		var atk_sz := maxf(48.0, roundf(48.0 * top_fit))
		_attack_jump_btn.anchor_left = 1.0
		_attack_jump_btn.anchor_right = 1.0
		_attack_jump_btn.anchor_top = 0.0
		_attack_jump_btn.anchor_bottom = 0.0
		_attack_jump_btn.offset_right = -(ins_r + 8.0)
		_attack_jump_btn.offset_left = -(ins_r + 8.0 + atk_sz)
		_attack_jump_btn.offset_top = ins_t + top_h + 8.0
		_attack_jump_btn.offset_bottom = ins_t + top_h + 8.0 + atk_sz
		_attack_jump_btn.custom_minimum_size = Vector2(atk_sz, atk_sz)
		_attack_jump_btn.add_theme_font_size_override("font_size", int(round(22.0 * top_fit)))

	# Sync Chat Feed & Input Bar with Safe Area & Mobile BottomBar height
	ui.events.sync_chat_feed_layout_requested.emit()

	# Floating Confirm Bar (centered above BottomBar)
	if ui.hud.touch_confirm_bar != null:
		var bar_half_w := minf(safe_w * 0.38, roundf(270.0 * top_fit))
		ui.hud.touch_confirm_bar.anchor_left = 0.5
		ui.hud.touch_confirm_bar.anchor_right = 0.5
		ui.hud.touch_confirm_bar.anchor_top = 1.0
		ui.hud.touch_confirm_bar.anchor_bottom = 1.0
		ui.hud.touch_confirm_bar.offset_left = -bar_half_w
		ui.hud.touch_confirm_bar.offset_right = bar_half_w
		ui.hud.touch_confirm_bar.offset_top = -(ins_b + bottom_h + roundf(58.0 * top_fit))
		ui.hud.touch_confirm_bar.offset_bottom = -(ins_b + bottom_h + 8.0)

	# Floating Toast & Objective Label (below TopBar)
	views.objective_label.offset_top = ins_t + top_h + 6.0
	views.objective_label.offset_bottom = ins_t + top_h + 32.0
	if ui.hud.touch_toast_panel != null:
		var toast_hw := minf(safe_w * 0.40, 320.0)
		ui.hud.touch_toast_panel.anchor_left = 0.5
		ui.hud.touch_toast_panel.anchor_right = 0.5
		ui.hud.touch_toast_panel.anchor_top = 0.0
		ui.hud.touch_toast_panel.anchor_bottom = 0.0
		ui.hud.touch_toast_panel.offset_left = -toast_hw
		ui.hud.touch_toast_panel.offset_right = toast_hw
		ui.hud.touch_toast_panel.offset_top = ins_t + top_h + 6.0
		ui.hud.touch_toast_panel.offset_bottom = ins_t + top_h + 42.0

	# Responsive Modals sized inside Safe Area
	var mod_hw := minf(safe_w * 0.45, 480.0)
	var mod_hh := minf(safe_h * 0.44, 320.0)
	for modal in [ui.dialogs.setup_panel, ui.dialogs.diplo_panel, ui.dialogs.tech_panel, ui.dialogs.cheat_panel, ui.preferences.settings_panel, ui.dialogs.summary_panel, views.mp_panel, ui.dialogs.save_panel, ui.dialogs.history_panel, ui.dialogs.pwd_panel, ui.dialogs.assets_import_panel, _mobile_menu_panel]:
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
	var in_game_open: bool = (session.app_screen == GameSession.AppScreen.IN_GAME and not navigation.any_modal_open())
	var has_active: bool = (not views.renderer.selected_unit_ids.is_empty()) or (views.renderer.selected_building_id >= 0) or (views.renderer.build_ghost_kind >= 0) or (not ui.hud.command_mode.is_empty())
	if _deselect_btn != null:
		_deselect_btn.visible = in_game_open and has_active and not ui.hud.is_chat_bar_open()

	if _attack_jump_btn != null:
		var now_ms := Time.get_ticks_msec()
		var atk_active: bool = in_game_open and session.has_attack_alerts() and session.last_attack_alert_ms > 0 and (now_ms - session.last_attack_alert_ms) <= 15000
		_attack_jump_btn.visible = atk_active
		if atk_active:
			var pulse := 0.78 + 0.22 * sin(float(now_ms) * 0.012)
			var base_col := Color(1.0, 0.72, 0.24, pulse) if ui.preferences.colorblind_mode else Color(1.0, 0.85, 0.85, pulse)
			_attack_jump_btn.modulate = base_col
			if _attack_btn_style != null:
				_attack_btn_style.border_color = Color(1.0, 0.62, 0.12, 1.0) if ui.preferences.colorblind_mode else Color(1.0, 0.36, 0.28, 1.0)

	if ui.hud.touch_confirm_bar != null:
		if views.renderer.build_ghost_kind >= 0:
			ui.hud.touch_confirm_bar.visible = true
			_touch_confirm_ok_btn.visible = true
			_touch_confirm_ok_btn.disabled = not views.renderer.build_ghost_valid
			_touch_confirm_lbl.text = "Bauplatz OK — Tippe Bauen" if views.renderer.build_ghost_valid else "Ungültig — Anderen Platz tippen"
		elif not ui.hud.command_mode.is_empty():
			ui.hud.touch_confirm_bar.visible = true
			_touch_confirm_ok_btn.visible = false
			var mode_txt = ui.hud.command_mode.to_upper()
			match ui.hud.command_mode:
				"attack_move": mode_txt = "ANGRIFF-MARSCH"
				"patrol": mode_txt = "PATROUILLE"
				"unload": mode_txt = "AUSLADEN"
				"rally": mode_txt = "SAMMELPUNKT"
			_touch_confirm_lbl.text = "Ziel auf Karte tippen: %s" % mode_txt
		else:
			ui.hud.touch_confirm_bar.visible = false


func _refresh_locale() -> void:
	if ui.hud.mobile_base_btn != null:
		ui.hud.mobile_base_btn.text = L10n.t("hud.base")
	if ui.hud.mobile_chat_btn != null:
		ui.hud.mobile_chat_btn.tooltip_text = L10n.t("hud.mobile_chat_tip")
	if ui.hud.mobile_menu_btn != null:
		ui.hud.mobile_menu_btn.tooltip_text = L10n.t("hud.mobile_menu_tip")
	if _deselect_btn != null:
		_deselect_btn.text = L10n.t("hud.deselect")
	if _attack_jump_btn != null:
		_attack_jump_btn.tooltip_text = L10n.t("hud.attack_jump_tip")
