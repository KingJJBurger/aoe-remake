class_name ThemeLoader
extends RefCounted

## Interchangeable ThemeLoader supporting live runtime switching:
## - `hq_generated`: 41 High-Quality painted ancient-world PNG sprites & terrain tiles
## - `pixel_classic`: Crisp procedural Nearest-Neighbor sprites from Rust `aoe-assets`
## - Future M4: `original_cd` via `genie-rs` BYOA importer

const THEME_HQ := "hq_generated"
const THEME_PIXEL_CLASSIC := "pixel_classic"

var active_theme: String = THEME_HQ
var _tile_cache: Dictionary = {}
var _sprite_cache: Dictionary = {}

const HQ_TILE_FILES := {
	0: "res://assets/themes/hq/tile_grass.png",
	1: "res://assets/themes/hq/tile_dirt.png",
	2: "res://assets/themes/hq/tile_sand.png",
	3: "res://assets/themes/hq/tile_water.png",
	4: "res://assets/themes/hq/tile_forest_floor.png",
}

const HQ_SPRITE_FILES := {
	# Units (100..111)
	100: "res://assets/themes/hq/unit_villager.png",
	101: "res://assets/themes/hq/unit_clubman.png",
	102: "res://assets/themes/hq/unit_axeman.png",
	103: "res://assets/themes/hq/unit_bowman.png",
	104: "res://assets/themes/hq/unit_scout.png",
	105: "res://assets/themes/hq/unit_swordsman.png",
	106: "res://assets/themes/hq/unit_cavalry.png",
	107: "res://assets/themes/hq/unit_slinger.png",
	108: "res://assets/themes/hq/unit_hoplite.png",
	109: "res://assets/themes/hq/unit_priest.png",
	110: "res://assets/themes/hq/unit_catapult.png",
	111: "res://assets/themes/hq/unit_ballista.png",
	# Buildings (200..215)
	200: "res://assets/themes/hq/building_town_center.png",
	201: "res://assets/themes/hq/building_house.png",
	202: "res://assets/themes/hq/building_granary.png",
	203: "res://assets/themes/hq/building_storage_pit.png",
	204: "res://assets/themes/hq/building_barracks.png",
	205: "res://assets/themes/hq/building_archery_range.png",
	206: "res://assets/themes/hq/building_stable.png",
	207: "res://assets/themes/hq/building_watch_tower.png",
	208: "res://assets/themes/hq/building_market.png",
	209: "res://assets/themes/hq/building_farm.png",
	210: "res://assets/themes/hq/building_stone_wall.png",
	211: "res://assets/themes/hq/building_temple.png",
	212: "res://assets/themes/hq/building_academy.png",
	213: "res://assets/themes/hq/building_siege_workshop.png",
	214: "res://assets/themes/hq/building_government_center.png",
	215: "res://assets/themes/hq/building_wonder.png",
	# Resources, Wildlife & Map Objectives (300..308)
	300: "res://assets/themes/hq/resource_berry_bush.png",
	301: "res://assets/themes/hq/resource_tree.png",
	302: "res://assets/themes/hq/resource_gold_mine.png",
	303: "res://assets/themes/hq/resource_stone_mine.png",
	304: "res://assets/themes/hq/resource_gazelle.png",
	305: "res://assets/themes/hq/resource_elephant.png",
	306: "res://assets/themes/hq/resource_fish.png",
	307: "res://assets/themes/hq/building_farm.png",
	308: "res://assets/themes/hq/map_artifact.png",
}


func toggle_theme() -> String:
	active_theme = THEME_PIXEL_CLASSIC if active_theme == THEME_HQ else THEME_HQ
	clear_cache()
	return active_theme


func clear_cache() -> void:
	_tile_cache.clear()
	_sprite_cache.clear()


func is_hq() -> bool:
	return active_theme == THEME_HQ


func get_tile_texture(bridge: AoeGameBridge, tile_type_id: int) -> Dictionary:
	if _tile_cache.has(tile_type_id):
		return _tile_cache[tile_type_id]

	if active_theme == THEME_HQ and HQ_TILE_FILES.has(tile_type_id):
		var tex := _load_png_texture(HQ_TILE_FILES[tile_type_id])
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


func get_sprite_texture(bridge: AoeGameBridge, sprite_id: int, color_rgb: Array) -> Dictionary:
	if active_theme == THEME_HQ and HQ_SPRITE_FILES.has(sprite_id):
		var key := "hq:%d" % sprite_id
		if _sprite_cache.has(key):
			return _sprite_cache[key]
		var tex := _load_png_texture(HQ_SPRITE_FILES[sprite_id])
		if tex != null:
			var sz := tex.get_size()
			var scale := _hq_display_scale(sprite_id)
			var draw_size := sz * scale
			var pivot := Vector2(draw_size.x * 0.5, draw_size.y * _hq_pivot_y(sprite_id))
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


func _hq_display_scale(sprite_id: int) -> float:
	if sprite_id == 110 or sprite_id == 111:
		return 0.72  # Catapult / Ballista
	if sprite_id >= 100 and sprite_id < 200:
		return 0.56  # Infantry & Cavalry
	if sprite_id == 209 or sprite_id == 307:
		return 0.85  # Farm 2x2 wheat plot
	if sprite_id == 210:
		return 0.92  # Stone Wall 1x1
	if sprite_id == 215:
		return 0.96  # Monumental Wonder (4x4)
	if sprite_id == 200:
		return 0.78  # Town Center (3x3)
	if sprite_id == 201:
		return 0.74  # House (2x2)
	if sprite_id == 207:
		return 0.72  # Watch Tower
	if sprite_id >= 200 and sprite_id < 300:
		return 0.76  # 3x3 Buildings
	if sprite_id == 301:
		return 0.66  # Tree cluster
	if sprite_id == 305:
		return 0.68  # Elephant
	if sprite_id == 304 or sprite_id == 306 or sprite_id == 308:
		return 0.64  # Gazelle / Fish / Artifact
	return 0.62


func _hq_pivot_y(sprite_id: int) -> float:
	if sprite_id == 209 or sprite_id == 307:
		return 0.52  # Flat isometric Farm plot
	if sprite_id >= 100 and sprite_id < 200:
		return 0.90  # Feet / Wheels on ground
	if sprite_id == 207 or sprite_id == 210:
		return 0.84  # Tower & Wall base
	if sprite_id >= 200 and sprite_id < 300:
		return 0.72  # Isometric building base center
	return 0.76


func _load_png_texture(res_path: String) -> Texture2D:
	if ResourceLoader.exists(res_path):
		var res := ResourceLoader.load(res_path)
		if res is Texture2D:
			return res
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
