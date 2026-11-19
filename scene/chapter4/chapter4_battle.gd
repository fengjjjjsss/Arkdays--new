## ===== 第四章战场调度：以单位出场，复用既有队伍与HUD信号 =====
extends WaveSpawner
class_name Chapter4Battle

signal objective_changed()
signal room_completed(reason: String)
var rules: Chapter4BattleRules = preload("res://resources/config/chapter4_battle_rules.tres")
var doors: Array[Chapter4Door] = [] ## 所有初始红门与蓝门。
var units: Array[Chapter4Unit] = [] ## 双方单位，死亡后从登记表移除。
var _opponent_cache: Dictionary = {} ## 战术目标用的对手名单：阵营键 -> {stamp, actors}，见 _opponents_of。
var room_tier: String = "normal" ## 决定预定出场池。
var completed: bool = false ## 胜利锁，阻止重复反扑或出场。
var completion_reason: String = "" ## clear 或 occupation。
var occupation_events: int = 0 ## 本房累计占领次数，供测试和统计。
var counterattacks: Array[Dictionary] = [] ## 反扑出场队列，不绕过单位上限。
var _rng: RandomNumberGenerator = RandomNumberGenerator.new() ## 本房确定性编队与出场。
var room_waves: Array = [] ## Explicit per-room per-gate planned formations.
var _response_tiers: Dictionary = {} ## Each occupation tier can trigger only once.
var _batch_in_flight: bool = false ## Live hostile batch prevents overlapping deployment.
var _batch_kind: String = "" ## Planned wave or extra response.
var _gap_left: float = 1.0 ## One second after each cleared batch.
var _wave_cancelled: bool = false ## All-gate occupation discards the current unsent wave.
var _tactics_plan: Dictionary = {} ## Per-room checkpoints and post-route doctrine.
var _support_queue: Array[Dictionary] = [] ## 常规与紧急轮次共用限流队列，超限不吞小队。
var _room: Node2D = null ## 关卡根，所有寻路与几何归属一致。
var support_duplicate_rng: RandomNumberGenerator = RandomNumberGenerator.new() ## C051 独立随机源：不扰动编队、援军抽样与奖励池序列。
var support_duplicate_roll_source: Callable = Callable() ## C051 可注入的 [0,1) 成功掷骰（测试）。
var support_duplicate_pick_source: Callable = Callable() ## C051 可注入的选队索引（测试）。
var support_duplicates: int = 0 ## C051 本房实际追加的小队数（测试/统计）。
var interlude_override: Dictionary = {} ## P4已写入本房 room_waves 副本的覆盖槽：{wave, gate, slot, template}；插曲任务沿用父类 interlude。
const ROUTE_NETWORK: Script = preload("res://scene/world/route_network.gd") ## 房间路线网络导航。
const FREE_ACTOR_TAG: String = "hound" ## 演员ID含此标记（猎犬）的编队保持自由机动，不走路线。
var _network_routes: RefCounted = null ## 路线单位共用的走廊导航；房间没有 RouteNetwork（黑蓑房等）时为空。
var crisis_owed: float = 0.0 ## 危机等级本房累计应减的普通成员数（跨编队结转）。
var _crisis_exempt_next: bool = false ## 下一个派遣的编队是插曲覆盖槽，不参与减员。
var network_units: int = 0 ## 已接入路线网络的编队数（测试/审计）。

## 主线管理器会在角色就绪后启动，不能提前出兵。
func _ready() -> void:
	pass

## Configure the explicit schedule; seed randomizes formation members only.
func configure(room: Node2D, door_list: Array[Chapter4Door], tier: String, seed_value: int, room_id: String = "") -> void:
	_room = room
	doors = door_list
	room_tier = tier
	_rng.seed = seed_value
	support_duplicate_rng.seed = seed_value + 51051
	if room_id.is_empty():
		var descriptor: Dictionary = room.get("descriptor")
		room_id = str(descriptor.get("id", ""))
	var encounter: Chapter4EncounterConfig = room.get("encounter") as Chapter4EncounterConfig
	room_waves = encounter.waves.duplicate(true) if encounter != null else []
	_tactics_plan = {"routes":encounter.checkpoint_routes.duplicate(true), "post_route":encounter.post_route_orders.duplicate(true), "checkpoints":{}} if encounter != null else {}
	var checkpoints: Node = room.get_node_or_null("Checkpoints")
	if checkpoints != null:
		for marker: Node in checkpoints.get_children():
			if marker is Marker2D:
				_tactics_plan["checkpoints"][str(marker.name)] = [marker.position.x, marker.position.y]
	for door: Chapter4Door in doors:
		door.capture_required = rules.capture_required
		door.recapture_seconds = rules.recapture_seconds
		door.spawn_interval = rules.enemy_interval
		door.support_interval = rules.support_interval
		door.pending_units.clear()
		door.ownership_changed.connect(_on_ownership_changed)
	_network_routes = ROUTE_NETWORK.network_for_room(room)

## Shared WaveSpawner start entry point remains idempotent.
func _start_next_wave() -> void:
	if completed or _current_wave_index >= 0:
		return
	_current_wave_index = 0
	enabled = true
	_gap_left = rules.batch_gap_seconds
	_load_wave()

## Load one wave only; occupied gates retain its paused data until wave completion.
func _load_wave() -> void:
	for door: Chapter4Door in doors:
		door.pending_units.clear()
	if _current_wave_index >= room_waves.size():
		return
	var gate_plan: Dictionary = room_waves[_current_wave_index]["gates"]
	for door: Chapter4Door in doors:
		if door.initial_blue:
			door.pending_units.assign(gate_plan.get(door.gate_id, []))
	wave_started.emit(_current_wave_index)

## P4：在派遣前把冻结的插曲覆盖写入本房 room_waves 深拷贝（模板、固定roster同槽同步，seed不变）；
## 原 encounter 资源不动。基础槽与审核记录不一致时拒绝覆盖并取消插曲，不硬塞。
func apply_interlude(task: Node) -> bool:
	interlude = task
	interlude_override = {}
	if task == null or _current_wave_index >= 0:
		return false
	var slot: Dictionary = task.call("chapter4_slot") as Dictionary
	if slot.is_empty():
		return false
	var wave_index: int = int(slot["wave"])
	var gate: String = str(slot["gate"])
	var index: int = int(slot["slot"])
	if wave_index < 0 or wave_index >= room_waves.size():
		task.call("cancel", "wave_missing")
		return false
	var wave: Dictionary = room_waves[wave_index]
	var templates: Array = (wave.get("gates", {}) as Dictionary).get(gate, []) as Array
	if index >= templates.size() or str(templates[index]) != str(slot["replaces"]):
		task.call("cancel", "base_mismatch")
		return false
	var rosters: Dictionary = wave.get("rosters", {}) as Dictionary
	var gate_rosters: Array = rosters.get(gate, []) as Array
	var before: int = (gate_rosters[index] as Array).size() if index < gate_rosters.size() else Chapter4UnitCatalog.roster(str(slot["replaces"]), 0).size()
	var roster: Array[String] = Chapter4UnitCatalog.roster(str(slot["template"]), 0)
	templates[index] = str(slot["template"])
	while gate_rosters.size() <= index:
		gate_rosters.append([])
	gate_rosters[index] = roster.duplicate()
	rosters[gate] = gate_rosters
	wave["rosters"] = rosters
	wave["hostile_count"] = float(wave.get("hostile_count", 0.0)) - float(before) + float(roster.size())
	interlude_override = {"wave": wave_index, "gate": gate, "slot": index, "template": str(slot["template"])}
	return true

## Advance the planned schedule and discard this wave's suppressed gates.
func _advance_planned_wave() -> void:
	if interlude != null and is_instance_valid(interlude):
		interlude.call("on_wave_left", _current_wave_index)
	_current_wave_index += 1
	_wave_cancelled = false
	_load_wave()

## 每帧调度门与单位目标；暂停由SceneTree统一冻结。
func _process(delta: float) -> void:
	if not enabled or completed or _room == null:
		return
	step(delta)

## Advance supports and contacts before the exclusive hostile batch scheduler.
func step(delta: float) -> void:
	if completed:
		return
	_prune_units()
	for unit: Chapter4Unit in units:
		unit.goal_position = _route_goal(unit)
	_process_support_reinforcements(delta)
	_refresh_capture_requirements()
	_process_contacts(delta)
	_schedule_hostile_batch(delta)
	objective_changed.emit()

## Every live hostile must clear before another planned or reinforcement batch.
func _schedule_hostile_batch(delta: float) -> void:
	if _team_count("enemy") > 0 or not get_tree().get_nodes_in_group(&"chapter4_vehicle_wreck").is_empty():
		return
	if blue_count() > 0 and captured_count() == blue_count():
		finish("occupation")
		return
	if _batch_in_flight:
		_batch_in_flight = false
		if _batch_kind == "wave":
			_advance_planned_wave()
		_gap_left = rules.batch_gap_seconds
		return
	if _wave_cancelled:
		_advance_planned_wave()
		_gap_left = rules.batch_gap_seconds
	if not _has_pending_hostiles() and _current_wave_index >= room_waves.size():
		finish("clear")
		return
	_gap_left -= delta
	if _gap_left > 0.0 or rules.max_hostile_units <= 0:
		return
	if not counterattacks.is_empty():
		_dispatch_counterattack()
		return
	var deployment: Array[Dictionary] = []
	for door: Chapter4Door in active_blue_doors():
		for index: int in range(door.pending_units.size()):
			var wave: Dictionary = room_waves[_current_wave_index]
			var rosters: Array = wave.get("rosters", {}).get(door.gate_id, [])
			var seeds: Array = wave.get("seeds", {}).get(door.gate_id, [])
			var fixed_seed: int = int(seeds[index]) if index < seeds.size() else (str(_room.get("room_id")) + door.gate_id + str(_current_wave_index) + str(index)).hash()
			var roster: Array = rosters[index] if index < rosters.size() else Chapter4UnitCatalog.roster(door.pending_units[index], fixed_seed)
			deployment.append({"template": door.pending_units[index], "door": door, "roster":roster, "seed":fixed_seed, "slot":index})
	if deployment.size() > rules.max_hostile_units:
		return
	for entry: Dictionary in deployment:
		var door: Chapter4Door = entry["door"]
		_crisis_exempt_next = not interlude_override.is_empty() and int(interlude_override["wave"]) == _current_wave_index and str(interlude_override["gate"]) == door.gate_id and int(interlude_override["slot"]) == int(entry["slot"])
		var spawned: Chapter4Unit = _spawn_unit(str(entry["template"]), "enemy", door.global_position + door.spawn_offset, door.gate_id, "", entry["roster"], int(entry["seed"]))
		door.pending_units.clear()
		if interlude != null and is_instance_valid(interlude) and not interlude_override.is_empty() and int(interlude_override["wave"]) == _current_wave_index and str(interlude_override["gate"]) == door.gate_id and int(interlude_override["slot"]) == int(entry["slot"]):
			interlude.call("on_chapter4_unit", spawned)
	_batch_kind = "wave"
	_batch_in_flight = true

## Apply checkpoint, defense and recapture doctrine without modifying room geometry.
func _goal_for(unit: Chapter4Unit) -> Vector2:
	return Chapter4Tactics.goal(unit, doors, _opponents_of(unit.team))

## 对手名单按阵营每帧只收集一次，同帧各编队共用；帧号或任一组人数变化即重建，死亡与倒地仍由战术层逐个实时判定。
func _opponents_of(team: String) -> Array[Node2D]:
	var tree: SceneTree = get_tree()
	var stamp: Array[int] = [Engine.get_physics_frames(), Engine.get_process_frames(), tree.get_node_count_in_group(&"enemy"), tree.get_node_count_in_group(&"player"), tree.get_node_count_in_group(&"chapter4_support")]
	var key: String = "support" if team == "support" else "other"
	var cached: Dictionary = _opponent_cache.get(key, {}) as Dictionary
	if cached.get("stamp", []) == stamp:
		return cached["actors"] as Array[Node2D]
	var friendlies: Array[Node2D] = []
	var group: Array[Node] = tree.get_nodes_in_group(&"enemy") if team == "support" else tree.get_nodes_in_group(&"player") + tree.get_nodes_in_group(&"chapter4_support")
	for actor: Node in group:
		if actor is Node2D:
			friendlies.append(actor as Node2D)
	_opponent_cache[key] = {"stamp": stamp, "actors": friendlies}
	return friendlies

## 士兵进门离场计数；敌人夺回后由下一预定波恢复该门出兵。
## 编队成员与玩家名单每步只取一次（以前每扇门都复制一遍编队并重建成员表，门多兵多时开销成倍）；
## 前一扇门刚进门消耗掉的成员已标记死亡，后面的门跳过它，结果与逐门重取一致。
func _process_contacts(delta: float) -> void:
	var roster: Array = []
	for unit: Chapter4Unit in units.duplicate():
		if is_instance_valid(unit):
			for member: Enemy in unit.alive_members():
				roster.append([unit, member])
	var players: Array[Node] = get_tree().get_nodes_in_group(&"player")
	for door: Chapter4Door in doors:
		if not door.initial_blue:
			continue
		var hostile_present: bool = false
		var friendly_present: bool = false
		var door_point: Vector2 = door.global_position
		## 预筛只是加速：两个半径必须与最终的 at_gate 判定同源，否则会先把人筛掉、永远走不到最终入口。
		## 敌军判定圈是门心 23px（不随门幅变化）；支援入口是整块门叶矩形，旧代码只按 列数×8 与固定 23px 半高算，
		## Blue6（2 列×10 行）只有约 29px，站在外侧门叶（相对门心 −5, +64）的士兵在预筛阶段就被过滤。
		## 改用与 contains_support_entrance 同一矩形外接圆后，Blue6 的预筛半径由 29.0 变为约 97.3。
		var scale: float = maxf(absf(door.global_scale.x), absf(door.global_scale.y))
		var hostile_reach: float = maxf(23.0, 23.0 * scale) + 1.0
		var support_reach: float = door.support_prefilter_reach() + 1.0
		for pair: Array in roster:
			if not is_instance_valid(pair[0]) or not is_instance_valid(pair[1]):
				continue
			## 先取编队再按队伍分流半径：原来 unit 在距离判定之后才取，无法按 team 选半径。
			var unit: Chapter4Unit = pair[0] as Chapter4Unit
			var member: Enemy = pair[1] as Enemy
			var reach: float = support_reach if unit.team == "support" else hostile_reach
			if member.global_position.distance_squared_to(door_point) > reach * reach:
				continue
			if member.is_dead or member.is_queued_for_deletion():
				continue
			var at_gate: bool = door.contains_support_entrance(member.global_position) if unit.team == "support" else member.global_position.distance_to(door.global_position) <= 23.0
			if not at_gate:
				continue
			if unit.team == "support":
				var entrance_ray: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(member.global_position, door.support_entrance_point(member.global_position), 1 | 16)
				entrance_ray.exclude = [member.get_rid()]
				if not _room.get_world_2d().direct_space_state.intersect_ray(entrance_ray).is_empty():
					continue
				friendly_present = true
				if door.accept_support(member.get_instance_id()):
					unit.consume_member(member)
					if completed:
						return
			elif unit.can_recapture_gate(door.gate_id):
				hostile_present = true
		for member: Node in players:
			if is_instance_valid(member) and member is Node2D and member.get("is_downed") != true and (member as Node2D).global_position.distance_to(door.global_position) <= 23.0:
				friendly_present = true
		door.advance_recapture(delta, hostile_present, friendly_present)

## Captures freeze this gate; recapture resumes only with the next planned wave.
func _on_ownership_changed(door: Chapter4Door, captured: bool) -> void:
	if completed:
		return
	if not captured:
		_refresh_capture_requirements()
		door.pending_units.clear()
		objective_changed.emit()
		return
	_refresh_capture_requirements()
	occupation_events += 1
	if captured_count() == blue_count():
		counterattacks.clear()
		for entry: Chapter4Door in doors:
			entry.pending_units.clear()
		_wave_cancelled = true
	else:
		var tier: String = "last" if active_blue_doors().size() == 1 else str(mini(captured_count(), 3))
		if not _response_tiers.has(tier):
			_response_tiers[tier] = true
			for batch: Array in rules.response_batches(tier):
				counterattacks.append({"templates": batch.duplicate(), "target_gate": door.gate_id})
	objective_changed.emit()

## A configured extra batch deploys together from current enemy-owned blue gates.
func _dispatch_counterattack() -> void:
	if counterattacks.is_empty() or _team_count("enemy") > 0:
		return
	var choices: Array[Chapter4Door] = active_blue_doors()
	var templates: Array = counterattacks[0]["templates"]
	var target_gate: String = str(counterattacks[0].get("target_gate", ""))
	var target_point: Vector2 = Vector2.ZERO
	for gate: Chapter4Door in doors:
		if gate.gate_id == target_gate:
			target_point = gate.global_position
	choices.sort_custom(func(a: Chapter4Door, b: Chapter4Door) -> bool: return a.global_position.distance_squared_to(target_point) < b.global_position.distance_squared_to(target_point))
	if choices.is_empty() or templates.size() > rules.max_hostile_units:
		return
	counterattacks.pop_front()
	for index: int in range(templates.size()):
		var door: Chapter4Door = choices[index % choices.size()]
		_spawn_unit(str(templates[index]), "enemy", door.global_position + door.spawn_offset, door.gate_id, target_gate)
	_batch_kind = "response"
	_batch_in_flight = true

## 整批实例化，使用确定性种子解析混编与阵型。
func _spawn_unit(template_id: String, team_name: String, point: Vector2, source_gate_id: String = "", response_gate_id: String = "", fixed_roster: Array = [], fixed_seed: int = -1) -> Chapter4Unit:
	var unit: Chapter4Unit = _create_unit(template_id)
	unit.setup(template_id, team_name, _rng.randi() if fixed_seed < 0 else fixed_seed)
	if not fixed_roster.is_empty():
		unit.set_authored_roster(fixed_roster)
	if team_name == "enemy" and not _crisis_exempt_next:
		crisis_owed = unit.crisis_trim(crisis_owed, CrisisLevel.enemy_count_scale())
	_crisis_exempt_next = false
	unit.position = point
	var points: PackedVector2Array = PackedVector2Array()
	var kind: String = "group" if unit.category.ends_with("group") else "phalanx"
	if unit.category.ends_with("group") or unit.category.ends_with("phalanx"):
		var checkpoints: Dictionary = _tactics_plan.get("checkpoints", {})
		for key: String in _tactics_plan.get("routes", {}).get(source_gate_id, []):
			var coordinates: Array = checkpoints.get(key, [])
			if coordinates.size() == 2:
				points.append(Vector2(float(coordinates[0]), float(coordinates[1])))
	unit.set_tactical_route(points, str(_tactics_plan.get("post_route", {}).get(kind, "protect_blue")), response_gate_id)
	units.append(unit)
	_room.add_child(unit)
	if _uses_route_network(unit):
		_install_network_routes(unit)
	return unit

## 查询当前敌方拥有的蓝门，不含初始支援点。
func active_blue_doors() -> Array[Chapter4Door]:
	var result: Array[Chapter4Door] = []
	for door: Chapter4Door in doors:
		if door.initial_blue and not door.captured:
			result.append(door)
	return result

## 本房蓝门总数。
func blue_count() -> int:
	var count: int = 0
	for door: Chapter4Door in doors:
		if door.initial_blue:
			count += 1
	return count

## 当前已占领门数量，夺回后立即降低。
func captured_count() -> int:
	return blue_count() - active_blue_doors().size()

## 活着的单位数用于出场限流，个体人数由编队维护。
func _team_count(team_name: String) -> int:
	var count: int = 0
	for unit: Chapter4Unit in units:
		if is_instance_valid(unit) and unit.team == team_name and not unit.alive_members().is_empty():
			count += 1
	return count

## Paused current-wave data never prevents advancement past an occupied gate.
func _has_pending_hostiles() -> bool:
	return not counterattacks.is_empty() or _current_wave_index < room_waves.size()

## 清理死亡单位的登记；既有敌人死亡和掉落仍由演员负责。
func _prune_units() -> void:
	for index: int in range(units.size() - 1, -1, -1):
		var unit: Chapter4Unit = units[index]
		if not is_instance_valid(unit):
			units.remove_at(index)
		elif unit.alive_members().is_empty():
			units.remove_at(index)
			unit.release_after_deaths()

## Complete after hostile clearance; debug skip alone can remove living formations.
func finish(reason: String) -> void:
	if completed:
		return
	completed = true
	completion_reason = reason
	enabled = false
	if interlude != null and is_instance_valid(interlude):
		interlude.call("on_battle_finished", reason)
	if reason == "debug":
		for unit: Chapter4Unit in units:
			if is_instance_valid(unit):
				unit.queue_free()
		units.clear()
	room_completed.emit(reason)
	all_waves_cleared.emit()
	objective_changed.emit()

## Remove only hostile formations and wrecks, keeping support and gate ownership intact.
func _debug_clear_current_hostiles() -> void:
	for unit: Chapter4Unit in units.duplicate():
		if is_instance_valid(unit) and unit.team == "enemy":
			units.erase(unit)
			unit.queue_free()
	for wreck: Node in get_tree().get_nodes_in_group(&"chapter4_vehicle_wreck"):
		wreck.remove_from_group(&"chapter4_vehicle_wreck")
		wreck.queue_free()
	counterattacks.clear()
	for door: Chapter4Door in doors:
		door.pending_units.clear()
	_batch_in_flight = false
	_batch_kind = ""
	_wave_cancelled = false

## F1 skips exactly one configured wave; only the last wave opens the room exits.
func force_complete_current_wave() -> void:
	if completed:
		return
	if _current_wave_index < 0:
		_start_next_wave()
	_debug_clear_current_hostiles()
	_advance_planned_wave()
	_gap_left = rules.batch_gap_seconds
	if _current_wave_index >= room_waves.size():
		finish("debug")
	else:
		objective_changed.emit()

## Recalculate on ownership changes, preserving progress when gates are retaken.
func _refresh_capture_requirements() -> void:
	var remaining: Array[Chapter4Door] = active_blue_doors()
	for door: Chapter4Door in remaining:
		door.capture_required = rules.last_capture_required if remaining.size() == 1 else rules.capture_required
		door.refresh_visual()


## 每扇友方门沿用独立倒计时；藏品只改变支援间隔，不改变敌军波次。
func _process_support_reinforcements(delta: float) -> void:
	var gs: Node = ReinforcementCatalog.state()
	var reduction: float = float(gs.call("collectible_stat", "support_interval_reduction")) if gs != null else 0.0
	var interval: float = maxf(0.1, rules.support_interval - reduction)
	for door: Chapter4Door in doors:
		if not is_equal_approx(door.support_interval, interval):
			door.support_left = minf(door.support_left, interval)
			door.support_interval = interval
		if not door.initial_blue or door.captured:
			if _team_count("support") < rules.max_support_units and _support_queue.is_empty() and door.support_due(delta):
				_queue_support_round(door.global_position + door.spawn_offset, true)
	_flush_support_queue()


## 队伍没有夺门场景时从当前主控附近进场，依照现有Actor索敌正常作战。
func _support_fallback_point() -> Vector2:
	var gs: Node = ReinforcementCatalog.state()
	if gs == null:
		return Vector2.ZERO
	for actor: Node in get_tree().get_nodes_in_group(&"player"):
		if actor is Node2D and str(gs.call("role_of",actor)) == str(gs.get("squad_controlled_role")):
			return (actor as Node2D).global_position
	return Vector2.ZERO


## 抽签结果在请求轮次时冻结；排队期间换人或获得效果不会重新掷骰。
## natural=true 仅限友方门自然计时到期：C051 在原轮次入队后独立掷骰一次，成功则深拷贝其中一支追加到同一队列与门坐标。
func _queue_support_round(point: Vector2, natural: bool = false) -> void:
	var squads: Array[Dictionary] = ReinforcementCatalog.roll_round(_rng)
	if not natural:
		ReinforcementCatalog.enhance_beacon_round(squads)
	for squad: Dictionary in squads:
		_support_queue.append(_support_entry(squad, point))
	if not natural or squads.is_empty():
		return
	var chance: float = CollectibleCatalog.natural_support_duplicate_chance()
	if chance <= 0.0:
		return
	var roll: float = float(support_duplicate_roll_source.call()) if support_duplicate_roll_source.is_valid() else support_duplicate_rng.randf()
	if roll >= chance:
		return
	var index: int = 0
	if squads.size() > 1:
		index = int(support_duplicate_pick_source.call(squads.size())) if support_duplicate_pick_source.is_valid() else support_duplicate_rng.randi_range(0, squads.size() - 1)
	_support_queue.append(_support_entry(squads[clampi(index, 0, squads.size() - 1)], point))
	support_duplicates += 1

## 冻结一支已抽中小队：模板与完整 roster 深拷贝，等级与 C045 扩编随快照保留，不与其他条目共享可变数组。
func _support_entry(squad: Dictionary, point: Vector2) -> Dictionary:
	return {"template":str(squad["template"]), "roster":(squad["roster"] as Array).duplicate(true), "point":point}


## 实际编队预算按小队计数；三支同时触发时依次落地，剩余队伍保留。
func _flush_support_queue() -> void:
	while not _support_queue.is_empty() and _team_count("support") < rules.max_support_units:
		var next: Dictionary = _support_queue.pop_front()
		_spawn_unit(str(next["template"]), "support", next["point"], "", "", next["roster"])


## 紧急召唤只抽一轮，从距主控最近的友方门入场；不修改任何正常倒计时。
## 信标由拾取的碰撞回调触发，物理查询期间不能立即生成带碰撞体的援军：deferred 为真时本轮先入队，落地推迟到查询结束之后。
func request_emergency_reinforcements(deferred: bool = false) -> bool:
	if completed or not enabled or _room == null or _room.get("reward_room") == true:
		return false
	var origin: Vector2 = _support_fallback_point()
	var entrance: Vector2 = origin
	var nearest: float = INF
	for door: Chapter4Door in doors:
		if not door.initial_blue or door.captured:
			var distance: float = origin.distance_squared_to(door.global_position)
			if distance < nearest:
				nearest = distance
				entrance = door.global_position + door.spawn_offset
	_queue_support_round(entrance)
	if deferred:
		call_deferred("_flush_support_queue")
	else:
		_flush_support_queue()
	return true


## 虚拟工厂：第四层始终创建原编队，第五层可为完整Boss集团返回专用子类。
func _create_unit(_template_id: String) -> Chapter4Unit:
	return Chapter4Unit.new()

## ===== 路线网络 =====

## 路线单位的检查点与镇守点先投到走廊内；我方小兵先听F键号令，散开进攻时才按房间学说取目标。
func _route_goal(unit: Chapter4Unit) -> Vector2:
	if unit.has_meta(&"route_network"):
		_snap_route_to_network(unit)
	if unit.team == "support" and not unit.has_meta(&"centurion_ally"):
		var commanded: Vector2 = _command_goal(unit)
		if commanded.is_finite():
			return commanded
	return _goal_for(unit)

var _command_frame: int = -1 ## 号令名单所在处理帧。
var _command_leaders: Array[Node2D] = [] ## 本帧站立的三名队员。
var _command_enemies: Array[Node2D] = [] ## 本帧存活敌人。

## 我方小兵的F键号令目标；读取全队阵型与号令，名单每帧只取一次。
func _command_goal(unit: Chapter4Unit) -> Vector2:
	var gs: Node = ReinforcementCatalog.state()
	if gs == null:
		return Vector2(INF, INF)
	var formation: String = str(gs.get("squad_formation"))
	var order: String = str(gs.get("squad_support_order"))
	if formation != "compact" and order != "defend":
		return Vector2(INF, INF)
	var frame: int = Engine.get_process_frames()
	if frame != _command_frame:
		_command_frame = frame
		_command_leaders.clear()
		_command_enemies.clear()
		for actor: Node in get_tree().get_nodes_in_group(&"player"):
			if actor is Node2D:
				_command_leaders.append(actor as Node2D)
		for actor: Node in get_tree().get_nodes_in_group(&"enemy"):
			if actor is Node2D:
				_command_enemies.append(actor as Node2D)
	return Chapter4Tactics.command_goal(unit, doors, _command_leaders, _command_enemies, formation, order)

## 我方援军与敌方编队走路线；含猎犬或空中单位的编队与Boss集团（演员无普通配置）保持自由机动。
func _uses_route_network(unit: Chapter4Unit) -> bool:
	if _network_routes == null:
		return false
	if unit.team == "support":
		return true
	if unit.team != "enemy" or _boss_template(unit.template_id):
		return false
	for id: String in unit._roster:
		var data: Chapter4ActorConfig = Chapter4UnitCatalog.actor_config(id)
		if id.contains(FREE_ACTOR_TAG) or data == null or data.flying:
			return false
	return true

## Boss集团模板保持自由机动；第四层没有此类编队，第五层按Boss目录判断。
func _boss_template(_template_id: String) -> bool:
	return false

## 编队中心按路网图选路、三分之一成员接敌即停步；地面成员路内直接走向槽位，不再逐个网格寻路。
func _install_network_routes(unit: Chapter4Unit) -> void:
	unit.set_meta(&"route_network", true)
	unit.network_march = true
	unit.set("_routes", _network_routes)
	unit.set("_anchor_path", PackedVector2Array())
	unit.set("_path_left", 0.0)
	for member: Enemy in unit.alive_members():
		if member.get("is_air") == true:
			continue
		member.global_position = _network_routes.call("free_spot", member.global_position) as Vector2
		member.set("_ground_routes", _network_routes)
		member.set("network_steer", true)
		member.call("_reset_navigation_route")
	network_units += 1

## 检查点与镇守点落在走廊外时投到最近路格，保证路线单位能真正抵达并推进。
func _snap_route_to_network(unit: Chapter4Unit) -> void:
	var route: PackedVector2Array = unit.checkpoint_route
	var changed: bool = false
	for index: int in range(unit.checkpoint_index, route.size()):
		var snapped: Vector2 = _on_network(route[index])
		if snapped != route[index]:
			route[index] = snapped
			changed = true
	if changed:
		unit.checkpoint_route = route
	if unit.key_position.is_finite():
		unit.key_position = _on_network(unit.key_position)

## 走廊内的点原样保留，走廊外的点取最近可走路格中心。
func _on_network(point: Vector2) -> Vector2:
	if _network_routes == null or bool(_network_routes.call("contains", point)):
		return point
	return _network_routes.call("nearest_road", point) as Vector2
