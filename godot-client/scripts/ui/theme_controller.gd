extends RefCounted

const UiContext := preload("res://scripts/ui/ui_context.gd")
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


var _last_built_theme_zoom: float:
	get: return ui.preferences.last_built_theme_zoom
	set(value): ui.preferences.last_built_theme_zoom = value


func _sync_theme_everywhere() -> void:
	ui_theme_provider.sync_from(views.theme_loader, ui.preferences.colorblind_mode)
	var lbl = views.theme_loader.theme_display_label()
	views.theme_btn.text = ui.layout.compact_theme_btn_label()
	if ui.hud.mobile_theme_btn != null:
		ui.hud.mobile_theme_btn.text = lbl
	if ui.dialogs.menu_theme_btn != null:
		ui.dialogs.menu_theme_btn.text = ui.layout.compact_theme_btn_label()
	if ui.dialogs.menu_intro_btn != null:
		ui.dialogs.menu_intro_btn.visible = ui.layout.has_intro_video()
		ui.dialogs.menu_intro_btn.text = "▶ Intro"
	if ui.dialogs.menu_badge_lbl != null:
		var src_hint := ""
		if views.theme_loader.is_original():
			src_hint = " [Extern]" if views.theme_loader.original_assets_is_external else ""
		ui.dialogs.menu_badge_lbl.text = "Paket: %s%s" % [lbl.replace("Theme: ", ""), src_hint]
	if ui.preferences.settings_byoa_lbl != null:
		if views.theme_loader.has_original_assets:
			ui.preferences.settings_byoa_lbl.text = "Original-1997-Assets: %s" % views.theme_loader.original_assets_source_label()
			ui_theme_provider.bind_label(ui.preferences.settings_byoa_lbl, UiThemeProviderScript.ROLE_TEXT_SUCCESS)
		else:
			ui.preferences.settings_byoa_lbl.text = "Original-1997-Assets nicht installiert — nutze '1997-Assets importieren'."
			ui_theme_provider.bind_label(ui.preferences.settings_byoa_lbl, UiThemeProviderScript.ROLE_TEXT_WARNING)
	var themes = views.theme_loader.available_themes()
	var idx = themes.find(views.theme_loader.active_theme)
	if ui.preferences.settings_theme_opt != null and idx >= 0:
		ui.preferences.settings_theme_opt.selected = idx
	if ui.hud.theme_quick_gfx_opt != null and idx >= 0:
		ui.hud.theme_quick_gfx_opt.selected = idx
	if ui.hud.theme_quick_sfx_opt != null:
		var sidx := 0
		for i in range(GameSession.SFX_MODES.size()):
			if str(GameSession.SFX_MODES[i]["key"]) == views.audio_mgr.sfx_theme:
				sidx = i
				break
		ui.hud.theme_quick_sfx_opt.selected = sidx
	if ui.preferences.settings_sfx_opt != null:
		var sidx2 := 0
		for i in range(GameSession.SFX_MODES.size()):
			if str(GameSession.SFX_MODES[i]["key"]) == views.audio_mgr.sfx_theme:
				sidx2 = i
				break
		ui.preferences.settings_sfx_opt.selected = sidx2
	if ui.hud.theme_quick_music_opt != null:
		var midx := 0
		for i in range(GameSession.MUSIC_MODES.size()):
			if str(GameSession.MUSIC_MODES[i]["key"]) == views.audio_mgr.music_theme:
				midx = i
				break
		ui.hud.theme_quick_music_opt.selected = midx
	if ui.preferences.settings_music_opt != null:
		var midx2 := 0
		for i in range(GameSession.MUSIC_MODES.size()):
			if str(GameSession.MUSIC_MODES[i]["key"]) == views.audio_mgr.music_theme:
				midx2 = i
				break
		ui.preferences.settings_music_opt.selected = midx2
	if ui.preferences.settings_pl_1997_btn != null:
		UiThemeManagerScript.set_toggle_state(ui.preferences.settings_pl_1997_btn, bool(views.audio_mgr.music_playlist_sources.get("original_1997", true)))
	if ui.preferences.settings_pl_pixel_btn != null:
		UiThemeManagerScript.set_toggle_state(ui.preferences.settings_pl_pixel_btn, bool(views.audio_mgr.music_playlist_sources.get("pixel_classic", true)))
	if ui.preferences.settings_pl_0ad_btn != null:
		UiThemeManagerScript.set_toggle_state(ui.preferences.settings_pl_0ad_btn, bool(views.audio_mgr.music_playlist_sources.get("0ad_ancient", true)))
	if ui.preferences.settings_pl_shuffle_btn != null:
		UiThemeManagerScript.set_toggle_state(ui.preferences.settings_pl_shuffle_btn, views.audio_mgr.music_shuffle)
	if ui.preferences.settings_colorblind_btn != null:
		UiThemeManagerScript.set_toggle_state(ui.preferences.settings_colorblind_btn, ui.preferences.colorblind_mode)
	var hud_idx := 0 if views.theme_loader.hud_style == "auto" else (1 if views.theme_loader.hud_style == "original_1997" else 2)
	if ui.hud.theme_quick_hud_opt != null:
		ui.hud.theme_quick_hud_opt.selected = hud_idx
	if ui.preferences.settings_hud_opt != null:
		ui.preferences.settings_hud_opt.selected = hud_idx
	_refresh_track_labels()
	if views.renderer != null:
		views.renderer.colorblind_mode = ui.preferences.colorblind_mode
		views.renderer.invalidate_chunks()
	if views.minimap != null:
		views.minimap.is_original_theme = views.theme_loader.is_sandstone_hud()
		views.minimap.queue_redraw()
	ui.events.apply_hud_theme_styling_requested.emit()
	_apply_unified_ui_theme()
	ui.events.apply_hud_zoom_requested.emit()
	if is_instance_valid(ui.dialogs.scenario_editor):
		ui.dialogs.scenario_editor.set_ui_theme(views.theme_loader.is_sandstone_hud())
	ui.events.apply_custom_cursors_requested.emit()
	ui.events.rebuild_action_panel_requested.emit(true)
	ui.events.refresh_menu_backdrops_requested.emit()
	_sync_music_play_icons()
	if ui.dialogs.tech_panel != null and ui.dialogs.tech_panel.visible:
		ui.events.refresh_tech_tree_panel_requested.emit()
	if ui.dialogs.summary_panel != null and ui.dialogs.summary_panel.visible:
		ui.events.refresh_summary_panel_requested.emit()


func _refresh_track_labels() -> void:
	var tlabel = views.audio_mgr.current_track_label()
	if ui.hud.theme_quick_track_lbl != null:
		ui.hud.theme_quick_track_lbl.text = "♪ " + tlabel
	if ui.preferences.settings_track_lbl != null:
		ui.preferences.settings_track_lbl.text = "♪ " + tlabel


func _on_music_pressed() -> void:
	var on = views.audio_mgr.toggle_music()
	_sync_music_play_icons()
	if ui.hud.mobile_music_btn != null:
		ui.hud.mobile_music_btn.text = "Musik: AN ||" if on else "Musik: AUS ▶"
	_refresh_track_labels()


func _sync_music_play_icons() -> void:
	var on = views.audio_mgr.music_enabled
	if views.music_btn != null:
		views.music_btn.text = "♪ || ▾" if on else "♪ ▶ ▾"
		views.music_btn.tooltip_text = ("Linksklick: Musik pausieren" if on else "Linksklick: Musik fortsetzen") + "\nRechtsklick: Grafik-, Audio-, SFX- & HUD-Einstellungen"
	if ui.hud.theme_quick_play_btn != null:
		ui.hud.theme_quick_play_btn.text = "||" if on else "▶"
	if ui.preferences.settings_play_btn != null:
		ui.preferences.settings_play_btn.text = "||" if on else "▶"


func _make_button_style(bg: Color, border: Color, border_w: int = 2, pad_x: int = 12, pad_y: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


func _apply_unified_ui_theme() -> void:
	ui_theme_provider.sync_from(views.theme_loader, ui.preferences.colorblind_mode)
	var orig := ui_theme_provider.is_light()
	var eff_z := _effective_hud_zoom()
	_last_built_theme_zoom = eff_z
	var built: Dictionary = UiThemeManagerScript.build_theme(orig, eff_z, session.is_touch_ui, views.theme_loader)
	var th: Theme = built["theme"]
	var panel_sb: StyleBox = built["panel_sb"]
	var inner_sb: StyleBox = built["inner_sb"]

	# Apply theme to HUD bars too so ActionScroll & TopBar get 1997 Sandstone Scrollbars & Tooltips!
	if views.bottom_bar != null:
		views.bottom_bar.theme = th
	if views.top_bar != null:
		views.top_bar.theme = th
	if ui.hud.top_btn_bar != null:
		ui.hud.top_btn_bar.theme = th
	if ui.dialogs.mp_slots_frame != null:
		ui.dialogs.mp_slots_frame.add_theme_stylebox_override("panel", inner_sb)
	if ui.dialogs.assets_import_prog_panel != null:
		ui.dialogs.assets_import_prog_panel.add_theme_stylebox_override("panel", inner_sb)
	if ui.dialogs.summary_chart != null and ui.dialogs.summary_chart.has_method("set_light_theme"):
		ui.dialogs.summary_chart.set_light_theme(orig)
	if ui.dialogs.history_chart != null and ui.dialogs.history_chart.has_method("set_light_theme"):
		ui.dialogs.history_chart.set_light_theme(orig)

	var click_cb := func() -> void: views.audio_mgr.play_sfx("UiClick")
	for modal in navigation.modals:
		if modal != null:
			UiThemeManagerScript.clear_stale_control_overrides(modal)
			modal.theme = th
			modal.add_theme_stylebox_override("panel", panel_sb)
			ui_theme_provider.apply_to_tree(modal)
			UiThemeManagerScript.wire_button_click_sfx(modal, click_cb)
	for extra_panel in [ui.preferences.resign_confirm_panel, ui.hud.theme_quick_panel, ui.dialogs.postgame_bar, ui.hud.pause_overlay_panel, ui.hud.chat_cmds_panel]:
		if extra_panel != null:
			UiThemeManagerScript.clear_stale_control_overrides(extra_panel)
			extra_panel.theme = th
			extra_panel.add_theme_stylebox_override("panel", panel_sb)
			ui_theme_provider.apply_to_tree(extra_panel)
			UiThemeManagerScript.wire_button_click_sfx(extra_panel, click_cb)
	if ui.dialogs.menu_corner_top_right != null:
		UiThemeManagerScript.clear_stale_control_overrides(ui.dialogs.menu_corner_top_right)
		ui.dialogs.menu_corner_top_right.theme = th
		UiThemeManagerScript.wire_button_click_sfx(ui.dialogs.menu_corner_top_right, click_cb)
	if ui.dialogs.menu_bot_left != null:
		UiThemeManagerScript.clear_stale_control_overrides(ui.dialogs.menu_bot_left)
		ui.dialogs.menu_bot_left.theme = th
		UiThemeManagerScript.wire_button_click_sfx(ui.dialogs.menu_bot_left, click_cb)
	if ui.dialogs.menu_layer != null:
		ui.dialogs.menu_layer.theme = th
		UiThemeManagerScript.wire_button_click_sfx(ui.dialogs.menu_layer, click_cb)
	if ui.dialogs.loading_layer != null:
		ui.dialogs.loading_layer.theme = th
	if views.top_bar != null:
		UiThemeManagerScript.wire_button_click_sfx(views.top_bar, click_cb)
	if views.bottom_bar != null:
		UiThemeManagerScript.wire_button_click_sfx(views.bottom_bar, click_cb)
	if ui.hud.touch_rail != null:
		ui.hud.touch_rail.theme = th
		UiThemeManagerScript.wire_button_click_sfx(ui.hud.touch_rail, click_cb)
	if ui.hud.touch_confirm_bar != null:
		ui.hud.touch_confirm_bar.theme = th
		UiThemeManagerScript.wire_button_click_sfx(ui.hud.touch_confirm_bar, click_cb)
	for sl in [ui.preferences.settings_music_slider, ui.preferences.settings_sfx_slider, ui.preferences.settings_hud_zoom_slider, ui.preferences.settings_chunk_budget_slider, ui.preferences.settings_edge_scroll_slider]:
		if sl != null:
			sl.set_theme_style(orig, _effective_hud_zoom())
	ui.events.render_update_notes_markdown_requested.emit()


func _wire_1997_button_hover(btn: BaseButton) -> void:
	# Kept as a clean reset helper: 1997 hover now uses uniform absolute-pixel StyleBox expand_margin!
	if btn != null:
		btn.scale = Vector2.ONE


func _wire_1997_hover_tree(node: Node) -> void:
	if node is BaseButton:
		(node as BaseButton).scale = Vector2.ONE
	for ch in node.get_children():
		_wire_1997_hover_tree(ch)


func _apply_sandstone_label_contrast(node: Node, _orig: bool) -> void:
	ui_theme_provider.apply_to_tree(node)


func _apply_modal_zoom(z: float) -> void:
	var vp = views.renderer.get_viewport_rect().size if views.canvas_layer.get_viewport() != null else Vector2(1280.0, 720.0)
	var max_hw := maxf(vp.x * 0.47, 220.0)
	var max_hh := maxf(vp.y * 0.46, 170.0)
	for p in navigation.base_sizes:
		var modal := p as Control
		if modal == null or not is_instance_valid(modal):
			continue
		var base_sz: Vector2 = navigation.base_sizes[p]
		var hw := minf(roundf(base_sz.x * maxf(z, 1.0)), max_hw)
		var hh := minf(roundf(base_sz.y * maxf(z, 1.0)), max_hh)
		modal.offset_left = -hw
		modal.offset_right = hw
		modal.offset_top = -hh
		modal.offset_bottom = hh
	if views.mp_panel != null:
		var mp_hw := minf(roundf(375.0 * maxf(z, 1.0)), max_hw)
		var mp_hh := minf(roundf(315.0 * maxf(z, 1.0)), max_hh)
		views.mp_panel.offset_left = -mp_hw
		views.mp_panel.offset_right = mp_hw
		views.mp_panel.offset_top = -mp_hh
		views.mp_panel.offset_bottom = mp_hh
	for modal in navigation.modals:
		if modal != null and is_instance_valid(modal):
			_scale_modal_titles(modal, z)
	if ui.preferences.resign_confirm_panel != null:
		_scale_modal_titles(ui.preferences.resign_confirm_panel, z)
	if ui.dialogs.mp_title_lbl != null:
		ui.dialogs.mp_title_lbl.add_theme_font_size_override("font_size", int(round(20.0 * z)))
	if ui.dialogs.mp_room_title_lbl != null:
		ui.dialogs.mp_room_title_lbl.add_theme_font_size_override("font_size", int(round(18.0 * z)))
	if ui.dialogs.tech_title_lbl != null:
		ui.dialogs.tech_title_lbl.add_theme_font_size_override("font_size", int(round(22.0 * z)))
	if ui.dialogs.summary_header_lbl != null:
		ui.dialogs.summary_header_lbl.add_theme_font_size_override("font_size", int(round(24.0 * z)))
	if ui.dialogs.summary_sub_lbl != null:
		ui.dialogs.summary_sub_lbl.add_theme_font_size_override("font_size", int(round(16.0 * z)))
	if ui.dialogs.summary_chart != null and ui.dialogs.summary_chart.has_method("set_ui_scale"):
		ui.dialogs.summary_chart.set_ui_scale(z)
	if ui.dialogs.history_chart != null and ui.dialogs.history_chart.has_method("set_ui_scale"):
		ui.dialogs.history_chart.set_ui_scale(z)
	if ui.dialogs.tech_panel != null and ui.dialogs.tech_panel.visible:
		ui.events.refresh_tech_tree_panel_requested.emit()
	if ui.dialogs.summary_panel != null and ui.dialogs.summary_panel.visible:
		ui.events.refresh_summary_panel_requested.emit()


func _scale_modal_titles(node: Node, z: float) -> void:
	if node is Label and node.has_meta("_modal_title"):
		(node as Label).add_theme_font_size_override("font_size", int(round(21.0 * z)))
	for ch in node.get_children():
		_scale_modal_titles(ch, z)


## Automatic resolution / DPI display scale factor relative to Full HD (1920x1080 = 1.0x).
## On 1440p -> ~1.33x, on 4K (3840x2160) -> 2.0x so UI & cursors stay crisp and never microscopic!


func _display_scale_factor() -> float:
	if session.is_touch_ui:
		return 1.0
	var scale_f := 1.0
	if views.canvas_layer.get_viewport() != null:
		var vp = views.canvas_layer.get_viewport().get_visible_rect().size
		if vp.x > 100.0 and vp.y > 100.0:
			scale_f = maxf(scale_f, minf(vp.x / 1920.0, vp.y / 1080.0))
	if scale_f < 1.05:
		var scr := DisplayServer.window_get_current_screen()
		var os_s := DisplayServer.screen_get_scale(scr)
		if os_s > 1.05 and views.canvas_layer.get_viewport() != null:
			# On HiDPI platforms where viewport stays logical, check physical screen height
			var scr_sz := DisplayServer.screen_get_size(scr)
			var vp_h = views.canvas_layer.get_viewport().get_visible_rect().size.y
			if float(scr_sz.y) > vp_h * 1.35:
				scale_f = maxf(scale_f, 1.0)
			else:
				scale_f = maxf(scale_f, os_s)
	return clampf(scale_f, 1.0, 2.5)


func _effective_hud_zoom() -> float:
	var ds := _display_scale_factor()
	return clampf(session.hud_zoom * ds, ui.preferences.HUD_ZOOM_MIN, ui.preferences.HUD_ZOOM_MAX * ds)


func _hud_bar_zoom() -> float:
	var ds := _display_scale_factor()
	var z := _effective_hud_zoom()
	if views.canvas_layer.get_viewport() != null:
		var vp_h = views.canvas_layer.get_viewport().get_visible_rect().size.y
		if vp_h > 100.0:
			# Allow full 200% on 1080p/4K+, while preserving map playability on smaller windows.
			z = minf(z, clampf((vp_h * 0.76) / 232.0, ui.preferences.HUD_ZOOM_MIN, ui.preferences.HUD_ZOOM_MAX * ds))
	return z
