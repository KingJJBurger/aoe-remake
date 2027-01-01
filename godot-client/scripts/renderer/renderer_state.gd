extends Node2D

## Map geometry, shared drawing primitives and frame state for the renderer passes.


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
	6: "deep_water",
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
var perf_fog_ms: float = 0.0
var perf_chunks_drawn: int = 0
var perf_chunks_cached: int = 0
var perf_chunks_baked_last: int = 0
var perf_entities_drawn: int = 0

var _anim_time: float = 0.0
var _sim_anim_time_ms: float = 0.0
var sim_paused: bool = false
var _previous_tick := -1

# Client-side smooth render interpolation between discrete simulation turns
var _interp_prev_units: Dictionary = {}
var _interp_cur_units: Dictionary = {}
var _interp_prev_wildlife: Dictionary = {}
var _interp_cur_wildlife: Dictionary = {}
var _interp_prev_artifacts: Dictionary = {}
var _interp_cur_artifacts: Dictionary = {}
var _interp_prev_projs: Dictionary = {}
var _interp_cur_projs: Dictionary = {}
var _interp_turn_start_us: int = 0
var _interp_turn_dt_s: float = 0.067
var _interp_alpha: float = 1.0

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
var _fog_chunks: Dictionary = {}      # Vector2i -> {hash, mode, mesh, edges, poly}
var _fog_shroud_img: Image = null
var _fog_explored_img: Image = null
var _te_shroud_tex: ImageTexture = null
var _te_fog_tex: ImageTexture = null
var _frame_counter: int = 0
var _orig_shader_mat: ShaderMaterial = null
var _palette_lut_tex: ImageTexture = null
var _static_res_by_chunk: Dictionary = {}   # Vector2i -> Array[Dictionary] (pre-resolved static trees/gold/stone/berries)
var _stumps_by_chunk: Dictionary = {}       # Vector2i -> Array[Dictionary] (pre-resolved tree stumps)
var _decor_ground_by_chunk: Dictionary = {} # Vector2i -> Array[Dictionary] (Original 1997 ground decals/bushes/bones)
var _decor_tall_by_chunk: Dictionary = {}   # Vector2i -> Array[Dictionary] (Original 1997 Y-sorted cacti/dead trees)
var _last_decor_count: int = -1
var _static_res_id_to_chunk: Dictionary = {} # int -> Vector2i (O(1) incremental removal/update)
var _dynamic_resources: Array[Dictionary] = []  # huntables, whales, bobbing fish
var _last_res_sig: int = -1
var _static_res_dirty: bool = true
var _selected_unit_set: Dictionary = {}     # int -> true (O(1) lookup per unit in _draw)
var _far_zoom_lod: bool = false             # true when camera.zoom.x < 0.45 (skips sub-pixel micro-decorations)
var _unit_anim_state_prev: Dictionary = {}  # uid -> last anim state string (for clean action-start frame 0)
var _unit_anim_start_ms: Dictionary = {}    # uid -> _sim_anim_time_ms when unit entered current action state
var _unit_walk_phase_ms: Dictionary = {}    # uid -> accumulated speed-scaled walk animation ms
var _unit_walk_last_ms: Dictionary = {}     # uid -> last _sim_anim_time_ms processed for walk phase


static func _encode_pcol_modulate(p_slot: int, tint: Color, is_orig: bool) -> Color:
	if not is_orig:
		return tint
	var slot := clampi(p_slot, 0, 7)
	return Color(tint.r + float(slot + 1) * 2.0, tint.g, tint.b, tint.a)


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


func fog_at(tx: int, ty: int) -> int:
	return _fog_at(tx, ty)


func _fog_at(tx: int, ty: int) -> int:
	if fog_grid.is_empty() or tx < 0 or ty < 0 or tx >= map_width or ty >= map_height:
		return 2
	var idx := ty * map_width + tx
	if idx < 0 or idx >= fog_grid.size():
		return 2
	return fog_grid[idx]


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


var _tileedge_rank: PackedByteArray = PackedByteArray()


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
