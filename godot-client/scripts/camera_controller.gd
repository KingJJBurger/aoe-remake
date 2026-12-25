class_name CameraController
extends Camera2D

## Smooth stepless zoom (clean Nearest-Neighbor pixel scaling) + WASD/arrow/MMB camera pan
## + Touch/Trackpad pinch-to-zoom and drag panning.

@export var min_zoom: float = 0.35
@export var max_zoom: float = 4.0
@export var zoom_step: float = 1.12
@export var pan_speed: float = 650.0
@export var edge_scroll_speed: float = 720.0

var touch_mode: bool = false
var zoom_to_cursor: bool = false
var input_locked: bool = false
var _target_zoom: float = 1.0
var _dragging: bool = false


func _ready() -> void:
	zoom = Vector2.ONE
	_target_zoom = 1.0


func set_zoom_immediate(z: float) -> void:
	var clamped := clampf(z, min_zoom, max_zoom)
	_target_zoom = clamped
	zoom = Vector2(clamped, clamped)


func pan_by_screen_delta(screen_delta: Vector2) -> void:
	position -= screen_delta / maxf(zoom.x, 0.01)


func zoom_by_factor(factor: float, anchor_screen_pos: Vector2 = Vector2(-1.0, -1.0)) -> void:
	if factor <= 0.0:
		return
	var old_z := zoom.x
	var new_z := clampf(_target_zoom * factor, min_zoom, max_zoom)
	if anchor_screen_pos.x >= 0.0 and anchor_screen_pos.y >= 0.0:
		# Pinch-to-zoom: keep world point under pinch center anchored under the fingers
		var vp_center := get_viewport_rect().size * 0.5
		var offset_from_center := anchor_screen_pos - vp_center
		var world_before := position + offset_from_center / maxf(old_z, 0.01)
		_target_zoom = new_z
		zoom = Vector2(new_z, new_z)
		position = world_before - offset_from_center / maxf(new_z, 0.01)
	else:
		_target_zoom = new_z


func _process(delta: float) -> void:
	if input_locked:
		_dragging = false
		return
	var move := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move.x += 1.0

	if move != Vector2.ZERO:
		position += move.normalized() * (pan_speed / zoom.x) * delta
	elif not touch_mode and edge_scroll_speed > 1.0 and get_window() != null and get_window().has_focus():
		var vp_sz := get_viewport_rect().size
		var mp := get_viewport().get_mouse_position()
		var edge := 14.0
		var emove := Vector2.ZERO
		if mp.x >= 0.0 and mp.y >= 0.0 and mp.x <= vp_sz.x and mp.y <= vp_sz.y:
			if mp.x <= edge:
				emove.x -= 1.0
			elif mp.x >= vp_sz.x - edge:
				emove.x += 1.0
			if mp.y <= edge:
				emove.y -= 1.0
			elif mp.y >= vp_sz.y - edge:
				emove.y += 1.0
		if emove != Vector2.ZERO:
			position += emove.normalized() * (edge_scroll_speed / zoom.x) * delta

	var z := lerpf(zoom.x, _target_zoom, clampf(delta * 16.0, 0.0, 1.0))
	zoom = Vector2(z, z)


func _unhandled_input(event: InputEvent) -> void:
	if input_locked:
		_dragging = false
		return
	if event is InputEventMagnifyGesture:
		var mg := event as InputEventMagnifyGesture
		zoom_by_factor(mg.factor, mg.position)
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if touch_mode and mb.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			if zoom_to_cursor:
				zoom_by_factor(zoom_step, get_viewport().get_mouse_position())
			else:
				_target_zoom = clampf(_target_zoom * zoom_step, min_zoom, max_zoom)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			if zoom_to_cursor:
				zoom_by_factor(1.0 / zoom_step, get_viewport().get_mouse_position())
			else:
				_target_zoom = clampf(_target_zoom / zoom_step, min_zoom, max_zoom)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = mb.pressed
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		if touch_mode and mm.device == InputEvent.DEVICE_ID_EMULATION:
			return
		position -= mm.relative / zoom.x
	elif event is InputEventKey and event.pressed:
		var k := event as InputEventKey
		if k.keycode == KEY_PLUS or k.keycode == KEY_EQUAL:
			_target_zoom = clampf(_target_zoom * zoom_step, min_zoom, max_zoom)
		elif k.keycode == KEY_MINUS:
			_target_zoom = clampf(_target_zoom / zoom_step, min_zoom, max_zoom)
