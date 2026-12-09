class_name CameraController
extends Camera2D

## Smooth stepless zoom (clean Nearest-Neighbor pixel scaling) + WASD/arrow/MMB camera pan.

@export var min_zoom: float = 0.35
@export var max_zoom: float = 4.0
@export var zoom_step: float = 1.12
@export var pan_speed: float = 650.0

var _target_zoom: float = 1.0
var _dragging: bool = false


func _ready() -> void:
	zoom = Vector2.ONE
	_target_zoom = 1.0


func _process(delta: float) -> void:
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

	var z := lerpf(zoom.x, _target_zoom, clampf(delta * 16.0, 0.0, 1.0))
	zoom = Vector2(z, z)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_target_zoom = clampf(_target_zoom * zoom_step, min_zoom, max_zoom)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_target_zoom = clampf(_target_zoom / zoom_step, min_zoom, max_zoom)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = mb.pressed
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		position -= mm.relative / zoom.x
	elif event is InputEventKey and event.pressed:
		var k := event as InputEventKey
		if k.keycode == KEY_PLUS or k.keycode == KEY_EQUAL:
			_target_zoom = clampf(_target_zoom * zoom_step, min_zoom, max_zoom)
		elif k.keycode == KEY_MINUS:
			_target_zoom = clampf(_target_zoom / zoom_step, min_zoom, max_zoom)
