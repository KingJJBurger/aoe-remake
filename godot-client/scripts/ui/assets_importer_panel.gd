extends RefCounted

const UiContext := preload("res://scripts/ui/ui_context.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiNavigation := preload("res://scripts/ui/ui_navigation.gd")
const UiPeers := preload("res://scripts/ui/ui_peers.gd")

const UiThemeProviderScript := preload("res://scripts/ui_theme_provider.gd")
signal assets_imported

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


var _assets_import_panel: PanelContainer:
	get: return ui.dialogs.assets_import_panel
	set(value): ui.dialogs.assets_import_panel = value
var _assets_import_status_lbl: Label
var _assets_import_prog_panel: PanelContainer:
	get: return ui.dialogs.assets_import_prog_panel
	set(value): ui.dialogs.assets_import_prog_panel = value
var _assets_import_spinner_lbl: Label
var _assets_import_progress: ProgressBar
var _assets_import_detail_lbl: Label
var _assets_import_url_input: LineEdit
var _assets_import_http: HTTPRequest
var _assets_import_file_dlg: FileDialog
var _assets_import_action_btns: Array[Button] = []
var _assets_import_close_btn: Button
var _assets_import_active: bool = false
var _assets_import_use_rust: bool = false
var _assets_import_pct_base: float = 0.0
var _assets_import_downloading: bool = false
var _assets_import_finalizing: bool = false
var _assets_import_started_ms: int = 0
var _assets_import_spin_accum: float = 0.0
var _assets_import_spin_idx: int = 0
var _assets_import_thread: Thread:
	get: return ui.dialogs.assets_import_thread
	set(value): ui.dialogs.assets_import_thread = value
var _assets_import_mutex: Mutex
var _assets_import_cancel: bool:
	get: return ui.dialogs.assets_import_cancel
	set(value): ui.dialogs.assets_import_cancel = value
var _assets_import_stage: String = ""  # "", "download", "stage_copy", "extract", "finalize", "done", "error"
var _assets_import_pct: float = 0.0
var _assets_import_files_done: int = 0
var _assets_import_files_total: int = 0
var _assets_import_bytes_done: int = 0
var _assets_import_bytes_total: int = 0
var _assets_import_cur_file: String = ""
var _assets_import_err: String = ""
var _assets_import_cleanup_zip: String = ""
var _assets_stage_src: FileAccess:
	get: return ui.dialogs.assets_stage_src
	set(value): ui.dialogs.assets_stage_src = value
var _assets_stage_dst: FileAccess:
	get: return ui.dialogs.assets_stage_dst
	set(value): ui.dialogs.assets_stage_dst = value
var _assets_stage_out_path: String = ""

func _build_assets_import_panel() -> void:
	_assets_import_panel = navigation.make_modal_panel(380.0, 270.0)
	_assets_import_mutex = Mutex.new()
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 16)
	m.add_theme_constant_override("margin_right", 16)
	m.add_theme_constant_override("margin_top", 12)
	m.add_theme_constant_override("margin_bottom", 12)
	_assets_import_panel.add_child(m)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	m.add_child(scroll)

	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 8)
	scroll.add_child(v)

	var t := Label.new()
	t.text = "Original 1997 Assets importieren"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.set_meta("_modal_title", true)
	t.add_theme_font_size_override("font_size", int(round(20.0 * peers.theme_ui._effective_hud_zoom())))
	v.add_child(t)

	var info := Label.new()
	if OS.has_feature("android"):
		info.text = "Wähle 'AoE-Original-1997-Assets-Addon.zip' über die Android-System-Dateiauswahl (SAF — funktioniert auch auf GrapheneOS!), per Downloads-Suche oder per LAN-URL. Daten werden im Hintergrund nach user://original_assets/ entpackt."
	else:
		info.text = "Wähle 'AoE-Original-1997-Assets-Addon.zip' aus Downloads, per Dateiauswahl oder direkt per LAN-URL. Die Daten werden im Hintergrund nach user://original_assets/ entpackt."
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(info)

	_assets_import_action_btns.clear()

	var pick_btn := Button.new()
	pick_btn.text = ".zip Datei auswählen (Empfohlen / SAF)..." if OS.has_feature("android") else ".zip Datei auswählen..."
	pick_btn.custom_minimum_size = Vector2(0, 44)
	pick_btn.pressed.connect(func() -> void:
		if _assets_import_active or _assets_import_downloading:
			return
		if DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
			var start_dir := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
			var cb := func(status: bool, selected_paths: PackedStringArray, _filter_idx: int) -> void:
				if status and selected_paths.size() > 0:
					# Defer out of native Android/OS dialog callback so the GL surface resumes cleanly (no black screen)!
					call_deferred("_import_original_assets_zip", selected_paths[0])
			DisplayServer.file_dialog_show(
				"AoE 1997 Asset-Paket (.zip) auswählen",
				start_dir,
				"",
				false,
				DisplayServer.FILE_DIALOG_MODE_OPEN_FILE,
				PackedStringArray(["*.zip ; Asset-Pakete ; application/zip"]),
				cb
			)
		elif _assets_import_file_dlg != null:
			_assets_import_file_dlg.current_dir = OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
			_assets_import_file_dlg.popup_centered_ratio(0.85)
	)
	v.add_child(pick_btn)
	_assets_import_action_btns.append(pick_btn)

	if OS.has_feature("android"):
		var perm_btn := Button.new()
		perm_btn.text = "Speicher-Berechtigung anfordern (Android / GrapheneOS)"
		perm_btn.custom_minimum_size = Vector2(0, 42)
		perm_btn.pressed.connect(func() -> void:
			var granted := OS.request_permissions()
			if granted:
				_assets_import_status_lbl.text = "✓ Speicher-Berechtigung erteilt! Klicke jetzt auf 'Downloads durchsuchen'."
			else:
				_assets_import_status_lbl.text = "Berechtigung angefordert. Tipp für GrapheneOS: Apps → AoE Remake → Berechtigungen → Speicher-Bereiche (Storage Scopes) → Downloads-Ordner freigeben — oder direkt '.zip Datei auswählen' / LAN-URL nutzen!"
		)
		v.add_child(perm_btn)
		_assets_import_action_btns.append(perm_btn)

	var scan_btn := Button.new()
	scan_btn.text = "Downloads & App-Ordner durchsuchen"
	scan_btn.custom_minimum_size = Vector2(0, 42)
	scan_btn.pressed.connect(func() -> void:
		if _assets_import_active or _assets_import_downloading:
			return
		_scan_and_import_assets_zip()
	)
	v.add_child(scan_btn)
	_assets_import_action_btns.append(scan_btn)

	var url_row := HBoxContainer.new()
	url_row.add_theme_constant_override("separation", 6)
	v.add_child(url_row)
	_assets_import_url_input = LineEdit.new()
	_assets_import_url_input.placeholder_text = "http://192.168.178.x:8080/AoE-Original-1997-Assets-Addon.zip"
	_assets_import_url_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	url_row.add_child(_assets_import_url_input)
	var dl_btn := Button.new()
	dl_btn.text = "Laden"
	dl_btn.pressed.connect(func() -> void:
		if _assets_import_active or _assets_import_downloading:
			return
		var u := _assets_import_url_input.text.strip_edges()
		if u.is_empty() or (not u.begins_with("http://") and not u.begins_with("https://")):
			_assets_import_status_lbl.text = "Bitte gültige http:// oder https:// URL eingeben."
			return
		var target := OS.get_user_data_dir().path_join("import_tmp.zip")
		_assets_import_http.download_file = target
		_assets_import_downloading = true
		_assets_import_started_ms = Time.get_ticks_msec()
		_assets_import_stage = "download"
		_assets_import_pct = 0.0
		_set_assets_import_busy(true)
		_show_assets_import_progress(true, "◐ Verbinde & lade Asset-Paket…", 0.0, u)
		var err := _assets_import_http.request(u)
		if err != OK:
			_assets_import_downloading = false
			_set_assets_import_busy(false)
			_show_assets_import_progress(false)
			_assets_import_status_lbl.text = "Download konnte nicht gestartet werden (Code %d)." % err
	)
	url_row.add_child(dl_btn)
	_assets_import_action_btns.append(dl_btn)

	# Dedicated animated loading & progress card (visible during download, Android SAF copy, extract & reload!)
	_assets_import_prog_panel = PanelContainer.new()
	_assets_import_prog_panel.visible = false
	_assets_import_prog_panel.add_theme_stylebox_override("panel", peers.hud._make_card_style(Color(0.09, 0.08, 0.05, 0.96), Color(0.92, 0.76, 0.34, 0.95), 2, 8))
	v.add_child(_assets_import_prog_panel)

	var pm := MarginContainer.new()
	pm.add_theme_constant_override("margin_left", 10)
	pm.add_theme_constant_override("margin_right", 10)
	pm.add_theme_constant_override("margin_top", 8)
	pm.add_theme_constant_override("margin_bottom", 8)
	_assets_import_prog_panel.add_child(pm)

	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 6)
	pm.add_child(pv)

	_assets_import_spinner_lbl = Label.new()
	_assets_import_spinner_lbl.text = "◐ Bereite Import vor…  0%"
	ui_theme_provider.bind_label(_assets_import_spinner_lbl, UiThemeProviderScript.ROLE_TEXT_HEADING)
	_assets_import_spinner_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pv.add_child(_assets_import_spinner_lbl)

	_assets_import_progress = ProgressBar.new()
	_assets_import_progress.min_value = 0.0
	_assets_import_progress.max_value = 100.0
	_assets_import_progress.value = 0.0
	_assets_import_progress.show_percentage = false
	_assets_import_progress.custom_minimum_size = Vector2(0, 22)
	var pbg := StyleBoxFlat.new()
	pbg.bg_color = Color(0.16, 0.14, 0.10, 1.0)
	pbg.border_color = Color(0.55, 0.44, 0.22, 0.9)
	pbg.set_border_width_all(1)
	pbg.set_corner_radius_all(4)
	var pfill := StyleBoxFlat.new()
	pfill.bg_color = Color(0.92, 0.74, 0.26, 1.0)
	pfill.set_corner_radius_all(4)
	_assets_import_progress.add_theme_stylebox_override("background", pbg)
	_assets_import_progress.add_theme_stylebox_override("fill", pfill)
	pv.add_child(_assets_import_progress)

	_assets_import_detail_lbl = Label.new()
	_assets_import_detail_lbl.text = ""
	_assets_import_detail_lbl.clip_text = true
	_assets_import_detail_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ui_theme_provider.bind_label(_assets_import_detail_lbl, UiThemeProviderScript.ROLE_TEXT_SECONDARY)
	pv.add_child(_assets_import_detail_lbl)

	_assets_import_status_lbl = Label.new()
	_assets_import_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_assets_import_status_lbl.text = "Bereit."
	v.add_child(_assets_import_status_lbl)

	_assets_import_close_btn = Button.new()
	_assets_import_close_btn.text = "Schließen"
	_assets_import_close_btn.pressed.connect(func() -> void:
		if _assets_import_active or _assets_import_downloading:
			return
		_assets_import_panel.visible = false
		navigation.backdrop_requested.emit()
	)
	v.add_child(_assets_import_close_btn)

	_assets_import_http = HTTPRequest.new()
	_assets_import_http.request_completed.connect(func(result: int, code: int, _hdrs: PackedStringArray, _body: PackedByteArray) -> void:
		_assets_import_downloading = false
		var dl_file := _assets_import_http.download_file
		_assets_import_http.download_file = ""
		if result != HTTPRequest.RESULT_SUCCESS or code >= 400:
			_set_assets_import_busy(false)
			_show_assets_import_progress(false)
			_assets_import_status_lbl.text = "Download fehlgeschlagen (HTTP %d, Result %d)." % [code, result]
			return
		_assets_import_cleanup_zip = dl_file
		_import_original_assets_zip(dl_file)
	)
	views.canvas_layer.add_child(_assets_import_http)

	_assets_import_file_dlg = FileDialog.new()
	_assets_import_file_dlg.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_assets_import_file_dlg.access = FileDialog.ACCESS_FILESYSTEM
	_assets_import_file_dlg.use_native_dialog = true
	_assets_import_file_dlg.filters = PackedStringArray(["*.zip ; Asset-Pakete ; application/zip"])
	_assets_import_file_dlg.file_selected.connect(func(path: String) -> void:
		call_deferred("_import_original_assets_zip", path)
	)
	views.canvas_layer.add_child(_assets_import_file_dlg)


func _set_assets_import_busy(busy: bool) -> void:
	DisplayServer.screen_set_keep_on(busy)
	for b in _assets_import_action_btns:
		if b != null:
			b.disabled = busy
	if _assets_import_url_input != null:
		_assets_import_url_input.editable = not busy
	if _assets_import_close_btn != null:
		_assets_import_close_btn.disabled = busy
		_assets_import_close_btn.text = "Import läuft…" if busy else "Schließen"


func _show_assets_import_progress(vis: bool, headline: String = "", pct: float = 0.0, detail: String = "") -> void:
	if _assets_import_prog_panel != null:
		_assets_import_prog_panel.visible = vis
	if _assets_import_spinner_lbl != null and not headline.is_empty():
		_assets_import_spinner_lbl.text = headline
	if _assets_import_progress != null:
		_assets_import_progress.value = clampf(pct, 0.0, 100.0)
	if _assets_import_detail_lbl != null:
		_assets_import_detail_lbl.text = detail


func _zip_has_asset_manifest(zip_path: String) -> bool:
	var zr := ZIPReader.new()
	if zr.open(zip_path) != OK:
		return false
	var ok := false
	for fn in zr.get_files():
		var norm := fn.replace("\\", "/")
		if norm == "manifest.json" or norm.ends_with("/manifest.json"):
			ok = true
			break
	zr.close()
	return ok


func _scan_and_import_assets_zip() -> void:
	if OS.has_feature("android"):
		OS.request_permissions()
	var unpacked_manifest := OS.get_user_data_dir().path_join("original_assets/manifest.json")
	if FileAccess.file_exists(unpacked_manifest):
		_assets_import_started_ms = Time.get_ticks_msec()
		_set_assets_import_busy(true)
		_finalize_assets_import(1)
		return
	var dirs: Array[String] = [
		OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS),
		OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS).path_join("AoE-Original-Assets"),
		"/storage/emulated/0/Download",
		"/sdcard/Download",
		OS.get_user_data_dir(),
		OS.get_executable_path().get_base_dir(),
	]
	var seen_dirs: Dictionary = {}
	var readable_dirs := 0
	for raw_dir in dirs:
		if raw_dir.is_empty() or seen_dirs.has(raw_dir):
			continue
		seen_dirs[raw_dir] = true
		for known_name in ["AoE-Original-1997-Assets-Addon.zip", "original_assets.zip"]:
			var kp := raw_dir.path_join(known_name)
			if FileAccess.file_exists(kp):
				_import_original_assets_zip(kp)
				return
		var da := DirAccess.open(raw_dir)
		if da == null:
			continue
		readable_dirs += 1
		da.list_dir_begin()
		var fname := da.get_next()
		while not fname.is_empty():
			if not da.current_is_dir() and fname.to_lower().ends_with(".zip"):
				var full_p := raw_dir.path_join(fname)
				if _zip_has_asset_manifest(full_p):
					da.list_dir_end()
					_import_original_assets_zip(full_p)
					return
			fname = da.get_next()
		da.list_dir_end()
	if OS.has_feature("android") and readable_dirs <= 1:
		_assets_import_status_lbl.text = "Kein direkter Zugriff auf Downloads (Android Scoped Storage / GrapheneOS). Nutze oben '.zip Datei auswählen (SAF)', erteile 'Speicher-Bereiche' (Storage Scopes) oder lade per LAN-URL!"
	else:
		_assets_import_status_lbl.text = "Keine gültige 1997-Assets .zip in Downloads gefunden — nutze '.zip Datei auswählen...' oder LAN-URL."


func _open_assets_import_panel() -> void:
	if _assets_import_panel == null:
		return
	navigation.close_requested.emit()
	if not _assets_import_active and not _assets_import_downloading:
		_show_assets_import_progress(false)
		_assets_import_status_lbl.text = "Bereit. (Aktuell: %s)" % views.theme_loader.original_assets_source_label()
	_assets_import_panel.visible = true
	navigation.backdrop_requested.emit()


func _import_original_assets_zip(zip_path: String) -> void:
	if _assets_import_active or _assets_import_finalizing:
		return
	if _assets_import_panel != null:
		_assets_import_panel.visible = true
		navigation.backdrop_requested.emit()
	_assets_import_active = true
	_assets_import_cancel = false
	_assets_import_started_ms = Time.get_ticks_msec()
	_assets_import_spin_accum = 0.0
	_assets_import_files_done = 0
	_assets_import_files_total = 0
	_assets_import_bytes_done = 0
	_assets_import_bytes_total = 0
	_assets_import_cur_file = ""
	_assets_import_err = ""
	_set_assets_import_busy(true)
	_assets_import_status_lbl.text = "Starte Import von '%s'…" % zip_path.get_file()

	# On Android SAF, `content://` URIs MUST be streamed sequentially once into local app-private storage!
	# Once local (or for direct file paths), Rust `bridge.start_zip_extract()` runs a single-pass O(N) extraction in ~1-2s!
	var needs_stage := zip_path.begins_with("content://")
	if not needs_stage:
		var abs_zip := ProjectSettings.globalize_path(zip_path)
		if not FileAccess.file_exists(abs_zip):
			needs_stage = true
		else:
			zip_path = abs_zip

	if needs_stage:
		_assets_stage_src = FileAccess.open(zip_path, FileAccess.READ)
		if _assets_stage_src == null:
			_assets_import_active = false
			_set_assets_import_busy(false)
			_show_assets_import_progress(false)
			_assets_import_status_lbl.text = "Datei konnte nicht geöffnet werden (Android-Zugriff verweigert). Tipp: Datei über '.zip Datei auswählen (SAF)' oder LAN-URL laden!"
			return
		_assets_stage_out_path = OS.get_user_data_dir().path_join("import_stage.zip")
		_assets_stage_dst = FileAccess.open(_assets_stage_out_path, FileAccess.WRITE)
		if _assets_stage_dst == null:
			_assets_stage_src.close()
			_assets_stage_src = null
			_assets_import_active = false
			_set_assets_import_busy(false)
			_show_assets_import_progress(false)
			_assets_import_status_lbl.text = "Zwischenspeicher in user:// konnte nicht angelegt werden (Speicherplatz prüfen)."
			return
		_assets_import_bytes_total = _assets_stage_src.get_length()
		_assets_import_bytes_done = 0
		_assets_import_cleanup_zip = _assets_stage_out_path
		_assets_import_stage = "stage_copy"
		_assets_import_pct = 1.0
		_show_assets_import_progress(true, "◐ Kopiere Archiv aus Android-Speicher…  0%", 1.0, "0,0 MB gelesen")
		return

	_launch_extract_thread(zip_path)


func _launch_extract_thread(local_zip_path: String) -> void:
	var dest_orig := OS.get_user_data_dir().path_join("original_assets")
	var dest_hd := OS.get_user_data_dir().path_join("original_assets_hd")
	var pct_base := 20.0 if not _assets_stage_out_path.is_empty() else 0.0
	_assets_import_pct_base = pct_base
	_assets_import_stage = "extract"
	_assets_import_pct = maxf(pct_base, 2.0)
	_show_assets_import_progress(true, "◐ Entpacke Original-1997-Assets…", _assets_import_pct, "Analysiere ZIP-Inhaltsverzeichnis…")

	# Prefer native Rust single-pass O(N) buffered ZIP extractor (1000x faster than Godot ZIPReader on Android!)
	if session.bridge != null and session.bridge.has_method("start_zip_extract"):
		if session.bridge.start_zip_extract(local_zip_path, dest_orig, dest_hd):
			_assets_import_use_rust = true
			return

	_assets_import_use_rust = false
	_assets_import_mutex.lock()
	_assets_import_stage = "extract"
	_assets_import_pct = 20.0 if not _assets_stage_out_path.is_empty() else 2.0
	_assets_import_files_done = 0
	_assets_import_files_total = 0
	_assets_import_cur_file = local_zip_path.get_file()
	_assets_import_err = ""
	_assets_import_mutex.unlock()

	_assets_import_thread = Thread.new()
	var err := _assets_import_thread.start(_assets_extract_worker.bind(local_zip_path, dest_orig, dest_hd, pct_base))
	if err != OK:
		_assets_import_thread = null
		# Synchronous fallback if Thread creation is unavailable on an exotic device
		_assets_extract_worker(local_zip_path, dest_orig, dest_hd, pct_base)


func _assets_extract_worker(local_zip_path: String, dest_root: String, hd_root: String, pct_base: float) -> void:
	var zr := ZIPReader.new()
	var err := zr.open(local_zip_path)
	if err != OK:
		_assets_import_mutex.lock()
		_assets_import_stage = "error"
		_assets_import_err = "ZIP konnte nicht geöffnet werden (Fehler %d)." % err
		_assets_import_mutex.unlock()
		return

	DirAccess.make_dir_recursive_absolute(dest_root)
	var all_entries := zr.get_files()
	var entries: PackedStringArray = PackedStringArray()
	for raw_e in all_entries:
		if raw_e.ends_with("/"):
			continue
		var norm := raw_e.replace("\\", "/")
		if norm.contains(".."):
			continue
		entries.append(raw_e)

	var total := entries.size()
	if total == 0:
		zr.close()
		_assets_import_mutex.lock()
		_assets_import_stage = "error"
		_assets_import_err = "Keine Dateien im ZIP-Archiv gefunden."
		_assets_import_mutex.unlock()
		return

	_assets_import_mutex.lock()
	_assets_import_files_total = total
	_assets_import_mutex.unlock()

	var created_dirs: Dictionary = {}
	created_dirs[dest_root] = true
	var extracted := 0
	var pct_span := 94.0 - pct_base

	for i in range(total):
		if _assets_import_cancel:
			break
		var raw_entry := entries[i]
		var rel := raw_entry.replace("\\", "/")
		var out_path := ""
		if rel.begins_with("original_assets_hd/"):
			out_path = hd_root.path_join(rel.substr("original_assets_hd/".length()))
		else:
			if rel.begins_with("original_assets/"):
				rel = rel.substr("original_assets/".length())
			out_path = dest_root.path_join(rel)
		var base_dir := out_path.get_base_dir()
		if not created_dirs.has(base_dir):
			DirAccess.make_dir_recursive_absolute(base_dir)
			created_dirs[base_dir] = true
		var bytes := zr.read_file(raw_entry)
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f != null:
			f.store_buffer(bytes)
			f.close()
			extracted += 1
		if (i % 8) == 0 or i == total - 1:
			_assets_import_mutex.lock()
			_assets_import_files_done = extracted
			_assets_import_pct = pct_base + (float(i + 1) / float(total)) * pct_span
			_assets_import_cur_file = rel
			_assets_import_mutex.unlock()

	zr.close()
	_assets_import_mutex.lock()
	_assets_import_files_done = extracted
	_assets_import_pct = 95.0
	_assets_import_stage = "done" if not _assets_import_cancel else "error"
	if _assets_import_cancel:
		_assets_import_err = "Import abgebrochen."
	_assets_import_mutex.unlock()


func _poll_assets_import(delta: float) -> void:
	const SPIN_FRAMES: PackedStringArray = ["◐", "◓", "◑", "◒"]
	_assets_import_spin_accum += delta
	if _assets_import_spin_accum >= 0.12:
		_assets_import_spin_accum = 0.0
		_assets_import_spin_idx = (_assets_import_spin_idx + 1) % SPIN_FRAMES.size()
	var sp := SPIN_FRAMES[_assets_import_spin_idx]
	var elapsed_s := int((Time.get_ticks_msec() - _assets_import_started_ms) / 1000)
	var time_s = peers.results._format_replay_time(elapsed_s)

	# 1. Live LAN-URL HTTP Download progress
	if _assets_import_downloading and _assets_import_http != null:
		var got := _assets_import_http.get_downloaded_bytes()
		var tot := _assets_import_http.get_body_size()
		var pct := (float(got) / float(tot)) * 100.0 if tot > 0 else fmod(float(elapsed_s) * 12.0, 95.0)
		var detail := "%.1f / %.1f MB · %s" % [float(got) / 1048576.0, float(tot) / 1048576.0, time_s] if tot > 0 else ("%.1f MB geladen · %s" % [float(got) / 1048576.0, time_s])
		_show_assets_import_progress(true, "%s Lade Asset-Paket herunter…  %d%%" % [sp, int(round(pct))], pct, detail)
		return

	if not _assets_import_active:
		return

	# 2. Non-blocking chunked copy for Android SAF `content://` URIs (~12 ms frame budget -> smooth 60 FPS, zero black screen!)
	if _assets_import_stage == "stage_copy":
		if _assets_stage_src == null or _assets_stage_dst == null:
			_assets_import_stage = "error"
			_assets_import_err = "SAF-Lesezugriff unterbrochen."
		else:
			var t0 := Time.get_ticks_msec()
			var chunk_bytes := 1048576  # 1 MB sequential chunks
			var eof_hit := false
			while Time.get_ticks_msec() - t0 < 12:
				var buf := _assets_stage_src.get_buffer(chunk_bytes)
				if buf.is_empty():
					eof_hit = true
					break
				_assets_stage_dst.store_buffer(buf)
				_assets_import_bytes_done += buf.size()
				if _assets_stage_src.eof_reached():
					eof_hit = true
					break
			var ratio := clampf(float(_assets_import_bytes_done) / maxf(float(_assets_import_bytes_total), 1.0), 0.0, 1.0) if _assets_import_bytes_total > 0 else 0.5
			var pct := 1.0 + ratio * 19.0
			var mb_done := float(_assets_import_bytes_done) / 1048576.0
			var mb_tot := float(_assets_import_bytes_total) / 1048576.0
			var det := "%.1f / %.1f MB kopiert · %s" % [mb_done, mb_tot, time_s] if _assets_import_bytes_total > 0 else ("%.1f MB kopiert · %s" % [mb_done, time_s])
			_show_assets_import_progress(true, "%s Kopiere Archiv aus Android-Speicher…  %d%%" % [sp, int(round(pct))], pct, det)
			if eof_hit:
				_assets_stage_src.close()
				_assets_stage_dst.close()
				_assets_stage_src = null
				_assets_stage_dst = null
				_launch_extract_thread(_assets_stage_out_path)
		return

	# 3. Poll background extraction worker (native Rust single-pass O(N) preferred, GDScript Thread fallback)
	var st := ""
	var pct_now := _assets_import_pct
	var done_n := 0
	var tot_n := 0
	var cur_f := ""
	var err_s := ""
	var mb_s := ""

	if _assets_import_use_rust and session.bridge != null and session.bridge.has_method("get_zip_extract_status_json"):
		var raw_st := str(session.bridge.get_zip_extract_status_json())
		var parsed = JSON.parse_string(raw_st) if not raw_st.is_empty() else {}
		if parsed is Dictionary:
			st = str(parsed.get("stage", "extract"))
			done_n = int(parsed.get("done", 0))
			tot_n = int(parsed.get("total", 0))
			cur_f = str(parsed.get("cur_file", ""))
			err_s = str(parsed.get("error", ""))
			var b_done := int(parsed.get("bytes_done", 0))
			if b_done > 0:
				mb_s = " · %.1f MB" % (float(b_done) / 1048576.0)
			var span := 94.0 - _assets_import_pct_base
			pct_now = _assets_import_pct_base + (float(done_n) / maxf(float(tot_n), 1.0)) * span if tot_n > 0 else maxf(_assets_import_pct_base, 2.0)
	else:
		_assets_import_mutex.lock()
		st = _assets_import_stage
		pct_now = _assets_import_pct
		done_n = _assets_import_files_done
		tot_n = _assets_import_files_total
		cur_f = _assets_import_cur_file
		err_s = _assets_import_err
		_assets_import_mutex.unlock()

	if st == "extract":
		var det := "%d / %d Dateien%s · %s · %s" % [done_n, tot_n, mb_s, time_s, cur_f] if tot_n > 0 else ("Öffne Archiv… · %s" % time_s)
		_show_assets_import_progress(true, "%s Entpacke Original-1997-Assets…  %d%%" % [sp, int(round(pct_now))], pct_now, det)
	elif st == "done":
		_assets_import_active = false
		_assets_import_use_rust = false
		if _assets_import_thread != null and _assets_import_thread.is_started():
			_assets_import_thread.wait_to_finish()
		_assets_import_thread = null
		_cleanup_temp_import_zip()
		_finalize_assets_import(done_n)
	elif st == "error":
		_assets_import_active = false
		_assets_import_use_rust = false
		if _assets_import_thread != null and _assets_import_thread.is_started():
			_assets_import_thread.wait_to_finish()
		_assets_import_thread = null
		_cleanup_temp_import_zip()
		_set_assets_import_busy(false)
		_show_assets_import_progress(false)
		_assets_import_status_lbl.text = "✗ " + err_s


func _cleanup_temp_import_zip() -> void:
	if not _assets_import_cleanup_zip.is_empty():
		DirAccess.remove_absolute(_assets_import_cleanup_zip)
		_assets_import_cleanup_zip = ""
	_assets_stage_out_path = ""


func _finalize_assets_import(extracted: int) -> void:
	_assets_import_finalizing = true
	_show_assets_import_progress(true, "◐ Aktiviere Original-1997-Grafik & Audio…  97%", 97.0, "%d Dateien entpackt — lade Manifest & Sound-Katalog…" % extracted)
	await views.canvas_layer.get_tree().process_frame
	await views.canvas_layer.get_tree().process_frame
	if views.theme_loader.reload_original_assets():
		assets_imported.emit()
		_show_assets_import_progress(true, "✓ Import abgeschlossen!  100%", 100.0, "%d Dateien geladen — Original-1997-Theme aktiv." % extracted)
		_assets_import_status_lbl.text = "✓ %d Dateien importiert! Original-1997-Theme aktiv." % extracted
		peers.hud._show_toast("1997-Assets erfolgreich importiert (%d Dateien)!" % extracted)
	else:
		_show_assets_import_progress(false)
		_assets_import_status_lbl.text = "Entpackt (%d Dateien), aber manifest.json fehlt im Archiv!" % extracted
	_assets_import_finalizing = false
	_set_assets_import_busy(false)


# ---------------------------------------------------------------------------
# Artifact Helper, Keybindings, HUD Zoom, Original 1997 Cursors & GitHub Updater
# ---------------------------------------------------------------------------
