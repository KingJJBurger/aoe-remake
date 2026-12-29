extends RefCounted

## Returns raw Image + grid metadata for an Original 1997 terrain atlas (`grass`, `sand`, `dirt`, `forest`, `water`, `shallows`).
static func get_terrain_atlas(loader, atlas_name: String) -> Dictionary:
	var key := "ter:%s" % atlas_name
	if loader._atlas_cache.has(key):
		return loader._atlas_cache[key]
	if not loader.is_original() or loader.original_assets_root.is_empty():
		return {}
	var manifest: Dictionary = loader._manifests.get(loader.THEME_ORIGINAL, {})
	var meta: Dictionary = manifest.get("terrain_atlases", {}).get(atlas_name, {})
	if meta.is_empty():
		loader._atlas_cache[key] = {}
		return {}
	var img = loader._load_png_image(loader.original_assets_root + str(meta.get("file", "")))
	if img == null:
		loader._atlas_cache[key] = {}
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
	loader._atlas_cache[key] = entry
	return entry


## Returns raw Image + grid metadata for an Original 1997 BORDER.DRS atlas (`water_sand`, `grass_sand`, `grass_dirt`, `shallows_sand`).
static func get_border_atlas(loader, atlas_name: String) -> Dictionary:
	var key := "brd:%s" % atlas_name
	if loader._atlas_cache.has(key):
		return loader._atlas_cache[key]
	if not loader.is_original() or loader.original_assets_root.is_empty():
		return {}
	var manifest: Dictionary = loader._manifests.get(loader.THEME_ORIGINAL, {})
	var meta: Dictionary = manifest.get("border_atlases", {}).get(atlas_name, {})
	if meta.is_empty():
		loader._atlas_cache[key] = {}
		return {}
	var img = loader._load_png_image(loader.original_assets_root + str(meta.get("file", "")))
	if img == null:
		loader._atlas_cache[key] = {}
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
	loader._atlas_cache[key] = entry
	return entry


## Returns raw Image + grid metadata for Original 1997 GPU water animation masks (`water`, `shallows`).
static func get_terrain_anim_atlas(loader, atlas_name: String) -> Dictionary:
	var key := "ter_anim:%s" % atlas_name
	if loader._atlas_cache.has(key):
		return loader._atlas_cache[key]
	if not loader.is_original() or loader.original_assets_root.is_empty():
		return {}
	var manifest: Dictionary = loader._manifests.get(loader.THEME_ORIGINAL, {})
	var meta: Dictionary = manifest.get("terrain_anim_atlases", {}).get(atlas_name, {})
	if meta.is_empty():
		loader._atlas_cache[key] = {}
		return {}
	var img = loader._load_png_image(loader.original_assets_root + str(meta.get("file", "")))
	if img == null:
		loader._atlas_cache[key] = {}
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
	loader._atlas_cache[key] = entry
	return entry


## Returns raw Image + grid metadata for Original 1997 BORDER.DRS water animation masks (`water_sand`, `shallows_sand`).
static func get_border_anim_atlas(loader, atlas_name: String) -> Dictionary:
	var key := "brd_anim:%s" % atlas_name
	if loader._atlas_cache.has(key):
		return loader._atlas_cache[key]
	if not loader.is_original() or loader.original_assets_root.is_empty():
		return {}
	var manifest: Dictionary = loader._manifests.get(loader.THEME_ORIGINAL, {})
	var meta: Dictionary = manifest.get("border_anim_atlases", {}).get(atlas_name, {})
	if meta.is_empty():
		loader._atlas_cache[key] = {}
		return {}
	var img = loader._load_png_image(loader.original_assets_root + str(meta.get("file", "")))
	if img == null:
		loader._atlas_cache[key] = {}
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
	loader._atlas_cache[key] = entry
	return entry


## Returns raw Image + per-frame hotspot metadata for Original 1997 Shallows / Wasserfurt overlay (GRAPHICS.DRS SLP 596).
static func get_shallows_overlay(loader) -> Dictionary:
	var key := "shallows_overlay"
	if loader._atlas_cache.has(key):
		return loader._atlas_cache[key]
	if not loader.is_original() or loader.original_assets_root.is_empty():
		return {}
	var manifest: Dictionary = loader._manifests.get(loader.THEME_ORIGINAL, {})
	var meta: Dictionary = manifest.get("shallows_overlay", {})
	if meta.is_empty():
		loader._atlas_cache[key] = {}
		return {}
	var img = loader._load_png_image(loader.original_assets_root + str(meta.get("file", "")))
	if img == null:
		loader._atlas_cache[key] = {}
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
	loader._atlas_cache[key] = entry
	return entry


## Returns raw 47-frame Image strip for Original 1997 TILEEDGE.DAT (INTERFAC.DRS #50800) shroud/fog edges.
static func get_tileedge_atlas(loader, kind: String) -> Dictionary:
	var key := "tileedge_" + kind
	if loader._atlas_cache.has(key):
		return loader._atlas_cache[key]
	if not loader.is_original() or loader.original_assets_root.is_empty():
		return {}
	var manifest: Dictionary = loader._manifests.get(loader.THEME_ORIGINAL, {})
	var meta: Dictionary = manifest.get("tileedge", {})
	if meta.is_empty() or not meta.has(kind):
		loader._atlas_cache[key] = {}
		return {}
	var img = loader._load_png_image(loader.original_assets_root + str(meta.get(kind, "")))
	if img == null:
		loader._atlas_cache[key] = {}
		return {}
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var entry := {
		"image": img,
		"cell_w": int(meta.get("cell_w", 65)),
		"cell_h": int(meta.get("cell_h", 33)),
		"count": int(meta.get("count", 47)),
	}
	loader._atlas_cache[key] = entry
	return entry


## Returns an animated horizontal FX strip (`fire_small`, `fire_med`, `fire_large`, `smoke`, `rally_flag`, `move_click`, etc.).
static func get_fx_strip(loader, fx_key: String) -> Dictionary:
	if loader._fx_cache.has(fx_key):
		return loader._fx_cache[fx_key]
	if not loader.is_original() or loader.original_assets_root.is_empty():
		return {}
	var manifest: Dictionary = loader._manifests.get(loader.THEME_ORIGINAL, {})
	var meta: Dictionary = manifest.get("fx", {}).get(fx_key, {})
	if meta.is_empty():
		loader._fx_cache[fx_key] = {}
		return {}
	var full_p = loader._resolve_orig_file(str(meta.get("file", "")))
	var tex = loader._load_png_texture_raw(full_p)
	if tex == null:
		loader._fx_cache[fx_key] = {}
		return {}
	var count: int = maxi(int(meta.get("count", 1)), 1)
	var fw: int = int(meta.get("frame_w", 32))
	var fh: int = int(meta.get("frame_h", 32))
	var is_hd_file = not loader.original_hd_assets_root.is_empty() and full_p.begins_with(loader.original_hd_assets_root)
	var src_scale: float = (float(tex.get_width()) / maxf(float(fw * count), 1.0)) if is_hd_file else 1.0
	var entry := {
		"texture": tex,
		"count": count,
		"frame_w": fw,
		"frame_h": fh,
		"src_scale": src_scale,
		"pivot": Vector2(float(fw) * float(meta.get("pivot_x", 0.5)), float(fh) * float(meta.get("pivot_y", 0.85))),
	}
	loader._fx_cache[fx_key] = entry
	return entry


## Returns the authentic 1997 5-direction soaring Eagle sheet (SLP 404: 5 rows S/SW/W/NW/N x 12 frames).
static func get_eagle_5dir_sheet(loader) -> Dictionary:
	const KEY := "__eagle_5dir"
	if loader._fx_cache.has(KEY):
		return loader._fx_cache[KEY]
	if not loader.is_original() or loader.original_assets_root.is_empty():
		return {}
	var manifest: Dictionary = loader._manifests.get(loader.THEME_ORIGINAL, {})
	var meta: Dictionary = manifest.get("fx", {}).get("eagle_5dir", {})
	if meta.is_empty():
		loader._fx_cache[KEY] = {}
		return {}
	var full_p = loader._resolve_orig_file(str(meta.get("file", "")))
	var tex = loader._load_png_texture_raw(full_p)
	if tex == null:
		loader._fx_cache[KEY] = {}
		return {}
	var frames: int = maxi(int(meta.get("frames", 12)), 1)
	var is_hd_file = not loader.original_hd_assets_root.is_empty() and full_p.begins_with(loader.original_hd_assets_root)
	var src_scale: float = loader.original_hd_scale if is_hd_file else 1.0
	var entry := {
		"texture": tex,
		"rects": meta.get("rects", []),
		"frames": frames,
		"angles": int(meta.get("angles", 5)),
		"scale": 1.0,
		"src_scale": src_scale,
	}
	loader._fx_cache[KEY] = entry
	return entry


## Returns the authentic 1997 4-stage construction site sprite (stage 0..3) for a building kind & footprint.
static func get_construction_stage(loader, kind_str: String, footprint: int, stage: int) -> Dictionary:
	if not loader.is_original() or loader.original_assets_root.is_empty():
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
	var got = loader.get_named_original_sprite("%s_%d" % [prefix, st], 299)
	if not got.is_empty():
		return got
	return loader.get_named_original_sprite("building_foundation_%dx%d" % [clampi(footprint, 1, 3), clampi(footprint, 1, 3)], 299)


## Returns the authentic 1997 5-direction `ds_*` carcass->skeleton (animals: 4 frames) or rotting->skeleton (units: 6/3 frames) sheet.
static func get_decay_sheet(loader, sprite_id: int, tier: int = 0) -> Dictionary:
	if not loader.is_original() or loader.original_assets_root.is_empty() or not loader.SPRITE_STEMS.has(sprite_id):
		return {}
	var cache_key := "%s:%d:%d" % [loader.active_theme, sprite_id, tier]
	if loader._decay_cache.has(cache_key):
		return loader._decay_cache[cache_key]
	var manifest: Dictionary = loader._manifests.get(loader.THEME_ORIGINAL, {})
	var decays: Dictionary = manifest.get("decay", {})
	var base_stem: String = loader.SPRITE_STEMS[sprite_id]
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
		loader._decay_cache[cache_key] = {}
		return {}
	var meta: Dictionary = decays[chosen]
	var full_p = loader._resolve_orig_file(str(meta.get("file", "")))
	var tex = loader._load_png_texture_raw(full_p)
	if tex == null:
		loader._decay_cache[cache_key] = {}
		return {}
	var frames: int = maxi(int(meta.get("frames", 4)), 1)
	var is_hd_file = not loader.original_hd_assets_root.is_empty() and full_p.begins_with(loader.original_hd_assets_root)
	var src_scale: float = loader.original_hd_scale if is_hd_file else 1.0
	var entry := {
		"texture": tex,
		"rects": meta.get("rects", []),
		"frames": frames,
		"angles": int(meta.get("angles", 5)),
		"scale": loader._original_sheet_scale(sprite_id),
		"src_scale": src_scale,
	}
	loader._decay_cache[cache_key] = entry
	return entry


## Returns an authentic 1997 mouse cursor `{texture, hotspot}` (`cursor_arrow`, `cursor_attack`, `cursor_hand`, `cursor_move`, `cursor_target`, `cursor_wait`, `cursor_help`).
static func get_cursor(loader, cursor_key: String) -> Dictionary:
	if loader._cursor_cache.has(cursor_key):
		return loader._cursor_cache[cursor_key]
	if not loader.has_original_assets or loader.original_assets_root.is_empty():
		return {}
	var manifest: Dictionary = loader._manifests.get(loader.THEME_ORIGINAL, {})
	var meta: Dictionary = manifest.get("cursors", {}).get(cursor_key, {})
	if meta.is_empty():
		loader._cursor_cache[cursor_key] = {}
		return {}
	var tex = loader._load_png_texture_raw(loader.original_assets_root + str(meta.get("file", "")))
	if tex == null:
		loader._cursor_cache[cursor_key] = {}
		return {}
	var entry := {
		"texture": tex,
		"hotspot": Vector2(float(meta.get("hot_x", 0)), float(meta.get("hot_y", 0))),
	}
	loader._cursor_cache[cursor_key] = entry
	return entry


## Returns the authentic 1997 PAL 50500 8-player x 10-shade RGB color ramps for GPU shader remapping.
static func get_player_palettes(loader) -> Array:
	var manifest: Dictionary = loader._manifests.get(loader.THEME_ORIGINAL, {})
	var pals = manifest.get("player_palettes", [])
	if pals is Array and pals.size() >= 8:
		return pals
	return []


## Loads a named static original sprite (`resource_tree_oak1`, `resource_tree_stump_2`, `building_foundation_3x3`, etc.).
static func get_named_original_sprite(loader, stem: String, sprite_id: int) -> Dictionary:
	if not loader.is_original() or loader.original_assets_root.is_empty():
		return {}
	var key := "%s:orig_named:%s" % [loader.active_theme, stem]
	if loader._sprite_cache.has(key):
		return loader._sprite_cache[key]
	var full_p = loader._resolve_orig_file("%s.png" % stem)
	var tex = loader._load_png_texture_raw(full_p)
	if tex == null:
		loader._sprite_cache[key] = {}
		return {}
	var src_dir = loader.original_hd_assets_root if (not loader.original_hd_assets_root.is_empty() and full_p.begins_with(loader.original_hd_assets_root)) else loader.original_assets_root
	var entry = loader._make_static_entry(tex, sprite_id, src_dir, stem, -1)
	loader._sprite_cache[key] = entry
	return entry
