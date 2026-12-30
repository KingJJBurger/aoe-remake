extends RefCounted

const UiContext := preload("res://scripts/ui/ui_context.gd")
const PreferenceState := preload("res://scripts/ui/preference_state.gd")
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiPeers := preload("res://scripts/ui/ui_peers.gd")

const MarkdownBBCodeScript := preload("res://scripts/markdown_bbcode.gd")

var ui: UiContext
var session: GameSession
var views: SceneViews
var peers: UiPeers


func _init(p_ui: UiContext, p_session: GameSession, p_views: SceneViews, p_peers: UiPeers) -> void:
	ui = p_ui
	session = p_session
	views = p_views
	peers = p_peers


var _last_release_markdown: String:
	get: return ui.preferences.last_release_markdown
	set(value): ui.preferences.last_release_markdown = value
# GitHub Update Checker & Updater state
var _update_http: HTTPRequest
var _update_dl_http: HTTPRequest
var _update_status_lbl: Label:
	get: return ui.preferences.update_status_lbl
	set(value): ui.preferences.update_status_lbl = value
var _update_notes_rtl: RichTextLabel:
	get: return ui.preferences.update_notes_rtl
	set(value): ui.preferences.update_notes_rtl = value
var _update_check_btn: Button:
	get: return ui.preferences.update_check_btn
	set(value): ui.preferences.update_check_btn = value
var _update_dl_btn: Button:
	get: return ui.preferences.update_dl_btn
	set(value): ui.preferences.update_dl_btn = value
var _update_open_btn: Button:
	get: return ui.preferences.update_open_btn
	set(value): ui.preferences.update_open_btn = value
var _update_progress: ProgressBar:
	get: return ui.preferences.update_progress
	set(value): ui.preferences.update_progress = value
var _latest_release_tag: String = ""
var _latest_release_url: String:
	get: return ui.preferences.latest_release_url
	set(value): ui.preferences.latest_release_url = value
var _latest_asset_url: String = ""
var _latest_asset_name: String = ""
var _update_downloading: bool = false
const GITHUB_REPO := PreferenceState.GITHUB_REPO
const GITHUB_RELEASES_API := "https://api.github.com/repos/KingJJBurger/aoe-remake/releases/latest"

func _setup_github_updater_nodes() -> void:
	if _update_http == null:
		_update_http = HTTPRequest.new()
		_update_http.request_completed.connect(_on_github_release_checked)
		views.canvas_layer.add_child(_update_http)
	if _update_dl_http == null:
		_update_dl_http = HTTPRequest.new()
		_update_dl_http.request_completed.connect(_on_github_update_downloaded)
		views.canvas_layer.add_child(_update_dl_http)


func _check_for_github_updates(silent: bool) -> void:
	if _update_http == null:
		_setup_github_updater_nodes()
	if not silent and _update_status_lbl != null:
		_update_status_lbl.text = "Suche auf GitHub (%s) nach neuer Version..." % GITHUB_REPO
	if _update_check_btn != null:
		_update_check_btn.disabled = true
	var hdrs := PackedStringArray([
		"Accept: application/vnd.github+json",
		"User-Agent: AoE-Remake-Updater/" + session.app_version(),
	])
	var err := _update_http.request(GITHUB_RELEASES_API, hdrs)
	if err != OK:
		if _update_check_btn != null:
			_update_check_btn.disabled = false
		if not silent and _update_status_lbl != null:
			_update_status_lbl.text = "Update-Prüfung konnte nicht gestartet werden (Fehler %d)." % err


static func _parse_semver(tag: String) -> Array[int]:
	var clean := tag.strip_edges().lstrip("vV")
	var dash := clean.find("-")
	if dash >= 0:
		clean = clean.substr(0, dash)
	var parts := clean.split(".")
	var nums: Array[int] = [0, 0, 0]
	for i in range(mini(3, parts.size())):
		if parts[i].is_valid_int():
			nums[i] = int(parts[i])
	return nums


static func _is_newer_version(remote_tag: String, local_ver: String) -> bool:
	var r := _parse_semver(remote_tag)
	var l := _parse_semver(local_ver)
	for i in range(3):
		if r[i] > l[i]:
			return true
		if r[i] < l[i]:
			return false
	return false


func _pick_platform_release_asset(assets: Array) -> Dictionary:
	var want_linux := OS.has_feature("linux") and not OS.has_feature("android")
	var want_win := OS.has_feature("windows")
	var want_android := OS.has_feature("android")
	for a in assets:
		if not (a is Dictionary):
			continue
		var nm := str(a.get("name", "")).to_lower()
		if nm.contains("original") or nm.contains("assets-addon"):
			continue
		if want_linux and (nm.ends_with(".appimage") or nm.ends_with(".tar.gz") or nm.contains("linux")):
			return a
		if want_win and (nm.ends_with(".msi") or nm.ends_with(".exe") or nm.ends_with(".zip")) and (nm.contains("win") or nm.contains("x64")):
			return a
		if want_android and nm.ends_with(".apk"):
			return a
	for a in assets:
		if a is Dictionary and not str(a.get("name", "")).to_lower().contains("original"):
			return a
	return {}


func _render_update_notes_markdown() -> void:
	if _update_notes_rtl == null:
		return
	var md := _last_release_markdown if not _last_release_markdown.is_empty() else "Klicke auf **Nach Updates suchen**, um die neueste Version von GitHub abzurufen."
	_update_notes_rtl.text = MarkdownBBCodeScript.to_bbcode(md, views.theme_loader.is_sandstone_hud())


func _on_github_release_checked(result: int, code: int, _hdrs: PackedStringArray, body: PackedByteArray) -> void:
	if _update_check_btn != null:
		_update_check_btn.disabled = false
	if result != HTTPRequest.RESULT_SUCCESS or code >= 400:
		if _update_status_lbl != null:
			_update_status_lbl.text = "GitHub nicht erreichbar oder noch kein Release veröffentlicht (HTTP %d)." % code
		return
	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if not (parsed is Dictionary):
		if _update_status_lbl != null:
			_update_status_lbl.text = "Unerwartete Antwort von GitHub."
		return
	_latest_release_tag = str(parsed.get("tag_name", ""))
	_latest_release_url = str(parsed.get("html_url", "https://github.com/%s/releases" % GITHUB_REPO))
	var release_body := str(parsed.get("body", "")).strip_edges()
	var assets: Array = parsed.get("assets", [])
	var chosen := _pick_platform_release_asset(assets)
	_latest_asset_url = str(chosen.get("browser_download_url", ""))
	_latest_asset_name = str(chosen.get("name", ""))

	var local_ver = session.app_version()
	var newer := _is_newer_version(_latest_release_tag, local_ver)
	_last_release_markdown = "## GitHub-Release %s\n**Paket:** `%s`\n\n---\n\n%s" % [
		_latest_release_tag if not _latest_release_tag.is_empty() else "unbekannt",
		_latest_asset_name if not _latest_asset_name.is_empty() else "(kein Plattform-Asset)",
		release_body if not release_body.is_empty() else "Keine Release-Notizen hinterlegt.",
	]
	_render_update_notes_markdown()
	if newer:
		if _update_status_lbl != null:
			_update_status_lbl.text = "✓ Neues Update verfügbar: %s (aktuell: v%s)!" % [_latest_release_tag, local_ver]
		if _update_dl_btn != null:
			_update_dl_btn.visible = not _latest_asset_url.is_empty()
			if OS.has_feature("android"):
				_update_dl_btn.text = "⬇ APK im Browser laden (%s)" % _latest_release_tag
			else:
				_update_dl_btn.text = "⬇ Update %s herunterladen" % _latest_release_tag
		if peers.menu_screens._menu_update_btn != null:
			peers.menu_screens._menu_update_btn.text = "⬇ Update %s verfügbar" % _latest_release_tag
			peers.menu_screens._menu_update_btn.visible = true
	else:
		if _update_status_lbl != null:
			_update_status_lbl.text = "✓ Du spielst bereits die neueste Version (v%s, GitHub: %s)." % [local_ver, _latest_release_tag]
		if _update_dl_btn != null:
			_update_dl_btn.visible = not _latest_asset_url.is_empty()
			if OS.has_feature("android"):
				_update_dl_btn.text = "⬇ %s APK im Browser laden" % _latest_release_tag
			else:
				_update_dl_btn.text = "⬇ %s erneut laden" % _latest_release_tag


func _start_github_update_download() -> void:
	if _latest_asset_url.is_empty() or _update_downloading:
		return
	# On Android, app-private user://updates/ cannot be opened directly by the system package
	# installer without a FileProvider + REQUEST_INSTALL_PACKAGES permission. Opening the direct
	# GitHub APK download URL in the system browser downloads into public Downloads/ so the user
	# can tap the download notification to install/update in-place!
	if OS.has_feature("android"):
		var target_url := _latest_asset_url if not _latest_asset_url.is_empty() else _latest_release_url
		var open_err := OS.shell_open(target_url)
		if open_err != OK and not _latest_release_url.is_empty() and target_url != _latest_release_url:
			open_err = OS.shell_open(_latest_release_url)
		if _update_progress != null:
			_update_progress.visible = false
		if _update_status_lbl != null:
			if open_err == OK:
				_update_status_lbl.text = "✓ APK-Download im Browser gestartet (%s).\nNach dem Download auf die Benachrichtigung tippen, um direkt zu aktualisieren!" % _latest_asset_name
			else:
				_update_status_lbl.text = "Browser konnte nicht geöffnet werden — bitte auf GitHub laden:\n%s" % _latest_release_url
		return
	var upd_dir := OS.get_user_data_dir().path_join("updates")
	DirAccess.make_dir_recursive_absolute(upd_dir)
	var fname := _latest_asset_name if not _latest_asset_name.is_empty() else "aoe_update.bin"
	var out_path := upd_dir.path_join(fname)
	_update_dl_http.download_file = out_path
	_update_downloading = true
	if _update_progress != null:
		_update_progress.value = 0.0
		_update_progress.visible = true
	if _update_dl_btn != null:
		_update_dl_btn.disabled = true
	if _update_status_lbl != null:
		_update_status_lbl.text = "Lade %s von GitHub herunter..." % fname
	var hdrs := PackedStringArray(["User-Agent: AoE-Remake-Updater/" + session.app_version()])
	var err := _update_dl_http.request(_latest_asset_url, hdrs)
	if err != OK:
		_update_downloading = false
		if _update_dl_btn != null:
			_update_dl_btn.disabled = false
		if _update_status_lbl != null:
			_update_status_lbl.text = "Download konnte nicht gestartet werden (Code %d)." % err


func _on_github_update_downloaded(result: int, code: int, _hdrs: PackedStringArray, _body: PackedByteArray) -> void:
	_update_downloading = false
	if _update_dl_btn != null:
		_update_dl_btn.disabled = false
	if result != HTTPRequest.RESULT_SUCCESS or code >= 400:
		if _update_status_lbl != null:
			_update_status_lbl.text = "Download fehlgeschlagen (HTTP %d, Result %d)." % [code, result]
		return
	if _update_progress != null:
		_update_progress.value = 100.0
	var dl_path := _update_dl_http.download_file
	var stage_dir := OS.get_user_data_dir().path_join("updates/staged_" + _latest_release_tag.replace("/", "_"))
	DirAccess.make_dir_recursive_absolute(stage_dir)

	if OS.has_feature("linux") and not OS.has_feature("android") and dl_path.to_lower().ends_with(".appimage"):
		OS.execute("chmod", PackedStringArray(["+x", dl_path]))
		if _update_status_lbl != null:
			_update_status_lbl.text = "✓ AppImage heruntergeladen & ausführbar gemacht:\n%s" % dl_path
		OS.shell_open("file://" + dl_path.get_base_dir())
		return
	elif OS.has_feature("linux") and not OS.has_feature("android") and dl_path.ends_with(".tar.gz"):
		var out_arr := []
		var rc := OS.execute("tar", PackedStringArray(["-xzf", dl_path, "-C", stage_dir]), out_arr, true)
		if rc == 0:
			var exe_dir := OS.get_executable_path().get_base_dir()
			if not OS.has_feature("editor") and DirAccess.dir_exists_absolute(exe_dir):
				var helper_sh := OS.get_user_data_dir().path_join("updates/apply_update.sh")
				var f := FileAccess.open(helper_sh, FileAccess.WRITE)
				if f != null:
					f.store_string("#!/usr/bin/env bash\nsleep 1\ncp -rf \"%s\"/* \"%s\"/ 2>/dev/null || true\nexec \"%s\" &\n" % [stage_dir, exe_dir, OS.get_executable_path()])
					f.close()
					OS.execute("chmod", PackedStringArray(["+x", helper_sh]))
					OS.create_process("/bin/bash", PackedStringArray([helper_sh]))
					if _update_status_lbl != null:
						_update_status_lbl.text = "✓ Update entpackt — Spiel startet neu..."
					views.canvas_layer.get_tree().quit()
					return
			if _update_status_lbl != null:
				_update_status_lbl.text = "✓ Update heruntergeladen & entpackt nach:\n%s" % stage_dir
			OS.shell_open("file://" + stage_dir)
			return
	elif OS.has_feature("windows") and dl_path.to_lower().ends_with(".msi"):
		# Ensure HTTPRequest releases the download file handle before Windows Installer opens it!
		_update_dl_http.download_file = ""
		var valid_msi := false
		if FileAccess.file_exists(dl_path):
			var mf := FileAccess.open(dl_path, FileAccess.READ)
			if mf != null:
				var mlen := mf.get_length()
				var hdr := mf.get_buffer(4)
				mf.close()
				# Valid Windows Installer (.msi) is an OLE Compound File starting with D0 CF 11 E0
				valid_msi = mlen >= 65536 and hdr.size() == 4 and hdr[0] == 0xD0 and hdr[1] == 0xCF and hdr[2] == 0x11 and hdr[3] == 0xE0
		if not valid_msi:
			if _update_status_lbl != null:
				_update_status_lbl.text = "Fehler: Geladene MSI-Datei ist unvollständig oder ungültig — bitte über GitHub laden."
			if not _latest_release_url.is_empty():
				OS.shell_open(_latest_release_url)
			return
		# Windows msiexec.exe REQUIRES native backslashes (\) instead of forward slashes (/)!
		var win_path := ProjectSettings.globalize_path(dl_path).replace("/", "\\")
		if _update_status_lbl != null:
			_update_status_lbl.text = "✓ MSI-Installer geladen — starte Installation...\n(%s)" % win_path
		var pid := OS.create_process("msiexec.exe", PackedStringArray(["/i", win_path]))
		if pid <= 0:
			OS.shell_open(win_path)
		return
	elif OS.has_feature("windows") and dl_path.ends_with(".zip"):
		var zr := ZIPReader.new()
		if zr.open(dl_path) == OK:
			for raw_entry in zr.get_files():
				if raw_entry.ends_with("/") or raw_entry.contains(".."):
					continue
				var out_p := stage_dir.path_join(raw_entry.replace("\\", "/"))
				DirAccess.make_dir_recursive_absolute(out_p.get_base_dir())
				var wf := FileAccess.open(out_p, FileAccess.WRITE)
				if wf != null:
					wf.store_buffer(zr.read_file(raw_entry))
					wf.close()
			zr.close()
			if _update_status_lbl != null:
				_update_status_lbl.text = "✓ Update entpackt nach: %s (bitte Installer/neue .exe starten)" % stage_dir
			OS.shell_open(stage_dir)
			return
	elif OS.has_feature("android") and dl_path.ends_with(".apk"):
		if _update_status_lbl != null:
			_update_status_lbl.text = "✓ APK geladen: %s — öffne GitHub/Installer..." % dl_path
		OS.shell_open(_latest_release_url if not _latest_release_url.is_empty() else dl_path)
		return

	if _update_status_lbl != null:
		_update_status_lbl.text = "✓ Update gespeichert: %s" % dl_path
	OS.shell_open(dl_path.get_base_dir())
