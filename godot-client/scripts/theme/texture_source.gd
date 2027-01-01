extends RefCounted

## Shared asset names and texture decoding for imported, external and generated graphics.
## Raw decoding preserves the alpha values used for player colors.

const TILE_FILENAMES := {
	0: "tile_grass.png",
	1: "tile_dirt.png",
	2: "tile_sand.png",
	3: "tile_water.png",
	4: "tile_forest_floor.png",
	5: "tile_shallows.png",
	6: "tile_deep_water.png",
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


static func _load_png_image(path: String) -> Image:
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
static func _load_png_texture_raw(path: String) -> Texture2D:
	var img := _load_png_image(path)
	if img == null or img.is_empty():
		return null
	return ImageTexture.create_from_image(img)


static func _load_png_texture(path: String) -> Texture2D:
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


static func _dict_to_texture_entry(data: Dictionary) -> Dictionary:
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
