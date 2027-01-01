# Exercise the real controls with light dialogs, both dark 1997 HUDs and modern HUDs.
extends SceneTree

var failed := false
var game
var minimum := 21.0


func _initialize() -> void:
	run.call_deferred()


func check_text(label: Label, surface: Color) -> void:
	var ink := label.get_theme_color("font_color").srgb_to_linear().get_luminance()
	var bg := surface.srgb_to_linear().get_luminance()
	var ratio := (maxf(ink, bg) + 0.05) / (minf(ink, bg) + 0.05)
	minimum = minf(minimum, ratio)
	if ratio < 4.5:
		failed = true
		push_error("Low contrast %.2f on %s (%s)" % [ratio, label.get_path(), label.text.left(30)])


func check_color_pair(fg: Color, bg: Color, desc: String) -> void:
	var ink := fg.srgb_to_linear().get_luminance()
	var surf := bg.srgb_to_linear().get_luminance()
	var ratio := (maxf(ink, surf) + 0.05) / (minf(ink, surf) + 0.05)
	minimum = minf(minimum, ratio)
	if ratio < 4.5:
		failed = true
		push_error("Low contrast %.2f on %s" % [ratio, desc])


func check_item_list(list: ItemList, desc: String) -> void:
	if list == null:
		return
	var panel_bg := (list.get_theme_stylebox("panel") as StyleBoxFlat).bg_color
	var hover_bg := (list.get_theme_stylebox("hovered") as StyleBoxFlat).bg_color
	var sel_bg := (list.get_theme_stylebox("selected") as StyleBoxFlat).bg_color
	var hsel_bg := (list.get_theme_stylebox("hovered_selected") as StyleBoxFlat).bg_color
	check_color_pair(list.get_theme_color("font_color"), panel_bg, desc + " normal")
	check_color_pair(list.get_theme_color("font_hovered_color"), hover_bg, desc + " hovered")
	check_color_pair(list.get_theme_color("font_selected_color"), sel_bg, desc + " selected")
	check_color_pair(list.get_theme_color("font_hovered_selected_color"), hsel_bg, desc + " hovered_selected")


func background(panel: Control) -> Color:
	return (panel.get_theme_stylebox("panel") as StyleBoxFlat).bg_color


func check_overlays() -> void:
	var menu = game.menu_screens
	for label in [menu._menu_hero_title, menu._menu_hero_sub, menu._menu_badge_lbl]:
		check_text(label, label.get_theme_color("font_outline_color"))
	var card := background(menu._loading_title_lbl.get_parent().get_parent().get_parent())
	for label in [menu._loading_title_lbl, menu._loading_tip_lbl, menu._loading_skip_lbl]:
		check_text(label, card)
	var hud = game.hud
	for label in [hud._sel_title_lbl, hud._sel_stats_lbl, game.hint_label, game.selection_label]:
		check_text(label, background(hud._sel_card_panel))
	for label in hud._sel_icons_row.find_children("*", "Label", true, false):
		check_text(label, background(hud._sel_card_panel))
	check_text(hud._sel_hp_lbl, hud._sel_hp_lbl.get_theme_color("font_outline_color"))
	check_text(hud._debug_lbl, background(hud._debug_panel))
	if hud._desktop_toast_lbl != null:
		check_text(hud._desktop_toast_lbl, background(hud._desktop_toast_panel))
	check_text(game.chat_ui._chat_preview_lbl, background(game.chat_ui._chat_bar_panel))
	for label in [game.results._replay_status_lbl, game.results._replay_time_lbl]:
		check_text(label, background(game.results._replay_bar_panel))


func run() -> void:
	root.size = Vector2i(1366, 800)
	game = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.audio_mgr.sfx_enabled = false
	game._cli_show_loading = true
	game.menu_screens._enter_loading_screen(game.AppScreen.MAIN_MENU, 10.0, false, "Loading")
	var tip: Label = game.menu_screens._loading_tip_lbl
	tip.text = "A long hint that wraps across several lines. ".repeat(5)
	await process_frame
	await process_frame
	var card: PanelContainer = tip.get_parent().get_parent().get_parent()
	if card.get_global_rect().end.y > root.get_visible_rect().end.y:
		failed = true
		push_error("Wrapped loading tip pushes the card off screen")
	game._cli_show_loading = false
	game._current_setup.seed = 1997
	game._current_setup.player_count = 2
	game._start_skirmish_from_setup()
	game._sandbox_accum = -1000.0
	game.idle_btn.pressed.emit()
	game.results._ensure_replay_bar()
	game.hud._update_hud(game._latest_snapshot)
	await process_frame

	if not game._is_touch_ui:
		game.hud._show_toast("Replay gestartet — Freie Beobachter-Sicht (Zeitleiste + 0.5x–8x)!")
		await process_frame
		await process_frame
		var toast: PanelContainer = game.hud._desktop_toast_panel
		if toast.size.y > toast.get_combined_minimum_size().y + 1.0:
			failed = true
			push_error("First notification is taller than its wrapped content: %s" % toast.size)

	for style in ["original_1997", "modern_dark", "original_1997"]:
		game.theme_loader.hud_style = style
		game.theme_ui._sync_theme_everywhere()
		check_overlays()
		check_item_list(game.saves._save_list, "SaveList (%s)" % style)
		check_item_list(game.views.lobby_list, "LobbyList (%s)" % style)
		for civ in ["Egyptian", "Greek", "Babylonian", "Shang"]:
			game._local_player_dict().civ = civ
			game.hud._apply_hud_theme_styling()
			for label in game.hud._res_val_labels.values():
				check_text(label, background(game.hud._top_zone_res))
			check_text(game.hover_label, background(game.hover_panel))
			var expected_light: bool = style == "original_1997" and civ in ["Egyptian", "Greek"]
			if game.hud.light_hud_surface != expected_light:
				failed = true
				push_error("Wrong tooltip palette for %s / %s" % [civ, style])
	game.queue_free()
	await process_frame
	print("CONTRAST TEST FAILED" if failed else "CONTRAST TEST OK", " minimum %.2f" % minimum)
	quit(1 if failed else 0)
