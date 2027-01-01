# Run with --skip-intro and either --desktop or --touch.
extends SceneTree

const L10n := preload("res://scripts/ui/l10n.gd")

var failed := false


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


# Detect direct dependencies and references retained after the scene is freed.
func check_controllers(controllers: Array) -> Array[WeakRef]:
	var result: Array[WeakRef] = []
	for controller in controllers:
		result.append(weakref(controller))
		for property in controller.get_script().get_script_property_list():
			var value = controller.get(property.name)
			if value is Object:
				check(value not in controllers, "Direct controller reference in %s" % property.name)
	return result


func run() -> void:
	root.size = Vector2i(1366, 800)
	var game = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game._current_setup.seed = 1997
	game._current_setup.player_count = 2
	game._start_skirmish_from_setup()
	game._paused = true
	game._fetch_snapshot()
	var events = game.ui.events
	for spec in events.get_script().get_script_signal_list():
		var connections: Array = events.get_signal_connection_list(spec.name)
		check(connections.size() == 1, "Expected one handler for %s" % spec.name)
		for entry in connections:
			var handler: Callable = entry.callable
			check(handler.is_valid(), "Missing handler for %s" % spec.name)
			check(handler.get_argument_count() == spec.args.size(), "Argument mismatch for %s" % spec.name)

	events.pause_toggle_requested.emit()
	check(not game._paused, "Resume match")
	events.pause_toggle_requested.emit()
	check(game._paused, "Pause match")
	events.begin_build_ghost_requested.emit(1, 2)
	check(game.renderer.build_ghost_kind == 1, "Start placement preview")
	events.cancel_build_ghost_requested.emit()
	check(game.renderer.build_ghost_kind == -1, "Cancel placement preview")
	events.open_discreet_chat_bar_requested.emit()
	check(game.ui.hud.is_chat_bar_open(), "Show chat")
	game.navigation.close_requested.emit()
	check(not game.ui.hud.is_chat_bar_open(), "Hide chat")

	# Phase 5: Live i18n provider (DE <-> EN) & semantic tooltip tag checks
	var orig_locale := L10n.get_locale()
	L10n.set_locale("de")
	events.locale_changed_requested.emit()
	check(L10n.unit_name("Swordsman", "unit.swordsman.legion") == "Legionär", "DE Legion unit_tier_key lookup")
	check(L10n.building_name("TownCenter") == "Dorfzentrum", "DE TownCenter lookup")
	check(L10n.civ_name("Greek") == "Griechen", "DE Greek civ lookup")
	check(L10n.server_error("ROOM_FULL", "fallback") == "Der Spielraum ist bereits voll.", "DE server error lookup")
	L10n.set_locale("en")
	events.locale_changed_requested.emit()
	check(L10n.unit_name("Swordsman", "unit.swordsman.legion") == "Legion", "EN Legion unit_tier_key lookup")
	check(L10n.building_name("TownCenter") == "Town Center", "EN TownCenter lookup")
	check(L10n.civ_name("Greek") == "Greek", "EN Greek civ lookup")
	check(L10n.server_error("ROOM_FULL", "fallback") == "The match room is full.", "EN server error lookup")
	check(game.idle_btn.text.begins_with("Idle:"), "Live EN HUD refresh on idle_btn: %s" % game.idle_btn.text)
	check(game.ui.preferences.settings_tabs.get_tab_title(0) == "Graphics & Performance", "Live EN settings tab 0 title")
	check(game.ui.preferences.settings_tabs.get_tab_title(4) == "Keybindings", "Live EN settings tab 4 title")
	check(game.ui.dialogs.mp_title_lbl.text.contains("Multiplayer Lobby"), "Live EN MP lobby title")
	check(L10n.t("setup.title") == "Skirmish Setup" and L10n.t("diplo.title") == "Diplomacy & Tribute", "EN Setup & Diplomacy keys")
	check(L10n.t("save.title") == "Save / Load Local Game" and L10n.t("pwd.title") == "Change Password", "EN Save/Load & Password keys")
	check(L10n.t("assets.title") == "Import Original 1997 Assets" and L10n.t("editor.heading") == "SCENARIO EDITOR", "EN Assets & Editor keys")
	check(game.ui.preferences.settings_wasd_scroll_slider != null and is_equal_approx(float(game.ui.preferences.settings_wasd_scroll_slider.max_value), 2400.0), "WASD speed slider present with max 2400")
	check(game.ui.preferences.settings_edge_scroll_slider != null and is_equal_approx(float(game.ui.preferences.settings_edge_scroll_slider.max_value), 2400.0), "Edge scroll slider max 2400")
	var en_bb: String = game.tooltips._format_hover_bbcode("Clubman\n@cost:50 Food\n@ok:Ready\n@warn:Insufficient resources")
	check(en_bb.contains("Ready") and not en_bb.contains("@ok:") and not en_bb.contains("@warn:") and not en_bb.contains("@cost:"), "Semantic tooltip tags stripped and formatted cleanly in EN")
	L10n.set_locale(orig_locale)
	events.locale_changed_requested.emit()

	for request in [
		events.open_assets_import_panel_requested.emit,
		events.open_password_panel_requested.emit.bind(false),
		events.open_save_load_panel_requested.emit.bind(true),
		events.open_history_panel_requested.emit,
		events.open_cheat_panel_requested.emit,
		events.open_diplomacy_requested.emit,
		events.open_tech_tree_requested.emit,
		events.open_summary_panel_requested.emit,
		events.multiplayer_toggle_requested.emit,
		events.open_skirmish_setup_requested.emit,
		events.open_settings_requested.emit,
	]:
		request.call()
		events.apply_unified_ui_theme_requested.emit()
		await process_frame
		check(game.navigation.any_modal_open(), "Show dialog for %s" % request)
		game.navigation.close_requested.emit()
		check(not game.navigation.any_modal_open(), "Close dialog for %s" % request)

	var controllers := check_controllers([
		game.assets_importer, game.password_dialog, game.saves, game.history, game.cheat_dialog,
		game.diplomacy, game.tech_tree, game.results, game.lobby_ui, game.setup_dialog,
		game.settings, game.updater, game.menu_screens, game.hud, game.mobile_hud,
		game.controls, game.action_panel, game.tooltips, game.theme_ui, game.profile_store, game.chat_ui,
	])
	game.queue_free()
	await process_frame
	await process_frame
	for controller in controllers:
		check(controller.get_ref() == null, "Controller retained after scene exit")
	print("UI TEST FAILED" if failed else "UI TEST OK")
	quit(1 if failed else 0)
