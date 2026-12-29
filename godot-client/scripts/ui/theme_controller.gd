extends RefCounted

const UiThemeManagerScript := preload("res://scripts/ui_theme_manager.gd")
const UiThemeProviderScript := preload("res://scripts/ui_theme_provider.gd")

var app
var ui_theme_provider: UiThemeProviderScript:
	get: return app.ui_theme_provider


func _init(main: Node2D) -> void:
	app = main


var _last_built_theme_zoom: float = -1.0
var _modal_base_sizes: Dictionary = {}


func _sync_theme_everywhere() -> void:
	ui_theme_provider.sync_from(app.theme_loader, app.settings._colorblind_mode)
	var lbl = app.theme_loader.theme_display_label()
	app.theme_btn.text = app.hud._compact_theme_btn_label()
	if app.mobile_hud._mobile_theme_btn != null:
		app.mobile_hud._mobile_theme_btn.text = lbl
	if app.menu_screens._menu_theme_btn != null:
		app.menu_screens._menu_theme_btn.text = app.hud._compact_theme_btn_label()
	if app.menu_screens._menu_intro_btn != null:
		app.menu_screens._menu_intro_btn.visible = app.menu_screens._has_intro_video()
		app.menu_screens._menu_intro_btn.text = "▶ Intro"
	if app.menu_screens._menu_badge_lbl != null:
		var src_hint := ""
		if app.theme_loader.is_original():
			src_hint = " [Extern]" if app.theme_loader.original_assets_is_external else ""
		app.menu_screens._menu_badge_lbl.text = "Paket: %s%s" % [lbl.replace("Theme: ", ""), src_hint]
	if app.settings._settings_byoa_lbl != null:
		if app.theme_loader.has_original_assets:
			app.settings._settings_byoa_lbl.text = "Original-1997-Assets: %s" % app.theme_loader.original_assets_source_label()
			ui_theme_provider.bind_label(app.settings._settings_byoa_lbl, UiThemeProviderScript.ROLE_TEXT_SUCCESS)
		else:
			app.settings._settings_byoa_lbl.text = "Original-1997-Assets nicht installiert — nutze '1997-Assets importieren'."
			ui_theme_provider.bind_label(app.settings._settings_byoa_lbl, UiThemeProviderScript.ROLE_TEXT_WARNING)
	var themes = app.theme_loader.available_themes()
	var idx = themes.find(app.theme_loader.active_theme)
	if app.settings._settings_theme_opt != null and idx >= 0:
		app.settings._settings_theme_opt.selected = idx
	if app.hud._theme_quick_gfx_opt != null and idx >= 0:
		app.hud._theme_quick_gfx_opt.selected = idx
	if app.hud._theme_quick_sfx_opt != null:
		var sidx := 0
		for i in range(app.SFX_MODES.size()):
			if str(app.SFX_MODES[i]["key"]) == app.audio_mgr.sfx_theme:
				sidx = i
				break
		app.hud._theme_quick_sfx_opt.selected = sidx
	if app.settings._settings_sfx_opt != null:
		var sidx2 := 0
		for i in range(app.SFX_MODES.size()):
			if str(app.SFX_MODES[i]["key"]) == app.audio_mgr.sfx_theme:
				sidx2 = i
				break
		app.settings._settings_sfx_opt.selected = sidx2
	if app.hud._theme_quick_music_opt != null:
		var midx := 0
		for i in range(app.MUSIC_MODES.size()):
			if str(app.MUSIC_MODES[i]["key"]) == app.audio_mgr.music_theme:
				midx = i
				break
		app.hud._theme_quick_music_opt.selected = midx
	if app.settings._settings_music_opt != null:
		var midx2 := 0
		for i in range(app.MUSIC_MODES.size()):
			if str(app.MUSIC_MODES[i]["key"]) == app.audio_mgr.music_theme:
				midx2 = i
				break
		app.settings._settings_music_opt.selected = midx2
	if app.settings._settings_pl_1997_btn != null:
		UiThemeManagerScript.set_toggle_state(app.settings._settings_pl_1997_btn, bool(app.audio_mgr.music_playlist_sources.get("original_1997", true)))
	if app.settings._settings_pl_pixel_btn != null:
		UiThemeManagerScript.set_toggle_state(app.settings._settings_pl_pixel_btn, bool(app.audio_mgr.music_playlist_sources.get("pixel_classic", true)))
	if app.settings._settings_pl_0ad_btn != null:
		UiThemeManagerScript.set_toggle_state(app.settings._settings_pl_0ad_btn, bool(app.audio_mgr.music_playlist_sources.get("0ad_ancient", true)))
	if app.settings._settings_pl_shuffle_btn != null:
		UiThemeManagerScript.set_toggle_state(app.settings._settings_pl_shuffle_btn, app.audio_mgr.music_shuffle)
	if app.settings._settings_colorblind_btn != null:
		UiThemeManagerScript.set_toggle_state(app.settings._settings_colorblind_btn, app.settings._colorblind_mode)
	var hud_idx := 0 if app.theme_loader.hud_style == "auto" else (1 if app.theme_loader.hud_style == "original_1997" else 2)
	if app.hud._theme_quick_hud_opt != null:
		app.hud._theme_quick_hud_opt.selected = hud_idx
	if app.settings._settings_hud_opt != null:
		app.settings._settings_hud_opt.selected = hud_idx
	_refresh_track_labels()
	if app.renderer != null:
		app.renderer.colorblind_mode = app.settings._colorblind_mode
		app.renderer.invalidate_chunks()
	if app.minimap != null:
		app.minimap.is_original_theme = app.theme_loader.is_sandstone_hud()
		app.minimap.queue_redraw()
	app.hud._apply_hud_theme_styling()
	_apply_unified_ui_theme()
	app.hud._apply_hud_zoom()
	if is_instance_valid(app.setup_dialog._scenario_editor):
		app.setup_dialog._scenario_editor.set_ui_theme(app.theme_loader.is_sandstone_hud())
	app.controls._apply_custom_cursors()
	app.action_panel._rebuild_action_panel(true)
	app.menu_screens._refresh_menu_backdrops()
	_sync_music_play_icons()
	if app.tech_tree._tech_panel != null and app.tech_tree._tech_panel.visible:
		app.tech_tree._refresh_tech_tree_panel()
	if app.results._summary_panel != null and app.results._summary_panel.visible:
		app.results._refresh_summary_panel()


func _refresh_track_labels() -> void:
	var tlabel = app.audio_mgr.current_track_label()
	if app.hud._theme_quick_track_lbl != null:
		app.hud._theme_quick_track_lbl.text = "♪ " + tlabel
	if app.settings._settings_track_lbl != null:
		app.settings._settings_track_lbl.text = "♪ " + tlabel


func _on_music_pressed() -> void:
	var on = app.audio_mgr.toggle_music()
	_sync_music_play_icons()
	if app.mobile_hud._mobile_music_btn != null:
		app.mobile_hud._mobile_music_btn.text = "Musik: AN ||" if on else "Musik: AUS ▶"
	_refresh_track_labels()


func _sync_music_play_icons() -> void:
	var on = app.audio_mgr.music_enabled
	if app.music_btn != null:
		app.music_btn.text = "♪ || ▾" if on else "♪ ▶ ▾"
		app.music_btn.tooltip_text = ("Linksklick: Musik pausieren" if on else "Linksklick: Musik fortsetzen") + "\nRechtsklick: Grafik-, Audio-, SFX- & HUD-Einstellungen"
	if app.hud._theme_quick_play_btn != null:
		app.hud._theme_quick_play_btn.text = "||" if on else "▶"
	if app.settings._settings_play_btn != null:
		app.settings._settings_play_btn.text = "||" if on else "▶"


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
	ui_theme_provider.sync_from(app.theme_loader, app.settings._colorblind_mode)
	var orig := ui_theme_provider.is_light()
	var eff_z := _effective_hud_zoom()
	_last_built_theme_zoom = eff_z
	var built: Dictionary = UiThemeManagerScript.build_theme(orig, eff_z, app._is_touch_ui, app.theme_loader)
	var th: Theme = built["theme"]
	var panel_sb: StyleBox = built["panel_sb"]
	var inner_sb: StyleBox = built["inner_sb"]

	# Apply theme to HUD bars too so ActionScroll & TopBar get 1997 Sandstone Scrollbars & Tooltips!
	if app.bottom_bar != null:
		app.bottom_bar.theme = th
	if app.top_bar != null:
		app.top_bar.theme = th
	if app.hud._top_btn_bar != null:
		app.hud._top_btn_bar.theme = th
	if app.lobby_ui._mp_slots_frame != null:
		app.lobby_ui._mp_slots_frame.add_theme_stylebox_override("panel", inner_sb)
	if app.assets_importer._assets_import_prog_panel != null:
		app.assets_importer._assets_import_prog_panel.add_theme_stylebox_override("panel", inner_sb)
	if app.results._summary_chart != null and app.results._summary_chart.has_method("set_light_theme"):
		app.results._summary_chart.set_light_theme(orig)
	if app.history._history_chart != null and app.history._history_chart.has_method("set_light_theme"):
		app.history._history_chart.set_light_theme(orig)

	var click_cb := func() -> void: app.audio_mgr.play_sfx("UiClick")
	for modal in app._all_modals:
		if modal != null:
			UiThemeManagerScript.clear_stale_control_overrides(modal)
			modal.theme = th
			modal.add_theme_stylebox_override("panel", panel_sb)
			ui_theme_provider.apply_to_tree(modal)
			UiThemeManagerScript.wire_button_click_sfx(modal, click_cb)
	for extra_panel in [app.settings._resign_confirm_panel, app.hud._theme_quick_panel, app.results._postgame_bar, app.hud._pause_overlay_panel, app.chat_ui._chat_cmds_panel]:
		if extra_panel != null:
			UiThemeManagerScript.clear_stale_control_overrides(extra_panel)
			extra_panel.theme = th
			extra_panel.add_theme_stylebox_override("panel", panel_sb)
			ui_theme_provider.apply_to_tree(extra_panel)
			UiThemeManagerScript.wire_button_click_sfx(extra_panel, click_cb)
	if app.menu_screens._menu_corner_top_right != null:
		UiThemeManagerScript.clear_stale_control_overrides(app.menu_screens._menu_corner_top_right)
		app.menu_screens._menu_corner_top_right.theme = th
		UiThemeManagerScript.wire_button_click_sfx(app.menu_screens._menu_corner_top_right, click_cb)
	if app.menu_screens._menu_bot_left != null:
		UiThemeManagerScript.clear_stale_control_overrides(app.menu_screens._menu_bot_left)
		app.menu_screens._menu_bot_left.theme = th
		UiThemeManagerScript.wire_button_click_sfx(app.menu_screens._menu_bot_left, click_cb)
	if app.menu_screens._menu_layer != null:
		app.menu_screens._menu_layer.theme = th
		UiThemeManagerScript.wire_button_click_sfx(app.menu_screens._menu_layer, click_cb)
	if app.menu_screens._loading_layer != null:
		app.menu_screens._loading_layer.theme = th
	if app.top_bar != null:
		UiThemeManagerScript.wire_button_click_sfx(app.top_bar, click_cb)
	if app.bottom_bar != null:
		UiThemeManagerScript.wire_button_click_sfx(app.bottom_bar, click_cb)
	if app.mobile_hud._touch_rail != null:
		app.mobile_hud._touch_rail.theme = th
		UiThemeManagerScript.wire_button_click_sfx(app.mobile_hud._touch_rail, click_cb)
	if app.mobile_hud._touch_confirm_bar != null:
		app.mobile_hud._touch_confirm_bar.theme = th
		UiThemeManagerScript.wire_button_click_sfx(app.mobile_hud._touch_confirm_bar, click_cb)
	for sl in [app.settings._settings_music_slider, app.settings._settings_sfx_slider, app.settings._settings_hud_zoom_slider, app.settings._settings_chunk_budget_slider, app.settings._settings_edge_scroll_slider]:
		if sl != null:
			sl.set_theme_style(orig, _effective_hud_zoom())
	app.updater._render_update_notes_markdown()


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
	var vp = app.get_viewport_rect().size if app.get_viewport() != null else Vector2(1280.0, 720.0)
	var max_hw := maxf(vp.x * 0.47, 220.0)
	var max_hh := maxf(vp.y * 0.46, 170.0)
	for p in _modal_base_sizes:
		var modal := p as Control
		if modal == null or not is_instance_valid(modal):
			continue
		var base_sz: Vector2 = _modal_base_sizes[p]
		var hw := minf(roundf(base_sz.x * maxf(z, 1.0)), max_hw)
		var hh := minf(roundf(base_sz.y * maxf(z, 1.0)), max_hh)
		modal.offset_left = -hw
		modal.offset_right = hw
		modal.offset_top = -hh
		modal.offset_bottom = hh
	if app.mp_panel != null:
		var mp_hw := minf(roundf(375.0 * maxf(z, 1.0)), max_hw)
		var mp_hh := minf(roundf(315.0 * maxf(z, 1.0)), max_hh)
		app.mp_panel.offset_left = -mp_hw
		app.mp_panel.offset_right = mp_hw
		app.mp_panel.offset_top = -mp_hh
		app.mp_panel.offset_bottom = mp_hh
	for modal in app._all_modals:
		if modal != null and is_instance_valid(modal):
			_scale_modal_titles(modal, z)
	if app.settings._resign_confirm_panel != null:
		_scale_modal_titles(app.settings._resign_confirm_panel, z)
	if app.lobby_ui._mp_title_lbl != null:
		app.lobby_ui._mp_title_lbl.add_theme_font_size_override("font_size", int(round(20.0 * z)))
	if app.lobby_ui._mp_room_title_lbl != null:
		app.lobby_ui._mp_room_title_lbl.add_theme_font_size_override("font_size", int(round(18.0 * z)))
	if app.tech_tree._tech_title_lbl != null:
		app.tech_tree._tech_title_lbl.add_theme_font_size_override("font_size", int(round(22.0 * z)))
	if app.results._summary_header_lbl != null:
		app.results._summary_header_lbl.add_theme_font_size_override("font_size", int(round(24.0 * z)))
	if app.results._summary_sub_lbl != null:
		app.results._summary_sub_lbl.add_theme_font_size_override("font_size", int(round(16.0 * z)))
	if app.results._summary_chart != null and app.results._summary_chart.has_method("set_ui_scale"):
		app.results._summary_chart.set_ui_scale(z)
	if app.history._history_chart != null and app.history._history_chart.has_method("set_ui_scale"):
		app.history._history_chart.set_ui_scale(z)
	if app.tech_tree._tech_panel != null and app.tech_tree._tech_panel.visible:
		app.tech_tree._refresh_tech_tree_panel()
	if app.results._summary_panel != null and app.results._summary_panel.visible:
		app.results._refresh_summary_panel()


func _scale_modal_titles(node: Node, z: float) -> void:
	if node is Label and node.has_meta("_modal_title"):
		(node as Label).add_theme_font_size_override("font_size", int(round(21.0 * z)))
	for ch in node.get_children():
		_scale_modal_titles(ch, z)


## Automatic resolution / DPI display scale factor relative to Full HD (1920x1080 = 1.0x).
## On 1440p -> ~1.33x, on 4K (3840x2160) -> 2.0x so UI & cursors stay crisp and never microscopic!


func _display_scale_factor() -> float:
	if app._is_touch_ui:
		return 1.0
	var scale_f := 1.0
	if app.get_viewport() != null:
		var vp = app.get_viewport().get_visible_rect().size
		if vp.x > 100.0 and vp.y > 100.0:
			scale_f = maxf(scale_f, minf(vp.x / 1920.0, vp.y / 1080.0))
	if scale_f < 1.05:
		var scr := DisplayServer.window_get_current_screen()
		var os_s := DisplayServer.screen_get_scale(scr)
		if os_s > 1.05 and app.get_viewport() != null:
			# On HiDPI platforms where viewport stays logical, check physical screen height
			var scr_sz := DisplayServer.screen_get_size(scr)
			var vp_h = app.get_viewport().get_visible_rect().size.y
			if float(scr_sz.y) > vp_h * 1.35:
				scale_f = maxf(scale_f, 1.0)
			else:
				scale_f = maxf(scale_f, os_s)
	return clampf(scale_f, 1.0, 2.5)


func _effective_hud_zoom() -> float:
	var ds := _display_scale_factor()
	return clampf(app._hud_zoom * ds, app.settings.HUD_ZOOM_MIN, app.settings.HUD_ZOOM_MAX * ds)


func _hud_bar_zoom() -> float:
	var ds := _display_scale_factor()
	var z := _effective_hud_zoom()
	if app.get_viewport() != null:
		var vp_h = app.get_viewport().get_visible_rect().size.y
		if vp_h > 100.0:
			# Allow full 200% on 1080p/4K+, while preserving map playability on smaller windows.
			z = minf(z, clampf((vp_h * 0.76) / 232.0, app.settings.HUD_ZOOM_MIN, app.settings.HUD_ZOOM_MAX * ds))
	return z
