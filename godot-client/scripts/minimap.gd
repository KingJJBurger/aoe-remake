class_name Minimap
extends Control

signal flare_requested(tile: Vector2i)

## Authentic 45-degree Isometric Diamond Minimap (Raute) matching Age of Empires (1997):
## - Exact 2:1 diamond projection (`u = nx - ny`, `v = nx + ny - 1`) matching IsoRenderer world axes
## - Constant-time 220x110 diamond texture rebuild (fast even on 256x256 XL maps)
## - Shows Fog of War, Terrain, Hills, Gold/Forests, Buildings, Units & live Camera Viewport box
## - Click/drag anywhere inside the diamond to pan the camera accurately

const DIA_W := 280
const DIA_H := 140

var map_width: int = 0
var map_height: int = 0
var map_tiles: PackedByteArray = PackedByteArray()
var map_elevation: PackedByteArray = PackedByteArray()
var fog_grid: PackedByteArray = PackedByteArray()
var snapshot: Dictionary = {}
var camera: Camera2D
var is_original_theme: bool = true

var _img: Image
var _terrain_base_img: Image
var _tex: ImageTexture
var _dragging: bool = false
var _refresh_accum: float = 1.0
var _base_check_accum: float = 1.0
var _last_fog_hash: int = -1
var _last_res_count: int = -1
var _base_dirty: bool = true
var _dia_px_x: PackedInt32Array = PackedInt32Array()
var _dia_px_y: PackedInt32Array = PackedInt32Array()
var _dia_byte_off: PackedInt32Array = PackedInt32Array()
var _dia_tile_idx: PackedInt32Array = PackedInt32Array()
var _tile_base_rgb: PackedByteArray = PackedByteArray()
var _base_bytes: PackedByteArray = PackedByteArray()
var _pings: Array[Dictionary] = []
var _ping_time: float = 0.0


func _ready() -> void:
	_img = Image.create(DIA_W, DIA_H, false, Image.FORMAT_RGBA8)
	_img.fill(Color(0, 0, 0, 0))
	_terrain_base_img = Image.create(DIA_W, DIA_H, false, Image.FORMAT_RGBA8)
	_terrain_base_img.fill(Color(0, 0, 0, 0))
	_tex = ImageTexture.create_from_image(_img)


func _process(delta: float) -> void:
	_ping_time += delta
	var had_pings := not _pings.is_empty()
	var i := _pings.size() - 1
	while i >= 0:
		_pings[i]["age"] = float(_pings[i]["age"]) + delta
		if float(_pings[i]["age"]) >= float(_pings[i]["duration"]):
			_pings.remove_at(i)
		i -= 1
	var flares_arr: Array = snapshot.get("flares", [])
	var has_flares: bool = not flares_arr.is_empty()
	if had_pings or has_flares:
		queue_redraw()


func add_ping(tile: Vector2i, col: Color, duration: float = 5.0) -> void:
	_pings.append({
		"tile": tile,
		"color": col,
		"age": 0.0,
		"duration": duration,
	})
	if _pings.size() > 16:
		_pings.pop_front()
	queue_redraw()


func set_map(w: int, h: int, tiles: PackedByteArray, elevation: PackedByteArray = PackedByteArray()) -> void:
	map_width = w
	map_height = h
	map_tiles = tiles
	map_elevation = elevation
	fog_grid = PackedByteArray()
	_refresh_accum = 1.0
	_base_check_accum = 1.0
	_last_fog_hash = -1
	_last_res_count = -1
	_base_dirty = true
	if _img == null:
		_img = Image.create(DIA_W, DIA_H, false, Image.FORMAT_RGBA8)
		_tex = ImageTexture.create_from_image(_img)
	if _terrain_base_img == null:
		_terrain_base_img = Image.create(DIA_W, DIA_H, false, Image.FORMAT_RGBA8)
	_img.fill(Color(0, 0, 0, 0))
	_terrain_base_img.fill(Color(0, 0, 0, 0))
	_precompute_diamond_lut()
	_tex.update(_img)
	queue_redraw()


func _precompute_diamond_lut() -> void:
	_dia_px_x = PackedInt32Array()
	_dia_px_y = PackedInt32Array()
	_dia_byte_off = PackedInt32Array()
	_dia_tile_idx = PackedInt32Array()
	_tile_base_rgb = PackedByteArray()
	_base_bytes = PackedByteArray()
	_base_bytes.resize(DIA_W * DIA_H * 4)
	_base_bytes.fill(0)
	if map_width <= 0 or map_height <= 0 or map_tiles.size() < map_width * map_height:
		return
	var total := map_width * map_height
	var elev_ok := map_elevation.size() == total
	_tile_base_rgb.resize(total * 3)
	for i in range(total):
		var col := _tile_color(map_tiles[i])
		if elev_ok:
			var elev := map_elevation[i]
			if elev > 0:
				col = col.lightened(float(elev) * 0.08)
		var b3 := i * 3
		_tile_base_rgb[b3] = col.r8
		_tile_base_rgb[b3 + 1] = col.g8
		_tile_base_rgb[b3 + 2] = col.b8
	var half_w := float(DIA_W) * 0.5
	var half_h := float(DIA_H) * 0.5
	var mw_f := float(map_width)
	var mh_f := float(map_height)
	for py in range(DIA_H):
		var v := (float(py) + 0.5 - half_h) / half_h
		var abs_v := absf(v)
		var row_off := py * DIA_W
		for px in range(DIA_W):
			var u := (float(px) + 0.5 - half_w) / half_w
			if absf(u) + abs_v > 1.0:
				continue
			var nx := (v + 1.0 + u) * 0.5
			var ny := (v + 1.0 - u) * 0.5
			var tx := clampi(int(nx * mw_f), 0, map_width - 1)
			var ty := clampi(int(ny * mh_f), 0, map_height - 1)
			_dia_px_x.append(px)
			_dia_px_y.append(py)
			_dia_byte_off.append((row_off + px) * 4)
			_dia_tile_idx.append(ty * map_width + tx)


func update_minimap(new_snap: Dictionary, new_fog: PackedByteArray, delta: float) -> void:
	snapshot = new_snap
	fog_grid = new_fog
	_refresh_accum += delta
	_base_check_accum += delta
	if _refresh_accum < 0.28 or _img == null or map_width <= 0 or map_height <= 0:
		return
	_refresh_accum = 0.0
	_rebuild_texture()
	queue_redraw()


func _tile_to_dia_px(tx: float, ty: float) -> Vector2i:
	var nx := clampf(tx / maxf(float(map_width), 1.0), 0.0, 0.999)
	var ny := clampf(ty / maxf(float(map_height), 1.0), 0.0, 0.999)
	var u := nx - ny
	var v := nx + ny - 1.0
	var px := clampi(int((u + 1.0) * 0.5 * float(DIA_W - 1)), 0, DIA_W - 1)
	var py := clampi(int((v + 1.0) * 0.5 * float(DIA_H - 1)), 0, DIA_H - 1)
	return Vector2i(px, py)


func _compute_fog_hash() -> int:
	var n := fog_grid.size()
	if n <= 0:
		return 0
	var h := 2166136261
	var step := 1 if n <= 16384 else (2 if n <= 65536 else 4)
	var i := 0
	while i < n:
		h = ((h ^ fog_grid[i]) * 16777619) & 0x7FFFFFFF
		i += step
	return h


static func _put_rgba_if_opaque(buf: PackedByteArray, px: int, py: int, r8: int, g8: int, b8: int) -> void:
	var off := (py * DIA_W + px) * 4
	if buf[off + 3] > 128:
		buf[off] = r8
		buf[off + 1] = g8
		buf[off + 2] = b8
		buf[off + 3] = 255


func _rebuild_terrain_base(fog_ok: bool, res_arr: Array) -> void:
	if _base_bytes.size() != DIA_W * DIA_H * 4:
		_base_bytes.resize(DIA_W * DIA_H * 4)
	_base_bytes.fill(0)
	var lut_n := _dia_tile_idx.size()
	var rgb_ok := _tile_base_rgb.size() == map_width * map_height * 3
	for k in range(lut_n):
		var boff := _dia_byte_off[k]
		var idx := _dia_tile_idx[k]
		var fog := fog_grid[idx] if fog_ok else 2
		if fog == 0:
			_base_bytes[boff] = 8
			_base_bytes[boff + 1] = 8
			_base_bytes[boff + 2] = 10
			_base_bytes[boff + 3] = 255
			continue
		var r8: int
		var g8: int
		var b8: int
		if rgb_ok:
			var i3 := idx * 3
			r8 = _tile_base_rgb[i3]
			g8 = _tile_base_rgb[i3 + 1]
			b8 = _tile_base_rgb[i3 + 2]
		else:
			var c := _tile_color(map_tiles[idx])
			r8 = c.r8
			g8 = c.g8
			b8 = c.b8
		if fog == 1:
			r8 = (r8 * 122) >> 8
			g8 = (g8 * 122) >> 8
			b8 = (b8 * 122) >> 8
		_base_bytes[boff] = r8
		_base_bytes[boff + 1] = g8
		_base_bytes[boff + 2] = b8
		_base_bytes[boff + 3] = 255

	for r in res_arr:
		var t: Dictionary = r["tile"]
		var tx := int(t["x"])
		var ty := int(t["y"])
		if fog_ok and tx >= 0 and ty >= 0 and tx < map_width and ty < map_height:
			if fog_grid[ty * map_width + tx] == 0:
				continue
		var pt := _tile_to_dia_px(float(tx) + 0.5, float(ty) + 0.5)
		var rk := str(r["kind"])
		var boff := (pt.y * DIA_W + pt.x) * 4
		if rk == "Gold":
			_base_bytes[boff] = 250; _base_bytes[boff + 1] = 214; _base_bytes[boff + 2] = 41; _base_bytes[boff + 3] = 255
		elif rk == "Stone":
			_base_bytes[boff] = 191; _base_bytes[boff + 1] = 191; _base_bytes[boff + 2] = 199; _base_bytes[boff + 3] = 255
		else:
			_base_bytes[boff] = 36; _base_bytes[boff + 1] = 112; _base_bytes[boff + 2] = 36; _base_bytes[boff + 3] = 255


func _rebuild_texture() -> void:
	if map_tiles.size() < map_width * map_height:
		return
	var fog_ok := fog_grid.size() == map_width * map_height
	var res_arr: Array = snapshot.get("static_resources", snapshot.get("resources", []))
	var res_cnt: int = int(snapshot.get("static_res_sig", res_arr.size()))
	if _base_dirty or _base_check_accum >= 0.48:
		_base_check_accum = 0.0
		var fhash := _compute_fog_hash() if fog_ok else -2
		if _base_dirty or fhash != _last_fog_hash or res_cnt != _last_res_count:
			_last_fog_hash = fhash
			_last_res_count = res_cnt
			_base_dirty = false
			_rebuild_terrain_base(fog_ok, res_arr)

	# Ultra-fast byte buffer copy + direct writes (zero GDScript Image.set_pixel/get_pixel calls!)
	var dyn_bytes := _base_bytes.duplicate()

	var pcols: Dictionary = {}
	for p in snapshot.get("players", []):
		var rgb: Array = p.get("color_rgb", [220, 220, 220])
		pcols[int(p["player_id"])] = Color(float(rgb[0]) / 255.0, float(rgb[1]) / 255.0, float(rgb[2]) / 255.0)

	for b in snapshot.get("buildings", []):
		var t: Dictionary = b["tile"]
		var fp := float(b.get("footprint", 2))
		var c: Color = pcols.get(int(b["owner"]), Color.WHITE)
		var r8 := c.r8; var g8 := c.g8; var b8 := c.b8
		var pt := _tile_to_dia_px(float(t["x"]) + fp * 0.5, float(t["y"]) + fp * 0.5)
		for oy in range(-1, 2):
			var by := clampi(pt.y + oy, 0, DIA_H - 1)
			for ox in range(-1, 2):
				var bx := clampi(pt.x + ox, 0, DIA_W - 1)
				_put_rgba_if_opaque(dyn_bytes, bx, by, r8, g8, b8)

	for u in snapshot.get("units", []):
		var ux := float(u["pos_x_milli"]) / 1000.0
		var uy := float(u["pos_y_milli"]) / 1000.0
		var c: Color = pcols.get(int(u["owner"]), Color.WHITE).lightened(0.25)
		var r8 := c.r8; var g8 := c.g8; var b8 := c.b8
		var pt := _tile_to_dia_px(ux, uy)
		var off := (pt.y * DIA_W + pt.x) * 4
		dyn_bytes[off] = r8; dyn_bytes[off + 1] = g8; dyn_bytes[off + 2] = b8; dyn_bytes[off + 3] = 255
		if pt.x + 1 < DIA_W:
			_put_rgba_if_opaque(dyn_bytes, pt.x + 1, pt.y, r8, g8, b8)

	for a in snapshot.get("artifacts", []):
		var ax := float(a.get("pos_x_milli", int(a["tile"]["x"]) * 1000 + 500)) / 1000.0
		var ay := float(a.get("pos_y_milli", int(a["tile"]["y"]) * 1000 + 500)) / 1000.0
		var pt := _tile_to_dia_px(ax, ay)
		var acol := Color(1.0, 0.90, 0.18)
		if a.get("owner") != null:
			acol = pcols.get(int(a["owner"]), acol).lightened(0.30)
		var r8 := acol.r8; var g8 := acol.g8; var b8 := acol.b8
		for oy in range(-1, 2):
			var by := clampi(pt.y + oy, 0, DIA_H - 1)
			for ox in range(-1, 2):
				var bx := clampi(pt.x + ox, 0, DIA_W - 1)
				_put_rgba_if_opaque(dyn_bytes, bx, by, r8, g8, b8)

	for rn in snapshot.get("ruins", []):
		var rx := float(rn["tile"]["x"]) + 0.5
		var ry := float(rn["tile"]["y"]) + 0.5
		var pt := _tile_to_dia_px(rx, ry)
		var rcol := Color(0.84, 0.80, 0.72)
		if rn.get("owner") != null:
			rcol = pcols.get(int(rn["owner"]), rcol).lightened(0.22)
		var r8 := rcol.r8; var g8 := rcol.g8; var b8 := rcol.b8
		for oy in range(-1, 2):
			var by := clampi(pt.y + oy, 0, DIA_H - 1)
			for ox in range(-1, 2):
				var bx := clampi(pt.x + ox, 0, DIA_W - 1)
				_put_rgba_if_opaque(dyn_bytes, bx, by, r8, g8, b8)

	_img.set_data(DIA_W, DIA_H, false, Image.FORMAT_RGBA8, dyn_bytes)
	_tex.update(_img)


func _tile_color(tid: int) -> Color:
	match tid:
		0: return Color(0.32, 0.56, 0.18)  # Grass
		1: return Color(0.56, 0.44, 0.28)  # Dirt
		2: return Color(0.84, 0.72, 0.46)  # Sand
		3: return Color(0.10, 0.36, 0.72)  # Water
		4: return Color(0.18, 0.40, 0.14)  # Forest
		5: return Color(0.58, 0.78, 0.74)  # Shallows (clearly visible ford on minimap!)
		6: return Color(0.05, 0.20, 0.52)  # Deep Water (authentic 1997 Terrain 22 Water Dark)
		_: return Color(0.26, 0.44, 0.18)


func _diamond_rect() -> Rect2:
	# In Original 1997 mode, Minimap is anchored pixel-accurately to the carved 219x109 diamond cutout -> zero extra inset!
	var pad := 0.0 if is_original_theme else 6.0
	var avail_w := maxf(size.x - pad * 2.0, 20.0)
	var avail_h := maxf(size.y - pad * 2.0, 10.0)
	var dia_w := minf(avail_w, avail_h * 2.0)
	var dia_h := dia_w * 0.5
	return Rect2((size.x - dia_w) * 0.5, (size.y - dia_h) * 0.5, dia_w, dia_h)


func _draw() -> void:
	# Authentic 1997 mode: remove the rectangular background box around the isometric diamond minimap;
	# keep the rectangular container backdrop in all other theme modes (0 A.D., HQ, Pixel)!
	if not is_original_theme:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.11, 0.09, 0.07, 0.96), true)
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.72, 0.58, 0.32, 1.0), false, 2.0)

	var drect := _diamond_rect()
	var cx := drect.position.x + drect.size.x * 0.5
	var cy := drect.position.y + drect.size.y * 0.5
	var hw := drect.size.x * 0.5
	var hh := drect.size.y * 0.5

	var dia_poly := PackedVector2Array([
		Vector2(cx, cy - hh),
		Vector2(cx + hw, cy),
		Vector2(cx, cy + hh),
		Vector2(cx - hw, cy),
	])
	# Solid dark diamond cutout backing
	draw_colored_polygon(dia_poly, Color(0.02, 0.02, 0.03, 1.0))

	if _tex != null:
		draw_texture_rect(_tex, drect, false)

	# Authentic white camera viewport rectangle projected onto the diamond
	if camera != null and map_width > 0 and map_height > 0:
		var cam_tile := IsoRenderer.iso_to_tile(camera.position)
		var nx := clampf(float(cam_tile.x) / float(map_width), 0.0, 1.0)
		var ny := clampf(float(cam_tile.y) / float(map_height), 0.0, 1.0)
		var u := nx - ny
		var v := nx + ny - 1.0
		var pt := Vector2(cx + u * hw, cy + v * hh)
		var vp := get_viewport_rect().size / maxf(camera.zoom.x, 0.1)
		var world_span_x := float(map_width + map_height) * 32.0
		var world_span_y := float(map_width + map_height) * 16.0
		var bw := clampf((vp.x / maxf(world_span_x, 1.0)) * drect.size.x, 14.0, drect.size.x * 0.7)
		var bh := clampf((vp.y / maxf(world_span_y, 1.0)) * drect.size.y, 9.0, drect.size.y * 0.7)
		draw_rect(Rect2(pt - Vector2(bw * 0.5, bh * 0.5), Vector2(bw, bh)), Color(1.0, 1.0, 1.0, 0.95), false, 1.5)

	var outline := PackedVector2Array([dia_poly[0], dia_poly[1], dia_poly[2], dia_poly[3], dia_poly[0]])
	draw_polyline(outline, Color(0.86, 0.72, 0.42, 0.95), 2.0, true)

	# Active alert pings ("Under Attack!", completions) & team Signal Flares!
	if map_width > 0 and map_height > 0:
		for ping in _pings:
			var ptile: Vector2i = ping["tile"]
			var pcol: Color = ping["color"]
			var page: float = float(ping["age"])
			var pdur: float = maxf(float(ping["duration"]), 0.1)
			var alpha := clampf(1.0 - page / pdur, 0.0, 1.0)
			var pulse := fmod(page * 2.2, 1.0)
			var ppos := _tile_to_screen_pos(float(ptile.x) + 0.5, float(ptile.y) + 0.5, drect)
			var rad := lerpf(4.0, 22.0, pulse)
			draw_arc(ppos, rad, 0.0, TAU, 20, Color(pcol.r, pcol.g, pcol.b, alpha * (1.0 - pulse * 0.5)), 2.2)
			draw_circle(ppos, 3.0, Color(pcol.r, pcol.g, pcol.b, alpha))
		for fl in snapshot.get("flares", []):
			var ft: Dictionary = fl["tile"]
			var fpos := _tile_to_screen_pos(float(ft["x"]) + 0.5, float(ft["y"]) + 0.5, drect)
			var fpulse := fmod(_ping_time * 2.4, 1.0)
			var frad := lerpf(5.0, 20.0, fpulse)
			var fcol := Color(1.0, 0.88, 0.20)
			draw_arc(fpos, frad, 0.0, TAU, 18, Color(fcol.r, fcol.g, fcol.b, 1.0 - fpulse * 0.65), 2.2)
			draw_circle(fpos, 3.2, Color(1.0, 0.96, 0.45, 0.96))


func _tile_to_screen_pos(tx: float, ty: float, drect: Rect2) -> Vector2:
	var cx := drect.position.x + drect.size.x * 0.5
	var cy := drect.position.y + drect.size.y * 0.5
	var hw := drect.size.x * 0.5
	var hh := drect.size.y * 0.5
	var nx := clampf(tx / maxf(float(map_width), 1.0), 0.0, 1.0)
	var ny := clampf(ty / maxf(float(map_height), 1.0), 0.0, 1.0)
	var u := nx - ny
	var v := nx + ny - 1.0
	return Vector2(cx + u * hw, cy + v * hh)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		_dragging = st.pressed
		if st.pressed:
			_pan_camera_to_local(st.position)
		accept_event()
		return
	elif event is InputEventScreenDrag:
		_pan_camera_to_local((event as InputEventScreenDrag).position)
		accept_event()
		return
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.device == InputEvent.DEVICE_ID_EMULATION:
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and mb.alt_pressed:
				var ftile := _local_to_tile(mb.position)
				if ftile.x >= 0:
					flare_requested.emit(ftile)
				accept_event()
				return
			_dragging = mb.pressed
			if mb.pressed:
				_pan_camera_to_local(mb.position)
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		if mm.device == InputEvent.DEVICE_ID_EMULATION:
			accept_event()
			return
		_pan_camera_to_local(mm.position)
		accept_event()


func _local_to_tile(local_pos: Vector2) -> Vector2i:
	if map_width <= 0 or map_height <= 0:
		return Vector2i(-1, -1)
	var drect := _diamond_rect()
	var cx := drect.position.x + drect.size.x * 0.5
	var cy := drect.position.y + drect.size.y * 0.5
	var u := (local_pos.x - cx) / maxf(drect.size.x * 0.5, 1.0)
	var v := (local_pos.y - cy) / maxf(drect.size.y * 0.5, 1.0)
	var nx := clampf((v + 1.0 + u) * 0.5, 0.0, 0.999)
	var ny := clampf((v + 1.0 - u) * 0.5, 0.0, 0.999)
	return Vector2i(int(nx * float(map_width)), int(ny * float(map_height)))


func _pan_camera_to_local(local_pos: Vector2) -> void:
	if camera == null or map_width <= 0 or map_height <= 0:
		return
	var drect := _diamond_rect()
	var cx := drect.position.x + drect.size.x * 0.5
	var cy := drect.position.y + drect.size.y * 0.5
	var u := (local_pos.x - cx) / maxf(drect.size.x * 0.5, 1.0)
	var v := (local_pos.y - cy) / maxf(drect.size.y * 0.5, 1.0)
	var nx := clampf((v + 1.0 + u) * 0.5, 0.0, 1.0)
	var ny := clampf((v + 1.0 - u) * 0.5, 0.0, 1.0)
	camera.position = IsoRenderer.tile_to_iso(nx * float(map_width), ny * float(map_height))
	queue_redraw()
