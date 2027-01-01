extends RefCounted

const L10n := preload("res://scripts/ui/l10n.gd")
const UiContext := preload("res://scripts/ui/ui_context.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiNavigation := preload("res://scripts/ui/ui_navigation.gd")

const ClassicSliderScript := preload("res://scripts/classic_slider.gd")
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


var _settings_replay_box: HBoxContainer
var _settings_pl_row: HBoxContainer
var _settings_ingame_box: VBoxContainer
var _settings_sp_box: HBoxContainer
var _settings_mp_box: HBoxContainer
var _settings_postgame_box: HBoxContainer
const HUD_ZOOM_BASE := 1.00
var _video_vsync: bool = true
var _video_max_fps: int = 0
var _settings_zoom_cursor_btn: Button
var _settings_vsync_btn: Button
var _settings_fps_opt: OptionButton
var _settings_water_anim_btn: Button
var _settings_birds_btn: Button
var _settings_shadows_btn: Button
var _settings_fast_slopes_btn: Button
var _settings_title_lbl: Label
var _settings_lang_lbl: Label
var _settings_close_btn: Button
var _keybind_buttons: Dictionary = {}
var _resign_confirm_is_mp: bool = false
const SETTINGS_ENC_PATH := "user://settings.enc"

const KEYBIND_LABELS := {
	"pause": "Spiel pausieren / fortsetzen",
	"menu_settings": "Menü / Einstellungen öffnen",
	"center_base": "Kamera auf Basis zentrieren",
	"idle_villager": "Freien Dorfbewohner oder Fischerboot wählen",
	"tech_tree": "Technologiebaum öffnen",
	"diplomacy": "Diplomatie öffnen",
	"attack_move": "Angriffs-Marsch",
	"patrol": "Patrouille",
	"stop": "Einheiten stoppen",
	"delete": "Einheit / Gebäude entfernen",
	"train_villager": "Dorfbewohner ausbilden",
	"advance_age": "Nächstes Zeitalter",
	"speed_up": "Geschwindigkeit erhöhen",
	"speed_down": "Geschwindigkeit verringern",
	"chat": "Chat öffnen",
	"debug_insights": "Performance-Insights umschalten",
}

func _build_settings_panel() -> void:
	ui.preferences.settings_panel = navigation.make_modal_panel(395.0, 295.0)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 18)
	m.add_theme_constant_override("margin_right", 18)
	m.add_theme_constant_override("margin_top", 14)
	m.add_theme_constant_override("margin_bottom", 14)
	ui.preferences.settings_panel.add_child(m)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	m.add_child(vbox)

	var title := Label.new()
	title.text = L10n.t("settings.title")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.set_meta("_modal_title", true)
	title.add_theme_font_size_override("font_size", int(round(21.0 * session.hud_zoom)))
	ui_theme_provider.bind_label(title, UiThemeProviderScript.ROLE_TEXT_HEADING)
	_settings_title_lbl = title
	vbox.add_child(title)

	ui.preferences.settings_tabs = TabContainer.new()
	ui.preferences.settings_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(ui.preferences.settings_tabs)

	var make_settings_tab := func(tab_title: String) -> VBoxContainer:
		var sc := ScrollContainer.new()
		sc.name = tab_title
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		ui.preferences.settings_tabs.add_child(sc)
		var tm := MarginContainer.new()
		tm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tm.add_theme_constant_override("margin_left", 10)
		tm.add_theme_constant_override("margin_right", 10)
		tm.add_theme_constant_override("margin_top", 8)
		tm.add_theme_constant_override("margin_bottom", 8)
		sc.add_child(tm)
		var tv := VBoxContainer.new()
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.add_theme_constant_override("separation", 7)
		tm.add_child(tv)
		return tv

	# --- TAB 1: Grafik & Leistung ---
	var gfx_v: VBoxContainer = make_settings_tab.call("Grafik & Leistung")
	var gfx_grid := GridContainer.new()
	gfx_grid.columns = 2
	gfx_grid.add_theme_constant_override("h_separation", 12)
	gfx_grid.add_theme_constant_override("v_separation", 7)
	gfx_v.add_child(gfx_grid)

	var t_lbl := Label.new()
	t_lbl.text = "Grafik-Paket:"
	gfx_grid.add_child(t_lbl)
	ui.preferences.settings_theme_opt = OptionButton.new()
	ui.preferences.settings_theme_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for tkey in views.theme_loader.available_themes():
		match tkey:
			ThemeLoader.THEME_ORIGINAL: ui.preferences.settings_theme_opt.add_item("Original AoE (1997)")
			ThemeLoader.THEME_ORIGINAL_HD: ui.preferences.settings_theme_opt.add_item("Original AoE HD (4×)")
			ThemeLoader.THEME_HQ: ui.preferences.settings_theme_opt.add_item("Enhanced HQ (Nano Banana)")
			_: ui.preferences.settings_theme_opt.add_item("Classic Pixel")
	ui.preferences.settings_theme_opt.item_selected.connect(func(idx: int) -> void:
		var list = views.theme_loader.available_themes()
		if idx >= 0 and idx < list.size():
			views.theme_loader.set_theme(list[idx])
			ui.events.sync_theme_everywhere_requested.emit()
			_save_encrypted_settings()
			views.audio_mgr.play_sfx("UiClick")
	)
	gfx_grid.add_child(ui.preferences.settings_theme_opt)

	var hud_lbl := Label.new()
	hud_lbl.text = "HUD-Stil:"
	gfx_grid.add_child(hud_lbl)
	ui.preferences.settings_hud_opt = OptionButton.new()
	ui.preferences.settings_hud_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ui.preferences.settings_hud_opt.add_item("Auto (Original 1997 Kulturkreis)")
	ui.preferences.settings_hud_opt.add_item("Original 1997 (Kulturkreis)")
	ui.preferences.settings_hud_opt.add_item("Modern Dunkel")
	ui.preferences.settings_hud_opt.item_selected.connect(func(idx: int) -> void:
		views.theme_loader.hud_style = "auto" if idx == 0 else ("original_1997" if idx == 1 else "modern_dark")
		ui.events.sync_theme_everywhere_requested.emit()
		_save_encrypted_settings()
	)
	gfx_grid.add_child(ui.preferences.settings_hud_opt)

	var fps_lbl := Label.new()
	fps_lbl.text = "FPS-Limit:"
	gfx_grid.add_child(fps_lbl)
	_settings_fps_opt = OptionButton.new()
	_settings_fps_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for fp_item in [[0, "Unbegrenzt"], [120, "120 FPS"], [60, "60 FPS"], [30, "30 FPS (Stromsparen)"]]:
		_settings_fps_opt.add_item(str(fp_item[1]), int(fp_item[0]))
	_settings_fps_opt.item_selected.connect(func(idx: int) -> void:
		_video_max_fps = _settings_fps_opt.get_item_id(idx)
		_apply_video_settings()
		_save_encrypted_settings()
	)
	gfx_grid.add_child(_settings_fps_opt)

	_settings_vsync_btn = UiThemeManagerScript.create_toggle_button("V-Sync (Vertikale Synchronisation)", _video_vsync, func(on: bool) -> void:
		_video_vsync = on
		_apply_video_settings()
		_save_encrypted_settings()
	)
	gfx_v.add_child(_settings_vsync_btn)

	_settings_water_anim_btn = UiThemeManagerScript.create_toggle_button("Animiertes Wasser & Wellen", views.renderer.video_water_anim if views.renderer != null else true, func(on: bool) -> void:
		if views.renderer != null:
			views.renderer.video_water_anim = on
		_save_encrypted_settings()
	)
	gfx_v.add_child(_settings_water_anim_btn)

	_settings_birds_btn = UiThemeManagerScript.create_toggle_button("Fliegende Adler / Himmels-Deko", views.renderer.video_soaring_birds if views.renderer != null else true, func(on: bool) -> void:
		if views.renderer != null:
			views.renderer.video_soaring_birds = on
		_save_encrypted_settings()
	)
	gfx_v.add_child(_settings_birds_btn)

	_settings_shadows_btn = UiThemeManagerScript.create_toggle_button("Einheiten- & Projektil-Schatten", views.renderer.video_show_shadows if views.renderer != null else true, func(on: bool) -> void:
		if views.renderer != null:
			views.renderer.video_show_shadows = on
		_save_encrypted_settings()
	)
	gfx_v.add_child(_settings_shadows_btn)

	_settings_fast_slopes_btn = UiThemeManagerScript.create_toggle_button(
		"Schnelles Hügel-/Nebel-Rendering (Performance-Modus)",
		views.renderer.video_fast_slopes if views.renderer != null else false,
		func(on: bool) -> void:
			if views.renderer != null:
				views.renderer.video_fast_slopes = on
				views.renderer.invalidate_chunks()
			_save_encrypted_settings(),
		"Deutlich schnelleres Chunk-Baken auf riesigen Hügelkarten wie 'Am Scheideweg'"
	)
	gfx_v.add_child(_settings_fast_slopes_btn)

	ui.preferences.settings_chunk_budget_slider = ClassicSliderScript.new()
	ui.preferences.settings_chunk_budget_slider.min_value = 1.0
	ui.preferences.settings_chunk_budget_slider.max_value = 6.0
	ui.preferences.settings_chunk_budget_slider.step = 1.0
	ui.preferences.settings_chunk_budget_slider.label_prefix = "Karten-Chunks pro Frame"
	ui.preferences.settings_chunk_budget_slider.value_formatter = func(v: float) -> String: return "%d" % int(round(v))
	ui.preferences.settings_chunk_budget_slider.set_value_no_signal(float(views.renderer.video_chunk_budget if views.renderer != null else 2))
	ui.preferences.settings_chunk_budget_slider.drag_ended.connect(func(v: float) -> void:
		if views.renderer != null:
			views.renderer.video_chunk_budget = clampi(int(round(v)), 1, 6)
		_save_encrypted_settings()
	)
	gfx_v.add_child(ui.preferences.settings_chunk_budget_slider)

	ui.preferences.settings_debug_btn = UiThemeManagerScript.create_toggle_button("Performance- & Debug-Insights", ui.hud.debug_overlay_visible, func(on: bool) -> void:
		ui.events.set_debug_overlay_requested.emit(on)
		_save_encrypted_settings()
	)
	gfx_v.add_child(ui.preferences.settings_debug_btn)

	# --- TAB 2: HUD & Oberfläche ---
	var hud_v: VBoxContainer = make_settings_tab.call("HUD & Oberfläche")

	var lang_grid := GridContainer.new()
	lang_grid.columns = 2
	lang_grid.add_theme_constant_override("h_separation", 12)
	lang_grid.add_theme_constant_override("v_separation", 7)
	hud_v.add_child(lang_grid)

	_settings_lang_lbl = Label.new()
	_settings_lang_lbl.text = L10n.t("settings.language")
	lang_grid.add_child(_settings_lang_lbl)

	ui.preferences.settings_language_opt = OptionButton.new()
	ui.preferences.settings_language_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ui.preferences.settings_language_opt.add_item(L10n.t("settings.lang_de"), 0)
	ui.preferences.settings_language_opt.add_item(L10n.t("settings.lang_en"), 1)
	ui.preferences.settings_language_opt.selected = 1 if L10n.is_english() else 0
	ui.preferences.settings_language_opt.item_selected.connect(func(idx: int) -> void:
		var new_loc := "en" if idx == 1 else "de"
		ui.preferences.language = new_loc
		L10n.set_locale(new_loc)
		_save_encrypted_settings()
		ui.events.locale_changed_requested.emit()
		ui.events.toast_requested.emit(L10n.t("settings.lang_switched"))
		views.audio_mgr.play_sfx("UiClick")
	)
	lang_grid.add_child(ui.preferences.settings_language_opt)

	# HUD-Zoom slider: 60%..200% in exact 5% steps (0.60..2.00, step 0.05 around 1.00 = 100%)!
	ui.preferences.settings_hud_zoom_slider = ClassicSliderScript.new()
	ui.preferences.settings_hud_zoom_slider.min_value = ui.preferences.HUD_ZOOM_MIN
	ui.preferences.settings_hud_zoom_slider.max_value = ui.preferences.HUD_ZOOM_MAX
	ui.preferences.settings_hud_zoom_slider.step = 0.05
	ui.preferences.settings_hud_zoom_slider.label_prefix = "HUD- & Cursor-Zoom"
	ui.preferences.settings_hud_zoom_slider.value_formatter = func(v: float) -> String:
		var pct := int(round((v / HUD_ZOOM_BASE) * 100.0))
		var ds = ui.layout.display_scale_factor()
		if ds > 1.05:
			return "%d%% (Auto ×%.2f)" % [pct, ds]
		return "%d%%" % pct
	ui.preferences.settings_hud_zoom_slider.set_value_no_signal(session.hud_zoom)
	ui.preferences.settings_hud_zoom_slider.drag_ended.connect(func(v: float) -> void:
		session.hud_zoom = clampf(v, ui.preferences.HUD_ZOOM_MIN, ui.preferences.HUD_ZOOM_MAX)
		ui.events.apply_unified_ui_theme_requested.emit()
		ui.events.apply_hud_zoom_requested.emit()
		ui.events.rebuild_action_panel_requested.emit(true)
		_save_encrypted_settings()
	)
	hud_v.add_child(ui.preferences.settings_hud_zoom_slider)

	ui.preferences.settings_colorblind_btn = UiThemeManagerScript.create_toggle_button(
		"Rot-Grün-Schwäche-Modus",
		ui.preferences.colorblind_mode,
		func(on: bool) -> void:
			ui.preferences.colorblind_mode = on
			ui.events.sync_theme_everywhere_requested.emit()
			_save_encrypted_settings(),
		"Ersetzt Rot/Grün-Markierungen (z.B. fehlende Rohstoffe, HP-Balken, Baugeist) durch kontrastreiches Blau/Orange"
	)
	hud_v.add_child(ui.preferences.settings_colorblind_btn)

	var byoa_row := HBoxContainer.new()
	byoa_row.add_theme_constant_override("separation", 8)
	hud_v.add_child(byoa_row)

	var byoa_lbl := Label.new()
	byoa_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	byoa_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if views.theme_loader.has_original_assets:
		byoa_lbl.text = "Original-1997-Assets: %s" % views.theme_loader.original_assets_source_label()
		ui_theme_provider.bind_label(byoa_lbl, UiThemeProviderScript.ROLE_TEXT_SUCCESS)
	else:
		byoa_lbl.text = "Original-1997-Assets nicht gefunden. Importiere das .zip-Paket."
		ui_theme_provider.bind_label(byoa_lbl, UiThemeProviderScript.ROLE_TEXT_WARNING)
	ui.preferences.settings_byoa_lbl = byoa_lbl
	byoa_row.add_child(byoa_lbl)

	var byoa_btn := Button.new()
	byoa_btn.text = "Import"
	byoa_btn.tooltip_text = "Original 1997 Asset-Pack (.zip) importieren"
	byoa_btn.pressed.connect(func() -> void: ui.events.open_assets_import_panel_requested.emit())
	byoa_row.add_child(byoa_btn)

	# --- TAB 3: Steuerung & Kamera ---
	var ctrl_v: VBoxContainer = make_settings_tab.call("Steuerung & Kamera")

	ui.preferences.settings_edge_scroll_slider = ClassicSliderScript.new()
	ui.preferences.settings_edge_scroll_slider.min_value = 0.0
	ui.preferences.settings_edge_scroll_slider.max_value = 1600.0
	ui.preferences.settings_edge_scroll_slider.step = 80.0
	ui.preferences.settings_edge_scroll_slider.label_prefix = "Kartenrand-Scrolltempo"
	ui.preferences.settings_edge_scroll_slider.value_formatter = func(v: float) -> String: return "AUS" if v < 10.0 else "%d px/s" % int(round(v))
	ui.preferences.settings_edge_scroll_slider.set_value_no_signal(views.camera.edge_scroll_speed if views.camera != null else 720.0)
	ui.preferences.settings_edge_scroll_slider.drag_ended.connect(func(v: float) -> void:
		if views.camera != null:
			views.camera.edge_scroll_speed = v
		_save_encrypted_settings()
	)
	ctrl_v.add_child(ui.preferences.settings_edge_scroll_slider)

	_settings_zoom_cursor_btn = UiThemeManagerScript.create_toggle_button(
		"Zoom auf Mauszeiger als Mittelpunkt",
		views.camera.zoom_to_cursor if views.camera != null else false,
		func(on: bool) -> void:
			if views.camera != null:
				views.camera.zoom_to_cursor = on
			_save_encrypted_settings(),
		"Zoomt mit dem Mausrad direkt auf die Position unter dem Mauszeiger statt zur Bildschirmmitte"
	)
	ctrl_v.add_child(_settings_zoom_cursor_btn)

	ui.preferences.settings_autofarm_btn = UiThemeManagerScript.create_toggle_button("Weizenfelder automatisch neu aussäen", ui.preferences.settings_autofarm_on, func(on: bool) -> void:
		ui.preferences.settings_autofarm_on = on
		if session.bridge.has_active_world():
			session.bridge.issue_set_auto_reseed_farms(ui.preferences.settings_autofarm_on)
		_save_encrypted_settings()
	)
	ctrl_v.add_child(ui.preferences.settings_autofarm_btn)

	# --- TAB 4: Audio ---
	var aud_v: VBoxContainer = make_settings_tab.call("Audio")

	ui.preferences.settings_music_slider = ClassicSliderScript.new()
	ui.preferences.settings_music_slider.min_value = 0.0
	ui.preferences.settings_music_slider.max_value = 1.0
	ui.preferences.settings_music_slider.step = 0.05
	ui.preferences.settings_music_slider.label_prefix = "Musik-Lautstärke"
	ui.preferences.settings_music_slider.value_formatter = func(v: float) -> String: return "AUS" if v <= 0.01 else "%d%%" % int(round(v * 100.0))
	ui.preferences.settings_music_slider.set_value_no_signal(views.audio_mgr.music_volume_linear)
	ui.preferences.settings_music_slider.value_changed.connect(func(v: float) -> void:
		views.audio_mgr.set_music_volume_linear(v)
	)
	ui.preferences.settings_music_slider.drag_ended.connect(func(v: float) -> void:
		views.audio_mgr.set_music_volume_linear(v)
		_save_encrypted_settings()
	)
	aud_v.add_child(ui.preferences.settings_music_slider)

	ui.preferences.settings_sfx_slider = ClassicSliderScript.new()
	ui.preferences.settings_sfx_slider.min_value = 0.0
	ui.preferences.settings_sfx_slider.max_value = 1.0
	ui.preferences.settings_sfx_slider.step = 0.05
	ui.preferences.settings_sfx_slider.label_prefix = "Soundeffekte"
	ui.preferences.settings_sfx_slider.value_formatter = func(v: float) -> String: return "AUS" if v <= 0.01 else "%d%%" % int(round(v * 100.0))
	ui.preferences.settings_sfx_slider.set_value_no_signal(views.audio_mgr.sfx_volume_linear)
	ui.preferences.settings_sfx_slider.value_changed.connect(func(v: float) -> void:
		views.audio_mgr.set_sfx_volume_linear(v)
	)
	ui.preferences.settings_sfx_slider.drag_ended.connect(func(v: float) -> void:
		views.audio_mgr.set_sfx_volume_linear(v)
		_save_encrypted_settings()
	)
	aud_v.add_child(ui.preferences.settings_sfx_slider)

	var aud_grid := GridContainer.new()
	aud_grid.columns = 2
	aud_grid.add_theme_constant_override("h_separation", 12)
	aud_grid.add_theme_constant_override("v_separation", 7)
	aud_v.add_child(aud_grid)

	var sfx_lbl := Label.new()
	sfx_lbl.text = "SFX-Stil:"
	aud_grid.add_child(sfx_lbl)
	ui.preferences.settings_sfx_opt = OptionButton.new()
	ui.preferences.settings_sfx_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for sm in GameSession.SFX_MODES:
		ui.preferences.settings_sfx_opt.add_item(str(sm["label"]))
	ui.preferences.settings_sfx_opt.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < GameSession.SFX_MODES.size():
			views.audio_mgr.set_sfx_theme(str(GameSession.SFX_MODES[idx]["key"]))
			ui.events.sync_theme_everywhere_requested.emit()
			_save_encrypted_settings()
	)
	aud_grid.add_child(ui.preferences.settings_sfx_opt)

	var mus_lbl := Label.new()
	mus_lbl.text = "Musik-Quelle / Modus:"
	aud_grid.add_child(mus_lbl)
	ui.preferences.settings_music_opt = OptionButton.new()
	ui.preferences.settings_music_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for mm in GameSession.MUSIC_MODES:
		ui.preferences.settings_music_opt.add_item(str(mm["label"]))
	ui.preferences.settings_music_opt.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < GameSession.MUSIC_MODES.size():
			views.audio_mgr.set_music_theme(str(GameSession.MUSIC_MODES[idx]["key"]))
			ui.events.sync_theme_everywhere_requested.emit()
			_save_encrypted_settings()
	)
	aud_grid.add_child(ui.preferences.settings_music_opt)

	_settings_pl_row = HBoxContainer.new()
	_settings_pl_row.add_theme_constant_override("separation", 6)
	aud_v.add_child(_settings_pl_row)
	ui.preferences.settings_pl_1997_btn = UiThemeManagerScript.create_toggle_button("1997", bool(views.audio_mgr.music_playlist_sources.get("original_1997", true)), func(on: bool) -> void:
		var s = views.audio_mgr.music_playlist_sources.duplicate()
		s["original_1997"] = on
		views.audio_mgr.set_music_theme("playlist")
		views.audio_mgr.set_playlist_sources(s, views.audio_mgr.music_shuffle)
		ui.events.sync_theme_everywhere_requested.emit()
		_save_encrypted_settings()
	)
	ui.preferences.settings_pl_1997_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_pl_row.add_child(ui.preferences.settings_pl_1997_btn)
	ui.preferences.settings_pl_pixel_btn = UiThemeManagerScript.create_toggle_button("Pixel", bool(views.audio_mgr.music_playlist_sources.get("pixel_classic", true)), func(on: bool) -> void:
		var s = views.audio_mgr.music_playlist_sources.duplicate()
		s["pixel_classic"] = on
		views.audio_mgr.set_music_theme("playlist")
		views.audio_mgr.set_playlist_sources(s, views.audio_mgr.music_shuffle)
		ui.events.sync_theme_everywhere_requested.emit()
		_save_encrypted_settings()
	)
	ui.preferences.settings_pl_pixel_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_pl_row.add_child(ui.preferences.settings_pl_pixel_btn)
	ui.preferences.settings_pl_0ad_btn = UiThemeManagerScript.create_toggle_button("0 A.D.", bool(views.audio_mgr.music_playlist_sources.get("0ad_ancient", true)), func(on: bool) -> void:
		var s = views.audio_mgr.music_playlist_sources.duplicate()
		s["0ad_ancient"] = on
		views.audio_mgr.set_music_theme("playlist")
		views.audio_mgr.set_playlist_sources(s, views.audio_mgr.music_shuffle)
		ui.events.sync_theme_everywhere_requested.emit()
		_save_encrypted_settings()
	)
	ui.preferences.settings_pl_0ad_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_pl_row.add_child(ui.preferences.settings_pl_0ad_btn)
	ui.preferences.settings_pl_shuffle_btn = UiThemeManagerScript.create_toggle_button("Zufall", views.audio_mgr.music_shuffle, func(on: bool) -> void:
		views.audio_mgr.set_music_shuffle(on)
		ui.events.sync_theme_everywhere_requested.emit()
		_save_encrypted_settings()
	)
	ui.preferences.settings_pl_shuffle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_pl_row.add_child(ui.preferences.settings_pl_shuffle_btn)

	var trk_row := HBoxContainer.new()
	trk_row.add_theme_constant_override("separation", 6)
	aud_v.add_child(trk_row)
	ui.preferences.settings_track_lbl = Label.new()
	ui.preferences.settings_track_lbl.text = "♪ -"
	ui.preferences.settings_track_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ui.preferences.settings_track_lbl.clip_text = true
	ui.preferences.settings_track_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	trk_row.add_child(ui.preferences.settings_track_lbl)
	var prev_b := Button.new()
	prev_b.text = "⏮"
	prev_b.pressed.connect(func() -> void:
		views.audio_mgr.prev_music_track()
		ui.events.refresh_track_labels_requested.emit()
	)
	trk_row.add_child(prev_b)
	var play_b := Button.new()
	play_b.text = "||" if views.audio_mgr.music_enabled else "▶"
	play_b.pressed.connect(ui.events.music_toggle_requested.emit)
	ui.preferences.settings_play_btn = play_b
	trk_row.add_child(play_b)
	var next_b := Button.new()
	next_b.text = "⏭ Weiter"
	next_b.pressed.connect(func() -> void:
		views.audio_mgr.next_music_track()
		ui.events.refresh_track_labels_requested.emit()
	)
	trk_row.add_child(next_b)

	# --- TAB 5: Tastenbelegung (Keybindings!) ---
	var kb_scroll := ScrollContainer.new()
	kb_scroll.name = "Tastenbelegung"
	kb_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ui.preferences.settings_tabs.add_child(kb_scroll)

	var kb_m := MarginContainer.new()
	kb_m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kb_m.add_theme_constant_override("margin_left", 10)
	kb_m.add_theme_constant_override("margin_right", 10)
	kb_m.add_theme_constant_override("margin_top", 8)
	kb_m.add_theme_constant_override("margin_bottom", 8)
	kb_scroll.add_child(kb_m)

	var kb_v := VBoxContainer.new()
	kb_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kb_v.add_theme_constant_override("separation", 6)
	kb_m.add_child(kb_v)

	var kb_hint := Label.new()
	kb_hint.text = "Klicke auf eine Taste und drücke danach die gewünschte neue Taste (ESC bricht ab)."
	kb_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	kb_v.add_child(kb_hint)

	var kb_grid := GridContainer.new()
	kb_grid.columns = 2
	kb_grid.add_theme_constant_override("h_separation", 12)
	kb_grid.add_theme_constant_override("v_separation", 5)
	kb_v.add_child(kb_grid)

	_keybind_buttons.clear()
	for act_key in KEYBIND_LABELS:
		var albl := Label.new()
		albl.text = str(KEYBIND_LABELS[act_key])
		albl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		kb_grid.add_child(albl)

		var kbtn := Button.new()
		kbtn.custom_minimum_size = Vector2(130, 30)
		var captured_act: String = act_key
		kbtn.pressed.connect(func() -> void:
			ui.preferences.rebinding_action = captured_act
			_refresh_keybind_buttons()
		)
		_keybind_buttons[act_key] = kbtn
		kb_grid.add_child(kbtn)
	_refresh_keybind_buttons()

	var kb_reset := Button.new()
	kb_reset.text = "Standard-Tasten wiederherstellen"
	kb_reset.pressed.connect(func() -> void:
		ui.preferences.rebinding_action = ""
		_reset_keybindings_to_defaults()
		_refresh_keybind_buttons()
		_save_encrypted_settings()
		views.audio_mgr.play_sfx("UiClick")
	)
	kb_v.add_child(kb_reset)

	# --- TAB 3: Updates (GitHub Release Checker & Updater!) ---
	var upd_m := MarginContainer.new()
	upd_m.name = "Updates"
	upd_m.add_theme_constant_override("margin_left", 10)
	upd_m.add_theme_constant_override("margin_right", 10)
	upd_m.add_theme_constant_override("margin_top", 10)
	upd_m.add_theme_constant_override("margin_bottom", 10)
	ui.preferences.settings_tabs.add_child(upd_m)

	var upd_v := VBoxContainer.new()
	upd_v.add_theme_constant_override("separation", 8)
	upd_m.add_child(upd_v)

	var ver_lbl := Label.new()
	ver_lbl.text = "Installierte Version: v%s  (GitHub: %s)" % [session.app_version(), ui.preferences.GITHUB_REPO]
	upd_v.add_child(ver_lbl)

	ui.preferences.update_status_lbl = Label.new()
	ui.preferences.update_status_lbl.text = "Bereit zum Prüfen auf neue Releases auf GitHub."
	ui.preferences.update_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	upd_v.add_child(ui.preferences.update_status_lbl)

	ui.preferences.update_progress = ProgressBar.new()
	ui.preferences.update_progress.min_value = 0.0
	ui.preferences.update_progress.max_value = 100.0
	ui.preferences.update_progress.value = 0.0
	ui.preferences.update_progress.visible = false
	ui.preferences.update_progress.custom_minimum_size = Vector2(0, 18)
	upd_v.add_child(ui.preferences.update_progress)

	ui.preferences.update_notes_rtl = RichTextLabel.new()
	ui.preferences.update_notes_rtl.bbcode_enabled = true
	ui.preferences.update_notes_rtl.selection_enabled = true
	ui.preferences.update_notes_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ui.preferences.update_notes_rtl.meta_clicked.connect(func(meta) -> void: OS.shell_open(str(meta)))
	ui.preferences.last_release_markdown = "Klicke auf **Nach Updates suchen**, um die neueste Version und Release-Notizen von GitHub abzurufen."
	ui.events.render_update_notes_markdown_requested.emit()
	upd_v.add_child(ui.preferences.update_notes_rtl)

	var upd_row := HBoxContainer.new()
	upd_row.add_theme_constant_override("separation", 8)
	upd_v.add_child(upd_row)

	ui.preferences.update_check_btn = Button.new()
	ui.preferences.update_check_btn.text = "Nach Updates suchen"
	ui.preferences.update_check_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ui.preferences.update_check_btn.pressed.connect(func() -> void: ui.events.check_for_github_updates_requested.emit(false))
	upd_row.add_child(ui.preferences.update_check_btn)

	ui.preferences.update_dl_btn = Button.new()
	ui.preferences.update_dl_btn.text = "⬇ Update herunterladen"
	ui.preferences.update_dl_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ui.preferences.update_dl_btn.visible = false
	ui.preferences.update_dl_btn.pressed.connect(func() -> void: ui.events.start_github_update_download_requested.emit())
	upd_row.add_child(ui.preferences.update_dl_btn)

	var update_open_btn := Button.new()
	update_open_btn.text = "GitHub öffnen"
	update_open_btn.pressed.connect(func() -> void:
		var u = ui.preferences.latest_release_url if not ui.preferences.latest_release_url.is_empty() else ("https://github.com/%s/releases" % ui.preferences.GITHUB_REPO)
		OS.shell_open(u)
	)
	upd_row.add_child(update_open_btn)

	# --- Clean, Uncluttered In-Game Actions Bar (NO Load, NO Hauptmenü, Resign with Confirmation!) ---
	_settings_ingame_box = VBoxContainer.new()
	_settings_ingame_box.add_theme_constant_override("separation", 6)
	vbox.add_child(_settings_ingame_box)

	# Singleplayer in-game actions: ONLY Speichern, Neues Gefecht, Aufgeben (mit Bestätigung!)
	_settings_sp_box = HBoxContainer.new()
	_settings_sp_box.add_theme_constant_override("separation", 8)
	_settings_ingame_box.add_child(_settings_sp_box)
	var sp_save_b := Button.new()
	sp_save_b.text = "Speichern"
	sp_save_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp_save_b.pressed.connect(func() -> void: ui.events.open_save_load_panel_requested.emit(true))
	_settings_sp_box.add_child(sp_save_b)
	var sp_new_b := Button.new()
	sp_new_b.text = "Neues Gefecht"
	sp_new_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp_new_b.pressed.connect(func() -> void:
		navigation.close_requested.emit()
		ui.dialogs.setup_panel.visible = true
		navigation.backdrop_requested.emit()
	)
	_settings_sp_box.add_child(sp_new_b)
	var sp_res_b := Button.new()
	sp_res_b.text = "Aufgeben"
	sp_res_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp_res_b.pressed.connect(func() -> void: _open_resign_confirm_panel(false))
	_settings_sp_box.add_child(sp_res_b)

	# Multiplayer in-game actions
	_settings_mp_box = HBoxContainer.new()
	_settings_mp_box.add_theme_constant_override("separation", 8)
	_settings_ingame_box.add_child(_settings_mp_box)
	var mp_lob_b := Button.new()
	mp_lob_b.text = "Zurück zur Lobby"
	mp_lob_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mp_lob_b.pressed.connect(func() -> void:
		navigation.close_requested.emit()
		session.bridge.return_to_lobby()
		navigation.screen_requested.emit(GameSession.AppScreen.MAIN_MENU)
		views.mp_panel.visible = true
		ui.events.refresh_mp_view_visibility_requested.emit()
		navigation.backdrop_requested.emit()
	)
	_settings_mp_box.add_child(mp_lob_b)
	var mp_res_b := Button.new()
	mp_res_b.text = "Aufgeben"
	mp_res_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mp_res_b.pressed.connect(func() -> void: _open_resign_confirm_panel(true))
	_settings_mp_box.add_child(mp_res_b)
	var mp_leave_b := Button.new()
	mp_leave_b.text = "Match verlassen"
	mp_leave_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mp_leave_b.pressed.connect(func() -> void:
		navigation.close_requested.emit()
		session.bridge.leave_lobby()
		ui.dialogs.mp_in_lobby = false
		navigation.screen_requested.emit(GameSession.AppScreen.MAIN_MENU)
		views.mp_panel.visible = true
		ui.events.refresh_mp_view_visibility_requested.emit()
		navigation.backdrop_requested.emit()
	)
	_settings_mp_box.add_child(mp_leave_b)

	# Post-game in-game actions (after victory/defeat/resign — clean exit without needing a second Resign!)
	_settings_postgame_box = HBoxContainer.new()
	_settings_postgame_box.add_theme_constant_override("separation", 8)
	_settings_ingame_box.add_child(_settings_postgame_box)

	# Replay-only in-game actions (NO Resign, NO Setup, NO Save, NO Replay-of-Replay!)
	_settings_replay_box = HBoxContainer.new()
	_settings_replay_box.add_theme_constant_override("separation", 8)
	_settings_replay_box.visible = false
	_settings_ingame_box.add_child(_settings_replay_box)
	var rep_exit_b := Button.new()
	rep_exit_b.text = "⏹ Replay beenden (Hauptmenü)"
	rep_exit_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rep_exit_b.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		navigation.close_requested.emit()
		session.bridge.stop_replay_mode()
		if ui.dialogs.replay_bar_panel != null:
			ui.dialogs.replay_bar_panel.visible = false
		navigation.screen_requested.emit(GameSession.AppScreen.MAIN_MENU)
	)
	_settings_replay_box.add_child(rep_exit_b)
	var pg_stats_b := Button.new()
	pg_stats_b.text = "Statistik anzeigen"
	pg_stats_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pg_stats_b.pressed.connect(func() -> void: ui.events.open_summary_panel_requested.emit())
	_settings_postgame_box.add_child(pg_stats_b)
	var pg_new_b := Button.new()
	pg_new_b.text = "Neues Gefecht"
	pg_new_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pg_new_b.pressed.connect(func() -> void:
		navigation.close_requested.emit()
		ui.dialogs.setup_panel.visible = true
		navigation.backdrop_requested.emit()
	)
	_settings_postgame_box.add_child(pg_new_b)
	var pg_menu_b := Button.new()
	pg_menu_b.text = "Hauptmenü"
	pg_menu_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pg_menu_b.pressed.connect(func() -> void:
		navigation.close_requested.emit()
		if session.bridge.is_multiplayer_active():
			session.bridge.return_to_lobby()
		navigation.screen_requested.emit(GameSession.AppScreen.MAIN_MENU)
	)
	_settings_postgame_box.add_child(pg_menu_b)

	var bottom_row := HBoxContainer.new()
	bottom_row.add_theme_constant_override("separation", 8)
	vbox.add_child(bottom_row)

	var close := Button.new()
	close.text = L10n.t("settings.close")
	close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_close_btn = close
	close.pressed.connect(func() -> void:
		ui.preferences.rebinding_action = ""
		_refresh_keybind_buttons()
		ui.preferences.settings_panel.visible = false
		navigation.backdrop_requested.emit()
	)
	bottom_row.add_child(close)

	_build_resign_confirm_panel()
	ui.events.setup_github_updater_nodes_requested.emit()
	ui.events.sync_theme_everywhere_requested.emit()
	# Quietly check GitHub once after startup for available updates
	if session.screenshot_path.is_empty():
		ui.events.check_for_github_updates_requested.emit(true)


func _build_resign_confirm_panel() -> void:
	ui.preferences.resign_confirm_panel = navigation.make_modal_panel(215.0, 95.0)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 18)
	m.add_theme_constant_override("margin_right", 18)
	m.add_theme_constant_override("margin_top", 16)
	m.add_theme_constant_override("margin_bottom", 16)
	ui.preferences.resign_confirm_panel.add_child(m)

	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 12)
	m.add_child(v)

	var hdr := Label.new()
	hdr.text = "Wirklich aufgeben?"
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr.set_meta("_modal_title", true)
	hdr.add_theme_font_size_override("font_size", int(round(20.0 * session.hud_zoom)))
	ui_theme_provider.bind_label(hdr, UiThemeProviderScript.ROLE_TEXT_HEADING)
	v.add_child(hdr)

	var msg := Label.new()
	msg.text = "Dein aktuelles Gefecht wird sofort als Niederlage beendet."
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(msg)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)

	var yes_btn := Button.new()
	yes_btn.text = "Ja, aufgeben"
	yes_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	yes_btn.pressed.connect(func() -> void:
		ui.preferences.resign_confirm_panel.visible = false
		if session.bridge.has_active_world():
			session.bridge.issue_resign()
			if not _resign_confirm_is_mp:
				session.bridge.step_local_sandbox()
				session.fetch_snapshot()
			ui.dialogs.summary_shown_for_match = true
			ui.events.open_summary_panel_requested.emit()
		navigation.backdrop_requested.emit()
	)
	row.add_child(yes_btn)

	var no_btn := Button.new()
	no_btn.text = "Abbrechen"
	no_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	no_btn.pressed.connect(func() -> void:
		ui.preferences.resign_confirm_panel.visible = false
		navigation.backdrop_requested.emit()
	)
	row.add_child(no_btn)


func _open_resign_confirm_panel(is_mp: bool) -> void:
	if ui.preferences.resign_confirm_panel == null or session.bridge.is_replay_active():
		return
	_resign_confirm_is_mp = is_mp
	navigation.close_requested.emit()
	ui.preferences.resign_confirm_panel.visible = true
	navigation.backdrop_requested.emit()


func _on_settings_pressed() -> void:
	if ui.preferences.settings_panel == null:
		return
	var opening := not ui.preferences.settings_panel.visible
	ui.preferences.rebinding_action = ""
	_refresh_keybind_buttons()
	navigation.close_requested.emit()
	if _settings_ingame_box != null:
		var in_game = (session.app_screen == GameSession.AppScreen.IN_GAME)
		var in_replay = in_game and session.bridge.is_replay_active()
		var ended = in_game and not in_replay and session.is_match_ended()
		_settings_ingame_box.visible = in_game
		if _settings_sp_box != null:
			_settings_sp_box.visible = in_game and not in_replay and not ended and not session.bridge.is_multiplayer_active()
		if _settings_mp_box != null:
			_settings_mp_box.visible = in_game and not in_replay and not ended and session.bridge.is_multiplayer_active()
		if _settings_postgame_box != null:
			_settings_postgame_box.visible = ended
		if _settings_replay_box != null:
			_settings_replay_box.visible = in_replay
	ui.events.refresh_track_labels_requested.emit()
	ui.preferences.settings_panel.visible = opening
	if opening and session.app_screen == GameSession.AppScreen.IN_GAME and not session.bridge.is_multiplayer_active() and not session.bridge.is_replay_active() and not session.is_match_ended():
		if not session.paused:
			session.paused = true
			session.paused_by_menu = true
			ui.events.sync_pause_ui_requested.emit()
	navigation.backdrop_requested.emit()


func _on_autofarm_toggled() -> void:
	var me = session.local_player_dict()
	var cur := bool(me.get("auto_reseed_farms", ui.preferences.settings_autofarm_on))
	ui.preferences.settings_autofarm_on = not cur
	if session.bridge.has_active_world():
		session.bridge.issue_set_auto_reseed_farms(ui.preferences.settings_autofarm_on)
	_save_encrypted_settings()
	views.audio_mgr.play_sfx("UiClick")


func _load_encrypted_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_ENC_PATH):
		return
	var f := FileAccess.open_encrypted_with_pass(SETTINGS_ENC_PATH, FileAccess.READ, GameSession.ENC_KEY)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if not (parsed is Dictionary):
		return
	if parsed.has("theme") and str(parsed["theme"]) in views.theme_loader.available_themes():
		views.theme_loader.set_theme(str(parsed["theme"]))
	if parsed.has("sfx_theme"):
		views.audio_mgr.set_sfx_theme(str(parsed["sfx_theme"]))
	if parsed.has("music_playlist_sources") and parsed["music_playlist_sources"] is Dictionary:
		views.audio_mgr.set_playlist_sources(parsed["music_playlist_sources"], bool(parsed.get("music_shuffle", false)))
	elif parsed.has("music_shuffle"):
		views.audio_mgr.set_music_shuffle(bool(parsed["music_shuffle"]))
	if parsed.has("music_theme"):
		views.audio_mgr.set_music_theme(str(parsed["music_theme"]))
	if parsed.has("hud_style"):
		views.theme_loader.hud_style = str(parsed["hud_style"])
	if parsed.has("music_vol"):
		views.audio_mgr.set_music_volume_linear(float(parsed["music_vol"]))
	if parsed.has("sfx_vol"):
		views.audio_mgr.set_sfx_volume_linear(float(parsed["sfx_vol"]))
	if parsed.has("debug_overlay"):
		ui.hud.debug_overlay_visible = bool(parsed["debug_overlay"])
	if parsed.has("colorblind_mode"):
		ui.preferences.colorblind_mode = bool(parsed["colorblind_mode"])
	if parsed.has("language"):
		ui.preferences.language = str(parsed["language"])
		L10n.set_locale(ui.preferences.language)
	if parsed.has("hud_zoom"):
		session.hud_zoom = clampf(float(parsed["hud_zoom"]), ui.preferences.HUD_ZOOM_MIN, ui.preferences.HUD_ZOOM_MAX)
	if parsed.has("edge_scroll_speed") and views.camera != null:
		views.camera.edge_scroll_speed = clampf(float(parsed["edge_scroll_speed"]), 0.0, 1600.0)
	if parsed.has("zoom_to_cursor") and views.camera != null:
		views.camera.zoom_to_cursor = bool(parsed["zoom_to_cursor"])
	if parsed.has("autofarm_on"):
		ui.preferences.settings_autofarm_on = bool(parsed["autofarm_on"])
		if ui.preferences.settings_autofarm_btn != null:
			UiThemeManagerScript.set_toggle_state(ui.preferences.settings_autofarm_btn, ui.preferences.settings_autofarm_on, false)
	if parsed.has("video_vsync"):
		_video_vsync = bool(parsed["video_vsync"])
	if parsed.has("video_max_fps"):
		_video_max_fps = int(parsed["video_max_fps"])
	if views.renderer != null:
		if parsed.has("video_water_anim"):
			views.renderer.video_water_anim = bool(parsed["video_water_anim"])
		if parsed.has("video_soaring_birds"):
			views.renderer.video_soaring_birds = bool(parsed["video_soaring_birds"])
		if parsed.has("video_show_shadows"):
			views.renderer.video_show_shadows = bool(parsed["video_show_shadows"])
		if parsed.has("video_fast_slopes"):
			views.renderer.video_fast_slopes = bool(parsed["video_fast_slopes"])
		if parsed.has("video_chunk_budget"):
			views.renderer.video_chunk_budget = clampi(int(parsed["video_chunk_budget"]), 1, 6)
	if parsed.has("keybindings") and parsed["keybindings"] is Dictionary:
		for k in parsed["keybindings"]:
			if ui.preferences.DEFAULT_KEYBINDINGS.has(k):
				ui.preferences.keybindings[k] = int(parsed["keybindings"][k])
	if parsed.has("setup") and parsed["setup"] is Dictionary:
		for k in parsed["setup"]:
			session.current_setup[k] = parsed["setup"][k]


func _save_encrypted_settings() -> void:
	var f := FileAccess.open_encrypted_with_pass(SETTINGS_ENC_PATH, FileAccess.WRITE, GameSession.ENC_KEY)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"theme": views.theme_loader.active_theme,
		"sfx_theme": views.audio_mgr.sfx_theme,
		"music_theme": views.audio_mgr.music_theme,
		"music_playlist_sources": views.audio_mgr.music_playlist_sources,
		"music_shuffle": views.audio_mgr.music_shuffle,
		"hud_style": views.theme_loader.hud_style,
		"music_vol": views.audio_mgr.music_volume_linear,
		"sfx_vol": views.audio_mgr.sfx_volume_linear,
		"debug_overlay": ui.hud.debug_overlay_visible,
		"colorblind_mode": ui.preferences.colorblind_mode,
		"language": ui.preferences.language,
		"hud_zoom": session.hud_zoom,
		"edge_scroll_speed": views.camera.edge_scroll_speed if views.camera != null else 720.0,
		"zoom_to_cursor": views.camera.zoom_to_cursor if views.camera != null else false,
		"autofarm_on": ui.preferences.settings_autofarm_on,
		"video_vsync": _video_vsync,
		"video_max_fps": _video_max_fps,
		"video_water_anim": views.renderer.video_water_anim if views.renderer != null else true,
		"video_soaring_birds": views.renderer.video_soaring_birds if views.renderer != null else true,
		"video_show_shadows": views.renderer.video_show_shadows if views.renderer != null else true,
		"video_fast_slopes": views.renderer.video_fast_slopes if views.renderer != null else false,
		"video_chunk_budget": views.renderer.video_chunk_budget if views.renderer != null else 2,
		"keybindings": ui.preferences.keybindings,
		"setup": session.current_setup,
	}))


func _reset_keybindings_to_defaults() -> void:
	ui.preferences.keybindings = ui.preferences.DEFAULT_KEYBINDINGS.duplicate()


func _refresh_keybind_buttons() -> void:
	for act_key in _keybind_buttons:
		var btn: Button = _keybind_buttons[act_key]
		if btn == null:
			continue
		if ui.preferences.rebinding_action == act_key:
			btn.text = "[ Taste drücken... ]"
		else:
			var kc := ui.preferences.get_keybind(act_key)
			var kname := OS.get_keycode_string(kc) if kc != 0 else "-"
			btn.text = kname if not kname.is_empty() else str(kc)


func _apply_video_settings() -> void:
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(
			DisplayServer.VSYNC_ENABLED if _video_vsync else DisplayServer.VSYNC_DISABLED
		)
	Engine.max_fps = maxi(0, _video_max_fps)
	if _settings_fps_opt != null:
		for i in range(_settings_fps_opt.item_count):
			if _settings_fps_opt.get_item_id(i) == _video_max_fps:
				_settings_fps_opt.selected = i
				break
	if _settings_vsync_btn != null:
		UiThemeManagerScript.set_toggle_state(_settings_vsync_btn, _video_vsync)
	if views.renderer != null:
		if _settings_water_anim_btn != null:
			UiThemeManagerScript.set_toggle_state(_settings_water_anim_btn, views.renderer.video_water_anim)
		if _settings_birds_btn != null:
			UiThemeManagerScript.set_toggle_state(_settings_birds_btn, views.renderer.video_soaring_birds)
		if _settings_shadows_btn != null:
			UiThemeManagerScript.set_toggle_state(_settings_shadows_btn, views.renderer.video_show_shadows)
		if _settings_fast_slopes_btn != null:
			UiThemeManagerScript.set_toggle_state(_settings_fast_slopes_btn, views.renderer.video_fast_slopes)
		if ui.preferences.settings_chunk_budget_slider != null:
			ui.preferences.settings_chunk_budget_slider.set_value_no_signal(float(views.renderer.video_chunk_budget))
	if views.camera != null:
		if ui.preferences.settings_edge_scroll_slider != null:
			ui.preferences.settings_edge_scroll_slider.set_value_no_signal(views.camera.edge_scroll_speed)
		if _settings_zoom_cursor_btn != null:
			UiThemeManagerScript.set_toggle_state(_settings_zoom_cursor_btn, views.camera.zoom_to_cursor)
	if ui.preferences.settings_language_opt != null:
		ui.preferences.settings_language_opt.selected = 1 if L10n.is_english() else 0


func _refresh_locale() -> void:
	if _settings_title_lbl != null:
		_settings_title_lbl.text = L10n.t("settings.title")
	if _settings_lang_lbl != null:
		_settings_lang_lbl.text = L10n.t("settings.language")
	if _settings_close_btn != null:
		_settings_close_btn.text = L10n.t("settings.close")
	if ui.preferences.settings_language_opt != null:
		ui.preferences.settings_language_opt.selected = 1 if L10n.is_english() else 0
