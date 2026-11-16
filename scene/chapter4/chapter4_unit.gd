## ===== Chapter-four formation ownership and marching cohesion =====
extends Node2D
class_name Chapter4Unit

signal unit_defeated(unit: Chapter4Unit)
signal mission_escaped(actor: Enemy, reason: String) ## P4运输目标活着抵达撤离点（或路线异常超时）后无掉落退场。
var attack_schedule: Chapter4AttackSchedule = null ## P4交叉火力/威龙错峰；空=原攻击节奏。
var mission_actor: WeakRef = null ## P4军需车队的指定运输车：独立沿路线前往撤离点，不追玩家离线。
var mission_route: PackedVector2Array = PackedVector2Array() ## 运输车依次经过的检查点（全局坐标）。
var mission_index: int = 0 ## 运输路线进度。
var mission_evac: Callable = Callable() ## 返回当前合法撤离点；撤离门失守时由战场改指最近敌方蓝门，INF=暂无。
var mission_params: Dictionary = {} ## 撤离半径、检查点半径、超时与停滞窗口。
var mission_elapsed: float = 0.0 ## 运输任务已进行的战斗时间。
var mission_diagnostic: String = "" ## 路线异常退场的诊断文本。
var _mission_best: float = INF ## 到当前目标点的最近距离。
var _mission_stall: float = 0.0 ## 没有再拉近的累计秒数。
var _escort_base_speeds: Dictionary = {} ## 独立护卫配置恢复原速，不影响共享普通军警资源。
var escort_owner: WeakRef = null ## Boss护卫仅弱引用所属首领，死亡后回归普通战斗。
var template_id: String = "" ## Catalog key.
var team: String = "enemy" ## Enemy or temporary support.
var is_hostile: bool = true ## Fast room counter classification.
var members: Array[Enemy] = [] ## Enemy compatibility includes support actors.
var goal_position: Vector2 = Vector2.ZERO ## Room updates this without actor-specific APIs.
var anchor_position: Vector2 = Vector2.ZERO ## Formation center follows actual body progress.
var category: String = "" ## Squad, phalanx and group orders are independent of formation shape.
var checkpoint_route: PackedVector2Array = PackedVector2Array() ## Ordered key-area world positions.
var checkpoint_index: int = 0 ## Progress never resets on target or door ownership changes.
var post_route_order: String = "protect_blue" ## Configurable chase, hold_key or protect_blue.
var key_position: Vector2 = Vector2(INF, INF) ## Last checkpoint is the group's holding area.
var response_gate_id: String = "" ## Occupation reinforcement retains its assigned lost gate.
var tactical_mode: String = "chase" ## Actual current doctrine, exposed to actors and tests.
var priority_target: WeakRef = null ## Target preference cannot retain freed actors.
var objective_position: Vector2 = Vector2(INF, INF) ## Gate or key area limits opportunistic platform use.
var _roster: Array[String] = [] ## Seeded composition configured before add_child.
var _formation: String = "loose" ## Grid, ring or loose cluster.
var _seed_value: int = 0 ## Stable loose-slot randomization.
var _defeated: bool = false ## Signal is emitted exactly once.
var cover_position: Vector2 = Vector2(INF, INF) ## Ground teammates hold near their occupied platform.
var _routes: RefCounted = null ## Shared room route geometry.
var _anchor_path: PackedVector2Array = PackedVector2Array() ## Cohesive center route.
var _path_left: float = 0.0 ## Center route refresh delay.
var _march_speed: float = 35.0 ## Slowest body defines formation march.
const ESCORT_MIN_SPEED: float = 50.0 ## Boss护卫行军下限，慢速Boss也能被追上。
var network_march: bool = false ## 关底路线网络编队：行军锚按路网图选路，任一成员接敌即停步交战。
var road_axis: Vector2 = Vector2.ZERO ## 路线编队当前行进的道路方向（四向取整），成员槽位据此排成路上纵队。

## Configure before insertion; each batch retains independent composition and ownership.
func setup(id: String, faction: String, rng_seed: int) -> void:
	template_id = id
	team = faction
	is_hostile = faction == "enemy"
	_seed_value = rng_seed
	_roster = Chapter4UnitCatalog.roster(id, rng_seed)
	var definition: Dictionary = Chapter4UnitCatalog.template(id)
	_formation = String(definition.get("formation", "loose"))
	category = String(definition.get("category", ""))

## Build real actors from existing SpriteFrames and editable combat resources.
func _ready() -> void:
	anchor_position = global_position
	if goal_position == Vector2.ZERO:
		goal_position = global_position
	_routes = Enemy.GROUND_ROUTES.for_room(get_parent())
	var offsets: Array[Vector2] = formation_offsets()
	var hair_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	hair_rng.seed = _seed_value + 104729
	_march_speed = INF
	for index: int in range(_roster.size()):
		var data: Chapter4ActorConfig = Chapter4UnitCatalog.actor_config(_roster[index])
		if data == null:
			continue
		var hair_index: int = -1
		if not data.hair_variants.is_empty():
			hair_index = hair_rng.randi_range(0, data.hair_variants.size()-1)
			data = data.duplicate() as Chapter4ActorConfig
			data.enemy_frames = data.hair_variants[hair_index]
		var actor: Chapter4Actor = Chapter4Actor.new()
		actor.set_meta(&"hair_variant_index", hair_index)
		actor.name = "Member_%02d_%s" % [index, _roster[index]]
		actor.position = offsets[index]
		actor.configure(data, team, self, offsets[index])
		actor.actor_defeated.connect(_member_defeated)
		members.append(actor)
		add_child(actor)
		_march_speed = minf(_march_speed, data.move_speed)
	if not is_finite(_march_speed):
		_march_speed = 35.0

## Advance the formation center along real room paths and wait for stragglers.
func _physics_process(delta: float) -> void:
	var living: Array[Enemy] = alive_members()
	if living.is_empty():
		_finish()
		return
	if attack_schedule != null:
		attack_schedule.advance(delta, scheduled_members())
		queue_redraw()
	if mission_actor != null:
		_advance_mission(delta)
	if escort_owner != null:
		var boss: Node2D = escort_boss()
		if boss == null:
			release_boss_escort()
		else:
			_sync_escort_speed(boss)
	advance_checkpoints()
	cover_position = Vector2(INF, INF)
	for member: Enemy in living:
		if member.on_platform:
			cover_position = member.global_position
			break
	var march_goal: Vector2 = checkpoint_route[checkpoint_index] if checkpoints_pending() else (cover_position if cover_position.is_finite() else goal_position)
	var body_center: Vector2 = center()
	var cohesion: float = 64.0 if _formation == "loose" else 42.0
	if anchor_position.distance_to(body_center) > cohesion:
		return
	if network_march and _route_engaged(living):
		return
	_path_left -= delta
	if _path_left <= 0.0:
		_anchor_path = _routes.call("graph_path" if network_march else "find_path", anchor_position, march_goal) if _routes != null else PackedVector2Array([march_goal])
		_path_left = 0.4
	while not _anchor_path.is_empty() and anchor_position.distance_to(_anchor_path[0]) < 3.0:
		_anchor_path.remove_at(0)
	if not _anchor_path.is_empty():
		if network_march:
			var heading: Vector2 = _anchor_path[0] - anchor_position
			road_axis = Vector2(signf(heading.x), 0.0) if absf(heading.x) >= absf(heading.y) else Vector2(0.0, signf(heading.y))
		anchor_position = anchor_position.move_toward(_anchor_path[0], _effective_march_speed() * delta)

## 路线编队：至少三分之一的存活成员已在射程内交战（或下路追击）时行军锚停下，打完再走。
## 只有个别成员够得着时整队继续前进：以前一名弩手斜角看到敌人就把整个方阵钉在墙角后，其余人没有射界。
func _route_engaged(living: Array[Enemy]) -> bool:
	var needed: int = maxi(1, ceili(float(living.size()) / 3.0))
	var engaged: int = 0
	for member: Enemy in living:
		if member.get("route_engaged") == true:
			engaged += 1
			if engaged >= needed:
				return true
	return false

## C049：敌方编队中心与成员身体同一有效正常速度口径——原最慢速度与存活成员"配置速度×藏品减速"取最小；
## 未持有或友方编队时原样返回 _march_speed，不改配置、不缩放冲锋/跳跃等技能位移。
func _effective_march_speed() -> float:
	if not is_hostile:
		return _march_speed
	var result: float = _march_speed
	for member: Enemy in alive_members():
		if member.config == null:
			continue
		var factor: float = member.collectible_move_slow_multiplier()
		if factor < 1.0:
			result = minf(result, member.config.move_speed * factor)
	return result

## Return only valid living bodies; death animations do not hold victory or gate counts.
func alive_members() -> Array[Enemy]:
	var result: Array[Enemy] = []
	for member: Enemy in members:
		if is_instance_valid(member) and not member.is_dead and not member.is_queued_for_deletion():
			result.append(member)
	return result

## Average actual actor locations, falling back to the unit spawn when empty.
## 独立执行运输任务的车辆不计入编队中心，护卫的成型与推进不被它拖走。
## 每名成员每帧都会问一次：单次遍历、不建临时名单；只剩运输车一人时仍按它的位置。
func center() -> Vector2:
	var mission: Object = mission_actor.get_ref() if mission_actor != null else null
	var sum: Vector2 = Vector2.ZERO
	var count: int = 0
	var living: int = 0
	var mission_position: Vector2 = Vector2.ZERO
	for member: Enemy in members:
		if not is_instance_valid(member) or member.is_dead or member.is_queued_for_deletion():
			continue
		living += 1
		if mission != null and member == mission:
			mission_position = member.global_position
			continue
		sum += member.global_position
		count += 1
	if living == 0:
		return global_position
	if count == 0:
		return mission_position
	return sum / float(count)

## Consume a gate entrant silently; neither drops nor kill events occur.
func consume_member(member: Node2D) -> void:
	if not members.has(member):
		return
	var actor: Enemy = member as Enemy
	members.erase(actor)
	if is_instance_valid(actor):
		actor.is_dead = true
		actor.remove_from_group(&"enemy")
		actor.remove_from_group(&"chapter4_support")
		actor.queue_free()
	if alive_members().is_empty():
		_finish()

## Retain stable remaining slots after casualties while reporting final defeat once.
func _member_defeated(_member: Enemy) -> void:
	_check_defeat.call_deferred()

## Deferred check observes the base Enemy death flag after signal dispatch completes.
func _check_defeat() -> void:
	if alive_members().is_empty():
		_finish()

## Emit the unit lifecycle event once; room owns removal of the empty formation node.
func _finish() -> void:
	if not _defeated:
		_defeated = true
		unit_defeated.emit(self)

## 全灭立即退出战场人数，演员仍在原编队内播完死亡动画和结算掉落。
func release_after_deaths() -> void:
	for member: Enemy in members:
		if is_instance_valid(member) and member.is_inside_tree():
			member.tree_exited.connect(_release_if_empty, CONNECT_ONE_SHOT)
	_release_if_empty()

## 最后一名演员释放后移除空编队，换房时仍随房间正常清理。
func _release_if_empty() -> void:
	for member: Enemy in members:
		if is_instance_valid(member) and member.is_inside_tree():
			return
	queue_free()

## Stable grid and ring slots; four Weilong occupy center with twelve Yaoguai around them.
func formation_offsets() -> Array[Vector2]:
	var offsets: Array[Vector2] = []
	var count: int = _roster.size()
	var random: RandomNumberGenerator = RandomNumberGenerator.new()
	random.seed = _seed_value
	var columns: int = maxi(1, ceili(sqrt(float(count))))
	var rows: int = ceili(float(count) / columns)
	var core_count: int = 0
	for id: String in _roster:
		if id != "yaoguai":
			core_count += 1
	var spacing: float = 20.0
	for id: String in _roster:
		var data: Chapter4ActorConfig = Chapter4UnitCatalog.actor_config(id)
		if data != null:
			spacing = maxf(spacing, data.formation_spacing)
	var facing: float = _front_facing_angle()
	for index: int in range(count):
		var point: Vector2 = Vector2.ZERO
		if _formation == "ring":
			if index < core_count:
				point = Vector2((index % 2) - 0.5, floorf(float(index) / 2.0) - 0.5) * spacing if core_count > 1 else Vector2.ZERO
			else:
				var angle: float = TAU * float(index - core_count) / float(maxi(1, count - core_count))
				point = Vector2.from_angle(angle) * maxf(35.0, float(count - core_count) * 4.5)
		else:
			point = Vector2(float(index % columns) - float(columns - 1) * 0.5, floorf(float(index) / columns) - float(rows - 1) * 0.5) * spacing
			if _formation == "loose":
				point += Vector2(random.randf_range(-5.0,5.0),random.randf_range(-5.0,5.0))
		offsets.append(point.rotated(facing))
	return offsets

## 带 front 标记的显式编制（P4方阵/集团）让首排朝向第一检查点，按四向取整；其余编队保持原世界朝向。
func _front_facing_angle() -> float:
	if not bool(Chapter4UnitCatalog.template(template_id).get("front", false)) or checkpoint_route.is_empty():
		return 0.0
	var direction: Vector2 = checkpoint_route[0] - position
	if direction.length_squared() < 1.0:
		return 0.0
	var snapped: Vector2 = Vector2(signf(direction.x), 0.0) if absf(direction.x) >= absf(direction.y) else Vector2(0.0, signf(direction.y))
	return Vector2.UP.angle_to(snapped)

## 交叉火力/错峰受控成员：存活且属于日程职业，按编队槽位顺序。
func scheduled_members() -> Array[Enemy]:
	var result: Array[Enemy] = []
	if attack_schedule == null:
		return result
	for member: Enemy in members:
		if not is_instance_valid(member) or member.is_dead or member.is_queued_for_deletion():
			continue
		var data: Resource = member.get("actor_data") as Resource
		if data != null and attack_schedule.controls(str(data.get("actor_id"))):
			result.append(member)
	return result

## 安装攻击日程，并把受控成员武器的真实发射回执接到日程统计。
func install_attack_schedule(schedule: Chapter4AttackSchedule) -> void:
	attack_schedule = schedule
	for member: Enemy in scheduled_members():
		var weapon: Node = member.get("weapon") as Node
		if weapon != null and weapon.has_signal(&"shot_released"):
			weapon.connect(&"shot_released", _on_scheduled_shot)
		if weapon != null and weapon.has_signal(&"shell_released"):
			weapon.connect(&"shell_released", _on_scheduled_shell)

## 成员起手前询问：-1 不受管理，0 暂缓，1 放行。
func attack_gate(actor: Enemy) -> int:
	return attack_schedule.gate(actor) if attack_schedule != null else -1

## 成员武器实际起手后的登记。
func note_attack_begun(actor: Enemy) -> void:
	if attack_schedule != null:
		attack_schedule.note_begun(actor)

## 子弹真实发射回执。
func _on_scheduled_shot(_origin: Vector2, _direction: Vector2, _damage: float) -> void:
	attack_schedule.note_released()

## 炮弹真实发射回执（威龙投弹）。
func _on_scheduled_shell(_point: Vector2, _flight: float, _damage: float) -> void:
	attack_schedule.note_released()

## 交叉火力准备期：受控弩手朝当前目标显示短瞄准线，停火与开火窗口不画。
func _draw() -> void:
	if attack_schedule == null or not attack_schedule.preparing():
		return
	for member: Enemy in scheduled_members():
		var target: Node2D = member.get("combat_target") as Node2D
		if not is_instance_valid(target):
			continue
		var from: Vector2 = to_local(member.global_position + Vector2(0, -8))
		var direction: Vector2 = member.global_position.direction_to(target.global_position)
		draw_line(from, from + direction * 14.0, Color(1.0, 0.72, 0.25, 0.9), 1.0)
		draw_rect(Rect2(from + Vector2(-1, -5), Vector2(2, 2)), Color(1.0, 0.85, 0.35, 1.0))

## 指定一名成员执行独立运输：沿 route 依次前进，最后前往 evac() 给出的撤离点。
func start_mission(actor: Enemy, route: PackedVector2Array, evac: Callable, params: Dictionary) -> void:
	mission_actor = weakref(actor)
	mission_route = route
	mission_index = 0
	mission_evac = evac
	mission_params = params.duplicate()
	mission_elapsed = 0.0
	_mission_best = INF
	_mission_stall = 0.0

## 是否为当前独立运输成员（护卫与其他编队恒为否）。
func is_mission_actor(actor: Node) -> bool:
	return mission_actor != null and actor != null and mission_actor.get_ref() == actor

## 运输成员的移动目标；非运输成员返回INF，沿用编队槽位。
func mission_goal(actor: Node) -> Vector2:
	if not is_mission_actor(actor):
		return Vector2(INF, INF)
	if mission_index < mission_route.size():
		return mission_route[mission_index]
	var evac: Variant = mission_evac.call() if mission_evac.is_valid() else null
	if evac is Vector2:
		var point: Vector2 = evac
		return point
	return Vector2(INF, INF)

## 运输进度：到达检查点推进；抵达撤离点无掉落退场；只有长时间没有进展才按路线异常退场并留诊断。
func _advance_mission(delta: float) -> void:
	var actor: Enemy = mission_actor.get_ref() as Enemy if mission_actor != null else null
	if actor == null or not is_instance_valid(actor) or actor.is_dead or actor.is_queued_for_deletion():
		mission_actor = null
		return
	mission_elapsed += delta
	var goal: Vector2 = mission_goal(actor)
	if not goal.is_finite():
		return
	var distance: float = actor.global_position.distance_to(goal)
	if mission_index < mission_route.size():
		if distance <= float(mission_params.get("checkpoint_radius", 24.0)):
			mission_index += 1
			_mission_best = INF
			_mission_stall = 0.0
			return
	elif distance <= float(mission_params.get("evac_radius", 22.0)):
		release_mission_actor(actor, "arrived")
		return
	if distance < _mission_best - 2.0:
		_mission_best = distance
		_mission_stall = 0.0
	elif not actor.status.is_stunned():
		_mission_stall += delta
	if mission_elapsed >= float(mission_params.get("timeout", 30.0)) and _mission_stall >= float(mission_params.get("stall_window", 8.0)):
		mission_diagnostic = "transport stalled %.1fs at %s toward %s" % [_mission_stall, str(actor.global_position), str(goal)]
		push_warning("[Chapter4Unit] " + mission_diagnostic)
		release_mission_actor(actor, "timeout")

## 无掉落、无击杀事件的明确退场入口：不伪造伤害，不产生残骸；余下护卫保留。
func release_mission_actor(actor: Enemy, reason: String) -> void:
	if not members.has(actor) or actor.is_dead:
		return
	mission_actor = null
	members.erase(actor)
	actor.is_dead = true
	var weapon: Node = actor.get("weapon") as Node
	if weapon != null and weapon.has_method(&"cancel"):
		weapon.call(&"cancel")
	actor.remove_from_group(&"enemy")
	actor.remove_from_group(&"chapter4_hostile")
	actor.velocity = Vector2.ZERO
	actor.set_physics_process(false)
	mission_escaped.emit(actor, reason)
	actor.queue_free()
	if alive_members().is_empty():
		_finish()

## 运输结束后护卫回到原门路线的收尾学说（已完成路线 → 镇守/保门），不再陪跑车队路线。
func end_mission_escort(original_route: PackedVector2Array, order: String) -> void:
	checkpoint_route = original_route
	checkpoint_index = original_route.size()
	post_route_order = order
	if not original_route.is_empty():
		key_position = original_route[original_route.size() - 1]
	_path_left = 0.0
## Only ordinary phalanxes and groups receive routes; responses go straight to their lost gate.
func set_tactical_route(points: PackedVector2Array, order: String, response_gate: String = "") -> void:
	checkpoint_route = points if response_gate.is_empty() else PackedVector2Array()
	checkpoint_index = 0
	post_route_order = order
	response_gate_id = response_gate
	if not points.is_empty():
		key_position = points[points.size()-1]
	if checkpoints_pending():
		goal_position = points[0]
		tactical_mode = "checkpoints"

## Persist ordered progress using both actual bodies and the moving center.
func advance_checkpoints() -> void:
	while checkpoints_pending():
		var point: Vector2 = checkpoint_route[checkpoint_index]
		if center().distance_to(point) > 24.0 or anchor_position.distance_to(point) > 24.0:
			break
		checkpoint_index += 1
		_path_left = 0.0
	if checkpoints_pending():
		tactical_mode = "checkpoints"
		priority_target = null

## A route is complete only when every ordered key point has been visited.
func checkpoints_pending() -> bool:
	return checkpoint_index < checkpoint_route.size()

## Keep strategic movement active while firing instead of chasing incidental targets off the route.
func holds_march_order() -> bool:
	return escort_boss() != null or checkpoints_pending() or tactical_mode in MARCH_MODES

const MARCH_MODES: Array[String] = ["recapture", "clear_gate", "protect_blue", "hold_key", "enter_blue"] ## 保持战略行进的战术模式。

## Ordinary formation defenders cannot accidentally recapture a gate while passing nearby.
func can_recapture_gate(gate_id: String) -> bool:
	if team != "enemy" or escort_boss() != null or checkpoints_pending():
		return false
	if not response_gate_id.is_empty():
		return gate_id == response_gate_id
	return category.ends_with("squad") or tactical_mode == "recapture"

## Finish the checkpoint march before occupying high ground and stay near strategic objectives.
func allows_platform(point: Vector2) -> bool:
	if escort_boss() != null or checkpoints_pending():
		return false
	if holds_march_order() and objective_position.is_finite():
		return point.distance_to(objective_position) <= 112.0
	return true

## Install the exact actor list saved in this map's encounter before nodes are created.
func set_authored_roster(roster: Array) -> void:
	_roster.assign(roster)

## 危机等级减员：入场前从队尾省略普通成员，精英与Boss保留、编队至少留一人；返回剩余欠数。
func crisis_trim(owed: float, keep: float) -> float:
	if keep >= 1.0 or category.contains("boss"):
		return owed
	var reducible: Array[int] = []
	for index: int in range(_roster.size()):
		## 干员Boss是真实Boss场景，没有第四层演员配置，直接保留。
		if Chapter5BossCatalog.is_boss_actor(_roster[index]):
			continue
		var data: Chapter4ActorConfig = Chapter4UnitCatalog.actor_config(_roster[index])
		if data != null and not data.is_elite and data.enemy_type != EnemyConfig.EnemyType.BOSS:
			reducible.append(index)
	var debt: float = owed + float(reducible.size()) * (1.0 - keep)
	while debt >= 1.0 - 0.0001 and not reducible.is_empty() and _roster.size() > 1:
		_roster.remove_at(reducible.pop_back())
		debt -= 1.0
	return debt

## 获取仍活着的护卫所属Boss，不让死亡首领拖住移动或清场。
func escort_boss() -> Node2D:
	var boss: Node2D = escort_owner.get_ref() as Node2D if escort_owner != null else null
	return boss if is_instance_valid(boss) and not boss.is_queued_for_deletion() and boss.get("is_dead") != true else null

## 使用空闲护卫槽位跟随首领；出门身体位置不瞬移到首领身旁。
func bind_boss_escort(boss: Node2D, slots: Array[Vector2]) -> void:
	escort_owner = weakref(boss)
	checkpoint_route.clear()
	checkpoint_index = 0
	response_gate_id = ""
	tactical_mode = "boss_escort"
	goal_position = boss.global_position
	objective_position = boss.global_position
	priority_target = null
	_path_left = 0.0
	for index: int in range(members.size()):
		if index < slots.size():
			members[index].set("formation_offset", slots[index])
		var data: Chapter4ActorConfig = (members[index].get("actor_data") as Chapter4ActorConfig).duplicate() as Chapter4ActorConfig
		_escort_base_speeds[members[index].get_instance_id()] = data.move_speed
		members[index].config = data
		members[index].set("actor_data", data)
	_sync_escort_speed(boss)

## 护卫略快于首领实际移动速度，可收拢队形而非巡逻几圈后掉队。
func _sync_escort_speed(boss: Node2D) -> void:
	var speed: float = maxf(ESCORT_MIN_SPEED, float(boss.call("_get_speed")) * (1.4 if int(boss.get("phase")) == 2 else 1.0) * 1.25)
	_march_speed = INF
	for member: Enemy in alive_members():
		member.config.move_speed = maxf(float(_escort_base_speeds.get(member.get_instance_id(), member.config.move_speed)), speed)
		_march_speed = minf(_march_speed, member.config.move_speed)
	if not is_finite(_march_speed):
		_march_speed = 35.0

## 所属Boss死亡后恢复原始军警移速及普通编队行为。
func release_boss_escort() -> void:
	escort_owner = null
	tactical_mode = "chase"
	_path_left = 0.0
	_march_speed = INF
	for member: Enemy in alive_members():
		member.config.move_speed = float(_escort_base_speeds.get(member.get_instance_id(), member.config.move_speed))
		_march_speed = minf(_march_speed, member.config.move_speed)
	_escort_base_speeds.clear()
	if not is_finite(_march_speed):
		_march_speed = 35.0
