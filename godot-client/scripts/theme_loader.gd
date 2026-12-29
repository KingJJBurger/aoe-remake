class_name ThemeLoader
extends RefCounted

const ProceduralIconsScript := preload("res://scripts/theme/procedural_icons.gd")
const OriginalManifestScript := preload("res://scripts/theme/original_manifest.gd")
const AtlasesScript := preload("res://scripts/theme/atlases.gd")
const SpriteSheetsScript := preload("res://scripts/theme/sprite_sheets.gd")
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
	OriginalManifestScript._detect_and_load_original_assets(self)


func _detect_and_load_original_hd_assets() -> void:
	OriginalManifestScript._detect_and_load_original_hd_assets(self)


func _resolve_orig_file(rel_path: String) -> String:
	return OriginalManifestScript._resolve_orig_file(self, rel_path)


func _is_orig_dir(dir: String) -> bool:
	return OriginalManifestScript._is_orig_dir(self, dir)


func _try_load_manifest_exact(theme_key: String, path: String) -> bool:
	return OriginalManifestScript._try_load_manifest_exact(self, theme_key, path)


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
	OriginalManifestScript._load_manifest(self, theme_key, res_path)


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


func get_terrain_atlas(atlas_name: String) -> Dictionary:
	return AtlasesScript.get_terrain_atlas(self, atlas_name)


func get_border_atlas(atlas_name: String) -> Dictionary:
	return AtlasesScript.get_border_atlas(self, atlas_name)


func get_terrain_anim_atlas(atlas_name: String) -> Dictionary:
	return AtlasesScript.get_terrain_anim_atlas(self, atlas_name)


func get_border_anim_atlas(atlas_name: String) -> Dictionary:
	return AtlasesScript.get_border_anim_atlas(self, atlas_name)


func get_shallows_overlay() -> Dictionary:
	return AtlasesScript.get_shallows_overlay(self)


func get_tileedge_atlas(kind: String) -> Dictionary:
	return AtlasesScript.get_tileedge_atlas(self, kind)


func get_fx_strip(fx_key: String) -> Dictionary:
	return AtlasesScript.get_fx_strip(self, fx_key)


func get_eagle_5dir_sheet() -> Dictionary:
	return AtlasesScript.get_eagle_5dir_sheet(self)


func get_construction_stage(kind_str: String, footprint: int, stage: int) -> Dictionary:
	return AtlasesScript.get_construction_stage(self, kind_str, footprint, stage)


func get_decay_sheet(sprite_id: int, tier: int = 0) -> Dictionary:
	return AtlasesScript.get_decay_sheet(self, sprite_id, tier)


func get_cursor(cursor_key: String) -> Dictionary:
	return AtlasesScript.get_cursor(self, cursor_key)


func get_player_palettes() -> Array:
	return AtlasesScript.get_player_palettes(self)


func get_named_original_sprite(stem: String, sprite_id: int) -> Dictionary:
	return AtlasesScript.get_named_original_sprite(self, stem, sprite_id)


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

func get_icon(icon_key: String) -> Texture2D:
	return OriginalManifestScript.get_icon(self, icon_key)


func _make_procedural_stat_icon(icon_key: String) -> ImageTexture:
	return ProceduralIconsScript._make_procedural_stat_icon(icon_key)


func get_building_icon(icon_key: String, age_idx: int, civ_name: String, player_slot: int = 0, tier_override: int = -1) -> Texture2D:
	return ProceduralIconsScript.get_building_icon(self, icon_key, age_idx, civ_name, player_slot, tier_override)


func _compose_building_icon(src: Image, player_slot: int, is_orig_raw: bool) -> ImageTexture:
	return ProceduralIconsScript._compose_building_icon(self, src, player_slot, is_orig_raw)


func get_trade_icon(from_res: String, to_res: String) -> Texture2D:
	return ProceduralIconsScript.get_trade_icon(self, from_res, to_res)


func _resource_icon_image(res_name: String) -> Image:
	return ProceduralIconsScript._resource_icon_image(self, res_name)


func _compose_trade_icon(from_res: String, to_res: String) -> ImageTexture:
	return ProceduralIconsScript._compose_trade_icon(self, from_res, to_res)


func get_unit_sheet(sprite_id: int, tier: int = 0) -> Dictionary:
	return SpriteSheetsScript.get_unit_sheet(self, sprite_id, tier)


func get_villager_sheet(role_name: String) -> Dictionary:
	return SpriteSheetsScript.get_villager_sheet(self, role_name)


func get_villager_carry_sheet(carry_kind: String, role_name: String) -> Dictionary:
	return SpriteSheetsScript.get_villager_carry_sheet(self, carry_kind, role_name)


func get_artifact_sheet(is_owned: bool) -> Dictionary:
	return SpriteSheetsScript.get_artifact_sheet(self, is_owned)


func get_wildlife_sheet(sprite_id: int) -> Dictionary:
	return SpriteSheetsScript.get_wildlife_sheet(self, sprite_id)


func get_wildlife_run_sheet(sprite_id: int) -> Dictionary:
	return SpriteSheetsScript.get_wildlife_run_sheet(self, sprite_id)


func _load_named_sheet(stem: String, sprite_id: int) -> Dictionary:
	return SpriteSheetsScript._load_named_sheet(self, stem, sprite_id)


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


func get_building_texture(bridge: AoeGameBridge, sprite_id: int, owner_age: int, color_rgb: Array, owner_civ: String = "") -> Dictionary:
	return SpriteSheetsScript.get_building_texture(self, bridge, sprite_id, owner_age, color_rgb, owner_civ)


func get_tower_texture(bridge: AoeGameBridge, tower_tier: int, color_rgb: Array, civ_name: String) -> Dictionary:
	return SpriteSheetsScript.get_tower_texture(self, bridge, tower_tier, color_rgb, civ_name)


func get_wall_texture(bridge: AoeGameBridge, wall_age_idx: int, color_rgb: Array, civ_name: String, variant: int) -> Dictionary:
	return SpriteSheetsScript.get_wall_texture(self, bridge, wall_age_idx, color_rgb, civ_name, variant)


func get_sprite_texture(bridge: AoeGameBridge, sprite_id: int, color_rgb: Array) -> Dictionary:
	return SpriteSheetsScript.get_sprite_texture(self, bridge, sprite_id, color_rgb)


func _make_static_entry(tex: Texture2D, sprite_id: int, dir: String, stem: String, age_idx: int) -> Dictionary:
	return SpriteSheetsScript._make_static_entry(self, tex, sprite_id, dir, stem, age_idx)


func _target_display_height(sprite_id: int) -> float:
	return SpriteSheetsScript._target_display_height(sprite_id)


func _original_sheet_scale(sprite_id: int) -> float:
	return SpriteSheetsScript._original_sheet_scale(sprite_id)


func _sheet_display_scale(sprite_id: int) -> float:
	return SpriteSheetsScript._sheet_display_scale(sprite_id)


func _display_scale(sprite_id: int) -> float:
	return SpriteSheetsScript._display_scale(sprite_id)


func _pivot_y(sprite_id: int) -> float:
	return SpriteSheetsScript._pivot_y(sprite_id)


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
