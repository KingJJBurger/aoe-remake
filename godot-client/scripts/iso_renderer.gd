class_name IsoRenderer
extends "res://scripts/renderer/renderer_state.gd"

## High-Performance Chunked Isometric Renderer (Original AoE 1997 / 0 A.D. / Enhanced HQ / Pixel):
## - 16x16 GPU-baked Terrain Chunks with authentic 1997 TERRAIN.DRS 3x3 variations & BORDER.DRS curved transitions
## - Dirty-checked 16x16 Fog-of-War Chunks (0 draw calls on revealed chunks, 0 per-tile _draw() loops!)
## - True 3D Hills (ELEV_STEP vertical offset + earthen cliff skirts + directional lighting + hill clicking)
## - Full 8-Direction 5-Angle Genie SLP Facing, 7 Contextual Villager Roles, Animated Wildlife + HP Bars
## - Frustum-culled Y-sorted Entities, Age-evolving Buildings, Corpses, Fire/Smoke VFX, Spears/Lasers/Nukes!

const TerrainChunksScript := preload("res://scripts/renderer/terrain_chunks.gd")
const FogRendererScript := preload("res://scripts/renderer/fog_renderer.gd")
const EntityRendererScript := preload("res://scripts/renderer/entity_renderer.gd")
const VfxRendererScript := preload("res://scripts/renderer/vfx_renderer.gd")

var terrain := TerrainChunksScript.new(self)
var fog_pass := FogRendererScript.new(self)
var entities := EntityRendererScript.new(self)
var effects := VfxRendererScript.new(self)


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
	// plus subtle coastal shoreline surf shimmer (B < 0.5) on BORDER.DRS 20000
	if (v_mod.g >= 1.5) {
		if (tex.a < 0.5) {
			discard;
		}
		if (tex.b < 0.5) {
			float phase = tex.r * 6.2831853 - TIME * 2.4;
			float wave = 0.5 + 0.5 * sin(phase);
			float crest = pow(wave, 2.2) * tex.g;
			vec3 surf_col = mix(vec3(0.32, 0.56, 0.84), vec3(0.84, 0.93, 0.99), tex.g);
			COLOR = vec4(surf_col * v_mod.r, clamp(crest * 0.36, 0.0, 0.40) * v_mod.a);
		} else {
			int idx = clamp(int(round(tex.r * 8.0)) - 1, 0, 6);
			int phase = (idx + int(floor(TIME * 5.0))) % 7;
			vec3 wcol = vec3(0.09, 0.19, 0.48);
			if (tex.g > 0.75) {
				if (phase == 0) wcol = vec3(0.16, 0.34, 0.64);
				else if (phase == 1) wcol = vec3(0.24, 0.48, 0.76);
				else if (phase == 2) wcol = vec3(0.42, 0.68, 0.88);
				else if (phase == 3) wcol = vec3(0.68, 0.86, 0.96);
				else if (phase == 4) wcol = vec3(0.42, 0.68, 0.88);
				else if (phase == 5) wcol = vec3(0.24, 0.48, 0.76);
				else wcol = vec3(0.16, 0.34, 0.64);
			} else if (tex.g > 0.25) {
				if (phase == 0) wcol = vec3(0.03, 0.08, 0.36);
				else if (phase == 1) wcol = vec3(0.08, 0.18, 0.50);
				else if (phase == 2) wcol = vec3(0.18, 0.35, 0.68);
				else if (phase == 3) wcol = vec3(0.38, 0.58, 0.86);
				else if (phase == 4) wcol = vec3(0.18, 0.35, 0.68);
				else if (phase == 5) wcol = vec3(0.08, 0.18, 0.50);
				else wcol = vec3(0.03, 0.08, 0.36);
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
		}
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


var _resource_masks: Dictionary = {}


func invalidate_chunks() -> void:
	_resource_masks.clear()
	_terrain_chunks.clear()
	_fog_chunks.clear()
	_te_shroud_tex = null
	_te_fog_tex = null
	_static_res_by_chunk.clear()
	_stumps_by_chunk.clear()
	_decor_ground_by_chunk.clear()
	_decor_tall_by_chunk.clear()
	_last_decor_count = -1
	_static_res_id_to_chunk.clear()
	_dynamic_resources.clear()
	_last_res_sig = -1
	_static_res_dirty = true
	perf_chunks_cached = 0
	queue_redraw()


func _process(delta: float) -> void:
	if not sim_paused:
		_anim_time += delta
		var cur_tick := int(snapshot.get("tick", 0))
		if _interp_turn_start_us > 0:
			var elapsed_us := Time.get_ticks_usec() - _interp_turn_start_us
			_interp_alpha = clampf(float(elapsed_us) / maxf(_interp_turn_dt_s * 1_000_000.0, 1000.0), 0.0, 1.0)
			# Smooth continuous simulation animation clock (bounded to avoid drifting ahead on stalls)
			var ticks_per_sec := 2.0 / maxf(_interp_turn_dt_s, 0.020)
			var max_ms := float(cur_tick) * 50.0 + 120.0
			var min_ms := float(cur_tick) * 50.0
			_sim_anim_time_ms = clampf(_sim_anim_time_ms + delta * ticks_per_sec * 50.0, min_ms, max_ms)
		else:
			_interp_alpha = 1.0
			_sim_anim_time_ms = float(cur_tick) * 50.0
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


func _interp_entity_pos(prev_map: Dictionary, cur_map: Dictionary, entity_id: int, fallback: Vector2) -> Vector2:
	if _interp_alpha < 0.999 and prev_map.has(entity_id) and cur_map.has(entity_id):
		var p0: Vector2 = prev_map[entity_id]
		var p1: Vector2 = cur_map[entity_id]
		if p0.distance_squared_to(p1) <= 16.0:
			return p0.lerp(p1, _interp_alpha)
	return fallback


func interp_unit_pos(uid: int, fallback: Vector2) -> Vector2:
	return _interp_entity_pos(_interp_prev_units, _interp_cur_units, uid, fallback)


func interp_wildlife_pos(rid: int, fallback: Vector2) -> Vector2:
	return _interp_entity_pos(_interp_prev_wildlife, _interp_cur_wildlife, rid, fallback)


func interp_artifact_pos(aid: int, fallback: Vector2) -> Vector2:
	return _interp_entity_pos(_interp_prev_artifacts, _interp_cur_artifacts, aid, fallback)


func interp_proj_pos(pid: int, fallback: Vector2) -> Vector2:
	return _interp_entity_pos(_interp_prev_projs, _interp_cur_projs, pid, fallback)


func set_map_data(w: int, h: int, tiles: PackedByteArray, elevation: PackedByteArray = PackedByteArray()) -> void:
	map_width = w
	map_height = h
	map_tiles = tiles
	map_elevation = elevation
	fog_grid = PackedByteArray()
	snapshot = {}
	_interp_prev_units.clear()
	_interp_cur_units.clear()
	_interp_prev_wildlife.clear()
	_interp_cur_wildlife.clear()
	_interp_prev_artifacts.clear()
	_interp_cur_artifacts.clear()
	_interp_prev_projs.clear()
	_interp_cur_projs.clear()
	_interp_turn_start_us = 0
	_interp_alpha = 1.0
	_sim_anim_time_ms = 0.0
	_unit_anim_state_prev.clear()
	_unit_anim_start_ms.clear()
	_unit_walk_phase_ms.clear()
	_unit_walk_last_ms.clear()
	invalidate_chunks()


func update_state(new_snapshot: Dictionary, new_fog: PackedByteArray) -> void:
	var old_tick := int(snapshot.get("tick", -1))
	var new_tick := int(new_snapshot.get("tick", -1))
	_previous_tick = old_tick
	snapshot = new_snapshot
	if new_fog.size() == map_width * map_height:
		fog_grid = new_fog
	else:
		fog_grid = PackedByteArray()
	if new_tick != old_tick:
		var now_us := Time.get_ticks_usec()
		if _interp_turn_start_us > 0 and new_tick > old_tick and (new_tick - old_tick) <= 8:
			var measured_dt := float(now_us - _interp_turn_start_us) / 1_000_000.0
			if measured_dt >= 0.015 and measured_dt <= 0.35:
				_interp_turn_dt_s = lerpf(_interp_turn_dt_s, measured_dt, 0.35)
		_interp_turn_start_us = now_us
		_interp_alpha = 0.0 if old_tick >= 0 and new_tick > old_tick and (new_tick - old_tick) <= 8 else 1.0
		var tick_ms := float(maxi(new_tick, 0)) * 50.0
		if old_tick < 0 or new_tick < old_tick or absf(_sim_anim_time_ms - tick_ms) > 250.0:
			_sim_anim_time_ms = tick_ms

		_interp_prev_units = _interp_cur_units
		_interp_cur_units = {}
		for u in new_snapshot.get("units", []):
			_interp_cur_units[int(u["id"])] = Vector2(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)

		_interp_prev_wildlife = _interp_cur_wildlife
		_interp_cur_wildlife = {}
		for r in new_snapshot.get("resources", []):
			if bool(r.get("is_huntable", false)):
				_interp_cur_wildlife[int(r["id"])] = Vector2(
					float(r.get("pos_x_milli", int(r["tile"]["x"]) * 1000 + 500)) / 1000.0,
					float(r.get("pos_y_milli", int(r["tile"]["y"]) * 1000 + 500)) / 1000.0
				)

		_interp_prev_artifacts = _interp_cur_artifacts
		_interp_cur_artifacts = {}
		for a in new_snapshot.get("artifacts", []):
			_interp_cur_artifacts[int(a["id"])] = Vector2(
				float(a.get("pos_x_milli", int(a["tile"]["x"]) * 1000 + 500)) / 1000.0,
				float(a.get("pos_y_milli", int(a["tile"]["y"]) * 1000 + 500)) / 1000.0
			)

		_interp_prev_projs = _interp_cur_projs
		_interp_cur_projs = {}
		for pr in new_snapshot.get("projectiles", []):
			_interp_cur_projs[int(pr["id"])] = Vector2(float(pr["pos_x_milli"]) / 1000.0, float(pr["pos_y_milli"]) / 1000.0)
	_sync_resource_spatial_cache()


func _make_static_res_item(r: Dictionary, is_orig: bool) -> Dictionary:
	if bool(r.get("is_huntable", false)):
		return {}
	var rspr := str(r.get("sprite", ""))
	if rspr == "ResourceFarmPlot" or rspr == "ResourceWhale" or rspr == "ResourceFish":
		return {}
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
		elif sprite_id == 302:
			var gold_stems := [
				"resource_gold_mine", "resource_gold_mine_1", "resource_gold_mine_2",
				"resource_gold_mine_3", "resource_gold_mine_4", "resource_gold_mine_5",
				"resource_gold_mine_6",
			]
			var gidx := posmod(rid * 31 + tx_i * 17 + ty_i * 13, gold_stems.size())
			entry = theme_loader.get_named_original_sprite(gold_stems[gidx], 302)
		elif sprite_id == 303:
			var stone_stems := [
				"resource_stone_mine", "resource_stone_mine_1", "resource_stone_mine_2",
				"resource_stone_mine_3", "resource_stone_mine_4", "resource_stone_mine_5",
				"resource_stone_mine_6",
			]
			var sidx := posmod(rid * 31 + tx_i * 17 + ty_i * 13, stone_stems.size())
			entry = theme_loader.get_named_original_sprite(stone_stems[sidx], 303)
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
		return {}
	var pivot: Vector2 = entry["pivot"]
	var draw_size: Vector2 = entry["draw_size"]
	return {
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


func _remove_static_res_id(rid: int) -> void:
	if not _static_res_id_to_chunk.has(rid):
		return
	var ckey: Vector2i = _static_res_id_to_chunk[rid]
	_static_res_id_to_chunk.erase(rid)
	for bucket_map in [_static_res_by_chunk, _stumps_by_chunk]:
		if not bucket_map.has(ckey):
			continue
		var arr: Array = bucket_map[ckey]
		for i in range(arr.size() - 1, -1, -1):
			if int(arr[i]["id"]) == rid:
				arr.remove_at(i)
				break


func _insert_static_res_item(item: Dictionary) -> void:
	var rid: int = int(item["id"])
	var ckey := Vector2i(int(item["tx"]) / CHUNK_SIZE, int(item["ty"]) / CHUNK_SIZE)
	_static_res_id_to_chunk[rid] = ckey
	if int(item["sprite_id"]) == 310:
		var arr_s: Array = _stumps_by_chunk.get(ckey, [])
		arr_s.append(item)
		_stumps_by_chunk[ckey] = arr_s
	else:
		var arr_r: Array = _static_res_by_chunk.get(ckey, [])
		arr_r.append(item)
		_static_res_by_chunk[ckey] = arr_r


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
		var delta_raw = snapshot.get("static_res_delta", null)
		if not _static_res_dirty and delta_raw is Dictionary and not bool(delta_raw.get("full", true)) and not _static_res_id_to_chunk.is_empty():
			# Fast O(changed) incremental patch: avoids rebuilding 3,000+ resources when a single tree falls!
			var is_orig_d := theme_loader.is_original()
			for rem_id in delta_raw.get("removed", []):
				_remove_static_res_id(int(rem_id))
			for ur in delta_raw.get("upserted", []):
				var ur_id := int(ur["id"])
				_remove_static_res_id(ur_id)
				var uitem := _make_static_res_item(ur, is_orig_d)
				if not uitem.is_empty():
					_insert_static_res_item(uitem)
			if delta_raw.has("decorations"):
				_rebuild_decor_spatial_cache(true)
			_last_res_sig = sig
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
	_decor_ground_by_chunk.clear()
	_decor_tall_by_chunk.clear()
	_last_decor_count = -1
	_static_res_id_to_chunk.clear()
	var is_orig := theme_loader.is_original()
	for r in static_arr:
		var item := _make_static_res_item(r, is_orig)
		if not item.is_empty():
			_insert_static_res_item(item)
	_rebuild_decor_spatial_cache(true)


func _rebuild_decor_spatial_cache(force: bool = false) -> void:
	if theme_loader == null or not theme_loader.is_original():
		_decor_ground_by_chunk.clear()
		_decor_tall_by_chunk.clear()
		_last_decor_count = -1
		return
	var decor_arr: Array = snapshot.get("decorations", [])
	if not force and decor_arr.size() == _last_decor_count:
		return
	_last_decor_count = decor_arr.size()
	_decor_ground_by_chunk.clear()
	_decor_tall_by_chunk.clear()
	for d in decor_arr:
		if not (d is Array) or d.size() < 3:
			continue
		var tx_i := int(d[0])
		var ty_i := int(d[1])
		var stem := str(d[2])
		var is_tall := bool(d[3]) if d.size() >= 4 else false
		var entry := theme_loader.get_named_original_sprite(stem, 0)
		if entry.is_empty() or entry.get("texture") == null:
			continue
		var world_p := tile_to_iso_elevated(float(tx_i) + 0.5, float(ty_i) + 0.5)
		var pivot: Vector2 = entry["pivot"]
		var draw_size: Vector2 = entry["draw_size"]
		var item := {
			"tx": tx_i,
			"ty": ty_i,
			"world_p": world_p,
			"depth": float(tx_i + ty_i) + 0.5,
			"tex": entry["texture"],
			"rect": Rect2(world_p - pivot, draw_size),
		}
		var ckey := Vector2i(tx_i / CHUNK_SIZE, ty_i / CHUNK_SIZE)
		if is_tall:
			var arr_t: Array = _decor_tall_by_chunk.get(ckey, [])
			arr_t.append(item)
			_decor_tall_by_chunk[ckey] = arr_t
		else:
			var arr_g: Array = _decor_ground_by_chunk.get(ckey, [])
			arr_g.append(item)
			_decor_ground_by_chunk[ckey] = arr_g


# The canopy may project over a different tile. Cache one alpha mask per
# texture, and test the same scaled rectangle as the entity renderer.
func _resource_pixel_hit(item: Dictionary, point: Vector2) -> bool:
	var rect: Rect2 = item.rect
	if rect.size.x <= 0.0 or rect.size.y <= 0.0 or not rect.has_point(point):
		return false
	var tex: Texture2D = item.tex
	var mask: BitMap = _resource_masks.get(tex)
	if mask == null:
		var image := tex.get_image()
		if image == null or image.is_empty():
			return false
		mask = BitMap.new()
		mask.create_from_image_alpha(image, 0.5)
		_resource_masks[tex] = mask
	var mask_size := mask.get_size()
	if mask_size.x <= 0 or mask_size.y <= 0:
		return false
	var uv := (point - rect.position) / rect.size
	var pixel := Vector2i(
		clampi(int(uv.x * float(mask_size.x)), 0, mask_size.x - 1),
		clampi(int(uv.y * float(mask_size.y)), 0, mask_size.y - 1),
	)
	return mask.get_bitv(pixel)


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
	var front: Dictionary = {}
	var over_shroud := _fog_at(t.x, t.y) == 0
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var ckey := Vector2i(cx + dx, cy + dy)
			for sr in _static_res_by_chunk.get(ckey, []):
				var visibility := _fog_at(int(sr["tx"]), int(sr["ty"]))
				if visibility == 0:
					continue
				if visibility == 2 and _resource_pixel_hit(sr, world_pos):
					if front.is_empty() or sr.depth >= front.depth:
						front = sr
				if over_shroud:
					continue
				var wp: Vector2 = sr["world_p"]
				var d := wp.distance_to(world_pos)
				if d < best_d or (int(sr["tx"]) == t.x and int(sr["ty"]) == t.y and best.is_empty()):
					best_d = d
					best = sr
			if not over_shroud and best.is_empty():
				for st in _stumps_by_chunk.get(ckey, []):
					if _fog_at(int(st["tx"]), int(st["ty"])) == 0:
						continue
					if int(st["tx"]) == t.x and int(st["ty"]) == t.y:
						best = st
	return best if front.is_empty() else front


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

	var visible_chunks := terrain.draw_terrain(min_x, max_x, min_y, max_y, vis_rect, is_orig)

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

	entities.draw_entities(min_x, max_x, min_y, max_y, vis_rect_ent, visible_chunks, is_orig, player_colors, player_color_slots, player_civs)

	effects.draw_effects(min_x, max_x, min_y, max_y, is_orig, player_colors)

	perf_draw_ms = float(Time.get_ticks_usec() - t_start_us) / 1000.0


func _visible_world_rect() -> Rect2:
	if camera == null:
		return Rect2(-683, -400, 1366, 800)
	var vp_size := get_viewport_rect().size / camera.zoom
	return Rect2(camera.position - vp_size * 0.5, vp_size)


func _clip_frame(sheet: Dictionary, state: int, uid: int, fallback_fps: float, speed_ratio: float = 1.0, anim_key: String = "") -> int:
	return entities._clip_frame(sheet, state, uid, fallback_fps, speed_ratio, anim_key)
