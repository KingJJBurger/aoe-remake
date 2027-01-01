extends RefCounted

const L10n := preload("res://scripts/ui/l10n.gd")
const UiContext := preload("res://scripts/ui/ui_context.gd")
const UiFormat := preload("res://scripts/ui/ui_format.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiNavigation := preload("res://scripts/ui/ui_navigation.gd")

const StartScreenParallaxScript := preload("res://scripts/startscreen_parallax.gd")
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


var _intro_return_to_menu: bool = false
var _loading_target_screen: int = GameSession.AppScreen.MAIN_MENU
var _loading_elapsed: float = 0.0
var _loading_duration: float = 1.25
var _loading_start_match_after: bool = false
var _menu_replay_btn: Button
var _intro_layer: Control
var _intro_video: VideoStreamPlayer
var _intro_hint_lbl: Label
var _loading_bg: TextureRect
var _loading_title_lbl: Label
var _loading_bar: ProgressBar
var _loading_tip_lbl: Label
var _loading_skip_lbl: Label
var _menu_parallax: Control
var _menu_bg_ambient: TextureRect
var _menu_bg: TextureRect
var _menu_edge_left: TextureRect
var _menu_edge_right: TextureRect
var _menu_hero_box: Control
var _menu_hero_title: Label
var _menu_hero_sub: Label
var _menu_sp_btn: Button
var _menu_mp_btn: Button
var _menu_load_btn: Button
var _menu_hist_btn: Button
var _menu_opt_btn: Button
var _menu_quit_btn: Button
var _menu_assets_import_btn: Button
var _menu_cta_tweens: Array[Tween] = []
var _menu_card: PanelContainer
const INTRO_VIDEO_PATH := "res://assets/video/intro_original.ogv"
const LOADING_TIPS := [
	"Tipp: Einheiten auf Hügeln erhalten +50% Bergab-Kampfbonus und +1 Sichtweite — bergauf marschieren sie langsamer!",
	"Tipp: Halte [Shift] beim Bauen, um mehrere Gebäude als Arbeiterkette nacheinander in Auftrag zu geben!",
	"Tipp: Im Gefecht führen Holzfäller ihre Arbeit selbstständig fort, bis der gesamte zusammenhängende Wald gefällt ist.",
	"Tipp: Mit 'Weizenfelder automatisch neu aussäen' in den Einstellungen säen Dorfbewohner erschöpfte Felder automatisch neu aus.",
	"Tipp: Alle 4 Zeitalter (Stein, Werkzeug, Bronze, Eisen) verändern die Architektur deiner Gebäude sichtbar!",
	"Tipp: Tippe Zahlen 1 bis 25 im Chat ein, um originale AoE-Sprach-Taunts abzuspielen (z.B. 11 = Lachen, 14 = Fang an!).",
	"Tipp: Probier die Kartentypen 'Binnenland', 'Hügelland' und 'Engpass' im Gefechts-Setup aus!",
]


func _enter_intro_video(return_to_menu: bool) -> void:
	_intro_return_to_menu = return_to_menu
	navigation.close_requested.emit()
	navigation.screen_requested.emit(GameSession.AppScreen.INTRO_VIDEO)
	views.audio_mgr.pause_music_temporarily(true)
	if _intro_video != null:
		var video_path = views.theme_loader.get_intro_video_path()
		var stream: VideoStream = null
		if video_path.begins_with("res://") and ResourceLoader.exists(video_path):
			var loaded = ResourceLoader.load(video_path)
			if loaded is VideoStream:
				stream = loaded
		if stream == null and not video_path.is_empty():
			var th := VideoStreamTheora.new()
			th.file = video_path
			stream = th
		_intro_video.stream = stream
		if stream != null:
			_intro_video.play()


func _finish_intro_video() -> void:
	if session.app_screen != GameSession.AppScreen.INTRO_VIDEO:
		return
	if session.bridge != null and session.bridge.has_method("cancel_zip_extract"):
		session.bridge.cancel_zip_extract()
	DisplayServer.screen_set_keep_on(false)
	if ui.dialogs.assets_import_thread != null and ui.dialogs.assets_import_thread.is_started():
		ui.dialogs.assets_import_cancel = true
		ui.dialogs.assets_import_thread.wait_to_finish()
		ui.dialogs.assets_import_thread = null
	if ui.dialogs.assets_stage_src != null:
		ui.dialogs.assets_stage_src.close()
		ui.dialogs.assets_stage_src = null
	if ui.dialogs.assets_stage_dst != null:
		ui.dialogs.assets_stage_dst.close()
		ui.dialogs.assets_stage_dst = null
	if _intro_video != null and _intro_video.is_playing():
		_intro_video.stop()
	views.audio_mgr.pause_music_temporarily(false)
	if _intro_return_to_menu:
		navigation.screen_requested.emit(GameSession.AppScreen.MAIN_MENU)
	else:
		_enter_loading_screen(GameSession.AppScreen.MAIN_MENU, 1.15, false, "AGE OF EMPIRES — WIRD GELADEN...")


func _enter_loading_screen(target_screen: int, duration_secs: float, start_match: bool, title_txt: String) -> void:
	_loading_target_screen = target_screen
	_loading_duration = maxf(duration_secs, 0.01) if session.cli_show_loading else 0.0
	_loading_elapsed = 0.0
	_loading_start_match_after = start_match
	navigation.close_requested.emit()
	_refresh_menu_backdrops()
	if _loading_title_lbl != null:
		_loading_title_lbl.text = title_txt
	if _loading_bar != null:
		_loading_bar.value = 100.0 if not session.cli_show_loading else 0.0
	if _loading_tip_lbl != null and not LOADING_TIPS.is_empty():
		var pool: Array[String] = []
		for tip in LOADING_TIPS:
			if session.is_touch_ui and (tip.contains("[Shift]") or tip.contains("Chat")):
				continue
			pool.append(tip)
		if pool.is_empty():
			pool.append("Tipp: Nutze 2 Finger zum Zoomen und tippe doppelt auf eine Einheit, um alle gleichen Typs auszuwählen!")
		_loading_tip_lbl.text = pool[randi() % pool.size()]
	navigation.screen_requested.emit(GameSession.AppScreen.LOADING)
	if not session.cli_show_loading:
		# No artificial waiting delay: proceed directly on the next deferred step!
		call_deferred("_complete_loading_screen")


func _complete_loading_screen() -> void:
	if session.app_screen != GameSession.AppScreen.LOADING:
		return
	if _loading_start_match_after:
		_loading_start_match_after = false
		navigation.skirmish_requested.emit()
	else:
		navigation.screen_requested.emit(_loading_target_screen)


func _build_intro_video_screen() -> void:
	_intro_layer = Control.new()
	_intro_layer.visible = false
	_intro_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	views.canvas_layer.add_child(_intro_layer)

	var black_bg := ColorRect.new()
	black_bg.color = Color(0.0, 0.0, 0.0, 1.0)
	black_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_intro_layer.add_child(black_bg)

	_intro_video = VideoStreamPlayer.new()
	_intro_video.expand = true
	_intro_video.set_anchors_preset(Control.PRESET_FULL_RECT)
	_intro_video.finished.connect(_finish_intro_video)
	_intro_layer.add_child(_intro_video)
	_intro_hint_lbl = null


func _build_loading_screen() -> void:
	ui.dialogs.loading_layer = Control.new()
	ui.dialogs.loading_layer.visible = false
	ui.dialogs.loading_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	views.canvas_layer.add_child(ui.dialogs.loading_layer)

	var fallback_bg := ColorRect.new()
	fallback_bg.color = Color(0.08, 0.06, 0.04, 1.0)
	fallback_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.dialogs.loading_layer.add_child(fallback_bg)

	_loading_bg = TextureRect.new()
	_loading_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_loading_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	ui.dialogs.loading_layer.add_child(_loading_bg)

	var scrim := ColorRect.new()
	scrim.color = Color(0.04, 0.03, 0.02, 0.42)
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.dialogs.loading_layer.add_child(scrim)

	var card := PanelContainer.new()
	card.anchor_left = 0.5
	card.anchor_right = 0.5
	card.anchor_top = 1.0
	card.anchor_bottom = 1.0
	card.offset_left = -360.0
	card.offset_right = 360.0
	card.offset_top = -188.0
	card.offset_bottom = -28.0
	card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	card.add_theme_stylebox_override("panel", UiFormat.make_card_style(Color(0.09, 0.07, 0.05, 0.90), Color(0.84, 0.68, 0.34, 1.0), 2, 10))
	ui.dialogs.loading_layer.add_child(card)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 24)
	m.add_theme_constant_override("margin_right", 24)
	m.add_theme_constant_override("margin_top", 16)
	m.add_theme_constant_override("margin_bottom", 14)
	card.add_child(m)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	m.add_child(vbox)

	_loading_title_lbl = Label.new()
	_loading_title_lbl.text = "AGE OF EMPIRES — WIRD GELADEN..."
	_loading_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_title_lbl.add_theme_font_size_override("font_size", 22)
	ui_theme_provider.bind_label(_loading_title_lbl, UiThemeProviderScript.ROLE_OVERLAY_HEADING)
	vbox.add_child(_loading_title_lbl)

	_loading_bar = ProgressBar.new()
	_loading_bar.add_theme_constant_override("outline_size", 3)
	_loading_bar.add_theme_color_override("font_outline_color", Color(0.08, 0.05, 0.02, 0.95))
	_loading_bar.add_theme_color_override("font_color", ui_theme_provider.color(UiThemeProviderScript.ROLE_OVERLAY_PRIMARY))
	_loading_bar.min_value = 0.0
	_loading_bar.max_value = 100.0
	_loading_bar.value = 35.0
	_loading_bar.custom_minimum_size = Vector2(0, 22)
	var bar_bg = UiFormat.make_card_style(Color(0.16, 0.13, 0.09, 1.0), Color(0.65, 0.52, 0.26, 1.0), 1, 4)
	var bar_fill = UiFormat.make_card_style(Color(0.84, 0.64, 0.22, 1.0), Color(1.0, 0.88, 0.48, 1.0), 1, 4)
	_loading_bar.add_theme_stylebox_override("background", bar_bg)
	_loading_bar.add_theme_stylebox_override("fill", bar_fill)
	vbox.add_child(_loading_bar)

	_loading_tip_lbl = Label.new()
	_loading_tip_lbl.text = LOADING_TIPS[0]
	_loading_tip_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_tip_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	ui_theme_provider.bind_label(_loading_tip_lbl, UiThemeProviderScript.ROLE_OVERLAY_PRIMARY)
	vbox.add_child(_loading_tip_lbl)

	var skip_lbl := Label.new()
	skip_lbl.text = "Tippen zum sofortigen Überspringen" if session.is_touch_ui else "Beliebige Taste / Klick zum sofortigen Überspringen"
	skip_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui_theme_provider.bind_label(skip_lbl, UiThemeProviderScript.ROLE_OVERLAY_MUTED)
	_loading_skip_lbl = skip_lbl
	vbox.add_child(skip_lbl)


func _make_edge_fade_rect(from_left: bool) -> TextureRect:
	var tr := TextureRect.new()
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var grad := Gradient.new()
	if from_left:
		grad.offsets = PackedFloat32Array([0.0, 0.56, 1.0])
		grad.colors = PackedColorArray([Color(0.05, 0.035, 0.02, 1.0), Color(0.05, 0.035, 0.02, 1.0), Color(0.05, 0.035, 0.02, 0.0)])
	else:
		grad.offsets = PackedFloat32Array([0.0, 0.44, 1.0])
		grad.colors = PackedColorArray([Color(0.05, 0.035, 0.02, 0.0), Color(0.05, 0.035, 0.02, 1.0), Color(0.05, 0.035, 0.02, 1.0)])
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.width = 160
	gt.height = 8
	gt.fill_from = Vector2(0.0, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	tr.texture = gt
	return tr


func _attach_cta_hover_anim(btn: Button) -> void:
	btn.pivot_offset = btn.custom_minimum_size * 0.5
	btn.resized.connect(func() -> void: btn.pivot_offset = btn.size * 0.5)
	btn.mouse_entered.connect(func() -> void:
		var tw = views.canvas_layer.create_tween()
		tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(btn, "scale", Vector2(1.04, 1.04), 0.14)
	)
	btn.mouse_exited.connect(func() -> void:
		var tw = views.canvas_layer.create_tween()
		tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(btn, "scale", Vector2(1.0, 1.0), 0.14)
	)


func _build_main_menu_screen() -> void:
	ui.dialogs.menu_layer = Control.new()
	ui.dialogs.menu_layer.visible = false
	ui.dialogs.menu_layer.clip_contents = true
	ui.dialogs.menu_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	views.canvas_layer.add_child(ui.dialogs.menu_layer)

	var fallback_bg := ColorRect.new()
	fallback_bg.color = Color(0.05, 0.035, 0.02, 1.0)
	fallback_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.dialogs.menu_layer.add_child(fallback_bg)

	# 1. Interactive 2.5D Parallax Startscreen (used in 0 A.D. / HQ / Pixel themes)
	_menu_parallax = StartScreenParallaxScript.new()
	_menu_parallax.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.dialogs.menu_layer.add_child(_menu_parallax)

	# 2. Seamless Original 1997 Backdrop (ambient stretched dark backing + fitted 4:3 center + soft edge fades)
	_menu_bg_ambient = TextureRect.new()
	_menu_bg_ambient.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu_bg_ambient.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_menu_bg_ambient.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_menu_bg_ambient.modulate = Color(0.28, 0.22, 0.16, 1.0)
	_menu_bg_ambient.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.dialogs.menu_layer.add_child(_menu_bg_ambient)

	_menu_bg = TextureRect.new()
	_menu_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_menu_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_menu_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.dialogs.menu_layer.add_child(_menu_bg)

	_menu_edge_left = _make_edge_fade_rect(true)
	_menu_edge_left.anchor_left = 0.0
	_menu_edge_left.anchor_right = 0.24
	_menu_edge_left.anchor_top = 0.0
	_menu_edge_left.anchor_bottom = 1.0
	ui.dialogs.menu_layer.add_child(_menu_edge_left)

	_menu_edge_right = _make_edge_fade_rect(false)
	_menu_edge_right.anchor_left = 0.76
	_menu_edge_right.anchor_right = 1.0
	_menu_edge_right.anchor_top = 0.0
	_menu_edge_right.anchor_bottom = 1.0
	ui.dialogs.menu_layer.add_child(_menu_edge_right)

	# Soft lower gradient scrim so hero title & CTAs pop with crisp readability
	var scrim := TextureRect.new()
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim.stretch_mode = TextureRect.STRETCH_SCALE
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sgrad := Gradient.new()
	sgrad.offsets = PackedFloat32Array([0.0, 0.35, 0.78, 1.0])
	sgrad.colors = PackedColorArray([
		Color(0.03, 0.02, 0.01, 0.42),
		Color(0.03, 0.02, 0.01, 0.08),
		Color(0.03, 0.02, 0.01, 0.46),
		Color(0.03, 0.02, 0.01, 0.80),
	])
	var sgt := GradientTexture2D.new()
	sgt.gradient = sgrad
	sgt.width = 16
	sgt.height = 160
	sgt.fill_from = Vector2(0.5, 0.0)
	sgt.fill_to = Vector2(0.5, 1.0)
	scrim.texture = sgt
	ui.dialogs.menu_layer.add_child(scrim)

	# 3. Clean Inviting Center Hero Layout (Title + 2 Large Animated CTAs + Compact Save/Load)
	var hero := VBoxContainer.new()
	_menu_hero_box = hero
	_menu_card = null
	hero.anchor_left = 0.5
	hero.anchor_right = 0.5
	hero.anchor_top = 0.52
	hero.anchor_bottom = 0.52
	hero.offset_left = -330.0
	hero.offset_right = 330.0
	hero.offset_top = -175.0
	hero.offset_bottom = 175.0
	hero.alignment = BoxContainer.ALIGNMENT_CENTER
	hero.add_theme_constant_override("separation", 14)
	ui.dialogs.menu_layer.add_child(hero)

	_menu_hero_title = Label.new()
	_menu_hero_title.text = "AGE OF EMPIRES"
	_menu_hero_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_menu_hero_title.add_theme_font_size_override("font_size", 54 if not session.is_touch_ui else 46)
	ui_theme_provider.bind_label(_menu_hero_title, UiThemeProviderScript.ROLE_OVERLAY_HEADING)
	_menu_hero_title.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.92))
	_menu_hero_title.add_theme_constant_override("shadow_offset_x", 3)
	_menu_hero_title.add_theme_constant_override("shadow_offset_y", 4)
	_menu_hero_title.add_theme_constant_override("outline_size", 4)
	_menu_hero_title.add_theme_color_override("font_outline_color", Color(0.14, 0.08, 0.02, 0.95))
	hero.add_child(_menu_hero_title)

	_menu_hero_sub = Label.new()
	_menu_hero_sub.text = "1997 Classic & Rise of Rome — Remake"
	_menu_hero_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_menu_hero_sub.add_theme_font_size_override("font_size", 17)
	ui_theme_provider.bind_label(_menu_hero_sub, UiThemeProviderScript.ROLE_OVERLAY_SUBHEADING)
	_menu_hero_sub.add_theme_constant_override("outline_size", 3)
	_menu_hero_sub.add_theme_color_override("font_outline_color", Color(0.08, 0.05, 0.02, 0.95))
	_menu_hero_sub.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.90))
	_menu_hero_sub.add_theme_constant_override("shadow_offset_x", 2)
	_menu_hero_sub.add_theme_constant_override("shadow_offset_y", 2)
	hero.add_child(_menu_hero_sub)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 18)
	hero.add_child(spacer)

	var cta_row := HBoxContainer.new()
	cta_row.alignment = BoxContainer.ALIGNMENT_CENTER
	cta_row.add_theme_constant_override("separation", 20)
	hero.add_child(cta_row)

	_menu_sp_btn = Button.new()
	_menu_sp_btn.text = L10n.t("menu.sp_cta")
	_menu_sp_btn.set_meta("_keep_custom_style", true)
	_menu_sp_btn.custom_minimum_size = Vector2(340, 76 if session.is_touch_ui else 74)
	_menu_sp_btn.add_theme_font_size_override("font_size", 28)
	_menu_sp_btn.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		navigation.close_requested.emit()
		ui.dialogs.setup_panel.visible = true
		navigation.backdrop_requested.emit()
	)
	_attach_cta_hover_anim(_menu_sp_btn)
	cta_row.add_child(_menu_sp_btn)

	_menu_mp_btn = Button.new()
	_menu_mp_btn.text = L10n.t("menu.mp_cta")
	_menu_mp_btn.set_meta("_keep_custom_style", true)
	_menu_mp_btn.custom_minimum_size = Vector2(340, 76 if session.is_touch_ui else 74)
	_menu_mp_btn.add_theme_font_size_override("font_size", 28)
	_menu_mp_btn.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		navigation.close_requested.emit()
		views.mp_panel.visible = true
		ui.events.refresh_mp_view_visibility_requested.emit()
		if ui.dialogs.mp_connected and ui.dialogs.mp_local_user_id >= 0 and not ui.dialogs.mp_in_lobby:
			session.bridge.request_lobbies()
		navigation.backdrop_requested.emit()
	)
	_attach_cta_hover_anim(_menu_mp_btn)
	cta_row.add_child(_menu_mp_btn)

	var util_row := HBoxContainer.new()
	util_row.alignment = BoxContainer.ALIGNMENT_CENTER
	util_row.add_theme_constant_override("separation", 20)
	hero.add_child(util_row)

	_menu_load_btn = Button.new()
	_menu_load_btn.text = L10n.t("menu.load_btn")
	_menu_load_btn.set_meta("_keep_custom_style", true)
	_menu_load_btn.custom_minimum_size = Vector2(340, 50 if session.is_touch_ui else 48)
	_menu_load_btn.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		ui.events.open_save_load_panel_requested.emit(false)
	)
	util_row.add_child(_menu_load_btn)

	_menu_replay_btn = Button.new()
	_menu_replay_btn.text = L10n.t("menu.replay")
	_menu_replay_btn.set_meta("_keep_custom_style", true)
	_menu_replay_btn.custom_minimum_size = Vector2(340, 50 if session.is_touch_ui else 48)
	_menu_replay_btn.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		ui.events.start_latest_replay_requested.emit()
	)
	util_row.add_child(_menu_replay_btn)

	# 4. Unobtrusive Top-Right Corner Utility Icons (Theme, History, Intro, Settings, Quit — ~30% larger to match Load/Replay!)
	var corner := HBoxContainer.new()
	ui.dialogs.menu_corner_top_right = corner
	corner.anchor_left = 1.0
	corner.anchor_right = 1.0
	corner.anchor_top = 0.0
	corner.anchor_bottom = 0.0
	corner.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	corner.offset_left = -640.0
	corner.offset_right = -18.0
	corner.offset_top = 14.0
	corner.offset_bottom = 62.0
	corner.alignment = BoxContainer.ALIGNMENT_END
	corner.add_theme_constant_override("separation", 10)
	ui.dialogs.menu_layer.add_child(corner)

	ui.dialogs.menu_theme_btn = Button.new()
	ui.dialogs.menu_theme_btn.text = ui.layout.compact_theme_btn_label()
	ui.dialogs.menu_theme_btn.tooltip_text = "Grafik-Theme wechseln"
	ui.dialogs.menu_theme_btn.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		ui.events.theme_toggle_requested.emit()
	)
	corner.add_child(ui.dialogs.menu_theme_btn)

	var hist_btn := Button.new()
	hist_btn.text = L10n.t("menu.history_short")
	hist_btn.tooltip_text = L10n.t("menu.history")
	_menu_hist_btn = hist_btn
	hist_btn.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		ui.events.open_history_panel_requested.emit()
	)
	corner.add_child(hist_btn)

	ui.dialogs.menu_intro_btn = Button.new()
	ui.dialogs.menu_intro_btn.text = "▶ Intro"
	ui.dialogs.menu_intro_btn.tooltip_text = "Intro-Video abspielen"
	ui.dialogs.menu_intro_btn.visible = ui.layout.has_intro_video()
	ui.dialogs.menu_intro_btn.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		_enter_intro_video(true)
	)
	corner.add_child(ui.dialogs.menu_intro_btn)

	var opt_btn := Button.new()
	opt_btn.text = L10n.t("menu.options")
	opt_btn.tooltip_text = L10n.t("menu.settings")
	_menu_opt_btn = opt_btn
	opt_btn.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		navigation.close_requested.emit()
		ui.events.open_settings_requested.emit()
	)
	corner.add_child(opt_btn)

	if not session.is_touch_ui:
		var quit_btn := Button.new()
		quit_btn.text = "✕"
		quit_btn.tooltip_text = "Spiel beenden"
		quit_btn.custom_minimum_size = Vector2(46, 0)
		quit_btn.pressed.connect(func() -> void: views.canvas_layer.get_tree().quit())
		_menu_quit_btn = quit_btn
		corner.add_child(quit_btn)

	# 5. Subtle Bottom-Left Asset Badge + In-App 1997-Assets Importer CTA
	var bot_left := HBoxContainer.new()
	ui.dialogs.menu_bot_left = bot_left
	bot_left.anchor_left = 0.0
	bot_left.anchor_right = 0.65
	bot_left.anchor_top = 1.0
	bot_left.anchor_bottom = 1.0
	bot_left.offset_left = 18.0
	bot_left.offset_right = 0.0
	bot_left.offset_top = -54.0
	bot_left.offset_bottom = -12.0
	bot_left.add_theme_constant_override("separation", 10)
	ui.dialogs.menu_layer.add_child(bot_left)

	ui.dialogs.menu_badge_lbl = Label.new()
	var init_src_hint := ""
	if views.theme_loader.is_original():
		init_src_hint = " [Extern]" if views.theme_loader.original_assets_is_external else ""
	ui.dialogs.menu_badge_lbl.text = "Paket: %s%s" % [views.theme_loader.theme_display_label().replace("Theme: ", ""), init_src_hint]
	ui.dialogs.menu_badge_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ui_theme_provider.bind_label(ui.dialogs.menu_badge_lbl, UiThemeProviderScript.ROLE_OVERLAY_BADGE)
	ui.dialogs.menu_badge_lbl.add_theme_constant_override("outline_size", 3)
	ui.dialogs.menu_badge_lbl.add_theme_color_override("font_outline_color", Color(0.08, 0.05, 0.02, 0.95))
	ui.dialogs.menu_badge_lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
	bot_left.add_child(ui.dialogs.menu_badge_lbl)

	_menu_assets_import_btn = Button.new()
	_menu_assets_import_btn.text = L10n.t("menu.assets_import")
	_menu_assets_import_btn.visible = not views.theme_loader.has_original_assets
	_menu_assets_import_btn.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		ui.events.open_assets_import_panel_requested.emit()
	)
	bot_left.add_child(_menu_assets_import_btn)

	ui.dialogs.menu_update_btn = Button.new()
	ui.dialogs.menu_update_btn.text = "⬇ Update verfügbar!"
	ui.dialogs.menu_update_btn.visible = false
	ui.dialogs.menu_update_btn.pressed.connect(func() -> void:
		views.audio_mgr.play_sfx("UiClick")
		navigation.close_requested.emit()
		ui.events.open_settings_requested.emit()
		if ui.preferences.settings_tabs != null and ui.preferences.settings_tabs.get_tab_count() >= 3:
			ui.preferences.settings_tabs.current_tab = 2
	)
	bot_left.add_child(ui.dialogs.menu_update_btn)

	_refresh_menu_backdrops()


func _refresh_menu_backdrops() -> void:
	if _loading_bg != null:
		_loading_bg.texture = views.theme_loader.get_menu_backdrop("loading")
	if ui.dialogs.summary_bg != null:
		ui.dialogs.summary_bg.texture = views.theme_loader.get_menu_backdrop("summary")
	# Always use the modern Parallax Startscreen (1997 flat startscreen removed per user preference!)
	if _menu_parallax != null:
		_menu_parallax.visible = true
	if _menu_bg_ambient != null:
		_menu_bg_ambient.visible = false
	if _menu_bg != null:
		_menu_bg.visible = false
	if _menu_edge_left != null:
		_menu_edge_left.visible = false
	if _menu_edge_right != null:
		_menu_edge_right.visible = false
	if _menu_hero_title != null:
		_menu_hero_title.visible = true
	if _menu_hero_sub != null:
		_menu_hero_sub.visible = true
	if _menu_hero_box != null:
		_menu_hero_box.anchor_top = 0.50
		_menu_hero_box.anchor_bottom = 0.50
		_menu_hero_box.offset_top = -175.0
		_menu_hero_box.offset_bottom = 175.0
	if _menu_assets_import_btn != null:
		_menu_assets_import_btn.visible = not views.theme_loader.has_original_assets
	if _menu_sp_btn != null and _menu_mp_btn != null:
		for b in [_menu_sp_btn, _menu_mp_btn, _menu_load_btn, _menu_replay_btn]:
			if b != null:
				for st in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
					b.remove_theme_stylebox_override(st)
				for col in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color", "font_disabled_color"]:
					b.remove_theme_color_override(col)
		_menu_sp_btn.modulate = Color.WHITE
		_menu_mp_btn.modulate = Color.WHITE
		var sp_n := UiThemeManagerScript.make_flat(Color(0.46, 0.30, 0.08, 0.95), Color(1.0, 0.84, 0.38, 1.0), 2, 18, 10, 5)
		var sp_h := UiThemeManagerScript.make_flat(Color(0.58, 0.39, 0.11, 0.98), Color(1.0, 0.92, 0.54, 1.0), 3, 18, 10, 5)
		var sp_p := UiThemeManagerScript.make_flat(Color(0.36, 0.23, 0.06, 1.0), Color(1.0, 0.88, 0.48, 1.0), 2, 18, 10, 5)
		_menu_sp_btn.add_theme_stylebox_override("normal", sp_n)
		_menu_sp_btn.add_theme_stylebox_override("hover", sp_h)
		_menu_sp_btn.add_theme_stylebox_override("focus", sp_h)
		_menu_sp_btn.add_theme_stylebox_override("pressed", sp_p)
		_menu_sp_btn.add_theme_color_override("font_color", Color(1.0, 0.96, 0.86))
		_menu_sp_btn.add_theme_color_override("font_hover_color", Color(1.0, 0.98, 0.92))
		_menu_sp_btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.95, 0.82))
		var mp_n := UiThemeManagerScript.make_flat(Color(0.14, 0.24, 0.36, 0.95), Color(0.55, 0.82, 1.0, 1.0), 2, 18, 10, 5)
		var mp_h := UiThemeManagerScript.make_flat(Color(0.18, 0.32, 0.48, 0.98), Color(0.75, 0.92, 1.0, 1.0), 3, 18, 10, 5)
		var mp_p := UiThemeManagerScript.make_flat(Color(0.10, 0.19, 0.30, 1.0), Color(0.70, 0.88, 1.0, 1.0), 2, 18, 10, 5)
		_menu_mp_btn.add_theme_stylebox_override("normal", mp_n)
		_menu_mp_btn.add_theme_stylebox_override("hover", mp_h)
		_menu_mp_btn.add_theme_stylebox_override("focus", mp_h)
		_menu_mp_btn.add_theme_stylebox_override("pressed", mp_p)
		_menu_mp_btn.add_theme_color_override("font_color", Color(0.92, 0.97, 1.0))
		_menu_mp_btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
		_menu_mp_btn.add_theme_color_override("font_pressed_color", Color(0.88, 0.95, 1.0))
		var ld_n := UiThemeManagerScript.make_flat(Color(0.14, 0.12, 0.09, 0.90), Color(0.76, 0.62, 0.34, 0.90), 2, 14, 6, 4)
		var ld_h := UiThemeManagerScript.make_flat(Color(0.22, 0.18, 0.13, 0.96), Color(0.94, 0.78, 0.42, 1.0), 2, 14, 6, 4)
		var ld_p := UiThemeManagerScript.make_flat(Color(0.30, 0.24, 0.16, 1.0), Color(1.0, 0.86, 0.48, 1.0), 2, 14, 6, 4)
		for ub in [_menu_load_btn, _menu_replay_btn]:
			if ub != null:
				ub.add_theme_stylebox_override("normal", ld_n)
				ub.add_theme_stylebox_override("hover", ld_h)
				ub.add_theme_stylebox_override("focus", ld_h)
				ub.add_theme_stylebox_override("pressed", ld_p)
				ub.add_theme_color_override("font_color", Color(0.96, 0.92, 0.82))
				ub.add_theme_color_override("font_hover_color", Color(1.0, 0.96, 0.88))
				ub.add_theme_color_override("font_pressed_color", Color(1.0, 0.94, 0.78))
	if _loading_bg != null:
		_loading_bg.texture = views.theme_loader.get_menu_backdrop("loading")
	if ui.dialogs.summary_bg != null:
		ui.dialogs.summary_bg.texture = views.theme_loader.get_menu_backdrop("summary")


func _apply_startscreen_zoom(z: float) -> void:
	var vp = views.renderer.get_viewport_rect().size if views.canvas_layer.get_viewport() != null else Vector2(1280.0, 720.0)
	var safe_w := maxf(vp.x - 40.0, 480.0)
	var btn_w := clampf(roundf(340.0 * z), 210.0, (safe_w - 30.0) * 0.48)
	var cta_h := roundf((76.0 if session.is_touch_ui else 74.0) * z)
	var util_h := roundf((50.0 if session.is_touch_ui else 48.0) * z)
	var cta_fs := int(round(28.0 * minf(z, btn_w / 280.0)))
	var util_fs := int(round(16.0 * z))

	if _menu_hero_box != null:
		var hero_hw := minf(btn_w + 30.0, safe_w * 0.48)
		_menu_hero_box.offset_left = -hero_hw
		_menu_hero_box.offset_right = hero_hw
	if _menu_hero_title != null:
		_menu_hero_title.add_theme_font_size_override("font_size", int(round((44.0 if session.is_touch_ui else 54.0) * minf(z, safe_w / 900.0))))
	if _menu_hero_sub != null:
		_menu_hero_sub.add_theme_font_size_override("font_size", int(round(18.0 * z)))
	for cta in [_menu_sp_btn, _menu_mp_btn]:
		if cta != null:
			cta.custom_minimum_size = Vector2(btn_w, cta_h)
			cta.add_theme_font_size_override("font_size", cta_fs)
	for ub in [_menu_load_btn, _menu_replay_btn]:
		if ub != null:
			ub.custom_minimum_size = Vector2(btn_w, util_h)
			ub.add_theme_font_size_override("font_size", util_fs)
	if ui.dialogs.menu_corner_top_right != null:
		var ch := roundf(48.0 * z)
		ui.dialogs.menu_corner_top_right.offset_top = 14.0
		ui.dialogs.menu_corner_top_right.offset_bottom = 14.0 + ch
		ui.dialogs.menu_corner_top_right.offset_right = -18.0
		ui.dialogs.menu_corner_top_right.offset_left = -(minf(roundf(680.0 * z), safe_w))
		ui.dialogs.menu_corner_top_right.add_theme_constant_override("separation", int(round(10.0 * z)))
		if _menu_quit_btn != null:
			_menu_quit_btn.custom_minimum_size = Vector2(roundf(44.0 * z), 0.0)
	if ui.dialogs.menu_bot_left != null:
		var bh := roundf(44.0 * z)
		ui.dialogs.menu_bot_left.offset_top = -(12.0 + bh)
		ui.dialogs.menu_bot_left.offset_bottom = -12.0


# Read-only access for the scene smoke tests.
var _menu_badge_lbl: Label:
	get: return ui.dialogs.menu_badge_lbl


func _refresh_locale() -> void:
	if _menu_sp_btn != null:
		_menu_sp_btn.text = L10n.t("menu.sp_cta")
	if _menu_mp_btn != null:
		_menu_mp_btn.text = L10n.t("menu.mp_cta")
	if _menu_load_btn != null:
		_menu_load_btn.text = L10n.t("menu.load_btn")
	if _menu_replay_btn != null:
		_menu_replay_btn.text = L10n.t("menu.replay")
	if _menu_hist_btn != null:
		_menu_hist_btn.text = L10n.t("menu.history_short")
		_menu_hist_btn.tooltip_text = L10n.t("menu.history")
	if _menu_opt_btn != null:
		_menu_opt_btn.text = L10n.t("menu.options")
		_menu_opt_btn.tooltip_text = L10n.t("menu.settings")
	if _menu_assets_import_btn != null:
		_menu_assets_import_btn.text = L10n.t("menu.assets_import")
	if _menu_quit_btn != null:
		_menu_quit_btn.tooltip_text = L10n.t("menu.quit")
