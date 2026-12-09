extends Node2D

## Thin Godot 4 Client Coordinator (Zero Game Logic).
## Wires AoeGameBridge (Rust GDExtension) -> IsoRenderer, CameraController, Input & Multiplayer UI.

@onready var bridge: AoeGameBridge = $AoeGameBridge
@onready var camera: CameraController = $Camera2D
@onready var renderer: IsoRenderer = $IsoRenderer

@onready var hud_label: Label = $CanvasLayer/TopBar/HudLabel
@onready var status_label: Label = $CanvasLayer/MpPanel/VBox/StatusLabel
@onready var server_input: LineEdit = $CanvasLayer/MpPanel/VBox/ServerUrl
@onready var user_input: LineEdit = $CanvasLayer/MpPanel/VBox/Username
@onready var pass_input: LineEdit = $CanvasLayer/MpPanel/VBox/Password
@onready var lobby_list: ItemList = $CanvasLayer/MpPanel/VBox/LobbyList
@onready var mp_panel: PanelContainer = $CanvasLayer/MpPanel

var theme_loader := ThemeLoader.new()
var _sandbox_accum: float = 0.0
var _latest_snapshot: Dictionary = {}
var _drag_start_world: Vector2 = Vector2.ZERO
var _dragging_select: bool = false
var _known_lobbies: Array = []


func _ready() -> void:
	renderer.bridge = bridge
	renderer.theme_loader = theme_loader
	renderer.camera = camera

	# Boot directly into a playable 4-player Pixel Sandbox so M1 is immediately interactive!
	_start_sandbox()


func _start_sandbox() -> void:
	bridge.start_local_sandbox(2, 4, 1997)
	_sync_map_from_bridge()
	_center_camera_on_player_base()


func _sync_map_from_bridge() -> void:
	renderer.set_map_data(
		bridge.get_map_width(),
		bridge.get_map_height(),
		bridge.get_map_tiles()
	)


func _center_camera_on_player_base() -> void:
	var snap := _fetch_snapshot()
	var local_pid := bridge.get_local_player_id()
	for b in snap.get("buildings", []):
		if int(b["owner"]) == local_pid:
			var t: Dictionary = b["tile"]
			camera.position = IsoRenderer.tile_to_iso(float(t["x"]), float(t["y"]))
			return


func _process(delta: float) -> void:
	# 1. Poll Rust network client (non-blocking)
	var net_events := bridge.poll_network()
	for raw in net_events:
		_handle_net_event_json(raw)

	# 2. Step offline sandbox at 10 turns/sec when not in a network match
	_sandbox_accum += delta
	if _sandbox_accum >= 0.1:
		_sandbox_accum = 0.0
		bridge.step_local_sandbox()

	# 3. Refresh read-only render snapshot
	if bridge.has_active_world():
		var snap := _fetch_snapshot()
		if not snap.is_empty():
			renderer.update_snapshot(snap)
			_update_hud(snap)


func _fetch_snapshot() -> Dictionary:
	var raw := bridge.get_render_snapshot_json()
	if raw.is_empty():
		return {}
	var parsed = JSON.parse_string(raw)
	if parsed is Dictionary:
		_latest_snapshot = parsed
		return parsed
	return {}


func _update_hud(snap: Dictionary) -> void:
	var local_pid := bridge.get_local_player_id()
	for p in snap.get("players", []):
		if int(p["player_id"]) == local_pid:
			hud_label.text = "Food: %d | Wood: %d | Gold: %d | Stone: %d | Pop: %d/%d (Max %d) | Age: %s | Turn: %d | Zoom: %.2fx | Theme: %s" % [
				int(p["food"]),
				int(p["wood"]),
				int(p["gold"]),
				int(p["stone"]),
				int(p["pop_current"]),
				int(p["pop_capacity"]),
				int(p["pop_limit"]),
				str(p["age"]),
				int(snap.get("turn", 0)),
				camera.zoom.x,
				theme_loader.active_theme,
			]
			return


func _unhandled_input(event: InputEvent) -> void:
	if not bridge.has_active_world():
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var world_pos := get_global_mouse_position()
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging_select = true
				_drag_start_world = world_pos
				renderer.drag_box_active = true
				renderer.drag_box_rect = Rect2(world_pos, Vector2.ZERO)
			elif _dragging_select:
				_dragging_select = false
				renderer.drag_box_active = false
				_select_units_in_rect(Rect2(_drag_start_world, world_pos - _drag_start_world).abs())
				renderer.queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_issue_right_click_command(world_pos)
	elif event is InputEventMouseMotion and _dragging_select:
		var cur := get_global_mouse_position()
		renderer.drag_box_rect = Rect2(_drag_start_world, cur - _drag_start_world).abs()
		renderer.queue_redraw()
	elif event is InputEventKey and event.pressed:
		var k := event as InputEventKey
		if k.keycode == KEY_V:
			_train_villager_at_own_tc()
		elif k.keycode == KEY_TAB:
			mp_panel.visible = not mp_panel.visible


func _select_units_in_rect(rect: Rect2) -> void:
	var local_pid := bridge.get_local_player_id()
	var picked: Array[int] = []
	var click_mode := rect.size.length() < 8.0
	for u in _latest_snapshot.get("units", []):
		if int(u["owner"]) != local_pid:
			continue
		var p := IsoRenderer.tile_to_iso(float(u["pos_x_milli"]) / 1000.0, float(u["pos_y_milli"]) / 1000.0)
		if click_mode:
			if p.distance_to(rect.position) <= 22.0:
				picked.append(int(u["id"]))
				break
		elif rect.has_point(p):
			picked.append(int(u["id"]))
	renderer.selected_unit_ids = picked


func _issue_right_click_command(world_pos: Vector2) -> void:
	if renderer.selected_unit_ids.is_empty():
		return
	var packed := PackedInt32Array(renderer.selected_unit_ids)
	var tile := IsoRenderer.iso_to_tile(world_pos)

	# Check if user right-clicked a resource node
	for r in _latest_snapshot.get("resources", []):
		var rt: Dictionary = r["tile"]
		if abs(int(rt["x"]) - tile.x) <= 1 and abs(int(rt["y"]) - tile.y) <= 1:
			bridge.issue_gather_resource(packed, int(r["id"]))
			return

	bridge.issue_move_units(packed, tile.x, tile.y)


func _train_villager_at_own_tc() -> void:
	var local_pid := bridge.get_local_player_id()
	for b in _latest_snapshot.get("buildings", []):
		if int(b["owner"]) == local_pid and str(b["kind"]) == "TownCenter":
			bridge.issue_train_unit(int(b["id"]), 0)
			return


# --- Multiplayer Panel UI Callbacks ---

func _on_connect_pressed() -> void:
	status_label.text = "Connecting to %s..." % server_input.text
	bridge.connect_server(server_input.text)


func _on_register_pressed() -> void:
	bridge.register_user(user_input.text, pass_input.text)


func _on_login_pressed() -> void:
	bridge.login_user(user_input.text, pass_input.text)


func _on_refresh_lobbies_pressed() -> void:
	bridge.request_lobbies()


func _on_create_lobby_pressed() -> void:
	bridge.create_lobby("LAN XL 8P Match", 6, 8, 100)


func _on_join_lobby_pressed() -> void:
	var sel := lobby_list.get_selected_items()
	if sel.size() > 0 and sel[0] < _known_lobbies.size():
		bridge.join_lobby(str(_known_lobbies[sel[0]]["lobby_id"]))


func _on_start_match_pressed() -> void:
	bridge.set_ready(true)
	bridge.start_match()


func _on_toggle_mp_pressed() -> void:
	mp_panel.visible = not mp_panel.visible


func _handle_net_event_json(raw: String) -> void:
	var parsed = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return
	if parsed.has("event"):
		status_label.text = "Net: %s %s" % [str(parsed["event"]), str(parsed.get("reason", ""))]
	elif parsed.has("AuthOk"):
		var prof: Dictionary = parsed["AuthOk"]["profile"]
		status_label.text = "Logged in as %s (W:%d / L:%d)" % [str(prof["username"]), int(prof["wins"]), int(prof["losses"])]
		bridge.request_lobbies()
	elif parsed.has("LobbyList"):
		_known_lobbies = parsed["LobbyList"]
		lobby_list.clear()
		for l in _known_lobbies:
			lobby_list.add_item("%s (%d/%d) [%s]" % [str(l["name"]), int(l["current_players"]), int(l["max_players"]), str(l["map_size"])])
	elif parsed.has("LobbyUpdated"):
		var l: Dictionary = parsed["LobbyUpdated"]
		status_label.text = "Lobby %s: %d/%d players" % [str(l["lobby_id"]), l["slots"].size(), int(l["config"]["max_players"])]
	elif parsed.has("MatchStarted"):
		mp_panel.visible = false
		_sync_map_from_bridge()
		_center_camera_on_player_base()
		status_label.text = "Multiplayer Match Live!"
	elif parsed.has("Error"):
		status_label.text = "Error: %s" % str(parsed["Error"]["message"])
