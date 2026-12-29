class_name IsoRenderer
extends Node2D

## High-Performance Chunked Isometric Renderer (Original AoE 1997 / 0 A.D. / Enhanced HQ / Pixel):
## - 16x16 GPU-baked Terrain Chunks with authentic 1997 TERRAIN.DRS 3x3 variations & BORDER.DRS curved transitions
## - Dirty-checked 16x16 Fog-of-War Chunks (0 draw calls on revealed chunks, 0 per-tile _draw() loops!)
## - True 3D Hills (ELEV_STEP vertical offset + earthen cliff skirts + directional lighting + hill clicking)
## - Full 8-Direction 5-Angle Genie SLP Facing, 7 Contextual Villager Roles, Animated Wildlife + HP Bars
## - Frustum-culled Y-sorted Entities, Age-evolving Buildings, Corpses, Fire/Smoke VFX, Spears/Lasers/Nukes!

const TILE_W := 64.0
const TILE_H := 32.0
const HALF_W := 32.0
const HALF_H := 16.0
const ELEV_STEP := 16.0
const MAX_ELEV_LEVEL := 8.0
const CHUNK_SIZE := 16

## Exact 1-to-1 mapping from 4-corner elevation bitmask `(dN<<3)|(dE<<2)|(dS<<1)|dW` (for 1-step slopes)
## to original 1997 TERRAIN.DRS hand-drawn pre-shaded slope frame index (9..24) and top-Y offset relative to min_h!
const SLOPE_MASK_TO_FRAME := {
	1: [11, -16],   # W up
	2: [9, -16],    # S up
	3: [13, -16],   # S+W up
	4: [12, -16],   # E up
	6: [15, -16],   # E+S up
	7: [21, -16],   # E+S+W up
	8: [10, -32],   # N up
	9: [14, -32],   # N+W up
	11: [24, -32],  # N+S+W up
	12: [16, -32],  # N+E up
	13: [22, -32],  # N+E+W up
	14: [23, -32],  # N+E+S up
}
const MAX_CHUNK_BAKES_PER_FRAME := 6
const MAX_CACHED_CHUNKS := 320

const TERRAIN_ATLAS_KEYS := {
	0: "grass",
	1: "dirt",
	2: "sand",
	3: "water",
	4: "forest",
	5: "shallows",
}

var bridge: AoeGameBridge
var theme_loader: ThemeLoader
var camera: Camera2D

var map_width: int = 0
var map_height: int = 0
var map_tiles: PackedByteArray = PackedByteArray()
var map_elevation: PackedByteArray = PackedByteArray()
var fog_grid: PackedByteArray = PackedByteArray()
var snapshot: Dictionary = {}
var selected_unit_ids: Array[int] = []
var selected_building_id: int = -1
var hovered_entity: Dictionary = {}  # {"kind": "unit"|"building"|"resource"|"artifact"|"ruin", "id": int, "color": Color}

var drag_box_active: bool = false
var drag_box_rect: Rect2 = Rect2()

var build_ghost_kind: int = -1
var build_ghost_footprint: int = 2
var build_ghost_tile: Vector2i = Vector2i.ZERO
var build_ghost_valid: bool = false
var wall_preview_tiles: Array[Vector2i] = []
var wall_preview_valid: PackedByteArray = PackedByteArray()
var wall_anchor_tile: Vector2i = Vector2i(-1, -1)
var _wall_tile_set: Dictionary = {}
var colorblind_mode: bool = false

# Configurable Video / Performance settings (bound from Settings -> Grafik & Leistung)
var video_water_anim: bool = true
var video_soaring_birds: bool = true
var video_fast_slopes: bool = false
var video_chunk_budget: int = 2
var video_show_shadows: bool = true

# Live performance telemetry exposed to Debug/Insights overlay
var perf_draw_ms: float = 0.0
var perf_chunks_drawn: int = 0
var perf_chunks_cached: int = 0
var perf_chunks_baked_last: int = 0
var perf_entities_drawn: int = 0

var _anim_time: float = 0.0
var _previous_tick := -1

# Fish-Whale (EMPIRES.DAT). 34 frames at 90 ms, 15 s replay delay.
# Group 192 triggers on frame 3. Use game time, including pause and replay.
const WHALE_CYCLE_MS := 34 * 90 + 15000


static func whale_phase_ms(tick: int, rid: int) -> int:
	return (tick * 50 + rid * 7919) % WHALE_CYCLE_MS


func whale_sound_due(rid: int) -> bool:
	var tick := int(snapshot.get("tick", 0))
	if _previous_tick < 0 or tick <= _previous_tick or tick - _previous_tick > 20:
		return false
	var since_cue := posmod(whale_phase_ms(tick, rid) - 3 * 90, WHALE_CYCLE_MS)
	return since_cue < (tick - _previous_tick) * 50
var _command_markers: Array[Dictionary] = []
var _target_flashes: Array[Dictionary] = []
var _explosions: Array[Dictionary] = []
var _terrain_chunks: Dictionary = {}  # Vector2i -> {tex, origin, last_used}
var _fog_chunks: Dictionary = {}      # Vector2i -> {hash, mode, img, tex, origin, poly}
var _fog_shroud_img: Image = null
var _fog_explored_img: Image = null
var _frame_counter: int = 0
var _orig_shader_mat: ShaderMaterial = null
var _palette_lut_tex: ImageTexture = null
var _static_res_by_chunk: Dictionary = {}   # Vector2i -> Array[Dictionary] (pre-resolved static trees/gold/stone/berries)
var _stumps_by_chunk: Dictionary = {}       # Vector2i -> Array[Dictionary] (pre-resolved tree stumps)
var _dynamic_resources: Array[Dictionary] = []  # huntables, whales, bobbing fish
var _last_res_sig: int = -1
var _static_res_dirty: bool = true
var _selected_unit_set: Dictionary = {}     # int -> true (O(1) lookup per unit in _draw)
var _far_zoom_lod: bool = false             # true when camera.zoom.x < 0.45 (skips sub-pixel micro-decorations)
var _unit_anim_state_prev: Dictionary = {}  # uid -> last anim state string (for clean action-start frame 0)
var _unit_anim_start_tick: Dictionary = {}  # uid -> sim tick when unit entered current action state
var _unit_walk_phase_ms: Dictionary = {}    # uid -> accumulated speed-scaled walk animation ms
var _unit_walk_last_tick: Dictionary = {}   # uid -> last sim tick processed for walk phase


const _ORIG_1997_SHADER_CODE := """
shader_type canvas_item;

uniform sampler2D palette_lut : filter_nearest, repeat_disable;
varying vec4 v_mod;

void vertex() {
	v_mod = COLOR;
}

void fragment() {
	vec4 tex = texture(TEXTURE, UV);

	// Mode A: Original 1997 7-step water palette-cycling animation (indices 248..254)
	if (v_mod.g >= 1.5) {
		if (tex.a < 0.5) {
			discard;
		}
		int idx = clamp(int(round(tex.r * 8.0)) - 1, 0, 6);
		int phase = (idx + int(floor(TIME * 5.0))) % 7;
		bool is_shallow = tex.g > 0.5;
		vec3 wcol = vec3(0.09, 0.19, 0.48);
		if (is_shallow) {
			if (phase == 0) wcol = vec3(0.16, 0.34, 0.64);
			else if (phase == 1) wcol = vec3(0.24, 0.48, 0.76);
			else if (phase == 2) wcol = vec3(0.42, 0.68, 0.88);
			else if (phase == 3) wcol = vec3(0.68, 0.86, 0.96);
			else if (phase == 4) wcol = vec3(0.42, 0.68, 0.88);
			else if (phase == 5) wcol = vec3(0.24, 0.48, 0.76);
			else wcol = vec3(0.16, 0.34, 0.64);
		} else {
			if (phase == 0) wcol = vec3(0.06, 0.14, 0.44);
			else if (phase == 1) wcol = vec3(0.14, 0.27, 0.58);
			else if (phase == 2) wcol = vec3(0.28, 0.48, 0.76);
			else if (phase == 3) wcol = vec3(0.55, 0.74, 0.92);
			else if (phase == 4) wcol = vec3(0.28, 0.48, 0.76);
			else if (phase == 5) wcol = vec3(0.14, 0.27, 0.58);
			else wcol = vec3(0.06, 0.14, 0.44);
		}
		COLOR = vec4(wcol * v_mod.r, v_mod.a);
	} else {
		// Decode optional player color slot packed into v_mod.r >= 1.5
		int p_slot = 0;
		float tint_r = v_mod.r;
		bool has_pcol_slot = v_mod.r >= 1.5;
		if (has_pcol_slot) {
			p_slot = clamp(int(floor(v_mod.r * 0.5)) - 1, 0, 7);
			tint_r = v_mod.r - float(p_slot + 1) * 2.0;
		}
		int a_byte = int(round(tex.a * 255.0));
		if (a_byte >= 245 && a_byte <= 254) {
			int shade = a_byte - 245;
			vec2 lut_uv = vec2((float(shade) + 0.5) / 10.0, (float(p_slot) + 0.5) / 8.0);
			vec3 pcol = texture(palette_lut, lut_uv).rgb;
			COLOR = vec4(pcol * vec3(tint_r, v_mod.g, v_mod.b), v_mod.a);
		} else {
			COLOR = vec4(tex.rgb * vec3(tint_r, v_mod.g, v_mod.b), tex.a * v_mod.a);
		}
	}
}
"""


func _ensure_orig_shader() -> void:
	if theme_loader == null or not theme_loader.is_original():
		if material != null:
			material = null
		return
	if _orig_shader_mat == null:
		var pals := theme_loader.get_player_palettes()
		var lut := Image.create(10, 8, false, Image.FORMAT_RGBA8)
		for pi in range(8):
			for si in range(10):
				var col := Color(0.2, 0.4, 0.8, 1.0)
				if pi < pals.size() and si < pals[pi].size():
					var rgb = pals[pi][si]
					col = Color(float(rgb[0]) / 255.0, float(rgb[1]) / 255.0, float(rgb[2]) / 255.0, 1.0)
				lut.set_pixel(si, pi, col)
		_palette_lut_tex = ImageTexture.create_from_image(lut)
		var sh := Shader.new()
		sh.code = _ORIG_1997_SHADER_CODE
		_orig_shader_mat = ShaderMaterial.new()
		_orig_shader_mat.shader = sh
		_orig_shader_mat.set_shader_parameter("palette_lut", _palette_lut_tex)
	if material != _orig_shader_mat:
		material = _orig_shader_mat


static func _encode_pcol_modulate(p_slot: int, tint: Color, is_orig: bool) -> Color:
	if not is_orig:
		return tint
	var slot := clampi(p_slot, 0, 7)
	return Color(tint.r + float(slot + 1) * 2.0, tint.g, tint.b, tint.a)


func add_command_marker(world_pos: Vector2, color: Color) -> void:
	_command_markers.append({
		"pos": world_pos,
		"color": color,
		"age": 0.0,
		"duration": 0.55,
	})


func add_target_flash(kind: String, entity_id: int, color: Color) -> void:
	_target_flashes.append({
		"kind": kind,
		"id": entity_id,
		"color": color,
		"age": 0.0,
		"duration": 0.72,
	})


func add_explosion(tile: Vector2i) -> void:
	_explosions.append({
		"pos": tile_to_iso_elevated(float(tile.x) + 0.5, float(tile.y) + 0.5),
		"age": 0.0,
		"duration": 0.65,
	})


func _entity_highlight_color(kind: String, entity_id: int) -> Color:
	for fl in _target_flashes:
		if str(fl["kind"]) == kind and int(fl["id"]) == entity_id:
			var age: float = float(fl["age"])
			# Authentic AoE 1 rapid 3-pulse confirmation flash on targeted enemy/resource/building
			var blink := fmod(age * 9.0, 1.0)
			if blink < 0.62:
				var c: Color = fl["color"]
				return Color(c.r, c.g, c.b, 0.96)
	if not hovered_entity.is_empty() and str(hovered_entity.get("kind", "")) == kind and int(hovered_entity.get("id", -1)) == entity_id:
		var hc: Color = hovered_entity.get("color", Color(1.0, 0.90, 0.35, 0.85))
		var pulse := 0.72 + 0.24 * sin(_anim_time * 7.0)
		return Color(hc.r, hc.g, hc.b, pulse)
	return Color(0.0, 0.0, 0.0, 0.0)


static func _unit_selection_radius(sprite_id: int) -> float:
	if (sprite_id >= 117 and sprite_id <= 121) or sprite_id == 133:
		return 35.0  # Naval ships & Catapult Trireme
	match sprite_id:
		116, 132, 122, 125:
			return 32.0  # War Elephant, Elephant Archer, BigDaddy, BigMomma
		110, 111, 113, 114, 127:
			return 30.0  # Catapult, Ballista, Chariot, Chariot Archer, Pow
		106, 104, 115, 131, 130:
			return 22.0  # Cavalry, Scout, Horse Archer, Camel Rider, Laser Bear
		_:
			return 16.0  # Infantry, Villager, Archers, Priest


static func tile_to_iso(tx: float, ty: float) -> Vector2:
	return Vector2((tx - ty) * HALF_W, (tx + ty) * HALF_H)


static func iso_to_tile(world_pos: Vector2) -> Vector2i:
	var tx: float = (world_pos.x / HALF_W + world_pos.y / HALF_H) * 0.5
	var ty: float = (world_pos.y / HALF_H - world_pos.x / HALF_W) * 0.5
	return Vector2i(int(floor(tx)), int(floor(ty)))


func elevation_at(tx: int, ty: int) -> int:
	if map_elevation.is_empty() or tx < 0 or ty < 0 or tx >= map_width or ty >= map_height:
		return 0
	var idx := ty * map_width + tx
	if idx < 0 or idx >= map_elevation.size():
		return 0
	return map_elevation[idx]


func tile_type_at(tx: int, ty: int) -> int:
	if map_tiles.is_empty() or map_width <= 0 or map_height <= 0:
		return 0
	var cx := clampi(tx, 0, map_width - 1)
	var cy := clampi(ty, 0, map_height - 1)
	var idx := cy * map_width + cx
	if idx < 0 or idx >= map_tiles.size():
		return 0
	return map_tiles[idx]


func _land_elev_at(tx: int, ty: int) -> float:
	if tx < 0 or ty < 0 or tx >= map_width or ty >= map_height:
		return 0.0
	var tid := tile_type_at(tx, ty)
	if tid == 3 or tid == 5:
		return 0.0
	return float(elevation_at(tx, ty))


## Authentic 1997 Genie Engine 17-slope integer corner heightfield (docs/cd/darstellung.md §4.1.2).
## Vertex (vx, vy) is the North corner of tile (vx, vy), taking max elevation of adjacent land tiles
## so plateaus stay crisp & flat (fast blend_rect!) and borders form exact 1-tile 17-slope ramps/corners.
func corner_elev(vx: int, vy: int) -> float:
	if map_elevation.is_empty() or map_width <= 0 or map_height <= 0:
		return 0.0
	# Keep coastlines flat whenever any touching tile is Water (3) or Shallows (5)
	for dy: int in [-1, 0]:
		for dx: int in [-1, 0]:
			var tx: int = vx + dx
			var ty: int = vy + dy
			if tx >= 0 and ty >= 0 and tx < map_width and ty < map_height:
				var tid := tile_type_at(tx, ty)
				if tid == 3 or tid == 5:
					return 0.0
	return maxf(
		maxf(_land_elev_at(vx - 1, vy - 1), _land_elev_at(vx, vy - 1)),
		maxf(_land_elev_at(vx - 1, vy), _land_elev_at(vx, vy))
	)


func elevation_at_f(tx: float, ty: float) -> float:
	if map_elevation.is_empty() or map_width <= 0 or map_height <= 0:
		return 0.0
	# Exact 17-slope piecewise-linear evaluation matching docs/cd/darstellung.md §4.1.2 crease diagonals!
	var gx := clampf(tx + 0.5, 0.0, float(map_width))
	var gy := clampf(ty + 0.5, 0.0, float(map_height))
	var x0 := clampi(int(floor(gx)), 0, map_width)
	var y0 := clampi(int(floor(gy)), 0, map_height)
	var x1 := mini(x0 + 1, map_width)
	var y1 := mini(y0 + 1, map_height)
	var u := clampf(gx - float(x0), 0.0, 1.0)
	var v := clampf(gy - float(y0), 0.0, 1.0)
	var hN := corner_elev(x0, y0)
	var hE := corner_elev(x1, y0)
	var hW := corner_elev(x0, y1)
	var hS := corner_elev(x1, y1)
	if absf(hN - hS) > absf(hW - hE):
		# Crease along W-E diagonal (u + v = 1): Genie Forms 1, 2, 11, 12, 13, 14
		if u + v <= 1.0:
			return hN + u * (hE - hN) + v * (hW - hN)
		return hS + (1.0 - u) * (hW - hS) + (1.0 - v) * (hE - hS)
	# Crease along N-S diagonal (u = v): Genie Forms 3, 4, 9, 10, 15, 16 (and planar 0, 5..8)
	if u >= v:
		return hN + u * (hE - hN) + v * (hS - hE)
	return hN + v * (hW - hN) + u * (hS - hW)


func tile_to_iso_elevated(tx: float, ty: float) -> Vector2:
	var base := tile_to_iso(tx, ty)
	base.y -= elevation_at_f(tx, ty) * ELEV_STEP
	return base


## Elevation-aware isometric picking: tests from highest hill level (8) down to valley (0)
## so clicking on a hilltop selects the exact elevated tile!
func iso_to_tile_elevated(world_pos: Vector2) -> Vector2i:
	for step_i in range(16, -1, -1):
		var h := float(step_i) * 0.5
		var adj := Vector2(world_pos.x, world_pos.y + h * ELEV_STEP)
		var cand := iso_to_tile(adj)
		if cand.x >= 0 and cand.y >= 0 and cand.x < map_width and cand.y < map_height:
			var tile_h := elevation_at_f(float(cand.x), float(cand.y))
			if absf(tile_h - h) <= 0.45:
				return cand
	return iso_to_tile(world_pos)


func invalidate_chunks() -> void:
	_terrain_chunks.clear()
	_fog_chunks.clear()
	_static_res_by_chunk.clear()
	_stumps_by_chunk.clear()
	_dynamic_resources.clear()
	_last_res_sig = -1
	_static_res_dirty = true
	perf_chunks_cached = 0
	queue_redraw()


func _process(delta: float) -> void:
	_anim_time += delta
	if not _command_markers.is_empty():
		var kept: Array[Dictionary] = []
		for m in _command_markers:
			m["age"] = float(m["age"]) + delta
			if float(m["age"]) < float(m["duration"]):
				kept.append(m)
		_command_markers = kept
	if not _target_flashes.is_empty():
		var kept_fl: Array[Dictionary] = []
		for fl in _target_flashes:
			fl["age"] = float(fl["age"]) + delta
			if float(fl["age"]) < float(fl["duration"]):
				kept_fl.append(fl)
		_target_flashes = kept_fl
	if not _explosions.is_empty():
		var kept_ex: Array[Dictionary] = []
		for ex in _explosions:
			ex["age"] = float(ex["age"]) + delta
			if float(ex["age"]) < float(ex["duration"]):
				kept_ex.append(ex)
		_explosions = kept_ex
	queue_redraw()


func set_map_data(w: int, h: int, tiles: PackedByteArray, elevation: PackedByteArray = PackedByteArray()) -> void:
	map_width = w
	map_height = h
	map_tiles = tiles
	map_elevation = elevation
	fog_grid = PackedByteArray()
	snapshot = {}
	invalidate_chunks()


func update_state(new_snapshot: Dictionary, new_fog: PackedByteArray) -> void:
	_previous_tick = int(snapshot.get("tick", -1))
	snapshot = new_snapshot
	if new_fog.size() == map_width * map_height:
		fog_grid = new_fog
	else:
		fog_grid = PackedByteArray()
	_sync_resource_spatial_cache()


func _sync_resource_spatial_cache() -> void:
	if bridge == null or theme_loader == null or map_width <= 0 or map_height <= 0:
		return
	var dyn_arr: Array = snapshot.get("resources", [])
	var static_arr: Array = snapshot.get("static_resources", [])
	var has_split := snapshot.has("static_resources")
	if has_split:
		_dynamic_resources.clear()
		for r in dyn_arr:
			if str(r.get("sprite", "")) == "ResourceFarmPlot":
				continue
			_dynamic_resources.append(r)
		var sig: int = int(snapshot.get("static_res_sig", static_arr.size()))
		if not _static_res_dirty and sig == _last_res_sig:
			return
		_last_res_sig = sig
		_static_res_dirty = false
	else:
		var rcnt := dyn_arr.size()
		var sig := rcnt * 1000003
		var dyn_list: Array[Dictionary] = []
		for r in dyn_arr:
			var is_h: bool = bool(r.get("is_huntable", false))
			var rspr := str(r.get("sprite", ""))
			if is_h or rspr == "ResourceWhale" or rspr == "ResourceFish":
				dyn_list.append(r)
				continue
			if rspr == "ResourceFarmPlot":
				continue
			sig = ((sig * 31) + int(r["id"]) * 17 + rspr.length()) & 0x7FFFFFFF
		_dynamic_resources = dyn_list
		if not _static_res_dirty and sig == _last_res_sig:
			return
		_last_res_sig = sig
		_static_res_dirty = false
		static_arr = dyn_arr

	_static_res_by_chunk.clear()
	_stumps_by_chunk.clear()
	var is_orig := theme_loader.is_original()
	for r in static_arr:
		if bool(r.get("is_huntable", false)):
			continue
		var rspr := str(r.get("sprite", ""))
		if rspr == "ResourceFarmPlot" or rspr == "ResourceWhale" or rspr == "ResourceFish":
			continue
		var sprite_id := _sprite_enum_to_id(rspr)
		var rx: float = float(r.get("pos_x_milli", int(r["tile"]["x"]) * 1000 + 500)) / 1000.0
		var ry: float = float(r.get("pos_y_milli", int(r["tile"]["y"]) * 1000 + 500)) / 1000.0
		var tx_i := int(floor(rx))
		var ty_i := int(floor(ry))
		var world_p := tile_to_iso_elevated(rx, ry)
		var rid := int(r["id"])
		var entry: Dictionary = {}
		if is_orig:
			if sprite_id == 310:
				var stump_stems := ["resource_tree_stump", "resource_tree_stump_1", "resource_tree_stump_2", "resource_tree_stump_3"]
				entry = theme_loader.get_named_original_sprite(stump_stems[rid % stump_stems.size()], 310)
			elif sprite_id == 301:
				var ttype := tile_type_at(tx_i, ty_i)
				var elev := elevation_at(tx_i, ty_i)
				var tree_stem := "resource_tree"
				if ttype == 2:
					var palms := ["resource_tree_palm1", "resource_tree_palm2", "resource_tree_palm3", "resource_tree_palm4"]
					tree_stem = palms[rid % palms.size()]
				elif elev >= 2:
					var pines := ["resource_tree_pine1", "resource_tree_pine2", "resource_tree_pine3", "resource_tree_pine4"]
					tree_stem = pines[rid % pines.size()]
				else:
					var oaks := ["resource_tree_oak1", "resource_tree_oak2", "resource_tree_oak3", "resource_tree_oak4", "resource_tree_oak5"]
					tree_stem = oaks[rid % oaks.size()]
				entry = theme_loader.get_named_original_sprite(tree_stem, 301)
		if entry.is_empty():
			entry = theme_loader.get_sprite_texture(bridge, sprite_id, [180, 180, 180])
		if entry.is_empty():
			continue
		var pivot: Vector2 = entry["pivot"]
		var draw_size: Vector2 = entry["draw_size"]
		var item := {
			"id": rid,
			"tx": tx_i,
			"ty": ty_i,
			"kind": str(r.get("kind", "")),
			"sprite": rspr,
			"remaining": int(r.get("remaining", 0)),
			"world_p": world_p,
			"depth": rx + ry,
			"tex": entry["texture"],
			"rect": Rect2(world_p - pivot, draw_size),
			"shadow_r": draw_size.x * 0.28,
			"sprite_id": sprite_id,
		}
		var ckey := Vector2i(tx_i / CHUNK_SIZE, ty_i / CHUNK_SIZE)
		if sprite_id == 310:
			var arr_s: Array = _stumps_by_chunk.get(ckey, [])
			arr_s.append(item)
			_stumps_by_chunk[ckey] = arr_s
		else:
			var arr_r: Array = _static_res_by_chunk.get(ckey, [])
			arr_r.append(item)
			_static_res_by_chunk[ckey] = arr_r


func fog_at(tx: int, ty: int) -> int:
	return _fog_at(tx, ty)


## O(1) spatial lookup for static resources (trees, berries, gold, stone, stumps) around `world_pos`.
## Replaces O(N) 5,000+ resource scans per frame -> 3,000x faster on huge classic maps like "Am Scheideweg"!
func find_nearest_static_resource(world_pos: Vector2, max_radius: float, tile_hint: Vector2i = Vector2i(-1, -1)) -> Dictionary:
	if _static_res_dirty:
		_sync_resource_spatial_cache()
	if _static_res_by_chunk.is_empty() and _stumps_by_chunk.is_empty():
		return {}
	var t := tile_hint if tile_hint.x >= 0 else iso_to_tile_elevated(world_pos)
	var cx := clampi(t.x / CHUNK_SIZE, 0, maxi(0, (map_width - 1) / CHUNK_SIZE))
	var cy := clampi(t.y / CHUNK_SIZE, 0, maxi(0, (map_height - 1) / CHUNK_SIZE))
	var best: Dictionary = {}
	var best_d := max_radius
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var ckey := Vector2i(cx + dx, cy + dy)
			for sr in _static_res_by_chunk.get(ckey, []):
				if _fog_at(int(sr["tx"]), int(sr["ty"])) == 0:
					continue
				var wp: Vector2 = sr["world_p"]
				var d := wp.distance_to(world_pos)
				if d < best_d or (int(sr["tx"]) == t.x and int(sr["ty"]) == t.y and best.is_empty()):
					best_d = d
					best = sr
			if best.is_empty():
				for st in _stumps_by_chunk.get(ckey, []):
					if _fog_at(int(st["tx"]), int(st["ty"])) == 0:
						continue
					if int(st["tx"]) == t.x and int(st["ty"]) == t.y:
						best = st
	return best


func _fog_at(tx: int, ty: int) -> int:
	if fog_grid.is_empty() or tx < 0 or ty < 0 or tx >= map_width or ty >= map_height:
		return 2
	var idx := ty * map_width + tx
	if idx < 0 or idx >= fog_grid.size():
		return 2
	return fog_grid[idx]


func _ensure_fog_stamps() -> void:
	if _fog_shroud_img != null and _fog_explored_img != null:
		return
	_fog_shroud_img = Image.create(67, 35, false, Image.FORMAT_RGBA8)
	_fog_shroud_img.fill(Color(0, 0, 0, 0))
	# Mathematically exact 64x32 half-open isometric lattice fundamental domain (1024 px):
	# tiles the 2D plane with ZERO gaps and ZERO overlapping pixels -> C++ blend_rect at 100x speed & ZERO 1px seams!
	_fog_explored_img = Image.create(64, 32, false, Image.FORMAT_RGBA8)
	_fog_explored_img.fill(Color(0, 0, 0, 0))
	var shroud_col := Color(0.02, 0.03, 0.05, 1.0)
	var exp_col := Color(0.05, 0.08, 0.14, 0.46)
	for y in range(35):
		var dy := absf(float(y) - 17.0)
		var half_span := int(round((1.0 - dy / 17.5) * 33.5))
		for x in range(maxi(0, 33 - half_span), mini(67, 34 + half_span)):
			_fog_shroud_img.set_pixel(x, y, shroud_col)
	for y in range(32):
		for x in range(64):
			var u := (float(x) - 31.5) / 64.0 + (float(y) - 15.5) / 32.0
			var v := -(float(x) - 31.5) / 64.0 + (float(y) - 15.5) / 32.0
			if u >= -0.5 and u < 0.5 and v >= -0.5 and v < 0.5:
				_fog_explored_img.set_pixel(x, y, exp_col)


## Exact Genie Engine 12-frame flat BORDER.DRS selector (`0..11`).
## Maps 4 cardinal edges (`NW=(tx-1,ty)`, `NE=(tx,ty-1)`, `SE=(tx+1,ty)`, `SW=(tx,ty+1)`)
## and 4 outer diagonal corners (`N, E, S, W`) to the exact verified SLP frame index.
func _pick_border_frame(tx: int, ty: int, match_set: Array[int]) -> int:
	var nw := match_set.has(tile_type_at(tx - 1, ty))
	var ne := match_set.has(tile_type_at(tx, ty - 1))
	var se := match_set.has(tile_type_at(tx + 1, ty))
	var sw := match_set.has(tile_type_at(tx, ty + 1))

	if ne and se: return 4
	if se and sw: return 5
	if nw and ne: return 6
	if nw and sw: return 7
	if se: return 8
	if nw: return 9
	if ne: return 10
	if sw: return 11

	# Outer diagonal tips (when no cardinal edge borders `other`)
	if match_set.has(tile_type_at(tx + 1, ty - 1)): return 0  # East tip
	if match_set.has(tile_type_at(tx + 1, ty + 1)): return 1  # South tip
	if match_set.has(tile_type_at(tx - 1, ty - 1)): return 2  # North tip
	if match_set.has(tile_type_at(tx - 1, ty + 1)): return 3  # West tip
	return -1


## Exact verified BORDER.DRS 20004 selector for Sand (`tid == 2`) bordering Shallows (`tid == 5`).
## Unlike 20000 (Water base + Sand edge), 20004 is Sand base + Shallows edge!
func _pick_shallows_sand_frame(tx: int, ty: int, match_set: Array[int]) -> int:
	var nw := match_set.has(tile_type_at(tx - 1, ty))
	var ne := match_set.has(tile_type_at(tx, ty - 1))
	var se := match_set.has(tile_type_at(tx + 1, ty))
	var sw := match_set.has(tile_type_at(tx, ty + 1))

	if ne and se: return 4
	if se and sw: return 5
	if nw and ne: return 6
	if nw and sw: return 7
	if nw: return 8
	if se: return 9
	if sw: return 10
	if ne: return 11
	return -1


func _chunk_bounds(cx: int, cy: int) -> Dictionary:
	var x0 := cx * CHUNK_SIZE
	var y0 := cy * CHUNK_SIZE
	var cw := mini(CHUNK_SIZE, map_width - x0)
	var ch := mini(CHUNK_SIZE, map_height - y0)
	var origin_x := (x0 - (y0 + ch - 1)) * int(HALF_W) - 36
	var max_wx := ((x0 + cw - 1) - y0) * int(HALF_W) + 36
	var origin_y := (x0 + y0) * int(HALF_H) - int(ELEV_STEP * MAX_ELEV_LEVEL) - 24
	var max_wy := ((x0 + cw - 1) + (y0 + ch - 1)) * int(HALF_H) + 56
	return {
		"x0": x0, "y0": y0, "cw": cw, "ch": ch,
		"origin": Vector2i(origin_x, origin_y),
		"w": maxi(max_wx - origin_x, 68),
		"h": maxi(max_wy - origin_y, 40),
	}


## Rasterizes a single textured triangle with UV coordinates inside a 65x33 isometric tile diamond.
func _raster_textured_tri(
	img: Image,
	p0: Vector2, uv0: Vector2,
	p1: Vector2, uv1: Vector2,
	p2: Vector2, uv2: Vector2,
	src_img: Image,
	src_r: Rect2i,
	shade: float,
) -> void:
	var iw := img.get_width()
	var ih := img.get_height()
	var min_x := maxi(0, int(floor(minf(p0.x, minf(p1.x, p2.x)))))
	var max_x := mini(iw - 1, int(ceil(maxf(p0.x, maxf(p1.x, p2.x)))))
	var min_y := maxi(0, int(floor(minf(p0.y, minf(p1.y, p2.y)))))
	var max_y := mini(ih - 1, int(ceil(maxf(p0.y, maxf(p1.y, p2.y)))))
	var denom := (p1.y - p2.y) * (p0.x - p2.x) + (p2.x - p1.x) * (p0.y - p2.y)
	if absf(denom) < 0.001:
		return
	var inv_d := 1.0 / denom
	var sw := src_r.size.x - 1
	var sh := src_r.size.y - 1
	var fb_col := src_img.get_pixel(src_r.position.x + (sw >> 1), src_r.position.y + (sh >> 1))
	for py in range(min_y, max_y + 1):
		var fy := float(py) + 0.5
		for px in range(min_x, max_x + 1):
			var fx := float(px) + 0.5
			var w0 := ((p1.y - p2.y) * (fx - p2.x) + (p2.x - p1.x) * (fy - p2.y)) * inv_d
			if w0 < -0.02:
				continue
			var w1 := ((p2.y - p0.y) * (fx - p2.x) + (p0.x - p2.x) * (fy - p2.y)) * inv_d
			if w1 < -0.02:
				continue
			var w2 := 1.0 - w0 - w1
			if w2 < -0.02:
				continue
			var u := clampf(w0 * uv0.x + w1 * uv1.x + w2 * uv2.x, 0.0, 1.0)
			var v := clampf(w0 * uv0.y + w1 * uv1.y + w2 * uv2.y, 0.0, 1.0)
			var sx := src_r.position.x + clampi(int(round(32.0 + (u - v) * 31.0)), 0, sw)
			var sy := src_r.position.y + clampi(int(round((u + v) * 15.5)), 0, sh)
			var c := src_img.get_pixel(sx, sy)
			if c.a < 0.5:
				c = fb_col
			img.set_pixel(px, py, Color(
				clampf(c.r * shade, 0.0, 1.0),
				clampf(c.g * shade, 0.0, 1.0),
				clampf(c.b * shade, 0.0, 1.0),
				1.0
			))


## Computes directional 1997 AoE 1 hill facet lighting from per-triangle (dh/du, dh/dv) gradients.
func _slope_facet_shade(dh_du: float, dh_dv: float) -> float:
	# Isometric screen-right = +u - v, screen-down = +u + v; sunlight from NW illuminates SE-rising slopes
	var dh_dx := dh_du - dh_dv
	var dh_dy := dh_du + dh_dv
	return clampf(1.0 + dh_dx * 0.22 + dh_dy * 0.16, 0.62, 1.28)


## Rasterizes a 17-slope Genie Engine tile quad (N, E, S, W) along its exact crease diagonal
## with distinct per-triangle sunlight shading (authentic 1997 sculpted hill transitions!).
func _blit_sloped_quad_into_image(
	img: Image,
	pN: Vector2, pE: Vector2, pS: Vector2, pW: Vector2,
	hN: float, hE: float, hS: float, hW: float,
	src_img: Image,
	src_r: Rect2i,
) -> void:
	if absf(hN - hS) > absf(hW - hE):
		# Crease along W-E diagonal (u + v = 1): Forms 1, 2, 11, 12, 13, 14
		var shade_nw := _slope_facet_shade(hE - hN, hW - hN)
		var shade_se := _slope_facet_shade(hS - hW, hS - hE)
		_raster_textured_tri(img, pN, Vector2(0.0, 0.0), pE, Vector2(1.0, 0.0), pW, Vector2(0.0, 1.0), src_img, src_r, shade_nw)
		_raster_textured_tri(img, pW, Vector2(0.0, 1.0), pE, Vector2(1.0, 0.0), pS, Vector2(1.0, 1.0), src_img, src_r, shade_se)
	else:
		# Crease along N-S diagonal (u = v): Forms 3, 4, 9, 10, 15, 16 & planar ramps 5..8
		var shade_ne := _slope_facet_shade(hE - hN, hS - hE)
		var shade_sw := _slope_facet_shade(hS - hW, hW - hN)
		_raster_textured_tri(img, pN, Vector2(0.0, 0.0), pE, Vector2(1.0, 0.0), pS, Vector2(1.0, 1.0), src_img, src_r, shade_ne)
		_raster_textured_tri(img, pN, Vector2(0.0, 0.0), pS, Vector2(1.0, 1.0), pW, Vector2(0.0, 1.0), src_img, src_r, shade_sw)


## Rasterizes a solid/semi-transparent fog quad matching the exact 17-slope crease diagonal (zero shroud leaks!).
func _fill_fog_quad_into_image(
	img: Image,
	pN: Vector2, pE: Vector2, pS: Vector2, pW: Vector2,
	col: Color,
	pad: float = 1.0,
	split_we: bool = false,
) -> void:
	var qN := Vector2(pN.x, pN.y - pad)
	var qE := Vector2(pE.x + pad, pE.y)
	var qS := Vector2(pS.x, pS.y + pad)
	var qW := Vector2(pW.x - pad, pW.y)
	var iw := img.get_width()
	var ih := img.get_height()
	var tris := [[qN, qE, qW], [qW, qE, qS]] if split_we else [[qN, qE, qS], [qN, qS, qW]]
	for tri in tris:
		var a: Vector2 = tri[0]
		var b: Vector2 = tri[1]
		var c: Vector2 = tri[2]
		var min_x := maxi(0, int(floor(minf(a.x, minf(b.x, c.x)))))
		var max_x := mini(iw - 1, int(ceil(maxf(a.x, maxf(b.x, c.x)))))
		var min_y := maxi(0, int(floor(minf(a.y, minf(b.y, c.y)))))
		var max_y := mini(ih - 1, int(ceil(maxf(a.y, maxf(b.y, c.y)))))
		var denom := (b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y)
		if absf(denom) < 0.001:
			continue
		var inv_d := 1.0 / denom
		for py in range(min_y, max_y + 1):
			var fy := float(py) + 0.5
			for px in range(min_x, max_x + 1):
				var fx := float(px) + 0.5
				var w0 := ((b.y - c.y) * (fx - c.x) + (c.x - b.x) * (fy - c.y)) * inv_d
				if w0 < -0.01:
					continue
				var w1 := ((c.y - a.y) * (fx - c.x) + (a.x - c.x) * (fy - c.y)) * inv_d
				if w1 < -0.01 or (w0 + w1) > 1.01:
					continue
				if col.a >= 0.95 or img.get_pixel(px, py).a < 0.5:
					img.set_pixel(px, py, col)


func _bake_terrain_chunk(cx: int, cy: int) -> Dictionary:
	var b := _chunk_bounds(cx, cy)
	var x0: int = b["x0"]
	var y0: int = b["y0"]
	var cw: int = b["cw"]
	var ch: int = b["ch"]
	var origin: Vector2i = b["origin"]
	var img := Image.create(b["w"], b["h"], false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))

	var is_orig := theme_loader.is_original()
	var ter_atlases: Dictionary = {}
	var ter_anim_atlases: Dictionary = {}
	var brd_water_sand: Dictionary = {}
	var brd_shallows_sand: Dictionary = {}
	var brd_water_sand_anim: Dictionary = {}
	var brd_shallows_sand_anim: Dictionary = {}
	var brd_grass_sand: Dictionary = {}
	var brd_grass_dirt: Dictionary = {}
	if is_orig:
		for tid in TERRAIN_ATLAS_KEYS:
			ter_atlases[tid] = theme_loader.get_terrain_atlas(TERRAIN_ATLAS_KEYS[tid])
		ter_anim_atlases[3] = theme_loader.get_terrain_anim_atlas("water")
		ter_anim_atlases[5] = theme_loader.get_terrain_anim_atlas("shallows")
		brd_water_sand = theme_loader.get_border_atlas("water_sand")
		brd_shallows_sand = theme_loader.get_border_atlas("shallows_sand")
		brd_water_sand_anim = theme_loader.get_border_anim_atlas("water_sand")
		brd_shallows_sand_anim = theme_loader.get_border_anim_atlas("shallows_sand")
		brd_grass_sand = theme_loader.get_border_atlas("grass_sand")
		brd_grass_dirt = theme_loader.get_border_atlas("grass_dirt")

	var water_anim_img: Image = null
	var has_water_anim := false
	var shallows_ov: Dictionary = theme_loader.get_shallows_overlay() if is_orig else {}
	var shallows_tiles: Array[Vector4i] = []  # (tx, ty, center_x, center_y)
	var land_tids: Array[int] = [0, 1, 2, 4]
	var grass_tids: Array[int] = [0, 4]
	var shallows_tids: Array[int] = [5]

	# Paint back-to-front along isometric diagonal (lx + ly) so hills naturally overlap behind!
	for diag in range(cw + ch - 1):
		var lx_start := maxi(0, diag - (ch - 1))
		var lx_end := mini(cw - 1, diag)
		for lx in range(lx_start, lx_end + 1):
			var ly := diag - lx
			var tx := x0 + lx
			var ty := y0 + ly
			var tid := tile_type_at(tx, ty)
			var is_water := (tid == 3 or tid == 5)
			var hN := 0.0 if is_water else corner_elev(tx, ty)
			var hE := 0.0 if is_water else corner_elev(tx + 1, ty)
			var hS := 0.0 if is_water else corner_elev(tx + 1, ty + 1)
			var hW := 0.0 if is_water else corner_elev(tx, ty + 1)
			var has_slope := absf(hN - hE) > 0.01 or absf(hN - hS) > 0.01 or absf(hN - hW) > 0.01
			var is_sloped := has_slope and (is_orig or not video_fast_slopes)

			var center_x := (tx - ty) * int(HALF_W) - origin.x
			var base_y := (tx + ty) * int(HALF_H) - origin.y
			var center_y := base_y - int(round(hN * ELEV_STEP))
			var dst_pos := Vector2i(center_x - 32, center_y - 16)

			# Resolve tile source image & rect first so 3D hill slopes inherit real sand/grass texture!
			var src_img: Image = null
			var src_r := Rect2i(0, 0, 65, 33)
			var anim_img: Image = null
			var anim_r := Rect2i(0, 0, 65, 33)
			var orig_slope_used := false

			if is_orig:
				var brd_atlas: Dictionary = {}
				var brd_anim: Dictionary = {}
				var brd_frame := -1
				if tid == 3 and not brd_water_sand.is_empty():
					brd_frame = _pick_border_frame(tx, ty, land_tids)
					if brd_frame >= 0:
						brd_atlas = brd_water_sand
						brd_anim = brd_water_sand_anim
				elif tid == 2 and not brd_shallows_sand.is_empty():
					brd_frame = _pick_shallows_sand_frame(tx, ty, shallows_tids)
					if brd_frame >= 0:
						brd_atlas = brd_shallows_sand
						brd_anim = brd_shallows_sand_anim
					elif not brd_grass_sand.is_empty():
						brd_frame = _pick_border_frame(tx, ty, grass_tids)
						if brd_frame >= 0:
							brd_atlas = brd_grass_sand
				elif tid == 2 and not brd_grass_sand.is_empty():
					brd_frame = _pick_border_frame(tx, ty, grass_tids)
					if brd_frame >= 0:
						brd_atlas = brd_grass_sand
				elif tid == 1 and not brd_grass_dirt.is_empty():
					brd_frame = _pick_border_frame(tx, ty, grass_tids)
					if brd_frame >= 0:
						brd_atlas = brd_grass_dirt

				if brd_frame >= 0 and not brd_atlas.is_empty():
					var bcols: int = brd_atlas["cols"]
					var bcw: int = brd_atlas["cell_w"]
					var bch: int = brd_atlas["cell_h"]
					src_img = brd_atlas["image"]
					src_r = Rect2i((brd_frame % bcols) * bcw, (brd_frame / bcols) * bch, 65, 33)
					if not brd_anim.is_empty() and brd_frame < int(brd_anim["count"]):
						anim_img = brd_anim["image"]
						anim_r = Rect2i((brd_frame % int(brd_anim["cols"])) * int(brd_anim["cell_w"]), (brd_frame / int(brd_anim["cols"])) * int(brd_anim["cell_h"]), 65, 33)
				else:
					var tatlas: Dictionary = ter_atlases.get(tid, {})
					if not tatlas.is_empty():
						var tcols: int = tatlas["cols"]
						var tcw: int = tatlas["cell_w"]
						var tch: int = tatlas["cell_h"]
						var tcount: int = int(tatlas["count"])
						# Authentic 1997 TERRAIN.DRS hand-drawn pre-shaded 16 slope tiles (frames 9..24)!
						if is_sloped and not is_water and tcount >= 25:
							var min_h := minf(minf(hN, hE), minf(hS, hW))
							var max_h := maxf(maxf(hN, hE), maxf(hS, hW))
							if absf((max_h - min_h) - 1.0) < 0.05:
								var smask := (
									(8 if hN > min_h + 0.5 else 0)
									| (4 if hE > min_h + 0.5 else 0)
									| (2 if hS > min_h + 0.5 else 0)
									| (1 if hW > min_h + 0.5 else 0)
								)
								if SLOPE_MASK_TO_FRAME.has(smask):
									var sp: Array = SLOPE_MASK_TO_FRAME[smask]
									var sfi: int = int(sp[0])
									var top_y: int = int(sp[1])
									var sdst := Vector2i(center_x - 32, base_y - int(round(min_h * ELEV_STEP)) + top_y)
									var sr := Rect2i((sfi % tcols) * tcw, (sfi / tcols) * tch, 65, 49)
									img.blend_rect(tatlas["image"], sr, sdst)
									orig_slope_used = true
						if not orig_slope_used:
							# Water (3) and Shallows (5) atlases only have 4 flat 65x33 frames (2x2);
							# frames 4..8 are sloped half-tiles (65x17 / 65x49) which caused black triangles!
							var flat_side := 2 if (tid == 3 or tid == 5) else 3
							var fidx := (tx % flat_side) + (ty % flat_side) * flat_side
							if fidx >= tcount:
								fidx = 0
							src_img = tatlas["image"]
							src_r = Rect2i((fidx % tcols) * tcw, (fidx / tcols) * tch, 65, 33)
							if tid == 3 or tid == 5:
								var ta: Dictionary = ter_anim_atlases.get(tid, {})
								if not ta.is_empty() and fidx < int(ta["count"]):
									anim_img = ta["image"]
									anim_r = Rect2i((fidx % int(ta["cols"])) * int(ta["cell_w"]), (fidx / int(ta["cols"])) * int(ta["cell_h"]), 65, 33)

			if anim_img != null:
				if water_anim_img == null:
					water_anim_img = Image.create(b["w"], b["h"], false, Image.FORMAT_RGBA8)
					water_anim_img.fill(Color(0, 0, 0, 0))
				water_anim_img.blend_rect(anim_img, anim_r, dst_pos)
				if tid == 5:
					# Tag shallows wave pixels (G=1.0) so shader gives lighter turquoise wave shimmer
					var ax0 := maxi(0, dst_pos.x)
					var ay0 := maxi(0, dst_pos.y)
					var ax1 := mini(b["w"], dst_pos.x + 65)
					var ay1 := mini(b["h"], dst_pos.y + 33)
					for py in range(ay0, ay1):
						for px in range(ax0, ax1):
							var wc := water_anim_img.get_pixel(px, py)
							if wc.a > 0.5:
								water_anim_img.set_pixel(px, py, Color(wc.r, 1.0, wc.b, 1.0))
				has_water_anim = true

			if not orig_slope_used and src_img == null:
				var timg := theme_loader.get_tile_image(bridge, tid)
				if timg != null:
					src_img = timg
					src_r = Rect2i(0, 0, timg.get_width(), timg.get_height())

			if not orig_slope_used and src_img != null:
				if is_sloped:
					var pN := Vector2(float(center_x), float(base_y) - 16.0 - hN * ELEV_STEP)
					var pE := Vector2(float(center_x) + 32.0, float(base_y) - hE * ELEV_STEP)
					var pS := Vector2(float(center_x), float(base_y) + 16.0 - hS * ELEV_STEP)
					var pW := Vector2(float(center_x) - 32.0, float(base_y) - hW * ELEV_STEP)
					_blit_sloped_quad_into_image(img, pN, pE, pS, pW, hN, hE, hS, hW, src_img, src_r)
				else:
					# Deep Water vs Coastal Water: darken open-ocean tiles directly from src_img (no double-darkened seams!)
					var is_deep_water := false
					if tid == 3:
						is_deep_water = true
						for ndy: int in [-1, 0, 1]:
							for ndx: int in [-1, 0, 1]:
								if tile_type_at(tx + ndx, ty + ndy) != 3:
									is_deep_water = false
									break
							if not is_deep_water:
								break
					if is_deep_water:
						var dw0 := maxi(0, dst_pos.x)
						var dh0 := maxi(0, dst_pos.y)
						var dw1 := mini(b["w"], dst_pos.x + src_r.size.x)
						var dh1 := mini(b["h"], dst_pos.y + src_r.size.y)
						for dpy in range(dh0, dh1):
							var sy := src_r.position.y + (dpy - dst_pos.y)
							for dpx in range(dw0, dw1):
								var sx := src_r.position.x + (dpx - dst_pos.x)
								var sc := src_img.get_pixel(sx, sy)
								if sc.a > 0.5:
									img.set_pixel(dpx, dpy, Color(sc.r * 0.78, sc.g * 0.84, sc.b * 0.96, 1.0))
					else:
						img.blend_rect(src_img, src_r, dst_pos)
					if tid == 5:
						shallows_tiles.append(Vector4i(tx, ty, center_x, center_y))

				if not is_orig and not is_sloped:
					var nb_offsets := [
						Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1)
					]
					for off in nb_offsets:
						var ntid := tile_type_at(tx + off.x, ty + off.y)
						if ntid != tid and ntid > tid:
							var nimg := theme_loader.get_tile_image(bridge, ntid)
							if nimg != null:
								var strip_r := Rect2i(
									0 if off.x < 0 or off.y > 0 else 28,
									0 if off.x < 0 or off.y < 0 else 14,
									36, 18
								)
								img.blend_rect(nimg, strip_r, dst_pos + strip_r.position)

	# Pass 2: Authentic Shallows / Wasserfurt visual markers (Original 1997 GRAPHICS.DRS SLP 596 sandbars & reeds,
	# or sculpted sandy shoals & stepping stones for 0 A.D. / HQ / Pixel themes) so fords are unmistakable!
	if not shallows_tiles.is_empty():
		var iw := img.get_width()
		var ih := img.get_height()
		if is_orig and not shallows_ov.is_empty():
			var ov_img: Image = shallows_ov["image"]
			var ov_cw: int = int(shallows_ov["cell_w"])
			var ov_frames: Array = shallows_ov["frames"]
			var ov_cnt: int = mini(int(shallows_ov["count"]), ov_frames.size())
			if ov_cnt > 0:
				var edge_pool := [0, 5, 3, 6, 1]
				var mid_pool := [3, 6, 4, 1, 2, 3, 6]
				for st in shallows_tiles:
					var stx := st.x
					var sty := st.y
					var near_land := (
						land_tids.has(tile_type_at(stx - 1, sty))
						or land_tids.has(tile_type_at(stx + 1, sty))
						or land_tids.has(tile_type_at(stx, sty - 1))
						or land_tids.has(tile_type_at(stx, sty + 1))
					)
					var hval: int = absi((stx * 73856093) ^ (sty * 19349663))
					var fi: int = int(edge_pool[hval % edge_pool.size()]) if near_land else int(mid_pool[hval % mid_pool.size()])
					fi = clampi(fi, 0, ov_cnt - 1)
					var fm: Dictionary = ov_frames[fi]
					var fw := int(fm["w"])
					var fh := int(fm["h"])
					var hx := int(fm["hx"])
					var hy := int(fm["hy"])
					var dst := Vector2i(st.z - hx, st.w - hy)
					img.blend_rect(ov_img, Rect2i(fi * ov_cw, 0, fw, fh), dst)
					# Clear water-wave shimmer pixels directly over golden sandbar/reed pixels so sandbars stay crisp!
					if water_anim_img != null:
						var x_a := maxi(0, dst.x)
						var y_a := maxi(0, dst.y)
						var x_b := mini(iw, dst.x + fw)
						var y_b := mini(ih, dst.y + fh)
						for py in range(y_a, y_b):
							var sy := py - dst.y
							for px in range(x_a, x_b):
								var sx := fi * ov_cw + (px - dst.x)
								var oc := ov_img.get_pixel(sx, sy)
								if oc.a > 0.5 and (oc.r > oc.b * 0.95 or oc.g > oc.b * 1.05):
									water_anim_img.set_pixel(px, py, Color(0, 0, 0, 0))
		else:
			# Non-1997 themes (0 A.D. / HQ / Pixel): paint warm sandy stepping-stone shoals & light-cyan foam ripples!
			var sand_hi := Color(0.84, 0.75, 0.54, 0.88)
			var sand_lo := Color(0.68, 0.60, 0.42, 0.78)
			var foam_col := Color(0.82, 0.94, 0.98, 0.70)
			for st in shallows_tiles:
				var hval: int = absi((st.x * 73856093) ^ (st.y * 19349663))
				for p_i in range(3):
					var ox := ((hval >> (p_i * 4)) % 25) - 12
					var oy := ((hval >> (p_i * 4 + 2)) % 11) - 5
					var rx := 7 + ((hval + p_i) % 5)
					var ry := maxi(3, rx / 2)
					var pcx := st.z + ox
					var pcy := st.w + oy
					for dy in range(-ry, ry + 1):
						var py := pcy + dy
						if py < 0 or py >= ih:
							continue
						for dx in range(-rx, rx + 1):
							var px := pcx + dx
							if px < 0 or px >= iw:
								continue
							var d2 := (float(dx) / float(rx)) * (float(dx) / float(rx)) + (float(dy) / float(ry)) * (float(dy) / float(ry))
							if d2 <= 0.65:
								img.set_pixel(px, py, sand_hi)
							elif d2 <= 0.95:
								img.set_pixel(px, py, sand_lo)
							elif d2 <= 1.25 and dy < 0:
								img.set_pixel(px, py, foam_col)

	var tex := ImageTexture.create_from_image(img)
	var chunk_dict := {
		"tex": tex,
		"origin": Vector2(origin.x, origin.y),
		"last_used": _frame_counter,
	}
	if has_water_anim and water_anim_img != null:
		chunk_dict["water_anim_tex"] = ImageTexture.create_from_image(water_anim_img)
	return chunk_dict


var _tileedge_rank: PackedByteArray = PackedByteArray()


## Builds the exact 256 -> 0..46 TILEEDGE.DAT neighbor-mask reduction table (docs/cd/darstellung.md §4.2).
func _ensure_tileedge_rank() -> void:
	if _tileedge_rank.size() == 256:
		return
	_tileedge_rank.resize(256)
	var valid_idx: Dictionary = {}
	var rank_val := 0
	for m in range(256):
		var r := m
		if (r & 128) != 0: r &= ~9
		if (r & 64) != 0: r &= ~12
		if (r & 32) != 0: r &= ~6
		if (r & 16) != 0: r &= ~3
		if r == m:
			valid_idx[m] = rank_val
			rank_val += 1
	for m in range(256):
		var r := m
		if (r & 128) != 0: r &= ~9
		if (r & 64) != 0: r &= ~12
		if (r & 32) != 0: r &= ~6
		if (r & 16) != 0: r &= ~3
		_tileedge_rank[m] = int(valid_idx.get(r, 0))


## Computes the exact TILEEDGE.DAT 8-neighbor bitmask (verified pixel-for-pixel from INTERFAC.DRS #50800)
## of neighbors whose fog value is strictly less than `threshold` (e.g. `1` for shroud, `2` for explored).
func _fog_edge_mask(tx: int, ty: int, threshold: int) -> int:
	var m := 0
	if _fog_at(tx - 1, ty) < threshold: m |= 128     # NW edge
	if _fog_at(tx, ty - 1) < threshold: m |= 64      # NE edge
	if _fog_at(tx + 1, ty) < threshold: m |= 32      # SE edge
	if _fog_at(tx, ty + 1) < threshold: m |= 16      # SW edge
	if _fog_at(tx - 1, ty - 1) < threshold: m |= 8   # N tip
	if _fog_at(tx + 1, ty - 1) < threshold: m |= 4   # E tip
	if _fog_at(tx + 1, ty + 1) < threshold: m |= 2   # S tip
	if _fog_at(tx - 1, ty + 1) < threshold: m |= 1   # W tip
	return m


func _get_or_update_fog_chunk(cx: int, cy: int) -> Dictionary:
	var key := Vector2i(cx, cy)
	var b := _chunk_bounds(cx, cy)
	var x0: int = b["x0"]
	var y0: int = b["y0"]
	var cw: int = b["cw"]
	var ch: int = b["ch"]

	# Super fast checksum over this chunk's <= 256 fog bytes + 1-tile border for seamless 47-mask TILEEDGE seams
	var h: int = 17
	var vis_cnt := 0
	var unexp_cnt := 0
	var total := cw * ch
	var border_has_darker := false
	if fog_grid.is_empty():
		vis_cnt = total
	else:
		for ly in range(ch):
			var row_off := (y0 + ly) * map_width + x0
			for lx in range(cw):
				var fv: int = fog_grid[row_off + lx]
				h = ((h * 31) + fv) & 0x7FFFFFFF
				if fv == 2:
					vis_cnt += 1
				elif fv == 0:
					unexp_cnt += 1
		# Hash 1-tile outer perimeter so adjacent chunk fog/shroud transitions trigger clean TILEEDGE updates
		for bx in range(x0 - 1, x0 + cw + 1):
			var ft := _fog_at(bx, y0 - 1)
			var fb := _fog_at(bx, y0 + ch)
			h = ((h * 31) + ft) & 0x7FFFFFFF
			h = ((h * 31) + fb) & 0x7FFFFFFF
			if ft < 2 or fb < 2:
				border_has_darker = true
		for by in range(y0, y0 + ch):
			var fl := _fog_at(x0 - 1, by)
			var fr := _fog_at(x0 + cw, by)
			h = ((h * 31) + fl) & 0x7FFFFFFF
			h = ((h * 31) + fr) & 0x7FFFFFFF
			if fl < 2 or fr < 2:
				border_has_darker = true

	var existing: Dictionary = _fog_chunks.get(key, {})
	if not existing.is_empty() and int(existing["hash"]) == h:
		return existing

	if vis_cnt == total and not border_has_darker:
		var clear_entry := {"hash": h, "mode": "clear"}
		_fog_chunks[key] = clear_entry
		return clear_entry

	var origin: Vector2i = b["origin"]
	if unexp_cnt == total:
		# 6-point extruded bounding hull covering EVERY possible hill height (0..8) with ZERO sliver leaks!
		var top_lift := ELEV_STEP * (MAX_ELEV_LEVEL + 0.5) + 8.0
		var p_top := tile_to_iso(float(x0), float(y0)) + Vector2(0.0, -HALF_H - top_lift)
		var p_right_top := tile_to_iso(float(x0 + cw - 1), float(y0)) + Vector2(HALF_W + 4.0, -top_lift)
		var p_right_bot := tile_to_iso(float(x0 + cw - 1), float(y0)) + Vector2(HALF_W + 4.0, 4.0)
		var p_bot := tile_to_iso(float(x0 + cw - 1), float(y0 + ch - 1)) + Vector2(0.0, HALF_H + 8.0)
		var p_left_bot := tile_to_iso(float(x0), float(y0 + ch - 1)) + Vector2(-HALF_W - 4.0, 4.0)
		var p_left_top := tile_to_iso(float(x0), float(y0 + ch - 1)) + Vector2(-HALF_W - 4.0, -top_lift)
		var solid_entry := {
			"hash": h,
			"mode": "solid",
			"poly": PackedVector2Array([p_top, p_right_top, p_right_bot, p_bot, p_left_bot, p_left_top]),
		}
		_fog_chunks[key] = solid_entry
		return solid_entry

	_ensure_fog_stamps()
	_ensure_tileedge_rank()
	var te_shroud_dict: Dictionary = theme_loader.get_tileedge_atlas("shroud") if theme_loader.is_original() else {}
	var te_fog_dict: Dictionary = theme_loader.get_tileedge_atlas("fog") if theme_loader.is_original() else {}
	var te_shroud_img: Image = te_shroud_dict.get("image", null)
	var te_fog_img: Image = te_fog_dict.get("image", null)
	var te_cw: int = int(te_shroud_dict.get("cell_w", 65))
	var te_ch: int = int(te_shroud_dict.get("cell_h", 33))

	var img: Image = existing.get("img", null)
	if img == null or img.get_width() != b["w"] or img.get_height() != b["h"]:
		img = Image.create(b["w"], b["h"], false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var shroud_col := Color(0.02, 0.03, 0.05, 1.0)
	var exp_col := Color(0.05, 0.08, 0.14, 0.46)
	var exp_stamp_r := Rect2i(0, 0, 64, 32)
	var shr_stamp_r := Rect2i(0, 0, 67, 35)
	var deferred_shroud: Array[Vector2i] = []

	# Pass 1: Explored tiles (fv == 1) + authentic 47-mask TILEEDGE.DAT fog/shroud transitions on visible/explored tiles!
	for ly in range(ch):
		var ty := y0 + ly
		var row_off := ty * map_width + x0
		for lx in range(cw):
			var fv: int = fog_grid[row_off + lx]
			if fv == 0:
				deferred_shroud.append(Vector2i(lx, ly))
				continue
			var tx := x0 + lx
			var tid := tile_type_at(tx, ty)
			var is_water := (tid == 3 or tid == 5)
			var hN := 0.0 if is_water else corner_elev(tx, ty)
			var hE := 0.0 if is_water else corner_elev(tx + 1, ty)
			var hS := 0.0 if is_water else corner_elev(tx + 1, ty + 1)
			var hW := 0.0 if is_water else corner_elev(tx, ty + 1)
			var is_sloped := (theme_loader.is_original() or not video_fast_slopes) and (absf(hN - hE) > 0.01 or absf(hN - hS) > 0.01 or absf(hN - hW) > 0.01)
			var cx_px := (tx - ty) * int(HALF_W) - origin.x
			var base_y := (tx + ty) * int(HALF_H) - origin.y
			if fv == 1:
				if is_sloped:
					var pN := Vector2(float(cx_px), float(base_y) - 16.0 - hN * ELEV_STEP)
					var pE := Vector2(float(cx_px) + 32.0, float(base_y) - hE * ELEV_STEP)
					var pS := Vector2(float(cx_px), float(base_y) + 16.0 - hS * ELEV_STEP)
					var pW := Vector2(float(cx_px) - 32.0, float(base_y) - hW * ELEV_STEP)
					_fill_fog_quad_into_image(img, pN, pE, pS, pW, exp_col, 0.5, absf(hN - hS) > absf(hW - hE))
				else:
					var cy_px := base_y - int(round(hN * ELEV_STEP))
					img.blend_rect(_fog_explored_img, exp_stamp_r, Vector2i(cx_px - 32, cy_px - 16))
					if te_shroud_img != null:
						var sm := _fog_edge_mask(tx, ty, 1)
						if sm != 0:
							var spair := int(_tileedge_rank[sm])
							img.blend_rect(te_shroud_img, Rect2i(spair * te_cw, 0, te_cw, te_ch), Vector2i(cx_px - 32, cy_px - 16))
			elif not is_sloped and (te_fog_img != null or te_shroud_img != null):
				# Visible tile (fv == 2): apply organic 47-mask TILEEDGE fog/shroud edge from darker neighbors
				var cy_px := base_y - int(round(hN * ELEV_STEP))
				if te_fog_img != null:
					var fm := _fog_edge_mask(tx, ty, 2)
					if fm != 0:
						var fpair := int(_tileedge_rank[fm])
						img.blend_rect(te_fog_img, Rect2i(fpair * te_cw, 0, te_cw, te_ch), Vector2i(cx_px - 32, cy_px - 16))
				if te_shroud_img != null:
					var sm2 := _fog_edge_mask(tx, ty, 1)
					if sm2 != 0:
						var spair2 := int(_tileedge_rank[sm2])
						img.blend_rect(te_shroud_img, Rect2i(spair2 * te_cw, 0, te_cw, te_ch), Vector2i(cx_px - 32, cy_px - 16))

	# Pass 2: Unexplored solid black shroud (fv == 0) stamped on top so black shroud cleanly seals edges!
	for dpos in deferred_shroud:
		var tx := x0 + dpos.x
		var ty := y0 + dpos.y
		var tid := tile_type_at(tx, ty)
		var is_water := (tid == 3 or tid == 5)
		var hN := 0.0 if is_water else corner_elev(tx, ty)
		var hE := 0.0 if is_water else corner_elev(tx + 1, ty)
		var hS := 0.0 if is_water else corner_elev(tx + 1, ty + 1)
		var hW := 0.0 if is_water else corner_elev(tx, ty + 1)
		var is_sloped := (theme_loader.is_original() or not video_fast_slopes) and (absf(hN - hE) > 0.01 or absf(hN - hS) > 0.01 or absf(hN - hW) > 0.01)
		var cx_px := (tx - ty) * int(HALF_W) - origin.x
		var base_y := (tx + ty) * int(HALF_H) - origin.y
		if is_sloped:
			var pN := Vector2(float(cx_px), float(base_y) - 16.0 - hN * ELEV_STEP)
			var pE := Vector2(float(cx_px) + 32.0, float(base_y) - hE * ELEV_STEP)
			var pS := Vector2(float(cx_px), float(base_y) + 16.0 - hS * ELEV_STEP)
			var pW := Vector2(float(cx_px) - 32.0, float(base_y) - hW * ELEV_STEP)
			_fill_fog_quad_into_image(img, pN, pE, pS, pW, shroud_col, 1.25, absf(hN - hS) > absf(hW - hE))
		else:
			var cy_px := base_y - int(round(hN * ELEV_STEP))
			img.blend_rect(_fog_shroud_img, shr_stamp_r, Vector2i(cx_px - 33, cy_px - 17))

	var tex: ImageTexture = existing.get("tex", null)
	if tex == null or tex.get_width() != img.get_width() or tex.get_height() != img.get_height():
		tex = ImageTexture.create_from_image(img)
	else:
		tex.update(img)

	var mixed_entry := {
		"hash": h,
		"mode": "tex",
		"img": img,
		"tex": tex,
		"origin": Vector2(origin.x, origin.y),
	}
	_fog_chunks[key] = mixed_entry
	return mixed_entry


func _evict_lru_chunks_if_needed() -> void:
	if _terrain_chunks.size() <= MAX_CACHED_CHUNKS:
		return
	var oldest_key := Vector2i(-1, -1)
	var oldest_frame := _frame_counter
	for k in _terrain_chunks:
		var lu: int = int(_terrain_chunks[k]["last_used"])
		if lu < oldest_frame:
			oldest_frame = lu
			oldest_key = k
	if oldest_key.x >= 0:
		_terrain_chunks.erase(oldest_key)
		_fog_chunks.erase(oldest_key)


## Maps Rust 8-way compass facing (`0=E, 1=SE, 2=S, 3=SW, 4=W, 5=NW, 6=N, 7=NE`)
## to Genie Engine 5-angle row offset (`0=S, 1=SW, 2=W, 3=NW, 4=N`) and horizontal mirror sign (`+1` or `-1`).
static func _facing_to_5angle(facing_dir: int) -> Vector2i:
	match facing_dir & 7:
		2: return Vector2i(0, 1)   # S
		3: return Vector2i(1, 1)   # SW
		4: return Vector2i(2, 1)   # W
		5: return Vector2i(3, 1)   # NW
		6: return Vector2i(4, 1)   # N
		1: return Vector2i(1, -1)  # SE (mirror of SW)
		0: return Vector2i(2, -1)  # E  (mirror of W)
		7: return Vector2i(3, -1)  # NE (mirror of NW)
		_: return Vector2i(1, -1)


func _draw() -> void:
	var t_start_us := Time.get_ticks_usec()
	_frame_counter += 1
	perf_chunks_drawn = 0
	perf_chunks_baked_last = 0
	perf_entities_drawn = 0

	if bridge == null or theme_loader == null or map_width <= 0 or map_height <= 0:
		return
	if map_tiles.size() < map_width * map_height:
		return

	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if theme_loader.is_smooth_filtered() else CanvasItem.TEXTURE_FILTER_NEAREST
	_ensure_orig_shader()
	var is_orig := theme_loader.is_original()

	var vis_rect := _visible_world_rect()
	var vis_rect_ent := vis_rect.grow(180.0)
	_far_zoom_lod = (camera != null and camera.zoom.x < 0.45)
	_selected_unit_set.clear()
	for suid in selected_unit_ids:
		_selected_unit_set[suid] = true

	var corners := [
		iso_to_tile(vis_rect.position),
		iso_to_tile(vis_rect.position + Vector2(vis_rect.size.x, 0)),
		iso_to_tile(vis_rect.position + Vector2(0, vis_rect.size.y)),
		iso_to_tile(vis_rect.position + vis_rect.size),
	]
	var min_x: int = clampi(mini(mini(corners[0].x, corners[1].x), mini(corners[2].x, corners[3].x)) - 6, 0, map_width - 1)
	var max_x: int = clampi(maxi(maxi(corners[0].x, corners[1].x), maxi(corners[2].x, corners[3].x)) + 6, 0, map_width - 1)
	var min_y: int = clampi(mini(mini(corners[0].y, corners[1].y), mini(corners[2].y, corners[3].y)) - 4, 0, map_height - 1)
	var max_y: int = clampi(maxi(maxi(corners[0].y, corners[1].y), maxi(corners[2].y, corners[3].y)) + 14, 0, map_height - 1)

	# 1. Chunked 16x16 GPU-baked Terrain & Dirty-Checked Fog with true screen-space frustum culling (~50% fewer chunks!)
	var min_cx := min_x / CHUNK_SIZE
	var max_cx := max_x / CHUNK_SIZE
	var min_cy := min_y / CHUNK_SIZE
	var max_cy := max_y / CHUNK_SIZE

	# Bucket-sort visible chunks back-to-front by (cx + cy) without lambda overhead
	var min_cd := min_cx + min_cy
	var max_cd := max_cx + max_cy
	var chunk_buckets: Array = []
	chunk_buckets.resize(max_cd - min_cd + 1)
	for cy in range(min_cy, max_cy + 1):
		var y0 := cy * CHUNK_SIZE
		var ch := mini(CHUNK_SIZE, map_height - y0)
		for cx in range(min_cx, max_cx + 1):
			var x0 := cx * CHUNK_SIZE
			var cw := mini(CHUNK_SIZE, map_width - x0)
			var c_ox := float((x0 - (y0 + ch - 1)) * int(HALF_W) - 36)
			var c_mx := float(((x0 + cw - 1) - y0) * int(HALF_W) + 36)
			var c_oy := float((x0 + y0) * int(HALF_H) - int(ELEV_STEP * MAX_ELEV_LEVEL) - 24)
			var c_my := float(((x0 + cw - 1) + (y0 + ch - 1)) * int(HALF_H) + 56)
			if c_mx < vis_rect.position.x or c_ox > vis_rect.end.x or c_my < vis_rect.position.y or c_oy > vis_rect.end.y:
				continue
			var bi := (cx + cy) - min_cd
			if chunk_buckets[bi] == null:
				chunk_buckets[bi] = [Vector2i(cx, cy)]
			else:
				(chunk_buckets[bi] as Array).append(Vector2i(cx, cy))

	var visible_chunks: Array[Vector2i] = []
	for b_arr in chunk_buckets:
		if b_arr != null:
			for ckey in (b_arr as Array):
				visible_chunks.append(ckey)

	for ckey in visible_chunks:
		var fog_entry := _get_or_update_fog_chunk(ckey.x, ckey.y)
		if fog_entry["mode"] == "solid":
			draw_colored_polygon(fog_entry["poly"], Color(0.02, 0.03, 0.05, 1.0))
			perf_chunks_drawn += 1
			continue

		var tchunk: Dictionary = _terrain_chunks.get(ckey, {})
		if tchunk.is_empty():
			if perf_chunks_baked_last < maxi(1, video_chunk_budget):
				tchunk = _bake_terrain_chunk(ckey.x, ckey.y)
				_terrain_chunks[ckey] = tchunk
				perf_chunks_baked_last += 1
				_evict_lru_chunks_if_needed()
			else:
				continue
		else:
			tchunk["last_used"] = _frame_counter

		draw_texture(tchunk["tex"], tchunk["origin"])
		if is_orig and video_water_anim and tchunk.has("water_anim_tex"):
			draw_texture(tchunk["water_anim_tex"], tchunk["origin"], Color(1.0, 2.0, 1.0, 1.0))
		perf_chunks_drawn += 1

		if fog_entry["mode"] == "tex":
			draw_texture(fog_entry["tex"], fog_entry["origin"])

	perf_chunks_cached = _terrain_chunks.size()

	_wall_tile_set.clear()
	for wb in snapshot.get("buildings", []):
		if str(wb.get("kind", "")) == "StoneWall":
			var wbt: Dictionary = wb["tile"]
			_wall_tile_set[Vector2i(int(wbt["x"]), int(wbt["y"]))] = true

	# 1b. Gentle animated water wave crests & shimmer for non-original themes (skipped when far zoomed out!)
	if not is_orig and video_water_anim and not _far_zoom_lod:
		var wave_stride := 2 if (camera != null and camera.zoom.x < 0.65) else 1
		var wave_col_a := Color(0.62, 0.80, 0.98, 0.20)
		var wave_col_b := Color(0.75, 0.90, 1.0, 0.14)
		var wt := _anim_time
		var wy := min_y
		while wy <= max_y:
			var wx := min_x
			while wx <= max_x:
				var wtid := tile_type_at(wx, wy)
				if (wtid == 3 or wtid == 5) and _fog_at(wx, wy) > 0:
					var wpos := tile_to_iso(float(wx), float(wy))
					if vis_rect.has_point(wpos):
						var phase := wt * 1.85 + float(wx) * 0.72 + float(wy) * 0.51
						var s_val := sin(phase)
						if s_val > 0.18:
							var drift := cos(phase * 0.8) * 5.0
							var half_len := 7.0 + s_val * 5.0
							var alpha := clampf((s_val - 0.18) * 0.26, 0.0, 0.24)
							var wcol := Color(wave_col_a.r, wave_col_a.g, wave_col_a.b, alpha) if wtid == 3 else Color(wave_col_b.r, wave_col_b.g, wave_col_b.b, alpha * 1.15)
							draw_line(wpos + Vector2(drift - half_len, -1.0 + s_val * 1.5), wpos + Vector2(drift + half_len, -1.0 + s_val * 1.5), wcol, 1.4)
				wx += wave_stride
			wy += wave_stride

	if snapshot.is_empty():
		perf_draw_ms = float(Time.get_ticks_usec() - t_start_us) / 1000.0
		return

	if _static_res_dirty:
		_sync_resource_spatial_cache()

	var player_colors: Dictionary = {}
	var player_color_slots: Dictionary = {}
	var player_civs: Dictionary = {}
	for p in snapshot.get("players", []):
		var pid := int(p["player_id"])
		player_colors[pid] = p.get("color_rgb", [200, 200, 200])
		player_color_slots[pid] = int(p.get("color_id", pid % 8))
		player_civs[pid] = str(p.get("civ", "Greek"))

	var dim_tint := Color(0.52, 0.56, 0.66, 1.0)

	# 2. Flat walkable Farms, spatially-cached Tree Stumps & fallen Corpses beneath living units
	for b in snapshot.get("buildings", []):
		if str(b["kind"]) != "Farm":
			continue
		var t: Dictionary = b["tile"]
		var tx: int = int(t["x"])
		var ty: int = int(t["y"])
		if tx < min_x - 3 or tx > max_x + 3 or ty < min_y - 3 or ty > max_y + 3:
			continue
		if not vis_rect_ent.has_point(tile_to_iso(float(tx + 1), float(ty + 1))):
			continue
		var fog_val := maxi(_fog_at(tx + 1, ty + 1), 1)
		var fog_tint := Color.WHITE if fog_val == 2 else dim_tint
		_draw_building(b, player_colors, player_color_slots, player_civs, fog_tint)
		perf_entities_drawn += 1

	for ckey in visible_chunks:
		var stumps: Array = _stumps_by_chunk.get(ckey, [])
		for st in stumps:
			var wp: Vector2 = st["world_p"]
			if not vis_rect_ent.has_point(wp):
				continue
			var fog_val := _fog_at(int(st["tx"]), int(st["ty"]))
			if fog_val == 0:
				continue
			draw_texture_rect(st["tex"], st["rect"], false, Color.WHITE if fog_val == 2 else dim_tint)
			perf_entities_drawn += 1

	for c in snapshot.get("corpses", []):
		var cx: float = float(c["pos_x_milli"]) / 1000.0
		var cy: float = float(c["pos_y_milli"]) / 1000.0
		if cx < min_x - 2 or cx > max_x + 2 or cy < min_y - 2 or cy > max_y + 2:
			continue
		if not vis_rect_ent.has_point(tile_to_iso(cx, cy)):
			continue
		_draw_corpse(c, player_colors, player_color_slots)
		perf_entities_drawn += 1

	# 2b. Walkable Building Rubble debris (`Rubble_1x1/2x2/3x3`) rendered flat on terrain
	for rb in snapshot.get("rubble", []):
		var rt: Dictionary = rb["tile"]
		var fp := int(rb.get("footprint", 2))
		var rx := float(rt["x"]) + float(fp - 1) * 0.5
		var ry := float(rt["y"]) + float(fp - 1) * 0.5
		if rx < min_x - 3 or rx > max_x + 3 or ry < min_y - 3 or ry > max_y + 3:
			continue
		var rp := tile_to_iso_elevated(rx, ry)
		if not vis_rect_ent.has_point(rp):
			continue
		var rstem := "rubble_1x1" if fp <= 1 else ("rubble_3x3" if fp >= 3 else "rubble_2x2")
		var rdict := theme_loader.get_named_original_sprite(rstem, 312)
		if not rdict.is_empty() and rdict.get("texture") != null:
			var rtex: Texture2D = rdict["texture"]
			var rhx := float(rdict.get("anchor_x", float(rtex.get_width()) * 0.5))
			var rhy := float(rdict.get("anchor_y", float(rtex.get_height()) * 0.65))
			draw_texture(rtex, rp - Vector2(rhx, rhy), Color(0.90, 0.88, 0.84, 0.92))
		else:
			draw_circle(rp, float(fp) * 9.0, Color(0.38, 0.34, 0.28, 0.72))

	# 3. Frustum-culled O(N) Depth-Bucket Sorted draw queue (ZERO sort_custom GDScript lambda calls!)
	var min_depth_b := (min_x + min_y - 8) * 2
	var max_depth_b := (max_x + max_y + 12) * 2
	var num_buckets := maxi(max_depth_b - min_depth_b + 1, 1)
	var depth_buckets: Array = []
	depth_buckets.resize(num_buckets)
	var queued_count := 0

	# Static trees/gold/stone/berries from spatial chunk cache (0 full-map scans, 0 sprite lookups!)
	for ckey in visible_chunks:
		var sres: Array = _static_res_by_chunk.get(ckey, [])
		for sr in sres:
			var wp: Vector2 = sr["world_p"]
			if not vis_rect_ent.has_point(wp):
				continue
			var fog_val := _fog_at(int(sr["tx"]), int(sr["ty"]))
			if fog_val == 0:
				continue
			var bi := clampi(int(float(sr["depth"]) * 2.0) - min_depth_b, 0, num_buckets - 1)
			var entry_item := {"kind": 0, "fog": fog_val, "data": sr}
			if depth_buckets[bi] == null:
				depth_buckets[bi] = [entry_item]
			else:
				(depth_buckets[bi] as Array).append(entry_item)
			queued_count += 1

	# Dynamic resources (animated wildlife, whales, bobbing fish)
	for r in _dynamic_resources:
		var rx: float = float(r.get("pos_x_milli", int(r["tile"]["x"]) * 1000 + 500)) / 1000.0
		var ry: float = float(r.get("pos_y_milli", int(r["tile"]["y"]) * 1000 + 500)) / 1000.0
		if rx < min_x - 2 or rx > max_x + 2 or ry < min_y - 2 or ry > max_y + 2:
			continue
		if not vis_rect_ent.has_point(tile_to_iso(rx, ry)):
			continue
		var fog_val := _fog_at(int(floor(rx)), int(floor(ry)))
		if fog_val == 0:
			continue
		var bi := clampi(int((rx + ry) * 2.0) - min_depth_b, 0, num_buckets - 1)
		var entry_item := {"kind": 1, "fog": fog_val, "data": r}
		if depth_buckets[bi] == null:
			depth_buckets[bi] = [entry_item]
		else:
			(depth_buckets[bi] as Array).append(entry_item)
		queued_count += 1

	for cl in snapshot.get("cliffs", []):
		var clx: int = int(cl["x"])
		var cly: int = int(cl["y"])
		if clx < min_x - 2 or clx > max_x + 2 or cly < min_y - 2 or cly > max_y + 2:
			continue
		if not vis_rect_ent.has_point(tile_to_iso(float(clx) + 0.5, float(cly) + 0.5)):
			continue
		var cfog := _fog_at(clx, cly)
		if cfog == 0:
			continue
		var bi := clampi(int((float(clx + cly) + 0.4) * 2.0) - min_depth_b, 0, num_buckets - 1)
		var entry_item := {"kind": 2, "fog": cfog, "data": cl}
		if depth_buckets[bi] == null:
			depth_buckets[bi] = [entry_item]
		else:
			(depth_buckets[bi] as Array).append(entry_item)
		queued_count += 1

	for a in snapshot.get("artifacts", []):
		var ax: float = float(a.get("pos_x_milli", int(a["tile"]["x"]) * 1000 + 500)) / 1000.0
		var ay: float = float(a.get("pos_y_milli", int(a["tile"]["y"]) * 1000 + 500)) / 1000.0
		if ax < min_x - 2 or ax > max_x + 2 or ay < min_y - 2 or ay > max_y + 2:
			continue
		if not vis_rect_ent.has_point(tile_to_iso(ax, ay)):
			continue
		var afog := _fog_at(int(floor(ax)), int(floor(ay)))
		if afog == 0:
			continue
		var bi := clampi(int((ax + ay) * 2.0) - min_depth_b, 0, num_buckets - 1)
		var entry_item := {"kind": 3, "fog": afog, "data": a}
		if depth_buckets[bi] == null:
			depth_buckets[bi] = [entry_item]
		else:
			(depth_buckets[bi] as Array).append(entry_item)
		queued_count += 1

	for rn in snapshot.get("ruins", []):
		var rt: Dictionary = rn["tile"]
		var rx := float(rt["x"]) + 0.5
		var ry := float(rt["y"]) + 0.5
		if rx < min_x - 2 or rx > max_x + 2 or ry < min_y - 2 or ry > max_y + 2:
			continue
		if not vis_rect_ent.has_point(tile_to_iso(rx, ry)):
			continue
		var rnfog := _fog_at(int(rt["x"]), int(rt["y"]))
		if rnfog == 0:
			continue
		var bi := clampi(int((rx + ry) * 2.0) - min_depth_b, 0, num_buckets - 1)
		var entry_item := {"kind": 4, "fog": rnfog, "data": rn}
		if depth_buckets[bi] == null:
			depth_buckets[bi] = [entry_item]
		else:
			(depth_buckets[bi] as Array).append(entry_item)
		queued_count += 1

	for b in snapshot.get("buildings", []):
		if str(b["kind"]) == "Farm":
			continue
		var t: Dictionary = b["tile"]
		var tx: int = int(t["x"])
		var ty: int = int(t["y"])
		if tx < min_x - 4 or tx > max_x + 4 or ty < min_y - 4 or ty > max_y + 4:
			continue
		var fp := int(b.get("footprint", 2))
		var center_off := float(fp - 1) * 0.5
		if not vis_rect_ent.has_point(tile_to_iso(float(tx) + center_off, float(ty) + center_off)):
			continue
		var fog_val := _fog_at(tx + fp / 2, ty + fp / 2)
		var bi := clampi(int((float(tx + ty) + float(fp - 1)) * 2.0) - min_depth_b, 0, num_buckets - 1)
		var entry_item := {"kind": 5, "fog": maxi(fog_val, 1), "data": b}
		if depth_buckets[bi] == null:
			depth_buckets[bi] = [entry_item]
		else:
			(depth_buckets[bi] as Array).append(entry_item)
		queued_count += 1

	for u in snapshot.get("units", []):
		var ux: float = float(u["pos_x_milli"]) / 1000.0
		var uy: float = float(u["pos_y_milli"]) / 1000.0
		if ux < min_x - 2 or ux > max_x + 2 or uy < min_y - 2 or uy > max_y + 2:
			continue
		if not vis_rect_ent.has_point(tile_to_iso(ux, uy)):
			continue
		var bi := clampi(int((ux + uy) * 2.0) - min_depth_b, 0, num_buckets - 1)
		var entry_item := {"kind": 6, "fog": 2, "data": u}
		if depth_buckets[bi] == null:
			depth_buckets[bi] = [entry_item]
		else:
			(depth_buckets[bi] as Array).append(entry_item)
		queued_count += 1

	perf_entities_drawn += queued_count

	for bucket in depth_buckets:
		if bucket == null:
			continue
		for item in (bucket as Array):
			var fog_val: int = int(item["fog"])
			var fog_tint := Color.WHITE if fog_val == 2 else dim_tint
			match int(item["kind"]):
				0:
					# Ultra-fast pre-resolved static resource draw (1 single draw_texture_rect call!)
					var sr: Dictionary = item["data"]
					var sr_wp: Vector2 = sr["world_p"]
					var sr_hl := _entity_highlight_color("resource", int(sr.get("id", -1)))
					if sr_hl.a > 0.01:
						draw_set_transform(sr_wp + Vector2(0, 2), 0.0, Vector2(1.0, 0.5))
						draw_arc(Vector2.ZERO, 22.0, 0.0, TAU, 20, Color(0.0, 0.0, 0.0, 0.72), 4.0)
						draw_arc(Vector2.ZERO, 22.0, 0.0, TAU, 20, sr_hl, 2.4)
						draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
					if not is_orig and not _far_zoom_lod:
						draw_set_transform(sr_wp + Vector2(0, 2), 0.0, Vector2(1.0, 0.5))
						draw_circle(Vector2.ZERO, float(sr["shadow_r"]), Color(0, 0, 0, 0.24 * fog_tint.r))
						draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
					draw_texture_rect(sr["tex"], sr["rect"], false, fog_tint)
				1:
					_draw_resource(item["data"], fog_tint)
				2:
					_draw_cliff(item["data"], fog_tint)
				3:
					_draw_artifact(item["data"], player_colors, player_color_slots, fog_tint)
				4:
					_draw_ruin(item["data"], player_colors, fog_tint)
				5:
					_draw_building(item["data"], player_colors, player_color_slots, player_civs, fog_tint)
				6:
					_draw_unit(item["data"], player_colors, player_color_slots)

	# 3b. Soaring atmospheric Eagles / Birds gliding smoothly across explored sky!
	if video_soaring_birds:
		_draw_soaring_birds(min_x, max_x, min_y, max_y, is_orig)

	# 4. Rally Point Flag (authentic 1997 waving flag in Original theme!)
	if selected_building_id >= 0:
		for b in snapshot.get("buildings", []):
			if int(b["id"]) == selected_building_id and b.get("rally_point") != null:
				var rp: Dictionary = b["rally_point"]
				var rpos := tile_to_iso_elevated(float(rp["x"]) + 0.5, float(rp["y"]) + 0.5)
				var rf_fx := theme_loader.get_fx_strip("rally_flag") if is_orig else {}
				if not rf_fx.is_empty():
					var f_cnt := int(rf_fx["count"])
					var fi := int(floor(_anim_time * 8.0)) % maxi(f_cnt, 1)
					_draw_fx_frame(rf_fx, fi, rpos, Color.WHITE)
				else:
					draw_line(rpos, rpos + Vector2(0, -24), Color(0.95, 0.85, 0.3), 2.0)
					draw_polygon(
						PackedVector2Array([rpos + Vector2(0, -24), rpos + Vector2(14, -19), rpos + Vector2(0, -14)]),
						PackedColorArray([Color(0.25, 0.85, 1.0)])
					)
				break

	# 5. Projectiles (Authentic 1997 SLPs + Ground Shadows 709 s_abolt, 710 s_arrow, 711 s_cbolt!)
	var boulder_fx := theme_loader.get_fx_strip("proj_boulder") if is_orig else {}
	var boulder_flame_fx := theme_loader.get_fx_strip("proj_boulder_flame") if is_orig else {}
	var arrow_fx := theme_loader.get_fx_strip("proj_arrow") if is_orig else {}
	var arrow_flame_fx := theme_loader.get_fx_strip("proj_arrow_flame") if is_orig else {}
	var bolt_fx := theme_loader.get_fx_strip("proj_bolt") if is_orig else {}
	var bolt_flame_fx := theme_loader.get_fx_strip("proj_bolt_flame") if is_orig else {}
	var spear_fx := theme_loader.get_fx_strip("proj_spear") if is_orig else {}
	var rocket_fx := theme_loader.get_fx_strip("proj_rocket") if is_orig else {}
	var laser_fx := theme_loader.get_fx_strip("proj_laser") if is_orig else {}
	var shadow_arrow_fx := theme_loader.get_fx_strip("proj_shadow_arrow") if is_orig else {}
	var shadow_bolt_fx := theme_loader.get_fx_strip("proj_shadow_bolt") if is_orig else {}
	var shadow_boulder_fx := theme_loader.get_fx_strip("proj_shadow_boulder") if is_orig else {}
	for proj in snapshot.get("projectiles", []):
		var px := float(proj["pos_x_milli"]) / 1000.0
		var py := float(proj["pos_y_milli"]) / 1000.0
		if px < min_x - 3 or px > max_x + 3 or py < min_y - 3 or py > max_y + 3:
			continue
		var tx_p := float(proj["target_x_milli"]) / 1000.0
		var ty_p := float(proj["target_y_milli"]) / 1000.0
		var sx_p := float(proj.get("start_x_milli", int(proj["pos_x_milli"]))) / 1000.0
		var sy_p := float(proj.get("start_y_milli", int(proj["pos_y_milli"]))) / 1000.0
		var is_flaming: bool = bool(proj.get("flaming", false))
		var pkind := str(proj.get("kind", "Arrow"))

		var base_p := tile_to_iso_elevated(px, py)
		var s_pos := tile_to_iso_elevated(sx_p, sy_p)
		var t_pos_ground := tile_to_iso_elevated(tx_p, ty_p)
		var total_dist := maxf(s_pos.distance_to(t_pos_ground), 1.0)
		var travel_frac := clampf(s_pos.distance_to(base_p) / total_dist, 0.0, 1.0)
		var arc_h := 0.0
		match pkind:
			"Boulder": arc_h = clampf(total_dist * 0.28, 30.0, 96.0)
			"Arrow", "Stone", "Spear": arc_h = clampf(total_dist * 0.12, 8.0, 30.0)
			"Bolt": arc_h = clampf(total_dist * 0.05, 4.0, 12.0)
		var arc_y := -sin(travel_frac * PI) * arc_h
		var p_pos := base_p + Vector2(0.0, -16.0 + arc_y)
		# Instantaneous tangent along parabolic trajectory (tilts up on launch, dips down on impact!)
		var arc_vel := (t_pos_ground - s_pos) + Vector2(0.0, -cos(travel_frac * PI) * PI * arc_h)
		var dir := arc_vel.normalized()
		if dir.length() < 0.01:
			dir = Vector2.RIGHT
		var anim_f3 := int(floor(_anim_time * 16.0 + px * 2.0 + py * 3.0)) % 3

		# Authentic 1997 ground shadows (SLP 709 s_abolt, 710 s_arrow, 711 s_cbolt) projected onto terrain at base_p
		var ground_dir := (t_pos_ground - s_pos).normalized()
		if ground_dir.length() < 0.01:
			ground_dir = Vector2.RIGHT
		match pkind:
			"Boulder":
				if not shadow_boulder_fx.is_empty():
					var sbcnt := int(shadow_boulder_fx["count"])
					var sbidx := int(floor(_anim_time * 18.0 + px * 3.0)) % maxi(sbcnt, 1)
					_draw_fx_frame(shadow_boulder_fx, sbidx, base_p, Color.WHITE)
				else:
					draw_set_transform(base_p, 0.0, Vector2(1.0, 0.5))
					draw_circle(Vector2.ZERO, 6.0, Color(0.0, 0.0, 0.0, 0.28))
					draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			"Bolt":
				if not shadow_bolt_fx.is_empty():
					var sbidx := int(round(fposmod(atan2(ground_dir.y, ground_dir.x), TAU) / TAU * 8.0)) % 8
					sbidx = clampi(sbidx, 0, maxi(int(shadow_bolt_fx["count"]) - 1, 0))
					_draw_fx_frame(shadow_bolt_fx, sbidx, base_p, Color.WHITE)
			"Arrow", "Spear":
				if not shadow_arrow_fx.is_empty():
					var sa_flip := -1.0 if ground_dir.x > 0.0 else 1.0
					var sa_t := acos(clampf(ground_dir.y, -1.0, 1.0)) / PI
					var saidx := clampi(int(round(sa_t * float(int(shadow_arrow_fx["count"]) - 1))), 0, maxi(int(shadow_arrow_fx["count"]) - 1, 0))
					draw_set_transform(base_p, 0.0, Vector2(sa_flip, 1.0))
					_draw_fx_frame(shadow_arrow_fx, saidx, Vector2.ZERO, Color.WHITE)
					draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

		match pkind:
			"Laser":
				if not laser_fx.is_empty():
					var lang := int(round(fposmod(atan2(dir.y, dir.x), TAU) / TAU * 8.0)) % 8
					var lidx := clampi(lang * 2 + (int(floor(_anim_time * 20.0)) % 2), 0, maxi(int(laser_fx["count"]) - 1, 0))
					_draw_fx_frame(laser_fx, lidx, p_pos, Color.WHITE)
				else:
					draw_line(p_pos - dir * 32.0, p_pos + dir * 12.0, Color(0.15, 0.92, 1.0, 0.45), 7.0)
					draw_line(p_pos - dir * 28.0, p_pos + dir * 10.0, Color(0.85, 1.0, 1.0, 0.98), 2.8)
			"Rocket":
				if not rocket_fx.is_empty():
					var r_flip := -1.0 if dir.x > 0.0 else 1.0
					var r_t := acos(clampf(dir.y, -1.0, 1.0)) / PI
					var ridx := clampi(int(round(r_t * float(int(rocket_fx["count"]) - 1))), 0, maxi(int(rocket_fx["count"]) - 1, 0))
					draw_set_transform(p_pos, 0.0, Vector2(r_flip, 1.0))
					_draw_fx_frame(rocket_fx, ridx, Vector2.ZERO, Color.WHITE)
					draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				else:
					draw_line(p_pos - dir * 26.0, p_pos, Color(1.0, 0.55, 0.12, 0.55), 5.5)
					draw_line(p_pos - dir * 14.0, p_pos + dir * 6.0, Color(1.0, 0.92, 0.35, 1.0), 3.0)
					draw_circle(p_pos + dir * 6.0, 3.8, Color(1.0, 0.25, 0.1, 1.0))
			"Nuke":
				draw_circle(p_pos, 16.0, Color(1.0, 0.65, 0.10, 0.35))
				draw_circle(p_pos, 9.0, Color(1.0, 0.92, 0.45, 0.85))
				draw_circle(p_pos, 4.5, Color(1.0, 1.0, 1.0, 1.0))
			"Boulder":
				# Authentic 1997 catapult rock / flaming boulder (SLP 360 droprock / SLP 461 flamrock; ground shadow drawn above!)
				var bfx := boulder_flame_fx if (is_flaming and not boulder_flame_fx.is_empty()) else boulder_fx
				if not bfx.is_empty():
					var bcnt := int(bfx["count"])
					var bidx := int(floor(_anim_time * 18.0 + px * 3.0)) % maxi(bcnt, 1)
					_draw_fx_frame(bfx, bidx, p_pos, Color.WHITE)
				else:
					if is_flaming:
						draw_circle(p_pos, 9.0, Color(1.0, 0.42, 0.05, 0.48))
						draw_circle(p_pos, 6.2, Color(1.0, 0.76, 0.16, 0.96))
						draw_circle(p_pos, 3.2, Color(1.0, 0.96, 0.72, 1.0))
					else:
						draw_circle(p_pos, 6.2, Color(0.56, 0.54, 0.50, 1.0))
						draw_circle(p_pos + Vector2(-1.5, -1.5), 2.2, Color(0.82, 0.80, 0.76, 1.0))
			"Bolt":
				if is_flaming and not bolt_flame_fx.is_empty():
					# Authentic SLP 265 bolt_flm: 5 mirrored angles (S->SW->W->NW->N) x 3 flame frames
					var b_flip := -1.0 if dir.x > 0.0 else 1.0
					var b_t := acos(clampf(dir.y, -1.0, 1.0)) / PI
					var b_ang := clampi(int(round(b_t * 4.0)), 0, 4)
					var bidx := clampi(b_ang * 3 + anim_f3, 0, maxi(int(bolt_flame_fx["count"]) - 1, 0))
					draw_set_transform(p_pos, 0.0, Vector2(b_flip, 1.0))
					_draw_fx_frame(bolt_flame_fx, bidx, Vector2.ZERO, Color.WHITE)
					draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				elif not bolt_fx.is_empty():
					# Authentic SLP 242 arr_bolt: 8 full compass angles (0=E clockwise)
					var bidx := int(round(fposmod(atan2(dir.y, dir.x), TAU) / TAU * 8.0)) % 8
					bidx = clampi(bidx, 0, maxi(int(bolt_fx["count"]) - 1, 0))
					_draw_fx_frame(bolt_fx, bidx, p_pos, Color.WHITE)
				else:
					var tail := p_pos - dir * 19.0
					var tip := p_pos + dir * 8.0
					if is_flaming:
						draw_line(tail, tip, Color(0.55, 0.30, 0.12, 1.0), 3.0)
						draw_circle(tip, 4.4, Color(1.0, 0.48, 0.08, 0.85))
						draw_circle(tip, 2.5, Color(1.0, 0.94, 0.36, 1.0))
					else:
						draw_line(tail, tip, Color(0.35, 0.24, 0.14, 1.0), 3.0)
						draw_circle(tip, 3.0, Color(0.92, 0.95, 1.0, 1.0))
			"Spear":
				if not spear_fx.is_empty():
					# Authentic SLP 608 spear: 32 full compass angles (0=E clockwise)
					var sidx := int(round(fposmod(atan2(dir.y, dir.x), TAU) / TAU * 32.0)) % 32
					sidx = clampi(sidx, 0, maxi(int(spear_fx["count"]) - 1, 0))
					_draw_fx_frame(spear_fx, sidx, p_pos, Color.WHITE)
				else:
					var tail := p_pos - dir * 16.0
					var tip := p_pos + dir * 7.0
					draw_line(tail, tip, Color(0.54, 0.36, 0.18, 1.0), 2.5)
					draw_circle(tip, 2.5, Color(0.88, 0.86, 0.80, 1.0))
			"Stone":
				draw_circle(p_pos, 3.2, Color(0.68, 0.68, 0.72, 1.0))
			_:
				if is_flaming and not arrow_flame_fx.is_empty():
					# Authentic SLP 252 arw_flm: 32 full compass angles (0=E clockwise) x 3 flame frames
					var a_ang := int(round(fposmod(atan2(dir.y, dir.x), TAU) / TAU * 32.0)) % 32
					var aidx := clampi(a_ang * 3 + anim_f3, 0, maxi(int(arrow_flame_fx["count"]) - 1, 0))
					_draw_fx_frame(arrow_flame_fx, aidx, p_pos, Color.WHITE)
				elif not arrow_fx.is_empty():
					# Authentic SLP 243 arrow: 37 mirrored angles (S->SW->W->NW->N)
					var a_flip := -1.0 if dir.x > 0.0 else 1.0
					var a_t := acos(clampf(dir.y, -1.0, 1.0)) / PI
					var aidx := clampi(int(round(a_t * float(int(arrow_fx["count"]) - 1))), 0, maxi(int(arrow_fx["count"]) - 1, 0))
					draw_set_transform(p_pos, 0.0, Vector2(a_flip, 1.0))
					_draw_fx_frame(arrow_fx, aidx, Vector2.ZERO, Color.WHITE)
					draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				else:
					var tail := p_pos - dir * 13.0
					var tip := p_pos + dir * 6.0
					if is_flaming:
						draw_line(tail, tip, Color(0.62, 0.32, 0.12, 1.0), 2.2)
						draw_circle(tip, 3.8, Color(1.0, 0.48, 0.06, 0.90))
						draw_circle(tip, 2.0, Color(1.0, 0.94, 0.38, 1.0))
					else:
						draw_line(tail - dir * 8.0, tail, Color(1.0, 0.95, 0.75, 0.45), 1.5)
						draw_line(tail, tip, Color(0.48, 0.30, 0.14, 1.0), 2.2)
						draw_circle(tip, 2.2, Color(0.92, 0.94, 0.98, 1.0))

	# 5a. Catapult impact explosions (Original SLP 409 `explo2` or blast ring fallback!)
	var explo_fx := theme_loader.get_fx_strip("explosion_cata") if is_orig else {}
	for ex in _explosions:
		var epos: Vector2 = ex["pos"]
		var en := clampf(float(ex["age"]) / maxf(float(ex["duration"]), 0.01), 0.0, 1.0)
		if not explo_fx.is_empty():
			var ecnt := int(explo_fx["count"])
			var ei := clampi(int(floor(en * float(ecnt))), 0, maxi(ecnt - 1, 0))
			_draw_fx_frame(explo_fx, ei, epos, Color(1.0, 1.0, 1.0, 1.0 - en * 0.2))
		else:
			var r_ex := lerpf(10.0, 38.0, en)
			draw_circle(epos, r_ex * 0.75, Color(1.0, 0.52, 0.12, (1.0 - en) * 0.55))
			draw_arc(epos, r_ex, 0.0, TAU, 18, Color(1.0, 0.85, 0.30, (1.0 - en) * 0.92), 3.0)

	# 5b. Command target pulse markers (authentic 1997 converging red arrows in Original theme!)
	var mc_fx := theme_loader.get_fx_strip("move_click") if is_orig else {}
	for m in _command_markers:
		var pos: Vector2 = m["pos"]
		var col: Color = m["color"]
		var t_norm := clampf(float(m["age"]) / maxf(float(m["duration"]), 0.01), 0.0, 1.0)
		if not mc_fx.is_empty():
			var f_cnt := int(mc_fx["count"])
			var fi := clampi(int(floor(t_norm * float(f_cnt))), 0, maxi(f_cnt - 1, 0))
			_draw_fx_frame(mc_fx, fi, pos, Color(1.0, 1.0, 1.0, 1.0 - t_norm * 0.25))
		else:
			var alpha := (1.0 - t_norm) * 0.92
			var rx := lerpf(8.0, 30.0, t_norm)
			var ry := rx * 0.5
			var diamond := PackedVector2Array([
				pos + Vector2(0.0, -ry),
				pos + Vector2(rx, 0.0),
				pos + Vector2(0.0, ry),
				pos + Vector2(-rx, 0.0),
				pos + Vector2(0.0, -ry),
			])
			draw_polyline(diamond, Color(col.r, col.g, col.b, alpha), 2.5, true)

	# 5c. Active Team Signal Flares (pulsing golden/team isometric beacons!)
	for fl in snapshot.get("flares", []):
		var ft: Dictionary = fl["tile"]
		var fx: float = float(ft["x"]) + 0.5
		var fy: float = float(ft["y"]) + 0.5
		if fx < min_x - 3 or fx > max_x + 3 or fy < min_y - 3 or fy > max_y + 3:
			continue
		var fpos := tile_to_iso_elevated(fx, fy)
		var fl_owner := int(fl.get("player_id", 0))
		var rgb: Array = player_colors.get(fl_owner, [255, 220, 60])
		var fcol := Color(float(rgb[0]) / 255.0, float(rgb[1]) / 255.0, float(rgb[2]) / 255.0)
		var pulse := fmod(_anim_time * 2.2, 1.0)
		for ring_i in range(2):
			var rp := fmod(pulse + float(ring_i) * 0.5, 1.0)
			var rx := lerpf(10.0, 44.0, rp)
			var ry := rx * 0.5
			var alpha := (1.0 - rp) * 0.92
			var fpoly := PackedVector2Array([
				fpos + Vector2(0.0, -ry),
				fpos + Vector2(rx, 0.0),
				fpos + Vector2(0.0, ry),
				fpos + Vector2(-rx, 0.0),
				fpos + Vector2(0.0, -ry),
			])
			draw_polyline(fpoly, Color(fcol.r, fcol.g, fcol.b, alpha), 3.0, true)
		draw_line(fpos, fpos + Vector2(0.0, -48.0), Color(1.0, 0.95, 0.45, 0.85), 2.5)
		draw_circle(fpos + Vector2(0.0, -48.0), 5.0 + sin(_anim_time * 9.0) * 1.6, Color(1.0, 0.92, 0.30, 0.95))

	# 6. Build Ghost & Selection Box
	if build_ghost_kind >= 0:
		_draw_build_ghost()

	if drag_box_active:
		draw_rect(drag_box_rect, Color(0.25, 0.9, 0.35, 0.18), true)
		draw_rect(drag_box_rect, Color(0.35, 1.0, 0.45, 0.95), false, 2.4)

	perf_draw_ms = float(Time.get_ticks_usec() - t_start_us) / 1000.0


# Original clips run on the simulation clock, including pauses and replay speed.
func _clip_frame(sheet: Dictionary, state: int, uid: int, fallback_fps: float, speed_ratio: float = 1.0, anim_key: String = "") -> int:
	var cur_tick := int(snapshot.get("tick", 0))
	if not anim_key.is_empty():
		var prev_anim := str(_unit_anim_state_prev.get(uid, ""))
		if prev_anim != anim_key:
			_unit_anim_state_prev[uid] = anim_key
			_unit_anim_start_tick[uid] = cur_tick
	if sheet["state_frames"].is_empty():
		var eff_fps := fallback_fps * (speed_ratio if state == 1 else 1.0)
		return int(floor(_anim_time * eff_fps + float(uid) * 0.73)) % int(sheet["cols"])
	var count := int(sheet["state_frames"][state])
	var duration := maxi(1, int(sheet["frame_ms"][state]))
	var delay := int(sheet["replay_ms"][state])
	var cycle_ms := maxi(1, count * duration + delay)
	var elapsed := 0
	if state == 1:
		# EMPIRES.DAT F61 (`speed_mult`): scale Walk stride speed proportionally to effective unit speed!
		var spm_arr: Array = sheet.get("speed_mult", [])
		var spm := float(spm_arr[1]) if spm_arr.size() > 1 else 1.0
		var ratio := clampf(speed_ratio, 0.45, 2.40) if spm > 0.05 else 1.0
		var prev_t := int(_unit_walk_last_tick.get(uid, -1))
		var acc_ms := float(_unit_walk_phase_ms.get(uid, float((uid * 137) % cycle_ms)))
		if prev_t >= 0 and cur_tick > prev_t and cur_tick - prev_t <= 40:
			acc_ms = fmod(acc_ms + float((cur_tick - prev_t) * 50) * ratio, float(cycle_ms))
		elif prev_t < 0 or cur_tick < prev_t:
			acc_ms = fmod(float(cur_tick * 50) * ratio + float(uid * 137), float(cycle_ms))
		_unit_walk_last_tick[uid] = cur_tick
		_unit_walk_phase_ms[uid] = acc_ms
		elapsed = int(acc_ms)
	elif state == 2 and not anim_key.is_empty():
		# Start Gather / Build / Heal / Convert cleanly on frame 0 when entering the action state!
		var start_t := int(_unit_anim_start_tick.get(uid, cur_tick))
		elapsed = maxi(0, cur_tick - start_t) * 50
	else:
		elapsed = cur_tick * 50 + uid * 137
	var phase := elapsed % cycle_ms
	return int(phase / duration) if phase < count * duration else 0


func _draw_fx_frame(fx: Dictionary, frame_idx: int, dst_pos: Vector2, modulate_color: Color = Color.WHITE) -> void:
	var fw := float(fx["frame_w"])
	var fh := float(fx["frame_h"])
	var sc := float(fx.get("src_scale", 1.0))
	var piv: Vector2 = fx["pivot"]
	draw_texture_rect_region(
		fx["texture"],
		Rect2(dst_pos - piv, Vector2(fw, fh)),
		Rect2(float(frame_idx) * fw * sc, 0.0, fw * sc, fh * sc),
		modulate_color
	)


func _draw_sheet_frame(sheet: Dictionary, row: int, col: int, modulate_color: Color) -> void:
	var src: Rect2
	var dst: Rect2
	var src_scale: float = float(sheet.get("src_scale", 1.0))
	if sheet["rects"].is_empty():
		var size := Vector2(sheet["frame_w"], sheet["frame_h"])
		src = Rect2(Vector2(col, row) * size * src_scale, size * src_scale)
		dst = Rect2(-sheet["pivot"], sheet["draw_size"])
	else:
		var rects_all: Array = sheet["rects"]
		if rects_all.is_empty():
			return
		var safe_row := clampi(row, 0, rects_all.size() - 1)
		var row_rects: Array = rects_all[safe_row]
		if row_rects.is_empty():
			return
		var safe_col := clampi(col, 0, row_rects.size() - 1)
		var rect: Array = row_rects[safe_col]
		var factor: float = sheet["scale"]
		var orig_size := Vector2(rect[2], rect[3])
		src = Rect2(rect[0] * src_scale, rect[1] * src_scale, rect[2] * src_scale, rect[3] * src_scale)
		dst = Rect2(-Vector2(rect[4], rect[5]) * factor, orig_size * factor)
	draw_texture_rect_region(sheet["texture"], dst, src, modulate_color)


func _draw_corpse(c: Dictionary, player_colors: Dictionary, player_color_slots: Dictionary) -> void:
	var ux: float = float(c["pos_x_milli"]) / 1000.0
	var uy: float = float(c["pos_y_milli"]) / 1000.0
	var world_p := tile_to_iso_elevated(ux, uy)
	var pct: float = clampf(float(c.get("progress_pct", 50)) / 100.0, 0.0, 1.0)
	var fade := clampf(1.0 - maxf(0.0, (pct - 0.72) / 0.28), 0.0, 1.0)
	var sprite_id := _sprite_enum_to_id(str(c["sprite"]))
	var facing_left: bool = bool(c.get("facing_left", false))
	var owner_id: int = int(c["owner"])
	var p_slot: int = int(player_color_slots.get(owner_id, owner_id % 8))
	var is_orig := theme_loader.is_original()
	var tier := int(c.get("upgrade_tier", 0))
	var elapsed_ms := int(c.get("elapsed_ms", 0))
	var is_animal := sprite_id in [304, 305, 309, 313]

	# 1. Harvested Animal Skeleton (`ds_gazel`/`ds_eleph`/`ds_lion`/`ds_gator` final skeleton frame!)
	if is_animal:
		var dsheet := theme_loader.get_decay_sheet(sprite_id, 0)
		if not dsheet.is_empty():
			var dframes := maxi(1, int(dsheet.get("frames", 4)))
			var row_idx := 1
			var flip_x := 1.0 if facing_left else -1.0
			draw_set_transform(world_p, 0.0, Vector2(flip_x, 1.0))
			_draw_sheet_frame(dsheet, row_idx, dframes - 1, Color(1.0, 1.0, 1.0, fade))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			return
		# Stylized skeleton fallback for non-original themes
		draw_set_transform(world_p, 0.0, Vector2(1.0, 0.55))
		draw_arc(Vector2(-4, 0), 8.0, 0.0, TAU, 10, Color(0.92, 0.90, 0.82, fade * 0.85), 2.2)
		draw_line(Vector2(-10, -2), Vector2(10, 2), Color(0.95, 0.93, 0.86, fade * 0.9), 2.5)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return

	# 2. Soldier / Villager / Siege: play full Death animation (`d_*`), then authentic `ds_*` rotting -> skeleton decay!
	var sheet := theme_loader.get_unit_sheet(sprite_id, tier)
	var dsheet_u := theme_loader.get_decay_sheet(sprite_id, tier) if is_orig else {}
	var death_dur_ms := 900
	if not sheet.is_empty() and not sheet["state_frames"].is_empty():
		death_dur_ms = int(sheet["state_frames"][3]) * maxi(1, int(sheet["frame_ms"][3]))

	if not dsheet_u.is_empty() and elapsed_ms >= death_dur_ms:
		var dframes := maxi(1, int(dsheet_u.get("frames", 6)))
		# Advance through the 6 rotting->skeleton stages (or 3 siege wreckage stages) over the corpse lifetime
		var decay_frac := clampf((pct - 0.08) / 0.78, 0.0, 1.0)
		var dcol := clampi(int(floor(decay_frac * float(dframes))), 0, dframes - 1)
		var drow := 1
		var dflip := 1.0 if facing_left else -1.0
		var dmod := _encode_pcol_modulate(p_slot, Color(1.0, 0.98, 0.96, fade), is_orig)
		draw_set_transform(world_p, 0.0, Vector2(dflip, 1.0))
		_draw_sheet_frame(dsheet_u, drow, dcol, dmod)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return

	if not sheet.is_empty():
		var col_idx := mini(int(pct * 4.0), int(sheet["cols"]) - 1)
		if not sheet["state_frames"].is_empty():
			col_idx = mini(elapsed_ms / maxi(1, int(sheet["frame_ms"][3])), int(sheet["state_frames"][3]) - 1)
		var angles: int = int(sheet.get("angles", 1))
		var row_idx := 3 * angles + (1 if angles == 5 else 0)
		var flip_x := (1.0 if facing_left else -1.0) if angles == 5 else (-1.0 if facing_left else 1.0)
		var cmod := _encode_pcol_modulate(p_slot, Color(1.0, 0.95, 0.95, fade), is_orig)
		draw_set_transform(world_p, 0.0, Vector2(flip_x, 1.0))
		_draw_sheet_frame(sheet, row_idx, col_idx, cmod)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		var flip_x := -1.0 if facing_left else 1.0
		var col_arr: Array = player_colors.get(owner_id, [200, 200, 200])
		var entry := theme_loader.get_sprite_texture(bridge, sprite_id, col_arr)
		if not entry.is_empty():
			var pivot: Vector2 = entry["pivot"]
			var draw_size: Vector2 = entry["draw_size"]
			draw_set_transform(world_p, 1.4 * minf(pct * 2.0, 1.0) * flip_x, Vector2(flip_x, 1.0))
			draw_texture_rect(entry["texture"], Rect2(-pivot, draw_size), false, Color(0.8, 0.7, 0.7, fade))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_resource(r: Dictionary, tint: Color) -> void:
	var rx: float = float(r.get("pos_x_milli", int(r["tile"]["x"]) * 1000 + 500)) / 1000.0
	var ry: float = float(r.get("pos_y_milli", int(r["tile"]["y"]) * 1000 + 500)) / 1000.0
	var world_p := tile_to_iso_elevated(rx, ry)
	var rid := int(r["id"])
	var sprite_id := _sprite_enum_to_id(str(r["sprite"]))
	var is_huntable: bool = bool(r.get("is_huntable", false))
	var alive: bool = bool(r.get("alive", false))
	var hp: int = int(r.get("hp", 0))
	var max_hp: int = int(r.get("max_hp", 0))

	var hl_col := _entity_highlight_color("resource", rid)
	if hl_col.a > 0.01:
		var hr := 28.0 if sprite_id == 305 else 21.0
		draw_set_transform(world_p + Vector2(0, 2), 0.0, Vector2(1.0, 0.5))
		draw_arc(Vector2.ZERO, hr, 0.0, TAU, 22, Color(0.0, 0.0, 0.0, 0.75), 4.2)
		draw_arc(Vector2.ZERO, hr, 0.0, TAU, 22, hl_col, 2.5)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Dead huntable animal carcass -> authentic 4-stage meat-to-skeleton butcher frames (`ds_*`)!
	if is_huntable and not alive:
		var dsheet := theme_loader.get_decay_sheet(sprite_id, 0)
		if not dsheet.is_empty():
			var fdir_d := int(r.get("facing_dir", 1))
			var mapped_d := _facing_to_5angle(fdir_d)
			var rem_meat := int(r.get("remaining", 0))
			var init_meat := 300 if sprite_id == 305 else (150 if sprite_id == 304 else 100)
			var dframes := maxi(1, int(dsheet.get("frames", 4)))
			var meat_stage := 0
			if rem_meat <= 0:
				meat_stage = dframes - 1
			else:
				var used_ratio := clampf(1.0 - float(rem_meat) / float(maxi(init_meat, 1)), 0.0, 0.99)
				# Frames 0..2 = meat progressively butchered; frame 3 = clean skeleton when depleted
				meat_stage = clampi(int(floor(used_ratio * float(maxi(dframes - 1, 1)))), 0, maxi(dframes - 2, 0))
			draw_set_transform(world_p, 0.0, Vector2(float(mapped_d.y), 1.0))
			_draw_sheet_frame(dsheet, mapped_d.x, meat_stage, tint)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			return

	# Animated 5-direction Gazelles, Elephants, Lions & Crocodiles (calm Walk vs active Run/Leap!)
	if is_huntable:
		var raw_anim := int(r.get("anim_state", 0 if alive else 3))
		var is_sprinting := alive and raw_anim == 4
		var wsheet := theme_loader.get_wildlife_run_sheet(sprite_id) if is_sprinting else {}
		if wsheet.is_empty():
			wsheet = theme_loader.get_wildlife_sheet(sprite_id)
		if not wsheet.is_empty():
			var state_idx := 1 if is_sprinting else clampi(raw_anim, 0, 3)
			var fdir := int(r.get("facing_dir", 1))
			var mapped := _facing_to_5angle(fdir)
			var angles: int = int(wsheet.get("angles", 5))
			var row_idx := state_idx * angles + mapped.x
			var flip_x := float(mapped.y)
			var cols: int = int(wsheet["cols"])
			var col_idx := cols - 1 if wsheet["state_frames"].is_empty() else int(wsheet["state_frames"][state_idx]) - 1
			if alive:
				var fps := 10.5 if is_sprinting else (6.5 if state_idx == 1 else (7.0 if state_idx == 2 else 2.2))
				col_idx = _clip_frame(wsheet, state_idx, rid, fps)
			var pivot: Vector2 = wsheet["pivot"]
			draw_set_transform(world_p, 0.0, Vector2(flip_x, 1.0))
			_draw_sheet_frame(wsheet, row_idx, col_idx, tint)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			if alive and max_hp > 0 and hp < max_hp:
				var bar_w := 30.0 if sprite_id == 305 else 22.0
				var ratio := clampf(float(hp) / float(max_hp), 0.0, 1.0)
				var bar_col := (Color(0.14, 0.66, 1.0) if ratio > 0.5 else (Color(0.95, 0.82, 0.22) if ratio > 0.25 else Color(0.98, 0.48, 0.08))) if colorblind_mode else (Color(0.28, 0.88, 0.34) if ratio > 0.5 else (Color(0.96, 0.74, 0.18) if ratio > 0.25 else Color(0.95, 0.25, 0.2)))
				_draw_bar(world_p + Vector2(-bar_w * 0.5, -pivot.y - 6.0), bar_w, ratio, bar_col)
			return

	var entry: Dictionary = {}
	if theme_loader.is_original():
		if sprite_id == 314:
			var wfx := theme_loader.get_fx_strip("whale_swim")
			if not wfx.is_empty():
				var wcnt := int(wfx["count"])
				var widx := floori(whale_phase_ms(int(snapshot.get("tick", 0)), rid) / 90.0)
				if widx >= wcnt:
					return
				_draw_fx_frame(wfx, widx, world_p, tint)
				return
		if sprite_id == 310:
			var stump_stems := ["resource_tree_stump", "resource_tree_stump_1", "resource_tree_stump_2", "resource_tree_stump_3"]
			entry = theme_loader.get_named_original_sprite(stump_stems[rid % stump_stems.size()], 310)
		elif sprite_id == 301:
			var tx_i := int(floor(rx))
			var ty_i := int(floor(ry))
			var ttype := tile_type_at(tx_i, ty_i)
			var elev := elevation_at(tx_i, ty_i)
			var tree_stem := "resource_tree"
			if ttype == 2:
				var palms := ["resource_tree_palm1", "resource_tree_palm2", "resource_tree_palm3", "resource_tree_palm4"]
				tree_stem = palms[rid % palms.size()]
			elif elev >= 2:
				var pines := ["resource_tree_pine1", "resource_tree_pine2", "resource_tree_pine3", "resource_tree_pine4"]
				tree_stem = pines[rid % pines.size()]
			else:
				var oaks := ["resource_tree_oak1", "resource_tree_oak2", "resource_tree_oak3", "resource_tree_oak4", "resource_tree_oak5"]
				tree_stem = oaks[rid % oaks.size()]
			entry = theme_loader.get_named_original_sprite(tree_stem, 301)
	if entry.is_empty():
		entry = theme_loader.get_sprite_texture(bridge, sprite_id, [180, 180, 180])
	if entry.is_empty():
		return
	var pivot: Vector2 = entry["pivot"]
	var draw_size: Vector2 = entry["draw_size"]
	if sprite_id != 306 and sprite_id != 310 and not theme_loader.is_original():
		draw_set_transform(world_p + Vector2(0, 2), 0.0, Vector2(1.0, 0.5))
		draw_circle(Vector2.ZERO, draw_size.x * 0.28, Color(0, 0, 0, 0.24 * tint.r))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if is_huntable and not alive:
		# Fallen carcass fallback for non-original themes (tilted + slightly tinted)
		draw_set_transform(world_p, 1.25, Vector2(1.0, 0.85))
		draw_texture_rect(entry["texture"], Rect2(-pivot, draw_size), false, Color(tint.r * 0.78, tint.g * 0.65, tint.b * 0.62, 1.0))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		var bob := sin(_anim_time * 3.0 + float(int(r["id"]))) * 2.0 if (is_huntable or sprite_id == 306) else 0.0
		var flip_h := -1.0 if (is_huntable and int(r.get("facing_dir", 1)) in [3, 4, 5]) else 1.0
		draw_set_transform(world_p + Vector2(0, bob), 0.0, Vector2(flip_h, 1.0))
		draw_texture_rect(entry["texture"], Rect2(-pivot, draw_size), false, tint)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if is_huntable and alive and max_hp > 0 and hp < max_hp:
			var bar_w := 30.0 if sprite_id == 305 else 22.0
			var ratio := clampf(float(hp) / float(max_hp), 0.0, 1.0)
			var bar_col := (Color(0.14, 0.66, 1.0) if ratio > 0.5 else Color(0.98, 0.48, 0.08)) if colorblind_mode else (Color(0.28, 0.88, 0.34) if ratio > 0.5 else Color(0.95, 0.30, 0.22))
			_draw_bar(world_p + Vector2(-bar_w * 0.5, -pivot.y - 6.0), bar_w, ratio, bar_col)


func _draw_ruin(rn: Dictionary, player_colors: Dictionary, tint: Color) -> void:
	var rt: Dictionary = rn["tile"]
	var world_p := tile_to_iso_elevated(float(rt["x"]) + 0.5, float(rt["y"]) + 0.5)
	var owner_val = rn.get("owner", null)
	var is_owned := owner_val != null
	var owner_id: int = int(owner_val) if is_owned else -1
	var team_col := Color(0.86, 0.80, 0.66)
	if is_owned:
		var col_arr: Array = player_colors.get(owner_id, [220, 195, 95])
		team_col = Color(float(col_arr[0]) / 255.0, float(col_arr[1]) / 255.0, float(col_arr[2]) / 255.0)
	draw_set_transform(world_p + Vector2(0, 2), 0.0, Vector2(1.0, 0.5))
	draw_arc(Vector2.ZERO, 20.0, 0.0, TAU, 20, Color(team_col.r, team_col.g, team_col.b, 0.88 if is_owned else 0.48), 2.4)
	var rn_hl := _entity_highlight_color("ruin", int(rn.get("id", -1)))
	if rn_hl.a > 0.01:
		draw_arc(Vector2.ZERO, 24.5, 0.0, TAU, 22, Color(0.0, 0.0, 0.0, 0.78), 4.2)
		draw_arc(Vector2.ZERO, 24.5, 0.0, TAU, 22, rn_hl, 2.6)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var stem := "map_ruin" if is_owned else "map_ruin_gaia"
	var rdict := theme_loader.get_named_original_sprite(stem, 311)
	if not rdict.is_empty() and rdict.get("texture") != null:
		var tex: Texture2D = rdict["texture"]
		var hx := float(rdict.get("anchor_x", float(tex.get_width()) * 0.5))
		var hy := float(rdict.get("anchor_y", float(tex.get_height()) * 0.72))
		draw_texture(tex, world_p - Vector2(hx, hy), tint)
	else:
		draw_rect(Rect2(world_p - Vector2(12, 20), Vector2(24, 22)), team_col * tint)


func _draw_artifact(a: Dictionary, player_colors: Dictionary, player_color_slots: Dictionary, tint: Color) -> void:
	var aid: int = int(a["id"])
	var ax: float = float(a.get("pos_x_milli", int(a["tile"]["x"]) * 1000 + 500)) / 1000.0
	var ay: float = float(a.get("pos_y_milli", int(a["tile"]["y"]) * 1000 + 500)) / 1000.0
	var world_p := tile_to_iso_elevated(ax, ay)
	var is_orig := theme_loader.is_original()
	var owner_val = a.get("owner", null)
	var is_owned := owner_val != null
	var owner_id: int = int(owner_val) if is_owned else -1
	var p_slot: int = int(player_color_slots.get(owner_id, owner_id % 8)) if is_owned else 0
	var team_col := Color(0.95, 0.85, 0.35)
	if is_owned:
		var col_arr: Array = player_colors.get(owner_id, [235, 195, 50])
		team_col = Color(float(col_arr[0]) / 255.0, float(col_arr[1]) / 255.0, float(col_arr[2]) / 255.0)

	# Ground ring (team color when captured, golden glow when neutral, green ring when selected!)
	draw_set_transform(world_p + Vector2(0, 1), 0.0, Vector2(1.0, 0.5))
	var ring_r := 18.0
	if is_owned:
		draw_arc(Vector2.ZERO, ring_r, 0.0, TAU, 20, Color(team_col.r, team_col.g, team_col.b, 0.86), 2.2)
	else:
		var pulse := 0.75 + 0.25 * sin(_anim_time * 4.0)
		draw_circle(Vector2.ZERO, ring_r * pulse, Color(1.0, 0.86, 0.25, 0.22))
	if selected_unit_ids.has(aid):
		draw_arc(Vector2.ZERO, ring_r + 3.8, 0.0, TAU, 22, Color(0.0, 0.0, 0.0, 0.78), 4.2)
		draw_arc(Vector2.ZERO, ring_r + 3.8, 0.0, TAU, 22, Color(0.22, 0.86, 1.0, 0.98) if colorblind_mode else Color(0.25, 1.0, 0.4, 0.98), 2.6)
	var art_hl := _entity_highlight_color("artifact", aid)
	if art_hl.a > 0.01:
		draw_arc(Vector2.ZERO, ring_r + 6.5, 0.0, TAU, 22, Color(0.0, 0.0, 0.0, 0.78), 4.2)
		draw_arc(Vector2.ZERO, ring_r + 6.5, 0.0, TAU, 22, art_hl, 2.6)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	var moving: bool = bool(a.get("moving", false))
	var roll_bob := sin(_anim_time * 12.0 + float(aid)) * 1.4 if moving else 0.0
	var fdir: int = int(a.get("facing_dir", 1))

	if is_orig:
		var asheet := theme_loader.get_artifact_sheet(is_owned)
		if not asheet.is_empty():
			var mapped := _facing_to_5angle(fdir)
			var row_idx := mapped.x
			var flip_x := float(mapped.y)
			var amod := _encode_pcol_modulate(p_slot, tint, is_owned)
			draw_set_transform(world_p + Vector2(0.0, roll_bob), 0.0, Vector2(flip_x, 1.0))
			_draw_sheet_frame(asheet, row_idx, 0, amod)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			return

	var col_rgb: Array = player_colors.get(owner_id, [235, 195, 50]) if is_owned else [235, 195, 50]
	var entry := theme_loader.get_sprite_texture(bridge, 308, col_rgb)
	if not entry.is_empty():
		var pivot: Vector2 = entry["pivot"]
		var draw_size: Vector2 = entry["draw_size"]
		draw_texture_rect(entry["texture"], Rect2(world_p + Vector2(0.0, roll_bob) - pivot, draw_size), false, tint)


func _draw_cliff(cl: Dictionary, tint: Color) -> void:
	var clx: int = int(cl["x"])
	var cly: int = int(cl["y"])
	var world_p := tile_to_iso_elevated(float(clx) + 0.5, float(cly) + 0.5)
	if theme_loader.is_original():
		var cliff_stems := ["cliff_1", "cliff_2", "cliff_3", "cliff_4"]
		var cstem: String = cliff_stems[(clx * 7 + cly * 13) % cliff_stems.size()]
		var cdict := theme_loader.get_named_original_sprite(cstem, 303)
		if not cdict.is_empty() and cdict.get("texture") != null:
			var cpiv: Vector2 = cdict["pivot"]
			var csz: Vector2 = cdict["draw_size"]
			draw_texture_rect(cdict["texture"], Rect2(world_p - cpiv, csz), false, tint)
			return
	# Stylized rock ridge fallback for non-original themes
	var base := world_p + Vector2(0, 6)
	var rock_top := PackedVector2Array([
		base + Vector2(-24, -10),
		base + Vector2(-6, -24),
		base + Vector2(18, -18),
		base + Vector2(26, -6),
		base + Vector2(4, 2),
	])
	var rock_face := PackedVector2Array([
		base + Vector2(-24, -10),
		base + Vector2(4, 2),
		base + Vector2(26, -6),
		base + Vector2(22, 10),
		base + Vector2(-4, 14),
		base + Vector2(-26, 4),
	])
	draw_colored_polygon(rock_face, Color(0.36, 0.32, 0.27, 0.96) * tint)
	draw_colored_polygon(rock_top, Color(0.56, 0.50, 0.42, 0.98) * tint)


func _draw_soaring_birds(min_x: int, max_x: int, min_y: int, max_y: int, is_orig: bool) -> void:
	if map_width <= 8 or map_height <= 8:
		return
	var eagle_sheet := theme_loader.get_eagle_5dir_sheet() if is_orig else {}
	var eagle_fx := theme_loader.get_fx_strip("eagle") if (is_orig and eagle_sheet.is_empty()) else {}
	for bi in range(4):
		var speed := 0.24 + float(bi) * 0.05
		var angle := _anim_time * speed + float(bi) * 1.57
		var cx := float(map_width) * (0.25 + 0.18 * float(bi % 3)) + cos(angle) * 14.0
		var cy := float(map_height) * (0.28 + 0.22 * float((bi + 1) % 3)) + sin(angle * 0.85) * 12.0
		if cx < float(min_x - 2) or cx > float(max_x + 2) or cy < float(min_y - 2) or cy > float(max_y + 2):
			continue
		if _fog_at(int(floor(cx)), int(floor(cy))) == 0:
			continue
		var ground_p := tile_to_iso_elevated(cx, cy)
		var sky_p := ground_p + Vector2(0.0, -78.0)
		# Compute exact instantaneous isometric screen velocity so the eagle always faces its true flight heading!
		var dcx := -sin(angle) * 14.0 * speed
		var dcy := cos(angle * 0.85) * 12.0 * speed * 0.85
		var vx := (dcx - dcy) * HALF_W
		var vy := (dcx + dcy) * HALF_H
		var heading := atan2(vy, vx)
		var dir8 := posmod(int(round(heading / (PI * 0.25))), 8)
		var mapped := _facing_to_5angle(dir8)
		# Soft ground shadow beneath gliding bird
		draw_set_transform(ground_p, 0.0, Vector2(1.0, 0.5))
		draw_circle(Vector2.ZERO, 6.5, Color(0.0, 0.0, 0.0, 0.16))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if not eagle_sheet.is_empty():
			var ecnt := maxi(1, int(eagle_sheet.get("frames", 12)))
			var eidx := int(floor(_anim_time * 9.0 + float(bi) * 2.3)) % ecnt
			draw_set_transform(sky_p, 0.0, Vector2(float(mapped.y), 1.0))
			_draw_sheet_frame(eagle_sheet, mapped.x, eidx, Color(1, 1, 1, 0.94))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		elif not eagle_fx.is_empty():
			var ecnt := int(eagle_fx["count"])
			var eidx := int(floor(_anim_time * 9.0 + float(bi) * 2.3)) % maxi(ecnt, 1)
			draw_set_transform(sky_p, 0.0, Vector2(float(mapped.y), 1.0))
			_draw_fx_frame(eagle_fx, eidx, Vector2.ZERO, Color(1, 1, 1, 0.94))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			var flap := sin(_anim_time * 8.0 + float(bi) * 1.9) * 4.5
			draw_set_transform(sky_p, heading + PI * 0.5, Vector2.ONE)
			draw_polyline(PackedVector2Array([
				Vector2(-9.0, flap),
				Vector2(-2.0, -2.5),
				Vector2(0.0, -5.0),
				Vector2(2.0, -2.5),
				Vector2(9.0, flap),
			]), Color(0.18, 0.14, 0.10, 0.85), 2.0, true)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_building(b: Dictionary, player_colors: Dictionary, player_color_slots: Dictionary, player_civs: Dictionary, fog_tint: Color) -> void:
	var t: Dictionary = b["tile"]
	var fp := float(b.get("footprint", 2))
	var bid: int = int(b["id"])
	var owner_id: int = int(b["owner"])
	var owner_age: int = int(b.get("owner_age", 0))
	var col_arr: Array = player_colors.get(owner_id, [200, 200, 200])
	var p_slot: int = int(player_color_slots.get(owner_id, owner_id % 8))
	var team_col := Color(float(col_arr[0]) / 255.0, float(col_arr[1]) / 255.0, float(col_arr[2]) / 255.0)
	# Exact geometric center of fp x fp tiles (each tile (tx,ty) is centered at tile_to_iso(tx,ty))
	var center_off := (fp - 1.0) * 0.5
	var world_p := tile_to_iso_elevated(float(t["x"]) + center_off, float(t["y"]) + center_off)
	var is_orig := theme_loader.is_original()

	var rx_d := fp * HALF_W
	var ry_d := fp * HALF_H
	var hl_col := _entity_highlight_color("building", bid)
	if bid == selected_building_id or hl_col.a > 0.01:
		var poly := PackedVector2Array([
			world_p + Vector2(0, -ry_d),
			world_p + Vector2(rx_d, 0),
			world_p + Vector2(0, ry_d),
			world_p + Vector2(-rx_d, 0),
			world_p + Vector2(0, -ry_d),
		])
		draw_polyline(poly, Color(0.0, 0.0, 0.0, 0.72), 4.2)
		var ring_col := hl_col if hl_col.a > 0.01 else (Color(0.22, 0.86, 1.0, 0.96) if colorblind_mode else Color(0.25, 1.0, 0.4, 0.96))
		draw_polyline(poly, ring_col, 2.4)

	var sprite_id := _sprite_enum_to_id(str(b["sprite"]))
	var owner_civ: String = str(player_civs.get(owner_id, "Greek"))
	var bkind := str(b["kind"])
	var entry: Dictionary
	var wall_has_x := false
	var wall_has_y := false
	if bkind == "StoneWall":
		var wx: int = int(t["x"])
		var wy: int = int(t["y"])
		var wx_neg := _wall_tile_set.has(Vector2i(wx - 1, wy))
		var wx_pos := _wall_tile_set.has(Vector2i(wx + 1, wy))
		var wy_neg := _wall_tile_set.has(Vector2i(wx, wy - 1))
		var wy_pos := _wall_tile_set.has(Vector2i(wx, wy + 1))
		wall_has_x = wx_neg or wx_pos
		wall_has_y = wy_neg or wy_pos
		# Authentic AoE 1997: only interior straight segments (neighbors on BOTH opposite sides of one axis)
		# use frames 0/1; corners, junctions, isolated walls, AND free start/end caps use pillar frame 2!
		var wall_variant := 1 if (wx_neg and wx_pos and not wall_has_y) else (0 if (wy_neg and wy_pos and not wall_has_x) else 2)
		var wall_tier := int(b.get("upgrade_tier", -1))
		var wall_age := clampi(wall_tier + 1, 1, 3) if wall_tier >= 0 else clampi(owner_age, 1, 3)
		entry = theme_loader.get_wall_texture(bridge, wall_age, col_arr, owner_civ, wall_variant)
	elif bkind == "WatchTower":
		var tower_tier := int(b.get("upgrade_tier", 0))
		entry = theme_loader.get_tower_texture(bridge, tower_tier, col_arr, owner_civ)
	else:
		entry = theme_loader.get_building_texture(bridge, sprite_id, owner_age, col_arr, owner_civ)
	if entry.is_empty():
		return

	var pivot: Vector2 = entry["pivot"]
	var draw_size: Vector2 = entry["draw_size"]
	var build_pct: int = int(b.get("build_percent", 100))

	if build_pct < 100 and bkind != "Farm":
		# Authentic 4-stage construction site (NO double-drawn squashed/stretching finished building!)
		var stage := clampi(int(build_pct / 25), 0, 3)
		var cstage: Dictionary = theme_loader.get_construction_stage(bkind, int(fp), stage) if is_orig else {}
		if not cstage.is_empty():
			var cpiv: Vector2 = cstage["pivot"]
			var csz: Vector2 = cstage["draw_size"]
			var cmod := _encode_pcol_modulate(p_slot, fog_tint, is_orig)
			draw_texture_rect(cstage["texture"], Rect2(world_p - cpiv, csz), false, cmod)
		else:
			# Clean non-original construction site: foundation + staged timber scaffolding
			var fnd := theme_loader.get_sprite_texture(bridge, 299, col_arr)
			if not fnd.is_empty():
				var fpiv: Vector2 = fnd["pivot"]
				var fsz: Vector2 = fnd["draw_size"]
				draw_texture_rect(fnd["texture"], Rect2(world_p - fpiv, fsz), false, fog_tint)
			var scaf_h := (12.0 + float(stage) * 14.0) * maxf(fp * 0.5, 0.8)
			var w_scaf := fp * 14.0
			var wood_col := Color(0.56, 0.39, 0.20, 0.95) * fog_tint
			draw_line(world_p + Vector2(-w_scaf, 4.0), world_p + Vector2(-w_scaf, -scaf_h), wood_col, 3.0)
			draw_line(world_p + Vector2(w_scaf, 4.0), world_p + Vector2(w_scaf, -scaf_h), wood_col, 3.0)
			if stage >= 1:
				draw_line(world_p + Vector2(-w_scaf, -scaf_h * 0.5), world_p + Vector2(w_scaf, -scaf_h * 0.5), wood_col, 2.5)
			if stage >= 2:
				draw_line(world_p + Vector2(0.0, 8.0), world_p + Vector2(0.0, -scaf_h * 1.05), wood_col, 3.0)
				draw_line(world_p + Vector2(-w_scaf, -scaf_h), world_p + Vector2(w_scaf, -scaf_h), wood_col, 2.5)
			if stage >= 3:
				draw_colored_polygon(PackedVector2Array([
					world_p + Vector2(-w_scaf, -scaf_h * 0.95),
					world_p + Vector2(0.0, -scaf_h * 1.25),
					world_p + Vector2(w_scaf, -scaf_h * 0.95),
					world_p + Vector2(0.0, -scaf_h * 0.68),
				]), Color(0.68, 0.52, 0.32, 0.78) * fog_tint)
	else:
		var bmod := _encode_pcol_modulate(p_slot, fog_tint, is_orig)
		draw_texture_rect(entry["texture"], Rect2(world_p - pivot, draw_size), false, bmod)

	# Authentic 1997 Fire & Smoke flames on damaged buildings!
	var hp := int(b["hp"])
	var max_hp := int(b["max_hp"])
	if build_pct >= 100 and max_hp > 0 and hp < int(max_hp * 0.75):
		var hp_ratio := float(hp) / float(max_hp)
		if is_orig:
			var fire_key := "fire_xl" if hp_ratio < 0.20 else ("fire_large" if hp_ratio < 0.35 else ("fire_med" if hp_ratio < 0.55 else "fire_small"))
			var fire_fx := theme_loader.get_fx_strip(fire_key)
			if fire_fx.is_empty():
				fire_fx = theme_loader.get_fx_strip("fire_large")
			var smoke_fx := theme_loader.get_fx_strip("smoke")
			var flame_offsets: Array[Vector2] = [Vector2(0.0, -pivot.y * 0.35)]
			if hp_ratio < 0.52:
				flame_offsets.append(Vector2(-fp * 9.0, -pivot.y * 0.18))
			if hp_ratio < 0.32:
				flame_offsets.append(Vector2(fp * 9.0, -pivot.y * 0.22))
			if hp_ratio < 0.18:
				flame_offsets.append(Vector2(0.0, -pivot.y * 0.58))
			for fi in range(flame_offsets.size()):
				var fpos := world_p + flame_offsets[fi]
				if not smoke_fx.is_empty():
					var scnt := int(smoke_fx["count"])
					var sidx := int(floor(_anim_time * 7.0 + float(bid * 3 + fi * 5))) % maxi(scnt, 1)
					_draw_fx_frame(smoke_fx, sidx, fpos + Vector2(0.0, -18.0), Color(fog_tint.r, fog_tint.g, fog_tint.b, 0.72))
				if not fire_fx.is_empty():
					var fcnt := int(fire_fx["count"])
					var fidx := int(floor(_anim_time * 13.0 + float(bid * 5 + fi * 7))) % maxi(fcnt, 1)
					_draw_fx_frame(fire_fx, fidx, fpos, fog_tint)
		else:
			var flames := 3 if hp_ratio < 0.25 else (2 if hp_ratio < 0.48 else 1)
			for fi in range(flames):
				var fph := _anim_time * 7.5 + float(bid + fi * 3)
				var fx_off := (-16.0 + float(fi) * 16.0) if flames >= 3 else (-12.0 + float(fi) * 24.0)
				var fpos := world_p + Vector2(fx_off, -pivot.y * 0.42 + sin(fph) * 3.0)
				draw_circle(fpos + Vector2(sin(fph * 0.6) * 4.5, -16.0 - abs(sin(fph * 0.5)) * 10.0), 9.0, Color(0.16, 0.14, 0.13, 0.46))
				draw_circle(fpos, 6.8 + sin(fph * 1.4) * 1.8, Color(1.0, 0.40, 0.06, 0.88))
				draw_circle(fpos + Vector2(0, -3), 3.8, Color(1.0, 0.90, 0.26, 0.94))

	if not is_orig and str(b["kind"]) != "Farm" and str(b["kind"]) != "StoneWall":
		var crest := world_p + Vector2(0, fp * 9.0)
		var diamond := PackedVector2Array([
			crest + Vector2(0, -6),
			crest + Vector2(7, 0),
			crest + Vector2(0, 6),
			crest + Vector2(-7, 0),
		])
		draw_colored_polygon(diamond, team_col)
		draw_polyline(PackedVector2Array([diamond[0], diamond[1], diamond[2], diamond[3], diamond[0]]), Color(0.92, 0.80, 0.45, 0.95), 1.4)

	var bar_pos := world_p + Vector2(-26, -pivot.y + 2)
	if build_pct < 100:
		_draw_bar(bar_pos, 52.0, float(build_pct) / 100.0, Color(0.95, 0.76, 0.18))
	else:
		_draw_hp_bar(bar_pos, 52.0, hp, max_hp)
		var qlen: int = int(b.get("queue_len", 0))
		if qlen > 0:
			var tpct := float(b.get("train_percent", 0)) / 100.0
			_draw_bar(bar_pos + Vector2(0, 5), 52.0, tpct, Color(0.22, 0.72, 1.0))


func _draw_unit(u: Dictionary, player_colors: Dictionary, player_color_slots: Dictionary) -> void:
	var uid: int = int(u["id"])
	var owner_id: int = int(u["owner"])
	var ux: float = float(u["pos_x_milli"]) / 1000.0
	var uy: float = float(u["pos_y_milli"]) / 1000.0
	var world_p := tile_to_iso_elevated(ux, uy)

	var col_arr: Array = player_colors.get(owner_id, [200, 200, 200])
	var p_slot: int = int(player_color_slots.get(owner_id, owner_id % 8))
	var team_col := Color(float(col_arr[0]) / 255.0, float(col_arr[1]) / 255.0, float(col_arr[2]) / 255.0)
	var anim := str(u.get("anim_state", "Idle"))
	var facing_left: bool = bool(u.get("facing_left", false))
	var facing_dir: int = int(u.get("facing_dir", 1))
	var sprite_id := _sprite_enum_to_id(str(u["sprite"]))
	var is_ship := (sprite_id >= 117 and sprite_id <= 121) or sprite_id == 133
	var is_orig := theme_loader.is_original()
	var flip_x := -1.0 if facing_left else 1.0

	var phase := _anim_time * 9.0 + float(uid) * 1.37

	var ring_r := _unit_selection_radius(sprite_id)
	var is_selected := _selected_unit_set.has(uid)
	var u_hl := _entity_highlight_color("unit", uid)
	if is_selected or u_hl.a > 0.01 or (not _far_zoom_lod and (is_ship or not is_orig)):
		draw_set_transform(world_p + Vector2(0, 1), 0.0, Vector2(1.0, 0.5))
		if is_ship and not _far_zoom_lod:
			var wake := ring_r + 3.0 + sin(_anim_time * 4.0 + float(uid)) * 2.5
			draw_arc(Vector2.ZERO, wake, 0.0, TAU, 20, Color(0.85, 0.95, 1.0, 0.45), 1.8)
		elif not is_orig and not _far_zoom_lod:
			draw_circle(Vector2.ZERO, ring_r, Color(0, 0, 0, 0.34))
		if not is_orig and not _far_zoom_lod:
			draw_arc(Vector2.ZERO, ring_r, 0.0, TAU, 18, Color(team_col.r, team_col.g, team_col.b, 0.78), 2.2)
		if is_selected:
			var sel_r := ring_r + 2.5
			draw_arc(Vector2.ZERO, sel_r, 0.0, TAU, 26, Color(0.0, 0.0, 0.0, 0.78), 4.4)
			draw_arc(Vector2.ZERO, sel_r, 0.0, TAU, 26, Color(0.22, 0.86, 1.0, 0.98) if colorblind_mode else Color(0.25, 1.0, 0.4, 0.98), 2.6)
		if u_hl.a > 0.01:
			var h_r := ring_r + (5.5 if is_selected else 2.5)
			draw_arc(Vector2.ZERO, h_r, 0.0, TAU, 26, Color(0.0, 0.0, 0.0, 0.78), 4.4)
			draw_arc(Vector2.ZERO, h_r, 0.0, TAU, 26, u_hl, 2.8)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if anim == "Heal":
		draw_circle(world_p + Vector2(0, -24), 18.0 + sin(phase) * 4.0, Color(0.2, 0.95, 0.45, 0.25))
	elif anim == "Convert":
		draw_circle(world_p + Vector2(0, -24), 20.0 + sin(phase) * 5.0, Color(1.0, 0.85, 0.2, 0.32))

	var carry_amt := int(u.get("carry_amount", 0))
	var carrying_raw = u.get("carrying", null)
	var carrying_kind := str(carrying_raw) if carrying_raw != null else ""
	var is_carrying_visual := carry_amt > 0 and not carrying_kind.is_empty() and carrying_kind != "null" and anim != "Gather" and anim != "Build" and anim != "Attack"

	var sheet: Dictionary = {}
	if sprite_id == 100:
		var vrole := str(u.get("villager_role", "Default"))
		if is_carrying_visual and is_orig:
			sheet = theme_loader.get_villager_carry_sheet(carrying_kind, vrole)
		else:
			sheet = theme_loader.get_villager_sheet(vrole)
	else:
		sheet = theme_loader.get_unit_sheet(sprite_id, int(u.get("upgrade_tier", 0)))

	var hp_bar_y := 46.0
	if not sheet.is_empty():
		var state_idx := 0
		var fps := 2.4
		match anim:
			"Walk":
				state_idx = 1
				fps = 8.0
			"Attack", "Gather", "Build", "Heal", "Convert":
				state_idx = 2
				fps = 7.5
			_:
				state_idx = 0
				fps = 2.2
		var angles: int = int(sheet.get("angles", 1))
		var col_idx := -1
		# Sync Attack animations strictly to the unit's attack cooldown (1 throw/swing per shot,
		# then return cleanly to Idle pose during reload — fixes catapult/ballista/archer multi-fire loops!).
		var atk_cd_ms := int(u.get("attack_cooldown_ms", 0))
		if anim == "Attack" and atk_cd_ms > 0:
			var atk_elapsed := int(u.get("attack_elapsed_ms", 0))
			if not sheet["state_frames"].is_empty():
				var atk_count := int(sheet["state_frames"][2])
				var atk_dur := maxi(1, int(sheet["frame_ms"][2]))
				var clip_ms := atk_count * atk_dur
				if atk_elapsed >= clip_ms and atk_cd_ms > clip_ms:
					state_idx = 0
					col_idx = 0
				elif atk_cd_ms < clip_ms:
					col_idx = clampi(int((atk_elapsed * atk_count) / maxi(1, atk_cd_ms)), 0, atk_count - 1)
				else:
					col_idx = clampi(int(atk_elapsed / atk_dur), 0, atk_count - 1)
			else:
				var atk_cols := maxi(1, int(sheet["cols"]))
				var clip_ms := mini(atk_cd_ms, 800)
				if atk_elapsed >= clip_ms and atk_cd_ms > clip_ms:
					state_idx = 0
					col_idx = 0
				else:
					col_idx = clampi(int((atk_elapsed * atk_cols) / maxi(1, clip_ms)), 0, atk_cols - 1)
		var row_idx := state_idx
		if angles == 5:
			var mapped := _facing_to_5angle(facing_dir)
			row_idx = state_idx * 5 + mapped.x
			flip_x = float(mapped.y)
		else:
			flip_x = -1.0 if facing_left else 1.0
		if col_idx < 0:
			if sprite_id == 100 and is_carrying_visual and anim != "Walk":
				# Carry SLPs (c_wood, c_gold, c_stone, c_meat, c_berry, c_fish) only contain walking frames:
				# freeze cleanly on frame 0 whenever the worker is standing still!
				col_idx = 0
			else:
				var spd_ratio := float(u.get("walk_speed_ratio_milli", 1000)) / 1000.0
				col_idx = _clip_frame(sheet, state_idx, uid, fps, spd_ratio, anim)
		var pivot: Vector2 = sheet["pivot"]
		hp_bar_y = pivot.y
		var umod := _encode_pcol_modulate(p_slot, Color.WHITE, is_orig)
		draw_set_transform(world_p, 0.0, Vector2(flip_x, 1.0))
		_draw_sheet_frame(sheet, row_idx, col_idx, umod)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		var bob_y := 0.0
		var tilt := 0.0
		var lunge_x := 0.0
		if is_ship:
			bob_y = sin(_anim_time * 3.2 + float(uid)) * 2.5
			tilt = sin(_anim_time * 2.1 + float(uid)) * 0.04
		else:
			match anim:
				"Walk":
					bob_y = -abs(sin(phase)) * 4.5
					tilt = sin(phase) * 0.06
				"Gather", "Build":
					tilt = sin(phase * 1.4) * 0.18 * flip_x
					bob_y = -abs(sin(phase * 1.4)) * 2.0
				"Attack":
					var strike := maxf(0.0, sin(phase * 1.6))
					lunge_x = strike * 5.0 * flip_x
					tilt = strike * 0.22 * flip_x
				"Heal", "Convert":
					bob_y = -3.0 + sin(phase * 0.8) * 2.5
				_:
					bob_y = sin(phase * 0.3) * 0.8

		var entry := theme_loader.get_sprite_texture(bridge, sprite_id, col_arr)
		if not entry.is_empty():
			var pivot: Vector2 = entry["pivot"]
			var draw_size: Vector2 = entry["draw_size"]
			hp_bar_y = pivot.y
			draw_set_transform(world_p + Vector2(lunge_x, bob_y), tilt, Vector2(flip_x, 1.0))
			draw_texture_rect(entry["texture"], Rect2(-pivot, draw_size), false, Color.WHITE)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Visual carried-resource bundle for non-original themes (Original 1997 uses authentic SLP carry sheets!)
	if sprite_id == 100 and is_carrying_visual and not is_orig:
		var bundle_col := Color(0.85, 0.35, 0.25)
		match carrying_kind:
			"Wood": bundle_col = Color(0.55, 0.34, 0.16)
			"Gold": bundle_col = Color(0.98, 0.84, 0.14)
			"Stone": bundle_col = Color(0.72, 0.74, 0.78)
		var bpos := world_p + Vector2(7.0 * flip_x, -16.0)
		draw_circle(bpos, 4.5, Color(0.08, 0.06, 0.04, 0.85))
		draw_circle(bpos, 3.4, bundle_col)

	if not theme_loader.is_original():
		if anim == "Attack" and sin(phase * 1.6) > 0.72:
			draw_circle(world_p + Vector2(14.0 * flip_x, -26.0), 4.5, Color(1.0, 0.85, 0.3, 0.85))
		elif (anim == "Gather" or anim == "Build") and sin(phase * 1.4) > 0.78:
			draw_circle(world_p + Vector2(11.0 * flip_x, -20.0), 3.0, Color(0.95, 0.82, 0.52, 0.85))

	var passengers := int(u.get("passengers", 0))
	if passengers > 0:
		for pi in range(passengers):
			draw_circle(world_p + Vector2(-12.0 + float(pi) * 6.0, -hp_bar_y - 10.0), 2.5, Color(0.25, 0.95, 1.0, 0.95))

	_draw_hp_bar(world_p + Vector2(-14, -hp_bar_y - 4), 28.0, int(u["hp"]), int(u["max_hp"]))


func _draw_build_ghost() -> void:
	# Multi-tile click-to-click wall line preview with live corner/direction alignment!
	if build_ghost_kind == 10 and not wall_preview_tiles.is_empty():
		var combined_walls := _wall_tile_set.duplicate()
		for wt_p in wall_preview_tiles:
			combined_walls[wt_p] = true
		var my_age := 1
		var my_civ := "Greek"
		var local_pid := bridge.get_local_player_id() if bridge != null else 0
		for pl in snapshot.get("players", []):
			if int(pl.get("player_id", -1)) == local_pid:
				my_civ = str(pl.get("civ", "Greek"))
				var ptechs: Array = pl.get("techs", [])
				my_age = 3 if ptechs.has("FortifiedWall") else (2 if ptechs.has("MediumWall") else 1)
				break
		for wi in range(wall_preview_tiles.size()):
			var wt := wall_preview_tiles[wi]
			var w_ok := wi < wall_preview_valid.size() and wall_preview_valid[wi] != 0
			var wcol := (Color(0.18, 0.72, 1.0, 0.55) if w_ok else Color(1.0, 0.52, 0.0, 0.62)) if colorblind_mode else (Color(0.25, 1.0, 0.4, 0.55) if w_ok else Color(1.0, 0.25, 0.25, 0.55))
			var c := tile_to_iso_elevated(float(wt.x), float(wt.y))
			var poly := PackedVector2Array([
				c + Vector2(0, -HALF_H),
				c + Vector2(HALF_W, 0),
				c + Vector2(0, HALF_H),
				c + Vector2(-HALF_W, 0),
			])
			draw_colored_polygon(poly, wcol)
			var hx_neg := combined_walls.has(Vector2i(wt.x - 1, wt.y))
			var hx_pos := combined_walls.has(Vector2i(wt.x + 1, wt.y))
			var hy_neg := combined_walls.has(Vector2i(wt.x, wt.y - 1))
			var hy_pos := combined_walls.has(Vector2i(wt.x, wt.y + 1))
			var hx := hx_neg or hx_pos
			var hy := hy_neg or hy_pos
			var wvar := 1 if (hx_neg and hx_pos and not hy) else (0 if (hy_neg and hy_pos and not hx) else 2)
			var w_entry := theme_loader.get_wall_texture(bridge, my_age, [100, 180, 255], my_civ, wvar)
			if not w_entry.is_empty():
				var wpiv: Vector2 = w_entry["pivot"]
				var wsz: Vector2 = w_entry["draw_size"]
				var wtint := Color(0.6, 1.0, 0.65, 0.74) if w_ok else Color(1.0, 0.45, 0.45, 0.74)
				draw_texture_rect(w_entry["texture"], Rect2(c - wpiv, wsz), false, wtint)
			if wt == wall_anchor_tile:
				draw_polyline(PackedVector2Array([poly[0], poly[1], poly[2], poly[3], poly[0]]), Color(1.0, 0.90, 0.25, 0.98), 2.8)
		return

	var fp := build_ghost_footprint
	var col := (Color(0.18, 0.72, 1.0, 0.55) if build_ghost_valid else Color(1.0, 0.52, 0.0, 0.62)) if colorblind_mode else (Color(0.25, 1.0, 0.4, 0.55) if build_ghost_valid else Color(1.0, 0.25, 0.25, 0.55))
	for dy in range(fp):
		for dx in range(fp):
			var c := tile_to_iso_elevated(float(build_ghost_tile.x + dx), float(build_ghost_tile.y + dy))
			var poly := PackedVector2Array([
				c + Vector2(0, -HALF_H),
				c + Vector2(HALF_W, 0),
				c + Vector2(0, HALF_H),
				c + Vector2(-HALF_W, 0),
			])
			draw_colored_polygon(poly, col)

	var sprite_id := 200 + build_ghost_kind
	var my_age := 0
	var my_civ := "Greek"
	var my_col: Array = [100, 180, 255]
	var my_slot := 0
	var my_techs: Array = []
	var local_pid := bridge.get_local_player_id() if bridge != null else 0
	for pl in snapshot.get("players", []):
		if int(pl.get("player_id", -1)) == local_pid:
			my_civ = str(pl.get("civ", "Greek"))
			my_col = pl.get("color_rgb", [100, 180, 255])
			my_slot = int(pl.get("color_id", local_pid % 8))
			my_techs = pl.get("techs", [])
			match str(pl.get("age", "Stone")):
				"Tool": my_age = 1
				"Bronze": my_age = 2
				"Iron": my_age = 3
				_: my_age = 0
			break
	var entry: Dictionary
	if build_ghost_kind == 7:
		var tower_tier := 3 if my_techs.has("BallistaTower") else (2 if my_techs.has("GuardTower") else (1 if my_techs.has("SentryTower") else 0))
		entry = theme_loader.get_tower_texture(bridge, tower_tier, my_col, my_civ)
	else:
		entry = theme_loader.get_building_texture(bridge, sprite_id, my_age, my_col, my_civ)
	if not entry.is_empty():
		var pivot: Vector2 = entry["pivot"]
		var draw_size: Vector2 = entry["draw_size"]
		var center_off := float(fp - 1) * 0.5
		var center := tile_to_iso_elevated(float(build_ghost_tile.x) + center_off, float(build_ghost_tile.y) + center_off)
		var g_tint := Color(0.6, 1.0, 0.65, 0.72) if build_ghost_valid else Color(1.0, 0.45, 0.45, 0.72)
		var g_mod := _encode_pcol_modulate(my_slot, g_tint, theme_loader.is_original())
		draw_texture_rect(entry["texture"], Rect2(center - pivot, draw_size), false, g_mod)


func _draw_hp_bar(pos: Vector2, width: float, hp: int, max_hp: int) -> void:
	if max_hp <= 0 or hp >= max_hp:
		return
	var ratio := clampf(float(hp) / float(max_hp), 0.0, 1.0)
	var col := (Color(0.14, 0.66, 1.0) if ratio > 0.45 else Color(0.98, 0.48, 0.08)) if colorblind_mode else (Color(0.2, 0.92, 0.28) if ratio > 0.45 else Color(0.95, 0.25, 0.2))
	_draw_bar(pos, width, ratio, col)


func _draw_bar(pos: Vector2, width: float, ratio: float, fill_col: Color) -> void:
	draw_rect(Rect2(pos, Vector2(width, 4.0)), Color(0.08, 0.08, 0.08, 0.85), true)
	draw_rect(Rect2(pos, Vector2(width * clampf(ratio, 0.0, 1.0), 4.0)), fill_col, true)


func _visible_world_rect() -> Rect2:
	if camera == null:
		return Rect2(-683, -400, 1366, 800)
	var vp_size := get_viewport_rect().size / camera.zoom
	return Rect2(camera.position - vp_size * 0.5, vp_size)


func _sprite_enum_to_id(name_str: String) -> int:
	match name_str:
		"UnitVillager": return 100
		"UnitClubman": return 101
		"UnitAxeman": return 102
		"UnitBowman": return 103
		"UnitScout": return 104
		"UnitSwordsman": return 105
		"UnitCavalry": return 106
		"UnitSlinger": return 107
		"UnitHoplite": return 108
		"UnitPriest": return 109
		"UnitCatapult": return 110
		"UnitBallista": return 111
		"UnitCompositeBowman": return 112
		"UnitChariot": return 113
		"UnitChariotArcher": return 114
		"UnitHorseArcher": return 115
		"UnitWarElephant": return 116
		"UnitFishingBoat": return 117
		"UnitTradeBoat": return 118
		"UnitWarGalley": return 119
		"UnitTrireme": return 120
		"UnitTransportShip": return 121
		"UnitBigDaddy": return 122
		"UnitPhotonMan": return 123
		"UnitNukeTrooper": return 124
		"UnitBigMomma": return 125
		"UnitStormbilly": return 126
		"UnitPow": return 127
		"UnitSaintFrancis": return 128
		"UnitDragonBird": return 129
		"UnitLaserBear": return 130
		"UnitCamelRider": return 131
		"UnitElephantArcher": return 132
		"UnitCatapultTrireme": return 133
		"BuildingTownCenter": return 200
		"BuildingHouse": return 201
		"BuildingGranary": return 202
		"BuildingStoragePit": return 203
		"BuildingBarracks": return 204
		"BuildingArcheryRange": return 205
		"BuildingStable": return 206
		"BuildingWatchTower": return 207
		"BuildingMarket": return 208
		"BuildingFarm": return 209
		"BuildingStoneWall": return 210
		"BuildingTemple": return 211
		"BuildingAcademy": return 212
		"BuildingSiegeWorkshop": return 213
		"BuildingGovernmentCenter": return 214
		"BuildingWonder": return 215
		"BuildingDock": return 216
		"ResourceBerryBush": return 300
		"ResourceTree": return 301
		"ResourceGoldMine": return 302
		"ResourceStoneMine": return 303
		"ResourceGazelle": return 304
		"ResourceElephant": return 305
		"ResourceFish": return 306
		"ResourceFarmPlot": return 307
		"MapArtifact": return 308
		"ResourceLion": return 309
		"ResourceTreeStump": return 310
		"MapRuin": return 311
		"Rubble": return 312
		"ResourceCrocodile": return 313
		"ResourceWhale": return 314
		_: return 100
