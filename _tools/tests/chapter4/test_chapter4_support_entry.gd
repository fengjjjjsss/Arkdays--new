## ===== Crowded support entrances: actual feet, movement, counters and wide leaves =====
extends "res://_tools/tests/support/test_harness.gd"
## Start with initialized autoloads.
func _initialize() -> void:
	_run.call_deferred()
## Record all failures before exiting.
## Reproduce the stationary loose slot beyond the old 23px center circle.
func _crowd(count: int, required: int, locked: bool) -> void:
	root.get_node("GameState").reset_run()
	var room: Node2D = (load("res://scene/chapter4/chapter4_normal_1.tscn") as PackedScene).instantiate() as Node2D
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	current_scene = room
	await physics_frame
	var battle: Node = room.get_node("WaveSpawner") as Node
	var door: Node2D = room.get_node("Blue2") as Node2D
	battle.doors.assign([door])
	door.capture_required = required
	if locked:
		door.lock_capture(room, 10.0)
	for index: int in range(count / 3):
		var unit: Node2D = battle.call("_spawn_unit", "support_placeholder", "support", door.global_position + Vector2(0,35)) as Node2D
		unit.anchor_position = door.global_position
		unit.goal_position = battle.call("_goal_for", unit)
		for member: Node2D in unit.alive_members():
			var actor: Node2D = member as Node2D
			actor.process_mode = Node.PROCESS_MODE_ALWAYS
			actor.set_physics_process(false)
			actor.formation_offset = Vector2(0,35)
			actor.global_position = door.global_position + Vector2(0,35)
			_check(actor.formation_goal() == door.global_position, "outside-circle loose slot releases formation offset")
	await physics_frame
	for frame: int in range(120):
		for unit: Node2D in battle.units.duplicate():
			if not is_instance_valid(unit):
				continue
			unit.goal_position = battle.call("_goal_for", unit)
			for member: Node2D in unit.alive_members():
				member.call("_physics_process", 1.0/60.0)
		battle.call("_process_contacts", 1.0/60.0)
		await physics_frame
	_check(door.captured == (not locked), "crowd reaches required capture without changing threshold")
	_check(door.support_progress == (0 if locked else required), "locked entrants still disappear without counting")
	_check(battle.call("_team_count", "support") == (0 if locked or count == required else 1), "entrants consumed; excess soldiers retained")
	room.queue_free()
	await process_frame
## Entrance width follows actual leaf count and never expands its approach depth.
func _width() -> void:
	var door: Node2D = (load("res://scene/chapter4/chapter4_door.gd") as Script).new() as Node2D
	door.door_columns = 8
	root.add_child(door)
	_check(door.contains_support_entrance(Vector2(55,20)), "outer central-door leaf accepts nearby feet")
	_check(not door.contains_support_entrance(Vector2(65,0)), "outside door width rejected")
	_check(not door.contains_support_entrance(Vector2(0,24)), "distant crowd not counted remotely")
	door.queue_free()
	await process_frame
## Exercise normal, final, surplus and locked crowds with real physics movement.
func _run() -> void:
	await _crowd(12,10,false)
	await _crowd(15,15,false)
	await _crowd(18,15,false)
	await _crowd(15,15,true)
	await _width()
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2,true,false,true).timeout
	print("SUPPORT_ENTRY_RESULT checks=%d failures=%d" % [checks,failures])
	quit(0 if failures == 0 else 1)
