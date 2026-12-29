class_name ThemeLoader
extends RefCounted

const UiThemeProviderScript = preload("res://scripts/ui_theme_provider.gd")

## Interchangeable ThemeLoader supporting live runtime switching:
## - `original_1997`: Local BYOA extracted Age of Empires (1997) DRS/SLP graphics + 4-Age buildings + animated sheets
## - `0ad_ancient`: Authentic 0 A.D. (Wildfire Games, CC-BY-SA 3.0) pre-rendered 2:1 isometric sprites & 4x4 sheets
## - `hq_generated`: Nano Banana Enhanced painted ancient-world sprites & 4-Age buildings
## - `pixel_classic`: Crisp procedural Nearest-Neighbor sprites from Rust `aoe-assets`

const THEME_ORIGINAL := "original_1997"
const THEME_ORIGINAL_HD := "original_1997_hd"
const THEME_0AD := "0ad_ancient"  # Deprecated graphic theme alias -> redirects to THEME_HQ
const THEME_HQ := "hq_generated"
const THEME_PIXEL_CLASSIC := "pixel_classic"

var active_theme: String = THEME_HQ
var hud_style: String = "auto"  # "auto", "original_1997", "modern_dark"
var _tile_cache: Dictionary = {}
var _tile_image_cache: Dictionary = {}
var _sprite_cache: Dictionary = {}
var _sheet_cache: Dictionary = {}
var _backdrop_cache: Dictionary = {}
var _atlas_cache: Dictionary = {}
var _icon_cache: Dictionary = {}
var _fx_cache: Dictionary = {}
var _decay_cache: Dictionary = {}
var _cursor_cache: Dictionary = {}
var _manifests: Dictionary = {}
var has_original_assets: bool = false
var original_assets_root: String = ""
var original_assets_is_external: bool = false
var has_original_hd_assets: bool = false
var original_hd_assets_root: String = ""
var original_hd_scale: float = 4.0

const TILE_FILENAMES := {
	0: "tile_grass.png",
	1: "tile_dirt.png",
	2: "tile_sand.png",
	3: "tile_water.png",
	4: "tile_forest_floor.png",
	5: "tile_shallows.png",
}

const SPRITE_STEMS := {
	# Units (100..124)
	100: "unit_villager",
	101: "unit_clubman",
	102: "unit_axeman",
	103: "unit_bowman",
	104: "unit_scout",
	105: "unit_swordsman",
	106: "unit_cavalry",
	107: "unit_slinger",
	108: "unit_hoplite",
	109: "unit_priest",
	110: "unit_catapult",
	111: "unit_ballista",
	112: "unit_composite_bowman",
	113: "unit_chariot",
	114: "unit_chariot_archer",
	115: "unit_horse_archer",
	116: "unit_war_elephant",
	117: "unit_fishing_boat",
	118: "unit_trade_boat",
	119: "unit_war_galley",
	120: "unit_trireme",
	121: "unit_transport_ship",
	122: "unit_bigdaddy",
	123: "unit_photon_man",
	124: "unit_nuke_trooper",
	125: "unit_big_momma",
	126: "unit_stormbilly",
	127: "unit_pow",
	128: "unit_saint_francis",
	129: "unit_dragon_bird",
	130: "unit_laser_bear",
	131: "unit_camel_rider",
	132: "unit_elephant_archer",
	133: "unit_catapult_trireme",
	# Buildings (200..216 + 299 foundation)
	200: "building_town_center",
	201: "building_house",
	202: "building_granary",
	203: "building_storage_pit",
	204: "building_barracks",
	205: "building_archery_range",
	206: "building_stable",
	207: "building_watch_tower",
	208: "building_market",
	209: "building_farm",
	210: "building_stone_wall",
	211: "building_temple",
	212: "building_academy",
	213: "building_siege_workshop",
	214: "building_government_center",
	215: "building_wonder",
	216: "building_dock",
	299: "building_foundation",
	# Resources, Wildlife & Map Objectives (300..308)
	300: "resource_berry_bush",
	301: "resource_tree",
	302: "resource_gold_mine",
	303: "resource_stone_mine",
	304: "resource_gazelle",
	305: "resource_elephant",
	306: "resource_fish",
	307: "building_farm",
	308: "map_artifact",
	309: "resource_lion",
	310: "resource_tree_stump",
	311: "map_ruin",
	312: "rubble_2x2",
	313: "resource_crocodile",
	314: "resource_whale",
}


func _init() -> void:
	_detect_and_load_original_assets()
	_detect_and_load_original_hd_assets()
	_load_manifest(THEME_0AD, "res://assets/themes/0ad/manifest.json")
	if has_original_assets:
		active_theme = THEME_ORIGINAL


func _detect_and_load_original_assets() -> void:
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
		if _try_load_manifest_exact(THEME_ORIGINAL, manifest_path):
			original_assets_root = base + "/"
			original_assets_is_external = bool(cand["external"])
			has_original_assets = true
			return

	original_assets_root = ""
	original_assets_is_external = false
	has_original_assets = false


func _detect_and_load_original_hd_assets() -> void:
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

	if not original_assets_root.is_empty():
		var orig_parent := original_assets_root.rstrip("/").get_base_dir()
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
				original_hd_assets_root = base + "/"
				has_original_hd_assets = true
				original_hd_scale = 4.0
				var mhd_path := base + "/manifest_hd.json"
				if FileAccess.file_exists(mhd_path):
					var parsed = JSON.parse_string(FileAccess.get_file_as_string(mhd_path))
					if parsed is Dictionary and parsed.has("scale"):
						original_hd_scale = maxf(float(parsed["scale"]), 1.0)
				return

	original_hd_assets_root = ""
	has_original_hd_assets = false
	original_hd_scale = 4.0


func _resolve_orig_file(rel_path: String) -> String:
	if active_theme == THEME_ORIGINAL_HD and not original_hd_assets_root.is_empty():
		var hd_p := original_hd_assets_root + rel_path
		if FileAccess.file_exists(hd_p):
			return hd_p
	return original_assets_root + rel_path


func _is_orig_dir(dir: String) -> bool:
	return (not original_assets_root.is_empty() and dir == original_assets_root) or (not original_hd_assets_root.is_empty() and dir == original_hd_assets_root)


func _try_load_manifest_exact(theme_key: String, path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var txt := FileAccess.get_file_as_string(path)
	if txt.is_empty():
		return false
	var parsed = JSON.parse_string(txt)
	if parsed is Dictionary and not parsed.is_empty():
		_manifests[theme_key] = parsed
		return true
	return false


func get_original_intro_video_path() -> String:
	if not original_assets_root.is_empty():
		var rels: PackedStringArray = ["video/intro_original.ogv", "intro_original.ogv"]
		for rel in rels:
			var p: String = original_assets_root + rel
			if FileAccess.file_exists(p):
				return p
	const EMBEDDED_VIDEO := "res://assets/video/intro_original.ogv"
	if ResourceLoader.exists(EMBEDDED_VIDEO) or FileAccess.file_exists(EMBEDDED_VIDEO):
		return EMBEDDED_VIDEO
	return ""


func get_hq_intro_video_path() -> String:
	const HQ_VIDEO := "res://assets/video/intro_hq.ogv"
	if ResourceLoader.exists(HQ_VIDEO) or FileAccess.file_exists(HQ_VIDEO):
		return HQ_VIDEO
	return ""


func get_intro_video_path() -> String:
	if is_original():
		var orig := get_original_intro_video_path()
		if not orig.is_empty():
			return orig
	var hq := get_hq_intro_video_path()
	if not hq.is_empty():
		return hq
	return get_original_intro_video_path()


func is_sandstone_hud() -> bool:
	return UiThemeProviderScript.resolve_is_light(active_theme, hud_style)


func is_light_ui_theme() -> bool:
	return UiThemeProviderScript.resolve_is_light(active_theme, hud_style)


## Maps a civilization name to its exact EMPIRES.DAT / EMPIRES.EXE (`0x43dd95`) HUD style index `0..3`:
## 0 = Egyptian Sandstone, 1 = Greek Marble, 2 = Babylonian Dark Lions, 3 = Asian Wood & Rivets.
func hud_style_index_for_civ(civ_name: String) -> int:
	match civ_name:
		"Egyptian", "Assyrian", "Sumerian":
			return 0
		"Greek", "Minoan", "Phoenician", "Roman", "Carthaginian", "Macedonian":
			return 1
		"Babylonian", "Hittite", "Persian", "Palmyran":
			return 2
		"Shang", "Yamato", "Choson":
			return 3
		_:
			return 0


## Returns the authentic original 1997 HUD style index (`0..3`) for the active civilization.
func resolve_original_hud_style_index(civ_name: String) -> int:
	return hud_style_index_for_civ(civ_name)


## Loads a style-specific original 1997 HUD texture (`hud_top_s0..s3`, `hud_bottom_s0..s3`, `hud_btn_s0..s3`, `hud_btn_s0..s3_pressed`) with fallback to Style 0.
func get_hud_style_texture(kind: String, style_idx: int) -> Texture2D:
	var si := clampi(style_idx, 0, 3)
	var name_styled := ""
	var name_fallback := ""
	match kind:
		"top":
			name_styled = "hud_top_s%d" % si
			name_fallback = "hud_top_1997"
		"bottom":
			name_styled = "hud_bottom_s%d" % si
			name_fallback = "hud_bottom_1997"
		"btn":
			name_styled = "hud_btn_s%d" % si
			name_fallback = "hud_btn_1997"
		"btn_pressed":
			name_styled = "hud_btn_s%d_pressed" % si
			name_fallback = "hud_btn_1997_pressed"
		_:
			return get_hud_texture(kind)
	var tex := get_hud_texture(name_styled)
	return tex if tex != null else get_hud_texture(name_fallback)


func reload_original_assets() -> bool:
	clear_cache()
	has_original_assets = false
	original_assets_root = ""
	original_assets_is_external = false
	has_original_hd_assets = false
	original_hd_assets_root = ""
	_detect_and_load_original_assets()
	_detect_and_load_original_hd_assets()
	if has_original_assets:
		set_theme(THEME_ORIGINAL)
	return has_original_assets


func get_hud_texture(hud_name: String) -> Texture2D:
	if not has_original_assets or original_assets_root.is_empty():
		return null
	if is_original_hd() and not original_hd_assets_root.is_empty():
		var hd_p := original_hd_assets_root.path_join(hud_name + ".png")
		if FileAccess.file_exists(hd_p):
			return _load_png_texture(hd_p)
	var p := original_assets_root.path_join(hud_name + ".png")
	return _load_png_texture(p)


## Loads a dedicated 4x HD HUD slice (`hud_mid_hd_s0..s3`, `hud_left_hd_s0..s3`, `hud_right_hd_s0..s3`, `hud_top_s0..s3`) from `original_assets_hd/`.
func get_hud_hd_slice(kind: String, style_idx: int) -> Texture2D:
	if original_hd_assets_root.is_empty():
		return null
	var si := clampi(style_idx, 0, 3)
	var fname := ""
	match kind:
		"mid": fname = "hud_mid_hd_s%d.png" % si
		"left": fname = "hud_left_hd_s%d.png" % si
		"right": fname = "hud_right_hd_s%d.png" % si
		"top": fname = "hud_top_s%d.png" % si
		_: return null
	var p := original_hd_assets_root.path_join(fname)
	return _load_png_texture(p) if FileAccess.file_exists(p) else null


func original_assets_source_label() -> String:
	if not has_original_assets:
		return "Nicht installiert (externer Ordner 'original_assets/' nicht gefunden)"
	var hd_hint := " + HD-4× (%s)" % original_hd_assets_root.rstrip("/") if has_original_hd_assets else ""
	if original_assets_is_external:
		return "Extern geladen (%s)%s" % [original_assets_root.rstrip("/"), hd_hint]
	return "Eingebettet (Editor/Dev)%s" % hd_hint


func _load_manifest(theme_key: String, res_path: String) -> void:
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
		_manifests[theme_key] = parsed


func available_themes() -> Array[String]:
	var list: Array[String] = []
	if has_original_assets:
		list.append(THEME_ORIGINAL)
		list.append(THEME_ORIGINAL_HD)
	list.append(THEME_HQ)
	list.append(THEME_PIXEL_CLASSIC)
	return list


func set_theme(theme_key: String) -> String:
	if theme_key == THEME_0AD:
		theme_key = THEME_HQ
	if (theme_key == THEME_ORIGINAL or theme_key == THEME_ORIGINAL_HD) and not has_original_assets:
		theme_key = THEME_HQ
	active_theme = theme_key
	clear_cache()
	return active_theme


func toggle_theme() -> String:
	var themes := available_themes()
	var idx := themes.find(active_theme)
	if idx < 0:
		active_theme = themes[0]
	else:
		active_theme = themes[(idx + 1) % themes.size()]
	clear_cache()
	return active_theme


func theme_display_label() -> String:
	match active_theme:
		THEME_ORIGINAL: return "Theme: Original AoE (1997)"
		THEME_ORIGINAL_HD: return "Theme: Original AoE HD (4×)"
		THEME_HQ: return "Theme: Enhanced HQ"
		_: return "Theme: Classic Pixel"


func clear_cache() -> void:
	_tile_cache.clear()
	_tile_image_cache.clear()
	_sprite_cache.clear()
	_sheet_cache.clear()
	_backdrop_cache.clear()
	_atlas_cache.clear()
	_icon_cache.clear()
	_fx_cache.clear()
	_decay_cache.clear()
	_cursor_cache.clear()


func is_smooth_filtered() -> bool:
	return active_theme == THEME_HQ or active_theme == THEME_ORIGINAL_HD


func is_original() -> bool:
	return active_theme == THEME_ORIGINAL or active_theme == THEME_ORIGINAL_HD


func is_original_hd() -> bool:
	return active_theme == THEME_ORIGINAL_HD


func _theme_dirs() -> Array[String]:
	match active_theme:
		THEME_ORIGINAL_HD:
			var dirs: Array[String] = []
			if not original_hd_assets_root.is_empty():
				dirs.append(original_hd_assets_root)
			if not original_assets_root.is_empty():
				dirs.append(original_assets_root)
			dirs.append("res://assets/themes/hq/")
			return dirs
		THEME_ORIGINAL:
			var dirs: Array[String] = []
			if not original_assets_root.is_empty():
				dirs.append(original_assets_root)
			dirs.append("res://assets/themes/hq/")
			return dirs
		THEME_HQ:
			return ["res://assets/themes/hq/"]
		_:
			return []


func get_menu_backdrop(kind: String) -> Texture2D:
	var key := "%s:%s" % [active_theme, kind]
	if _backdrop_cache.has(key):
		return _backdrop_cache[key]
	var fname := "%s_bg.png" % kind
	var search_dirs: Array[String] = []
	if is_original() and not original_assets_root.is_empty():
		if is_original_hd() and not original_hd_assets_root.is_empty():
			search_dirs.append(original_hd_assets_root)
		search_dirs.append(original_assets_root)
		search_dirs.append("res://assets/themes/hq/")
	else:
		search_dirs.append("res://assets/themes/hq/")
		if not original_assets_root.is_empty():
			search_dirs.append(original_assets_root)
	for d in search_dirs:
		var tex := _load_png_texture(d + fname)
		if tex != null:
			_backdrop_cache[key] = tex
			return tex
	return null


func get_tile_texture(bridge: AoeGameBridge, tile_type_id: int) -> Dictionary:
	if _tile_cache.has(tile_type_id):
		return _tile_cache[tile_type_id]

	if active_theme != THEME_PIXEL_CLASSIC and TILE_FILENAMES.has(tile_type_id):
		var fname: String = TILE_FILENAMES[tile_type_id]
		for dir in _theme_dirs():
			var tex := _load_png_texture_raw(dir + fname) if (is_original() and _is_orig_dir(dir)) else _load_png_texture(dir + fname)
			if tex != null:
				var entry := {
					"texture": tex,
					"draw_size": Vector2(65.0, 33.0),
					"pivot": Vector2(32.5, 16.5),
				}
				_tile_cache[tile_type_id] = entry
				return entry

	var data: Dictionary = bridge.get_tile_surface(tile_type_id)
	var fallback := _dict_to_texture_entry(data)
	_tile_cache[tile_type_id] = fallback
	return fallback


## Returns a 65x33 RGBA8 Image for flat tile blitting during chunked terrain baking.
func get_tile_image(bridge: AoeGameBridge, tile_type_id: int) -> Image:
	if _tile_image_cache.has(tile_type_id):
		return _tile_image_cache[tile_type_id]
	var img: Image = null
	if active_theme != THEME_PIXEL_CLASSIC and TILE_FILENAMES.has(tile_type_id):
		var fname: String = TILE_FILENAMES[tile_type_id]
		for dir in _theme_dirs():
			img = _load_png_image(dir + fname)
			if img != null:
				break
	if img == null:
		var data: Dictionary = bridge.get_tile_surface(tile_type_id)
		if not data.is_empty():
			img = Image.create_from_data(int(data["width"]), int(data["height"]), false, Image.FORMAT_RGBA8, data["rgba"])
	if img != null:
		if img.is_compressed():
			img.decompress()
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		if img.get_width() != 65 or img.get_height() != 33:
			img.resize(65, 33, Image.INTERPOLATE_BILINEAR if is_smooth_filtered() else Image.INTERPOLATE_NEAREST)
	_tile_image_cache[tile_type_id] = img
	return img


## Returns raw Image + grid metadata for an Original 1997 terrain atlas (`grass`, `sand`, `dirt`, `forest`, `water`, `shallows`).
func get_terrain_atlas(atlas_name: String) -> Dictionary:
	var key := "ter:%s" % atlas_name
	if _atlas_cache.has(key):
		return _atlas_cache[key]
	if not is_original() or original_assets_root.is_empty():
		return {}
	var manifest: Dictionary = _manifests.get(THEME_ORIGINAL, {})
	var meta: Dictionary = manifest.get("terrain_atlases", {}).get(atlas_name, {})
	if meta.is_empty():
		_atlas_cache[key] = {}
		return {}
	var img := _load_png_image(original_assets_root + str(meta.get("file", "")))
	if img == null:
		_atlas_cache[key] = {}
		return {}
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var entry := {
		"image": img,
		"cols": int(meta.get("cols", 5)),
		"cell_w": int(meta.get("cell_w", 65)),
		"cell_h": int(meta.get("cell_h", 49)),
		"count": int(meta.get("count", 9)),
	}
	_atlas_cache[key] = entry
	return entry


## Returns raw Image + grid metadata for an Original 1997 BORDER.DRS atlas (`water_sand`, `grass_sand`, `grass_dirt`, `shallows_sand`).
func get_border_atlas(atlas_name: String) -> Dictionary:
	var key := "brd:%s" % atlas_name
	if _atlas_cache.has(key):
		return _atlas_cache[key]
	if not is_original() or original_assets_root.is_empty():
		return {}
	var manifest: Dictionary = _manifests.get(THEME_ORIGINAL, {})
	var meta: Dictionary = manifest.get("border_atlases", {}).get(atlas_name, {})
	if meta.is_empty():
		_atlas_cache[key] = {}
		return {}
	var img := _load_png_image(original_assets_root + str(meta.get("file", "")))
	if img == null:
		_atlas_cache[key] = {}
		return {}
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var entry := {
		"image": img,
		"cols": int(meta.get("cols", 6)),
		"cell_w": int(meta.get("cell_w", 65)),
		"cell_h": int(meta.get("cell_h", 49)),
		"count": int(meta.get("count", 12)),
	}
	_atlas_cache[key] = entry
	return entry


## Returns raw Image + grid metadata for Original 1997 GPU water animation masks (`water`, `shallows`).
func get_terrain_anim_atlas(atlas_name: String) -> Dictionary:
	var key := "ter_anim:%s" % atlas_name
	if _atlas_cache.has(key):
		return _atlas_cache[key]
	if not is_original() or original_assets_root.is_empty():
		return {}
	var manifest: Dictionary = _manifests.get(THEME_ORIGINAL, {})
	var meta: Dictionary = manifest.get("terrain_anim_atlases", {}).get(atlas_name, {})
	if meta.is_empty():
		_atlas_cache[key] = {}
		return {}
	var img := _load_png_image(original_assets_root + str(meta.get("file", "")))
	if img == null:
		_atlas_cache[key] = {}
		return {}
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var entry := {
		"image": img,
		"cols": int(meta.get("cols", 5)),
		"cell_w": int(meta.get("cell_w", 65)),
		"cell_h": int(meta.get("cell_h", 49)),
		"count": int(meta.get("count", 9)),
	}
	_atlas_cache[key] = entry
	return entry


## Returns raw Image + grid metadata for Original 1997 BORDER.DRS water animation masks (`water_sand`, `shallows_sand`).
func get_border_anim_atlas(atlas_name: String) -> Dictionary:
	var key := "brd_anim:%s" % atlas_name
	if _atlas_cache.has(key):
		return _atlas_cache[key]
	if not is_original() or original_assets_root.is_empty():
		return {}
	var manifest: Dictionary = _manifests.get(THEME_ORIGINAL, {})
	var meta: Dictionary = manifest.get("border_anim_atlases", {}).get(atlas_name, {})
	if meta.is_empty():
		_atlas_cache[key] = {}
		return {}
	var img := _load_png_image(original_assets_root + str(meta.get("file", "")))
	if img == null:
		_atlas_cache[key] = {}
		return {}
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var entry := {
		"image": img,
		"cols": int(meta.get("cols", 6)),
		"cell_w": int(meta.get("cell_w", 65)),
		"cell_h": int(meta.get("cell_h", 49)),
		"count": int(meta.get("count", 12)),
	}
	_atlas_cache[key] = entry
	return entry


## Returns raw Image + per-frame hotspot metadata for Original 1997 Shallows / Wasserfurt overlay (GRAPHICS.DRS SLP 596).
func get_shallows_overlay() -> Dictionary:
	var key := "shallows_overlay"
	if _atlas_cache.has(key):
		return _atlas_cache[key]
	if not is_original() or original_assets_root.is_empty():
		return {}
	var manifest: Dictionary = _manifests.get(THEME_ORIGINAL, {})
	var meta: Dictionary = manifest.get("shallows_overlay", {})
	if meta.is_empty():
		_atlas_cache[key] = {}
		return {}
	var img := _load_png_image(original_assets_root + str(meta.get("file", "")))
	if img == null:
		_atlas_cache[key] = {}
		return {}
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var entry := {
		"image": img,
		"cell_w": int(meta.get("cell_w", 69)),
		"cell_h": int(meta.get("cell_h", 44)),
		"count": int(meta.get("count", 7)),
		"frames": meta.get("frames", []),
	}
	_atlas_cache[key] = entry
	return entry


## Returns raw 47-frame Image strip for Original 1997 TILEEDGE.DAT (INTERFAC.DRS #50800) shroud/fog edges.
func get_tileedge_atlas(kind: String) -> Dictionary:
	var key := "tileedge_" + kind
	if _atlas_cache.has(key):
		return _atlas_cache[key]
	if not is_original() or original_assets_root.is_empty():
		return {}
	var manifest: Dictionary = _manifests.get(THEME_ORIGINAL, {})
	var meta: Dictionary = manifest.get("tileedge", {})
	if meta.is_empty() or not meta.has(kind):
		_atlas_cache[key] = {}
		return {}
	var img := _load_png_image(original_assets_root + str(meta.get(kind, "")))
	if img == null:
		_atlas_cache[key] = {}
		return {}
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var entry := {
		"image": img,
		"cell_w": int(meta.get("cell_w", 65)),
		"cell_h": int(meta.get("cell_h", 33)),
		"count": int(meta.get("count", 47)),
	}
	_atlas_cache[key] = entry
	return entry


## Returns an animated horizontal FX strip (`fire_small`, `fire_med`, `fire_large`, `smoke`, `rally_flag`, `move_click`, etc.).
func get_fx_strip(fx_key: String) -> Dictionary:
	if _fx_cache.has(fx_key):
		return _fx_cache[fx_key]
	if not is_original() or original_assets_root.is_empty():
		return {}
	var manifest: Dictionary = _manifests.get(THEME_ORIGINAL, {})
	var meta: Dictionary = manifest.get("fx", {}).get(fx_key, {})
	if meta.is_empty():
		_fx_cache[fx_key] = {}
		return {}
	var full_p := _resolve_orig_file(str(meta.get("file", "")))
	var tex := _load_png_texture_raw(full_p)
	if tex == null:
		_fx_cache[fx_key] = {}
		return {}
	var count: int = maxi(int(meta.get("count", 1)), 1)
	var fw: int = int(meta.get("frame_w", 32))
	var fh: int = int(meta.get("frame_h", 32))
	var is_hd_file := not original_hd_assets_root.is_empty() and full_p.begins_with(original_hd_assets_root)
	var src_scale: float = (float(tex.get_width()) / maxf(float(fw * count), 1.0)) if is_hd_file else 1.0
	var entry := {
		"texture": tex,
		"count": count,
		"frame_w": fw,
		"frame_h": fh,
		"src_scale": src_scale,
		"pivot": Vector2(float(fw) * float(meta.get("pivot_x", 0.5)), float(fh) * float(meta.get("pivot_y", 0.85))),
	}
	_fx_cache[fx_key] = entry
	return entry


## Returns the authentic 1997 5-direction soaring Eagle sheet (SLP 404: 5 rows S/SW/W/NW/N x 12 frames).
func get_eagle_5dir_sheet() -> Dictionary:
	const KEY := "__eagle_5dir"
	if _fx_cache.has(KEY):
		return _fx_cache[KEY]
	if not is_original() or original_assets_root.is_empty():
		return {}
	var manifest: Dictionary = _manifests.get(THEME_ORIGINAL, {})
	var meta: Dictionary = manifest.get("fx", {}).get("eagle_5dir", {})
	if meta.is_empty():
		_fx_cache[KEY] = {}
		return {}
	var full_p := _resolve_orig_file(str(meta.get("file", "")))
	var tex := _load_png_texture_raw(full_p)
	if tex == null:
		_fx_cache[KEY] = {}
		return {}
	var frames: int = maxi(int(meta.get("frames", 12)), 1)
	var is_hd_file := not original_hd_assets_root.is_empty() and full_p.begins_with(original_hd_assets_root)
	var src_scale: float = original_hd_scale if is_hd_file else 1.0
	var entry := {
		"texture": tex,
		"rects": meta.get("rects", []),
		"frames": frames,
		"angles": int(meta.get("angles", 5)),
		"scale": 1.0,
		"src_scale": src_scale,
	}
	_fx_cache[KEY] = entry
	return entry


## Returns the authentic 1997 4-stage construction site sprite (stage 0..3) for a building kind & footprint.
func get_construction_stage(kind_str: String, footprint: int, stage: int) -> Dictionary:
	if not is_original() or original_assets_root.is_empty():
		return {}
	var st := clampi(stage, 0, 3)
	var prefix := "building_construct_2x2"
	if kind_str == "House":
		prefix = "building_construct_house"
	elif kind_str == "Dock":
		prefix = "building_construct_dock"
	elif footprint <= 1:
		prefix = "building_construct_1x1"
	elif footprint >= 3:
		prefix = "building_construct_3x3"
	var got := get_named_original_sprite("%s_%d" % [prefix, st], 299)
	if not got.is_empty():
		return got
	return get_named_original_sprite("building_foundation_%dx%d" % [clampi(footprint, 1, 3), clampi(footprint, 1, 3)], 299)


## Returns the authentic 1997 5-direction `ds_*` carcass->skeleton (animals: 4 frames) or rotting->skeleton (units: 6/3 frames) sheet.
func get_decay_sheet(sprite_id: int, tier: int = 0) -> Dictionary:
	if not is_original() or original_assets_root.is_empty() or not SPRITE_STEMS.has(sprite_id):
		return {}
	var cache_key := "%s:%d:%d" % [active_theme, sprite_id, tier]
	if _decay_cache.has(cache_key):
		return _decay_cache[cache_key]
	var manifest: Dictionary = _manifests.get(THEME_ORIGINAL, {})
	var decays: Dictionary = manifest.get("decay", {})
	var base_stem: String = SPRITE_STEMS[sprite_id]
	var chosen := ""
	if tier > 0:
		for lv in range(tier, 0, -1):
			var cand := "%s_%d" % [base_stem, lv]
			if decays.has(cand):
				chosen = cand
				break
	if chosen.is_empty() and decays.has(base_stem):
		chosen = base_stem
	if chosen.is_empty():
		_decay_cache[cache_key] = {}
		return {}
	var meta: Dictionary = decays[chosen]
	var full_p := _resolve_orig_file(str(meta.get("file", "")))
	var tex := _load_png_texture_raw(full_p)
	if tex == null:
		_decay_cache[cache_key] = {}
		return {}
	var frames: int = maxi(int(meta.get("frames", 4)), 1)
	var is_hd_file := not original_hd_assets_root.is_empty() and full_p.begins_with(original_hd_assets_root)
	var src_scale: float = original_hd_scale if is_hd_file else 1.0
	var entry := {
		"texture": tex,
		"rects": meta.get("rects", []),
		"frames": frames,
		"angles": int(meta.get("angles", 5)),
		"scale": _original_sheet_scale(sprite_id),
		"src_scale": src_scale,
	}
	_decay_cache[cache_key] = entry
	return entry


## Returns an authentic 1997 mouse cursor `{texture, hotspot}` (`cursor_arrow`, `cursor_attack`, `cursor_hand`, `cursor_move`, `cursor_target`, `cursor_wait`, `cursor_help`).
func get_cursor(cursor_key: String) -> Dictionary:
	if _cursor_cache.has(cursor_key):
		return _cursor_cache[cursor_key]
	if not has_original_assets or original_assets_root.is_empty():
		return {}
	var manifest: Dictionary = _manifests.get(THEME_ORIGINAL, {})
	var meta: Dictionary = manifest.get("cursors", {}).get(cursor_key, {})
	if meta.is_empty():
		_cursor_cache[cursor_key] = {}
		return {}
	var tex := _load_png_texture_raw(original_assets_root + str(meta.get("file", "")))
	if tex == null:
		_cursor_cache[cursor_key] = {}
		return {}
	var entry := {
		"texture": tex,
		"hotspot": Vector2(float(meta.get("hot_x", 0)), float(meta.get("hot_y", 0))),
	}
	_cursor_cache[cursor_key] = entry
	return entry


## Returns the authentic 1997 PAL 50500 8-player x 10-shade RGB color ramps for GPU shader remapping.
func get_player_palettes() -> Array:
	var manifest: Dictionary = _manifests.get(THEME_ORIGINAL, {})
	var pals = manifest.get("player_palettes", [])
	if pals is Array and pals.size() >= 8:
		return pals
	return []


## Loads a named static original sprite (`resource_tree_oak1`, `resource_tree_stump_2`, `building_foundation_3x3`, etc.).
func get_named_original_sprite(stem: String, sprite_id: int) -> Dictionary:
	if not is_original() or original_assets_root.is_empty():
		return {}
	var key := "%s:orig_named:%s" % [active_theme, stem]
	if _sprite_cache.has(key):
		return _sprite_cache[key]
	var full_p := _resolve_orig_file("%s.png" % stem)
	var tex := _load_png_texture_raw(full_p)
	if tex == null:
		_sprite_cache[key] = {}
		return {}
	var src_dir := original_hd_assets_root if (not original_hd_assets_root.is_empty() and full_p.begins_with(original_hd_assets_root)) else original_assets_root
	var entry := _make_static_entry(tex, sprite_id, src_dir, stem, -1)
	_sprite_cache[key] = entry
	return entry
const BLDG_ICON_TO_SPRITE_ID := {
	"bldg_town_center": 200,
	"bldg_house": 201,
	"bldg_granary": 202,
	"bldg_storage_pit": 203,
	"bldg_barracks": 204,
	"bldg_archery_range": 205,
	"bldg_stable": 206,
	"bldg_watch_tower": 207,
	"bldg_market": 208,
	"bldg_farm": 209,
	"bldg_stone_wall": 210,
	"bldg_temple": 211,
	"bldg_academy": 212,
	"bldg_siege_workshop": 213,
	"bldg_government_center": 214,
	"bldg_wonder": 215,
	"bldg_dock": 216,
}

## Loads an authentic HUD icon (`res_wood`, `bldg_house`, `unit_villager`, `cmd_attack`, `trade_wood_gold`, etc.).
func get_icon(icon_key: String) -> Texture2D:
	if icon_key.is_empty():
		return null
	if icon_key.begins_with("trade_"):
		var parts := icon_key.split("_")
		if parts.size() >= 3:
			return get_trade_icon(parts[1], parts[2])
	var ckey := ("hd:" if is_original_hd() else "sd:") + icon_key
	if _icon_cache.has(ckey):
		return _icon_cache[ckey]
	var tex: Texture2D = null
	if has_original_assets and not original_assets_root.is_empty():
		var is_hd_icon := false
		if is_original_hd() and not original_hd_assets_root.is_empty():
			var hd_p := original_hd_assets_root + "icons/%s.png" % icon_key
			if FileAccess.file_exists(hd_p):
				tex = _load_png_texture(hd_p)
				is_hd_icon = tex != null
		if tex == null:
			tex = _load_png_texture(original_assets_root + "icons/%s.png" % icon_key)
		# Guard against uncropped 800x600 INTERFAC.DRS #50729 tech icons (e.g. Small Wall, Siegecraft, Astrology)
		if tex != null and icon_key.begins_with("tech_") and tex.get_width() >= 400 and tex.get_height() >= 300:
			var raw_img := tex.get_image()
			if raw_img != null and not raw_img.is_empty():
				var crop_sz := 200 if is_hd_icon else 50
				var sub := raw_img.get_region(Rect2i(0, 0, mini(crop_sz, raw_img.get_width()), mini(crop_sz, raw_img.get_height())))
				tex = ImageTexture.create_from_image(sub)
	if tex == null and icon_key.begins_with("stat_"):
		tex = _make_procedural_stat_icon(icon_key)
	_icon_cache[ckey] = tex
	return tex


## Crisp 33x23 stat icons matching the original 1997 INTERFAC.DRS #50731 dark-framed style
## for stats without a separate CD bitmap (HP, Tempo, Sichtweite) and as fallback for non-original themes.
func _make_procedural_stat_icon(icon_key: String) -> ImageTexture:
	var w := 33
	var h := 23
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.05, 0.04, 0.03, 0.96))
	var px_set := func(x: int, y: int, c: Color) -> void:
		if x >= 0 and x < w and y >= 0 and y < h:
			img.set_pixel(x, y, c)
	var fill_r := func(x0: int, y0: int, x1: int, y1: int, c: Color) -> void:
		for yy in range(maxi(0, y0), mini(h, y1)):
			for xx in range(maxi(0, x0), mini(w, x1)):
				img.set_pixel(xx, yy, c)
	match icon_key:
		"stat_hp":
			# Vivid ruby heart icon (Lebenspunkte)
			var red := Color(0.88, 0.16, 0.16, 1.0)
			var hi := Color(1.0, 0.48, 0.44, 1.0)
			var dk := Color(0.55, 0.06, 0.06, 1.0)
			for yy in range(3, 20):
				for xx in range(7, 26):
					var nx := (float(xx) - 16.0) / 7.5
					var ny := -(float(yy) - 11.5) / 7.2
					var eq := pow(nx * nx + ny * ny - 0.82, 3.0) - nx * nx * ny * ny * ny * 1.15
					if eq <= 0.0:
						var col := hi if (nx < -0.15 and ny > 0.15) else (dk if (nx > 0.35 or ny < -0.35) else red)
						px_set.call(xx, yy, col)
		"stat_speed":
			# Golden winged boot / swift chevrons (Bewegungstempo)
			var gold := Color(0.95, 0.78, 0.24, 1.0)
			var hi := Color(1.0, 0.94, 0.62, 1.0)
			var br := Color(0.68, 0.46, 0.14, 1.0)
			for off_x in [5, 13, 21]:
				for dy in range(-6, 7):
					var sx: int = off_x + (6 - absi(dy))
					px_set.call(sx, 11 + dy, br)
					px_set.call(sx + 1, 11 + dy, gold)
					px_set.call(sx + 2, 11 + dy, hi if dy <= 0 else gold)
					px_set.call(sx + 3, 11 + dy, br)
		"stat_los":
			# Crisp golden-iris eye icon (Sichtweite)
			var rim := Color(0.86, 0.76, 0.56, 1.0)
			var scl := Color(0.95, 0.93, 0.86, 1.0)
			var iris := Color(0.24, 0.62, 0.92, 1.0)
			var pup := Color(0.06, 0.08, 0.12, 1.0)
			for yy in range(4, 19):
				for xx in range(4, 29):
					var dx := (float(xx) - 16.0) / 11.5
					var dy := (float(yy) - 11.0) / 6.2
					var d := dx * dx + dy * dy
					if d <= 1.0 and absf(dy) <= (1.0 - absf(dx)) * 1.15:
						var rd := sqrt((float(xx) - 16.0) * (float(xx) - 16.0) + (float(yy) - 11.0) * (float(yy) - 11.0))
						if rd <= 2.2:
							px_set.call(xx, yy, pup)
						elif rd <= 4.6:
							px_set.call(xx, yy, iris)
						elif d >= 0.78:
							px_set.call(xx, yy, rim)
						else:
							px_set.call(xx, yy, scl)
		"stat_range":
			# Red/white bullseye target with arrow (Reichweite fallback)
			var wht := Color(0.94, 0.92, 0.88, 1.0)
			var red := Color(0.86, 0.18, 0.16, 1.0)
			for yy in range(3, 20):
				for xx in range(6, 25):
					var d := sqrt((float(xx) - 14.0) * (float(xx) - 14.0) + (float(yy) - 11.0) * (float(yy) - 11.0))
					if d <= 2.5:
						px_set.call(xx, yy, red)
					elif d <= 5.0:
						px_set.call(xx, yy, wht)
					elif d <= 7.8:
						px_set.call(xx, yy, red)
			for i in range(11):
				px_set.call(14 + i, 11 - i / 2, Color(0.82, 0.66, 0.34, 1.0))
		"stat_attack":
			# Silver sword fallback
			fill_r.call(10, 10, 27, 13, Color(0.84, 0.88, 0.94, 1.0))
			fill_r.call(8, 6, 10, 17, Color(0.86, 0.68, 0.24, 1.0))
			fill_r.call(4, 10, 8, 13, Color(0.54, 0.34, 0.16, 1.0))
		"stat_armor":
			# Steel breastplate fallback
			fill_r.call(10, 4, 23, 19, Color(0.72, 0.76, 0.82, 1.0))
			fill_r.call(14, 4, 19, 7, Color(0.05, 0.04, 0.03, 1.0))
		"stat_shield":
			# Bronze shield fallback
			for yy in range(3, 20):
				for xx in range(8, 25):
					var d := sqrt((float(xx) - 16.0) * (float(xx) - 16.0) + (float(yy) - 11.0) * (float(yy) - 11.0))
					if d <= 8.0:
						px_set.call(xx, yy, Color(0.82, 0.62, 0.26, 1.0) if d > 2.2 else Color(0.96, 0.84, 0.44, 1.0))
		"stat_time":
			# Hourglass fallback
			var g := Color(0.88, 0.76, 0.42, 1.0)
			fill_r.call(10, 3, 23, 5, g)
			fill_r.call(10, 18, 23, 20, g)
			for dy in range(1, 7):
				fill_r.call(10 + dy, 4 + dy, 23 - dy, 5 + dy, Color(0.78, 0.72, 0.56, 1.0))
				fill_r.call(10 + dy, 18 - dy, 23 - dy, 19 - dy, g)
		_:
			return null
	return ImageTexture.create_from_image(img)


## Returns an Age- and Civilization-Culture-specific building icon (framed 64x64 preview in the player's architecture & color).
func get_building_icon(icon_key: String, age_idx: int, civ_name: String, player_slot: int = 0, tier_override: int = -1) -> Texture2D:
	if not BLDG_ICON_TO_SPRITE_ID.has(icon_key):
		return get_icon(icon_key)
	var sprite_id: int = int(BLDG_ICON_TO_SPRITE_ID[icon_key])
	var age_clamped := clampi(age_idx, 0, 3)
	if sprite_id == 210 and tier_override >= 0:
		age_clamped = clampi(tier_override + 1, 1, 3)
	elif sprite_id == 207 and tier_override >= 0:
		age_clamped = clampi(tier_override + 1, 1, 3)
	var style := civ_arch_style(civ_name) if not civ_name.is_empty() else "greek"
	var pslot := clampi(player_slot, 0, 7)
	var ckey := "bico:%s:%s:a%d:t%d:p%d:%s" % [active_theme, style, age_clamped, tier_override, pslot, icon_key]
	if _icon_cache.has(ckey):
		return _icon_cache[ckey]

	# 1. Prefer explicit extracted CD culture/age icon if present (`icons/arch/<style>/<icon_key>_age<0..3>.png`)
	if is_original() and not original_assets_root.is_empty():
		var ext_rel := "icons/arch/%s/%s_age%d.png" % [style, icon_key, age_clamped]
		var ext_p := _resolve_orig_file(ext_rel)
		if FileAccess.file_exists(ext_p):
			var ext_tex := _load_png_texture(ext_p)
			if ext_tex != null:
				_icon_cache[ckey] = ext_tex
				return ext_tex

	# 2. Compose crisp 64x64 framed icon directly from the exact Age & Civilization building sprite!
	var stem: String = str(SPRITE_STEMS.get(sprite_id, ""))
	var src_img: Image = null
	var is_orig_raw := false

	if is_original() and not original_assets_root.is_empty() and not stem.is_empty():
		# Authentic EMPIRES.DAT: Watch Tower (207) uses universal watch (age1) -> sentry (age2) -> civ-specific Guard/Ballista Tower (age3)!
		var use_arch := (
			(sprite_id == 207 and age_clamped >= 3)
			or (sprite_id != 207 and (age_clamped >= 2 or sprite_id in [205, 206, 211, 212, 213, 214, 215]))
		)
		var cand_rels: PackedStringArray = []
		if sprite_id == 210:
			# Use iconic wall tower/pillar frame (`f2`) for crisp square wall icon!
			if age_clamped >= 2:
				var arch_age := 3 if age_clamped >= 3 else 2
				cand_rels.append("arch/%s/building_stone_wall_age%d_f2.png" % [style, arch_age])
			cand_rels.append("building_stone_wall_age%d_f2.png" % age_clamped)
		if use_arch:
			var arch_age := 3 if age_clamped >= 3 else 2
			cand_rels.append("arch/%s/%s_age%d.png" % [style, stem, arch_age])
		cand_rels.append("%s_age%d.png" % [stem, age_clamped])
		cand_rels.append("%s.png" % stem)
		for rel in cand_rels:
			var fp := _resolve_orig_file(rel)
			if FileAccess.file_exists(fp):
				src_img = _load_png_image(fp)
				if src_img != null:
					is_orig_raw = true
					break
	elif active_theme == THEME_HQ and not stem.is_empty():
		for rel in ["%s_age%d.png" % [stem, age_clamped], "%s.png" % stem]:
			var fp: String = "res://assets/themes/hq/" + str(rel)
			src_img = _load_png_image(fp)
			if src_img != null:
				break

	if src_img != null:
		var composed := _compose_building_icon(src_img, pslot, is_orig_raw)
		if composed != null:
			_icon_cache[ckey] = composed
			return composed

	var fb := get_icon(icon_key)
	_icon_cache[ckey] = fb
	return fb


func _compose_building_icon(src: Image, player_slot: int, is_orig_raw: bool) -> ImageTexture:
	var work := src.duplicate() as Image
	if work == null or work.is_empty():
		return null
	if work.is_compressed():
		work.decompress()
	if work.get_format() != Image.FORMAT_RGBA8:
		work.convert(Image.FORMAT_RGBA8)

	var w := work.get_width()
	var h := work.get_height()
	var pal_ramp: Array = []
	if is_orig_raw:
		var pals := get_player_palettes()
		if pals.size() > player_slot:
			pal_ramp = pals[player_slot]

	# Decode player-color alpha 245..254 (10 PAL 50500 shades) -> real team RGB & compute tight opaque bounding box!
	var min_x := w
	var min_y := h
	var max_x := -1
	var max_y := -1
	for py in range(h):
		for px in range(w):
			var c := work.get_pixel(px, py)
			var a8 := int(round(c.a * 255.0))
			if is_orig_raw and a8 >= 245 and a8 <= 254:
				var shade := a8 - 245
				var pc := Color(0.22, 0.45, 0.88, 1.0)
				if pal_ramp.size() > shade and pal_ramp[shade] is Array and pal_ramp[shade].size() >= 3:
					var rgb: Array = pal_ramp[shade]
					pc = Color(float(rgb[0]) / 255.0, float(rgb[1]) / 255.0, float(rgb[2]) / 255.0, 1.0)
				work.set_pixel(px, py, pc)
				a8 = 255
			elif is_orig_raw and a8 > 0 and a8 < 220:
				# Soften ground shadow alpha slightly inside icon frame
				work.set_pixel(px, py, Color(c.r, c.g, c.b, c.a * 0.45))
			if a8 >= 225:
				if px < min_x: min_x = px
				if px > max_x: max_x = px
				if py < min_y: min_y = py
				if py > max_y: max_y = py

	if max_x < min_x or max_y < min_y:
		return null

	var crop := work.get_region(Rect2i(min_x, min_y, max_x - min_x + 1, max_y - min_y + 1))
	const SZ := 64
	var out := Image.create(SZ, SZ, false, Image.FORMAT_RGBA8)
	# Warm ancient parchment-slate vignette background matching classic 1997 building icon cards
	for y in range(SZ):
		var vy := float(y) / float(SZ - 1)
		for x in range(SZ):
			var vx := float(x) / float(SZ - 1)
			var dx := (vx - 0.5) * 1.4
			var dy := (vy - 0.45) * 1.4
			var vig := clampf(1.0 - (dx * dx + dy * dy) * 0.42, 0.55, 1.0)
			var base := Color(0.26 * vig, 0.22 * vig, 0.16 * vig, 1.0)
			if y == 0 or x == 0:
				base = Color(0.58, 0.48, 0.30, 1.0)
			elif y == SZ - 1 or x == SZ - 1:
				base = Color(0.11, 0.08, 0.05, 1.0)
			out.set_pixel(x, y, base)

	# Fit building crop cleanly inside 56x56 inner area (preserving aspect ratio!)
	var max_dim := 56.0
	var sc := minf(max_dim / float(maxi(crop.get_width(), 1)), max_dim / float(maxi(crop.get_height(), 1)))
	var nw := maxi(1, int(round(float(crop.get_width()) * sc)))
	var nh := maxi(1, int(round(float(crop.get_height()) * sc)))
	crop.resize(nw, nh, Image.INTERPOLATE_LANCZOS)
	var ox := (SZ - nw) / 2
	var oy := (SZ - nh) / 2 + 1
	out.blend_rect(crop, Rect2i(0, 0, nw, nh), Vector2i(ox, oy))
	return ImageTexture.create_from_image(out)


## Returns an intuitive 64x64 composite Market trade icon showing Source Resource (top-left) -> Golden Arrow -> Target Resource (bottom-right).
func get_trade_icon(from_res: String, to_res: String) -> Texture2D:
	var ckey := "trade:%s:%s:%s" % ["hd" if is_original_hd() else "sd", from_res, to_res]
	if _icon_cache.has(ckey):
		return _icon_cache[ckey]
	var tex := _compose_trade_icon(from_res, to_res)
	_icon_cache[ckey] = tex
	return tex


func _resource_icon_image(res_name: String) -> Image:
	var t := get_icon("res_" + res_name)
	if t != null:
		var im := t.get_image()
		if im != null and not im.is_empty():
			var dup := im.duplicate() as Image
			if dup.is_compressed():
				dup.decompress()
			if dup.get_format() != Image.FORMAT_RGBA8:
				dup.convert(Image.FORMAT_RGBA8)
			# Flood-fill out solid pure-black outer background from INTERFAC.DRS#50731 resource strips
			var rw := dup.get_width()
			var rh := dup.get_height()
			var visited := PackedByteArray()
			visited.resize(rw * rh)
			var queue: Array[Vector2i] = []
			for x in range(rw):
				queue.append(Vector2i(x, 0))
				queue.append(Vector2i(x, rh - 1))
			for y in range(1, rh - 1):
				queue.append(Vector2i(0, y))
				queue.append(Vector2i(rw - 1, y))
			var q_head := 0
			while q_head < queue.size():
				var p := queue[q_head]
				q_head += 1
				var idx := p.y * rw + p.x
				if visited[idx] != 0:
					continue
				visited[idx] = 1
				var c := dup.get_pixel(p.x, p.y)
				if c.a < 0.05 or (c.r < 0.045 and c.g < 0.045 and c.b < 0.045):
					dup.set_pixel(p.x, p.y, Color(0.0, 0.0, 0.0, 0.0))
					if p.x > 0: queue.append(Vector2i(p.x - 1, p.y))
					if p.x + 1 < rw: queue.append(Vector2i(p.x + 1, p.y))
					if p.y > 0: queue.append(Vector2i(p.x, p.y - 1))
					if p.y + 1 < rh: queue.append(Vector2i(p.x, p.y + 1))
			return dup
	# Crisp procedural fallback badge when 1997 icons aren't loaded (Pixel / HQ standalone)
	var img := Image.create(32, 24, false, Image.FORMAT_RGBA8)
	var col := Color(0.85, 0.75, 0.25, 1.0)
	match res_name:
		"wood": col = Color(0.58, 0.34, 0.14, 1.0)
		"food": col = Color(0.84, 0.24, 0.18, 1.0)
		"gold": col = Color(0.96, 0.78, 0.16, 1.0)
		"stone": col = Color(0.66, 0.68, 0.72, 1.0)
	for y in range(2, 22):
		for x in range(2, 30):
			var edge := (x == 2 or x == 29 or y == 2 or y == 21)
			img.set_pixel(x, y, col.darkened(0.45) if edge else col.lightened(0.12 if y < 10 else -0.08))
	return img


static func _draw_thick_seg(img: Image, p0: Vector2, p1: Vector2, radius: float, col: Color) -> void:
	var dist := maxf(p0.distance_to(p1), 1.0)
	var steps := int(ceil(dist * 2.5))
	var w := img.get_width()
	var h := img.get_height()
	var r_int := int(ceil(radius))
	var r2 := radius * radius
	for s in range(steps + 1):
		var pt := p0.lerp(p1, float(s) / float(steps))
		var cx := int(round(pt.x))
		var cy := int(round(pt.y))
		for dy in range(-r_int, r_int + 1):
			for dx in range(-r_int, r_int + 1):
				if float(dx * dx + dy * dy) <= r2:
					var xx := cx + dx
					var yy := cy + dy
					if xx >= 0 and xx < w and yy >= 0 and yy < h:
						img.set_pixel(xx, yy, col)


func _compose_trade_icon(from_res: String, to_res: String) -> ImageTexture:
	const SZ := 64
	var out := Image.create(SZ, SZ, false, Image.FORMAT_RGBA8)
	# Warm dark recessed tile with subtle diagonal split tint
	for y in range(SZ):
		for x in range(SZ):
			var upper_left := (x + y) < SZ
			var bg := Color(0.22, 0.18, 0.13, 1.0) if upper_left else Color(0.14, 0.12, 0.08, 1.0)
			if y == 0 or x == 0:
				bg = Color(0.64, 0.52, 0.30, 1.0)
			elif y == SZ - 1 or x == SZ - 1:
				bg = Color(0.08, 0.06, 0.04, 1.0)
			out.set_pixel(x, y, bg)

	var src_im := _resource_icon_image(from_res)
	var dst_im := _resource_icon_image(to_res)

	# Place Source Resource at Top-Left (max 34x26)
	if src_im != null:
		var s1 := minf(34.0 / float(maxi(src_im.get_width(), 1)), 26.0 / float(maxi(src_im.get_height(), 1)))
		var w1 := maxi(1, int(round(float(src_im.get_width()) * s1)))
		var h1 := maxi(1, int(round(float(src_im.get_height()) * s1)))
		src_im.resize(w1, h1, Image.INTERPOLATE_LANCZOS)
		out.blend_rect(src_im, Rect2i(0, 0, w1, h1), Vector2i(3 + (34 - w1) / 2, 4 + (26 - h1) / 2))

	# Place Target Resource at Bottom-Right (max 34x26)
	if dst_im != null:
		var s2 := minf(34.0 / float(maxi(dst_im.get_width(), 1)), 26.0 / float(maxi(dst_im.get_height(), 1)))
		var w2 := maxi(1, int(round(float(dst_im.get_width()) * s2)))
		var h2 := maxi(1, int(round(float(dst_im.get_height()) * s2)))
		dst_im.resize(w2, h2, Image.INTERPOLATE_LANCZOS)
		out.blend_rect(dst_im, Rect2i(0, 0, w2, h2), Vector2i(27 + (34 - w2) / 2, 34 + (26 - h2) / 2))

	# Overlaid bold diagonal golden arrow (Top-Left -> Bottom-Right) with crisp dark outline!
	var a0 := Vector2(21.0, 22.0)
	var a1 := Vector2(41.0, 41.0)
	var head_l := Vector2(29.0, 41.0)
	var head_t := Vector2(41.0, 29.0)
	var outline := Color(0.05, 0.03, 0.01, 1.0)
	var fill := Color(1.0, 0.88, 0.24, 1.0)
	var hi := Color(1.0, 0.98, 0.72, 1.0)
	# Dark outline pass
	_draw_thick_seg(out, a0, a1, 4.4, outline)
	_draw_thick_seg(out, a1, head_l, 4.2, outline)
	_draw_thick_seg(out, a1, head_t, 4.2, outline)
	_draw_thick_seg(out, head_l, head_t, 3.8, outline)
	# Bright gold fill pass
	_draw_thick_seg(out, a0, a1, 2.4, fill)
	_draw_thick_seg(out, a1, head_l, 2.2, fill)
	_draw_thick_seg(out, a1, head_t, 2.2, fill)
	_draw_thick_seg(out, head_l, head_t, 2.2, fill)
	# Fill arrowhead center & specular highlight
	_draw_thick_seg(out, Vector2(36.0, 36.0), a1, 2.8, fill)
	_draw_thick_seg(out, a0 + Vector2(1.0, -0.5), a1 - Vector2(3.0, 3.0), 0.9, hi)

	return ImageTexture.create_from_image(out)


## Returns an animated sprite sheet descriptor for `sprite_id` (Original 1997 5-angle).
func get_unit_sheet(sprite_id: int, tier: int = 0) -> Dictionary:
	if not is_original() or not SPRITE_STEMS.has(sprite_id):
		return {}
	var stem: String = SPRITE_STEMS[sprite_id]
	if tier > 0 and is_original():
		var sheets: Dictionary = _manifests.get(THEME_ORIGINAL, {}).get("sheets", {})
		for level in range(tier, 0, -1):
			var upgraded := "%s_%d" % [stem, level]
			if sheets.has(upgraded):
				return _load_named_sheet(upgraded, sprite_id)
	return _load_named_sheet(stem, sprite_id)


## Returns the authentic 1997 contextual Villager role sheet (bare-chested Default, Builder, Lumber, Miner, Forager, Hunter, Butcher, Farmer).
func get_villager_sheet(role_name: String) -> Dictionary:
	if not is_original():
		return get_unit_sheet(100)
	var stem := "unit_villager"
	match role_name:
		"Builder": stem = "unit_villager_builder"
		"Lumberjack": stem = "unit_villager_lumber"
		"Miner": stem = "unit_villager_miner"
		"Forager": stem = "unit_villager_forager"
		"Hunter": stem = "unit_villager_hunter"
		"Butcher": stem = "unit_villager_butcher"
		"Farmer": stem = "unit_villager_farmer"
		_: stem = "unit_villager"
	var s := _load_named_sheet(stem, 100)
	if not s.is_empty():
		return s
	return _load_named_sheet("unit_villager", 100)


## Returns the authentic 1997 Villager resource-carrying sheet (Wood logs, Gold ore, Stone blocks, Meat steak, Berry/Farm basket, Fish).
func get_villager_carry_sheet(carry_kind: String, role_name: String) -> Dictionary:
	if not is_original():
		return get_unit_sheet(100)
	var stem := "unit_villager_carry_food"
	match carry_kind:
		"Wood": stem = "unit_villager_carry_wood"
		"Gold": stem = "unit_villager_carry_gold"
		"Stone": stem = "unit_villager_carry_stone"
		"Food":
			if role_name == "Hunter" or role_name == "Butcher":
				stem = "unit_villager_carry_meat"
			elif role_name == "Fisher":
				stem = "unit_villager_carry_fish"
			else:
				stem = "unit_villager_carry_food"
		_: stem = "unit_villager"
	var s := _load_named_sheet(stem, 100)
	if not s.is_empty():
		return s
	return get_villager_sheet(role_name)


## Returns the animated 5-direction rolling Ancient Artifact sheet (`map_artifact` with player color, or `map_artifact_gaia` neutral).
func get_artifact_sheet(is_owned: bool) -> Dictionary:
	if not is_original():
		return {}
	var stem := "map_artifact" if is_owned else "map_artifact_gaia"
	return _load_named_sheet(stem, 308)


## Returns the animated 5-direction sheet for Gazelles (304) and Elephants (305) in Original 1997 mode.
func get_wildlife_sheet(sprite_id: int) -> Dictionary:
	if not is_original() or not SPRITE_STEMS.has(sprite_id):
		return {}
	return _load_named_sheet(SPRITE_STEMS[sprite_id], sprite_id)


## Returns the authentic 1997 sprint/run sheet for chasing Lions (`SLP 528 r_lion`) and fleeing Gazelles (`SLP 480 gazleap`).
func get_wildlife_run_sheet(sprite_id: int) -> Dictionary:
	if not is_original() or not SPRITE_STEMS.has(sprite_id):
		return {}
	var run_stem := ""
	if sprite_id == 309:
		run_stem = "resource_lion_run"
	elif sprite_id == 304:
		run_stem = "resource_gazelle_run"
	if run_stem.is_empty():
		return {}
	return _load_named_sheet(run_stem, sprite_id)


func _load_named_sheet(stem: String, sprite_id: int) -> Dictionary:
	var cache_key := "%s:%s" % [active_theme, stem]
	if _sheet_cache.has(cache_key):
		return _sheet_cache[cache_key]

	var manifest_key := THEME_ORIGINAL if is_original() else active_theme
	var manifest: Dictionary = _manifests.get(manifest_key, {})
	var sheets: Dictionary = manifest.get("sheets", {})
	var meta: Dictionary = sheets.get(stem, {})
	var sheet_file: String = str(meta.get("file", "sheet_%s.png" % stem))
	var full_path := _resolve_orig_file(sheet_file) if is_original() else ("res://assets/themes/0ad/" + sheet_file)
	if is_original() and original_assets_root.is_empty():
		_sheet_cache[cache_key] = {}
		return {}
	var tex := _load_png_texture_raw(full_path) if is_original() else _load_png_texture(full_path)
	if tex == null:
		_sheet_cache[cache_key] = {}
		return {}

	var cols: int = int(meta.get("cols", 4))
	var rows: int = int(meta.get("rows", 4))
	var angles: int = int(meta.get("angles", 1))
	var fw: int = int(meta.get("frame_w", int(tex.get_width() / maxi(cols, 1))))
	var fh: int = int(meta.get("frame_h", int(tex.get_height() / maxi(rows, 1))))
	var is_hd_file := is_original() and not original_hd_assets_root.is_empty() and full_path.begins_with(original_hd_assets_root)
	var src_scale: float = original_hd_scale if is_hd_file else 1.0
	var scale := _original_sheet_scale(sprite_id) if is_original() else _sheet_display_scale(sprite_id)
	var draw_size := Vector2(float(fw) * scale, float(fh) * scale)
	var pivot := Vector2(draw_size.x * float(meta.get("pivot_x", 0.50)), draw_size.y * float(meta.get("pivot_y", 0.80)))
	var entry := {
		"texture": tex,
		"state_frames": meta.get("state_frames", []),
		"frame_ms": meta.get("frame_ms", []),
		"replay_ms": meta.get("replay_ms", []),
		"speed_mult": meta.get("speed_mult", []),
		"rects": meta.get("rects", []),
		"scale": scale,
		"src_scale": src_scale,
		"cols": cols,
		"rows": rows,
		"angles": angles,
		"frame_w": fw,
		"frame_h": fh,
		"draw_size": draw_size,
		"pivot": pivot,
	}
	_sheet_cache[cache_key] = entry
	return entry


## Maps any of the 16 CivilizationId names to one of the 4 authentic 1997 architecture sets!
static func civ_arch_style(civ_name: String) -> String:
	match civ_name:
		"Egyptian", "Assyrian", "Sumerian", "Palmyran":
			return "egyptian"
		"Shang", "Yamato", "Choson":
			return "asian"
		"Babylonian", "Hittite", "Persian":
			return "babylonian"
		_:
			return "greek"


## Returns a Civ- & Age-specific building texture (`arch/<style>/<stem>_age2|3.png` or `<stem>_age0..3.png`)!
func get_building_texture(bridge: AoeGameBridge, sprite_id: int, owner_age: int, color_rgb: Array, owner_civ: String = "") -> Dictionary:
	var age_clamped := clampi(owner_age, 0, 3)
	if active_theme != THEME_PIXEL_CLASSIC and SPRITE_STEMS.has(sprite_id):
		var style := civ_arch_style(owner_civ) if not owner_civ.is_empty() else "greek"
		var stem: String = str(SPRITE_STEMS[sprite_id])
		# Authentic 1997 4-Architecture sets (Egyptian, Greek, Asian, Babylonian) in Bronze/Iron Age
		# and for Bronze/Iron-specific structures (Range, Stable, Temple, Academy, Siege, GovCenter, Wonder).
		# Note: Watch Tower (207) uses universal watch (Tool) -> sentry (Bronze) -> civ-specific Guard/Ballista Tower (Iron)!
		var use_arch := is_original() and not original_assets_root.is_empty() and (
			(sprite_id == 207 and age_clamped >= 3)
			or (sprite_id != 207 and (age_clamped >= 2 or sprite_id in [205, 206, 211, 212, 213, 214, 215]))
		)
		if use_arch:
			var arch_age := 3 if age_clamped >= 3 else 2
			var akey := "%s:arch:%s:%d:a%d" % [active_theme, style, sprite_id, arch_age]
			if _sprite_cache.has(akey):
				return _sprite_cache[akey]
			var arch_rel := "arch/%s/%s_age%d.png" % [style, stem, arch_age]
			var arch_path := _resolve_orig_file(arch_rel)
			var atex := _load_png_texture_raw(arch_path)
			if atex != null:
				var orig_m: Dictionary = _manifests.get(THEME_ORIGINAL, {})
				var ameta: Dictionary = orig_m.get("arch_buildings", {}).get(style, {}).get(stem, {}).get(str(arch_age), {})
				var is_hd_file := not original_hd_assets_root.is_empty() and arch_path.begins_with(original_hd_assets_root)
				var sz := Vector2(float(ameta["w"]), float(ameta["h"])) if (ameta.has("w") and ameta.has("h")) else (atex.get_size() / (4.0 if is_hd_file else 1.0))
				var px := float(ameta.get("pivot_x", 0.5))
				var py := float(ameta.get("pivot_y", _pivot_y(sprite_id)))
				var aentry := {
					"texture": atex,
					"draw_size": sz,
					"pivot": Vector2(sz.x * px, sz.y * py),
				}
				_sprite_cache[akey] = aentry
				return aentry
		var key := "%s:b:%d:a%d" % [active_theme, sprite_id, age_clamped]
		if _sprite_cache.has(key):
			return _sprite_cache[key]
		var age_fname := "%s_age%d.png" % [stem, age_clamped]
		for dir in _theme_dirs():
			var tex := _load_png_texture_raw(dir + age_fname) if (is_original() and _is_orig_dir(dir)) else _load_png_texture(dir + age_fname)
			if tex != null:
				var entry := _make_static_entry(tex, sprite_id, dir, stem, age_clamped)
				_sprite_cache[key] = entry
				return entry
			if not is_original_hd():
				break
	return get_sprite_texture(bridge, sprite_id, color_rgb)


## Returns the authentic 1997 Watch Tower progression sprite for `tower_tier`:
## 0 = Watch Tower (Beobachtungsturm, SLP 688), 1 = Sentry Tower (Abwehrturm, SLP 593),
## 2/3 = Civ-specific Guard Tower / Ballista Tower (Egyptian 31, Greek 75, Asian 119, Babylonian 175).
func get_tower_texture(bridge: AoeGameBridge, tower_tier: int, color_rgb: Array, civ_name: String) -> Dictionary:
	var age_for_tier := 3 if tower_tier >= 2 else (2 if tower_tier == 1 else 1)
	return get_building_texture(bridge, 207, age_for_tier, color_rgb, civ_name)


## Returns the connected 1997 Stone Wall sprite for `variant`:
## 0 = SW-NE straight (Y-axis neighbors), 1 = NW-SE straight (X-axis neighbors), 2 = Corner / Pillar / Junction.
func get_wall_texture(bridge: AoeGameBridge, wall_age_idx: int, color_rgb: Array, civ_name: String, variant: int) -> Dictionary:
	var age_clamped := clampi(wall_age_idx, 0, 3)
	var v_idx := clampi(variant, 0, 2)
	if is_original() and not original_assets_root.is_empty():
		var style := civ_arch_style(civ_name)
		var orig_m: Dictionary = _manifests.get(THEME_ORIGINAL, {})
		var wv: Dictionary = orig_m.get("wall_variants", {})
		if age_clamped >= 2:
			var arch_age := 3 if age_clamped >= 3 else 2
			var akey := "%s:wall:arch:%s:a%d:f%d" % [active_theme, style, arch_age, v_idx]
			if _sprite_cache.has(akey):
				return _sprite_cache[akey]
			var arch_rel := "arch/%s/building_stone_wall_age%d_f%d.png" % [style, arch_age, v_idx]
			var arch_path := _resolve_orig_file(arch_rel)
			var atex := _load_png_texture_raw(arch_path)
			if atex != null:
				var ameta: Dictionary = wv.get("arch", {}).get(style, {}).get(str(arch_age), {}).get(str(v_idx), {})
				var is_hd_file := not original_hd_assets_root.is_empty() and arch_path.begins_with(original_hd_assets_root)
				var sz := Vector2(float(ameta["w"]), float(ameta["h"])) if (ameta.has("w") and ameta.has("h")) else (atex.get_size() / (4.0 if is_hd_file else 1.0))
				var px := float(ameta.get("pivot_x", 0.5))
				var py := float(ameta.get("pivot_y", 0.78))
				var aentry := {"texture": atex, "draw_size": sz, "pivot": Vector2(sz.x * px, sz.y * py)}
				_sprite_cache[akey] = aentry
				return aentry
		var gkey := "%s:wall:age:a%d:f%d" % [active_theme, age_clamped, v_idx]
		if _sprite_cache.has(gkey):
			return _sprite_cache[gkey]
		var age_rel := "building_stone_wall_age%d_f%d.png" % [age_clamped, v_idx]
		var age_path := _resolve_orig_file(age_rel)
		var gtex := _load_png_texture_raw(age_path)
		if gtex != null:
			var gmeta: Dictionary = wv.get("age", {}).get(str(age_clamped), {}).get(str(v_idx), {})
			var is_hd_file := not original_hd_assets_root.is_empty() and age_path.begins_with(original_hd_assets_root)
			var gsz := Vector2(float(gmeta["w"]), float(gmeta["h"])) if (gmeta.has("w") and gmeta.has("h")) else (gtex.get_size() / (4.0 if is_hd_file else 1.0))
			var gpx := float(gmeta.get("pivot_x", 0.5))
			var gpy := float(gmeta.get("pivot_y", 0.78))
			var gentry := {"texture": gtex, "draw_size": gsz, "pivot": Vector2(gsz.x * gpx, gsz.y * gpy)}
			_sprite_cache[gkey] = gentry
			return gentry
	return get_building_texture(bridge, 210, age_clamped, color_rgb, civ_name)


func get_sprite_texture(bridge: AoeGameBridge, sprite_id: int, color_rgb: Array) -> Dictionary:
	if active_theme != THEME_PIXEL_CLASSIC and SPRITE_STEMS.has(sprite_id):
		var key := "%s:%d" % [active_theme, sprite_id]
		if _sprite_cache.has(key):
			return _sprite_cache[key]
		var stem := str(SPRITE_STEMS[sprite_id])
		var fname := "%s.png" % stem
		for dir in _theme_dirs():
			var tex := _load_png_texture_raw(dir + fname) if (is_original() and _is_orig_dir(dir)) else _load_png_texture(dir + fname)
			if tex != null:
				var entry := _make_static_entry(tex, sprite_id, dir, stem, -1)
				_sprite_cache[key] = entry
				return entry

	var r: int = int(color_rgb[0]) if color_rgb.size() >= 3 else 200
	var g: int = int(color_rgb[1]) if color_rgb.size() >= 3 else 200
	var b: int = int(color_rgb[2]) if color_rgb.size() >= 3 else 200
	var pkey := "px:%d:%d,%d,%d" % [sprite_id, r, g, b]
	if _sprite_cache.has(pkey):
		return _sprite_cache[pkey]
	var data: Dictionary = bridge.get_sprite_surface(sprite_id, r, g, b)
	var entry := _dict_to_texture_entry(data)
	_sprite_cache[pkey] = entry
	return entry


func _make_static_entry(tex: Texture2D, sprite_id: int, dir: String, stem: String, age_idx: int) -> Dictionary:
	var sz := tex.get_size()
	if _is_orig_dir(dir):
		# Authentic 1997 Genie SLP native 1x logical proportions + exact SLP hotspot pivot (works identically for 1x & 4x HD textures!)
		var scale := 1.0
		if sprite_id == 209 or sprite_id == 307:
			scale = 0.92
		elif sprite_id >= 117 and sprite_id <= 121:
			scale = 1.08
		var px := 0.5
		var py := _pivot_y(sprite_id)
		var orig_m: Dictionary = _manifests.get(THEME_ORIGINAL, {})
		var meta: Dictionary = {}
		if age_idx >= 0:
			var ab: Dictionary = orig_m.get("age_buildings", {}).get(stem, {})
			meta = ab.get(str(age_idx), {})
		if meta.is_empty():
			meta = orig_m.get("sprites", {}).get(stem, {})
		var is_hd_dir := not original_hd_assets_root.is_empty() and dir == original_hd_assets_root
		var logical_sz := sz
		if meta.has("w") and meta.has("h"):
			logical_sz = Vector2(float(meta["w"]), float(meta["h"]))
		elif is_hd_dir:
			logical_sz = sz / 4.0
		if not meta.is_empty():
			px = float(meta.get("pivot_x", 0.5))
			py = float(meta.get("pivot_y", py))
		var draw_size := logical_sz * scale
		return {
			"texture": tex,
			"draw_size": draw_size,
			"pivot": Vector2(draw_size.x * px, draw_size.y * py),
		}

	# HQ / 0 A.D. normalized scaling so Nano Banana 1024px or 256px renders fit neatly on isometric tiles
	var target_h := _target_display_height(sprite_id)
	var scale := target_h / maxf(sz.y, 1.0) if sz.y > 260.0 else _display_scale(sprite_id)
	var draw_size := sz * scale
	var pivot := Vector2(draw_size.x * 0.5, draw_size.y * _pivot_y(sprite_id))
	return {
		"texture": tex,
		"draw_size": draw_size,
		"pivot": pivot,
	}


func _target_display_height(sprite_id: int) -> float:
	if sprite_id == 215: return 195.0  # Wonder (4x4)
	if sprite_id == 200: return 155.0  # Town Center (3x3)
	if sprite_id == 209 or sprite_id == 307: return 88.0  # Farm
	if sprite_id == 210: return 74.0   # Stone Wall
	if sprite_id == 201: return 105.0  # House (2x2)
	if sprite_id == 207: return 120.0  # Watch Tower
	if sprite_id >= 200 and sprite_id < 300: return 140.0  # 3x3 Buildings
	if sprite_id >= 117 and sprite_id <= 121: return 92.0  # Naval Ships
	if sprite_id == 116 or sprite_id == 122: return 92.0   # Elephant / BigDaddy
	if sprite_id >= 100 and sprite_id < 200: return 64.0   # Infantry / Cavalry / Cheat troopers
	return 76.0


func _original_sheet_scale(sprite_id: int) -> float:
	match sprite_id:
		117, 118, 119, 120, 121: return 1.04  # Naval ships
		122: return 1.12  # BigDaddy sports car!
		123, 124: return 1.20  # Photon Man / Nuke Trooper
		116, 305: return 1.08  # War Elephant & Wild Elephant
		304, 309, 313: return 1.06  # Wild Gazelle, Lion & Crocodile
		_: return 1.14


func _sheet_display_scale(sprite_id: int) -> float:
	match sprite_id:
		116: return 0.62
		110, 111: return 0.56
		113, 114: return 0.58
		104, 106, 115: return 0.56
		_: return 0.54


func _display_scale(sprite_id: int) -> float:
	if sprite_id >= 117 and sprite_id <= 121:
		return 0.62
	if sprite_id == 116 or sprite_id == 122:
		return 0.72
	if sprite_id == 110 or sprite_id == 111 or sprite_id == 113 or sprite_id == 114:
		return 0.68
	if sprite_id >= 100 and sprite_id < 200:
		return 0.56
	if sprite_id == 209 or sprite_id == 307:
		return 0.85
	if sprite_id == 210:
		return 0.78
	if sprite_id == 215:
		return 0.94
	if sprite_id == 200:
		return 0.78
	if sprite_id == 216:
		return 0.76
	if sprite_id == 201:
		return 0.74
	if sprite_id == 207:
		return 0.72
	if sprite_id >= 200 and sprite_id < 300:
		return 0.76
	if sprite_id == 301:
		return 0.66
	if sprite_id == 305:
		return 0.68
	if sprite_id == 304 or sprite_id == 306 or sprite_id == 308 or sprite_id == 309:
		return 0.64
	return 0.62


func _pivot_y(sprite_id: int) -> float:
	if sprite_id == 209 or sprite_id == 307:
		return 0.54
	if sprite_id >= 117 and sprite_id <= 121:
		return 0.72
	if sprite_id >= 100 and sprite_id < 200:
		return 0.88
	if sprite_id == 207 or sprite_id == 210:
		return 0.82
	if sprite_id >= 200 and sprite_id < 300:
		return 0.70
	return 0.76


func _load_png_image(path: String) -> Image:
	if path.is_empty():
		return null
	var img: Image = null
	var is_res := path.begins_with("res://")
	if is_res:
		if FileAccess.file_exists(path):
			var bytes := FileAccess.get_file_as_bytes(path)
			if not bytes.is_empty():
				var tmp := Image.new()
				if tmp.load_png_from_buffer(bytes) == OK and not tmp.is_empty():
					img = tmp
		if img == null and ResourceLoader.exists(path):
			var res := ResourceLoader.load(path)
			if res is Texture2D:
				var got: Image = res.get_image()
				if got != null and not got.is_empty():
					img = got.duplicate()
		if img == null and OS.has_feature("editor"):
			var abs_path := ProjectSettings.globalize_path(path)
			if FileAccess.file_exists(abs_path):
				img = Image.load_from_file(abs_path)
	else:
		if FileAccess.file_exists(path):
			img = Image.load_from_file(path)
	if img == null or img.is_empty():
		return null
	if img.is_compressed():
		img.decompress()
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	return img


## Loads an uncompressed FORMAT_RGBA8 ImageTexture directly from PNG bytes so exact alpha bytes (245..254 player-color shades) are preserved bit-for-bit!
func _load_png_texture_raw(path: String) -> Texture2D:
	var img := _load_png_image(path)
	if img == null or img.is_empty():
		return null
	return ImageTexture.create_from_image(img)


func _load_png_texture(path: String) -> Texture2D:
	if path.is_empty():
		return null
	var is_res := path.begins_with("res://")
	if is_res:
		if ResourceLoader.exists(path):
			var res := ResourceLoader.load(path)
			if res is Texture2D:
				return res
		if FileAccess.file_exists(path):
			var bytes := FileAccess.get_file_as_bytes(path)
			if not bytes.is_empty():
				var img := Image.new()
				if img.load_png_from_buffer(bytes) == OK and not img.is_empty():
					return ImageTexture.create_from_image(img)
		if OS.has_feature("editor"):
			var abs_path := ProjectSettings.globalize_path(path)
			if FileAccess.file_exists(abs_path):
				var img := Image.load_from_file(abs_path)
				if img != null and not img.is_empty():
					return ImageTexture.create_from_image(img)
		return null
	if not FileAccess.file_exists(path):
		return null
	var ext_img := Image.load_from_file(path)
	if ext_img == null or ext_img.is_empty():
		return null
	return ImageTexture.create_from_image(ext_img)


func _dict_to_texture_entry(data: Dictionary) -> Dictionary:
	if data.is_empty():
		return {}
	var w: int = int(data["width"])
	var h: int = int(data["height"])
	var rgba: PackedByteArray = data["rgba"]
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, rgba)
	var tex := ImageTexture.create_from_image(img)
	return {
		"texture": tex,
		"draw_size": Vector2(w, h),
		"pivot": Vector2(float(data["pivot_x"]), float(data["pivot_y"])),
	}
