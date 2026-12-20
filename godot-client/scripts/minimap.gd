class_name Minimap
extends Control

## Interactive AoE-style Isometric Minimap showing Fog of War, Terrain, Units, Buildings, and Camera Viewport.

var map_width: int = 0
var map_height: int = 0
var map_tiles: PackedByteArray = PackedByteArray()
var map_elevation: PackedByteArray = PackedByteArray()
var fog_grid: PackedByteArray = PackedByteArray()
var snapshot: Dictionary = {}
var camera: Camera2D

var _img: Image
var _tex: ImageTexture
var _dragging: bool = false
var _refresh_accum: float = 1.0


func set_map(w: int, h: int, tiles: PackedByteArray, elevation: PackedByteArray = PackedByteArray()) -> void:
	map_width = w
	map_height = h
	map_tiles = tiles
	map_elevation = elevation
	fog_grid = PackedByteArray()
	_refresh_accum = 1.0
	if w > 0 and h > 0:
		_img = Image.create(w, h, false, Image.FORMAT_RGBA8)
		_tex = ImageTexture.create_from_image(_img)


func update_minimap(new_snap: Dictionary, new_fog: PackedByteArray, delta: float) -> void:
	snapshot = new_snap
	fog_grid = new_fog
	_refresh_accum += delta
	if _refresh_accum < 0.25 or _img == null or map_width <= 0 or map_height <= 0:
		return
	_refresh_accum = 0.0
	_rebuild_texture()
	queue_redraw()


func _rebuild_texture() -> void:
	if map_tiles.size() < map_width * map_height:
		return
	var fog_ok := fog_grid.size() == map_width * map_height
	for y in range(map_height):
		var row := y * map_width
		for x in range(map_width):
			var fog := fog_grid[row + x] if fog_ok else 2
			if fog == 0:
				_img.set_pixel(x, y, Color(0.04, 0.04, 0.06, 1.0))
				continue
			var tid := map_tiles[row + x]
			var col := _tile_color(tid)
			if map_elevation.size() == map_width * map_height:
				var elev := map_elevation[row + x]
				if elev > 0:
					col = col.lightened(float(elev) * 0.08)
			if fog == 1:
				col = col * 0.45
				col.a = 1.0
			_img.set_pixel(x, y, col)

	var pcols: Dictionary = {}
	for p in snapshot.get("players", []):
		var rgb: Array = p.get("color_rgb", [220, 220, 220])
		pcols[int(p["player_id"])] = Color(float(rgb[0]) / 255.0, float(rgb[1]) / 255.0, float(rgb[2]) / 255.0)

	for r in snapshot.get("resources", []):
		var t: Dictionary = r["tile"]
		var rx := clampi(int(t["x"]), 0, map_width - 1)
		var ry := clampi(int(t["y"]), 0, map_height - 1)
		var rcol := Color(0.95, 0.80, 0.15) if str(r["kind"]) == "Gold" else Color(0.18, 0.50, 0.18)
		_img.set_pixel(rx, ry, rcol)

	for b in snapshot.get("buildings", []):
		var t: Dictionary = b["tile"]
		var fp := int(b.get("footprint", 2))
		var c: Color = pcols.get(int(b["owner"]), Color.WHITE)
		for dy in range(fp):
			for dx in range(fp):
				var bx := clampi(int(t["x"]) + dx, 0, map_width - 1)
				var by := clampi(int(t["y"]) + dy, 0, map_height - 1)
				_img.set_pixel(bx, by, c)

	for u in snapshot.get("units", []):
		var ux := clampi(int(float(u["pos_x_milli"]) / 1000.0), 0, map_width - 1)
		var uy := clampi(int(float(u["pos_y_milli"]) / 1000.0), 0, map_height - 1)
		var c: Color = pcols.get(int(u["owner"]), Color.WHITE)
		_img.set_pixel(ux, uy, c.lightened(0.25))

	_tex.update(_img)


func _tile_color(tid: int) -> Color:
	match tid:
		0: return Color(0.36, 0.54, 0.25)  # Grass
		1: return Color(0.55, 0.44, 0.30)  # Dirt
		2: return Color(0.82, 0.72, 0.46)  # Sand
		3: return Color(0.14, 0.42, 0.68)  # Water
		4: return Color(0.24, 0.40, 0.20)  # Forest
		5: return Color(0.38, 0.62, 0.68)  # Shallows (River Ford)
		_: return Color(0.24, 0.40, 0.20)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.12, 0.10, 0.08, 0.95), true)
	if _tex != null:
		draw_texture_rect(_tex, Rect2(Vector2(4, 4), size - Vector2(8, 8)), false)

	# Draw camera center indicator
	if camera != null and map_width > 0 and map_height > 0:
		var cam_tile := IsoRenderer.iso_to_tile(camera.position)
		var nx := clampf(float(cam_tile.x) / float(map_width), 0.0, 1.0)
		var ny := clampf(float(cam_tile.y) / float(map_height), 0.0, 1.0)
		var pt := Vector2(4.0 + nx * (size.x - 8.0), 4.0 + ny * (size.y - 8.0))
		draw_rect(Rect2(pt - Vector2(12, 8), Vector2(24, 16)), Color(1, 1, 1, 0.9), false, 1.5)

	draw_rect(Rect2(Vector2.ZERO, size), Color(0.72, 0.58, 0.32, 1.0), false, 2.0)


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


func _pan_camera_to_local(local_pos: Vector2) -> void:
	if camera == null or map_width <= 0 or map_height <= 0:
		return
	var tx := clampf((local_pos.x - 4.0) / maxf(size.x - 8.0, 1.0), 0.0, 1.0) * float(map_width)
	var ty := clampf((local_pos.y - 4.0) / maxf(size.y - 8.0, 1.0), 0.0, 1.0) * float(map_height)
	camera.position = IsoRenderer.tile_to_iso(tx, ty)
	queue_redraw()
