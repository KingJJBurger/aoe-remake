extends RefCounted

const UiContext := preload("res://scripts/ui/ui_context.gd")
const HudState := preload("res://scripts/ui/hud_state.gd")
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


var _chat_bar_panel: PanelContainer:
	get: return ui.hud.chat_bar_panel
	set(value): ui.hud.chat_bar_panel = value
var _chat_bar_input: LineEdit
var _chat_feed_panel: PanelContainer:
	get: return ui.hud.chat_feed_panel
	set(value): ui.hud.chat_feed_panel = value
var _chat_feed_lbl: RichTextLabel:
	get: return ui.hud.chat_feed_lbl
	set(value): ui.hud.chat_feed_lbl = value
var _chat_preview_lbl: Label
var _chat_send_btn: Button
var _chat_cmds_btn: Button:
	get: return ui.hud.chat_cmds_btn
	set(value): ui.hud.chat_cmds_btn = value
var _chat_cmds_panel: PanelContainer:
	get: return ui.hud.chat_cmds_panel
	set(value): ui.hud.chat_cmds_panel = value
var _chat_cmds_tabs: TabContainer
var _chat_feed_margin: MarginContainer
var _chat_feed_scroll: ScrollContainer
var _chat_last_msg_ms: int:
	get: return ui.hud.chat_last_msg_ms
	set(value): ui.hud.chat_last_msg_ms = value
var _chat_last_count: int:
	get: return ui.hud.chat_last_count
	set(value): ui.hud.chat_last_count = value
const TAUNT_TEXTS := HudState.TAUNT_TEXTS


func _is_chat_bar_open() -> bool:
	return _chat_bar_panel != null and _chat_bar_panel.visible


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
	_chat_bar_panel.add_theme_stylebox_override("panel", peers.hud._make_card_style(Color(0.08, 0.07, 0.05, 0.94), Color(0.78, 0.62, 0.32, 0.95), 2, 5))
	views.canvas_layer.add_child(_chat_bar_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	_chat_bar_panel.add_child(v)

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
	_chat_bar_input.placeholder_text = "Nachricht oder Taunt (1–25) eingeben…" if session.is_touch_ui else "Nachricht oder Taunt (1–25) eingeben… [Enter]"
	_chat_bar_input.text_changed.connect(func(txt: String) -> void:
		var t := txt.strip_edges()
		if t.is_valid_int():
			var tid := int(t)
			if TAUNT_TEXTS.has(tid):
				_chat_preview_lbl.text = "Taunt #%d: „%s“" % [tid, str(TAUNT_TEXTS[tid])]
				ui_theme_provider.bind_label(_chat_preview_lbl, UiThemeProviderScript.ROLE_OVERLAY_INFO)
				return
		_chat_preview_lbl.text = "Tipp: 1–25 für Taunts"
		ui_theme_provider.bind_label(_chat_preview_lbl, UiThemeProviderScript.ROLE_OVERLAY_MUTED)
	)
	_chat_bar_input.text_submitted.connect(func(txt: String) -> void:
		peers.cheat_dialog._submit_cheat_code(txt)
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
		peers.cheat_dialog._submit_cheat_code(_chat_bar_input.text)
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
	ui_theme_provider.bind_label(_chat_preview_lbl, UiThemeProviderScript.ROLE_OVERLAY_MUTED)


func _build_chat_commands_popup() -> void:
	_chat_cmds_panel = PanelContainer.new()
	_chat_cmds_panel.visible = false
	_chat_cmds_panel.anchor_left = 0.0
	_chat_cmds_panel.anchor_right = 0.0
	_chat_cmds_panel.anchor_top = 1.0
	_chat_cmds_panel.anchor_bottom = 1.0
	_chat_cmds_panel.add_theme_stylebox_override("panel", peers.hud._make_card_style(Color(0.09, 0.08, 0.06, 0.97), Color(0.84, 0.68, 0.34, 0.98), 2, 6))
	views.canvas_layer.add_child(_chat_cmds_panel)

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

	var ids := TAUNT_TEXTS.keys()
	ids.sort()
	for tid in ids:
		var tbtn := Button.new()
		tbtn.text = "%2d — %s" % [int(tid), str(TAUNT_TEXTS[tid])]
		tbtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		tbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tbtn.clip_text = true
		tbtn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tbtn.tooltip_text = "Klicken zum Senden von Taunt #%d" % int(tid)
		var captured_id := int(tid)
		tbtn.pressed.connect(func() -> void:
			peers.cheat_dialog._submit_cheat_code(str(captured_id))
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
	navigation.close_requested.emit()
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
	_chat_feed_panel.add_theme_stylebox_override("panel", peers.hud._make_card_style(Color(0.06, 0.05, 0.04, 0.78), Color(0.66, 0.52, 0.28, 0.60), 1, 6))
	views.canvas_layer.add_child(_chat_feed_panel)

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
				_chat_feed_scroll.scroll_vertical = maxi(0, _chat_feed_scroll.scroll_vertical - int(round(36.0 * peers.theme_ui._effective_hud_zoom())))
				_chat_feed_scroll.accept_event()
			elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_chat_feed_scroll.scroll_vertical = mini(int(ceil(vbar.max_value)), _chat_feed_scroll.scroll_vertical + int(round(36.0 * peers.theme_ui._effective_hud_zoom())))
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


func _sync_chat_feed_layout() -> void:
	if _chat_feed_panel == null or _chat_feed_scroll == null or _chat_feed_lbl == null:
		return
	var z = peers.theme_ui._effective_hud_zoom()
	var top_h = views.top_bar_bg.offset_bottom if views.top_bar_bg != null else roundf(44.0 * peers.theme_ui._hud_bar_zoom())
	var bot_h = -views.bottom_bar.offset_top if views.bottom_bar != null else roundf(188.0 * peers.theme_ui._hud_bar_zoom())
	var vp_sz = views.renderer.get_viewport_rect().size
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
