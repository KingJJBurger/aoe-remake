class_name ThemeLoader
extends RefCounted

## Interchangeable ThemeLoader supporting live runtime switching:
## - `0ad_ancient`: Authentic 0 A.D. (Wildfire Games, CC-BY-SA 3.0) pre-rendered 2:1 isometric
##   buildings, ships, wildlife, Mediterranean terrain tiles, and 4x4 multi-frame animated unit sheets!
## - `hq_generated`: Painted ancient-world PNG sprites & terrain tiles
## - `pixel_classic`: Crisp procedural Nearest-Neighbor sprites from Rust `aoe-assets`

const THEME_0AD := "0ad_ancient"
const THEME_HQ := "hq_generated"
const THEME_PIXEL_CLASSIC := "pixel_classic"

var active_theme: String = THEME_0AD
var _tile_cache: Dictionary = {}
var _sprite_cache: Dictionary = {}
var _sheet_cache: Dictionary = {}
var _manifest_0ad: Dictionary = {}

const TILE_FILENAMES := {
	0: "tile_grass.png",
	1: "tile_dirt.png",
	2: "tile_sand.png",
	3: "tile_water.png",
	4: "tile_forest_floor.png",
	5: "tile_shallows.png",
}

const SPRITE_STEMS := {
	# Units (100..121)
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
	_load_0ad_manifest()


func _load_0ad_manifest() -> void:
	var res_path := "res://assets/themes/0ad/manifest.json"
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
		_manifest_0ad = parsed


func toggle_theme() -> String:
	if active_theme == THEME_0AD:
		active_theme = THEME_HQ
	elif active_theme == THEME_HQ:
		active_theme = THEME_PIXEL_CLASSIC
	else:
		active_theme = THEME_0AD
	clear_cache()
	return active_theme


func theme_display_label() -> String:
	match active_theme:
		THEME_0AD: return "Theme: 0 A.D. Ancient"
		THEME_HQ: return "Theme: HQ Art"
		_: return "Theme: Classic Pixel"


func clear_cache() -> void:
	_tile_cache.clear()
	_sprite_cache.clear()
	_sheet_cache.clear()


func is_smooth_filtered() -> bool:
	return active_theme != THEME_PIXEL_CLASSIC


func is_0ad() -> bool:
	return active_theme == THEME_0AD


func _theme_dirs() -> Array[String]:
	if active_theme == THEME_0AD:
		return ["res://assets/themes/0ad/", "res://assets/themes/hq/"]
	if active_theme == THEME_HQ:
		return ["res://assets/themes/hq/", "res://assets/themes/0ad/"]
	return []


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


## Returns a 4x4 animated sprite sheet descriptor for `sprite_id` when using the 0 A.D. theme.
func get_unit_sheet(sprite_id: int) -> Dictionary:
	if active_theme != THEME_0AD or not SPRITE_STEMS.has(sprite_id):
		return {}
	if _sheet_cache.has(sprite_id):
		return _sheet_cache[sprite_id]

	if _manifest_0ad.is_empty():
		_load_0ad_manifest()

	var stem: String = SPRITE_STEMS[sprite_id]
	var sheets: Dictionary = _manifest_0ad.get("sheets", {})
	var meta: Dictionary = sheets.get(stem, {})
	var sheet_file: String = str(meta.get("file", "sheet_%s.png" % stem))
	var tex := _load_png_texture("res://assets/themes/0ad/" + sheet_file)
	if tex == null:
		_sheet_cache[sprite_id] = {}
		return {}

	var cols: int = int(meta.get("cols", 4))
	var rows: int = int(meta.get("rows", 4))
	var fw: int = int(meta.get("frame_w", int(tex.get_width() / maxi(cols, 1))))
	var fh: int = int(meta.get("frame_h", int(tex.get_height() / maxi(rows, 1))))
	var scale := _sheet_display_scale(sprite_id)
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


func get_sprite_texture(bridge: AoeGameBridge, sprite_id: int, color_rgb: Array) -> Dictionary:
	if active_theme != THEME_PIXEL_CLASSIC and SPRITE_STEMS.has(sprite_id):
		var key := "%s:%d" % [active_theme, sprite_id]
		if _sprite_cache.has(key):
			return _sprite_cache[key]
		var fname := "%s.png" % str(SPRITE_STEMS[sprite_id])
		for dir in _theme_dirs():
			var tex := _load_png_texture(dir + fname)
			if tex != null:
				var sz := tex.get_size()
				var scale := _display_scale(sprite_id)
				var draw_size := sz * scale
				var pivot := Vector2(draw_size.x * 0.5, draw_size.y * _pivot_y(sprite_id))
				var entry := {
					"texture": tex,
					"draw_size": draw_size,
					"pivot": pivot,
				}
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


func _sheet_display_scale(sprite_id: int) -> float:
	match sprite_id:
		116: return 0.62  # War Elephant
		110, 111: return 0.56  # Catapult / Ballista
		113, 114: return 0.58  # Chariots
		104, 106, 115: return 0.56  # Cavalry / Scout / Horse Archer
		_: return 0.54  # Infantry / Villager / Priest


func _display_scale(sprite_id: int) -> float:
	if sprite_id >= 117 and sprite_id <= 121:
		return 0.62  # Naval Ships
	if sprite_id == 116:
		return 0.72  # War Elephant
	if sprite_id == 110 or sprite_id == 111 or sprite_id == 113 or sprite_id == 114:
		return 0.68  # Siege & Chariots
	if sprite_id >= 100 and sprite_id < 200:
		return 0.56  # Infantry & Cavalry
	if sprite_id == 209 or sprite_id == 307:
		return 0.85  # Farm 2x2 wheat plot
	if sprite_id == 210:
		return 0.78  # Stone Wall 1x1
	if sprite_id == 215:
		return 0.94  # Monumental Wonder (4x4)
	if sprite_id == 200:
		return 0.78  # Town Center (3x3)
	if sprite_id == 216:
		return 0.76  # Coastal Dock (3x3)
	if sprite_id == 201:
		return 0.74  # House (2x2)
	if sprite_id == 207:
		return 0.72  # Watch Tower
	if sprite_id >= 200 and sprite_id < 300:
		return 0.76  # 3x3 Buildings & Foundation
	if sprite_id == 301:
		return 0.66  # Tree
	if sprite_id == 305:
		return 0.68  # Wild Elephant
	if sprite_id == 304 or sprite_id == 306 or sprite_id == 308:
		return 0.64  # Gazelle / Fish / Artifact
	return 0.62


func _pivot_y(sprite_id: int) -> float:
	if sprite_id == 209 or sprite_id == 307:
		return 0.54  # Flat isometric Farm plot
	if sprite_id >= 117 and sprite_id <= 121:
		return 0.72  # Ship hull waterline
	if sprite_id >= 100 and sprite_id < 200:
		return 0.88  # Feet / Wheels on ground
	if sprite_id == 207 or sprite_id == 210:
		return 0.82  # Tower & Wall base
	if sprite_id >= 200 and sprite_id < 300:
		return 0.70  # Isometric building base center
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
