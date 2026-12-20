class_name ThemeLoader
extends RefCounted

## Interchangeable ThemeLoader supporting live runtime switching:
## - `original_1997`: Local BYOA extracted Age of Empires (1997) DRS/SLP graphics + 4-Age buildings + animated sheets
## - `0ad_ancient`: Authentic 0 A.D. (Wildfire Games, CC-BY-SA 3.0) pre-rendered 2:1 isometric sprites & 4x4 sheets
## - `hq_generated`: Nano Banana Enhanced painted ancient-world sprites & 4-Age buildings
## - `pixel_classic`: Crisp procedural Nearest-Neighbor sprites from Rust `aoe-assets`

const THEME_ORIGINAL := "original_1997"
const THEME_0AD := "0ad_ancient"
const THEME_HQ := "hq_generated"
const THEME_PIXEL_CLASSIC := "pixel_classic"

var active_theme: String = THEME_0AD
var _tile_cache: Dictionary = {}
var _sprite_cache: Dictionary = {}
var _sheet_cache: Dictionary = {}
var _backdrop_cache: Dictionary = {}
var _manifests: Dictionary = {}
var has_original_assets: bool = false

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
}


func _init() -> void:
	_load_manifest(THEME_ORIGINAL, "res://assets/themes/original/manifest.json")
	_load_manifest(THEME_0AD, "res://assets/themes/0ad/manifest.json")
	has_original_assets = not _manifests.get(THEME_ORIGINAL, {}).is_empty()
	if has_original_assets:
		active_theme = THEME_ORIGINAL


func _load_manifest(theme_key: String, res_path: String) -> void:
	var txt := ""
	if FileAccess.file_exists(res_path):
		txt = FileAccess.get_file_as_string(res_path)
	else:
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
	list.append(THEME_0AD)
	list.append(THEME_HQ)
	list.append(THEME_PIXEL_CLASSIC)
	return list


func set_theme(theme_key: String) -> String:
	if theme_key == THEME_ORIGINAL and not has_original_assets:
		theme_key = THEME_0AD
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
		THEME_0AD: return "Theme: 0 A.D. Ancient"
		THEME_HQ: return "Theme: Enhanced HQ"
		_: return "Theme: Classic Pixel"


func clear_cache() -> void:
	_tile_cache.clear()
	_sprite_cache.clear()
	_sheet_cache.clear()
	_backdrop_cache.clear()


func is_smooth_filtered() -> bool:
	return active_theme == THEME_0AD or active_theme == THEME_HQ


func is_original() -> bool:
	return active_theme == THEME_ORIGINAL


func _theme_dirs() -> Array[String]:
	match active_theme:
		THEME_ORIGINAL:
			return ["res://assets/themes/original/", "res://assets/themes/0ad/", "res://assets/themes/hq/"]
		THEME_0AD:
			return ["res://assets/themes/0ad/", "res://assets/themes/hq/"]
		THEME_HQ:
			return ["res://assets/themes/hq/", "res://assets/themes/0ad/"]
		_:
			return []


func get_menu_backdrop(kind: String) -> Texture2D:
	var key := "%s:%s" % [active_theme, kind]
	if _backdrop_cache.has(key):
		return _backdrop_cache[key]
	var fname := "%s_bg.png" % kind
	var search_dirs: Array[String] = []
	if active_theme == THEME_HQ:
		search_dirs = ["res://assets/themes/hq/", "res://assets/themes/original/"]
	elif active_theme == THEME_ORIGINAL:
		search_dirs = ["res://assets/themes/original/", "res://assets/themes/hq/"]
	else:
		search_dirs = ["res://assets/themes/hq/", "res://assets/themes/original/"]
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
			var tex := _load_png_texture(dir + fname)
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


## Returns a 4x4 animated sprite sheet descriptor for `sprite_id` (Original 1997 or 0 A.D. theme).
func get_unit_sheet(sprite_id: int) -> Dictionary:
	if (active_theme != THEME_0AD and active_theme != THEME_ORIGINAL) or not SPRITE_STEMS.has(sprite_id):
		return {}
	if _sheet_cache.has(sprite_id):
		return _sheet_cache[sprite_id]

	var manifest: Dictionary = _manifests.get(active_theme, {})
	var stem: String = SPRITE_STEMS[sprite_id]
	var sheets: Dictionary = manifest.get("sheets", {})
	var meta: Dictionary = sheets.get(stem, {})
	var sheet_file: String = str(meta.get("file", "sheet_%s.png" % stem))
	var base_dir := "res://assets/themes/original/" if active_theme == THEME_ORIGINAL else "res://assets/themes/0ad/"
	var tex := _load_png_texture(base_dir + sheet_file)
	if tex == null:
		_sheet_cache[sprite_id] = {}
		return {}

	var cols: int = int(meta.get("cols", 4))
	var rows: int = int(meta.get("rows", 4))
	var fw: int = int(meta.get("frame_w", int(tex.get_width() / maxi(cols, 1))))
	var fh: int = int(meta.get("frame_h", int(tex.get_height() / maxi(rows, 1))))
	var scale := _original_sheet_scale(sprite_id) if active_theme == THEME_ORIGINAL else _sheet_display_scale(sprite_id)
	var draw_size := Vector2(float(fw) * scale, float(fh) * scale)
	var pivot := Vector2(draw_size.x * float(meta.get("pivot_x", 0.50)), draw_size.y * float(meta.get("pivot_y", 0.80)))
	var entry := {
		"texture": tex,
		"cols": cols,
		"rows": rows,
		"frame_w": fw,
		"frame_h": fh,
		"draw_size": draw_size,
		"pivot": pivot,
	}
	_sheet_cache[sprite_id] = entry
	return entry


## Returns an Age-specific building texture (`_age0.._age3`) if available in the active theme, else falls back cleanly.
func get_building_texture(bridge: AoeGameBridge, sprite_id: int, owner_age: int, color_rgb: Array) -> Dictionary:
	var age_clamped := clampi(owner_age, 0, 3)
	if active_theme != THEME_PIXEL_CLASSIC and SPRITE_STEMS.has(sprite_id):
		var key := "%s:b:%d:a%d" % [active_theme, sprite_id, age_clamped]
		if _sprite_cache.has(key):
			return _sprite_cache[key]
		var stem: String = str(SPRITE_STEMS[sprite_id])
		var age_fname := "%s_age%d.png" % [stem, age_clamped]
		var primary_dir := _theme_dirs()[0] if not _theme_dirs().is_empty() else ""
		if not primary_dir.is_empty():
			var tex := _load_png_texture(primary_dir + age_fname)
			if tex != null:
				var entry := _make_static_entry(tex, sprite_id, primary_dir, stem, age_clamped)
				_sprite_cache[key] = entry
				return entry
	return get_sprite_texture(bridge, sprite_id, color_rgb)


func get_sprite_texture(bridge: AoeGameBridge, sprite_id: int, color_rgb: Array) -> Dictionary:
	if active_theme != THEME_PIXEL_CLASSIC and SPRITE_STEMS.has(sprite_id):
		var key := "%s:%d" % [active_theme, sprite_id]
		if _sprite_cache.has(key):
			return _sprite_cache[key]
		var stem := str(SPRITE_STEMS[sprite_id])
		var fname := "%s.png" % stem
		for dir in _theme_dirs():
			var tex := _load_png_texture(dir + fname)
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
	if dir.ends_with("/original/"):
		# Authentic 1997 Genie SLP native pixel proportions + exact SLP hotspot pivot!
		var scale := 1.0
		if sprite_id == 209 or sprite_id == 307:
			scale = 0.92
		elif sprite_id >= 117 and sprite_id <= 121:
			scale = 1.08
		var draw_size := sz * scale
		var px := 0.5
		var py := _pivot_y(sprite_id)
		var orig_m: Dictionary = _manifests.get(THEME_ORIGINAL, {})
		var meta: Dictionary = {}
		if age_idx >= 0:
			var ab: Dictionary = orig_m.get("age_buildings", {}).get(stem, {})
			meta = ab.get(str(age_idx), {})
		if meta.is_empty():
			meta = orig_m.get("sprites", {}).get(stem, {})
		if not meta.is_empty():
			px = float(meta.get("pivot_x", 0.5))
			py = float(meta.get("pivot_y", py))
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
		122: return 1.15  # BigDaddy sports car!
		123, 124: return 1.25  # Photon Man / Nuke Trooper
		116: return 1.10  # War Elephant
		_: return 1.18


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
	if sprite_id == 304 or sprite_id == 306 or sprite_id == 308:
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


func _load_png_texture(res_path: String) -> Texture2D:
	if ResourceLoader.exists(res_path):
		var res := ResourceLoader.load(res_path)
		if res is Texture2D:
			return res
	if FileAccess.file_exists(res_path):
		var bytes := FileAccess.get_file_as_bytes(res_path)
		if not bytes.is_empty():
			var img := Image.new()
			if img.load_png_from_buffer(bytes) == OK and not img.is_empty():
				return ImageTexture.create_from_image(img)
	var abs_path := ProjectSettings.globalize_path(res_path)
	if not FileAccess.file_exists(abs_path):
		return null
	var img := Image.load_from_file(abs_path)
	if img == null or img.is_empty():
		return null
	return ImageTexture.create_from_image(img)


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
