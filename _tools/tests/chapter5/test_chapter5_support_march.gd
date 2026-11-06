## ===== 博士关底友军行军：真实编队的街道到达、分兵、门权重选、边路与百夫长守线 =====
extends "res://_tools/tests/chapter5/test_chapter5_doctor_battle.gd"

## 创建真实编队但冻结物理帧；目标选择仍使用实际成员位置与场景门权。
func support(source: String = "Red2") -> Node:
	var door: Node2D = battle.call("_door_by_id", source) as Node2D
	var unit: Node = battle.call("_spawn_unit", "support_placeholder", "support", door.global_position + (door.get("spawn_offset") as Vector2), "", "", [], 3107)
	unit.process_mode = Node.PROCESS_MODE_DISABLED
	return unit

## 把所有实际身体与行军锚一起放到检查点，模拟完成一段行军，不跳过战术选择。
func arrive(unit: Node, point: Vector2) -> void:
	for member: Node2D in unit.get("members") as Array:
		member.global_position = point
	unit.set("anchor_position", point)

## 某队按上/下路错开后的街道检查点。
func lane_point(unit: Node, stage: int) -> Vector2:
	return battle.call("_avenue_point_for", unit, stage) as Vector2

## 读取场景门坐标。
func gate_point(id: String) -> Vector2:
	return (battle.call("_door_by_id", id) as Node2D).global_position

## 改变真实门权，检查后续队伍是否及时响应占领与夺回。
func own(id: String, captured: bool) -> void:
	(battle.call("_door_by_id", id) as Node).set("captured", captured)

## 真实关底夹具只负责初始化；本例固定战斗钟以隔离波次、博士空降与支援计时。
func _run() -> void:
	gs = root.get_node("GameState")
	await enter()
	quiet()
	await process_frame
	room.process_mode = Node.PROCESS_MODE_DISABLED
	var west: Vector2 = battle.call("_avenue_point", 0) as Vector2
	var mid: Vector2 = battle.call("_avenue_point", 1) as Vector2
	var east: Vector2 = battle.call("_avenue_point", 2) as Vector2
	var first: Node = support()
	check(battle.call("_goal_for", first) == lane_point(first, 0) and not first.has_meta(&"avenue_gate"), "central spawn controls avenue_west before selecting a flank")
	var second: Node = support()
	check(int(first.get_meta(&"avenue_lane", -1)) == 0 and int(second.get_meta(&"avenue_lane", -1)) == 1, "consecutive central squads alternate upper and lower lanes")
	check((second.call("center") as Vector2).y - (first.call("center") as Vector2).y >= 60.0, "upper and lower lane squads leave the tall red gate from its two halves")
	var network: RefCounted = first.get("_routes") as RefCounted
	check(lane_point(second, 0).y - lane_point(first, 0).y >= 24.0 and lane_point(first, 0).y <= west.y and lane_point(second, 0).y > west.y, "lane checkpoints straddle the avenue point instead of sharing it")
	check(bool(network.call("contains", lane_point(first, 0))) and bool(network.call("contains", lane_point(second, 0))), "both lane checkpoints are projected onto the route network")
	var shared: RefCounted = load("res://scene/world/ground_route_grid.gd").call("for_room", room) as RefCounted
	for stage: int in range(3):
		for unit: Node in [first, second]:
			var path: PackedVector2Array = shared.call("find_path", (battle.call("_door_by_id", "Red2") as Node2D).global_position + Vector2(24, 0), lane_point(unit, stage)) as PackedVector2Array
			check(not path.is_empty() and path[path.size() - 1].distance_to(lane_point(unit, stage)) <= 12.0, "lane %d checkpoint %d is reachable open ground" % [int(unit.get_meta(&"avenue_lane")), stage])
	arrive(first, lane_point(first, 0))
	check(battle.call("_goal_for", first) == gate_point("Blue0"), "upper lane arrival branches north after reaching west")
	check(bool(first.call("holds_march_order")), "flank troops keep their gate march while defending themselves instead of chasing incidental enemies")
	arrive(second, lane_point(second, 0))
	check(battle.call("_goal_for", second) == gate_point("Blue3"), "lower lane arrival branches south")
	var main: Node = support()
	arrive(main, lane_point(main, 0))
	check(battle.call("_goal_for", main) == lane_point(main, 1) and not main.has_meta(&"avenue_gate"), "third formation continues avenue instead of all troops leaving the main street")
	check(battle.call("_goal_for", main) == lane_point(main, 1), "no mid flank assignment before actual arrival")
	arrive(main, lane_point(main, 1))
	check(battle.call("_goal_for", main) == gate_point("Blue1"), "upper lane mid arrival branches to its northern gate")
	own("Blue0", true)
	check(battle.call("_goal_for", first) == lane_point(first, 1), "captured assigned flank sends survivors to next avenue checkpoint")
	own("Blue3", true)
	var advance: Node = support()
	arrive(advance, lane_point(advance, 0))
	check(battle.call("_goal_for", advance) == lane_point(advance, 1), "already captured west gates skip redundant flank detachments")
	own("Blue1", true)
	own("Blue2", true)
	arrive(advance, lane_point(advance, 1))
	check(battle.call("_goal_for", advance) == lane_point(advance, 2), "mid ownership advances main force to avenue_east")
	own("Blue4", true)
	own("Blue5", true)
	arrive(advance, lane_point(advance, 2))
	check(battle.call("_goal_for", advance) == gate_point("Blue6"), "after east control, remaining main force attacks the central blue gate")
	own("Blue5", false)
	battle.set("_central_lanes", 1)
	var lower: Node = support()
	arrive(lower, lane_point(lower, 0))
	battle.call("_goal_for", lower)
	arrive(lower, lane_point(lower, 1))
	battle.call("_goal_for", lower)
	arrive(lower, lane_point(lower, 2))
	check(int(lower.get_meta(&"avenue_lane", -1)) == 1 and battle.call("_goal_for", lower) == gate_point("Blue5"), "lower lane takes the northern gate when its own southern gate is already captured")
	own("Blue5", true)
	own("Blue0", false)
	own("Blue3", false)
	own("Blue1", false)
	own("Blue2", false)
	own("Blue4", false)
	own("Blue5", false)
	var north: Node = support("Red0")
	var south: Node = support("Red1")
	check(battle.call("_goal_for", north) == gate_point("Blue0"), "small northern red gate attacks map-edge blue gate directly")
	check(battle.call("_goal_for", south) == gate_point("Blue3"), "small southern red gate attacks lower edge directly")
	own("Blue0", true)
	check(battle.call("_goal_for", north) == gate_point("Blue1"), "north force follows edge ownership changes")
	own("Blue3", true)
	check(battle.call("_goal_for", south) == gate_point("Blue4"), "south force continues along bottom edge, not the closer interior Blue2")
	var centurion: Node = support()
	centurion.set_meta(&"centurion_ally", true)
	battle.call("_goal_for", centurion)
	var router: RefCounted = centurion.get("_routes") as RefCounted
	var legs: Array[Vector2] = [battle.call("_centurion_waypoint", 0) as Vector2, battle.call("_centurion_waypoint", 1) as Vector2, battle.call("_centurion_waypoint", 2) as Vector2]
	check(battle.call("_goal_for", centurion) == legs[0] and bool(router.call("contains", legs[0])), "centurion starts the avenue march at the west waypoint")
	arrive(centurion, legs[0])
	check(battle.call("_goal_for", centurion) == legs[1], "reaching a waypoint marches straight on instead of stopping at a contested stretch")
	arrive(centurion, legs[1])
	check(battle.call("_goal_for", centurion) == legs[2], "uncaptured flank gates never hold the march back")
	var decoy: Node2D = Node2D.new()
	room.add_child(decoy)
	decoy.add_to_group(&"enemy")
	decoy.global_position = legs[1] + Vector2(0, 100)
	check(battle.call("_goal_for", centurion) == legs[2] and centurion.get("priority_target") == null, "centurion stays on avenue instead of chasing an off-street enemy")
	decoy.global_position = legs[1] + Vector2(-60, 0)
	check(battle.call("_goal_for", centurion) == legs[2] and centurion.get("priority_target") == null, "centurion does not turn back for an enemy behind the march")
	decoy.global_position = legs[1] + Vector2(40, 0)
	var engage: Vector2 = battle.call("_goal_for", centurion) as Vector2
	check(centurion.get("priority_target") != null and engage.distance_to(decoy.global_position) <= 12.0 and bool(router.call("contains", engage)), "centurion walks along the avenue to fight a street enemy ahead")
	check(str(centurion.get("tactical_mode")) == "hold_key" and centurion.get("objective_position") == legs[2], "engaging keeps the next waypoint as the strategic objective")
	decoy.queue_free()
	arrive(centurion, legs[2])
	own("Blue0", false)
	check(battle.call("_goal_for", centurion) == legs[2], "lost gates never pull the centurion back along the avenue")
	for old: Node in (battle.get("units") as Array).duplicate():
		if is_instance_valid(old):
			old.queue_free()
	(battle.get("units") as Array).clear()
	for fortress: Node in battle.get("fortresses") as Array:
		if is_instance_valid(fortress):
			fortress.queue_free()
	for index: int in range(3):
		await physics_frame
	for gate: String in ["Blue0", "Blue3"]:
		own(gate, false)
	(battle.get("_avenue_arrivals") as Array).fill(0)
	battle.set("_central_lanes", 0)
	var walkers: Array[Node] = [support(), support()]
	for walker: Node in walkers:
		walker.process_mode = Node.PROCESS_MODE_ALWAYS
	Engine.time_scale = 4.0
	var closest: float = INF
	for frame: int in range(1500):
		for walker: Node in walkers:
			walker.set("goal_position", battle.call("_goal_for", walker))
		closest = minf(closest, (walkers[0].call("center") as Vector2).distance_to(walkers[1].call("center") as Vector2))
		if walkers[0].has_meta(&"avenue_gate") and walkers[1].has_meta(&"avenue_gate"):
			break
		await physics_frame
	for walker: Node in walkers:
		check(walker.has_meta(&"avenue_gate") and (walker.call("center") as Vector2).distance_to(lane_point(walker, 0)) <= 24.0, "a real formation physically walks from central Red2 to its west lane before splitting")
	check(str(walkers[0].get_meta(&"avenue_gate", "")) == "Blue0" and str(walkers[1].get_meta(&"avenue_gate", "")) == "Blue3", "simultaneous squads split to the northern and southern gates")
	check(closest >= 16.0, "simultaneous lane squads share the single avenue road without stacking into one body (closest %.1f)" % closest)
	Engine.time_scale = 1.0
	print("CHAPTER5_SUPPORT_MARCH checks=%d failures=%d" % [checks, failures])
	current_scene.queue_free()
	for index: int in range(6):
		await process_frame
	gs.call("reset_run")
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2, true, false, true).timeout
	quit(0 if failures == 0 else 1)
