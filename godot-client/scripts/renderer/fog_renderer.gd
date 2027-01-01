extends RefCounted

const RendererStateScript := preload("res://scripts/renderer/renderer_state.gd")

var canvas: RendererStateScript


func _init(renderer: RendererStateScript) -> void:
	canvas = renderer


## Creates a sanitized GPU ImageTexture for TILEEDGE fog/shroud atlases once (zero per-chunk CPU blits!).
## Any alpha byte in 245..254 is clamped to 244 so `_ORIG_1997_SHADER_CODE` never treats edge pixels as player colors.
func _make_safe_tileedge_tex(src: Image) -> ImageTexture:
	if src == null or src.is_empty():
		return null
	var copy := src.duplicate() as Image
	if copy.get_format() != Image.FORMAT_RGBA8:
		copy.convert(Image.FORMAT_RGBA8)
	var bytes := copy.get_data()
	var n := bytes.size()
	var modified := false
	var i := 3
	while i < n:
		var a := bytes[i]
		if a >= 245 and a <= 254:
			bytes[i] = 244
			modified = true
		i += 4
	if modified:
		copy.set_data(copy.get_width(), copy.get_height(), false, Image.FORMAT_RGBA8, bytes)
	return ImageTexture.create_from_image(copy)


func _ensure_tileedge_textures() -> void:
	if not canvas.theme_loader.is_original():
		return
	if canvas._te_shroud_tex == null:
		var te_s: Dictionary = canvas.theme_loader.get_tileedge_atlas("shroud")
		if not te_s.is_empty():
			canvas._te_shroud_tex = _make_safe_tileedge_tex(te_s.get("image", null))
	if canvas._te_fog_tex == null:
		var te_f: Dictionary = canvas.theme_loader.get_tileedge_atlas("fog")
		if not te_f.is_empty():
			canvas._te_fog_tex = _make_safe_tileedge_tex(te_f.get("image", null))


## Appends an exact isometric tile quad (2 GPU triangles, exact 17-slope crease diagonal) to vertex/color arrays.
static func _push_fog_quad(
	verts: PackedVector2Array,
	cols: PackedColorArray,
	pN: Vector2, pE: Vector2, pS: Vector2, pW: Vector2,
	col: Color,
	pad: float,
	split_we: bool,
) -> void:
	var qN := Vector2(pN.x, pN.y - pad)
	var qE := Vector2(pE.x + pad, pE.y)
	var qS := Vector2(pS.x, pS.y + pad)
	var qW := Vector2(pW.x - pad, pW.y)
	if split_we:
		verts.append(qN); verts.append(qE); verts.append(qW)
		verts.append(qW); verts.append(qE); verts.append(qS)
	else:
		verts.append(qN); verts.append(qE); verts.append(qS)
		verts.append(qN); verts.append(qS); verts.append(qW)
	for _k in range(6):
		cols.append(col)


## Builds the exact 256 -> 0..46 TILEEDGE.DAT neighbor-mask reduction table (docs/cd/darstellung.md §4.2).
func _ensure_tileedge_rank() -> void:
	if canvas._tileedge_rank.size() == 256:
		return
	canvas._tileedge_rank.resize(256)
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
		canvas._tileedge_rank[m] = int(valid_idx.get(r, 0))


## Computes the exact TILEEDGE.DAT 8-neighbor bitmask (verified pixel-for-pixel from INTERFAC.DRS #50800)
## of neighbors whose fog value is strictly less than `threshold` (e.g. `1` for shroud, `2` for explored).
func _fog_edge_mask(tx: int, ty: int, threshold: int) -> int:
	var m := 0
	if canvas._fog_at(tx - 1, ty) < threshold: m |= 128     # NW edge
	if canvas._fog_at(tx, ty - 1) < threshold: m |= 64      # NE edge
	if canvas._fog_at(tx + 1, ty) < threshold: m |= 32      # SE edge
	if canvas._fog_at(tx, ty + 1) < threshold: m |= 16      # SW edge
	if canvas._fog_at(tx - 1, ty - 1) < threshold: m |= 8   # N tip
	if canvas._fog_at(tx + 1, ty - 1) < threshold: m |= 4   # E tip
	if canvas._fog_at(tx + 1, ty + 1) < threshold: m |= 2   # S tip
	if canvas._fog_at(tx - 1, ty + 1) < threshold: m |= 1   # W tip
	return m


func _get_or_update_fog_chunk(cx: int, cy: int) -> Dictionary:
	var key := Vector2i(cx, cy)
	var b := canvas._chunk_bounds(cx, cy)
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
	if canvas.fog_grid.is_empty():
		vis_cnt = total
	else:
		for ly in range(ch):
			var row_off := (y0 + ly) * canvas.map_width + x0
			for lx in range(cw):
				var fv: int = canvas.fog_grid[row_off + lx]
				h = ((h * 31) + fv) & 0x7FFFFFFF
				if fv == 2:
					vis_cnt += 1
				elif fv == 0:
					unexp_cnt += 1
		# Hash 1-tile outer perimeter so adjacent chunk fog/shroud transitions trigger clean TILEEDGE updates
		for bx in range(x0 - 1, x0 + cw + 1):
			var ft := canvas._fog_at(bx, y0 - 1)
			var fb := canvas._fog_at(bx, y0 + ch)
			h = ((h * 31) + ft) & 0x7FFFFFFF
			h = ((h * 31) + fb) & 0x7FFFFFFF
			if ft < 2 or fb < 2:
				border_has_darker = true
		for by in range(y0, y0 + ch):
			var fl := canvas._fog_at(x0 - 1, by)
			var fr := canvas._fog_at(x0 + cw, by)
			h = ((h * 31) + fl) & 0x7FFFFFFF
			h = ((h * 31) + fr) & 0x7FFFFFFF
			if fl < 2 or fr < 2:
				border_has_darker = true

	var existing: Dictionary = canvas._fog_chunks.get(key, {})
	if not existing.is_empty() and int(existing["hash"]) == h:
		return existing

	if vis_cnt == total and not border_has_darker:
		var clear_entry := {"hash": h, "mode": "clear"}
		canvas._fog_chunks[key] = clear_entry
		return clear_entry

	var origin: Vector2i = b["origin"]
	if unexp_cnt == total:
		# Tight convex hull for the chunk's actual corner elevation range (never extrude flat chunks by MAX_ELEV_LEVEL!).
		var min_elev := 999.0
		var max_elev := 0.0
		if not canvas.map_elevation.is_empty():
			for vy in range(y0, y0 + ch + 1):
				for vx in range(x0, x0 + cw + 1):
					var ce := canvas.corner_elev(vx, vy)
					if ce < min_elev:
						min_elev = ce
					if ce > max_elev:
						max_elev = ce
		if min_elev > max_elev:
			min_elev = 0.0
		var top_lift := max_elev * canvas.ELEV_STEP + 2.0
		var bot_lift := min_elev * canvas.ELEV_STEP
		var p_top := canvas.tile_to_iso(float(x0), float(y0)) + Vector2(0.0, -canvas.HALF_H - top_lift)
		var p_bot := canvas.tile_to_iso(float(x0 + cw - 1), float(y0 + ch - 1)) + Vector2(0.0, canvas.HALF_H + 2.0 - bot_lift)
		var poly: PackedVector2Array
		if max_elev - min_elev <= 0.01:
			var p_right := canvas.tile_to_iso(float(x0 + cw - 1), float(y0)) + Vector2(canvas.HALF_W + 2.0, -bot_lift)
			var p_left := canvas.tile_to_iso(float(x0), float(y0 + ch - 1)) + Vector2(-canvas.HALF_W - 2.0, -bot_lift)
			poly = PackedVector2Array([p_top, p_right, p_bot, p_left])
		else:
			var p_right_top := canvas.tile_to_iso(float(x0 + cw - 1), float(y0)) + Vector2(canvas.HALF_W + 2.0, -top_lift)
			var p_right_bot := canvas.tile_to_iso(float(x0 + cw - 1), float(y0)) + Vector2(canvas.HALF_W + 2.0, 2.0 - bot_lift)
			var p_left_bot := canvas.tile_to_iso(float(x0), float(y0 + ch - 1)) + Vector2(-canvas.HALF_W - 2.0, 2.0 - bot_lift)
			var p_left_top := canvas.tile_to_iso(float(x0), float(y0 + ch - 1)) + Vector2(-canvas.HALF_W - 2.0, -top_lift)
			poly = PackedVector2Array([p_top, p_right_top, p_right_bot, p_bot, p_left_bot, p_left_top])
		var solid_entry := {
			"hash": h,
			"mode": "solid",
			"poly": poly,
		}
		canvas._fog_chunks[key] = solid_entry
		return solid_entry

	_ensure_tileedge_rank()
	_ensure_tileedge_textures()
	var is_orig := canvas.theme_loader.is_original()
	var fast_slopes := canvas.video_fast_slopes
	var use_tileedge := is_orig and not fast_slopes and (canvas._te_shroud_tex != null or canvas._te_fog_tex != null)
	var te_shroud_dict: Dictionary = canvas.theme_loader.get_tileedge_atlas("shroud") if use_tileedge else {}
	var te_cw: int = int(te_shroud_dict.get("cell_w", 65))
	var te_ch: int = int(te_shroud_dict.get("cell_h", 33))

	var shroud_col := Color(0.02, 0.03, 0.05, 1.0)
	var exp_col := Color(0.05, 0.08, 0.14, 0.46)
	var verts := PackedVector2Array()
	var cols := PackedColorArray()
	var edges: Array = []
	var deferred_shroud: Array[Vector2i] = []

	# Pass 1: Explored tiles (fv == 1) as exact GPU triangles + 47-mask TILEEDGE border rects
	for ly in range(ch):
		var ty := y0 + ly
		var row_off := ty * canvas.map_width + x0
		for lx in range(cw):
			var fv: int = canvas.fog_grid[row_off + lx]
			if fv == 0:
				deferred_shroud.append(Vector2i(lx, ly))
				continue
			var tx := x0 + lx
			var tid := canvas.tile_type_at(tx, ty)
			var is_water := (tid == 3 or tid == 5)
			var hN := 0.0 if is_water else canvas.corner_elev(tx, ty)
			var hE := 0.0 if is_water else canvas.corner_elev(tx + 1, ty)
			var hS := 0.0 if is_water else canvas.corner_elev(tx + 1, ty + 1)
			var hW := 0.0 if is_water else canvas.corner_elev(tx, ty + 1)
			var is_sloped := (not fast_slopes) and (absf(hN - hE) > 0.01 or absf(hN - hS) > 0.01 or absf(hN - hW) > 0.01)
			var cx_w := float((tx - ty) * int(canvas.HALF_W))
			var base_y := float((tx + ty) * int(canvas.HALF_H))
			if fv == 1:
				if is_sloped:
					var pN := Vector2(cx_w, base_y - 16.0 - hN * canvas.ELEV_STEP)
					var pE := Vector2(cx_w + 32.0, base_y - hE * canvas.ELEV_STEP)
					var pS := Vector2(cx_w, base_y + 16.0 - hS * canvas.ELEV_STEP)
					var pW := Vector2(cx_w - 32.0, base_y - hW * canvas.ELEV_STEP)
					_push_fog_quad(verts, cols, pN, pE, pS, pW, exp_col, 0.0, absf(hN - hS) > absf(hW - hE))
				else:
					var cy_w := base_y - hN * canvas.ELEV_STEP
					var pN := Vector2(cx_w, cy_w - 16.0)
					var pE := Vector2(cx_w + 32.0, cy_w)
					var pS := Vector2(cx_w, cy_w + 16.0)
					var pW := Vector2(cx_w - 32.0, cy_w)
					_push_fog_quad(verts, cols, pN, pE, pS, pW, exp_col, 0.0, false)
					if use_tileedge and canvas._te_shroud_tex != null:
						var sm := _fog_edge_mask(tx, ty, 1)
						if sm != 0:
							var spair := int(canvas._tileedge_rank[sm])
							edges.append([true, Rect2(cx_w - 32.0, cy_w - 16.0, float(te_cw), float(te_ch)), Rect2(float(spair * te_cw), 0.0, float(te_cw), float(te_ch))])
			elif not is_sloped and use_tileedge:
				var cy_w := base_y - hN * canvas.ELEV_STEP
				if canvas._te_fog_tex != null:
					var fm := _fog_edge_mask(tx, ty, 2)
					if fm != 0:
						var fpair := int(canvas._tileedge_rank[fm])
						edges.append([false, Rect2(cx_w - 32.0, cy_w - 16.0, float(te_cw), float(te_ch)), Rect2(float(fpair * te_cw), 0.0, float(te_cw), float(te_ch))])
				if canvas._te_shroud_tex != null:
					var sm2 := _fog_edge_mask(tx, ty, 1)
					if sm2 != 0:
						var spair2 := int(canvas._tileedge_rank[sm2])
						edges.append([true, Rect2(cx_w - 32.0, cy_w - 16.0, float(te_cw), float(te_ch)), Rect2(float(spair2 * te_cw), 0.0, float(te_cw), float(te_ch))])

	# Pass 2: Unexplored solid black shroud (fv == 0) appended on top so black shroud cleanly seals edges!
	for dpos in deferred_shroud:
		var tx := x0 + dpos.x
		var ty := y0 + dpos.y
		var tid := canvas.tile_type_at(tx, ty)
		var is_water := (tid == 3 or tid == 5)
		var hN := 0.0 if is_water else canvas.corner_elev(tx, ty)
		var hE := 0.0 if is_water else canvas.corner_elev(tx + 1, ty)
		var hS := 0.0 if is_water else canvas.corner_elev(tx + 1, ty + 1)
		var hW := 0.0 if is_water else canvas.corner_elev(tx, ty + 1)
		var is_sloped := (not fast_slopes) and (absf(hN - hE) > 0.01 or absf(hN - hS) > 0.01 or absf(hN - hW) > 0.01)
		var cx_w := float((tx - ty) * int(canvas.HALF_W))
		var base_y := float((tx + ty) * int(canvas.HALF_H))
		if is_sloped:
			var pN := Vector2(cx_w, base_y - 16.0 - hN * canvas.ELEV_STEP)
			var pE := Vector2(cx_w + 32.0, base_y - hE * canvas.ELEV_STEP)
			var pS := Vector2(cx_w, base_y + 16.0 - hS * canvas.ELEV_STEP)
			var pW := Vector2(cx_w - 32.0, base_y - hW * canvas.ELEV_STEP)
			_push_fog_quad(verts, cols, pN, pE, pS, pW, shroud_col, 0.85, absf(hN - hS) > absf(hW - hE))
		else:
			var cy_w := base_y - hN * canvas.ELEV_STEP
			var pN := Vector2(cx_w, cy_w - 16.0)
			var pE := Vector2(cx_w + 32.0, cy_w)
			var pS := Vector2(cx_w, cy_w + 16.0)
			var pW := Vector2(cx_w - 32.0, cy_w)
			_push_fog_quad(verts, cols, pN, pE, pS, pW, shroud_col, 0.85, false)

	var mesh: ArrayMesh = null
	if not verts.is_empty():
		mesh = ArrayMesh.new()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_COLOR] = cols
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var mixed_entry := {
		"hash": h,
		"mode": "mesh",
		"mesh": mesh,
		"edges": edges,
	}
	canvas._fog_chunks[key] = mixed_entry
	return mixed_entry
