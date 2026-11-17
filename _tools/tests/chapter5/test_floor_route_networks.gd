## ===== 第三（战斗模式）、四、五层战斗房路线网络：走廊覆盖全部出生门、门间路网图路线全程在走廊内、检查点贴路，并以真实物理帧让双装甲车队与援军跨图行军 =====
## Run with Godot --headless --path . --script res://_tools/tests/chapter5/test_floor_route_networks.gd
## 逐房实例化真实场景后冻结房间，只让被测编队在物理帧中行军；黑蓑房不建路线网络。
extends "res://_tools/tests/support/test_harness.gd"

const ROOMS: Array[String] = [
	"res://scene/chapter4/chapter4_normal_1.tscn", "res://scene/chapter4/chapter4_normal_2.tscn", "res://scene/chapter4/chapter4_normal_3.tscn",
	"res://scene/chapter4/chapter4_normal_4.tscn", "res://scene/chapter4/chapter4_normal_5.tscn", "res://scene/chapter4/chapter4_normal_6.tscn",
	"res://scene/chapter4/chapter4_hard_1.tscn", "res://scene/chapter4/chapter4_hard_2.tscn", "res://scene/chapter4/chapter4_hard_3.tscn",
	"res://scene/chapter4/chapter4_hard_4.tscn", "res://scene/chapter4/chapter4_hard_5.tscn", "res://scene/chapter4/chapter4_extreme_1.tscn",
	"res://scene/chapter4/chapter4_extreme_2.tscn", "res://scene/chapter4/chapter4_boss.tscn",
	"res://scene/chapter5/chapter5_normal_1.tscn", "res://scene/chapter5/chapter5_normal_2.tscn", "res://scene/chapter5/chapter5_normal_3.tscn",
	"res://scene/chapter5/chapter5_normal_4.tscn", "res://scene/chapter5/chapter5_hard_1.tscn", "res://scene/chapter5/chapter5_hard_2.tscn",
	"res://scene/chapter5/chapter5_hard_3.tscn", "res://scene/chapter5/chapter5_hard_4.tscn", "res://scene/chapter5/chapter5_extreme_1.tscn",
	"res://scene/chapter5/chapter5_extreme_2.tscn", "res://scene/chapter5/chapter5_extreme_3.tscn",
	"res://scene/battle/layer3/layer3_normal_1.tscn", "res://scene/battle/layer3/layer3_normal_2.tscn", "res://scene/battle/layer3/layer3_normal_3.tscn",
	"res://scene/battle/layer3/layer3_normal_4.tscn", "res://scene/battle/layer3/layer3_hard_1.tscn", "res://scene/battle/layer3/layer3_hard_2.tscn",
	"res://scene/battle/layer3/layer3_extreme_1.tscn", "res://scene/battle/layer3/layer3_extreme_2.tscn",
	"res://scene/battle/layer3/layer3_boss_penguin.tscn", "res://scene/battle/layer3/layer3_boss_volcano.tscn",
] ## 接入路线网络的全部战斗房（第五层关底由 test_chapter5_route_network 覆盖）。
const HIDDEN: String = "res://scene/chapter4/chapter4_hidden.tscn" ## 黑蓑房：保持自由导航。
const ROUTE_NETWORK: String = "res://scene/world/route_network.gd" ## 路线网络导航脚本。
const CONVOY: String = "strong_group_supply_convoy" ## 双装甲车加八警员：车身最大、成员最多，最容易卡路。
const SUPPORT: String = "support_placeholder" ## 我方援军小队。
const LAYER3_ENTRANCES: Dictionary = {
	"layer3_normal_3": "Blue2",
	"layer3_extreme_2": "Blue4",
	"layer3_boss_penguin": "Blue2",
} ## 回归：门前走廊曾在进门判定区外结束。
const MARCH_FRAMES: int = 6000 ## 单次行军物理帧上限（4 倍时间流速）。
const ARRIVE: float = 40.0 ## 编队中心离终点不超过此距离视为抵达。
const GATHER: float = 160.0 ## 抵达后成员离终点不超过此距离视为未掉队。
var gs: Node = null ## GameState。
var router: RefCounted = null ## 当前房间的路线网络导航。

## 单例就绪后运行。
func _initialize() -> void:
	_run.call_deferred()

## 实例化真实房间并冻结：只保留门、地形、高台与堡垒，清掉开场单位，玩家小队停用。
func _enter(path: String) -> Node2D:
	gs.call("reset_run")
	gs.set("chapter4_route_state", {})
	gs.set("floor5_route_state", {})
	var room: Node2D = (load(path) as PackedScene).instantiate() as Node2D
	root.add_child(room)
	current_scene = room
	for index: int in range(6):
		await physics_frame
	room.process_mode = Node.PROCESS_MODE_DISABLED
	for member: Node in get_nodes_in_group(&"player"):
		member.process_mode = Node.PROCESS_MODE_DISABLED
		if member is Node2D:
			(member as Node2D).global_position = Vector2(-4000, -4000) ## 移出地图，不与被测编队交战。
	var battle: Node = room.get_node_or_null("WaveSpawner")
	if battle != null:
		battle.set("completed", true) ## 关底开场剧情是异步的：标记结束，冻结后不再补出Boss与首波。
		for unit: Node in (battle.get("units") as Array).duplicate():
			if is_instance_valid(unit):
				unit.queue_free()
		(battle.get("units") as Array).clear()
	for foe: Node in get_nodes_in_group(&"enemy"):
		foe.queue_free() ## 关底开场即出的Boss与首波一并清掉，只留被测编队。
	for fortress: Node in room.get_children():
		if fortress.has_signal(&"fortress_destroyed"):
			fortress.queue_free() ## 冻结房间里的堡垒不会被打掉，会让路过的编队一直停步交战。
	await physics_frame
	return room

## 释放房间并等延迟删除完成。
func _release(room: Node2D) -> void:
	Engine.time_scale = 1.0
	var battle: Node = room.get_node_or_null("WaveSpawner")
	if battle != null:
		for unit: Node in (battle.get("units") as Array).duplicate():
			if is_instance_valid(unit):
				unit.process_mode = Node.PROCESS_MODE_DISABLED
				unit.queue_free()
		(battle.get("units") as Array).clear()
	for index: int in range(3):
		await process_frame
	room.queue_free()
	for index: int in range(3):
		await process_frame

## 门的实际出生点。
func _spawn_point(door: Node2D) -> Vector2:
	return door.global_position + (door.get("spawn_offset") as Vector2)

## 折线路线逐段按 6 像素采样，统计落在走廊外的采样点。
func _off_corridor(path: PackedVector2Array) -> int:
	var outside: int = 0
	for index: int in range(path.size() - 1):
		var steps: int = maxi(1, ceili(path[index].distance_to(path[index + 1]) / 6.0))
		for step: int in range(steps + 1):
			if not bool(router.call("contains", path[index].lerp(path[index + 1], float(step) / float(steps)))):
				outside += 1
	return outside

## 静态核对：走廊覆盖全部出生门、门两两之间的路网图路线全程在走廊内、检查点贴近道路。
func _static(room: Node2D, name: String) -> void:
	var battle: Node = room.get_node("WaveSpawner")
	router = battle.get("_network_routes") as RefCounted
	check(router != null and int(router.call("graph_size")) > 1, name + " builds a route network")
	if router == null:
		return
	check(room.get_node("RouteNetwork").get("visible") == false, name + " hides the editor route sketch in battle")
	var doors: Array = battle.get("doors") as Array
	var far_doors: Array[String] = []
	for door: Node2D in doors:
		var spawn: Vector2 = _spawn_point(door)
		if (router.call("nearest_road", spawn) as Vector2).distance_to(spawn) > 48.0:
			far_doors.append(str(door.get("gate_id")))
	check(far_doors.is_empty(), name + " every gate spawns within 48 px of a road " + str(far_doors))
	var broken: Array[String] = []
	for first: int in range(doors.size()):
		for second: int in range(first + 1, doors.size()):
			var start: Vector2 = router.call("nearest_road", _spawn_point(doors[first])) as Vector2
			var finish: Vector2 = router.call("nearest_road", _spawn_point(doors[second])) as Vector2
			var path: PackedVector2Array = router.call("graph_path", start, finish) as PackedVector2Array
			path.insert(0, start) ## 连同起点核对：路网断开时只返回终点，起点直连终点会穿墙出走廊。
			if path.size() < 2 or path[path.size() - 1].distance_to(finish) > 24.0 or _off_corridor(path) > 0:
				broken.append("%s-%s" % [doors[first].get("gate_id"), doors[second].get("gate_id")])
	check(broken.is_empty(), name + " graph routes between all gate pairs stay inside the corridor " + str(broken))
	var far_points: Array[String] = []
	var checkpoints: Node = room.get_node_or_null("Checkpoints")
	if checkpoints != null:
		for marker: Node in checkpoints.get_children():
			if marker is Node2D and (router.call("nearest_road", (marker as Node2D).global_position) as Vector2).distance_to((marker as Node2D).global_position) > 96.0:
				far_points.append(str(marker.name))
	check(far_points.is_empty(), name + " checkpoints sit within 96 px of a road " + str(far_points))

## 真实物理帧行军：成员进入走廊后不得在走廊导航下离开；记录抵达、掉队与走廊网格寻路次数。
func _march(unit: Node, goal: Vector2) -> Dictionary:
	unit.process_mode = Node.PROCESS_MODE_ALWAYS
	var entered: Dictionary = {}
	var escapes: int = 0
	var before: int = int(router.get("grid_queries"))
	var frames: int = 0
	var arrived: bool = false
	while frames < MARCH_FRAMES and is_instance_valid(unit):
		unit.set("goal_position", goal)
		for member: Node2D in unit.call("alive_members") as Array:
			if bool(router.call("contains", member.global_position)):
				entered[member] = true
			elif entered.has(member) and member.get("_ground_routes") == router and (router.call("nearest_road", member.global_position) as Vector2).distance_to(member.global_position) > 24.0:
				escapes += 1 ## 转角贴墙滑动会越出格边一两像素，离最近路格超过一格半才算出走廊。
		if (unit.call("center") as Vector2).distance_to(goal) <= ARRIVE:
			arrived = true
			break
		await physics_frame
		frames += 1
	for settle: int in range(120):
		if not is_instance_valid(unit):
			break
		unit.set("goal_position", goal)
		await physics_frame
	var stragglers: int = 0
	if is_instance_valid(unit):
		for member: Node2D in unit.call("alive_members") as Array:
			if member.global_position.distance_to(goal) > GATHER:
				stragglers += 1
		unit.process_mode = Node.PROCESS_MODE_DISABLED
	return {"arrived": arrived, "frames": frames, "escapes": escapes, "stragglers": stragglers, "queries": int(router.get("grid_queries")) - before}

## 用正常夺门目标和进门碰撞判定，验证默认援军能从门前接入据点。
func _check_blue_entrance(room: Node2D, room_name: String, gate_name: String) -> void:
	var battle: Node = room.get_node("WaveSpawner")
	var door: Node2D = room.get_node(gate_name) as Node2D
	var squad: Node = battle.call("_spawn_unit", SUPPORT, "support", _spawn_point(door), "", "", [], 4211) as Node
	squad.process_mode = Node.PROCESS_MODE_ALWAYS
	var total: int = (squad.call("alive_members") as Array).size()
	var required: int = int(door.get("capture_required"))
	door.set("capture_required", total + 1)
	for frame: int in range(600):
		if not is_instance_valid(squad) or float(door.get("support_progress")) >= float(total):
			break
		squad.set("goal_position", battle.call("_route_goal", squad))
		battle.call("_process_contacts", 1.0 / 60.0)
		await physics_frame
	check(total > 0 and is_equal_approx(float(door.get("support_progress")), float(total)),
		"%s %s admits every reinforcement and counts its entrance" % [room_name, gate_name])
	door.set("support_progress", 0.0)
	door.set("capture_required", required)
	if is_instance_valid(squad):
		(battle.get("units") as Array).erase(squad)
		squad.queue_free()
	await physics_frame


## 双装甲车队从离红门最远的蓝门开往红门，援军小队从红门开往离它最远的蓝门。
func _marches(room: Node2D, name: String) -> void:
	var battle: Node = room.get_node("WaveSpawner")
	var red: Node2D = null
	var blues: Array[Node2D] = []
	for door: Node2D in battle.get("doors") as Array:
		if bool(door.get("initial_blue")):
			blues.append(door)
		elif red == null:
			red = door
	if red == null or blues.is_empty() or router == null:
		check(false, name + " has a red gate and blue gates to march between")
		return
	var far: Node2D = blues[0]
	for door: Node2D in blues:
		if _spawn_point(door).distance_to(_spawn_point(red)) > _spawn_point(far).distance_to(_spawn_point(red)):
			far = door
	Engine.time_scale = 4.0
	var convoy: Node = battle.call("_spawn_unit", CONVOY, "enemy", _spawn_point(far), "", "", [], 9133) as Node
	check(convoy.has_meta(&"route_network"), name + " supply convoy joins the route network")
	var result: Dictionary = await _march(convoy, router.call("nearest_road", _spawn_point(red)) as Vector2)
	print("ROUTE_ROOM %s convoy %s->%s arrived=%s frames=%d escapes=%d stragglers=%d grid_queries=%d" % [name, far.get("gate_id"), red.get("gate_id"), result["arrived"], result["frames"], result["escapes"], result["stragglers"], result["queries"]])
	check(bool(result["arrived"]) and int(result["escapes"]) == 0 and int(result["stragglers"]) == 0, name + " two-car convoy crosses the map on the roads without sticking (%s)" % str(result))
	if is_instance_valid(convoy):
		(battle.get("units") as Array).erase(convoy)
		convoy.queue_free()
	await physics_frame
	var squad: Node = battle.call("_spawn_unit", SUPPORT, "support", _spawn_point(red), "", "", [], 4211) as Node
	check(squad.has_meta(&"route_network"), name + " support squad joins the route network")
	result = await _march(squad, router.call("nearest_road", _spawn_point(far)) as Vector2)
	print("ROUTE_ROOM %s support %s->%s arrived=%s frames=%d escapes=%d stragglers=%d grid_queries=%d" % [name, red.get("gate_id"), far.get("gate_id"), result["arrived"], result["frames"], result["escapes"], result["stragglers"], result["queries"]])
	check(bool(result["arrived"]) and int(result["escapes"]) == 0 and int(result["stragglers"]) == 0, name + " support squad crosses the map on the roads without sticking (%s)" % str(result))
	Engine.time_scale = 1.0

## 逐房核对后检查黑蓑房保持原导航。
func _run() -> void:
	gs = root.get_node("GameState")
	var only: PackedStringArray = OS.get_environment("ROUTE_ROOM_FILTER").split(",", false)
	for path: String in ROOMS:
		if not only.is_empty() and not Array(only).any(func(part: String) -> bool: return path.get_file().get_basename() == part):
			continue
		var name: String = path.get_file().get_basename()
		var room: Node2D = await _enter(path)
		_static(room, name)
		if LAYER3_ENTRANCES.has(name):
			await _check_blue_entrance(room, name, str(LAYER3_ENTRANCES[name]))
		await _marches(room, name)
		await _release(room)
	if only.is_empty():
		var hidden: Node2D = await _enter(HIDDEN)
		check(hidden.get_node_or_null("RouteNetwork") == null and (load(ROUTE_NETWORK) as Script).call("network_for_room", hidden) == null, "the Heisuo room keeps free navigation")
		await _release(hidden)
	print("FLOOR_ROUTE_NETWORKS checks=%d failures=%d" % [checks, failures])
	gs.call("reset_run")
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2, true, false, true).timeout
	quit(0 if failures == 0 else 1)
