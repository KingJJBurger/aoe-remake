extends RefCounted

const L10n := preload("res://scripts/ui/l10n.gd")
const UiContext := preload("res://scripts/ui/ui_context.gd")
const UiFormat := preload("res://scripts/ui/ui_format.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiNavigation := preload("res://scripts/ui/ui_navigation.gd")

const UiThemeProviderScript := preload("res://scripts/ui_theme_provider.gd")
const UiThemeManagerScript := preload("res://scripts/ui_theme_manager.gd")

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


var _chat_bar_input: LineEdit
var _chat_preview_lbl: Label
var _chat_send_btn: Button
var _chat_cmds_tabs: TabContainer
var _chat_feed_margin: MarginContainer
var _chat_feed_scroll: ScrollContainer
var _stick_to_bottom: bool = true
var _force_scroll_bottom: bool = false
var _last_kb_height: int = -1


func _build_discreet_chat_bar() -> void:
	ui.hud.chat_bar_panel = PanelContainer.new()
	ui.hud.chat_bar_panel.visible = false
	ui.hud.chat_bar_panel.anchor_left = 0.0
	ui.hud.chat_bar_panel.anchor_right = 0.0
	ui.hud.chat_bar_panel.anchor_top = 1.0
	ui.hud.chat_bar_panel.anchor_bottom = 1.0
	ui.hud.chat_bar_panel.offset_left = 12.0
	ui.hud.chat_bar_panel.offset_right = 560.0
	ui.hud.chat_bar_panel.offset_top = -268.0
	ui.hud.chat_bar_panel.offset_bottom = -188.0
	ui.hud.chat_bar_panel.add_theme_stylebox_override("panel", UiFormat.make_card_style(Color(0.08, 0.07, 0.05, 0.94), Color(0.78, 0.62, 0.32, 0.95), 2, 5))
	views.canvas_layer.add_child(ui.hud.chat_bar_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	ui.hud.chat_bar_panel.add_child(v)

	# Row 1: Chat input + Senden button (fixed top row — never jumps when taunt preview updates!)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	v.add_child(h)

	var lbl := Label.new()
	lbl.text = "Chat:"
	ui_theme_provider.bind_label(lbl, UiThemeProviderScript.ROLE_OVERLAY_HEADING)
	h.add_child(lbl)

	_chat_bar_input = LineEdit.new()
	_chat_bar_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_bar_input.placeholder_text = L10n.t("chat.placeholder_touch") if session.is_touch_ui else L10n.t("chat.placeholder_pc")
	_chat_bar_input.text_changed.connect(func(txt: String) -> void:
		var t := txt.strip_edges()
		if t.is_valid_int():
			var tid := int(t)
			var t_msg := L10n.taunt_text(tid)
			if not t_msg.is_empty():
				_chat_preview_lbl.text = L10n.t("chat.taunt_preview", [tid, t_msg])
				ui_theme_provider.bind_label(_chat_preview_lbl, UiThemeProviderScript.ROLE_OVERLAY_INFO)
				return
		_chat_preview_lbl.text = L10n.t("chat.tip_taunts")
		ui_theme_provider.bind_label(_chat_preview_lbl, UiThemeProviderScript.ROLE_OVERLAY_MUTED)
	)
	_chat_bar_input.text_submitted.connect(func(txt: String) -> void:
		ui.events.submit_cheat_code_requested.emit(txt)
		_chat_bar_input.text = ""
		_reset_chat_preview_label()
		ui.hud.chat_bar_panel.visible = false
		if ui.hud.chat_cmds_panel != null:
			ui.hud.chat_cmds_panel.visible = false
		if session.is_touch_ui and DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
			DisplayServer.virtual_keyboard_hide()
		ui.hud.chat_last_msg_ms = Time.get_ticks_msec()
		_stick_to_bottom = true
		_force_scroll_bottom = true
		_sync_chat_feed_layout()
		ui.events.refresh_chat_feed_requested.emit()
		_scroll_chat_to_bottom()
	)
	h.add_child(_chat_bar_input)

	_chat_send_btn = Button.new()
	_chat_send_btn.text = L10n.t("chat.send")
	_chat_send_btn.pressed.connect(func() -> void:
		ui.events.submit_cheat_code_requested.emit(_chat_bar_input.text)
		_chat_bar_input.text = ""
		_reset_chat_preview_label()
		ui.hud.chat_bar_panel.visible = false
		if ui.hud.chat_cmds_panel != null:
			ui.hud.chat_cmds_panel.visible = false
		if session.is_touch_ui and DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
			DisplayServer.virtual_keyboard_hide()
		ui.hud.chat_last_msg_ms = Time.get_ticks_msec()
		_stick_to_bottom = true
		_force_scroll_bottom = true
		_sync_chat_feed_layout()
		ui.events.refresh_chat_feed_requested.emit()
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

	ui.hud.chat_cmds_btn = Button.new()
	ui.hud.chat_cmds_btn.text = L10n.t("chat.commands")
	ui.hud.chat_cmds_btn.tooltip_text = "Verfügbare Chat-Befehle nach Kategorie anzeigen"
	ui.hud.chat_cmds_btn.pressed.connect(func() -> void:
		if ui.hud.chat_cmds_panel != null:
			ui.hud.chat_cmds_panel.visible = not ui.hud.chat_cmds_panel.visible
			if ui.hud.chat_cmds_panel.visible:
				_sync_chat_feed_layout()
				ui.hud.chat_cmds_panel.move_to_front()
	)
	sub_row.add_child(ui.hud.chat_cmds_btn)

	_build_chat_commands_popup()


func _reset_chat_preview_label() -> void:
	if _chat_preview_lbl == null:
		return
	_chat_preview_lbl.text = L10n.t("chat.tip_taunts")
	ui_theme_provider.bind_label(_chat_preview_lbl, UiThemeProviderScript.ROLE_OVERLAY_MUTED)


func _refresh_locale() -> void:
	if _chat_bar_input != null:
		_chat_bar_input.placeholder_text = L10n.t("chat.placeholder_touch") if session.is_touch_ui else L10n.t("chat.placeholder_pc")
	if _chat_send_btn != null:
		_chat_send_btn.text = L10n.t("chat.send")
	if ui.hud.chat_cmds_btn != null:
		ui.hud.chat_cmds_btn.text = L10n.t("chat.commands")
	_reset_chat_preview_label()
	if _chat_cmds_tabs != null and _chat_cmds_tabs.get_child_count() > 0:
		var t_scroll := _chat_cmds_tabs.get_child(0)
		if t_scroll != null and t_scroll.get_child_count() > 0:
			var t_list := t_scroll.get_child(0)
			for ch in t_list.get_children():
				if ch is Button and ch.has_meta("_taunt_id"):
					var tid := int(ch.get_meta("_taunt_id"))
					(ch as Button).text = "%2d — %s" % [tid, L10n.taunt_text(tid)]
					(ch as Button).tooltip_text = L10n.t("chat.taunt_tip", [tid])


func _build_chat_commands_popup() -> void:
	ui.hud.chat_cmds_panel = PanelContainer.new()
	ui.hud.chat_cmds_panel.visible = false
	ui.hud.chat_cmds_panel.anchor_left = 0.0
	ui.hud.chat_cmds_panel.anchor_right = 0.0
	ui.hud.chat_cmds_panel.anchor_top = 1.0
	ui.hud.chat_cmds_panel.anchor_bottom = 1.0
	ui.hud.chat_cmds_panel.add_theme_stylebox_override("panel", UiFormat.make_card_style(Color(0.09, 0.08, 0.06, 0.97), Color(0.84, 0.68, 0.34, 0.98), 2, 6))
	views.canvas_layer.add_child(ui.hud.chat_cmds_panel)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 10)
	m.add_theme_constant_override("margin_right", 10)
	m.add_theme_constant_override("margin_top", 8)
	m.add_theme_constant_override("margin_bottom", 8)
	ui.hud.chat_cmds_panel.add_child(m)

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
	xbtn.pressed.connect(func() -> void: ui.hud.chat_cmds_panel.visible = false)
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

	for tid in range(1, 26):
		var tbtn := Button.new()
		tbtn.set_meta("_taunt_id", tid)
		tbtn.text = "%2d — %s" % [tid, L10n.taunt_text(tid)]
		tbtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		tbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tbtn.clip_text = true
		tbtn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tbtn.tooltip_text = L10n.t("chat.taunt_tip", [tid])
		var captured_id := tid
		tbtn.pressed.connect(func() -> void:
			ui.events.submit_cheat_code_requested.emit(str(captured_id))
			ui.hud.chat_cmds_panel.visible = false
			if _chat_bar_input != null:
				_chat_bar_input.text = ""
				_chat_bar_input.grab_focus()
			_reset_chat_preview_label()
			ui.hud.chat_last_msg_ms = Time.get_ticks_msec()
			_stick_to_bottom = true
			_force_scroll_bottom = true
			_scroll_chat_to_bottom()
		)
		t_list.add_child(tbtn)
	UiThemeManagerScript.enable_touch_scroll(t_scroll, session.is_touch_ui)


func _open_discreet_chat_bar() -> void:
	if ui.hud.chat_bar_panel == null or _chat_bar_input == null:
		return
	navigation.close_requested.emit()
	ui.hud.chat_bar_panel.visible = true
	_chat_bar_input.text = ""
	_reset_chat_preview_label()
	_stick_to_bottom = true
	_force_scroll_bottom = true
	_sync_chat_feed_layout()
	if ui.hud.chat_feed_panel != null:
		ui.hud.chat_feed_panel.visible = true
	ui.events.refresh_chat_feed_requested.emit()
	_scroll_chat_to_bottom()
	_chat_bar_input.grab_focus()


func _scroll_chat_to_bottom() -> void:
	if _chat_feed_scroll == null:
		return
	if ui.hud.is_chat_bar_open() and not _stick_to_bottom and not _force_scroll_bottom:
		return
	call_deferred("_do_scroll_chat_to_bottom")


func _do_scroll_chat_to_bottom() -> void:
	if _chat_feed_scroll == null or not is_instance_valid(_chat_feed_scroll):
		return
	var vbar := _chat_feed_scroll.get_v_scroll_bar()
	if vbar != null:
		var target := int(ceil(maxf(0.0, vbar.max_value - vbar.page)))
		_chat_feed_scroll.scroll_vertical = target
	_force_scroll_bottom = false


func _update_stick_to_bottom() -> void:
	if _chat_feed_scroll == null:
		return
	var vbar := _chat_feed_scroll.get_v_scroll_bar()
	if vbar == null:
		_stick_to_bottom = true
		return
	_stick_to_bottom = (vbar.value + vbar.page >= vbar.max_value - 12.0)


func _build_chat_feed_overlay() -> void:
	ui.hud.chat_feed_panel = PanelContainer.new()
	ui.hud.chat_feed_panel.visible = false
	ui.hud.chat_feed_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.hud.chat_feed_panel.anchor_left = 0.0
	ui.hud.chat_feed_panel.anchor_right = 0.0
	ui.hud.chat_feed_panel.anchor_top = 0.0
	ui.hud.chat_feed_panel.anchor_bottom = 0.0
	ui.hud.chat_feed_panel.offset_left = 12.0
	ui.hud.chat_feed_panel.offset_top = 48.0
	ui.hud.chat_feed_panel.offset_right = 560.0
	ui.hud.chat_feed_panel.offset_bottom = 178.0
	ui.hud.chat_feed_panel.add_theme_stylebox_override("panel", UiFormat.make_card_style(Color(0.06, 0.05, 0.04, 0.78), Color(0.66, 0.52, 0.28, 0.60), 1, 6))
	views.canvas_layer.add_child(ui.hud.chat_feed_panel)

	_chat_feed_margin = MarginContainer.new()
	_chat_feed_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_feed_margin.add_theme_constant_override("margin_left", 10)
	_chat_feed_margin.add_theme_constant_override("margin_right", 10)
	_chat_feed_margin.add_theme_constant_override("margin_top", 6)
	_chat_feed_margin.add_theme_constant_override("margin_bottom", 6)
	ui.hud.chat_feed_panel.add_child(_chat_feed_margin)

	_chat_feed_scroll = ScrollContainer.new()
	_chat_feed_scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_feed_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_chat_feed_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_chat_feed_scroll.scroll_deadzone = 6
	_chat_feed_scroll.gui_input.connect(func(ev: InputEvent) -> void:
		if not ui.hud.is_chat_bar_open():
			return
		var vbar := _chat_feed_scroll.get_v_scroll_bar()
		if vbar == null:
			return
		var max_scroll := int(ceil(maxf(0.0, vbar.max_value - vbar.page)))
		if ev is InputEventMouseButton:
			var mb := ev as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_force_scroll_bottom = false
				_chat_feed_scroll.scroll_vertical = maxi(0, _chat_feed_scroll.scroll_vertical - int(round(36.0 * ui.layout.effective_hud_zoom())))
				_update_stick_to_bottom()
				_chat_feed_scroll.accept_event()
			elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_chat_feed_scroll.scroll_vertical = mini(max_scroll, _chat_feed_scroll.scroll_vertical + int(round(36.0 * ui.layout.effective_hud_zoom())))
				_update_stick_to_bottom()
				_chat_feed_scroll.accept_event()
		elif ev is InputEventScreenDrag:
			var sd := ev as InputEventScreenDrag
			_force_scroll_bottom = false
			_chat_feed_scroll.scroll_vertical = clampi(_chat_feed_scroll.scroll_vertical - int(round(sd.relative.y)), 0, max_scroll)
			_update_stick_to_bottom()
			_chat_feed_scroll.accept_event()
	)
	var vbar_ref := _chat_feed_scroll.get_v_scroll_bar()
	if vbar_ref != null:
		vbar_ref.changed.connect(func() -> void:
			if _force_scroll_bottom or _stick_to_bottom or not ui.hud.is_chat_bar_open():
				_do_scroll_chat_to_bottom()
		)
		vbar_ref.value_changed.connect(func(_val: float) -> void:
			if ui.hud.is_chat_bar_open() and not _force_scroll_bottom:
				_update_stick_to_bottom()
		)
	_chat_feed_margin.add_child(_chat_feed_scroll)

	ui.hud.chat_feed_lbl = RichTextLabel.new()
	ui.hud.chat_feed_lbl.bbcode_enabled = true
	ui.hud.chat_feed_lbl.fit_content = true
	ui.hud.chat_feed_lbl.scroll_active = false
	ui.hud.chat_feed_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ui.hud.chat_feed_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	ui.hud.chat_feed_lbl.add_theme_font_size_override("normal_font_size", 14)
	_chat_feed_scroll.add_child(ui.hud.chat_feed_lbl)


func _update_virtual_keyboard_layout() -> void:
	if not session.is_touch_ui or not ui.hud.is_chat_bar_open() or not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		_last_kb_height = -1
		return
	var kb_h := DisplayServer.virtual_keyboard_get_height()
	if kb_h != _last_kb_height:
		_last_kb_height = kb_h
		_sync_chat_feed_layout()


func _sync_chat_feed_layout() -> void:
	if ui.hud.chat_feed_panel == null or _chat_feed_scroll == null or ui.hud.chat_feed_lbl == null:
		return
	var z := ui.layout.effective_hud_zoom()
	var top_h: float = views.top_bar_bg.offset_bottom if views.top_bar_bg != null else roundf(44.0 * ui.layout.hud_bar_zoom())
	var bot_h: float = -views.bottom_bar.offset_top if views.bottom_bar != null else roundf(188.0 * ui.layout.hud_bar_zoom())
	var vp_sz := views.renderer.get_viewport_rect().size
	var ins_l := ui.hud.safe_inset_left if session.is_touch_ui else 0.0
	var ins_r := ui.hud.safe_inset_right if session.is_touch_ui else 0.0
	var left_x := ins_l + 12.0
	var avail_w := maxf(280.0, vp_sz.x - ins_l - ins_r - 24.0)
	var chat_w := clampf(roundf(440.0 * z), minf(320.0, avail_w), avail_w)
	var bar_h := roundf((82.0 if session.is_touch_ui else 74.0) * z)
	var expanded := ui.hud.is_chat_bar_open()

	# Android IME keyboard avoidance: lift chat bar & expanded feed cleanly above virtual keyboard!
	var kb_h_vp := 0.0
	if session.is_touch_ui and expanded and DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		var kb_px := DisplayServer.virtual_keyboard_get_height()
		var win_h := float(DisplayServer.window_get_size().y)
		if kb_px > 0 and win_h > 0.0 and vp_sz.y > 0.0:
			kb_h_vp = float(kb_px) * (vp_sz.y / win_h)
	var base_bottom := maxf(bot_h + 6.0, kb_h_vp + 8.0)

	ui.hud.chat_feed_panel.offset_left = left_x
	ui.hud.chat_feed_panel.offset_right = left_x + chat_w
	ui.hud.chat_feed_lbl.add_theme_font_size_override("normal_font_size", int(round(13.0 * z)))
	if ui.hud.chat_bar_panel != null:
		ui.hud.chat_bar_panel.offset_left = left_x
		ui.hud.chat_bar_panel.offset_right = left_x + chat_w
		ui.hud.chat_bar_panel.offset_bottom = -base_bottom
		ui.hud.chat_bar_panel.offset_top = -(base_bottom + bar_h)
		if _chat_bar_input != null:
			_chat_bar_input.add_theme_font_size_override("font_size", int(round(13.0 * z)))
		if _chat_preview_lbl != null:
			_chat_preview_lbl.add_theme_font_size_override("font_size", int(round(12.0 * z)))
		var act_btn_w := roundf(88.0 * z)
		if _chat_send_btn != null:
			_chat_send_btn.custom_minimum_size = Vector2(act_btn_w, 0.0)
			_chat_send_btn.add_theme_font_size_override("font_size", int(round(13.0 * z)))
		if ui.hud.chat_cmds_btn != null:
			ui.hud.chat_cmds_btn.custom_minimum_size = Vector2(act_btn_w, 0.0)
			ui.hud.chat_cmds_btn.add_theme_font_size_override("font_size", int(round(12.0 * z)))
	if ui.hud.chat_cmds_panel != null:
		var cw := clampf(roundf(340.0 * z), minf(260.0, avail_w), avail_w)
		var ch := clampf(roundf(290.0 * z), 150.0, maxf(150.0, vp_sz.y - top_h - base_bottom - bar_h - 18.0))
		var cleft := minf(left_x + chat_w - cw, maxf(left_x, vp_sz.x - ins_r - cw - 12.0))
		cleft = maxf(left_x, cleft)
		ui.hud.chat_cmds_panel.offset_left = cleft
		ui.hud.chat_cmds_panel.offset_right = cleft + cw
		ui.hud.chat_cmds_panel.offset_bottom = -(base_bottom + 4.0 + bar_h)
		ui.hud.chat_cmds_panel.offset_top = -(base_bottom + 4.0 + bar_h + ch)
	if expanded:
		var max_feed_h := maxf(84.0, vp_sz.y - top_h - base_bottom - bar_h - 20.0)
		var feed_h := clampf(roundf(200.0 * z), minf(140.0, max_feed_h), max_feed_h)
		ui.hud.chat_feed_panel.anchor_top = 1.0
		ui.hud.chat_feed_panel.anchor_bottom = 1.0
		ui.hud.chat_feed_panel.offset_bottom = -(base_bottom + 4.0 + bar_h)
		ui.hud.chat_feed_panel.offset_top = -(base_bottom + 4.0 + bar_h + feed_h)
		ui.hud.chat_feed_panel.mouse_filter = Control.MOUSE_FILTER_STOP
		if _chat_feed_margin != null:
			_chat_feed_margin.mouse_filter = Control.MOUSE_FILTER_PASS
		_chat_feed_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
		ui.hud.chat_feed_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
		ui.hud.chat_feed_lbl.scroll_active = false
		ui.hud.chat_feed_lbl.fit_content = true
		ui.hud.chat_feed_lbl.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_scroll_chat_to_bottom()
	else:
		ui.hud.chat_feed_panel.anchor_top = 0.0
		ui.hud.chat_feed_panel.anchor_bottom = 0.0
		ui.hud.chat_feed_panel.offset_top = top_h + 6.0
		ui.hud.chat_feed_panel.offset_bottom = top_h + 6.0 + roundf(120.0 * z)
		ui.hud.chat_feed_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if _chat_feed_margin != null:
			_chat_feed_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_chat_feed_scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ui.hud.chat_feed_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ui.hud.chat_feed_lbl.scroll_active = false
		ui.hud.chat_feed_lbl.fit_content = true
		_scroll_chat_to_bottom()


# Read-only access for the scene smoke tests.
var _chat_bar_panel: PanelContainer:
	get: return ui.hud.chat_bar_panel
