class_name StartScreenParallax
extends Control

## Interactive 2.5D Parallax Startscreen (AoE Remake)
## Implements all specs from startscreen_improvement.md:
## - 4 layered 16:9 images (cover + 1.08 overshoot, zero edge leaks!)
## - Smoothed mouse parallax (lerp 0.05) + gentle idle breathing after 3s
## - Pooled Z-Index 3 procedural FX: parabolic catapult fireballs (ships <-> Acropolis),
##   smoke/spark trails, impact flash + 8–12 radial sparks, 3 fixed smoke emitters
## - Pooled Z-Index 5 atmosphere layer: 42 drifting warm dust/ember particles

const LAYER_PATHS := [
	"res://assets/ui/startscreen/layer_0_sky_sea.jpg",
	"res://assets/ui/startscreen/layer_1_acropolis.png",
	"res://assets/ui/startscreen/layer_2_ships_battle.png",
	"res://assets/ui/startscreen/layer_3_foreground.png",
]
const PARALLAX_FACTORS := [0.05, 0.15, 0.30, 0.65]
const MAX_OFFSET_X := 40.0
const MAX_OFFSET_Y := 20.0
const OVERSHOOT := 1.08
const GRAVITY := 460.0

var _layer_tex: Array[Texture2D] = []
var _cur_offset := Vector2.ZERO
var _target_offset := Vector2.ZERO
var _idle_time := 4.0
var _time := 0.0
var _last_mouse_vp := Vector2(-9999.0, -9999.0)

# Fixed smoke emitters (percent coordinates)
const SMOKE_EMITTERS := [
	Vector2(0.58, 0.68),
	Vector2(0.68, 0.48),
	Vector2(0.76, 0.50),
]

# Pooled projectiles (max 4)
var _projectiles: Array[Dictionary] = []
var _spawn_timer: float = 1.4

# Pooled FX particles (trail, impact sparks, smoke)
var _fx_particles: Array[Dictionary] = []
const MAX_FX_PARTICLES := 180
var _smoke_accum: float = 0.0

# Pooled foreground embers/dust (Z-Index 5, parallax 0.85)
var _embers: Array[Dictionary] = []

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rng.randomize()

	for p in LAYER_PATHS:
		if ResourceLoader.exists(p):
			var loaded = ResourceLoader.load(p)
			if loaded is Texture2D:
				_layer_tex.append(loaded)
				continue
		var abs_p := ProjectSettings.globalize_path(p)
		if FileAccess.file_exists(abs_p):
			var img := Image.load_from_file(abs_p)
			if img != null and not img.is_empty():
				_layer_tex.append(ImageTexture.create_from_image(img))
				continue
		_layer_tex.append(null)

	# Pre-allocate atmosphere embers (42 particles)
	for _i in range(42):
		_embers.append({
			"nx": _rng.randf(),
			"ny": _rng.randf(),
			"vx": _rng.randf_range(-0.022, -0.006),
			"vy": _rng.randf_range(-0.012, 0.010),
			"r": _rng.randf_range(1.2, 3.0),
			"phase": _rng.randf() * TAU,
			"speed": _rng.randf_range(0.8, 2.2),
			"warm": _rng.randf(),
		})

	# Launch one fireball quickly so the scene feels alive immediately
	_spawn_projectile()


func _process(delta: float) -> void:
	if not visible:
		return
	var dt := minf(delta, 0.05)
	_time += dt

	# Track mouse parallax with 3s idle breathing fallback
	var mpos := get_viewport().get_mouse_position()
	var vp := size
	if vp.x < 10.0 or vp.y < 10.0:
		return
	if mpos.distance_squared_to(_last_mouse_vp) > 2.25:
		_last_mouse_vp = mpos
		_idle_time = 0.0
		var nx := clampf((mpos.x / vp.x) * 2.0 - 1.0, -1.0, 1.0)
		var ny := clampf((mpos.y / vp.y) * 2.0 - 1.0, -1.0, 1.0)
		_target_offset = Vector2(-nx * MAX_OFFSET_X, -ny * MAX_OFFSET_Y)
	else:
		_idle_time += dt
		if _idle_time > 3.0:
			_target_offset = Vector2(
				sin(_time * 0.30) * MAX_OFFSET_X * 0.55,
				cos(_time * 0.23) * MAX_OFFSET_Y * 0.55
			)

	_cur_offset = _cur_offset.lerp(_target_offset, clampf(dt * 3.0, 0.0, 1.0))

	# Spawn catapult projectiles randomly between 1.2s and 4.5s (max 4 active)
	_spawn_timer -= dt
	if _spawn_timer <= 0.0:
		_spawn_timer = _rng.randf_range(1.2, 4.5)
		if _projectiles.size() < 4:
			_spawn_projectile()

	# Update projectiles
	var i := _projectiles.size() - 1
	while i >= 0:
		var pr: Dictionary = _projectiles[i]
		pr["t"] = float(pr["t"]) + dt
		var t := float(pr["t"])
		var dur := float(pr["dur"])
		var px := float(pr["x0"]) + float(pr["vx"]) * t
		var py := float(pr["y0"]) + float(pr["vy"]) * t + 0.5 * GRAVITY * t * t
		pr["px"] = px
		pr["py"] = py
		# Trail particle (smoke + occasional spark)
		if _fx_particles.size() < MAX_FX_PARTICLES:
			var is_spark := _rng.randf() < 0.35
			_fx_particles.append({
				"x": px + _rng.randf_range(-2.0, 2.0),
				"y": py + _rng.randf_range(-2.0, 2.0),
				"vx": _rng.randf_range(-12.0, 12.0),
				"vy": _rng.randf_range(-26.0, -6.0) if not is_spark else _rng.randf_range(-30.0, 30.0),
				"life": 0.0,
				"max_life": _rng.randf_range(0.28, 0.52) if is_spark else _rng.randf_range(0.55, 1.1),
				"size": _rng.randf_range(2.0, 3.8) if is_spark else _rng.randf_range(6.0, 14.0),
				"kind": 1 if is_spark else 0,  # 0=smoke, 1=spark, 2=flash
			})
		if t >= dur:
			_spawn_impact(px, py)
			_projectiles.remove_at(i)
		i -= 1

	# Fixed smoke emitters on strand & walls
	_smoke_accum += dt
	if _smoke_accum >= 0.22:
		_smoke_accum = 0.0
		for em in SMOKE_EMITTERS:
			if _fx_particles.size() < MAX_FX_PARTICLES:
				var p := _norm_to_layer_pt(em, vp, 0.30)
				_fx_particles.append({
					"x": p.x + _rng.randf_range(-8.0, 8.0),
					"y": p.y + _rng.randf_range(-4.0, 4.0),
					"vx": _rng.randf_range(10.0, 24.0),
					"vy": _rng.randf_range(-28.0, -14.0),
					"life": 0.0,
					"max_life": _rng.randf_range(2.4, 3.8),
					"size": _rng.randf_range(10.0, 22.0),
					"kind": 0,
				})

	# Update pooled FX particles
	var pi := _fx_particles.size() - 1
	while pi >= 0:
		var pt: Dictionary = _fx_particles[pi]
		pt["life"] = float(pt["life"]) + dt
		if float(pt["life"]) >= float(pt["max_life"]):
			_fx_particles.remove_at(pi)
		else:
			pt["x"] = float(pt["x"]) + float(pt["vx"]) * dt
			pt["y"] = float(pt["y"]) + float(pt["vy"]) * dt
			if int(pt["kind"]) == 1:
				pt["vy"] = float(pt["vy"]) + 180.0 * dt
			elif int(pt["kind"]) == 0:
				pt["size"] = float(pt["size"]) + 14.0 * dt
		pi -= 1

	# Update foreground embers
	for e in _embers:
		e["nx"] = float(e["nx"]) + float(e["vx"]) * dt
		e["ny"] = float(e["ny"]) + float(e["vy"]) * dt
		if float(e["nx"]) < -0.04:
			e["nx"] = 1.04
			e["ny"] = _rng.randf()
		if float(e["ny"]) < -0.04:
			e["ny"] = 1.04
		elif float(e["ny"]) > 1.04:
			e["ny"] = -0.04

	queue_redraw()


func _norm_to_layer_pt(norm_pt: Vector2, vp: Vector2, factor: float) -> Vector2:
	var cover := _cover_rect(vp, 16.0 / 9.0, _cur_offset * factor)
	return cover.position + Vector2(norm_pt.x * cover.size.x, norm_pt.y * cover.size.y)


func _spawn_projectile() -> void:
	var vp := size
	if vp.x < 10.0 or vp.y < 10.0:
		return
	var from_ships := _rng.randf() < 0.55
	var n0: Vector2
	var n1: Vector2
	if from_ships:
		n0 = Vector2(_rng.randf_range(0.28, 0.54), _rng.randf_range(0.46, 0.58))
		n1 = Vector2(_rng.randf_range(0.62, 0.84), _rng.randf_range(0.36, 0.46))
	else:
		n0 = Vector2(_rng.randf_range(0.62, 0.84), _rng.randf_range(0.36, 0.46))
		n1 = Vector2(_rng.randf_range(0.28, 0.54), _rng.randf_range(0.48, 0.60))
	n1 += Vector2(_rng.randf_range(-0.03, 0.03), _rng.randf_range(-0.03, 0.03))
	var p0 := _norm_to_layer_pt(n0, vp, 0.30)
	var p1 := _norm_to_layer_pt(n1, vp, 0.30)
	var dur := _rng.randf_range(1.5, 2.8)
	var vx := (p1.x - p0.x) / dur
	var vy := (p1.y - p0.y - 0.5 * GRAVITY * dur * dur) / dur
	_projectiles.append({
		"x0": p0.x, "y0": p0.y,
		"vx": vx, "vy": vy,
		"t": 0.0, "dur": dur,
		"px": p0.x, "py": p0.y,
	})


func _spawn_impact(px: float, py: float) -> void:
	if _fx_particles.size() < MAX_FX_PARTICLES:
		_fx_particles.append({
			"x": px, "y": py, "vx": 0.0, "vy": 0.0,
			"life": 0.0, "max_life": 0.28, "size": 28.0, "kind": 2,
		})
	var sparks := _rng.randi_range(8, 12)
	for _s in range(sparks):
		if _fx_particles.size() >= MAX_FX_PARTICLES:
			break
		var ang := _rng.randf() * TAU
		var spd := _rng.randf_range(40.0, 145.0)
		_fx_particles.append({
			"x": px, "y": py,
			"vx": cos(ang) * spd, "vy": sin(ang) * spd - 40.0,
			"life": 0.0, "max_life": _rng.randf_range(0.35, 0.72),
			"size": _rng.randf_range(2.2, 4.4), "kind": 1,
		})
	for _c in range(3):
		if _fx_particles.size() >= MAX_FX_PARTICLES:
			break
		_fx_particles.append({
			"x": px + _rng.randf_range(-10.0, 10.0),
			"y": py + _rng.randf_range(-6.0, 6.0),
			"vx": _rng.randf_range(-12.0, 22.0),
			"vy": _rng.randf_range(-34.0, -16.0),
			"life": 0.0, "max_life": _rng.randf_range(1.2, 2.1),
			"size": _rng.randf_range(14.0, 26.0), "kind": 0,
		})


func _cover_rect(vp: Vector2, tex_aspect: float, off: Vector2) -> Rect2:
	var vp_aspect := vp.x / maxf(vp.y, 1.0)
	var draw_sz := Vector2.ZERO
	if vp_aspect > tex_aspect:
		draw_sz.x = vp.x * OVERSHOOT
		draw_sz.y = draw_sz.x / tex_aspect
	else:
		draw_sz.y = vp.y * OVERSHOOT
		draw_sz.x = draw_sz.y * tex_aspect
	var pos := (vp - draw_sz) * 0.5 + off
	return Rect2(pos, draw_sz)


func _draw() -> void:
	var vp := size
	if vp.x < 10.0 or vp.y < 10.0:
		return
	draw_rect(Rect2(Vector2.ZERO, vp), Color(0.06, 0.05, 0.04, 1.0), true)

	# Layers 0, 1, 2
	for li in range(3):
		if li < _layer_tex.size() and _layer_tex[li] != null:
			var t: Texture2D = _layer_tex[li]
			var rect := _cover_rect(vp, float(t.get_width()) / maxf(float(t.get_height()), 1.0), _cur_offset * PARALLAX_FACTORS[li])
			draw_texture_rect(t, rect, false)

	# Z-Index 3: Procedural FX (Smoke, Fireball Projectiles, Sparks & Flash)
	for pt in _fx_particles:
		var frac := clampf(float(pt["life"]) / maxf(float(pt["max_life"]), 0.01), 0.0, 1.0)
		var alpha := (1.0 - frac)
		var ppos := Vector2(float(pt["x"]), float(pt["y"]))
		var sz := float(pt["size"])
		match int(pt["kind"]):
			0:
				draw_circle(ppos, sz, Color(0.16, 0.13, 0.11, alpha * 0.30))
			1:
				draw_circle(ppos, sz, Color(1.0, 0.72, 0.25, alpha * 0.90))
			2:
				draw_circle(ppos, sz * (1.0 + frac * 1.4), Color(1.0, 0.85, 0.42, alpha * 0.75))

	for pr in _projectiles:
		var ppos := Vector2(float(pr["px"]), float(pr["py"]))
		draw_circle(ppos, 11.0, Color(1.0, 0.52, 0.12, 0.35))
		draw_circle(ppos, 5.5, Color(1.0, 0.78, 0.24, 0.92))
		draw_circle(ppos, 2.8, Color(1.0, 0.97, 0.86, 1.0))

	# Layer 3: Foreground ruins, war elephant & hoplites
	if _layer_tex.size() > 3 and _layer_tex[3] != null:
		var t3: Texture2D = _layer_tex[3]
		var r3 := _cover_rect(vp, float(t3.get_width()) / maxf(float(t3.get_height()), 1.0), _cur_offset * PARALLAX_FACTORS[3])
		draw_texture_rect(t3, r3, false)

	# Z-Index 5: Foreground warm drifting embers & dust
	var emb_off := _cur_offset * 0.85
	for e in _embers:
		var fl := 0.45 + 0.55 * sin(_time * float(e["speed"]) + float(e["phase"]))
		var epos := Vector2(float(e["nx"]) * vp.x, float(e["ny"]) * vp.y) + emb_off * 0.35
		var warm := float(e["warm"])
		var col := Color(1.0, 0.62 + warm * 0.28, 0.22 + warm * 0.35, fl * 0.72)
		draw_circle(epos, float(e["r"]), col)
