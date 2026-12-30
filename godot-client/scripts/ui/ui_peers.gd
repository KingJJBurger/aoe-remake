extends Node

## Sibling controllers, owned by a scene-tree node rather than by each
## other. This avoids reference cycles during scene teardown.
var assets_importer: RefCounted
var password_dialog: RefCounted
var saves: RefCounted
var history: RefCounted
var cheat_dialog: RefCounted
var diplomacy: RefCounted
var tech_tree: RefCounted
var results: RefCounted
var lobby_ui: RefCounted
var setup_dialog: RefCounted
var settings: RefCounted
var updater: RefCounted
var menu_screens: RefCounted
var hud: RefCounted
var mobile_hud: RefCounted
var controls: RefCounted
var action_panel: RefCounted
var tooltips: RefCounted
var theme_ui: RefCounted
var profile_store: RefCounted
var chat_ui: RefCounted
