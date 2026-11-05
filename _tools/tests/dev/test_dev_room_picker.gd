## ===== F1 all-room picker coverage and actual scene transitions =====
extends "res://_tools/tests/support/test_harness.gd"


## Run after autoload menus finish building their controls.
func _initialize() -> void:
	call_deferred("_run")

## Report a failing condition without hiding later coverage.
## Validate every registry entry, real bound buttons and two direct-room jumps.
func _run() -> void:
	await process_frame
	var dev: Node = root.get_node("DevMenu")
	var entries: Array = dev.call("room_entries")
	var paths: Dictionary = {}
	var chosen: Dictionary = {}
	var reward: Dictionary = {}
	_check(entries.size() >= 66, "all existing rooms plus layered events, excluding retired fourth-floor workshop")
	var route_entries: int = 0
	for entry: Dictionary in entries:
		var path: String = str(entry["path"])
		if entry.has("chapter5_plan"):
			## 第五层选路试玩入口（测试性质）复用第一张普通图场景，另带显式路径串；不计入去重。
			route_entries += 1
			_check(entry["chapter5_plan"] == ["c5_normal_1", "hard", "extreme"], "Floor 5 route entry carries the normal -> hard -> extreme plan")
			continue
		_check(not paths.has(path), "room picker contains no duplicate path: " + path)
		_check(ResourceLoader.exists(path, "PackedScene"), "room target exists: " + path)
		paths[path] = entry
		if path.ends_with("chapter4_normal_6.tscn"):
			chosen = entry
		if path.ends_with("chapter4_reward_3.tscn"):
			reward = entry
	_check(route_entries == 1, "exactly one Floor 5 route entry")
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Chapter4Route.REGISTRY_PATH))
	for room: Dictionary in registry["rooms"]:
		if not bool(room.get("dev_visible", true)):
			_check(not paths.has(str(room["scene_path"])), "retired room hidden from F1")
			continue
		var path: String = str(room["scene_path"])
		_check(paths.has(path) and str(paths[path]["name"]) == str(room["title"]), "registry title and scene retained: " + str(room["id"]))
	var list: Node = dev.find_child("LevelList", true, false)
	_check(list != null and list.get_child_count() == entries.size(), "scroll list exposes every direct-room button")
	for index: int in range(entries.size()):
		var button: Button = list.get_child(index) as Button
		_check(button != null and button.text.contains((load("res://scene/world/room_presentation.gd") as Script).call("title_without_number", str(entries[index]["name"]))), "button matches room label without its number")
		var connections: Array = button.pressed.get_connections()
		_check(connections.size() == 1 and connections[0]["callable"].get_bound_arguments() == [entries[index]], "button routes to its exact room dictionary")
	var gs: Node = root.get_node("GameState")
	gs.set("damage_bonus", 3)
	dev.call("_goto_level", chosen)
	for frame: int in range(8):
		await process_frame
	_check(current_scene != null and current_scene.get("room_id") == "normal_6", "actual jump reaches requested fixed map")
	_check(int(gs.get("damage_bonus")) == 3, "direct jump preserves run growth")
	_check(gs.get("chapter4_route_state").is_empty(), "direct preview does not manufacture route achievements")
	dev.call("_goto_level", reward)
	for frame: int in range(8):
		await process_frame
	_check(current_scene != null and current_scene.get("room_id") == "reward_3", "actual jump reaches requested reward room")
	_check(int(gs.get("damage_bonus")) == 3, "reward jump preserves run growth")
	current_scene.queue_free()
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.12).timeout
	print("DEV_ROOM_PICKER_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
