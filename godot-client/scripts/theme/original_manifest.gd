extends RefCounted

static func _detect_and_load_original_assets(loader) -> void:
	var candidates: Array[Dictionary] = []

	# 1. Explicit CLI override: --original-assets=/path/to/original_assets
	var all_args: PackedStringArray = OS.get_cmdline_user_args()
	all_args.append_array(OS.get_cmdline_args())
	for arg in all_args:
		if arg.begins_with("--original-assets="):
			var custom := arg.substr("--original-assets=".length()).strip_edges()
			if not custom.is_empty():
				candidates.append({"path": custom, "external": true})

	# 2. External folder placed right next to the binary (Windows .exe / Linux .x86_64)
	var exe_dir := OS.get_executable_path().get_base_dir()
	if not exe_dir.is_empty() and not OS.has_feature("editor"):
		candidates.append({"path": exe_dir.path_join("original_assets"), "external": true})
		candidates.append({"path": exe_dir.path_join("assets/themes/original"), "external": true})

	# 3. Current working directory (handy when launching from a folder or script)
	var cwd_da := DirAccess.open(".")
	if cwd_da != null:
		var cwd := cwd_da.get_current_dir()
		if not cwd.is_empty():
			candidates.append({"path": cwd.path_join("original_assets"), "external": true})

	# 4. Godot user data directory (Desktop user:// & Android internal app files)
	var user_dir := OS.get_user_data_dir()
	if not user_dir.is_empty():
		candidates.append({"path": user_dir.path_join("original_assets"), "external": true})

	# 5. Android USB-accessible app-specific external files directory (no root/permissions needed)
	if OS.has_feature("android"):
		candidates.append({"path": "/storage/emulated/0/Android/data/com.kingjjburger.aoeremake/files/original_assets", "external": true})
		candidates.append({"path": "/sdcard/Android/data/com.kingjjburger.aoeremake/files/original_assets", "external": true})
		var docs_dir := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
		if not docs_dir.is_empty():
			candidates.append({"path": docs_dir.path_join("AoE-Original-Assets"), "external": true})

	# 6. Embedded fallback (Godot Editor or legacy all-in-one dev build)
	candidates.append({"path": "res://assets/themes/original", "external": false})

	for cand in candidates:
		var base: String = str(cand["path"]).rstrip("/")
		if base.is_empty():
			continue
		var manifest_path := base + "/manifest.json"
		if loader._try_load_manifest_exact(loader.THEME_ORIGINAL, manifest_path):
			loader.original_assets_root = base + "/"
			loader.original_assets_is_external = bool(cand["external"])
			loader.has_original_assets = true
			return

	loader.original_assets_root = ""
	loader.original_assets_is_external = false
	loader.has_original_assets = false


static func _detect_and_load_original_hd_assets(loader) -> void:
	var candidates: PackedStringArray = []

	var all_args: PackedStringArray = OS.get_cmdline_user_args()
	all_args.append_array(OS.get_cmdline_args())
	for arg in all_args:
		if arg.begins_with("--original-hd-assets="):
			var custom := arg.substr("--original-hd-assets=".length()).strip_edges()
			if not custom.is_empty():
				candidates.append(custom)

	var exe_dir := OS.get_executable_path().get_base_dir()
	if not exe_dir.is_empty() and not OS.has_feature("editor"):
		candidates.append(exe_dir.path_join("original_assets_hd"))
		candidates.append(exe_dir.path_join("assets/themes/original_hd"))

	var cwd_da := DirAccess.open(".")
	if cwd_da != null:
		var cwd := cwd_da.get_current_dir()
		if not cwd.is_empty():
			candidates.append(cwd.path_join("original_assets_hd"))

	var user_dir := OS.get_user_data_dir()
	if not user_dir.is_empty():
		candidates.append(user_dir.path_join("original_assets_hd"))

	if not loader.original_assets_root.is_empty():
		var orig_parent = loader.original_assets_root.rstrip("/").get_base_dir()
		if not orig_parent.is_empty():
			candidates.append(orig_parent.path_join("original_assets_hd"))
			candidates.append(orig_parent.path_join("original_hd"))

	if OS.has_feature("android"):
		candidates.append("/storage/emulated/0/Android/data/com.kingjjburger.aoeremake/files/original_assets_hd")
		candidates.append("/sdcard/Android/data/com.kingjjburger.aoeremake/files/original_assets_hd")
		var docs_dir := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
		if not docs_dir.is_empty():
			candidates.append(docs_dir.path_join("AoE-Original-Assets/original_assets_hd"))

	candidates.append("res://assets/themes/original_hd")

	const MARKERS: PackedStringArray = [
		"hud_mid_hd_s0.png",
		"hud_top_s0.png",
		"manifest_hd.json",
		"building_town_center_age0.png",
		"sheet_unit_villager.png",
	]
	for raw in candidates:
		var base := raw.rstrip("/")
		if base.is_empty():
			continue
		for mk in MARKERS:
			if FileAccess.file_exists(base + "/" + mk):
				loader.original_hd_assets_root = base + "/"
				loader.has_original_hd_assets = true
				loader.original_hd_scale = 4.0
				var mhd_path := base + "/manifest_hd.json"
				if FileAccess.file_exists(mhd_path):
					var parsed = JSON.parse_string(FileAccess.get_file_as_string(mhd_path))
					if parsed is Dictionary and parsed.has("scale"):
						loader.original_hd_scale = maxf(float(parsed["scale"]), 1.0)
				return

	loader.original_hd_assets_root = ""
	loader.has_original_hd_assets = false
	loader.original_hd_scale = 4.0


static func _resolve_orig_file(loader, rel_path: String) -> String:
	if loader.active_theme == loader.THEME_ORIGINAL_HD and not loader.original_hd_assets_root.is_empty():
		var hd_p = loader.original_hd_assets_root + rel_path
		if FileAccess.file_exists(hd_p):
			return hd_p
	return loader.original_assets_root + rel_path


static func _is_orig_dir(loader, dir: String) -> bool:
	return (not loader.original_assets_root.is_empty() and dir == loader.original_assets_root) or (not loader.original_hd_assets_root.is_empty() and dir == loader.original_hd_assets_root)


static func _try_load_manifest_exact(loader, theme_key: String, path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var txt := FileAccess.get_file_as_string(path)
	if txt.is_empty():
		return false
	var parsed = JSON.parse_string(txt)
	if parsed is Dictionary and not parsed.is_empty():
		loader._manifests[theme_key] = parsed
		return true
	return false


static func _load_manifest(loader, theme_key: String, res_path: String) -> void:
	var txt := ""
	if FileAccess.file_exists(res_path):
		txt = FileAccess.get_file_as_string(res_path)
	elif OS.has_feature("editor"):
		var abs_path := ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			txt = FileAccess.get_file_as_string(abs_path)
	if txt.is_empty():
		return
	var parsed = JSON.parse_string(txt)
	if parsed is Dictionary:
		loader._manifests[theme_key] = parsed


## Loads an authentic HUD icon (`res_wood`, `bldg_house`, `unit_villager`, `cmd_attack`, `trade_wood_gold`, etc.).
static func get_icon(loader, icon_key: String) -> Texture2D:
	if icon_key.is_empty():
		return null
	if icon_key.begins_with("trade_"):
		var parts := icon_key.split("_")
		if parts.size() >= 3:
			return loader.get_trade_icon(parts[1], parts[2])
	var ckey := ("hd:" if loader.is_original_hd() else "sd:") + icon_key
	if loader._icon_cache.has(ckey):
		return loader._icon_cache[ckey]
	var tex: Texture2D = null
	if loader.has_original_assets and not loader.original_assets_root.is_empty():
		var is_hd_icon := false
		if loader.is_original_hd() and not loader.original_hd_assets_root.is_empty():
			var hd_p = loader.original_hd_assets_root + "icons/%s.png" % icon_key
			if FileAccess.file_exists(hd_p):
				tex = loader._load_png_texture(hd_p)
				is_hd_icon = tex != null
		if tex == null:
			tex = loader._load_png_texture(loader.original_assets_root + "icons/%s.png" % icon_key)
		# Guard against uncropped 800x600 INTERFAC.DRS #50729 tech icons (e.g. Small Wall, Siegecraft, Astrology)
		if tex != null and icon_key.begins_with("tech_") and tex.get_width() >= 400 and tex.get_height() >= 300:
			var raw_img := tex.get_image()
			if raw_img != null and not raw_img.is_empty():
				var crop_sz := 200 if is_hd_icon else 50
				var sub := raw_img.get_region(Rect2i(0, 0, mini(crop_sz, raw_img.get_width()), mini(crop_sz, raw_img.get_height())))
				tex = ImageTexture.create_from_image(sub)
	if tex == null and icon_key.begins_with("stat_"):
		tex = loader._make_procedural_stat_icon(icon_key)
	loader._icon_cache[ckey] = tex
	return tex
