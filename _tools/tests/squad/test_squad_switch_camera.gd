## ===== Real mainline downed control transfer and following camera =====
extends "res://_tools/tests/support/test_harness.gd"
var gs: Node
var room: Node2D
var manager: Node

## Wait for real autoload startup.
func _initialize() -> void:
	call_deferred("_run")

## Keep every failed observation visible.
## Enter authored scenes and finish real initialization before freezing combat.
func enter(path: String, third: bool = true, unlocked: bool = true) -> void:
	paused = false
	gs.call("reset_run")
	gs.set("kingslayer_unlocked", unlocked)
	gs.set("skullshatterer_unlocked", third)
	check(change_scene_to_file(_room_path(path)) == OK, "load " + path)
	await scene_changed
	room = current_scene as Node2D
	for frame: int in range(8):
		await physics_frame
	var ui: Node = room.get_node("UI")
	if bool(ui.get("level_intro_playing")):
		await ui.level_intro_finished
	for frame: int in range(8):
		await physics_frame
	manager = room.get_node_or_null("MainlineSquad")
	## 章三战斗房入场是六句剧情，cinematic 期间 switch_control 会拒绝；测试里直接推进完。
	for attempt: int in range(4):
		if manager == null or not bool(manager.get("cinematic")):
			break
		manager.call("_finish_story")
		for frame: int in range(4):
			await physics_frame
	room.process_mode = Node.PROCESS_MODE_DISABLED

## Reset actors through their genuine revive signals, without stealing control.
func reset_members() -> void:
	manager.set("failed", false)
	for actor: Node in manager.get("members"):
		actor.call("revive")
	manager.call("_select_member", 0)

## Cover each controlled role with every available survivor combination.
func down_cases() -> void:
	var actors: Array = manager.get("members")
	var camera: Camera2D = manager.get("_camera") as Camera2D
	for start: int in range(actors.size()):
		for mask: int in range(1, 1 << actors.size()):
			if (mask & (1 << start)) != 0:
				continue
			reset_members()
			manager.call("_select_member", start)
			for index: int in range(actors.size()):
				if index != start and (mask & (1 << index)) == 0:
					actors[index].call("force_down")
			actors[start].call("force_down")
			var selected: int = int(manager.get("controlled_index"))
			check(selected != start and (mask & (1 << selected)) != 0, "down transfers to living role %d mask %d" % [start, mask])
			check(not bool(manager.get("failed")), "survivor prevents failure")
			check(camera.global_position.is_equal_approx(actors[selected].global_position), "down moves camera immediately")
			for index: int in range(actors.size()):
				check(bool(actors[index].get("is_controlled")) == (index == selected), "single human owner")
			actors[start].call("revive")
			check(int(manager.get("controlled_index")) == selected, "revive does not steal control")
		reset_members()
		manager.call("set_player_autoplay", true)
		manager.call("_select_member", start)
		actors[start].call("force_down")
		check(int(manager.get("controlled_index")) != start, "autoplay transfers downed focus")
		for actor: Node in actors:
			check(not bool(actor.get("is_controlled")), "autoplay keeps human ownership off")
		manager.call("set_player_autoplay", false)
	reset_members()
	actors[0].call("force_down")
	manager.set("controlled_index", 0)
	manager.call("switch_control")
	check(int(manager.get("controlled_index")) != 0, "manual switch recovers stale downed focus")
	reset_members()
	for actor: Node in actors:
		actor.call("force_down")
	check(bool(manager.get("failed")), "only full party down fails")
	for ai: Node in manager.get("_ais"):
		check(not bool(ai.get("enabled")), "failure stops all AI")

## Check real two/three-person rooms plus single-person fallback and prior chapter.
func _run() -> void:
	gs = root.get_node("GameState")
	for path: String in ["floor2_street", "floor2_arena", "floor2_reward1", "chapter3_sandridge", "chapter3_reward3a", "chapter3_heart"]:
		await enter(path, path.begins_with("chapter3_"))
		check(manager != null, "party installed " + path)
		if manager == null:
			continue
		var camera: Camera2D = manager.get("_camera") as Camera2D
		check(camera.zoom == Vector2(2.25, 2.25), "close camera " + path)
		var actors: Array = manager.get("members")
		for index: int in range(actors.size()):
			actors[index].global_position = Vector2(160 + index * 48, 144 + index * 24)
			manager.call("_select_member", index)
			check(camera.global_position.is_equal_approx(actors[index].global_position), "switch follows " + path)
			actors[index].global_position += Vector2(80, 32)
			manager.call("_physics_process", 0.0)
			check(camera.global_position.is_equal_approx(actors[index].global_position), "motion follows " + path)
		if path == "floor2_street" or path == "chapter3_sandridge":
			down_cases()
	await enter("floor2_street", false, false)
	var solo_camera: Camera2D = room.get_node("Player/Camera2D") as Camera2D
	check(manager == null and solo_camera.zoom == Vector2(2.25, 2.25), "missing recruitment flag still close camera")
	room.get_node("Player").set("global_position", Vector2(300, 220))
	check(solo_camera.global_position.is_equal_approx(Vector2(300, 220)), "solo parent follows actor")
	room.queue_free()
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.08).timeout
	print("SQUAD_SWITCH_CAMERA_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)


## 房间场景按层分目录（#10）：floor2_* -> scene/floor2/，chapter3_* -> scene/chapter3/。
## 该测试用的是**混合层**列表，所以不能加单一前缀。
func _room_path(name: String) -> String:
	var layer: String = "floor1"
	if name.begins_with("floor2_"):
		layer = "floor2"
	elif name.begins_with("chapter3_"):
		layer = "chapter3"
	return "res://scene/%s/%s.tscn" % [layer, name]
