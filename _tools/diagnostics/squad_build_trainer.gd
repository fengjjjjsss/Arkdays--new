## =============================================================================
## squad_build_trainer.gd - 队友AI构筑专项训练夹具（Node）：train_squad_builds 与 test_squad_builds 共用
## =============================================================================
## 一名成员当"领队"（脚本巡游、无敌，相当于玩家），另两名完全由各自AI决策；
## 敌人按批次真实生成并追击，道具定时投放在领队脚边。逐帧统计老问题指标：
##   flips      —— 移动输入在0.2秒内反向（≥135°），即"抽搐"
##   stall_max  —— 有移动输入却几乎不位移的最长连续时长，即"卡墙"
##   slow_ratio —— 远离敌人时输入长度落在(0.05,0.8)的帧比例，即"缓速前进"
##   hover      —— 4秒窗口内走了很远却始终没离开24px圈，即"原地徘徊"
##   pickup_hover —— 站在一个始终捡不起来的道具上的连续时长
## =============================================================================
extends Node

## 构筑预设：effects 为 {角色: {系列: 等级}}，直接写入 GameState（跳过合法升级校验，专测极限值）。
const BUILDS: Dictionary = {
	"baseline": {},
	"speed": {"speed_bonus": 0.45, "collectibles": {"C010": 1}, "effects": {"w": {"w_lightfoot": 1}, "kingslayer": {"ks_sheath": 1}}, "pickups": ["pickup_speed", "pickup_spiral"]},
	"kingslayer_hunt": {"collectibles": {"C039": 1, "C012": 1, "C042": 1}, "effects": {"kingslayer": {"ks_hunt": 3, "ks_raid": 3, "ks_tread": 1, "ks_momentum": 1, "ks_capacity": 2, "ks_recharge": 2, "ks_sheath": 1, "ks_wolf_fang": 4, "ks_grace": 1, "ks_provoke": 1}}},
	"last_stand": {"start_hp": {"kingslayer": 1}, "effects": {"kingslayer": {"ks_last_stand": 2, "ks_blood_shield": 1, "ks_counter": 3}}, "pickups": ["pickup_medkit", "pickup_shield"]},
	"w_box": {"collectibles": {"C026": 1, "C012": 1}, "effects": {"w": {"w_surprise": 4, "w_capacity": 2, "w_recharge": 2, "w_decoy": 1, "w_fuse": 1, "w_expert": 3, "w_shock": 3, "w_aftermath": 2}}},
	"skull_platform": {"effects": {"skull": {"sk_mobility_alpha": 2, "sk_high_ground": 2, "sk_mount_gun": 1, "sk_bayonet": 3, "sk_capacity": 2, "sk_wide": 3, "sk_scavenge": 1}}},
	"tank": {"collectibles": {"C011": 1, "C008": 1, "C043": 1}, "effects": {"w": {"w_defense": 5, "w_shield": 2, "w_magic_resistance": 3}, "kingslayer": {"ks_defense": 5, "ks_shield": 2, "ks_magic_resistance": 3}, "skull": {"sk_defense": 5, "sk_shield": 2, "sk_magic_resistance": 3}}, "pickups": ["pickup_shield", "pickup_medkit"]},
	"full": {"speed_bonus": 0.45, "collectibles": {"C010": 1, "C039": 1, "C012": 1, "C026": 1, "C011": 1}, "effects": {
		"w": {"w_lightfoot": 1, "w_surprise": 4, "w_capacity": 2, "w_recharge": 2, "w_decoy": 1, "w_fuse": 1, "w_expert": 3, "w_attack": 5},
		"kingslayer": {"ks_hunt": 3, "ks_raid": 3, "ks_tread": 1, "ks_momentum": 1, "ks_capacity": 2, "ks_recharge": 2, "ks_sheath": 1, "ks_wolf_fang": 4, "ks_counter": 3, "ks_last_stand": 2, "ks_attack": 5},
		"skull": {"sk_mobility_alpha": 2, "sk_high_ground": 2, "sk_mount_gun": 1, "sk_bayonet": 3, "sk_capacity": 2, "sk_wide": 3, "sk_attack": 5}},
		"pickups": ["pickup_speed", "pickup_spiral", "pickup_rapid", "pickup_pierce", "pickup_medkit"]},
}
const ENEMY_KEYS: Array[String] = ["enemy_basic", "enemy_fast", "enemy_ranged", "enemy_bomber", "enemy_reunion_hound", "enemy_reunion_caster", "enemy_reunion_soldier", "enemy_shelled"]
const DEFAULT_PICKUPS: Array[String] = ["pickup_medkit", "pickup_shield", "pickup_spiral"]
const ROLES: Array[String] = ["w", "kingslayer", "skullshatterer"]

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _room: Node = null
var _open_points: Array[Vector2] = []
var _leader: Node2D = null
var _leader_nav: Node = null ## 借用公共导航让领队绕墙巡游。
var _leader_goal: Vector2 = Vector2.ZERO
var _leader_goal_left: float = 0.0
var _spawned: int = 0
var _stats: Dictionary = {}

## 单局：建房、换图、装构筑、放队伍，跑满时长后汇总指标。可被测试脚本复用。
func run_episode(map_name: String, build_name: String, leader_role: String, seconds: float, seed_value: int) -> Dictionary:
	_rng.seed = seed_value + map_name.hash() % 997 + build_name.hash() % 389 + leader_role.hash() % 61
	var state: Node = get_tree().root.get_node("GameState")
	state.call("reset_run")
	_apply_build(state, BUILDS.get(build_name, {}) as Dictionary)
	_room = (load("res://scene/skull_squad_test.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(_room)
	get_tree().current_scene = _room
	if map_name != "floor1_0":
		_swap_map(map_name)
	_room.set_physics_process(false)
	await get_tree().physics_frame
	_open_points = _collect_open_points()
	var members: Array = _room.get("members")
	var ais: Array = _room.get("_ais")
	var leader_index: int = maxi(0, ROLES.find(leader_role))
	_room.call("_select_member", leader_index)
	_leader = members[leader_index] as Node2D
	_leader.set("is_controlled", false)
	_leader.set("dev_invincible", true)
	(ais[leader_index] as Node).set_physics_process(false)
	_leader_nav = load("res://scene/squad/squad_ai_base.gd").new() as Node
	_leader_nav.set("target_body", _leader)
	_room.add_child(_leader_nav)
	_place_members(members)
	var build: Dictionary = BUILDS.get(build_name, {}) as Dictionary
	var start_hp: Dictionary = build.get("start_hp", {}) as Dictionary
	for member: Node in members:
		if start_hp.has(str(member.get("role_id"))):
			member.set("current_hp", float(start_hp[str(member.get("role_id"))]))
	_stats.clear()
	for member: Node in members:
		if member != _leader:
			_stats[str(member.get("role_id"))] = _new_stats(member as Node2D)
	_spawned = 0
	_leader_goal_left = 0.0
	var pickups: Array = build.get("pickups", DEFAULT_PICKUPS) as Array
	var elapsed: float = 0.0
	var wave_left: float = 0.5
	var pickup_left: float = 2.0
	var pickup_index: int = 0
	var delta: float = 1.0 / 60.0 ## 加速时同步提高物理tick，单步模拟时长恒为1/60秒。
	while elapsed < seconds:
		_drive_leader(delta)
		await get_tree().physics_frame
		elapsed += delta
		wave_left -= delta
		pickup_left -= delta
		if wave_left <= 0.0:
			wave_left = 3.5
			_spawn_wave()
		if pickup_left <= 0.0:
			pickup_left = 4.0
			_spawn_pickup(str(pickups[pickup_index % pickups.size()]))
			pickup_index += 1
		_sample(delta)
	var summary: Dictionary = {"map": map_name, "build": build_name, "leader": leader_role, "seconds": seconds, "spawned": _spawned, "alive": _alive_enemies(), "members": {}}
	for role: String in _stats.keys():
		(summary["members"] as Dictionary)[role] = _finish_stats(_stats[role] as Dictionary, seconds)
	_room.queue_free()
	_room = null
	_leader = null
	_leader_nav = null
	await get_tree().process_frame
	await get_tree().physics_frame
	return summary

## 时间加速：物理tick随倍率提高，保持60Hz模拟步长（与 play_ai_combat_lab 同口径）。
func use_fast_physics(speed: float) -> void:
	speed = maxf(speed, 1.0)
	Engine.physics_ticks_per_second = int(60.0 * speed)
	Engine.max_physics_steps_per_frame = int(8.0 * speed)
	Engine.time_scale = speed

## 直接写入效果等级、藏品与旧共享移速，覆盖任意极限组合。
func _apply_build(state: Node, build: Dictionary) -> void:
	var effects: Dictionary = build.get("effects", {}) as Dictionary
	var levels: Dictionary = {}
	for role: String in effects.keys():
		levels[role] = (effects[role] as Dictionary).duplicate(true)
	state.set("role_effect_levels", levels)
	state.set("collectibles", (build.get("collectibles", {}) as Dictionary).duplicate(true))
	state.set("speed_bonus", float(build.get("speed_bonus", 0.0)))

## 用目标地图的真实瓦片层替换训练场几何；高台只保留在原训练图。
func _swap_map(map_name: String) -> void:
	var folder: String = map_name.split("_")[0]
	var path: String = "res://scene/%s/%s.tscn" % [folder, map_name]
	var map: Node = (load(path) as PackedScene).instantiate()
	for child_name: String in ["GroundTileMapLayer", "OverLayTileMapLayer", "WorldBounds"]:
		var old: Node = _room.get_node_or_null(child_name)
		if old != null:
			_room.remove_child(old)
			old.free()
		var geometry: Node = map.get_node_or_null(child_name)
		if geometry == null:
			continue
		map.remove_child(geometry)
		geometry.owner = null
		_room.add_child(geometry)
		_room.move_child(geometry, 0)
	map.free()
	## 只按组名识别高台：静态引用 class_name 会让队伍脚本在 GameState 注册前编译（README 已知坑）。
	for platform: Node in _room.get_children():
		if platform.is_in_group(&"tactical_platform"):
			platform.queue_free()

## 地面层所有能容下角色身体的格心。
func _collect_open_points() -> Array[Vector2]:
	var points: Array[Vector2] = []
	var ground: TileMapLayer = _room.get_node("GroundTileMapLayer") as TileMapLayer
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = 7.0
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = circle
	query.collision_mask = 17
	var space: PhysicsDirectSpaceState2D = (_room as Node2D).get_world_2d().direct_space_state
	for cell: Vector2i in ground.get_used_cells():
		var point: Vector2 = ground.to_global(ground.map_to_local(cell))
		query.transform = Transform2D(0.0, point)
		if space.intersect_shape(query, 1).is_empty():
			points.append(point)
	return points

## 三人放在开阔区中部、互相隔开。
func _place_members(members: Array) -> void:
	var center: Vector2 = Vector2.ZERO
	for point: Vector2 in _open_points:
		center += point
	center /= maxf(1.0, float(_open_points.size()))
	var sorted: Array[Vector2] = []
	sorted.assign(_open_points)
	sorted.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.distance_squared_to(center) < b.distance_squared_to(center))
	var placed: Array[Vector2] = []
	for point: Vector2 in sorted:
		if placed.size() >= members.size():
			break
		if placed.all(func(other: Vector2) -> bool: return other.distance_to(point) >= 28.0):
			placed.append(point)
	for index: int in range(members.size()):
		(members[index] as Node2D).global_position = placed[index % placed.size()]

## 领队在可达格之间巡游（每段最多6秒），模拟玩家拉扯队伍。
func _drive_leader(delta: float) -> void:
	_leader_goal_left -= delta
	if _leader_goal_left <= 0.0 or _leader.global_position.distance_to(_leader_goal) < 12.0:
		_leader_goal = _open_points[_rng.randi_range(0, _open_points.size() - 1)]
		_leader_goal_left = 6.0
	_leader_nav.call("_prepare", delta)
	var move: Vector2 = _leader_nav.call("_toward", _leader_goal, 10.0) as Vector2
	_leader.set("ai_move_input", move)
	var nearest: Node2D = null
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Node2D = node as Node2D
		if enemy != null and not bool(enemy.get("is_dead")) and (nearest == null or _leader.global_position.distance_to(enemy.global_position) < _leader.global_position.distance_to(nearest.global_position)):
			nearest = enemy
	_leader.set("ai_shoot_input", _leader.global_position.direction_to(nearest.global_position) if nearest != null else Vector2.ZERO)

## 每批3名混编敌人，远离领队生成，场上最多9名。
func _spawn_wave() -> void:
	if _alive_enemies() >= 9:
		return
	var paths: Script = load("res://scene/combat/enemy_paths.gd") as Script
	for index: int in range(3):
		var point: Vector2 = _far_point(140.0)
		var key: String = ENEMY_KEYS[(_spawned + index) % ENEMY_KEYS.size()]
		var enemy: Node2D = (load(str(paths.call("scene_path", key))) as PackedScene).instantiate() as Node2D
		var config: Resource = (enemy.get("config") as Resource).duplicate()
		config.set("pickup_drop_chance", 0.0)
		enemy.set("config", config)
		enemy.position = point
		_room.add_child(enemy)
	_spawned += 3

## 离领队至少 minimum 的随机开阔点；地图太小时退回最远点。
func _far_point(minimum: float) -> Vector2:
	var best: Vector2 = _open_points[0]
	for attempt: int in range(40):
		var candidate: Vector2 = _open_points[_rng.randi_range(0, _open_points.size() - 1)]
		if candidate.distance_to(_leader.global_position) >= minimum:
			return candidate
		if candidate.distance_to(_leader.global_position) > best.distance_to(_leader.global_position):
			best = candidate
	return best

## 道具投在领队附近的开阔格，测试队友拾取取舍。
func _spawn_pickup(key: String) -> void:
	var pickup: Node2D = (load("res://scene/pickup.tscn") as PackedScene).instantiate() as Node2D
	pickup.set("config", load("res://resources/pickups/%s.tres" % key))
	var best: Vector2 = _leader.global_position
	var best_score: float = INF
	for point: Vector2 in _open_points:
		var score: float = absf(point.distance_to(_leader.global_position) - 40.0)
		if score < best_score:
			best_score = score
			best = point
	pickup.position = best
	_room.add_child(pickup)

## 场上存活敌人数。
func _alive_enemies() -> int:
	var count: int = 0
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		if not bool(node.get("is_dead")):
			count += 1
	return count

## 单名成员的指标容器。
func _new_stats(member: Node2D) -> Dictionary:
	return {"node": member, "frames": 0, "moving_frames": 0, "flips": 0, "stall": 0.0, "stall_max": 0.0, "stall_total": 0.0,
		"slow_frames": 0, "input_frames": 0, "hover": 0, "pickup_hover": 0.0, "pickup_hover_max": 0.0, "path": 0.0,
		"last_dir": Vector2.ZERO, "last_dir_time": 0.0, "clock": 0.0, "window": [], "window_left": 0.5,
		"previous": member.global_position, "events": [], "flip_events": [], "downs": 0, "was_downed": false, "damage": 0.0, "hp": float(member.get("current_hp")) + float(member.get("shield_cells"))}

## 逐帧采样：只评AI控制的成员，倒地/救援/台上/位移闪避/处决瞬移帧不计入走位指标。
func _sample(delta: float) -> void:
	for role: String in _stats.keys():
		var stats: Dictionary = _stats[role] as Dictionary
		var member: Node2D = stats["node"] as Node2D
		stats["clock"] = float(stats["clock"]) + delta
		var downed: bool = bool(member.get("is_downed"))
		if downed and not bool(stats["was_downed"]):
			stats["downs"] = int(stats["downs"]) + 1
		stats["was_downed"] = downed
		var pool: float = float(member.get("current_hp")) + float(member.get("shield_cells"))
		if pool < float(stats["hp"]):
			stats["damage"] = float(stats["damage"]) + float(stats["hp"]) - pool
		stats["hp"] = pool
		var position: Vector2 = member.global_position
		if probe.get("role", "") == role and float(stats["clock"]) >= float(probe.get("from", 0.0)) and float(stats["clock"]) <= float(probe.get("to", 0.0)):
			_print_probe(member, float(stats["clock"]))
		var moved: float = position.distance_to(stats["previous"] as Vector2)
		stats["previous"] = position
		var excluded: bool = downed or bool(member.get("is_rescuing")) or member.get("is_elevated") == true or float(member.get("dodge_time_left")) > 0.0 or moved > 12.0 or float(member.get("centurion_stun_left")) > 0.0
		if excluded:
			stats["stall"] = 0.0
			continue
		stats["frames"] = int(stats["frames"]) + 1
		stats["path"] = float(stats["path"]) + moved
		var input: Vector2 = member.get("ai_move_input") as Vector2
		var attacking: bool = float(member.get("_attack_elapsed")) >= 0.0 if member.get("_attack_elapsed") != null else false
		if input.length() > 0.05:
			stats["input_frames"] = int(stats["input_frames"]) + 1
			if input.length() < 0.8 and not attacking and not _near_enemy(member, 60.0):
				stats["slow_frames"] = int(stats["slow_frames"]) + 1
			var direction: Vector2 = input.normalized()
			var last: Vector2 = stats["last_dir"] as Vector2
			if not last.is_zero_approx() and direction.dot(last) < -0.7 and float(stats["clock"]) - float(stats["last_dir_time"]) < 0.2:
				stats["flips"] = int(stats["flips"]) + 1
				if (stats["flip_events"] as Array).size() < 8:
					(stats["flip_events"] as Array).append(_flip_event(member, last, direction, float(stats["clock"])))
			if last.is_zero_approx() or direction.dot(last) < 0.92:
				stats["last_dir"] = direction
				stats["last_dir_time"] = stats["clock"]
			var expected: float = input.length() * float(member.call("_get_effective_move_spped")) * delta
			if moved < expected * 0.15:
				stats["stall"] = float(stats["stall"]) + delta
				stats["stall_total"] = float(stats["stall_total"]) + delta
				stats["stall_max"] = maxf(float(stats["stall_max"]), float(stats["stall"]))
				if float(stats["stall"]) >= 0.75 and float(stats["stall"]) - delta < 0.75 and (stats["events"] as Array).size() < 6:
					(stats["events"] as Array).append(_stall_event(member, input, float(stats["clock"])))
			else:
				stats["stall"] = 0.0
		else:
			stats["stall"] = 0.0
		var on_pickup: bool = false
		for node: Node in get_tree().get_nodes_in_group(&"pickup"):
			if node is Node2D and (node as Node2D).global_position.distance_to(position) <= 6.0:
				on_pickup = true
		stats["pickup_hover"] = float(stats["pickup_hover"]) + delta if on_pickup else 0.0
		stats["pickup_hover_max"] = maxf(float(stats["pickup_hover_max"]), float(stats["pickup_hover"]))
		stats["window_left"] = float(stats["window_left"]) - delta
		if float(stats["window_left"]) <= 0.0:
			stats["window_left"] = 0.5
			var window: Array = stats["window"] as Array
			window.append({"position": position, "path": float(stats["path"])})
			if window.size() > 8:
				window.pop_front()
			if window.size() == 8:
				var origin: Vector2 = (window[0] as Dictionary)["position"] as Vector2
				var spread: float = 0.0
				for sample: Variant in window:
					spread = maxf(spread, origin.distance_to((sample as Dictionary)["position"] as Vector2))
				var walked: float = float(stats["path"]) - float((window[0] as Dictionary)["path"])
				if walked > 80.0 and spread < 24.0:
					stats["hover"] = int(stats["hover"]) + 1
					window.clear()

## 卡住现场：位置、输入、前方是墙还是敌人/队友身体，供定位原因。
func _stall_event(member: Node2D, input: Vector2, clock: float) -> Dictionary:
	var space: PhysicsDirectSpaceState2D = member.get_world_2d().direct_space_state
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(member.global_position, member.global_position + input.normalized() * 12.0, 0xFFFFFFFF, [member.get_rid()])
	var hit: Dictionary = space.intersect_ray(query)
	var blocker: String = "none"
	if not hit.is_empty():
		var collider: Object = hit.get("collider") as Object
		blocker = (collider as Node).name if collider is Node else "?"
		if collider is Node and ((collider as Node).is_in_group(&"enemy") or ((collider as Node).get_parent() != null and (collider as Node).get_parent().is_in_group(&"enemy"))):
			blocker = "enemy"
		elif collider is Node and (collider as Node).is_in_group(&"squad_member"):
			blocker = "teammate"
	var nearest: float = INF
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		if not bool(node.get("is_dead")):
			nearest = minf(nearest, (node as Node2D).global_position.distance_to(member.global_position))
	return {"t": snappedf(clock, 0.01), "pos": [roundf(member.global_position.x), roundf(member.global_position.y)], "input": [snappedf(input.x, 0.01), snappedf(input.y, 0.01)], "blocker": blocker, "enemy": roundf(nearest) if nearest < INF else -1.0}

## 抽搐现场：前后输入方向、最近敌人/领队距离、该成员AI的分离/掩体/风险状态。
func _flip_event(member: Node2D, before: Vector2, after: Vector2, clock: float) -> Dictionary:
	var brain: Node = null
	for ai: Node in _room.get("_ais") as Array:
		if ai.get("target_body") == member:
			brain = ai.get("_support") as Node if ai.get("_support") != null else ai
	var nearest: float = INF
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		if not bool(node.get("is_dead")):
			nearest = minf(nearest, (node as Node2D).global_position.distance_to(member.global_position))
	var record: Dictionary = {"t": snappedf(clock, 0.01), "pos": [roundf(member.global_position.x), roundf(member.global_position.y)],
		"from": [snappedf(before.x, 0.01), snappedf(before.y, 0.01)], "to": [snappedf(after.x, 0.01), snappedf(after.y, 0.01)],
		"enemy": roundf(nearest) if nearest < INF else -1.0, "leader": roundf(_leader.global_position.distance_to(member.global_position))}
	if brain != null:
		record["spacing"] = brain.get("_spacing_active")
		record["cover"] = brain.get("cover_active")
		record["risk"] = snappedf(float(brain.call("_position_risk", member.global_position, 0.45)), 0.01)
		record["follow"] = brain.get("_follow_running")
		record["branch"] = brain.get("debug_branch")
		record["stall"] = snappedf(float(brain.get("_toward_stall")), 0.01)
	return record

## 逐帧诊断：probe = {"role": 角色, "from": 秒, "to": 秒} 时打印该成员AI的内部状态。
var probe: Dictionary = {}

## 打印一帧决策现场（仅诊断用）。
func _print_probe(member: Node2D, clock: float) -> void:
	var brain: Node = null
	for ai: Node in _room.get("_ais") as Array:
		if ai.get("target_body") == member:
			brain = ai
	var support: Node = brain.get("_support") as Node if brain != null and brain.get("_support") != null else brain
	var target: Variant = brain.get("_combat_target") if brain != null else null
	var target_text: String = "-"
	if target is Node2D and is_instance_valid(target):
		var body: Node2D = target as Node2D
		target_text = "%s d=%.0f clear=%s" % [body.name, body.global_position.distance_to(member.global_position), str(support.call("_segment_clear", member.global_position, body.global_position))]
	var extra: String = " branch=%s low=%s emp=%s" % [str(support.get("debug_branch")), str(support.call("_has_low_combat_pressure")), str(support.call("_has_empowered_offense"))]
	print(extra + " PROBE t=%.2f pos=%s in=%s vel=%s tgt=%s stall=%.2f force=%.2f path=%d/%d goal=%s cover=%s" % [clock, str(member.global_position.round()), str((member.get("ai_move_input") as Vector2).snapped(Vector2(0.01, 0.01))), str((member.get("velocity") as Vector2).round()), target_text, float(support.get("_toward_stall")), float(support.get("_force_path_left")), int(support.get("_path_index")), (support.get("_path") as PackedVector2Array).size(), str((support.get("_pursuit_goal") as Vector2).round()), str(support.get("cover_active"))])

## 附近存在敌人时的减速属于接刀/保持距离的有意行为，不算缓速。
func _near_enemy(member: Node2D, radius: float) -> bool:
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Node2D = node as Node2D
		if enemy != null and not bool(enemy.get("is_dead")) and enemy.global_position.distance_to(member.global_position) <= radius:
			return true
	return false

## 指标归一化：flips 按每分钟，slow 按比例。
func _finish_stats(stats: Dictionary, seconds: float) -> Dictionary:
	var minutes: float = maxf(seconds / 60.0, 0.01)
	return {"flips_per_min": snappedf(float(stats["flips"]) / minutes, 0.1), "stall_max": snappedf(float(stats["stall_max"]), 0.01),
		"stall_total": snappedf(float(stats["stall_total"]), 0.01), "slow_ratio": snappedf(float(stats["slow_frames"]) / maxf(1.0, float(stats["input_frames"])), 0.001),
		"hover": int(stats["hover"]), "pickup_hover_max": snappedf(float(stats["pickup_hover_max"]), 0.01), "path": roundf(float(stats["path"])),
		"downs": int(stats["downs"]), "damage": snappedf(float(stats["damage"]), 0.1), "frames": int(stats["frames"]), "events": stats["events"], "flip_events": stats["flip_events"]}

## 退出前停掉音频，避免 headless 退出时报资源泄漏。
func silence_audio() -> void:
	for channel: Node in get_tree().root.find_children("*", "AudioStreamPlayer", true, false):
		channel.call("stop")
		channel.set("stream", null)
	await get_tree().create_timer(0.3, true, false, true).timeout
	await get_tree().process_frame
