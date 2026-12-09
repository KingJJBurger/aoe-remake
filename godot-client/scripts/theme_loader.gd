class_name ThemeLoader
extends RefCounted

## Interchangeable ThemeLoader (M1: PixelClassic active; M6: Enhanced ThemePack slot).
## Zero simulation logic; strictly converts Rust `aoe-assets` RGBA surfaces into Nearest-Neighbor textures.

const THEME_PIXEL_CLASSIC := "pixel_classic"
const THEME_ENHANCED := "enhanced"

var active_theme: String = THEME_PIXEL_CLASSIC
var _tile_cache: Dictionary = {}
var _sprite_cache: Dictionary = {}


func set_theme(theme_id: String) -> void:
	if theme_id == THEME_ENHANCED:
		push_warning("Enhanced ThemePack is scheduled for Milestone 6; keeping PixelClassic fallback.")
		active_theme = THEME_PIXEL_CLASSIC
	else:
		active_theme = THEME_PIXEL_CLASSIC
	clear_cache()


func clear_cache() -> void:
	_tile_cache.clear()
	_sprite_cache.clear()


func get_tile_texture(bridge: AoeGameBridge, tile_type_id: int) -> Dictionary:
	if _tile_cache.has(tile_type_id):
		return _tile_cache[tile_type_id]
	var data: Dictionary = bridge.get_tile_surface(tile_type_id)
	var entry := _dict_to_texture_entry(data)
	_tile_cache[tile_type_id] = entry
	return entry


func get_sprite_texture(bridge: AoeGameBridge, sprite_id: int, color_rgb: Array) -> Dictionary:
	var r: int = int(color_rgb[0]) if color_rgb.size() >= 3 else 200
	var g: int = int(color_rgb[1]) if color_rgb.size() >= 3 else 200
	var b: int = int(color_rgb[2]) if color_rgb.size() >= 3 else 200
	var key := "%d:%d,%d,%d" % [sprite_id, r, g, b]
	if _sprite_cache.has(key):
		return _sprite_cache[key]
	var data: Dictionary = bridge.get_sprite_surface(sprite_id, r, g, b)
	var entry := _dict_to_texture_entry(data)
	_sprite_cache[key] = entry
	return entry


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
		"pivot": Vector2(float(data["pivot_x"]), float(data["pivot_y"])),
		"size": Vector2(w, h),
	}
