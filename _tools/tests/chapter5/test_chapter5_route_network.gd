## ===== 博士关底路线网络：走廊覆盖全部门且连通、单位分类（除猎犬/空中/Boss集团外都走路线）、检查点投影与真实行军不出走廊 =====
## Run with Godot --headless --path . --script res://_tools/tests/chapter5/test_chapter5_route_network.gd
extends "res://_tools/tests/chapter5/test_chapter5_doctor_battle.gd"

const GATES: Array[String] = ["Red0", "Red1", "Red2", "Blue0", "Blue1", "Blue2", "Blue3", "Blue4", "Blue5", "Blue6"] ## 全部出生门。
var router: RefCounted = null ## 战场建立的路线网络导航。

## 门的实际出生点。
func spawn_point(gate: String) -> Vector2:
	var door: Node2D = battle.call("_door_by_id", gate) as Node2D
	return door.global_position + (door.get("spawn_offset") as Vector2)

## 经战场生成入口创建真实编队（分类与导航安装都在入口完成），先冻结物理。
func spawn(template: String, team: String, gate: String, roster: Array = []) -> Node:
	var unit: Node = battle.call("_spawn_unit", template, team, spawn_point(gate), "", "", roster, 4211)
	unit.process_mode = Node.PROCESS_MODE_DISABLED
	return unit

## 编队是否接入路线网络。
func on_network(unit: Node) -> bool:
	return unit.has_meta(&"route_network") and unit.get("_routes") == router

## 真实物理帧行军：成员一旦进入走廊就不得再离开；记录走廊网格寻路次数、接敌帧与接敌时行军锚是否仍前进。
func march(unit: Node, goal: Vector2, frames: int) -> Dictionary:
	unit.process_mode = Node.PROCESS_MODE_ALWAYS
	var entered: Dictionary = {}
	var escapes: int = 0
	var engaged: int = 0
	var pushed: int = 0
	var queries: int = 0
	for frame: int in range(frames):
		if not is_instance_valid(unit):
			break
		unit.set("goal_position", goal)
		var all_inside: bool = true
		for member: Node2D in unit.call("alive_members") as Array:
			var inside: bool = bool(router.call("contains", member.global_position))
			all_inside = all_inside and inside
			if inside:
				entered[member] = true
			elif entered.has(member) and member.get("_ground_routes") == router:
				escapes += 1 ## 下路追击近处路外目标时换用全图导航，不算出走廊。
		if (unit.call("center") as Vector2).distance_to(goal) <= 32.0 or (unit.call("alive_members") as Array).is_empty():
			break
		var halted: bool = bool(unit.call("_route_engaged", unit.call("alive_members")))
		var anchor: Vector2 = unit.get("anchor_position") as Vector2
		var before: int = int(router.get("grid_queries"))
		await physics_frame
		queries += int(router.get("grid_queries")) - before
		if halted:
			engaged += 1
			## 成员与编队的物理先后不定：帧前帧后都在交战才要求行军锚不动。
			if not is_instance_valid(unit) or bool(unit.call("_route_engaged", unit.call("alive_members"))) and (unit.get("anchor_position") as Vector2).distance_to(anchor) > 0.01:
				pushed += 1
	if not is_instance_valid(unit):
		return {"escapes": escapes, "left": INF, "entered": entered.size(), "engaged": engaged, "pushed": pushed, "queries": queries}
	unit.process_mode = Node.PROCESS_MODE_DISABLED
	return {"escapes": escapes, "left": (unit.call("center") as Vector2).distance_to(goal) if is_instance_valid(unit) and not (unit.call("alive_members") as Array).is_empty() else INF, "entered": entered.size(), "engaged": engaged, "pushed": pushed, "queries": queries}

## 固定战斗钟与房间，只让被测编队在物理帧中行军。
func _run() -> void:
	gs = root.get_node("GameState")
	await enter()
	## 本测只验房间原学说的路线行军：小兵号令取“散开+进攻”（紧密跟随由博士战术情境测试覆盖）。
	gs.set("squad_formation", "spread")
	gs.set("squad_support_order", "attack")
	quiet()
	await process_frame
	room.process_mode = Node.PROCESS_MODE_DISABLED
	router = battle.get("_network_routes") as RefCounted
	var manager: Node = room.get_node_or_null("MainlineSquad")
	if manager != null:
		for member: Node2D in manager.get("members") as Array:
			member.global_position = Vector2(40, 760) ## 主控小队停到西南角，不与测试编队交战。
	for ally: Node in get_nodes_in_group(&"player"):
		if ally is Node2D:
			(ally as Node2D).global_position = Vector2(40, 760) ## 队员AI会自行跟队回来：冻结后停在西南角。
			ally.process_mode = Node.PROCESS_MODE_DISABLED
	check(router != null, "boss battle builds the route network from the scene")
	check(not (room.get_node("RouteNetwork") as CanvasItem).visible, "editor route sketch is hidden in play")
	for gate: String in GATES:
		var point: Vector2 = spawn_point(gate)
		var entry: Vector2 = router.call("nearest_road", point) as Vector2
		check(entry.distance_to(point) <= 24.0, "%s spawn sits on the network (%.1f px)" % [gate, entry.distance_to(point)])
	for from_gate: String in GATES:
		for to_gate: String in GATES:
			if from_gate >= to_gate:
				continue
			var path: PackedVector2Array = router.call("find_path", router.call("nearest_road", spawn_point(from_gate)), router.call("nearest_road", spawn_point(to_gate))) as PackedVector2Array
			var inside: bool = not path.is_empty()
			for point: Vector2 in path:
				inside = inside and bool(router.call("contains", point))
			check(inside, "%s and %s connect through the network only" % [from_gate, to_gate])
	check(int(router.call("graph_size")) >= 30, "route lines become a junction graph (%d nodes)" % int(router.call("graph_size")))
	for from_gate: String in GATES:
		for to_gate: String in GATES:
			if from_gate == to_gate:
				continue
			var start: Vector2 = router.call("nearest_road", spawn_point(from_gate)) as Vector2
			var finish: Vector2 = router.call("nearest_road", spawn_point(to_gate)) as Vector2
			var steps: PackedVector2Array = router.call("graph_path", start, finish) as PackedVector2Array
			var on_road: bool = not steps.is_empty() and steps[steps.size() - 1].distance_to(finish) <= 24.0
			var previous: Vector2 = start
			for point: Vector2 in steps:
				for sample: int in range(9):
					on_road = on_road and bool(router.call("contains", previous.lerp(point, float(sample) / 8.0)))
				previous = point
			check(on_road, "graph route %s -> %s stays on the drawn roads" % [from_gate, to_gate])
	var squad: Node = spawn("support_placeholder", "support", "Red0")
	check(on_network(squad), "ordinary support squads walk the network")
	var cars: Node = spawn("weak_group_car1_police6", "enemy", "Blue1")
	check(on_network(cars), "armored car groups walk the network")
	check(on_network(spawn("weak_group_rhodes11", "enemy", "Blue5")), "Rhodes groups with shield defenders walk the network")
	check(on_network(spawn("c5_strong_group_commander6", "enemy", "Blue2")), "commander escorts led by a defender walk the network")
	check(not on_network(spawn("c5_strong_squad_hound_elite6", "enemy", "Blue2")), "hound strike squads keep free movement")
	check(on_network(spawn("weak_squad_police4", "enemy", "Blue2")), "police squads walk the network")
	check(on_network(spawn("c5_strong_squad_mortar_suppress5", "enemy", "Blue2")), "mortar squads walk the network")
	check(on_network(spawn("c5_strong_squad_breach5", "enemy", "Blue2")), "breach squads walk the network")
	check(not on_network(spawn("strong_squad_weilong2", "enemy", "Blue2")), "air squads keep free movement")
	check(not on_network(spawn("strong_group_heli1_police4", "enemy", "Blue2")), "groups escorting a helicopter keep free movement")
	var centurion: Node = spawn(str(battle.get("CENTURION_TEMPLATE")), "support", "Red2", Chapter5UnitCatalog.roster(str(battle.get("CENTURION_TEMPLATE")), 0))
	check(not centurion.has_meta(&"route_network"), "centurion keeps its own avenue navigation")
	(battle.get("units") as Array).erase(centurion)
	centurion.queue_free()
	var probe: Node = spawn("weak_group_car1_police6", "enemy", "Blue1")
	var off_route: Vector2 = (room.get_node("Checkpoints/crystal_pass") as Node2D).global_position
	check(not bool(router.call("contains", off_route)), "crystal_pass fixture lies off the network")
	probe.call("set_tactical_route", PackedVector2Array([off_route]), "hold_key")
	battle.call("_route_goal", probe)
	var snapped: PackedVector2Array = probe.get("checkpoint_route") as PackedVector2Array
	check(bool(router.call("contains", snapped[0])) and bool(router.call("contains", probe.get("key_position"))), "off-network checkpoints are projected onto the corridor")
	Engine.time_scale = 4.0
	var walk: Dictionary = await march(squad, router.call("nearest_road", spawn_point("Blue0")) as Vector2, 3000)
	check(int(walk["entered"]) > 0 and int(walk["escapes"]) == 0 and float(walk["left"]) <= 32.0, "support squad walks Red0 to Blue0 inside the corridor (escapes %d, left %.1f)" % [int(walk["escapes"]), float(walk["left"])])
	check(int(walk["queries"]) <= 12, "members on the road steer by slot, grid pathfinding only to join the road (%d grid queries)" % int(walk["queries"]))
	walk = await march(cars, router.call("nearest_road", spawn_point("Blue4")) as Vector2, 6000)
	check(int(walk["entered"]) > 0 and int(walk["escapes"]) == 0 and float(walk["left"]) <= 32.0, "armored car group walks Blue1 to Blue4 inside the corridor (escapes %d, left %.1f)" % [int(walk["escapes"]), float(walk["left"])])
	var graph_queries: int = int(walk["queries"])
	var baseline: Node = spawn("weak_group_car1_police6", "enemy", "Blue1")
	baseline.set("network_march", false)
	for member: Node in baseline.call("alive_members") as Array:
		member.set("network_steer", false)
	var old: Dictionary = await march(baseline, router.call("nearest_road", spawn_point("Blue4")) as Vector2, 6000)
	print("ROUTE_NETWORK_COST graph_march=%d per_member_grid=%d grid_queries" % [graph_queries, int(old["queries"])])
	check(float(old["left"]) <= 32.0 and graph_queries * 4 <= int(old["queries"]), "graph march needs at most a quarter of the old per-member grid queries (%d vs %d)" % [graph_queries, int(old["queries"])])
	var blocker: Node = battle.call("_spawn_unit", "weak_squad_police4", "enemy", router.call("nearest_road", Vector2(20 * 16 + 8, 12 * 16 + 8)), "", "", [], 77) as Node
	blocker.process_mode = Node.PROCESS_MODE_ALWAYS
	var fighter: Node = spawn("support_placeholder", "support", "Red0")
	walk = await march(fighter, router.call("nearest_road", spawn_point("Blue0")) as Vector2, 3000)
	check(int(walk["engaged"]) > 0, "a squad meeting enemies on its road stops to fight (%d engaged frames)" % int(walk["engaged"]))
	check(int(walk["pushed"]) == 0, "the march anchor never advances while a member is engaged")
	check(int(walk["escapes"]) == 0, "fighting on the road never leaves the corridor (escapes %d)" % int(walk["escapes"]))
	if is_instance_valid(blocker):
		blocker.process_mode = Node.PROCESS_MODE_DISABLED
	Engine.time_scale = 1.0
	for unit: Node in (battle.get("units") as Array).duplicate():
		if is_instance_valid(unit):
			unit.process_mode = Node.PROCESS_MODE_DISABLED
			unit.queue_free()
	(battle.get("units") as Array).clear()
	for index: int in range(3):
		await process_frame
	print("CHAPTER5_ROUTE_NETWORK checks=%d failures=%d" % [checks, failures])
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
