## ===== Route entry selects a saved room; never constructs map geometry =====
extends Node

## Resume the current route or start a new one, then load the exact authored scene.
func _ready() -> void:
	if GameState.chapter4_route_state.is_empty():
		_open_room.call_deferred("res://scene/chapter4/chapter4_start.tscn")
		return
	var route: Chapter4Route = Chapter4Route.new()
	if GameState.chapter4_route_state.is_empty() or not route.restore(GameState.chapter4_route_state):
		GameState.chapter4_loot.clear()
		route.start(int(Time.get_unix_time_from_system() * 1000.0))
	GameState.chapter4_route_state = route.capture()
	GameState.current_level_index = 27 + route.depth
	_open_room.call_deferred(str(route.current_room()["scene_path"]))

## Report failures instead of silently presenting an empty room.
func _open_room(path: String) -> void:
	var error: Error = preload("res://scene/world/room_transition.gd").go(path)
	if error != OK:
		push_error("Chapter four could not load authored room: %s (%d)" % [path, error])
