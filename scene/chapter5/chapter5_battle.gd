## ===== 第五层战场调度适配器：在第四层门战之上分离驻军、活动批次、堡垒卫队与持久残骸 =====
## 第四层规则保持：10/15人占门、4秒夺回、一批清完约1秒、反扑优先、全占门取消后清场胜利。
## 第五层新增（只在本脚本生效）：
##   - 开场驻军：固定模板/roster/种子，守各自阵地，不属于第1波，计入最终清敌；
##   - 活动批次：只按本批成员生命判断结束，驻军、卫队、持久残骸都不锁下一批；
##   - 堡垒有限卫队：开战12秒申请一批（批次由堡垒配置决定），需预算与门口净空；
##   - 敌援：每门首次被占(capture:Blue<n>)、每堡首次被毁(fortress:F<n>)各一份，入队即消耗资格；
##   - 同帧顺序：收集去重 -> 结算门权/堡垒死亡 -> 判定全占门 -> 取消或入队 -> 按批次与预算派遣；
##   - 我方：没有开场编队，只有友门按难度间隔的自然援军（与第四层同一套抽取，默认三名小兵），编队/演员双上限整队暂缓。
##   - 开场不零帧出兵：开战后敌方驻军、首波、堡垒开火与博士部署等 opening_hostile_delay 秒，
##     友门首批自然援军等 opening_support_delay 秒（战斗钟，剧情冻结与暂停时不走）。
##   - 博士接口（关底与教学接管共用）：可选挂一个 DoctorController，随战斗帧推进；博士编队按命令行动、
##     计入敌方双预算与最终清敌，但不加入活动批次、不锁固定波；结束时博士停止部署。
##   - 干员Boss空降（Chapter5BossDrops）：波次里的干员Boss集团不走蓝门，出波时跳过，
##     改按第3波／第2扇蓝门失守（高难第二个为第5波／第4扇）从天而降；未落地前不判清敌胜利。
extends Chapter4Battle
class_name Chapter5Battle

signal hostile_event(key: String, action: String) ## 敌援事件审计：queued / cancelled / dispatched / blocked。

const BOSS_AURAS: Script = preload("res://scene/chapter5/chapter5_boss_auras.gd") ## 同房存活Boss提供动态倍率。
const HOLD_RADIUS: float = 128.0 ## 驻军与卫队只清理守点附近的我方，不全图追击。
const SUPPORT_REACH: float = 260.0 ## 博士后排编队在自身这么远内找火力目标。
const SUPPORT_STANDOFF: float = 120.0 ## 博士后排编队与目标保持的距离：远程成员够得着，近战够不着。

var budget: Dictionary = {} ## 本房难度的编队/演员上限与我方节奏。
var battle_time: float = 0.0 ## 开战后的战斗秒数（暂停随场景树冻结）。
var fortresses: Array[Chapter5Fortress] = [] ## 场景内固定堡垒 F0、F1…
var response_queue: Array[Dictionary] = [] ## 待落地敌援（整批派遣）。
var event_log: Array[Dictionary] = [] ## 敌援事件流水（测试与审计）。
var source_actors: Dictionary = {} ## 来源标签 -> 累计落地演员数。
var support_rng: RandomNumberGenerator = RandomNumberGenerator.new() ## 我方援军独立随机源，不扰动敌方编队。
var support_spawn_rng: RandomNumberGenerator = RandomNumberGenerator.new() ## 仅我方出场种子，不消耗系列抽签或敌方随机流。
var full_capture_hold: bool = false ## 全蓝门占领：暂停一切未来出兵，清场后胜利。
var _active_batch: Array[Chapter4Unit] = [] ## 当前活动波/反扑的编队（互斥，只看本批成员）。
var _consumed_events: Dictionary = {} ## 已消耗的事件键，夺回再占不重复。
var _frame_events: Array[Dictionary] = [] ## 本帧收集、统一结算的门权/堡垒事件。
var _event_serial: int = 0 ## 触发顺序。
var _sortie_last: Dictionary = {} ## 堡垒ID -> 上次释放的敌方调度时刻。
var _hostile_spawn_time: float = 0.0 ## 只推进敌方出兵等待；不影响战斗钟、门权、我方与技能。
var _texas_response_used: bool = false ## 每活动批最多提前一份已触发反扑，不跨预定波。
var _texas_response_left: float = 1.0 ## 基准敌援等待，只有德克萨斯存活时按敌方节奏推进。
var _floor5_started: bool = false ## 驻军/堡垒激活只执行一次。
var _opening_hostiles_done: bool = false ## 开场敌方（驻军、堡垒、博士）已入场。
var doctor: DoctorController = null ## 可选博士指挥（关底或接管插曲）；为空时本战场行为与原第五层一致。
var doctor_duration: float = 0.0 ## 博士指挥时长；0 表示持续到战斗结束（关底）。
var opening_hostile_delay: float = 2.0 ## 开战到敌方驻军/首波/堡垒/博士入场的等待（秒）；工具战场的调度测试置0。
var opening_support_delay: float = 5.0 ## 开战到友门首批援军入场的等待（秒）。
var boss_drops: Chapter5BossDrops = Chapter5BossDrops.new() ## 难图／高难干员Boss集团的空降调度。

## 第五层独立规则资源；第四层默认值不被改写。
func _init() -> void:
	rules = load("res://resources/config/chapter5_battle_rules.tres") as Chapter4BattleRules

## 复用第四层门与波次配置，再接入第五层预算、堡垒与援军节奏。
func configure(room: Node2D, door_list: Array[Chapter4Door], tier: String, seed_value: int, room_id: String = "") -> void:
	super.configure(room, door_list, tier, seed_value, room_id)
	var encounter: Chapter5EncounterConfig = room.get("encounter") as Chapter5EncounterConfig
	if encounter != null and not encounter.tier.is_empty():
		room_tier = encounter.tier
	budget = rules.call(&"budget", room_tier) as Dictionary
	support_rng.seed = seed_value + 75075
	support_spawn_rng.seed = seed_value + 175075
	for door: Chapter4Door in doors:
		door.support_interval = float(budget["support_interval"])
		door.support_left = minf(door.support_left, door.support_interval)
	fortresses.clear()
	for child: Node in room.get_children():
		if child is Chapter5Fortress:
			var fortress: Chapter5Fortress = child as Chapter5Fortress
			fortresses.append(fortress)
			fortress.fortress_destroyed.connect(_on_fortress_destroyed)
	boss_drops.setup(self, room_waves)

## 开战：第1波装载并开始开场计时；驻军、堡垒与博士按开场等待入场，我方只等友门援军计时。
func _start_next_wave() -> void:
	if completed or _current_wave_index >= 0:
		return
	super._start_next_wave()
	_begin_floor5()

## 开场计时只建立一次：首波不早于敌方开场等待，友门首批援军不早于我方开场等待。
func _begin_floor5() -> void:
	if _floor5_started:
		return
	_floor5_started = true
	_gap_left = maxf(_gap_left, opening_hostile_delay)
	for door: Chapter4Door in doors:
		door.support_left = maxf(door.support_left, opening_support_delay)
	_advance_opening()

## 开场到点入场：驻军、堡垒与博士只执行一次；我方首批援军由友门计时生成。
func _advance_opening() -> void:
	if not _floor5_started:
		return
	if not _opening_hostiles_done and battle_time >= opening_hostile_delay:
		_opening_hostiles_done = true
		_deploy_opening_hostiles()

## 驻军生成、堡垒开始计时开火与申请卫队、博士开始指挥。
func _deploy_opening_hostiles() -> void:
	var encounter: Chapter5EncounterConfig = _room.get("encounter") as Chapter5EncounterConfig
	if encounter != null:
		for garrison: Dictionary in encounter.garrisons:
			var hold: Vector2 = Vector2(float(garrison["hold"][0]), float(garrison["hold"][1]))
			var unit: Chapter4Unit = _spawn_unit(str(garrison["template"]), "enemy", hold, "", "", garrison["roster"] as Array, int(garrison["seed"]))
			_tag(unit, "garrison")
			unit.set_meta(&"chapter5_hold", hold)
			unit.set_meta(&"chapter5_garrison_id", str(garrison.get("id", "")))
			var gate: String = str(garrison.get("gate", ""))
			if not gate.is_empty():
				unit.set_meta(&"chapter5_gate", gate)
				unit.response_gate_id = gate ## 只允许夺回自己守的门。
	for fortress: Chapter5Fortress in fortresses:
		if is_instance_valid(fortress) and not fortress.is_dead:
			fortress.activate()
	if doctor != null:
		doctor.begin(doctor_duration)

## 每帧：援军 -> 门权接触 -> 事件结算 -> 堡垒卫队 -> 互斥批次派遣。
func step(delta: float) -> void:
	if completed:
		return
	battle_time += delta
	_advance_opening()
	if completed:
		return
	var hostile_delta: float = delta / maxf(0.01, float(BOSS_AURAS.call("spawn_interval_scale", _room)))
	_hostile_spawn_time += hostile_delta
	_prune_units()
	_prune_batch()
	for unit: Chapter4Unit in units:
		unit.goal_position = _route_goal(unit)
	_process_support_reinforcements(delta)
	_refresh_capture_requirements()
	_process_contacts(delta)
	_resolve_frame_events()
	if completed:
		return
	boss_drops.step(delta)
	_process_fortress_sorties()
	_schedule_hostile_batch(hostile_delta)
	if doctor != null and not completed:
		doctor.step(delta)
	objective_changed.emit()

## 驻军与堡垒卫队守本阵地：只清理守点附近我方；所守门失守时去夺回；其余沿第四层学说。
func _goal_for(unit: Chapter4Unit) -> Vector2:
	if unit.team == "enemy" and unit.has_meta(&"doctor_order"):
		return _doctor_goal(unit)
	if not unit.has_meta(&"chapter5_hold") or unit.team != "enemy":
		return super._goal_for(unit)
	var friendlies: Array[Node2D] = _hold_friendlies()
	var gate_id: String = str(unit.get_meta(&"chapter5_gate", ""))
	for door: Chapter4Door in doors:
		if door.gate_id == gate_id and door.initial_blue and door.captured:
			return Chapter4Tactics.lost_gate_goal(unit, door, Chapter4Tactics.nearest_friendly(door.global_position, friendlies, Chapter4Tactics.GUARD_RADIUS))
	var hold: Vector2 = unit.get_meta(&"chapter5_hold") as Vector2
	var target: Node2D = Chapter4Tactics.nearest_friendly(hold, friendlies, HOLD_RADIUS)
	unit.tactical_mode = "hold_key"
	unit.objective_position = hold
	unit.priority_target = weakref(target) if target != null else null
	return target.global_position if target != null else hold

var _friendlies_frame: int = -1 ## 守点我方名单所在处理帧。
var _friendlies_cache: Array[Node2D] = [] ## 本帧玩家与我方支援（所有驻军编队共用，不再每队重取）。

## 本帧我方名单；同帧有人入组/离组时重取。
func _hold_friendlies() -> Array[Node2D]:
	var frame: int = Engine.get_process_frames()
	var count: int = get_tree().get_node_count_in_group(&"player") + get_tree().get_node_count_in_group(&"chapter4_support")
	if frame != _friendlies_frame or count != _friendlies_cache.size():
		_friendlies_frame = frame
		_friendlies_cache = []
		for actor: Node in get_tree().get_nodes_in_group(&"player") + get_tree().get_nodes_in_group(&"chapter4_support"):
			if actor is Node2D:
				_friendlies_cache.append(actor as Node2D)
	return _friendlies_cache

## 门权变化只登记事件；派遣与取消在同帧统一结算。博士（若有）同时结算伤害/情报/夺回回费。
func _on_ownership_changed(door: Chapter4Door, captured: bool) -> void:
	if completed:
		return
	_refresh_capture_requirements()
	door.pending_units.clear() ## 失守门本波未出配置暂停；夺回从下一预定波恢复。
	if captured:
		occupation_events += 1
		if door.initial_blue:
			boss_drops.note_gate_lost(door.gate_id)
		_frame_events.append({"key": "capture:" + door.gate_id, "kind": "capture", "gate": door.gate_id, "serial": _event_serial})
		_event_serial += 1
	if doctor != null and door.initial_blue:
		doctor.on_gate_changed(door.gate_id, captured)
	objective_changed.emit()

## 堡垒首次正常被毁：登记一次摧毁事件（死亡动画与残骸清理不会再触发）。
func _on_fortress_destroyed(fortress: Chapter5Fortress) -> void:
	if completed:
		return
	_frame_events.append({"key": "fortress:" + fortress.fortress_id, "kind": "fortress", "trigger": fortress.fortress_config.fortress_kind,
		"point": [fortress.global_position.x, fortress.global_position.y], "serial": _event_serial})
	_event_serial += 1

## 同帧结算：全占门优先取消本帧及历史未落地敌援与卫队；否则按触发顺序/稳定ID入队。
func _resolve_frame_events() -> void:
	var all_captured: bool = blue_count() > 0 and captured_count() == blue_count()
	if all_captured and not full_capture_hold:
		full_capture_hold = true
		for entry: Dictionary in response_queue:
			_log(str(entry["key"]), "cancelled")
		response_queue.clear()
		for fortress: Chapter5Fortress in fortresses:
			if is_instance_valid(fortress):
				fortress.cancel_sorties()
		for door: Chapter4Door in doors:
			door.pending_units.clear()
		if not _batch_in_flight and _current_wave_index < room_waves.size():
			_wave_cancelled = true ## 尚未派出的本波作废；已落地的批次不删除。
	elif not all_captured and full_capture_hold:
		full_capture_hold = false ## 敌军夺回：继续未来合法波，不重放已取消事件。
	if _frame_events.is_empty():
		return
	_frame_events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["serial"]) < int(b["serial"]) or (int(a["serial"]) == int(b["serial"]) and str(a["key"]) < str(b["key"])))
	for event: Dictionary in _frame_events:
		var key: String = str(event["key"])
		if _consumed_events.has(key):
			continue
		_consumed_events[key] = true
		if all_captured:
			_log(key, "cancelled")
			continue
		var trigger: String = str(event.get("trigger", ""))
		var target_gate: String = ""
		var target_point: Vector2 = Vector2.ZERO
		if str(event["kind"]) == "capture":
			target_gate = str(event["gate"])
			for door: Chapter4Door in doors:
				if door.gate_id == target_gate:
					trigger = str(door.get_meta(&"response_role", "front"))
					target_point = door.global_position
		else:
			target_point = Vector2(float(event["point"][0]), float(event["point"][1]))
		var templates: Array = rules.call(&"response_templates", trigger, room_tier) as Array
		if templates.is_empty():
			_log(key, "empty")
			continue
		response_queue.append({"key": key, "trigger": trigger, "templates": templates, "target_gate": target_gate,
			"target_point": [target_point.x, target_point.y], "origin": "enemy_gate_response" if target_gate != "" else "enemy_fortress_response"})
		_log(key, "queued")
	_frame_events.clear()

## 互斥活动批次：只看本批成员；持久残骸与驻军/卫队不阻塞，短暂坠毁阶段仍等待。
func _schedule_hostile_batch(delta: float) -> void:
	if not get_tree().get_nodes_in_group(&"chapter4_vehicle_wreck").is_empty():
		return
	if full_capture_hold:
		if hostile_target_count() == 0:
			finish("occupation")
		return
	if _batch_alive():
		_process_texas_response(delta)
		return
	if _batch_in_flight:
		_batch_in_flight = false
		if _batch_kind == "wave":
			_advance_planned_wave()
		_batch_kind = ""
		_gap_left = rules.batch_gap_seconds
		return
	if _wave_cancelled:
		_advance_planned_wave()
		_gap_left = rules.batch_gap_seconds
	if response_queue.is_empty() and _current_wave_index >= room_waves.size():
		if hostile_target_count() == 0 and not boss_drops.pending():
			finish("clear")
		return
	_gap_left -= delta
	if _gap_left > 0.0:
		return
	if not response_queue.is_empty() and _dispatch_response():
		return
	if _current_wave_index < room_waves.size():
		_deploy_wave()

## 第五层插曲：冻结前除模板外再核对该槽的精确固定 roster 与第五层目录一致；不符取消、不改波。
## 通过后沿用第四层入口只改本房 room_waves 深拷贝（模板与 roster 同步，seed 不变）。
func apply_interlude(task: Node) -> bool:
	if task != null and _current_wave_index < 0:
		var slot: Dictionary = task.call("chapter4_slot") as Dictionary
		if not slot.is_empty() and int(slot["wave"]) >= 0 and int(slot["wave"]) < room_waves.size():
			var rosters: Array = ((room_waves[int(slot["wave"])] as Dictionary).get("rosters", {}) as Dictionary).get(str(slot["gate"]), []) as Array
			var index: int = int(slot["slot"])
			var expected: Array[String] = Chapter5UnitCatalog.roster(str(slot["replaces"]), 0)
			if index < rosters.size() and Array(rosters[index] as Array) != Array(expected):
				interlude = task
				interlude_override = {}
				task.call("cancel", "base_mismatch")
				return false
	return super.apply_interlude(task)

## 当前预定波整批出生；占领门本波休止；预算不足整批暂缓，不截断 roster；干员Boss集团槽留给空降。
func _deploy_wave() -> void:
	var wave: Dictionary = room_waves[_current_wave_index]
	var deployment: Array[Dictionary] = []
	var actors: int = 0
	for door: Chapter4Door in active_blue_doors():
		var rosters: Array = (wave.get("rosters", {}) as Dictionary).get(door.gate_id, []) as Array
		var seeds: Array = (wave.get("seeds", {}) as Dictionary).get(door.gate_id, []) as Array
		for index: int in range(door.pending_units.size()):
			var template_id: String = door.pending_units[index]
			if boss_drops.owns(template_id):
				continue
			var roster: Array = rosters[index] if index < rosters.size() else Chapter5UnitCatalog.roster(template_id, 0)
			deployment.append({"template": template_id, "door": door, "roster": roster, "slot": index, "seed": int(seeds[index]) if index < seeds.size() else (str(_room.get("room_id")) + door.gate_id + str(_current_wave_index) + str(index)).hash()})
			actors += roster.size()
	if deployment.is_empty():
		_advance_planned_wave()
		_gap_left = rules.batch_gap_seconds
		return
	if not _hostile_budget_fits(deployment.size(), actors):
		return
	_active_batch.clear()
	for entry: Dictionary in deployment:
		var door: Chapter4Door = entry["door"]
		_crisis_exempt_next = not interlude_override.is_empty() and int(interlude_override["wave"]) == _current_wave_index and str(interlude_override["gate"]) == door.gate_id and int(interlude_override["slot"]) == int(entry["slot"])
		var unit: Chapter4Unit = _spawn_unit(str(entry["template"]), "enemy", door.global_position + door.spawn_offset, door.gate_id, "", entry["roster"], int(entry["seed"]))
		_tag(unit, "wave")
		_active_batch.append(unit)
		door.pending_units.clear()
		if interlude != null and is_instance_valid(interlude) and not interlude_override.is_empty() and int(interlude_override["wave"]) == _current_wave_index and str(interlude_override["gate"]) == door.gate_id and int(interlude_override["slot"]) == int(entry["slot"]):
			unit.set_meta(&"chapter5_interlude", str(interlude_override["template"]))
			interlude.call("on_chapter4_unit", unit)
	_batch_kind = "wave"
	_batch_in_flight = true
	_texas_response_used = false
	_texas_response_left = rules.enemy_interval

## 一份敌援整批落地：从仍属敌方、到目标有合法地面路的最近蓝门入场；无入口则保留队列。
func _dispatch_response() -> bool:
	var entry: Dictionary = response_queue[0]
	var rosters: Array = []
	var actors: int = 0
	for template_id: Variant in entry["templates"]:
		var roster: Array = Chapter5UnitCatalog.roster(str(template_id), 0)
		rosters.append(roster)
		actors += roster.size()
	if not _hostile_budget_fits(rosters.size(), actors):
		return false
	var target_point: Vector2 = Vector2(float(entry["target_point"][0]), float(entry["target_point"][1]))
	var entrance: Chapter4Door = _response_entrance(target_point)
	if entrance == null:
		if not bool(entry.get("blocked", false)):
			entry["blocked"] = true
			_log(str(entry["key"]), "blocked")
		return false
	response_queue.pop_front()
	_active_batch.clear()
	for index: int in range(rosters.size()):
		var point: Vector2 = entrance.global_position + entrance.spawn_offset + Vector2(float(index) * 10.0 - 5.0, 0.0)
		var unit: Chapter4Unit = _spawn_unit(str(entry["templates"][index]), "enemy", point, "", str(entry["target_gate"]), rosters[index], (str(entry["key"]) + str(index)).hash())
		if str(entry["target_gate"]).is_empty():
			## 堡垒被毁：先到原堡垒附近清敌，之后转保最近敌门。
			unit.set_tactical_route(PackedVector2Array([target_point]), "protect_blue", "")
		_tag(unit, str(entry["origin"]))
		unit.set_meta(&"chapter5_event", str(entry["key"]))
		_active_batch.append(unit)
	_batch_kind = "response"
	_batch_in_flight = true
	_texas_response_used = false
	_texas_response_left = rules.enemy_interval
	_log(str(entry["key"]), "dispatched")
	return true

## 德克萨斯只允许本活动批提前一份真实事件反扑；整批并入原批，未来波仍等全灭。
## delta 已按出兵间隔换算；死亡/离房立即停止且重置等待，不补欠账、不制造新敌援。
func _process_texas_response(delta: float) -> void:
	if _texas_response_used:
		return
	if not bool(BOSS_AURAS.call("active", _room, "enemy_texas")):
		_texas_response_left = rules.enemy_interval
		return
	if response_queue.is_empty():
		return
	_texas_response_left -= delta
	if _texas_response_left > 0.0:
		return
	var original: Array[Chapter4Unit] = _active_batch.duplicate()
	var kind: String = _batch_kind
	if not _dispatch_response():
		return
	for unit: Chapter4Unit in original:
		if is_instance_valid(unit) and not _active_batch.has(unit):
			_active_batch.append(unit)
	_batch_kind = kind
	_texas_response_used = true

## 到目标地面路线最短的敌方蓝门；残骸堵死的入口跳过（不穿墙、不从玩家身后空降）。
func _response_entrance(target: Vector2) -> Chapter4Door:
	var routes: RefCounted = Enemy.GROUND_ROUTES.for_room(_room)
	var best: Chapter4Door = null
	var best_length: float = INF
	for door: Chapter4Door in active_blue_doors():
		var start: Vector2 = door.global_position + door.spawn_offset
		var length: float = start.distance_to(target)
		if routes != null:
			var path: PackedVector2Array = routes.call("find_path", start, target) as PackedVector2Array
			if path.is_empty():
				continue
			length = 0.0
			for index: int in range(1, path.size()):
				length += path[index - 1].distance_to(path[index])
		if length < best_length or (is_equal_approx(length, best_length) and best != null and door.gate_id < best.gate_id):
			best_length = length
			best = door
	return best

## 堡垒有限卫队：到点申请、预算/净空/最短间隔满足才放，批数由配置决定；不加入活动批次。
func _process_fortress_sorties() -> void:
	if full_capture_hold:
		return
	for fortress: Chapter5Fortress in fortresses:
		if not is_instance_valid(fortress) or not fortress.can_sortie():
			continue
		var due: int = 0
		for time: float in fortress.fortress_config.sortie_times:
			if _hostile_spawn_time >= time:
				due += 1
		if due <= fortress.sorties_released:
			continue
		if _hostile_spawn_time - float(_sortie_last.get(fortress.fortress_id, -INF)) < fortress.fortress_config.sortie_min_gap:
			continue
		var roster: Array = fortress.fortress_config.sortie_roster.duplicate()
		if not _hostile_budget_fits(1, roster.size()) or not _door_clear(fortress.door_point()):
			continue
		var unit: Chapter4Unit = _spawn_unit(fortress.fortress_config.sortie_template, "enemy", fortress.door_point(), "", "", roster, (fortress.fortress_id + str(fortress.sorties_released)).hash())
		var hold: Vector2 = fortress.door_point() + fortress.facing * 40.0 ## 默认离开接兵区到门前守点，不堵后续出口。
		var checkpoints: Node = _room.get_node_or_null("Checkpoints")
		if checkpoints != null and not fortress.guard_point.is_empty() and checkpoints.has_node(fortress.guard_point):
			hold = (checkpoints.get_node(fortress.guard_point) as Node2D).global_position
		unit.set_meta(&"chapter5_hold", hold)
		unit.set_meta(&"chapter5_fortress", fortress.fortress_id)
		_tag(unit, "fortress_sortie")
		fortress.open_door()
		_sortie_last[fortress.fortress_id] = _hostile_spawn_time

## 出兵门前接兵区没有身体占位（任何阵营）。
func _door_clear(point: Vector2) -> bool:
	for group: StringName in [&"player", &"enemy", &"chapter4_support"]:
		for node: Node in get_tree().get_nodes_in_group(group):
			if node is Node2D and not node is Chapter5Fortress and (node as Node2D).global_position.distance_to(point) < 12.0 and node.get("is_dead") != true:
				return false
	return true

## 敌方编队与演员双上限（活驻军、波次、卫队、已落地反扑都算；堡垒另计）。
func _hostile_budget_fits(formations: int, actors: int) -> bool:
	var limits: Dictionary = rules.call("scaled_hostile_budget", budget, float(BOSS_AURAS.call("population_scale", _room))) as Dictionary
	return hostile_formations() + formations <= int(limits["hostile_formations"]) and hostile_actors() + actors <= int(limits["hostile_actors"])

## 存活敌方编队数。
func hostile_formations() -> int:
	return _team_count("enemy")

## 存活敌方演员数。
func hostile_actors() -> int:
	var count: int = 0
	for unit: Chapter4Unit in units:
		if is_instance_valid(unit) and unit.team == "enemy":
			count += unit.alive_members().size()
	return count

## 我方存活演员数。
func support_actors() -> int:
	var count: int = 0
	for unit: Chapter4Unit in units:
		if is_instance_valid(unit) and unit.team == "support":
			count += unit.alive_members().size()
	return count

## 全场敌方战斗目标：所有存活编队 + 存活堡垒（清场判断不能漏掉驻军与堡垒）。
func hostile_target_count() -> int:
	var count: int = hostile_formations()
	for fortress: Chapter5Fortress in fortresses:
		if is_instance_valid(fortress) and not fortress.is_dead:
			count += 1
	return count

## 活动批次仍有存活成员。
func _batch_alive() -> bool:
	for unit: Chapter4Unit in _active_batch:
		if is_instance_valid(unit) and not unit.alive_members().is_empty():
			return true
	return false

## 清理已全灭/释放的批次登记。
func _prune_batch() -> void:
	for index: int in range(_active_batch.size() - 1, -1, -1):
		if not is_instance_valid(_active_batch[index]) or _active_batch[index].alive_members().is_empty():
			_active_batch.remove_at(index)

## 来源标签与累计落地人数。
func _tag(unit: Chapter4Unit, source: String) -> void:
	unit.set_meta(&"chapter5_source", source)
	source_actors[source] = int(source_actors.get(source, 0)) + unit._roster.size()

## 事件流水。
func _log(key: String, action: String) -> void:
	event_log.append({"key": key, "action": action, "time": battle_time})
	hostile_event.emit(key, action)

## 我方自然援军：每扇友方门独立倒计时、共用编队/演员上限；C044 只缩自然间隔。
func _process_support_reinforcements(delta: float) -> void:
	var gs: Node = ReinforcementCatalog.state()
	var reduction: float = float(gs.call("collectible_stat", "support_interval_reduction")) if gs != null else 0.0
	var interval: float = maxf(0.1, float(budget.get("support_interval", rules.support_interval)) - reduction)
	for door: Chapter4Door in doors:
		if not is_equal_approx(door.support_interval, interval):
			door.support_left = minf(door.support_left, interval)
			door.support_interval = interval
		if not door.initial_blue or door.captured:
			if _team_count("support") < int(budget.get("support_formations", 12)) and _support_queue.is_empty() and door.support_due(delta):
				_queue_support_round(door.global_position + door.spawn_offset, true)
	_flush_support_queue()

## 一轮援军：与第四层同一套抽取（系列、扩编与感召照效果藏品，未触发时默认三名小兵，独立随机源）；结果在请求时冻结。
## natural=true 才掷 C051，且只复制本轮已冻结的单队。
func _queue_support_round(point: Vector2, natural: bool = false) -> void:
	var squads: Array[Dictionary] = ReinforcementCatalog.roll_round(support_rng)
	if not natural:
		ReinforcementCatalog.enhance_beacon_round(squads)
	var source: String = "natural_gate" if natural else "beacon"
	for squad: Dictionary in squads:
		_support_queue.append({"template": str(squad["template"]), "roster": (squad["roster"] as Array).duplicate(true), "point": point, "source": source, "seed": support_spawn_rng.randi()})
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
	var copied: Dictionary = squads[clampi(index, 0, squads.size() - 1)]
	_support_queue.append({"template": str(copied["template"]), "roster": (copied["roster"] as Array).duplicate(true), "point": point, "source": "natural_gate_c051", "seed": support_spawn_rng.randi()})
	support_duplicates += 1

## 按编队与演员双上限整队落地；种子在入队时冻结，释放不消耗敌方或我方抽签随机流。
func _flush_support_queue() -> void:
	while not _support_queue.is_empty():
		var next: Dictionary = _support_queue[0]
		var roster: Array = next["roster"] as Array
		if _team_count("support") + 1 > int(budget.get("support_formations", 12)) or support_actors() + roster.size() > int(budget.get("support_actors", 36)):
			return
		_support_queue.pop_front()
		var unit: Chapter4Unit = _spawn_unit(str(next["template"]), "support", next["point"], "", "", roster, int(next["seed"]))
		_tag(unit, str(next.get("source", "natural_gate")))

## F1 只跳本活动批次及其短暂坠毁；不清后方驻军、堡垒与持久残骸，也不结算击杀或事件。
func force_complete_current_wave() -> void:
	if completed:
		return
	if _current_wave_index < 0:
		_start_next_wave()
	for unit: Chapter4Unit in _active_batch:
		if is_instance_valid(unit):
			units.erase(unit)
			unit.queue_free()
	_active_batch.clear()
	for wreck: Node in get_tree().get_nodes_in_group(&"chapter4_vehicle_wreck"):
		wreck.set("persistent_kind", "") ## 开发跳过不留下持久残骸。
		wreck.remove_from_group(&"chapter4_vehicle_wreck")
		wreck.queue_free()
	var skipped_response: bool = _batch_in_flight and _batch_kind == "response"
	_batch_in_flight = false
	_batch_kind = ""
	if not skipped_response and _current_wave_index < room_waves.size():
		for door: Chapter4Door in doors:
			door.pending_units.clear()
		_advance_planned_wave()
	_wave_cancelled = false
	_gap_left = rules.batch_gap_seconds
	objective_changed.emit()

## 明确的“清整房”开发动作：清掉驻军、堡垒、卫队、残骸与队列，不结算正常击杀。
func debug_clear_room() -> void:
	if completed:
		return
	for unit: Chapter4Unit in units.duplicate():
		if is_instance_valid(unit) and unit.team == "enemy":
			units.erase(unit)
			unit.queue_free()
	_active_batch.clear()
	for fortress: Chapter5Fortress in fortresses:
		if is_instance_valid(fortress):
			fortress.fortress_destroyed.disconnect(_on_fortress_destroyed)
			fortress.queue_free()
	fortresses.clear()
	for group: StringName in [&"chapter4_vehicle_wreck", &"chapter5_wreck"]:
		for node: Node in get_tree().get_nodes_in_group(group):
			if node.has_method(&"clear"):
				node.call(&"clear")
			else:
				node.set("persistent_kind", "")
				node.queue_free()
	response_queue.clear()
	_frame_events.clear()
	boss_drops.stop()
	finish("debug")

## 结束时停止所有未释放卫队与在途Boss空降；博士停止部署并撤销未提交事务。
func finish(reason: String) -> void:
	if completed:
		return
	boss_drops.stop()
	if doctor != null:
		doctor.stop(reason)
	for fortress: Chapter5Fortress in fortresses:
		if is_instance_valid(fortress):
			fortress.cancel_sorties()
	super.finish(reason)


## ===== 博士接口 =====

## 挂上博士指挥（开战前）；run_mode 为 boss 或 takeover，duration 为 0 表示持续到战斗结束。
func attach_doctor(run_mode: String, duration: float = 0.0) -> DoctorController:
	if doctor != null or _room == null:
		return doctor
	var controller: DoctorController = DoctorController.new()
	controller.name = "DoctorController"
	add_child(controller)
	if not controller.setup(self, _room, doors, _rng.seed, run_mode):
		controller.queue_free()
		return null
	doctor = controller
	doctor_duration = duration
	return doctor

## 博士编队按命令行动：夺回指定门、守点、进攻、猎杀队员或后排火力支援；击溃后的残兵回归普通学说。
func _doctor_goal(unit: Chapter4Unit) -> Vector2:
	var order: Dictionary = unit.get_meta(&"doctor_order") as Dictionary
	var point: Vector2 = order.get("point", unit.center()) as Vector2
	var gate_id: String = str(order.get("gate", ""))
	var friendlies: Array[Node2D] = _hold_friendlies()
	if str(order.get("mode", "")) == "support":
		## 火力支援：只向射程边缘推进，目标已在保持距离内就原地开火，绝不压进阵线；附近无目标时回到阵位。
		var mark: Node2D = Chapter4Tactics.nearest_friendly(unit.center(), friendlies, SUPPORT_REACH)
		unit.tactical_mode = "hold_key"
		unit.objective_position = point
		unit.priority_target = weakref(mark) if mark != null else null
		if mark == null:
			return point
		if unit.center().distance_to(mark.global_position) <= SUPPORT_STANDOFF:
			return unit.anchor_position
		return mark.global_position + mark.global_position.direction_to(unit.center()) * SUPPORT_STANDOFF
	if str(order.get("mode", "")) == "hunt":
		## 猎杀：越过小兵，直扑最近的站立队员（不限半径）；队员全倒时按进攻处理。
		var squad: Array[Node2D] = []
		for actor: Node2D in friendlies:
			if actor.is_in_group(&"player"):
				squad.append(actor)
		var prey: Node2D = Chapter4Tactics.nearest_friendly(unit.center(), squad)
		if prey != null:
			unit.tactical_mode = "hunt"
			unit.objective_position = prey.global_position
			unit.priority_target = weakref(prey)
			return prey.global_position
		order["mode"] = "attack"
	if str(order.get("mode", "")) == "recapture" and not gate_id.is_empty():
		for door: Chapter4Door in doors:
			if door.gate_id == gate_id and door.initial_blue:
				if door.captured:
					unit.response_gate_id = gate_id
					return Chapter4Tactics.lost_gate_goal(unit, door, Chapter4Tactics.nearest_friendly(door.global_position, friendlies, Chapter4Tactics.GUARD_RADIUS))
				order["mode"] = "defend"
				unit.response_gate_id = ""
	## 反向改令（D05）：命令是守点但门已被敌方攻陷时改去夺回，并同步写入独占的夺回权限；
	## 少了这一支，守门编队会在门已易手后继续守着空点，夺回权限也永远不指向这扇门。
	if str(order.get("mode", "")) in ["defend", "hold"] and not gate_id.is_empty():
		for door: Chapter4Door in doors:
			if door.gate_id == gate_id and door.initial_blue and door.captured:
				order["mode"] = "recapture"
				unit.response_gate_id = gate_id
				return Chapter4Tactics.lost_gate_goal(unit, door, Chapter4Tactics.nearest_friendly(door.global_position, friendlies, Chapter4Tactics.GUARD_RADIUS))
	var radius: float = 150.0 if str(order.get("mode", "")) in ["defend", "hold"] else 220.0
	var target: Node2D = Chapter4Tactics.nearest_friendly(point, friendlies, radius)
	if target == null and str(order.get("mode", "")) == "attack":
		target = Chapter4Tactics.nearest_friendly(unit.center(), friendlies, 160.0)
	unit.tactical_mode = "hold_key"
	unit.objective_position = point
	unit.priority_target = weakref(target) if target != null else null
	return target.global_position if target != null else point

## 博士编队是否能整队进入全场敌方预算（编队+演员双上限）。
## extra_* 为本批其它在途事务的演员与编队数：逐单只数已落地单位会让并行两单各自都过。
func doctor_budget_fits(actors: int, extra_actors: int = 0, extra_formations: int = 0) -> bool:
	return not completed and _hostile_budget_fits(1 + extra_formations, actors + extra_actors)

## 生成一支博士编队（敌方阵营、来源 doctor，不加入活动批次，不锁固定波）。
func doctor_spawn(template_id: String, roster: Array, point: Vector2, seed_value: int) -> Chapter4Unit:
	if completed:
		return null
	var unit: Chapter4Unit = _spawn_unit(template_id, "enemy", point, "", "", roster, seed_value)
	_tag(unit, "doctor")
	return unit

## 移除博士编队：不结算击杀、不掉落；仅未提交回滚扣除累计出兵，主动撤回保留历史计数。
func doctor_discard(unit: Chapter4Unit, rollback: bool = true) -> void:
	if unit == null or not is_instance_valid(unit):
		return
	units.erase(unit)
	if rollback:
		source_actors["doctor"] = maxi(0, int(source_actors.get("doctor", 0)) - unit._roster.size())
	for member: Enemy in unit.members:
		if is_instance_valid(member):
			member.is_dead = true
			member.remove_from_group(&"enemy")
	unit.queue_free()

## 干员Boss集团不走路线网络（演员没有普通配置，也不按普通编队行军）。
func _boss_template(template_id: String) -> bool:
	return Chapter5BossCatalog.has_template(template_id) or template_id == MishaSeize.TEMPLATE

## 只有六个完整Boss集团使用真实Boss编队；其余编队沿用第四层工厂。
func _create_unit(template_id: String) -> Chapter4Unit:
	if Chapter5BossCatalog.has_template(template_id):
		return Chapter5BossUnit.new()
	return super._create_unit(template_id)
