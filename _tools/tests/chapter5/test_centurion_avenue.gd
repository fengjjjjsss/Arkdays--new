## ===== 百夫长十三人整队仅走大道：实际物理往返，不允许小巷捷径 =====
extends "res://_tools/tests/chapter5/test_chapter5_support_march.gd"

## 使用真实Boss场地、完整百夫长编队，隔离敌军后逐物理帧检查全员脚点。
func _run() -> void:
	gs = root.get_node("GameState")
	await enter()
	quiet()
	room.process_mode = Node.PROCESS_MODE_DISABLED
	battle.set("enabled", false)
	battle.set_process(false)
	battle.process_mode = Node.PROCESS_MODE_DISABLED
	for old: Node in (battle.get("units") as Array).duplicate():
		if is_instance_valid(old):
			old.queue_free()
	(battle.get("units") as Array).clear()
	for fortress: Node in battle.get("fortresses") as Array:
		if is_instance_valid(fortress):
			fortress.queue_free()
	for index: int in range(3):
		await physics_frame
	var entrance: Node2D = battle.call("_door_by_id", "Red2") as Node2D
	var unit: Node = battle.call("_spawn_unit", "c5_centurion_ally13", "support", entrance.global_position + Vector2(40, 0), "", "", [], 12091)
	unit.set_meta(&"centurion_ally", true)
	unit.process_mode = Node.PROCESS_MODE_ALWAYS
	var outside: int = 0
	var still_frames: int = 0
	var longest_still: int = 0
	var last_center: Vector2 = unit.call("center") as Vector2
	for gate: String in ["Blue0", "Blue3", "Blue1", "Blue2", "Blue5", "Blue4"]:
		own(gate, false)
	for stage: int in [0, 1, 2]:
		battle.call("_goal_for", unit)
		var goal: Vector2 = battle.call("_centurion_waypoint", stage) as Vector2
		check(bool((unit.get("_routes") as RefCounted).call("contains", goal)), "stage %d waypoint lies on the avenue" % stage)
		var reached: bool = false
		for frame: int in range(3500):
			unit.set("goal_position", battle.call("_goal_for", unit))
			var router: RefCounted = unit.get("_routes") as RefCounted
			for member: Node2D in unit.get("members") as Array:
				if not bool(router.call("contains", member.global_position)):
					outside += 1
					if outside < 5:
						print("OUTSIDE ", member.name, " ", member.global_position)
			var body_center: Vector2 = unit.call("center") as Vector2
			if body_center.distance_to(last_center) < 0.05:
				still_frames += 1
				longest_still = maxi(longest_still, still_frames)
			else:
				still_frames = 0
			last_center = body_center
			if body_center.distance_to(goal) < 64.0 and (unit.get("anchor_position") as Vector2).distance_to(goal) < 25.0:
				reached = true
				break
			await physics_frame
		check(reached, "all thirteen bodies physically progress along avenue stage %d without alley deadlock" % stage)
		print("CENTURION_STAGE %d reached=%s center=%s anchor=%s still=%d" % [stage, reached, unit.call("center"), unit.get("anchor_position"), longest_still])
	check(outside == 0, "every member remains on avenue/plaza throughout the march")
	check(longest_still < 60, "the march never stands still for a second with every flank gate still enemy-held (%d frames)" % longest_still)
	var leader: Node = (unit.get("members") as Array)[0] as Node
	var pose_frames: int = 0
	for frame: int in range(180):
		unit.set("goal_position", battle.call("_goal_for", unit))
		var sprite: AnimatedSprite2D = leader.get("animated_sprite") as AnimatedSprite2D
		if sprite.animation == &"idle" and sprite.is_playing():
			pose_frames += 1
		await physics_frame
	check(pose_frames > 0, "the centurion plants his sword once he stands still at the end of the avenue (%d frames)" % pose_frames)
	var clock: float = float(battle.get("battle_time"))
	battle.set("battle_time", 10.0)
	unit.set_meta(&"centurion_leg", 1)
	battle.call("_goal_for", unit)
	var stalled: Vector2 = unit.call("center") as Vector2
	unit.set("anchor_position", stalled + Vector2(90, 0))
	battle.call("_goal_for", unit)
	battle.set("battle_time", 12.0)
	battle.call("_goal_for", unit)
	check(int(battle.get("centurion_unsticks")) == 0, "a brief pause does not reset the march")
	battle.set("battle_time", 13.5)
	battle.call("_goal_for", unit)
	var anchor: Vector2 = unit.get("anchor_position") as Vector2
	check(int(battle.get("centurion_unsticks")) == 1 and anchor.distance_to(stalled) <= 12.0 and bool((unit.get("_routes") as RefCounted).call("contains", anchor)), "a march frozen for three seconds pulls its anchor back to the real body center on the avenue")
	battle.set("battle_time", clock)
	check((unit.get("members") as Array).size() == 9, "test retains full centurion and eight escorts")
	var router: RefCounted = unit.get("_routes") as RefCounted
	var route: PackedVector2Array = router.call("find_path", battle.call("_avenue_point", 0), battle.call("_avenue_point", 2))
	check(route.size() > 0, "restricted avenue connects west and east")
	for point: Vector2 in route:
		check(bool(router.call("contains", point)), "every path waypoint is inside avenue")
	var edge: Vector2 = Vector2(328, 360)
	var motion: Vector2 = router.call("constrain_motion", edge, Vector2(0, -32)) as Vector2
	check(bool(router.call("contains", edge + motion)), "combat spacing or knockback cannot push a member into a side alley")
	current_scene.queue_free()
	for index: int in range(6):
		await process_frame
	gs.call("reset_run")
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2, true, false, true).timeout
	print("CENTURION_ROAD checks=%d failures=%d outside=%d" % [checks, failures, outside])
	quit(0 if failures == 0 else 1)
