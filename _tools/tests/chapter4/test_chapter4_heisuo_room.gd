## ===== 黑蓑实存隐藏房：平台、遗体、标题、纯Boss与胜利出口 =====
extends "res://_tools/tests/support/test_harness.gd"

## Bootstrap autoloads before loading scenes.
func _initialize() -> void:
	_run.call_deferred()

## Record independent assertions without obscuring later failures.
## Verify the fixed hidden scene and drive its real completion signal.
func _run() -> void:
	root.get_node("GameState").reset_run()
	var room: Node2D = (load("res://scene/chapter4/chapter4_hidden.tscn") as PackedScene).instantiate() as Node2D
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	current_scene = room
	await physics_frame
	await physics_frame
	var battle: Node = room.get_node("WaveSpawner")
	var boss: CharacterBody2D = room.get_node("Heisuo") as CharacterBody2D
	_check(room.get("room_title") == "4-NO.14 · 感染者的归宿", "fixed hidden title")
	_check(room.get("map_size") == Vector2i(40, 33), "actual user canvas bounds")
	_check(not bool(room.get("reward_room")) and room.get("_placeholder_panel") == null, "hidden is a combat room")
	_check(room.find_child("Camera2D", true, false).limit_right == 640 and room.find_child("Camera2D", true, false).limit_bottom == 528, "camera covers redesigned hidden room")
	_check(get_nodes_in_group(&"enemy").size() == 1 and get_nodes_in_group(&"heisuo_boss").size() == 1, "only one resident Boss")
	_check(room.get("door_list").is_empty() and battle.get("room_waves").is_empty(), "no gates or ordinary enemies")
	_check(room.get_node("FallenReunion").get_child_count() == 36, "many saved Reunion corpses")
	for corpse: Node in room.get_node("FallenReunion").get_children():
		_check(corpse is Sprite2D and not corpse.is_in_group(&"enemy"), "corpse has no actor or collision")
	var ground: TileMapLayer = room.get_node("GroundTileMapLayer") as TileMapLayer
	var platforms: int = 0
	for node: Node in room.get_children():
		if node is StaticBody2D:
			platforms += 1
			_check(node.get("platform_size") == Vector2(32, 32) and node.collision_layer == 16, "six real high-ground bodies")
			var corner: Vector2i = ground.local_to_map(node.position - Vector2(15.9, 15.9))
			for dx: int in range(2):
				for dy: int in range(2):
					var cell: Vector2i = corner + Vector2i(dx, dy)
					_check(ground.get_cell_atlas_coords(cell) == Vector2i.ZERO, "placeholder obstacle replaced by floor")
	_check(platforms == 6, "exactly six authored platforms")
	_check(not bool(boss.get("battle_started")), "title holds resident Boss dormant")
	for gate: Node in room.get("exits"):
		_check(not bool(gate.get("gate_active")), "exit locked until Boss death")
	battle.call("step", 100.0)
	_check(not bool(battle.get("completed")), "zero normal waves cannot clear hidden room")
	battle.call("_start_next_wave")
	battle.call("_start_next_wave")
	_check(bool(boss.get("battle_started")) and boss.get_node_or_null("BossHUD") != null, "start creates one active Boss and shared HUD")
	_check(boss.get("current_hp") == 300.0 and boss.call("get_defense") == 2.0 and boss.get("config").get("magic_resistance") == 1.5, "actual Boss stats")
	boss.call("_begin_clones", Vector2(328, 264))
	boss.call("_spawn_clones")
	_check(boss.get("_clones").size() == 4, "four directional clones")
	boss.process_mode = Node.PROCESS_MODE_ALWAYS ## Death playback must run while the room fixture is frozen.
	boss.set("action", &"idle")
	boss.call("_take_damage", 10000.0, null, &"direct", true)
	_check(bool(battle.get("completed")) and battle.get("completion_reason") == "boss" and bool(room.get("room_cleared")), "actual defeat opens route")
	for clone: Node in boss.get("_clones"):
		_check(not is_instance_valid(clone) or clone.is_queued_for_deletion(), "death cancels clone damage")
	_check(bool(room.get("exits")[0].get("gate_active")), "standalone return exit becomes active")
	await process_frame
	_check(get_nodes_in_group(&"chapter4_support").is_empty(), "pure Boss battle never spawns support")
	await create_timer(0.9).timeout ## Let the real death coroutine finish before releasing the fixture.
	_check(not is_instance_valid(boss), "Boss death animation releases resident")
	room.queue_free()
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.12).timeout
	print("HEISUO_ROOM_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
