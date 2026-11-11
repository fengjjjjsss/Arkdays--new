## ===== 资源池扩充P4：单房插曲运行时——目标登记、撤离/死亡/取消互斥、一次性补给与短提示 =====
## 原调度器仍拥有出生、推进与清场：前三层 WaveSpawner 只在出生时询问场景并回报实例，
## 门战（第四、五层与战斗模式第三层）由 Chapter4Battle 在派遣前把覆盖写入本房 room_waves 副本并回报实际编队。
## 本节点只追踪指定目标的生命周期，并把结果写回 BattleInterlude 冻结的计划（终态只写一次）。
extends Node
class_name BattleInterludeTask

const MARKER: Script = preload("res://scene/systems/battle_interlude_marker.gd")
const PICKUP_SCENE: PackedScene = preload("res://scene/pickup.tscn")
const EVAC_REFRESH_FRAMES: int = 30 ## 第五层改指撤离门的可达性复查间隔（物理帧）；门归属或动态障碍变化时立即复查。
var room: Node2D = null ## 所属关卡根。
var floor_index: int = 1 ## 所属层，决定回报与候选。
var gate_battle: bool = false ## 门战调度（第四、五层与战斗模式第三层）；否则为前三层 WaveSpawner。
var room_id: String = "" ## 候选表里的地图ID。
var room_key: String = "" ## 本局房间结算身份（与搜刮 loot_key 相同）。
var plan: Dictionary = {} ## GameState 中冻结计划的可写引用。
var row: Dictionary = {} ## 所选候选的深拷贝。
var theme: String = "none" ## 插曲主题；none 时所有钩子原样放行。
var spawner: Node = null ## 前三层 WaveSpawner。
var battle: Node = null ## 第四层 Chapter4Battle。
var targets: Array[Enemy] = [] ## 已出生的指定目标。
var expected_targets: int = 0 ## 达成插曲需要击败的目标数。
var spawned_count: int = 0 ## 已出生的指定目标数。
var killed_count: int = 0 ## 已被正常击败的指定目标数（含裂伤、反射、援军等任何正常伤害）。
var escaped: bool = false ## 运输目标是否已活着退场。
var outcome_reason: String = "" ## 终态原因（arrived / timeout / 取消原因）。
var diagnostics: Array[String] = [] ## 路线异常、基础配置不符等诊断。
var supply_point: Vector2 = Vector2(INF, INF) ## 补给实际掉落点（测试读取）。
var supply_pickup: WeakRef = null ## 本次掉落的补给实体。
var hint_text: String = "" ## 出生短提示。
var _killed: Dictionary = {} ## instance_id -> true，重复死亡回调只计一次。
var _escaped: Dictionary = {} ## instance_id -> true，撤离与死亡互斥。
var _hint_shown: bool = false ## 每次进房只提示一次。
var _carrier: WeakRef = null ## 前三层运输者。
var _evac_point: Vector2 = Vector2(INF, INF) ## 前三层撤离点（全局坐标）。
var _carrier_elapsed: float = 0.0 ## 运输已进行的战斗时间。
var _carrier_best: float = INF ## 到撤离点的最近距离。
var _carrier_stall: float = 0.0 ## 没有再拉近的累计秒数。
var _unit: WeakRef = null ## 第四层特殊编队。
var _escort_route: PackedVector2Array = PackedVector2Array() ## 车队护卫原门路线（运输结束后恢复其收尾学说）。
var _escort_order: String = "protect_blue" ## 护卫原收尾学说。
var _evac_cache: Vector2 = Vector2(INF, INF) ## 第五层改指撤离门的上次结果。
var _evac_key: String = "" ## 上次结果对应的敌方蓝门集合与网格版本。
var _evac_frame: int = -EVAC_REFRESH_FRAMES ## 上次复查可达性时的物理帧号。
var _last_death: Vector2 = Vector2(INF, INF) ## 最后一个目标的死亡位置，补给在此掉落。
var _markers: Array[Node2D] = [] ## 目标头顶标记。

## 冻结并读取本房计划；无插曲时节点保持惰性。
func setup(target_room: Node2D, floor_value: int, id: String, tier: String, key: String) -> void:
	name = "BattleInterlude"
	room = target_room
	floor_index = floor_value
	room_id = id
	gate_battle = floor_value >= 4 or BattleInterlude.is_layer3_room(id)
	room_key = key
	plan = BattleInterlude.plan_for(floor_value, id, tier, key)
	theme = str(plan.get("type", "none"))
	row = BattleInterlude.candidate(str(plan.get("candidate", "")))
	if theme != "none" and row.is_empty():
		theme = "none"
	hint_text = BattleInterlude.hint(theme)
	expected_targets = _expected_count()
	if theme != "none":
		add_to_group(&"kill_listener")

## 本房是否有插曲（含重试时已到终态的同一插曲：编制照常复现，只是不再结算）。
func active() -> bool:
	return theme != "none"

## 冻结计划的当前状态。
func state() -> String:
	return str(plan.get("state", "none"))

## 军需车队（第四层）与精英军需车队（第五层）共用运输任务流程。
func _is_convoy() -> bool:
	return theme in ["supply_convoy", "elite_supply_convoy"]

## 每种主题需要击败的指定目标数。
func _expected_count() -> int:
	if theme in ["transport", "elite_escort", "supply_convoy", "elite_supply_convoy", "elite_air_escort", "command_sweep"]:
		return 1
	if theme == "artillery_rush":
		return Chapter5UnitCatalog.roster(str(row.get("template", "")), 0).size()
	if theme == "breach_column":
		return BattleInterlude.count_roles(Chapter5UnitCatalog.roster(str(row.get("template", "")), 0), ["c5_bomber_elite"])
	if theme == "burst":
		return int((row.get("expect", {}) as Dictionary).get("count", 0))
	var roster: Array[String] = Chapter4UnitCatalog.roster(str(row.get("template", "")), 0)
	if theme == "crossfire":
		return roster.size()
	if theme == "rhodes_elite":
		return BattleInterlude.count_roles(roster, ["rhodes_elite"])
	if theme == "weilong_assault":
		return BattleInterlude.count_roles(roster, ["weilong"])
	return 0

## 测试与报告读取的结果摘要。
func summary() -> Dictionary:
	return {"theme": theme, "candidate": str(row.get("id", "")), "state": state(), "spawned": spawned_count, "expected": expected_targets, "killed": killed_count, "escaped": escaped, "reason": outcome_reason, "ingots_issued": bool(plan.get("ingots_issued", false)), "supply_issued": bool(plan.get("supply_issued", false))}

## 取消（未出生被压制、跳波、开发清除、基础配置不符）：不发奖励、不补刷。
func cancel(reason: String) -> void:
	if BattleInterlude.set_state(plan, "cancelled"):
		outcome_reason = reason
	diagnostics.append(reason)
	if spawned_count == 0 and reason in ["base_mismatch", "wave_missing", "marker_missing"]:
		push_warning("[BattleInterlude] %s %s: %s" % [room_id, str(row.get("id", "")), reason])
		theme = "none"

# ============================ 前三层 WaveSpawner 适配 ============================

## 接入前三层调度器；先核对审核记录与本房实际配置/Marker，不符则整段插曲作废。
func attach_spawner(node: Node) -> bool:
	spawner = node
	if not active():
		return false
	var errors: Array[String] = validate_early_room()
	if not errors.is_empty():
		for error: String in errors:
			diagnostics.append(error)
		cancel("base_mismatch" if not errors[0].begins_with("marker") else "marker_missing")
		return false
	node.set("interlude", self)
	return true

## 核对（波, 组, 条目）的原兵种与数量、运输路线Marker与精英原型。
func validate_early_room() -> Array[String]:
	var errors: Array[String] = []
	var level: LevelConfig = spawner.get("level_config") as LevelConfig if spawner != null else null
	if level == null:
		return ["no level_config"]
	var wave_index: int = int(row.get("wave", -1))
	var group_index: int = int(row.get("group", -1))
	var entry_index: int = int(row.get("entry", -1))
	if wave_index < 0 or wave_index >= level.waves.size() or level.waves[wave_index] == null:
		return ["wave %d missing" % wave_index]
	var wave: WaveConfig = level.waves[wave_index]
	if group_index < 0 or group_index >= wave.spawn_groups.size() or wave.spawn_groups[group_index] == null:
		return ["group %d missing" % group_index]
	var group: SpawnGroup = wave.spawn_groups[group_index]
	if entry_index < 0 or entry_index >= group.spawn_entries.size() or group.spawn_entries[entry_index] == null or group.spawn_entries[entry_index].enemy_scene == null:
		return ["entry %d missing" % entry_index]
	var entry: SpawnEntry = group.spawn_entries[entry_index]
	var expect: Dictionary = row.get("expect", {}) as Dictionary
	if entry.enemy_scene.resource_path.get_file().get_basename() != str(expect.get("scene", "")) or entry.count != int(expect.get("count", -1)):
		errors.append("entry %s x%d != expected %s" % [entry.enemy_scene.resource_path.get_file(), entry.count, str(expect)])
	if int(row.get("ordinal", 0)) >= entry.count:
		errors.append("ordinal out of range")
	if theme == "transport":
		for marker_name: Variant in (row.get("route", []) as Array) + [row.get("evac", "")]:
			if not room.get_node_or_null(str(marker_name)) is Marker2D:
				errors.append("marker %s missing" % str(marker_name))
	if theme == "elite_escort" and not ResourceLoader.exists(EnemyPaths.scene_path(str(row.get("replace_with", "")))):
		errors.append("elite scene %s missing" % str(row.get("replace_with", "")))
	return errors

## 本条出生是否为插曲指定位置（ordinal<0 表示整条目）。
func _matches(wave_index: int, group_index: int, entry_index: int, ordinal: int) -> bool:
	return active() and wave_index == int(row.get("wave", -1)) and group_index == int(row.get("group", -1)) and entry_index == int(row.get("entry", -1)) and (int(row.get("ordinal", 0)) < 0 or ordinal == int(row.get("ordinal", 0)))

## 危机等级减员前询问：插曲指定的出生槽不能被省略。
func claims_slot(wave_index: int, group_index: int, entry_index: int, ordinal: int) -> bool:
	return _matches(wave_index, group_index, entry_index, ordinal)

## 出生前询问：精英押送只把指定一名替换为本层已有精英原型，不改共享Resource。
func scene_for_spawn(wave_index: int, group_index: int, entry_index: int, ordinal: int, scene: PackedScene) -> PackedScene:
	if theme != "elite_escort" or not _matches(wave_index, group_index, entry_index, ordinal):
		return scene
	var packed: PackedScene = load(EnemyPaths.scene_path(str(row.get("replace_with", "")))) as PackedScene
	return packed if packed != null else scene

## 出生登记后回报：运输改走撤离路线、急射装配置、精英加标记；全部走原出生/存活登记。
func on_spawned(enemy: Enemy, wave_index: int, group_index: int, entry_index: int, ordinal: int) -> void:
	if not _matches(wave_index, group_index, entry_index, ordinal) or not is_instance_valid(enemy):
		return
	_show_hint()
	if theme == "transport":
		var points: Array[Vector2] = []
		for marker_name: Variant in row.get("route", []) as Array:
			points.append((room.get_node(str(marker_name)) as Marker2D).global_position)
		_evac_point = (room.get_node(str(row.get("evac", ""))) as Marker2D).global_position
		points.append(_evac_point)
		enemy.set_patrol_points(points, 0, false)
		_carrier = weakref(enemy)
		_carrier_elapsed = 0.0
		_carrier_best = INF
		_carrier_stall = 0.0
		_register(enemy, "transport", -22.0)
	elif theme == "elite_escort":
		_register(enemy, "elite", -24.0)
	elif theme == "burst":
		if enemy.has_method(&"set_burst_profile"):
			enemy.call(&"set_burst_profile", BattleInterlude.config().get("burst", {}))
		_register(enemy, "burst", -22.0)

## 前三层：插曲所在波已过而目标未全部出生（跳波、压制）→ 取消，不补刷到后续波。
func on_wave_started(index: int) -> void:
	if active() and not gate_battle and index > int(row.get("wave", -1)) and spawned_count < expected_targets:
		cancel("wave_skipped")

## 每帧推进前三层运输撤离判定，并刷新方向标记。
func _physics_process(delta: float) -> void:
	if not active():
		return
	if _carrier != null:
		_advance_carrier(delta)
	if _is_convoy():
		var evac: Vector2 = _convoy_evac()
		for marker: Node2D in _markers:
			if is_instance_valid(marker):
				marker.set("evac", evac)

## 活着抵达撤离区才逃脱；路线正常以实际抵达为准，只有超过安全上限且长时间无进展才判路线异常。
func _advance_carrier(delta: float) -> void:
	var enemy: Enemy = _carrier.get_ref() as Enemy
	if enemy == null or not is_instance_valid(enemy) or enemy.is_dead or enemy.is_queued_for_deletion():
		_carrier = null
		return
	_carrier_elapsed += delta
	var rules: Dictionary = BattleInterlude.rules()
	var distance: float = enemy.global_position.distance_to(_evac_point)
	var holding: bool = bool(enemy.get("_hold_patrol_position")) and int(enemy.get("patrol_index")) >= (enemy.get("patrol_points") as Array).size() - 1
	if distance <= float(rules.get("evac_radius", 18.0)) or (holding and distance <= 48.0):
		_escape_carrier(enemy, "arrived")
		return
	if distance < _carrier_best - 1.0:
		_carrier_best = distance
		_carrier_stall = 0.0
	elif not enemy.status.is_stunned():
		_carrier_stall += delta
	if _carrier_elapsed >= float(rules.get("transport_timeout", 30.0)) and _carrier_stall >= float(rules.get("transport_stall_window", 8.0)):
		diagnostics.append("transport stalled %.1fs at %s toward %s" % [_carrier_stall, str(enemy.global_position), str(_evac_point)])
		push_warning("[BattleInterlude] %s %s" % [room_id, diagnostics.back()])
		_escape_carrier(enemy, "timeout")

## 明确的无击杀/无掉落退场：不调用死亡入口，离开场景树后原存活登记自然移除。
func _escape_carrier(enemy: Enemy, reason: String) -> void:
	_carrier = null
	_escaped[enemy.get_instance_id()] = true
	escaped = true
	if BattleInterlude.set_state(plan, "escaped"):
		outcome_reason = reason
	enemy.is_dead = true
	enemy.remove_from_group(&"enemy")
	enemy.velocity = Vector2.ZERO
	enemy.set_physics_process(false)
	enemy.queue_free()

# ============================ 第四层 Chapter4Battle 适配 ============================

## 交给第四层战场写入本房覆盖；返回是否成功写入。
func attach_battle(node: Node) -> bool:
	battle = node
	return bool(node.call("apply_interlude", self)) if active() else false

## 门战覆盖槽描述（第三、四、五层共用 Chapter4Battle 覆盖入口）；无插曲返回空字典。
func chapter4_slot() -> Dictionary:
	if not active() or not gate_battle:
		return {}
	return {"wave": int(row.get("wave", -1)), "gate": str(row.get("gate", "")), "slot": int(row.get("slot", 0)), "replaces": str(row.get("replaces", "")), "template": str(row.get("template", ""))}

## 战场派遣出覆盖槽的真实编队后回报：装任务、日程与标记。
func on_chapter4_unit(unit: Chapter4Unit) -> void:
	if not active() or unit == null:
		return
	_unit = weakref(unit)
	_show_hint()
	if _is_convoy():
		_bind_convoy(unit)
	elif floor_index >= 5:
		_bind_chapter5(unit)
	elif theme == "crossfire":
		var schedule: Chapter4AttackSchedule = Chapter4AttackSchedule.new()
		var timing: Dictionary = BattleInterlude.config().get("crossfire", {}) as Dictionary
		schedule.setup_crossfire(float(timing.get("prepare", 1.0)), float(timing.get("group_gap", 0.35)), float(timing.get("ceasefire", 2.0)))
		unit.install_attack_schedule(schedule)
		for member: Enemy in unit.alive_members():
			_register(member, "", 0.0)
	elif theme == "rhodes_elite":
		for member: Enemy in unit.alive_members():
			if _actor_id(member) == "rhodes_elite" or member.is_elite:
				_register(member, "elite", -30.0)
	elif theme == "weilong_assault":
		var schedule: Chapter4AttackSchedule = Chapter4AttackSchedule.new()
		var weilongs: Array[Enemy] = []
		for member: Enemy in unit.alive_members():
			if _actor_id(member) == "weilong":
				weilongs.append(member)
		schedule.setup_stagger(BattleInterlude.config().get("weilong_stagger", [0.0, 0.4, 0.8]) as Array, weilongs)
		unit.install_attack_schedule(schedule)
		for member: Enemy in weilongs:
			_register(member, "elite", -36.0)

## 第五层非运输主题：错峰日程只限制首轮最早起手，不改射速；目标登记按主题。
## 急射组=全组歼灭，空中护送=精英机，爆破纵队=三只精英爆虫（自爆也算），指挥清剿=指定精英重装。
func _bind_chapter5(unit: Chapter4Unit) -> void:
	var timing: Dictionary = BattleInterlude.chapter5()
	var members: Array[Enemy] = unit.alive_members()
	if theme == "artillery_rush":
		_install_stagger(unit, timing.get("artillery_stagger", [0.0, 0.8]) as Array, ["c5_police_mortar"])
		for member: Enemy in members:
			_register(member, "burst" if _actor_id(member) == "c5_police_mortar" else "", -24.0)
	elif theme == "elite_air_escort":
		_install_stagger(unit, timing.get("air_stagger", [0.0, 0.5, 1.0]) as Array, ["helicopter", "weilong"], true)
		for member: Enemy in members:
			if _actor_id(member) == "helicopter" and member.is_elite:
				_register(member, "elite", -46.0)
				break
	elif theme == "breach_column":
		_install_stagger(unit, timing.get("breach_stagger", [0.0, 0.5, 1.0]) as Array, ["c5_bomber_elite"], true)
		for member: Enemy in members:
			if _actor_id(member) == "c5_bomber_elite":
				_register(member, "burst", -20.0)
	elif theme == "command_sweep":
		for member: Enemy in members:
			if _actor_id(member) == "rhodes_defender" and member.is_elite:
				_register(member, "elite", -30.0)
				break
	if spawned_count < expected_targets:
		diagnostics.append("%s spawned %d/%d targets" % [theme, spawned_count, expected_targets])

## 多职业首轮错峰：受控成员按 roles 顺序排槽（精英机在前、威龙按编队顺序在后），与 roster 排列无关。
## bind=true 时按槽位身份错峰（空中护送精英机/威龙1/威龙2最早0/0.5/1秒、爆破纵队三虫同理）；
## 急射组保持“相对首炮错峰”的旧口径。
func _install_stagger(unit: Chapter4Unit, offsets: Array, roles: Array, bind: bool = false) -> void:
	var schedule: Chapter4AttackSchedule = Chapter4AttackSchedule.new()
	var controlled: Array[Enemy] = []
	for role: Variant in roles:
		for member: Enemy in unit.alive_members():
			if _actor_id(member) == str(role):
				controlled.append(member)
	schedule.setup_stagger(offsets, controlled)
	schedule.roles.assign(roles)
	schedule.bind_slots = bind
	unit.install_attack_schedule(schedule)

## 成员的第四层配置键（精英派生不改 actor_id，单独识别）。
func _actor_id(member: Enemy) -> String:
	var data: Resource = member.get("actor_data") as Resource
	return str(data.get("actor_id")) if data != null else ""

## 军需车队：首辆装甲车为运输目标；护卫沿同一路线陪跑到撤离门外，运输结束后回到原收尾学说。
func _bind_convoy(unit: Chapter4Unit) -> void:
	var car: Enemy = null
	for member: Enemy in unit.alive_members():
		if _actor_id(member) == "armored_car":
			car = member
			break
	if car == null:
		cancel("no_transport_vehicle")
		return
	var plan_data: Dictionary = battle.get("_tactics_plan") as Dictionary if battle != null else {}
	var checkpoints: Dictionary = plan_data.get("checkpoints", {}) as Dictionary
	var route: PackedVector2Array = PackedVector2Array()
	for key: Variant in row.get("route", []) as Array:
		var coordinates: Array = checkpoints.get(str(key), []) as Array
		if coordinates.size() == 2:
			route.append(Vector2(float(coordinates[0]), float(coordinates[1]))) ## 与 Chapter4Battle._spawn_unit 的检查点口径一致
	var evac: Vector2 = _convoy_evac()
	_escort_route = unit.checkpoint_route.duplicate()
	_escort_order = unit.post_route_order
	var escort: PackedVector2Array = route.duplicate()
	if evac.is_finite():
		escort.append(evac)
	unit.set_tactical_route(escort, unit.post_route_order)
	var rules: Dictionary = BattleInterlude.rules()
	unit.start_mission(car, route, _convoy_evac, {"evac_radius": float(rules.get("chapter4_evac_radius", 22.0)), "checkpoint_radius": float(rules.get("checkpoint_radius", 24.0)), "timeout": float(rules.get("transport_timeout", 30.0)), "stall_window": float(rules.get("transport_stall_window", 8.0))})
	unit.mission_escaped.connect(_on_mission_escaped)
	_register(car, "transport", -46.0)

## 撤离门：配置的敌方蓝门；被我方占领后改指离运输车最近的敌方蓝门，全部失守则暂无撤离点。
## 每个物理帧都会被标记与运输任务调用：配置门仍属敌方时直接返回，不做寻路；
## 第五层改指要逐门做全图可达检查，结果按门归属与动态障碍版本缓存，最多每 EVAC_REFRESH_FRAMES 帧复查一次（以前每帧对每扇门跑 A*）。
func _convoy_evac() -> Vector2:
	if battle == null or not is_instance_valid(battle):
		return Vector2(INF, INF)
	var candidates: Array[Chapter4Door] = []
	var key: String = ""
	for value: Variant in battle.get("doors") as Array:
		var door: Chapter4Door = value as Chapter4Door
		if door == null or not door.initial_blue or door.captured:
			continue
		if door.gate_id == str(row.get("evac_gate", "")):
			return door.global_position + door.spawn_offset
		candidates.append(door)
		key += door.gate_id + ","
	var routes: RefCounted = Enemy.GROUND_ROUTES.for_room(room) if floor_index >= 5 and is_instance_valid(room) else null
	if routes != null:
		key += str(routes.get("revision"))
		if key == _evac_key and Engine.get_physics_frames() - _evac_frame < EVAC_REFRESH_FRAMES:
			return _evac_cache
	var origin: Vector2 = Vector2.ZERO
	var unit: Chapter4Unit = _unit.get_ref() as Chapter4Unit if _unit != null else null
	if unit != null and unit.mission_actor != null and is_instance_valid(unit.mission_actor.get_ref()):
		origin = (unit.mission_actor.get_ref() as Node2D).global_position
	var best: Chapter4Door = null
	var best_distance: float = INF
	for door: Chapter4Door in candidates:
		if routes != null and not _ground_reachable(origin, door.global_position + door.spawn_offset):
			continue ## 第五层：撤离门易主后只改指仍属敌方且地面可达的蓝门。
		var distance: float = origin.distance_squared_to(door.global_position)
		if distance < best_distance:
			best_distance = distance
			best = door
	var result: Vector2 = best.global_position + best.spawn_offset if best != null else Vector2(INF, INF)
	if routes != null:
		_evac_cache = result
		_evac_key = key
		_evac_frame = Engine.get_physics_frames()
	return result

## 共享地面路线网格上两点是否连通（残骸动态占格计入；无网格时按可达处理）。
func _ground_reachable(from: Vector2, to: Vector2) -> bool:
	if not is_instance_valid(room):
		return true
	var routes: RefCounted = Enemy.GROUND_ROUTES.for_room(room)
	if routes == null:
		return true
	return not (routes.call("find_path", from, to) as PackedVector2Array).is_empty()

## 运输车活着抵达撤离门：无插曲奖励；余下护卫回到原学说继续清场。
func _on_mission_escaped(actor: Enemy, reason: String) -> void:
	_escaped[actor.get_instance_id()] = true
	escaped = true
	if reason == "timeout":
		var unit: Chapter4Unit = _unit.get_ref() as Chapter4Unit if _unit != null else null
		diagnostics.append(unit.mission_diagnostic if unit != null else "timeout")
	if BattleInterlude.set_state(plan, "escaped"):
		outcome_reason = reason
	_end_escort()

## 车队任务结束（成功或逃脱）后护卫切回普通作战。
func _end_escort() -> void:
	var unit: Chapter4Unit = _unit.get_ref() as Chapter4Unit if _unit != null else null
	if unit != null and is_instance_valid(unit) and _is_convoy():
		unit.end_mission_escort(_escort_route, _escort_order)

## 第四层：插曲所在波被夺门/全占领取消且未出生 → 取消，不另刷、不补到后续波。
func on_wave_left(index: int) -> void:
	if active() and gate_battle and index == int(row.get("wave", -1)) and spawned_count == 0:
		cancel("wave_suppressed")

## 战场完成：仍未出生或未达成的插曲取消；已达成的保留奖励。
func on_battle_finished(reason: String) -> void:
	if active() and spawned_count == 0:
		cancel("finished_before_spawn_" + reason)

# ============================ 共同生命周期 ============================

## 登记一名指定目标：死亡/离树回调与可选头顶标记；首个目标出生时进入进行中。
func _register(enemy: Enemy, marker_kind: String, height: float) -> void:
	targets.append(enemy)
	spawned_count += 1
	BattleInterlude.set_state(plan, "active")
	enemy.tree_exited.connect(_on_target_exited.bind(enemy))
	if marker_kind.is_empty():
		return
	var marker: Node2D = MARKER.new() as Node2D
	marker.name = "InterludeMarker"
	marker.set("kind", marker_kind)
	marker.set("height", height)
	if marker_kind == "transport":
		marker.set("evac", _evac_point if not gate_battle else _convoy_evac())
	enemy.add_child(marker)
	_markers.append(marker)

## 击杀总线（与收刀/血盾等效果同一入口，任何正常伤害致死都会到这里）。
func on_enemy_killed(enemy: Node, _killer: Node) -> void:
	if enemy is Enemy and targets.has(enemy as Enemy):
		_on_target_dead(enemy as Enemy)

## 目标离树：已死亡（含延迟回调尚未到达）计为击败，撤离已登记；其余可能是运行中被单独清除（F1跳波），
## 也可能是整个房间正在卸载（同局重载/开发重试），先延迟到帧末再判定。
func _on_target_exited(enemy: Enemy) -> void:
	var id: int = enemy.get_instance_id()
	if _killed.has(id) or _escaped.has(id):
		return
	if enemy.is_dead:
		_on_target_dead(enemy)
	else:
		_confirm_removed.call_deferred()

## 帧末确认：房间卸载时本节点随之释放（延迟调用不会执行）或已离树，计划保持进行中以便重进同房继续；
## 房间仍在运行时才是目标被单独清除，取消且不发奖。
func _confirm_removed() -> void:
	if not is_inside_tree() or is_queued_for_deletion() or not is_instance_valid(room) or not room.is_inside_tree() or room.is_queued_for_deletion():
		return
	cancel("target_removed")

## 正常击败一次计数；全部指定目标击败即成功。重复回调不重复计数或发奖。
func _on_target_dead(enemy: Enemy) -> void:
	var id: int = enemy.get_instance_id()
	if _killed.has(id) or _escaped.has(id):
		return
	_killed[id] = true
	killed_count += 1
	_last_death = enemy.global_position
	if killed_count >= expected_targets and spawned_count >= expected_targets:
		_succeed()

## 成功：补给在最后目标处掉落一次；源石锭并入清场搜刮（已有清单则立即并入）。
func _succeed() -> void:
	if not BattleInterlude.set_state(plan, "success"):
		return
	outcome_reason = "defeated"
	_carrier = null
	_end_escort()
	if not bool(plan.get("supply_issued", false)):
		plan["supply_issued"] = true
		_spawn_supply.call_deferred(_last_death)
	BattleInterlude.append_loot(room_key)

## 用现有 Pickup 实体掉落本层合法补给（计划时一次抽定），不经敌人掉率、赏金或双份判定。
func _spawn_supply(point: Vector2) -> void:
	var path: String = str(plan.get("supply", ""))
	if path.is_empty() or not ResourceLoader.exists(path) or not is_instance_valid(room) or not room.is_inside_tree():
		return
	var pickup: Node2D = PICKUP_SCENE.instantiate() as Node2D
	pickup.set("config", load(path))
	room.add_child(pickup)
	pickup.global_position = point
	supply_point = point
	supply_pickup = weakref(pickup)

## 插曲实际出生时的短提示，不提前泄露地图或抽签。
func _show_hint() -> void:
	if _hint_shown or hint_text.is_empty() or not is_instance_valid(room):
		return
	_hint_shown = true
	var ui: Node = room.get_node_or_null("UI")
	if ui != null and ui.has_method(&"show_pickup_notice"):
		ui.call(&"show_pickup_notice", hint_text)
