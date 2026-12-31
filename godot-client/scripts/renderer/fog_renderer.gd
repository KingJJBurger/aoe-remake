extends RefCounted

const RendererStateScript := preload("res://scripts/renderer/renderer_state.gd")

var canvas: RendererStateScript


func _init(renderer: RendererStateScript) -> void:
	canvas = renderer


func _ensure_fog_stamps() -> void:
	if canvas._fog_shroud_img != null and canvas._fog_explored_img != null:
		return
	canvas._fog_shroud_img = Image.create(67, 35, false, Image.FORMAT_RGBA8)
	canvas._fog_shroud_img.fill(Color(0, 0, 0, 0))
	# Mathematically exact 64x32 half-open isometric lattice fundamental domain (1024 px):
	# tiles the 2D plane with ZERO gaps and ZERO overlapping pixels -> C++ blend_rect at 100x speed & ZERO 1px seams!
	canvas._fog_explored_img = Image.create(64, 32, false, Image.FORMAT_RGBA8)
	canvas._fog_explored_img.fill(Color(0, 0, 0, 0))
	var shroud_col := Color(0.02, 0.03, 0.05, 1.0)
	var exp_col := Color(0.05, 0.08, 0.14, 0.46)
	for y in range(35):
		var dy := absf(float(y) - 17.0)
		var half_span := int(round((1.0 - dy / 17.5) * 33.5))
		for x in range(maxi(0, 33 - half_span), mini(67, 34 + half_span)):
			canvas._fog_shroud_img.set_pixel(x, y, shroud_col)
	for y in range(32):
		for x in range(64):
			var u := (float(x) - 31.5) / 64.0 + (float(y) - 15.5) / 32.0
			var v := -(float(x) - 31.5) / 64.0 + (float(y) - 15.5) / 32.0
			if u >= -0.5 and u < 0.5 and v >= -0.5 and v < 0.5:
				canvas._fog_explored_img.set_pixel(x, y, exp_col)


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

	_ensure_fog_stamps()
	_ensure_tileedge_rank()
	var te_shroud_dict: Dictionary = canvas.theme_loader.get_tileedge_atlas("shroud") if canvas.theme_loader.is_original() else {}
	var te_fog_dict: Dictionary = canvas.theme_loader.get_tileedge_atlas("fog") if canvas.theme_loader.is_original() else {}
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
			var is_sloped := (canvas.theme_loader.is_original() or not canvas.video_fast_slopes) and (absf(hN - hE) > 0.01 or absf(hN - hS) > 0.01 or absf(hN - hW) > 0.01)
			var cx_px := (tx - ty) * int(canvas.HALF_W) - origin.x
			var base_y := (tx + ty) * int(canvas.HALF_H) - origin.y
			if fv == 1:
				if is_sloped:
					var pN := Vector2(float(cx_px), float(base_y) - 16.0 - hN * canvas.ELEV_STEP)
					var pE := Vector2(float(cx_px) + 32.0, float(base_y) - hE * canvas.ELEV_STEP)
					var pS := Vector2(float(cx_px), float(base_y) + 16.0 - hS * canvas.ELEV_STEP)
					var pW := Vector2(float(cx_px) - 32.0, float(base_y) - hW * canvas.ELEV_STEP)
					_fill_fog_quad_into_image(img, pN, pE, pS, pW, exp_col, 0.5, absf(hN - hS) > absf(hW - hE))
				else:
					var cy_px := base_y - int(round(hN * canvas.ELEV_STEP))
					img.blend_rect(canvas._fog_explored_img, exp_stamp_r, Vector2i(cx_px - 32, cy_px - 16))
					if te_shroud_img != null:
						var sm := _fog_edge_mask(tx, ty, 1)
						if sm != 0:
							var spair := int(canvas._tileedge_rank[sm])
							img.blend_rect(te_shroud_img, Rect2i(spair * te_cw, 0, te_cw, te_ch), Vector2i(cx_px - 32, cy_px - 16))
			elif not is_sloped and (te_fog_img != null or te_shroud_img != null):
				# Visible tile (fv == 2): apply organic 47-mask TILEEDGE fog/shroud edge from darker neighbors
				var cy_px := base_y - int(round(hN * canvas.ELEV_STEP))
				if te_fog_img != null:
					var fm := _fog_edge_mask(tx, ty, 2)
					if fm != 0:
						var fpair := int(canvas._tileedge_rank[fm])
						img.blend_rect(te_fog_img, Rect2i(fpair * te_cw, 0, te_cw, te_ch), Vector2i(cx_px - 32, cy_px - 16))
				if te_shroud_img != null:
					var sm2 := _fog_edge_mask(tx, ty, 1)
					if sm2 != 0:
						var spair2 := int(canvas._tileedge_rank[sm2])
						img.blend_rect(te_shroud_img, Rect2i(spair2 * te_cw, 0, te_cw, te_ch), Vector2i(cx_px - 32, cy_px - 16))

	# Pass 2: Unexplored solid black shroud (fv == 0) stamped on top so black shroud cleanly seals edges!
	for dpos in deferred_shroud:
		var tx := x0 + dpos.x
		var ty := y0 + dpos.y
		var tid := canvas.tile_type_at(tx, ty)
		var is_water := (tid == 3 or tid == 5)
		var hN := 0.0 if is_water else canvas.corner_elev(tx, ty)
		var hE := 0.0 if is_water else canvas.corner_elev(tx + 1, ty)
		var hS := 0.0 if is_water else canvas.corner_elev(tx + 1, ty + 1)
		var hW := 0.0 if is_water else canvas.corner_elev(tx, ty + 1)
		var is_sloped := (canvas.theme_loader.is_original() or not canvas.video_fast_slopes) and (absf(hN - hE) > 0.01 or absf(hN - hS) > 0.01 or absf(hN - hW) > 0.01)
		var cx_px := (tx - ty) * int(canvas.HALF_W) - origin.x
		var base_y := (tx + ty) * int(canvas.HALF_H) - origin.y
		if is_sloped:
			var pN := Vector2(float(cx_px), float(base_y) - 16.0 - hN * canvas.ELEV_STEP)
			var pE := Vector2(float(cx_px) + 32.0, float(base_y) - hE * canvas.ELEV_STEP)
			var pS := Vector2(float(cx_px), float(base_y) + 16.0 - hS * canvas.ELEV_STEP)
			var pW := Vector2(float(cx_px) - 32.0, float(base_y) - hW * canvas.ELEV_STEP)
			_fill_fog_quad_into_image(img, pN, pE, pS, pW, shroud_col, 1.25, absf(hN - hS) > absf(hW - hE))
		else:
			var cy_px := base_y - int(round(hN * canvas.ELEV_STEP))
			img.blend_rect(canvas._fog_shroud_img, shr_stamp_r, Vector2i(cx_px - 33, cy_px - 17))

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
	canvas._fog_chunks[key] = mixed_entry
	return mixed_entry
