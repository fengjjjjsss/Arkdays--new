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
## D02: a vertical 2 columns × 10 rows door group accepts support on its outer leaves through the real contact pass.
## The old prefilter used columns×8 with a fixed 23px half height (29px for this shape) and dropped the soldier
## standing 64px down the leaf before the final entrance test could ever see it.
func _wide_rows() -> void:
	root.get_node("GameState").reset_run()
	var room: Node2D = (load("res://scene/chapter4/chapter4_normal_1.tscn") as PackedScene).instantiate() as Node2D
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	current_scene = room
	await physics_frame
	var battle: Node = room.get_node("WaveSpawner") as Node
	var door: Node2D = room.get_node("Blue2") as Node2D
	battle.doors.assign([door])
	door.door_columns = 2
	door.door_rows = 10
	door.capture_required = 10
	door.support_left = 100000.0
	door.support_progress = 0.0
	_check(door.call("wide_entrance") == true, "two columns of ten rows is a wide door group")
	_check(is_equal_approx(float(door.call("support_prefilter_reach")), sqrt(16.0*16.0 + 95.0*95.0)), "the prefilter reach is the entrance rectangle's circumscribed circle (%.1f)" % float(door.call("support_prefilter_reach")))
	## 竖向门组外侧门叶要计入（D02 的审计现场就是这个点：旧预筛按 23px 半高把它提前筛掉了）。
	## 只取这一个采样点：本房间里门组另一侧（y=-64）紧贴墙体，入口射线的"墙后遮挡"会把它挡掉，
	## 那属于地图几何而不是门幅判定；门幅契约本身另有 wide_entrance / 预筛外接圆两条断言覆盖。
	_check(await _wide_row_case(battle, door, Vector2(-5, 64)), "support at (-5, 64) counts on the real contact pass")
	room.queue_free()

## 单个外侧门叶用例：真实支援编队 + 真实 `_process_contacts`。
## 每段都新建编队并清空门的已入内登记；移动成员后再等一帧，确保物理与门侧读数一致。
func _wide_row_case(battle: Node, door: Node2D, offset: Vector2) -> bool:
	var unit: Node2D = battle.call("_spawn_unit", "support_placeholder", "support", door.global_position + Vector2(120, 0)) as Node2D
	unit.anchor_position = door.global_position
	door.set("_entered_support", {})
	var members: Array = unit.call("alive_members") as Array
	if members.is_empty():
		return false
	var member: Node2D = members[0] as Node2D
	member.set_physics_process(false)
	member.global_position = door.global_position + offset
	await physics_frame
	## 接触前归零：`advance_recapture` 会在无人驻留时衰减进度，只看"该落点这一轮能否计 1 人"。
	door.support_progress = 0.0
	battle.call("_process_contacts", 1.0/60.0)
	var counted: bool = is_equal_approx(float(door.support_progress), 1.0)
	if not counted:
		print("WIDE_ROW_DEBUG offset=", offset, " progress=", door.support_progress,
			" gate=", door.call("contains_support_entrance", member.global_position),
			" local=", door.to_local(member.global_position),
			" queued=", member.is_queued_for_deletion(), " in_units=", (battle.get("units") as Array).has(unit))
	unit.queue_free()
	await process_frame
	await process_frame
	return counted
	await process_frame
## Exercise normal, final, surplus and locked crowds with real physics movement.
func _run() -> void:
	await _crowd(12,10,false)
	await _crowd(15,15,false)
	await _crowd(18,15,false)
	await _crowd(15,15,true)
	await _width()
	await _wide_rows()
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2,true,false,true).timeout
	print("SUPPORT_ENTRY_RESULT checks=%d failures=%d" % [checks,failures])
	quit(0 if failures == 0 else 1)
