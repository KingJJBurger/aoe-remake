extends RefCounted

## Returns an animated sprite sheet descriptor for `sprite_id` (Original 1997 5-angle).
static func get_unit_sheet(loader, sprite_id: int, tier: int = 0) -> Dictionary:
	if not loader.is_original() or not loader.SPRITE_STEMS.has(sprite_id):
		return {}
	var stem: String = loader.SPRITE_STEMS[sprite_id]
	if tier > 0 and loader.is_original():
		var sheets: Dictionary = loader._manifests.get(loader.THEME_ORIGINAL, {}).get("sheets", {})
		for level in range(tier, 0, -1):
			var upgraded := "%s_%d" % [stem, level]
			if sheets.has(upgraded):
				return loader._load_named_sheet(upgraded, sprite_id)
	return loader._load_named_sheet(stem, sprite_id)


## Returns the authentic 1997 contextual Villager role sheet (bare-chested Default, Builder, Lumber, Miner, Forager, Hunter, Butcher, Farmer).
static func get_villager_sheet(loader, role_name: String) -> Dictionary:
	if not loader.is_original():
		return loader.get_unit_sheet(100)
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
	var s = loader._load_named_sheet(stem, 100)
	if not s.is_empty():
		return s
	return loader._load_named_sheet("unit_villager", 100)


## Returns the authentic 1997 Villager resource-carrying sheet (Wood logs, Gold ore, Stone blocks, Meat steak, Berry/Farm basket, Fish).
static func get_villager_carry_sheet(loader, carry_kind: String, role_name: String) -> Dictionary:
	if not loader.is_original():
		return loader.get_unit_sheet(100)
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
	var s = loader._load_named_sheet(stem, 100)
	if not s.is_empty():
		return s
	return loader.get_villager_sheet(role_name)


## Returns the animated 5-direction rolling Ancient Artifact sheet (`map_artifact` with player color, or `map_artifact_gaia` neutral).
static func get_artifact_sheet(loader, is_owned: bool) -> Dictionary:
	if not loader.is_original():
		return {}
	var stem := "map_artifact" if is_owned else "map_artifact_gaia"
	return loader._load_named_sheet(stem, 308)


## Returns the animated 5-direction sheet for Gazelles (304) and Elephants (305) in Original 1997 mode.
static func get_wildlife_sheet(loader, sprite_id: int) -> Dictionary:
	if not loader.is_original() or not loader.SPRITE_STEMS.has(sprite_id):
		return {}
	return loader._load_named_sheet(loader.SPRITE_STEMS[sprite_id], sprite_id)


## Returns the authentic 1997 sprint/run sheet for chasing Lions (`SLP 528 r_lion`) and fleeing Gazelles (`SLP 480 gazleap`).
static func get_wildlife_run_sheet(loader, sprite_id: int) -> Dictionary:
	if not loader.is_original() or not loader.SPRITE_STEMS.has(sprite_id):
		return {}
	var run_stem := ""
	if sprite_id == 309:
		run_stem = "resource_lion_run"
	elif sprite_id == 304:
		run_stem = "resource_gazelle_run"
	if run_stem.is_empty():
		return {}
	return loader._load_named_sheet(run_stem, sprite_id)


static func _load_named_sheet(loader, stem: String, sprite_id: int) -> Dictionary:
	var cache_key := "%s:%s" % [loader.active_theme, stem]
	if loader._sheet_cache.has(cache_key):
		return loader._sheet_cache[cache_key]

	var manifest_key = loader.THEME_ORIGINAL if loader.is_original() else loader.active_theme
	var manifest: Dictionary = loader._manifests.get(manifest_key, {})
	var sheets: Dictionary = manifest.get("sheets", {})
	var meta: Dictionary = sheets.get(stem, {})
	var sheet_file: String = str(meta.get("file", "sheet_%s.png" % stem))
	var full_path = loader._resolve_orig_file(sheet_file) if loader.is_original() else ("res://assets/themes/0ad/" + sheet_file)
	if loader.is_original() and loader.original_assets_root.is_empty():
		loader._sheet_cache[cache_key] = {}
		return {}
	var tex = loader._load_png_texture_raw(full_path) if loader.is_original() else loader._load_png_texture(full_path)
	if tex == null:
		loader._sheet_cache[cache_key] = {}
		return {}

	var cols: int = int(meta.get("cols", 4))
	var rows: int = int(meta.get("rows", 4))
	var angles: int = int(meta.get("angles", 1))
	var fw: int = int(meta.get("frame_w", int(tex.get_width() / maxi(cols, 1))))
	var fh: int = int(meta.get("frame_h", int(tex.get_height() / maxi(rows, 1))))
	var is_hd_file = loader.is_original() and not loader.original_hd_assets_root.is_empty() and full_path.begins_with(loader.original_hd_assets_root)
	var src_scale: float = loader.original_hd_scale if is_hd_file else 1.0
	var scale = loader._original_sheet_scale(sprite_id) if loader.is_original() else loader._sheet_display_scale(sprite_id)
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
	loader._sheet_cache[cache_key] = entry
	return entry


## Returns a Civ- & Age-specific building texture (`arch/<style>/<stem>_age2|3.png` or `<stem>_age0..3.png`)!
static func get_building_texture(loader, bridge: AoeGameBridge, sprite_id: int, owner_age: int, color_rgb: Array, owner_civ: String = "") -> Dictionary:
	var age_clamped := clampi(owner_age, 0, 3)
	if loader.active_theme != loader.THEME_PIXEL_CLASSIC and loader.SPRITE_STEMS.has(sprite_id):
		var style = loader.civ_arch_style(owner_civ) if not owner_civ.is_empty() else "greek"
		var stem: String = str(loader.SPRITE_STEMS[sprite_id])
		# Authentic 1997 4-Architecture sets (Egyptian, Greek, Asian, Babylonian) in Bronze/Iron Age
		# and for Bronze/Iron-specific structures (Range, Stable, Temple, Academy, Siege, GovCenter, Wonder).
		# Note: Watch Tower (207) uses universal watch (Tool) -> sentry (Bronze) -> civ-specific Guard/Ballista Tower (Iron)!
		var use_arch = loader.is_original() and not loader.original_assets_root.is_empty() and (
			(sprite_id == 207 and age_clamped >= 3)
			or (sprite_id != 207 and (age_clamped >= 2 or sprite_id in [205, 206, 211, 212, 213, 214, 215]))
		)
		if use_arch:
			var arch_age := 3 if age_clamped >= 3 else 2
			var akey := "%s:arch:%s:%d:a%d" % [loader.active_theme, style, sprite_id, arch_age]
			if loader._sprite_cache.has(akey):
				return loader._sprite_cache[akey]
			var arch_rel := "arch/%s/%s_age%d.png" % [style, stem, arch_age]
			var arch_path = loader._resolve_orig_file(arch_rel)
			var atex = loader._load_png_texture_raw(arch_path)
			if atex != null:
				var orig_m: Dictionary = loader._manifests.get(loader.THEME_ORIGINAL, {})
				var ameta: Dictionary = orig_m.get("arch_buildings", {}).get(style, {}).get(stem, {}).get(str(arch_age), {})
				var is_hd_file = not loader.original_hd_assets_root.is_empty() and arch_path.begins_with(loader.original_hd_assets_root)
				var sz = Vector2(float(ameta["w"]), float(ameta["h"])) if (ameta.has("w") and ameta.has("h")) else (atex.get_size() / (4.0 if is_hd_file else 1.0))
				var px := float(ameta.get("pivot_x", 0.5))
				var py := float(ameta.get("pivot_y", loader._pivot_y(sprite_id)))
				var aentry := {
					"texture": atex,
					"draw_size": sz,
					"pivot": Vector2(sz.x * px, sz.y * py),
				}
				loader._sprite_cache[akey] = aentry
				return aentry
		var key := "%s:b:%d:a%d" % [loader.active_theme, sprite_id, age_clamped]
		if loader._sprite_cache.has(key):
			return loader._sprite_cache[key]
		var age_fname := "%s_age%d.png" % [stem, age_clamped]
		for dir in loader._theme_dirs():
			var tex = loader._load_png_texture_raw(dir + age_fname) if (loader.is_original() and loader._is_orig_dir(dir)) else loader._load_png_texture(dir + age_fname)
			if tex != null:
				var entry = loader._make_static_entry(tex, sprite_id, dir, stem, age_clamped)
				loader._sprite_cache[key] = entry
				return entry
			if not loader.is_original_hd():
				break
	return loader.get_sprite_texture(bridge, sprite_id, color_rgb)


## Returns the authentic 1997 Watch Tower progression sprite for `tower_tier`:
## 0 = Watch Tower (Beobachtungsturm, SLP 688), 1 = Sentry Tower (Abwehrturm, SLP 593),
## 2/3 = Civ-specific Guard Tower / Ballista Tower (Egyptian 31, Greek 75, Asian 119, Babylonian 175).
static func get_tower_texture(loader, bridge: AoeGameBridge, tower_tier: int, color_rgb: Array, civ_name: String) -> Dictionary:
	var age_for_tier := 3 if tower_tier >= 2 else (2 if tower_tier == 1 else 1)
	return loader.get_building_texture(bridge, 207, age_for_tier, color_rgb, civ_name)


## Returns the connected 1997 Stone Wall sprite for `variant`:
## 0 = SW-NE straight (Y-axis neighbors), 1 = NW-SE straight (X-axis neighbors), 2 = Corner / Pillar / Junction.
static func get_wall_texture(loader, bridge: AoeGameBridge, wall_age_idx: int, color_rgb: Array, civ_name: String, variant: int) -> Dictionary:
	var age_clamped := clampi(wall_age_idx, 0, 3)
	var v_idx := clampi(variant, 0, 2)
	if loader.is_original() and not loader.original_assets_root.is_empty():
		var style = loader.civ_arch_style(civ_name)
		var orig_m: Dictionary = loader._manifests.get(loader.THEME_ORIGINAL, {})
		var wv: Dictionary = orig_m.get("wall_variants", {})
		if age_clamped >= 2:
			var arch_age := 3 if age_clamped >= 3 else 2
			var akey := "%s:wall:arch:%s:a%d:f%d" % [loader.active_theme, style, arch_age, v_idx]
			if loader._sprite_cache.has(akey):
				return loader._sprite_cache[akey]
			var arch_rel := "arch/%s/building_stone_wall_age%d_f%d.png" % [style, arch_age, v_idx]
			var arch_path = loader._resolve_orig_file(arch_rel)
			var atex = loader._load_png_texture_raw(arch_path)
			if atex != null:
				var ameta: Dictionary = wv.get("arch", {}).get(style, {}).get(str(arch_age), {}).get(str(v_idx), {})
				var is_hd_file = not loader.original_hd_assets_root.is_empty() and arch_path.begins_with(loader.original_hd_assets_root)
				var sz = Vector2(float(ameta["w"]), float(ameta["h"])) if (ameta.has("w") and ameta.has("h")) else (atex.get_size() / (4.0 if is_hd_file else 1.0))
				var px := float(ameta.get("pivot_x", 0.5))
				var py := float(ameta.get("pivot_y", 0.78))
				var aentry := {"texture": atex, "draw_size": sz, "pivot": Vector2(sz.x * px, sz.y * py)}
				loader._sprite_cache[akey] = aentry
				return aentry
		var gkey := "%s:wall:age:a%d:f%d" % [loader.active_theme, age_clamped, v_idx]
		if loader._sprite_cache.has(gkey):
			return loader._sprite_cache[gkey]
		var age_rel := "building_stone_wall_age%d_f%d.png" % [age_clamped, v_idx]
		var age_path = loader._resolve_orig_file(age_rel)
		var gtex = loader._load_png_texture_raw(age_path)
		if gtex != null:
			var gmeta: Dictionary = wv.get("age", {}).get(str(age_clamped), {}).get(str(v_idx), {})
			var is_hd_file = not loader.original_hd_assets_root.is_empty() and age_path.begins_with(loader.original_hd_assets_root)
			var gsz = Vector2(float(gmeta["w"]), float(gmeta["h"])) if (gmeta.has("w") and gmeta.has("h")) else (gtex.get_size() / (4.0 if is_hd_file else 1.0))
			var gpx := float(gmeta.get("pivot_x", 0.5))
			var gpy := float(gmeta.get("pivot_y", 0.78))
			var gentry := {"texture": gtex, "draw_size": gsz, "pivot": Vector2(gsz.x * gpx, gsz.y * gpy)}
			loader._sprite_cache[gkey] = gentry
			return gentry
	return loader.get_building_texture(bridge, 210, age_clamped, color_rgb, civ_name)


static func get_sprite_texture(loader, bridge: AoeGameBridge, sprite_id: int, color_rgb: Array) -> Dictionary:
	if loader.active_theme != loader.THEME_PIXEL_CLASSIC and loader.SPRITE_STEMS.has(sprite_id):
		var key := "%s:%d" % [loader.active_theme, sprite_id]
		if loader._sprite_cache.has(key):
			return loader._sprite_cache[key]
		var stem := str(loader.SPRITE_STEMS[sprite_id])
		var fname := "%s.png" % stem
		for dir in loader._theme_dirs():
			var tex = loader._load_png_texture_raw(dir + fname) if (loader.is_original() and loader._is_orig_dir(dir)) else loader._load_png_texture(dir + fname)
			if tex != null:
				var entry = loader._make_static_entry(tex, sprite_id, dir, stem, -1)
				loader._sprite_cache[key] = entry
				return entry

	var r: int = int(color_rgb[0]) if color_rgb.size() >= 3 else 200
	var g: int = int(color_rgb[1]) if color_rgb.size() >= 3 else 200
	var b: int = int(color_rgb[2]) if color_rgb.size() >= 3 else 200
	var pkey := "px:%d:%d,%d,%d" % [sprite_id, r, g, b]
	if loader._sprite_cache.has(pkey):
		return loader._sprite_cache[pkey]
	var data: Dictionary = bridge.get_sprite_surface(sprite_id, r, g, b)
	var entry = loader._dict_to_texture_entry(data)
	loader._sprite_cache[pkey] = entry
	return entry


static func _make_static_entry(loader, tex: Texture2D, sprite_id: int, dir: String, stem: String, age_idx: int) -> Dictionary:
	var sz := tex.get_size()
	if loader._is_orig_dir(dir):
		# Authentic 1997 Genie SLP native 1x logical proportions + exact SLP hotspot pivot (works identically for 1x & 4x HD textures!)
		var scale := 1.0
		if sprite_id == 209 or sprite_id == 307:
			scale = 0.92
		elif sprite_id >= 117 and sprite_id <= 121:
			scale = 1.08
		var px := 0.5
		var py = loader._pivot_y(sprite_id)
		var orig_m: Dictionary = loader._manifests.get(loader.THEME_ORIGINAL, {})
		var meta: Dictionary = {}
		if age_idx >= 0:
			var ab: Dictionary = orig_m.get("age_buildings", {}).get(stem, {})
			meta = ab.get(str(age_idx), {})
		if meta.is_empty():
			meta = orig_m.get("sprites", {}).get(stem, {})
		var is_hd_dir = not loader.original_hd_assets_root.is_empty() and dir == loader.original_hd_assets_root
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
	var target_h = loader._target_display_height(sprite_id)
	var scale = target_h / maxf(sz.y, 1.0) if sz.y > 260.0 else loader._display_scale(sprite_id)
	var draw_size = sz * scale
	var pivot := Vector2(draw_size.x * 0.5, draw_size.y * loader._pivot_y(sprite_id))
	return {
		"texture": tex,
		"draw_size": draw_size,
		"pivot": pivot,
	}


static func _target_display_height(sprite_id: int) -> float:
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


static func _original_sheet_scale(sprite_id: int) -> float:
	match sprite_id:
		117, 118, 119, 120, 121: return 1.04  # Naval ships
		122: return 1.12  # BigDaddy sports car!
		123, 124: return 1.20  # Photon Man / Nuke Trooper
		116, 305: return 1.08  # War Elephant & Wild Elephant
		304, 309, 313: return 1.06  # Wild Gazelle, Lion & Crocodile
		_: return 1.14


static func _sheet_display_scale(sprite_id: int) -> float:
	match sprite_id:
		116: return 0.62
		110, 111: return 0.56
		113, 114: return 0.58
		104, 106, 115: return 0.56
		_: return 0.54


static func _display_scale(sprite_id: int) -> float:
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


static func _pivot_y(sprite_id: int) -> float:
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
