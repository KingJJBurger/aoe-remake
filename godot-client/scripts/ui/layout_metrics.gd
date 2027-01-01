extends RefCounted

const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const PreferenceState := preload("res://scripts/ui/preference_state.gd")

var session: GameSession
var views: SceneViews


func _init(p_session: GameSession, p_views: SceneViews) -> void:
	session = p_session
	views = p_views


func has_intro_video() -> bool:
	return not views.theme_loader.get_intro_video_path().is_empty()


func compact_theme_btn_label() -> String:
	match views.theme_loader.active_theme:
		ThemeLoader.THEME_ORIGINAL: return "1997"
		ThemeLoader.THEME_ORIGINAL_HD: return "1997 HD"
		ThemeLoader.THEME_HQ: return "HQ"
		_: return "Pixel"


func action_tile_size() -> Vector2:
	if session.is_touch_ui:
		var z := effective_hud_zoom()
		var bar_h := roundf(132.0 * z)
		if views.bottom_bar != null:
			var span := views.bottom_bar.offset_bottom - views.bottom_bar.offset_top
			if span > 60.0:
				bar_h = span
		var pad_and_gap := roundf(18.0 * clampf(z, 0.85, 1.8))
		var s_t := clampf(floorf((bar_h - pad_and_gap) * 0.5), 48.0, 128.0)
		return Vector2(s_t, s_t)
	# Authentic 1997 proportions: large icon-first square tiles, STRICTLY max 2 rows inside BottomBar!
	# Scales linearly with HUD zoom all the way up to 200% (3.00x) with no premature 114px cap!
	var bar_z = hud_bar_zoom()
	var bot_h = -views.bottom_bar.offset_top if (views.bottom_bar != null and views.bottom_bar.offset_top < -100.0) else roundf(188.0 * bar_z)
	var eff_z = bot_h / 188.0
	var s := clampf(floorf((bot_h - roundf(28.0 * eff_z)) * 0.5), 54.0, 260.0)
	return Vector2(s, s)


func display_scale_factor() -> float:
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


func effective_hud_zoom() -> float:
	var ds := display_scale_factor()
	return clampf(session.hud_zoom * ds, PreferenceState.HUD_ZOOM_MIN, PreferenceState.HUD_ZOOM_MAX * ds)


func hud_bar_zoom() -> float:
	var ds := display_scale_factor()
	var z := effective_hud_zoom()
	if views.canvas_layer.get_viewport() != null:
		var vp_h = views.canvas_layer.get_viewport().get_visible_rect().size.y
		if vp_h > 100.0:
			# Allow full 200% on 1080p/4K+, while preserving map playability on smaller windows.
			z = minf(z, clampf((vp_h * 0.76) / 232.0, PreferenceState.HUD_ZOOM_MIN, PreferenceState.HUD_ZOOM_MAX * ds))
	return z
