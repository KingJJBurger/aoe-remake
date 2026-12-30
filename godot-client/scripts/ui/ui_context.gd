extends RefCounted

## Per-scene state, queries and requests. Services have no dependency on UI controllers.
const GameSession := preload("res://scripts/ui/game_session.gd")
const SceneViews := preload("res://scripts/ui/scene_views.gd")
const UiEvents := preload("res://scripts/ui/ui_events.gd")
const DialogState := preload("res://scripts/ui/dialog_state.gd")
const PreferenceState := preload("res://scripts/ui/preference_state.gd")
const HudState := preload("res://scripts/ui/hud_state.gd")
const SelectionQueries := preload("res://scripts/ui/selection_queries.gd")
const LayoutMetrics := preload("res://scripts/ui/layout_metrics.gd")
const ProductionInfo := preload("res://scripts/ui/production_info.gd")
const EntityInfo := preload("res://scripts/ui/entity_info.gd")

var events := UiEvents.new()
var dialogs := DialogState.new()
var preferences := PreferenceState.new()
var hud := HudState.new()
var selection: SelectionQueries
var layout: LayoutMetrics
var production: ProductionInfo
var entities: EntityInfo


func _init(session: GameSession, views: SceneViews) -> void:
	selection = SelectionQueries.new(session, views)
	layout = LayoutMetrics.new(session, views)
	production = ProductionInfo.new(session, views)
	entities = EntityInfo.new(session, views, selection)
