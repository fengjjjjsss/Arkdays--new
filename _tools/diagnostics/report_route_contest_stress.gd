## ===== 路线网络压力对比：双方大批编队争夺同一扇蓝门，分别在接路网与不接路网时测每帧物理耗时、寻路次数与拥堵 =====
## Run with Godot --headless --fixed-fps 60 --path . --script res://_tools/diagnostics/report_route_contest_stress.gd
## 必须带 --fixed-fps 60：每帧只跑一次物理步、不按真实时间等待，相邻两次物理帧之间的墙钟时间即整帧逻辑开销（无渲染）。
## 诊断报告，不进验证套件（单房两种导航各约40秒战斗）：每房先跑旧导航再跑路网，同一出兵表与种子；房间照常运行（子弹、残骸生效），只停用波次调度。
## 敌方编制取本房真实波次表，从其余蓝门轮流出兵；我方援军从红门出兵；双方目标都是同一扇被争夺的蓝门。
## 环境变量：CONTEST_ROOMS（逗号分隔房间名）、CONTEST_FRAMES（每种导航的物理帧数）、CONTEST_CAPS（敌,我 同时存活编队上限）、CONTEST_DEBUG（非空则列出卡顿帧与长时间堵塞成员）、CONTEST_COLD（非空则跳过换房预载，复现首次出场读盘卡顿）。
extends "res://_tools/tests/support/test_harness.gd"

const ROOMS: Array[String] = ["chapter4_boss", "chapter5_hard_4", "chapter5_extreme_2"] ## 默认对比房：三间草图房，含最大地图与堡垒房。
const DEFAULT_FRAMES: int = 2400 ## 每种导航的物理帧数（60 帧/秒，约 40 秒战斗）。
const WARMUP: int = 120 ## 前若干帧不计入耗时统计（脚本与资源首次加载）。
const ENEMY_CAP: int = 8 ## 默认同时存活的敌方编队上限；低于上限即按冷却补兵，保持白热化。
const SUPPORT_CAP: int = 6 ## 默认同时存活的我方援军上限。
const SPAWN_GAP: float = 2.0 ## 每方两次出兵最短间隔（秒）。
const SUPPORT: String = "support_placeholder" ## 我方援军小队。
const SAMPLE_FRAMES: int = 30 ## 拥堵采样间隔（帧）。
const STUCK_MOVE: float = 3.0 ## 一个采样间隔内位移不超过此值……
const STUCK_GAP: float = 32.0 ## ……且离自身目标位置超过此值、又未在射程内交战，记为堵住。
const STUCK_STREAK: int = 4 ## 连续堵住采样数达到此值（约 2 秒）计为长时间堵塞。
const HOLD_RADIUS: float = 96.0 ## 门前争夺区半径。
var gs: Node = null ## GameState。
var enemy_cap: int = ENEMY_CAP ## 本次运行的敌方编队上限。
var support_cap: int = SUPPORT_CAP ## 本次运行的我方援军上限。
var debug: bool = false ## 是否打印卡顿帧与堵塞成员明细。

## 单例就绪后运行。
func _initialize() -> void:
	_run.call_deferred()

## 实例化真实房间：停用波次调度与玩家小队，清掉开场单位与堡垒，房间本身照常运行。
func _enter(path: String) -> Node2D:
	gs.call("reset_run")
	gs.set("chapter4_route_state", {})
	gs.set("floor5_route_state", {})
	var room: Node2D = (load(path) as PackedScene).instantiate() as Node2D
	root.add_child(room)
	current_scene = room
	for index: int in range(6):
		await physics_frame
	for member: Node in get_nodes_in_group(&"player"):
		member.process_mode = Node.PROCESS_MODE_DISABLED
		if member is Node2D:
			(member as Node2D).global_position = Vector2(-4000, -4000)
	var battle: Node = room.get_node("WaveSpawner")
	battle.set("completed", true)
	battle.process_mode = Node.PROCESS_MODE_DISABLED
	for unit: Node in (battle.get("units") as Array).duplicate():
		if is_instance_valid(unit):
			unit.queue_free()
	(battle.get("units") as Array).clear()
	for foe: Node in get_nodes_in_group(&"enemy"):
		foe.queue_free()
	for fortress: Node in room.get_children():
		if fortress.has_signal(&"fortress_destroyed"):
			fortress.queue_free()
	for index: int in range(3):
		await physics_frame
	return room

## 释放房间并等延迟删除完成。
func _release(room: Node2D) -> void:
	var battle: Node = room.get_node("WaveSpawner")
	for unit: Node in (battle.get("units") as Array).duplicate():
		if is_instance_valid(unit):
			unit.process_mode = Node.PROCESS_MODE_DISABLED
			unit.queue_free()
	(battle.get("units") as Array).clear()
	for index: int in range(3):
		await process_frame
	room.queue_free()
	for index: int in range(6):
		await process_frame

## 门的实际出生点。
func _spawn_point(door: Node2D) -> Vector2:
	return door.global_position + (door.get("spawn_offset") as Vector2)

## 本房真实波次表里出现过的全部敌方模板（按波次、门序展开，可重复）。
func _enemy_templates(battle: Node) -> Array[String]:
	var result: Array[String] = []
	for wave: Variant in battle.get("room_waves") as Array:
		var gates: Dictionary = (wave as Dictionary).get("gates", {}) as Dictionary
		var keys: Array = gates.keys()
		keys.sort()
		for gate: Variant in keys:
			for template: Variant in gates[gate] as Array:
				result.append(str(template))
	return result

## 排序后取第 ratio 分位的值。
func _percentile(values: Array[float], ratio: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted: Array[float] = values.duplicate()
	sorted.sort()
	return sorted[clampi(int(ceil(ratio * float(sorted.size()))) - 1, 0, sorted.size() - 1)]

## 仍有存活成员的编队。
func _alive(units: Array[Node]) -> Array[Node]:
	var result: Array[Node] = []
	for unit: Node in units:
		if is_instance_valid(unit) and not (unit.call("alive_members") as Array).is_empty():
			result.append(unit)
	return result

## 一种导航下的一场争夺：按固定出兵表维持双方兵力，逐帧记录物理耗时，按采样记录拥堵与门前兵力。
func _contest(path: String, use_network: bool, frames: int) -> Dictionary:
	var room: Node2D = await _enter(path)
	var battle: Node = room.get_node("WaveSpawner")
	var router: RefCounted = battle.get("_network_routes") as RefCounted
	var shared: RefCounted = load("res://scene/world/ground_route_grid.gd").call("for_room", room) as RefCounted
	if not use_network:
		battle.set("_network_routes", null)
	var red_doors: Array[Node2D] = []
	var blue_doors: Array[Node2D] = []
	for door: Node2D in battle.get("doors") as Array:
		if bool(door.get("initial_blue")):
			blue_doors.append(door)
		else:
			red_doors.append(door)
	## 被争夺的门：离红门最近的蓝门，我方先到、敌方从其余蓝门反扑。
	var contested: Node2D = blue_doors[0]
	for door: Node2D in blue_doors:
		if _spawn_point(door).distance_to(_spawn_point(red_doors[0])) < _spawn_point(contested).distance_to(_spawn_point(red_doors[0])):
			contested = door
	var point: Vector2 = _spawn_point(contested)
	var road_point: Vector2 = router.call("nearest_road", point) as Vector2 if router != null else point
	var enemy_doors: Array[Node2D] = []
	for door: Node2D in blue_doors:
		if door != contested:
			enemy_doors.append(door)
	if enemy_doors.is_empty():
		enemy_doors.append(contested)
	var templates: Array[String] = _enemy_templates(battle)
	var enemies: Array[Node] = []
	var supports: Array[Node] = []
	var spawned: Dictionary = {"enemy": 0, "support": 0, "enemy_actors": 0, "support_actors": 0, "network_units": 0}
	var enemy_left: float = 0.0
	var support_left: float = 0.0
	var physics_ms: Array[float] = []
	var actor_counts: Array[float] = []
	var last_seen: Dictionary = {}
	var streak: Dictionary = {}
	var long_stuck: Dictionary = {}
	var stuck_samples: int = 0
	var member_samples: int = 0
	var stuck_peak: int = 0
	var crowd_peak: int = 0
	var first_contact: int = -1
	var shared_before: int = int(shared.get("grid_queries"))
	var shared_usec: int = int(shared.get("path_usec"))
	var road_before: int = int(router.get("grid_queries")) if router != null else 0
	var road_usec: int = int(router.get("path_usec")) if router != null else 0
	var step: float = 1.0 / float(Engine.physics_ticks_per_second)
	var tick: int = Time.get_ticks_usec()
	for frame: int in range(frames):
		enemies = _alive(enemies)
		supports = _alive(supports)
		enemy_left -= step
		support_left -= step
		var spawned_now: String = ""
		if enemy_left <= 0.0 and enemies.size() < enemy_cap and not templates.is_empty():
			var index: int = int(spawned["enemy"])
			var door: Node2D = enemy_doors[index % enemy_doors.size()]
			var unit: Node = battle.call("_spawn_unit", templates[index % templates.size()], "enemy", _spawn_point(door), "", "", [], 7001 + index) as Node
			enemies.append(unit)
			spawned["enemy"] = index + 1
			spawned["enemy_actors"] = int(spawned["enemy_actors"]) + (unit.call("alive_members") as Array).size()
			spawned["network_units"] = int(spawned["network_units"]) + (1 if unit.has_meta(&"route_network") else 0)
			enemy_left = SPAWN_GAP
			spawned_now += " enemy:" + templates[index % templates.size()]
		if support_left <= 0.0 and supports.size() < support_cap:
			var index: int = int(spawned["support"])
			var door: Node2D = red_doors[index % red_doors.size()]
			var unit: Node = battle.call("_spawn_unit", SUPPORT, "support", _spawn_point(door), "", "", [], 9001 + index) as Node
			supports.append(unit)
			spawned["support"] = index + 1
			spawned["support_actors"] = int(spawned["support_actors"]) + (unit.call("alive_members") as Array).size()
			spawned["network_units"] = int(spawned["network_units"]) + (1 if unit.has_meta(&"route_network") else 0)
			support_left = SPAWN_GAP
			spawned_now += " support"
		for unit: Node in enemies + supports:
			unit.set("goal_position", road_point if unit.has_meta(&"route_network") else point)
		await physics_frame
		var now: int = Time.get_ticks_usec()
		var frame_ms: float = float(now - tick) / 1000.0
		tick = now
		var actors: int = 0
		for unit: Node in enemies + supports:
			actors += (unit.call("alive_members") as Array).size()
		if frame >= WARMUP:
			physics_ms.append(frame_ms)
			if debug and frame_ms > 16.6:
				print("CONTEST_SPIKE frame=%d %.1f ms actors=%d spawned:%s" % [frame, frame_ms, actors, spawned_now])
			actor_counts.append(float(actors))
		if frame % SAMPLE_FRAMES != 0:
			continue
		var stuck: int = 0
		var crowd: int = 0
		for unit: Node in enemies + supports:
			for member: Node2D in unit.call("alive_members") as Array:
				if member.global_position.distance_to(point) <= HOLD_RADIUS:
					crowd += 1
				if first_contact < 0 and bool(member.get("route_engaged")):
					first_contact = frame
				if member.get("is_air") == true or not member.has_method(&"formation_goal"):
					continue
				member_samples += 1
				var moved: float = member.global_position.distance_to(last_seen.get(member, Vector2(INF, INF)) as Vector2)
				last_seen[member] = member.global_position
				var gap: float = member.global_position.distance_to(member.call("formation_goal") as Vector2)
				if moved <= STUCK_MOVE and gap > STUCK_GAP and not bool(member.get("route_engaged")):
					stuck += 1
					streak[member] = int(streak.get(member, 0)) + 1
					if int(streak[member]) >= STUCK_STREAK:
						if debug and not long_stuck.has(member):
							print("CONTEST_STUCK frame=%d team=%s unit=%s at=%s goal=%s on_road=%s routes=%s" % [frame, unit.get("team"), unit.get("template_id"), member.global_position.round(), (member.call("formation_goal") as Vector2).round(), router.call("contains", member.global_position) if router != null else "-", "road" if member.get("_ground_routes") == router else "shared"])
						long_stuck[member] = true
				else:
					streak[member] = 0
		stuck_samples += stuck
		stuck_peak = maxi(stuck_peak, stuck)
		crowd_peak = maxi(crowd_peak, crowd)
	var hold: Dictionary = {"enemy": 0, "support": 0}
	for unit: Node in enemies + supports:
		for member: Node2D in unit.call("alive_members") as Array:
			if member.global_position.distance_to(point) <= HOLD_RADIUS:
				hold[str(unit.get("team"))] = int(hold.get(str(unit.get("team")), 0)) + 1
	var physics_sum: float = 0.0
	for value: float in physics_ms:
		physics_sum += value
	var actor_sum: float = 0.0
	for value: float in actor_counts:
		actor_sum += value
	var result: Dictionary = {
		"mode": "network" if use_network else "legacy",
		"gate": str(contested.get("gate_id")),
		"spawned": spawned,
		"avg_actors": actor_sum / maxf(1.0, float(actor_counts.size())),
		"peak_actors": _percentile(actor_counts, 1.0),
		"physics_avg": physics_sum / maxf(1.0, float(physics_ms.size())),
		"physics_p95": _percentile(physics_ms, 0.95),
		"physics_p99": _percentile(physics_ms, 0.99),
		"physics_max": _percentile(physics_ms, 1.0),
		"over_16ms": physics_ms.filter(func(value: float) -> bool: return value > 16.6).size(),
		"full_grid_queries": int(shared.get("grid_queries")) - shared_before,
		"full_grid_ms": float(int(shared.get("path_usec")) - shared_usec) / 1000.0,
		"corridor_queries": (int(router.get("grid_queries")) - road_before) if router != null else 0,
		"corridor_ms": (float(int(router.get("path_usec")) - road_usec) / 1000.0) if router != null else 0.0,
		"stuck_ratio": float(stuck_samples) / maxf(1.0, float(member_samples)),
		"stuck_peak": stuck_peak,
		"long_stuck": long_stuck.size(),
		"crowd_peak": crowd_peak,
		"first_contact_s": float(first_contact) / float(Engine.physics_ticks_per_second) if first_contact >= 0 else -1.0,
		"hold_end": hold,
	}
	await _release(room)
	return result

## 一行可读结果。
func _line(name: String, data: Dictionary) -> String:
	var spawned: Dictionary = data["spawned"] as Dictionary
	return "CONTEST %s %s gate=%s units e%d/s%d actors e%d/s%d net=%d avg_actors=%.0f peak=%.0f | frame avg=%.2f p95=%.2f p99=%.2f max=%.2f ms over16.6=%d | A* full=%d (%.1f ms) corridor=%d (%.1f ms) | stuck=%.1f%% peak=%d long=%d crowd_peak=%d contact=%.1fs hold_end=%s" % [
		name, data["mode"], data["gate"], spawned["enemy"], spawned["support"], spawned["enemy_actors"], spawned["support_actors"], spawned["network_units"],
		data["avg_actors"], data["peak_actors"], data["physics_avg"], data["physics_p95"], data["physics_p99"], data["physics_max"], data["over_16ms"],
		data["full_grid_queries"], data["full_grid_ms"], data["corridor_queries"], data["corridor_ms"],
		float(data["stuck_ratio"]) * 100.0, data["stuck_peak"], data["long_stuck"], data["crowd_peak"], data["first_contact_s"], str(data["hold_end"])]

## 逐房先跑旧导航、再跑路网，打印对比并核对路网确实减少了寻路。
func _run() -> void:
	gs = root.get_node("GameState")
	Engine.time_scale = 1.0
	var rooms: PackedStringArray = OS.get_environment("CONTEST_ROOMS").split(",", false)
	if rooms.is_empty():
		rooms = PackedStringArray(ROOMS)
	var caps: PackedStringArray = OS.get_environment("CONTEST_CAPS").split(",", false)
	if caps.size() == 2:
		enemy_cap = int(caps[0])
		support_cap = int(caps[1])
	debug = not OS.get_environment("CONTEST_DEBUG").is_empty()
	var frames: int = int(OS.get_environment("CONTEST_FRAMES")) if OS.get_environment("CONTEST_FRAMES").is_valid_int() else DEFAULT_FRAMES
	for name: String in rooms:
		var path: String = "res://scene/%s/%s.tscn" % [name.split("_")[0], name]
		if OS.get_environment("CONTEST_COLD").is_empty():
			## 与正式换房一致：进房前按层预载演员资源（RoomFade 黑屏期间做同样的事）。
			var warmup: Script = load("res://scene/world/room_warmup.gd") as Script
			var began: int = Time.get_ticks_usec()
			var queued: int = int(warmup.call("prepare", path))
			while int(warmup.call("warm_next")) > 0:
				pass
			print("CONTEST_WARMUP %s actors=%d %.0f ms" % [name, queued, float(Time.get_ticks_usec() - began) / 1000.0])
		var legacy: Dictionary = await _contest(path, false, frames)
		print(_line(name, legacy))
		var network: Dictionary = await _contest(path, true, frames)
		print(_line(name, network))
		var legacy_queries: int = int(legacy["full_grid_queries"]) + int(legacy["corridor_queries"])
		var network_queries: int = int(network["full_grid_queries"]) + int(network["corridor_queries"])
		check(int((network["spawned"] as Dictionary)["network_units"]) > 0 and int((legacy["spawned"] as Dictionary)["network_units"]) == 0, name + " only the network run puts units on the route network")
		check(float(network["first_contact_s"]) >= 0.0 and float(legacy["first_contact_s"]) >= 0.0, name + " both sides meet and fight in both runs")
		check(network_queries < legacy_queries, name + " the route network needs fewer grid path searches (%d vs %d)" % [network_queries, legacy_queries])
	print("ROUTE_CONTEST_STRESS checks=%d failures=%d" % [checks, failures])
	gs.call("reset_run")
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2, true, false, true).timeout
	quit(0 if failures == 0 else 1)
