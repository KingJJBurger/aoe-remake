extends RefCounted

## References to scene controls are captured before the HUD reparents them.
## No scene-root callbacks or controller references belong here.
const ThemeProvider := preload("res://scripts/ui_theme_provider.gd")

var theme_loader: ThemeLoader
var ui_theme_provider: ThemeProvider
var camera: CameraController
var renderer: IsoRenderer
var audio_mgr: AudioManager
var canvas_layer: CanvasLayer
var top_bar_bg: ColorRect
var top_bar: HBoxContainer
var hud_label: Label
var idle_btn: Button
var speed_btn: Button
var pause_btn: Button
var tech_btn: Button
var diplo_btn: Button
var theme_btn: Button
var music_btn: Button
var new_game_btn: Button
var mp_toggle_btn: Button
var objective_label: Label
var hover_panel: PanelContainer
var hover_label: Label
var bottom_bar: PanelContainer
var left_info: VBoxContainer
var selection_label: Label
var hint_label: Label
var action_scroll: ScrollContainer
var action_grid: GridContainer
var minimap: Minimap
var status_label: Label
var server_input: LineEdit
var user_input: LineEdit
var pass_input: LineEdit
var lobby_list: ItemList
var mp_panel: PanelContainer
var banner_label: Label


func bind(layer: CanvasLayer, game_camera: CameraController, world: IsoRenderer, sound: AudioManager, loader: ThemeLoader, provider: ThemeProvider) -> void:
	canvas_layer = layer
	camera = game_camera
	renderer = world
	audio_mgr = sound
	theme_loader = loader
	ui_theme_provider = provider
	top_bar_bg = layer.get_node("TopBarBg")
	top_bar = layer.get_node("TopBar")
	hud_label = layer.get_node("TopBar/HudLabel")
	idle_btn = layer.get_node("TopBar/IdleBtn")
	speed_btn = layer.get_node("TopBar/SpeedBtn")
	pause_btn = layer.get_node("TopBar/PauseBtn")
	tech_btn = layer.get_node("TopBar/TechBtn")
	diplo_btn = layer.get_node("TopBar/DiploBtn")
	theme_btn = layer.get_node("TopBar/ThemeBtn")
	music_btn = layer.get_node("TopBar/MusicBtn")
	new_game_btn = layer.get_node("TopBar/NewGameBtn")
	mp_toggle_btn = layer.get_node("TopBar/MpToggleBtn")
	objective_label = layer.get_node("ObjectiveLabel")
	hover_panel = layer.get_node("HoverTooltip")
	hover_label = layer.get_node("HoverTooltip/HoverLabel")
	bottom_bar = layer.get_node("BottomBar")
	left_info = layer.get_node("BottomBar/HBox/LeftInfo")
	selection_label = layer.get_node("BottomBar/HBox/LeftInfo/SelectionLabel")
	hint_label = layer.get_node("BottomBar/HBox/LeftInfo/HintLabel")
	action_scroll = layer.get_node("BottomBar/HBox/ActionScroll")
	action_grid = layer.get_node("BottomBar/HBox/ActionScroll/ActionGrid")
	minimap = layer.get_node("BottomBar/HBox/Minimap")
	status_label = layer.get_node("MpPanel/VBox/StatusLabel")
	server_input = layer.get_node("MpPanel/VBox/ServerUrl")
	user_input = layer.get_node("MpPanel/VBox/Username")
	pass_input = layer.get_node("MpPanel/VBox/Password")
	lobby_list = layer.get_node("MpPanel/VBox/LobbyList")
	mp_panel = layer.get_node("MpPanel")
	banner_label = layer.get_node("BannerLabel")
