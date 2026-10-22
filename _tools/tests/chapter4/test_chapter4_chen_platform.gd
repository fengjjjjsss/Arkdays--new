## ===== Chen actual controller: mounted actor twenty-second execution =====
extends "res://_tools/tests/support/test_harness.gd"
## Wait for autoloads before loading actual rooms and actors.
func _initialize() -> void:
	_run.call_deferred()
## Keep precise failures and nonzero exit.
## Mounted real players are excluded from both target lists, then executed through force_down.
func _run() -> void:
	root.get_node("GameState").reset_run()
	var room: Node2D = (load("res://scene/chapter4/chapter4_boss.tscn") as PackedScene).instantiate() as Node2D
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	current_scene = room
	await process_frame
	var battle: Node = room.get_node("WaveSpawner")
	for previous: Node in battle.bosses:
		previous.queue_free()
	battle.bosses.clear()
	battle._current_wave_index = 6
	battle._load_wave()
	for boss: Node in battle.bosses:
		boss.call("finish_arrival")
		check(boss.phase == 2 and boss.shared_pool, "both final actors enter stage two")
	var squad: Node = room.get_node("MainlineSquad")
	var actor: Node2D = squad.get("members")[2] as Node2D
	actor.set("dev_invincible", false)
	var platform: Node2D = (load("res://scene/world/tactical_platform.gd") as Script).new() as Node2D
	platform.position = Vector2(480,320)
	room.add_child(platform)
	actor.global_position = platform.global_position
	check(bool(platform.call("try_mount",actor)), "real player mounted")
	var candidates: Array[Node] = [actor]
	for boss: Node in battle.bosses:
		check(boss.call("_nearest_alive",candidates) == null, "Chen and Hoshi never choose mounted actor")
	battle.call("_tick_platform_execution",19.9)
	check(actor.get("is_downed") != true, "before twenty seconds")
	battle.call("_tick_platform_execution",0.1)
	check(actor.get("is_downed") == true, "same platform twenty seconds force down")
	check(not get_nodes_in_group(&"chapter4_boss_skill_fx").is_empty(), "Chen execution has existing knife flash")
	room.queue_free()
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	print("CHEN_PLATFORM_RESULT checks=%d failures=%d" % [checks,failures])
	quit(0 if failures == 0 else 1)
