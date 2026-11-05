## ===== Tactical priorities and actual ordered formation marching =====
extends "res://_tools/tests/support/test_harness.gd"

## Avoid compiling game classes before autoload initialization in a standalone script.
func _initialize() -> void:
	_run.call_deferred()

## Validate doctrine on real maps, then ordinary formation walking with an incidental target.
func _run() -> void:
	await _priorities()
	await _march("normal_1", "weak_phalanx_melee6")
	await _march("hard_3", "strong_group_car2")
	await _march("extreme_1", "strong_phalanx_drone16")
	await _lure()
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await process_frame
	OS.delay_msec(100) ## Flush stopped audio after accelerated physics fixtures.
	print("CHAPTER4_TACTICS_RESULT: checks=%d failures=%d" % [checks,failures])
	quit(0 if failures == 0 else 1)

## Record all failures without abandoning independent fixtures.
## Freeze ordinary waves and party while retaining original doors, walls and high platforms.
func _room(id: String) -> Node2D:
	root.get_node("GameState").reset_run()
	var room: Node2D = (load("res://scene/chapter4/chapter4_%s.tscn" % id) as PackedScene).instantiate() as Node2D
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	for actor: Node in get_nodes_in_group(&"player"):
		actor.remove_from_group(&"player")
	return room

## Add a living stationary support body that can be selected and damaged by real actors.
func _friendly(room: Node2D, point: Vector2) -> Node2D:
	var actor: Variant = load("res://resources/enemies/common/chapter4_actor.gd").new()
	actor.configure(load("res://resources/config/chapter4_unit_catalog.gd").actor_config("support_placeholder"),"support",null,Vector2.ZERO)
	actor.position = point
	room.add_child(actor)
	actor.current_hp = 100000.0
	actor.set_physics_process(false)
	return actor as Node2D

## Place fixtures only for isolated decision tests; physical marching tests never teleport members.
func _place(unit: Variant, point: Vector2) -> void:
	unit.anchor_position = point
	for member: Node2D in unit.members:
		member.global_position = point + member.get("formation_offset")

## Confirm checkpoint precedence, normal squad recapture, defense priorities and assigned response targets.
func _priorities() -> void:
	var room: Node2D = _room("normal_1")
	await physics_frame
	await physics_frame
	for actor: Node in get_nodes_in_group(&"player"):
		actor.remove_from_group(&"player")
	var battle: Variant = room.get_node("WaveSpawner")
	var doors: Array = battle.doors
	var lost: Variant = doors[0]
	for index: int in range(lost.capture_required):
		lost.accept_support(700 + index)
	_check(battle.counterattacks[0]["target_gate"] == lost.gate_id, "occupation queue records the actual lost gate")
	battle._dispatch_counterattack()
	_check(battle.units[0].response_gate_id == lost.gate_id, "actually deployed response inherits queued lost gate")
	_check(battle.units[0].checkpoint_route.is_empty(), "actual response deployment skips ordinary routes")
	for unit: Node in battle.units:
		unit.queue_free()
	battle.units.clear()
	await process_frame
	battle.counterattacks.clear()
	var squad: Variant = battle._spawn_unit("weak_squad_police4", "enemy", doors[1].global_position + doors[1].spawn_offset, "Blue1")
	_check(squad.checkpoint_route.is_empty(), "ordinary squads do not inherit formation checkpoints")
	_check(battle._goal_for(squad) == lost.global_position and squad.can_recapture_gate(lost.gate_id), "ordinary squad prioritizes lost gate")
	var phalanx: Variant = battle._spawn_unit("weak_phalanx_melee6", "enemy", doors[1].global_position + doors[1].spawn_offset, "Blue1")
	_check(phalanx.checkpoint_route.size() == room.encounter.checkpoint_routes["Blue1"].size() and phalanx.checkpoint_route.size() >= 2, "normal wave assigns saved per-door route")
	_check(battle._goal_for(phalanx) == phalanx.checkpoint_route[0], "checkpoint overrides lost-gate diversion")
	_check(not phalanx.can_recapture_gate(lost.gate_id), "formation marching is not a gate recapture assignment")
	_place(phalanx,lost.global_position)
	battle._process_contacts(5.0)
	_check(lost.captured and lost.recapture_progress == 0.0, "physical proximity cannot make checkpoint formation recapture")
	for index: int in range(phalanx.checkpoint_route.size()):
		_place(phalanx,phalanx.checkpoint_route[index])
		battle._goal_for(phalanx)
		_check(phalanx.checkpoint_index == index + 1, "checkpoint progress is ordered and retained")
	battle._goal_for(phalanx)
	_check(phalanx.tactical_mode == "protect_blue", "phalanx protects surviving blue gates before reclaiming a lost gate")
	var group: Variant = battle._spawn_unit("strong_group_car2", "enemy", doors[2].global_position + doors[2].spawn_offset, "Blue2")
	for index: int in range(group.checkpoint_route.size()):
		_place(group,group.checkpoint_route[index])
		battle._goal_for(group)
	_check(battle._goal_for(group) == group.key_position and group.tactical_mode == "hold_key", "group holds final key checkpoint after route")
	var gate_threat: Node2D = _friendly(room, doors[3].global_position + Vector2(40,20))
	_check(battle._goal_for(group) == gate_threat.global_position and group.tactical_mode == "protect_blue", "threatened surviving blue gate outranks key holding")
	gate_threat.queue_free()
	await process_frame
	var roam: Node2D = _friendly(room,(room.get_node("Player") as Node2D).global_position)
	group.post_route_order = "chase"
	var pursuit: Vector2 = battle._goal_for(group)
	_check(pursuit == roam.global_position and group.tactical_mode == "chase", "post-route pursuit is configurable and targets friendly units")
	group.post_route_order = "hold_key"
	roam.queue_free()
	await process_frame
	var responder: Variant = battle._spawn_unit("weak_phalanx_melee6", "enemy", lost.global_position + Vector2(120,20), "Blue1", lost.gate_id)
	_check(not responder.checkpoints_pending(), "occupation response bypasses ordinary phalanx checkpoints")
	var guard: Node2D = _friendly(room,lost.global_position + Vector2(40,40))
	var decoy: Node2D = _friendly(room,responder.center() + Vector2(0,70))
	_check(battle._goal_for(responder) == guard.global_position and responder.tactical_mode == "clear_gate", "response clears assigned gate area before recapture and ignores closer outside decoy")
	_check(responder.priority_target.get_ref() == guard, "actor preference retains assigned gate defender")
	var member: Variant = responder.members[0]
	_check(member.choose_target() == guard, "real actor selects gate defender before incidental closer target")
	guard.queue_free()
	await process_frame
	_check(battle._goal_for(responder) == lost.global_position and responder.tactical_mode == "recapture", "response moves onto its assigned gate after clearing defenders")
	_check(responder.can_recapture_gate(lost.gate_id) and not responder.can_recapture_gate(doors[1].gate_id), "response recapture is limited to assigned gate")
	lost.advance_recapture(5.0,true,false)
	battle._goal_for(responder)
	_check(responder.response_gate_id.is_empty(), "fulfilled response returns to ordinary defense doctrine")
	decoy.queue_free()
	room.queue_free()
	await process_frame
	await process_frame

## 诱饵：第四层编队成员被小丑盒子吸引后实际折返走向盒子，计时到期后恢复编队。
func _lure() -> void:
	var room: Node2D = _room("normal_1")
	await physics_frame
	await physics_frame
	for actor: Node in get_nodes_in_group(&"player"):
		actor.remove_from_group(&"player")
	var battle: Variant = room.get_node("WaveSpawner")
	var door: Variant = battle.doors[0]
	var spawn: Vector2 = door.global_position + door.spawn_offset
	var unit: Variant = battle._spawn_unit("weak_phalanx_melee6","enemy",spawn,door.gate_id)
	unit.process_mode = Node.PROCESS_MODE_ALWAYS
	for frame: int in range(150):
		unit.goal_position = battle._goal_for(unit)
		await physics_frame
	var box: Node2D = Node2D.new()
	room.add_child(box)
	box.global_position = spawn
	var member: Variant = unit.members[0]
	var start: float = (member as Node2D).global_position.distance_to(spawn)
	_check(start > 24.0, "lure fixture: member marched away from the door first (%.1f)" % start)
	for actor: Variant in unit.members:
		actor.apply_lure(box, 3.0)
	for frame: int in range(90):
		unit.goal_position = battle._goal_for(unit)
		await physics_frame
	var lured: float = (member as Node2D).global_position.distance_to(spawn)
	_check(lured < start - 16.0, "floor-4 formation member walks back toward the decoy box (%.1f -> %.1f)" % [start, lured])
	_check(float(member.get("_lure_left")) < 3.0 and float(member.get("_lure_left")) > 0.0, "floor-4 actor counts down the lure timer")
	box.queue_free()
	room.queue_free()
	await process_frame
	await process_frame

## Actually march around unchanged walls, visiting every checkpoint while a nearby enemy distracts actors.
func _march(id: String, template_id: String) -> void:
	var room: Node2D = _room(id)
	await physics_frame
	await physics_frame
	for actor: Node in get_nodes_in_group(&"player"):
		actor.remove_from_group(&"player")
	var battle: Variant = room.get_node("WaveSpawner")
	var door: Variant = battle.doors[0]
	var unit: Variant = battle._spawn_unit(template_id,"enemy",door.global_position + door.spawn_offset,door.gate_id)
	unit.process_mode = Node.PROCESS_MODE_ALWAYS
	## 编队接敌后打完再走，诱饵必须打得死；打不死的靶子会把编队永远留在原地。
	var distraction: Node2D = _friendly(room, unit.checkpoint_route[0] + Vector2(8,0))
	distraction.set("current_hp", 8.0)
	var expected_steps: int = unit.checkpoint_route.size()
	var steps: int = 0
	for frame: int in range(6000):
		unit.goal_position = battle._goal_for(unit)
		await physics_frame
		steps = maxi(steps, unit.checkpoint_index)
		if not unit.checkpoints_pending():
			break
	_check(not unit.checkpoints_pending() and steps == expected_steps and expected_steps >= 2, id + template_id + " physically completes every saved checkpoint steps=%d/%d center=%s anchor=%s path=%s route=%s" % [steps, expected_steps, str(unit.center()), str(unit.anchor_position), str(unit.get("_anchor_path")), str(unit.checkpoint_route)])
	_check(not is_instance_valid(distraction) or float(distraction.get("current_hp")) < 8.0, id + template_id + " fights the target on its route, then resumes the checkpoint march")
	_check(unit.alive_members().size() == unit.members.size(), "formation route completes without sacrificing members")
	print("TACTICAL_MARCH: ",id," ",template_id," points=",steps," center=",unit.center())
	room.queue_free()
	await process_frame
	await process_frame