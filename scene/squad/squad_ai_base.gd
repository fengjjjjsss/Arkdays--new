extends Node
class_name SquadAIBase

## ===== 队伍公共能力：成员输入、导航、支援和补给，不含武器策略 =====
@export var target_body: Node = null ## 显式绑定队员。
@export var enabled: bool = true ## 托管总开关。
const AI_COUNTERS: Script = preload("res://scene/systems/ai_counters.gd") ## 只读诊断计数（默认关闭）
var squad_manager: Node = null ## 队伍管理器。
var _target: SquadActor = null
var _grid: AStarGrid2D = null
var _grid_origin: Vector2 = Vector2.ZERO
var _path: PackedVector2Array = PackedVector2Array()
var _path_index: int = 0
var _repath_timer: float = 0.0
var _last_goal: Vector2 = Vector2(INF, INF)
var _steer_clock: float = 0.0
var _steer_changes: Array[float] = []
var _steer_direction: Vector2 = Vector2.ZERO
var _steer_hold_until: float = 0.0 ## 弑君者普通走位方向最短保持时间。
var _follow_running: bool = false ## 跟随进入停止区后，落点离开外圈才重新跑步。
var debug_branch: String = "" ## 只读诊断：本帧最终采用的决策分支（训练夹具记录抽搐现场用，不参与决策）。
var _spacing_active: bool = false ## 正在分离站位时立即响应，避免方向保持继续挤向同伴。

## 所有队伍AI先于角色写入输入。
func _ready() -> void:
	process_physics_priority = -10

## 同步显式目标与计时，返回是否可以执行自主决策。
func _prepare(delta: float) -> bool:
	_decision_delta = delta
	_blocked_left = maxf(0.0, _blocked_left - delta)
	_pursuit_left = maxf(0.0, _pursuit_left - delta)
	_steer_clock += delta
	var actor: SquadActor = target_body as SquadActor
	if actor != _target:
		_target = actor
		_grid = null
		_path.clear()
		_repath_timer = 0.0
		_follow_running = false
	if not is_instance_valid(_target):
		return false
	_target.ai_enabled = enabled and not _target.is_controlled
	_repath_timer = maxf(_repath_timer - delta, 0.0)
	_cover_left = maxf(_cover_left - delta, 0.0)
	_cover_retry = maxf(_cover_retry - delta, 0.0)
	for key: Variant in _pickup_ignore.keys():
		_pickup_ignore[key] = float(_pickup_ignore[key]) - delta
		if float(_pickup_ignore[key]) <= 0.0:
			_pickup_ignore.erase(key)
	if not enabled or _target.is_controlled or _target.is_downed:
		_clear_ai_inputs()
		return false
	return true

## 无效控制权必须清空输入，防止切换残留。
func _clear_ai_inputs() -> void:
	if is_instance_valid(_target):
		_target.ai_move_input = Vector2.ZERO
		_target.ai_shoot_input = Vector2.ZERO

## 队伍管理器提供支援对象。
func _partner() -> SquadActor:
	var manager: Node = squad_manager if squad_manager != null else _target.squad_manager
	return manager.call("get_partner", _target) as SquadActor if manager != null and manager.has_method("get_partner") else null

## 全队其他存活成员：爆炸误伤与合击判断必须看全队，不能只看一个 partner。
## 有队伍管理器时以它的 members 为准（正式主线）；没有时退回 squad_member 组，
## 这样单人训练场与--script 夹具同样能拿到队友，不会因为拿不到名单而误判"全队都安全"。
func squad_members() -> Array[SquadActor]:
	var result: Array[SquadActor] = []
	## 夹具/单人场景可能还没跑过 _prepare（_target 为空），这里用 target_body 兜底，避免调用方崩溃。
	if not is_instance_valid(_target) and is_instance_valid(target_body):
		_target = target_body as SquadActor
	var manager: Node = squad_manager
	if manager == null and is_instance_valid(_target):
		manager = _target.squad_manager
	var roster: Variant = manager.get("members") if manager != null else null
	if roster is Array:
		for candidate: Variant in roster:
			var peer: SquadActor = candidate as SquadActor
			if peer == null or peer == _target or peer.is_downed:
				continue
			result.append(peer)
		return result
	if not is_inside_tree():
		return result
	for node: Node in get_tree().get_nodes_in_group(&"squad_member"):
		var peer: SquadActor = node as SquadActor
		if peer == null or peer == _target or peer.is_downed:
			continue
		result.append(peer)
	return result

var _scan_frame: int = -1 ## 敌人名单所在物理帧。
var _scan_cache: Array[Enemy] = [] ## 本帧敌人名单（调用方只读）；同帧有敌人死亡/释放/入组即重扫。

## 扫描只保留场内存活且尚未释放的敌人。风险评估每帧要问几十次，名单每物理帧只完整筛一遍。
func _scan_enemies() -> Array[Enemy]:
	var frame: int = Engine.get_physics_frames()
	if frame == _scan_frame and get_tree().get_node_count_in_group(&"enemy") == _scan_group_size:
		var intact: bool = true
		for cached: Variant in _scan_cache:
			if not is_instance_valid(cached) or (cached as Enemy).is_dead or (cached as Enemy).is_queued_for_deletion():
				intact = false
				break
		if intact:
			return _scan_cache
	_scan_frame = frame
	_scan_group_size = get_tree().get_node_count_in_group(&"enemy")
	_scan_cache = _scan_enemies_now()
	return _scan_cache

var _scan_group_size: int = -1 ## 缓存时 enemy 组人数。

## 实际筛选一遍敌人名单。
func _scan_enemies_now() -> Array[Enemy]:
	var enemies: Array[Enemy] = []
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy != null and enemy.is_inside_tree() and not enemy.is_dead and not enemy.is_stealthed() and not enemy.is_queued_for_deletion() and not (enemy.has_method("is_centurion_invulnerable") and enemy.call("is_centurion_invulnerable")):
			enemies.append(enemy)
	return enemies

## 普通跟随满速跑到独立槽位；救援仍保留靠近并停稳的距离。
func _support_move(partner: SquadActor) -> Vector2:
	if partner == null:
		_follow_running = false
		return Vector2.ZERO
	if partner.is_downed:
		_follow_running = false
		return _toward(partner.global_position, 16.0)
	var manager: Node = squad_manager if squad_manager != null else _target.squad_manager
	if manager != null and manager.has_method("get_follow_goal"):
		return _follow_move(manager.call("get_follow_goal", _target) as Vector2)
	var heading: Vector2 = partner.velocity.normalized() if partner.velocity.length() >= 1.0 else Vector2.DOWN
	return _follow_move(partner.global_position - heading * 45.0)

## 12px停止、24px重启的迟滞取消追逐小幅落点漂移；非零输入始终满速。
func _follow_move(goal: Vector2) -> Vector2:
	goal = _resolve_follow_goal(goal)
	var distance: float = _target.global_position.distance_to(goal)
	if _follow_running and distance <= 12.0:
		_follow_running = false
	elif not _follow_running and distance >= 24.0:
		_follow_running = true
	return _toward(goal, 12.0).normalized() if _follow_running else Vector2.ZERO

## 墙内队形落点改为附近可直接到达的空地，停止判定使用同一落点。
func _resolve_follow_goal(goal: Vector2) -> Vector2:
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = _body_radius()
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = circle
	query.collision_mask = 17
	query.collide_with_areas = false
	query.transform = Transform2D(0.0, goal + _body_offset())
	if _target.get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty():
		return goal
	if _grid == null:
		_build_grid()
	if _grid == null:
		return _target.global_position
	var partner: SquadActor = _partner()
	var best: Vector2 = _target.global_position
	var best_score: float = INF
	for y: int in range(_grid.region.position.y, _grid.region.end.y):
		for x: int in range(_grid.region.position.x, _grid.region.end.x):
			var id: Vector2i = Vector2i(x, y)
			if _grid.is_point_solid(id):
				continue
			var point: Vector2 = _grid.get_point_position(id)
			if point.distance_to(goal) > 64.0 or not _segment_clear(_target.global_position, point):
				continue
			var score: float = point.distance_squared_to(goal)
			if partner != null:
				score += pow(maxf(0.0, 32.0 - point.distance_to(partner.global_position)), 2.0) * 8.0
			if score < best_score:
				best = point
				best_score = score
	return best

## 同伴近身或下一步挤入时优先分离；高台、救援与正在接刀不受队距干扰。
func _separate_teammates(desired: Vector2) -> Vector2:
	_spacing_active = false
	if _target.is_rescuing or _target.is_downed or _target.get("is_elevated") == true:
		return desired
	if not _scan_enemies().is_empty() or _choose_safe_pickup() != null:
		return desired
	var partner: SquadActor = _partner()
	if partner != null and partner.is_downed:
		return desired
	if _target.role_id == "kingslayer":
		for enemy: Enemy in _scan_enemies():
			if _target.global_position.distance_to(enemy.global_position) <= _target.get_attack_radius() + 8.0:
				return desired
	var manager: Node = squad_manager if squad_manager != null else _target.squad_manager
	if manager == null:
		return desired
	var roster: Variant = manager.get("members")
	if not roster is Array:
		return desired
	var speed: float = _actual_move_speed()
	var repulsion: Vector2 = Vector2.ZERO
	for candidate: Variant in roster:
		var peer: SquadActor = candidate as SquadActor
		if peer == null or peer == _target or peer.is_downed:
			continue
		var offset: Vector2 = _target.global_position - peer.global_position
		var distance: float = offset.length()
		var predicted: Vector2 = offset + (desired * speed - peer.velocity) * 0.12
		if distance >= 28.0 and predicted.length() >= 26.0:
			continue
		var away: Vector2 = offset.normalized() if distance > 0.1 else (Vector2.LEFT if _target.get_instance_id() < peer.get_instance_id() else Vector2.RIGHT)
		repulsion += away * maxf(0.35, (32.0 - minf(distance, predicted.length())) / 16.0)
	if repulsion.is_zero_approx():
		return desired
	var preferred: Vector2 = (desired + repulsion * 2.0).normalized()
	var best: Vector2 = Vector2.ZERO
	var best_score: float = -INF
	var current_risk: float = _position_risk(_target.global_position, 0.3, desired * speed)
	for direction: Vector2 in [preferred, repulsion.normalized(), preferred.orthogonal(), -preferred.orthogonal()]:
		if not _segment_clear(_target.global_position, _target.global_position + direction * 15.0):
			continue
		if _position_risk(_target.global_position, 0.3, direction * speed) > maxf(0.7, current_risk + 0.2):
			continue
		var score: float = direction.dot(repulsion.normalized()) * 2.0 + direction.dot(desired)
		if score > best_score:
			best_score = score
			best = direction
	if best.is_zero_approx():
		return desired
	_spacing_active = true
	return best

## 安全拾取评估真实路径和落点，残血护盾收益可抵消少量远处威胁。
func _scan_pickups() -> Array[Node]:
	var available: Array[Node] = []
	var leader: SquadActor = _controlled_leader()
	var health_need: bool = _target.current_hp <= 1
	for node: Node in get_tree().get_nodes_in_group(&"pickup"):
		var item: Pickup = node as Pickup
		## 已经决定去捡的道具放宽距离与风险门槛：门槛贴着边界时，"去捡/去打"每帧互切就是来回抽搐。
		var committed: bool = item != null and item.get_instance_id() == _pickup_commit_id
		if item == null or item.is_queued_for_deletion() or _pickup_ignore.has(item.get_instance_id()) or not _pickup_is_useful(item.config) or _target.global_position.distance_to(item.global_position) > (80.0 if committed else 56.0):
			continue
		if item.should_yield_to_controlled(_target) or _leave_for_leader(item, leader):
			continue
		var defensive: bool = health_need and item.config.pickup_type == PickupConfig.PickupType.SHIELD
		var tolerance: float = (1.2 if defensive else 0.55) + (0.35 if committed else 0.0)
		if _position_risk(item.global_position, 0.35) > tolerance:
			continue
		var middle: Vector2 = _target.global_position.lerp(item.global_position, 0.5)
		if _position_risk(middle, 0.2) > tolerance + 0.3:
			continue
		if _position_risk(_target.global_position, 0.25) > 2.0:
			continue
		available.append(item)
	return available

## 当前主控队员（存活且未倒地）；自己就是主控或无人主控时为空。
func _controlled_leader() -> SquadActor:
	for node: Node in get_tree().get_nodes_in_group(&"squad_member"):
		var actor: SquadActor = node as SquadActor
		if actor == null or actor == _target or not actor.is_controlled or actor.is_downed:
			continue
		if actor.current_hp > 0.0 or actor.is_last_stand_active():
			return actor
	return null

## 规划层比接触预留更克制：主控用得上且主控比自己更近、或状态强化在主控224px内时不去捡；
## 救命补给、支援类道具与临近消失的道具例外。
func _leave_for_leader(item: Pickup, leader: SquadActor) -> bool:
	if leader == null or not item.leader_reservable(_target) or item.pickup_expiring() or not item.useful_for(leader):
		return false
	var leader_distance: float = leader.global_position.distance_to(item.global_position)
	if item.config.pickup_type == PickupConfig.PickupType.SPIRAL and leader_distance <= 224.0:
		return true
	return leader_distance <= _target.global_position.distance_to(item.global_position)

## 优先最近且低风险的有用道具，紧急护盾获得较高价值。
func _choose_safe_pickup() -> Pickup:
	var best: Pickup = null
	var best_score: float = INF
	for node: Node in _scan_pickups():
		var item: Pickup = node as Pickup
		var weight: float = _pickup_weight(item.config)
		if _target.current_hp <= 1 and item.config.pickup_type == PickupConfig.PickupType.SHIELD:
			weight *= 0.45
		var score: float = _target.global_position.distance_to(item.global_position) * weight + _position_risk(item.global_position, 0.35) * 20.0
		if score < best_score:
			best_score = score
			best = item
	best = _guard_pickup_contact(best)
	_pickup_commit_id = best.get_instance_id() if best != null else 0
	return best

## 站在道具上0.6秒仍没捡起（拾取被拒/判定不到），暂时放弃5秒，避免原地徘徊。
## 每物理帧只计一次：本函数会在同一帧被分离、补给等多处调用。
func _guard_pickup_contact(item: Pickup) -> Pickup:
	if item == null:
		return null
	var frame: int = Engine.get_physics_frames()
	if frame != _pickup_contact_frame:
		_pickup_contact_frame = frame
		if item.get_instance_id() == _pickup_contact_id and _target.global_position.distance_to(item.global_position) <= 8.0:
			_pickup_contact += maxf(_decision_delta, 0.0)
		else:
			_pickup_contact_id = item.get_instance_id()
			_pickup_contact = 0.0
	if _pickup_contact >= 0.6:
		_pickup_ignore[item.get_instance_id()] = 5.0
		_pickup_contact = 0.0
		return null
	return item

var _pickup_ignore: Dictionary = {} ## 道具实例id -> 剩余忽略秒数。
var _pickup_contact_id: int = 0 ## 当前贴着的道具。
var _pickup_contact: float = 0.0 ## 贴着同一道具的累计秒数。
var _pickup_contact_frame: int = -1 ## 防止同帧重复累计。
var _pickup_commit_id: int = 0 ## 当前决定去捡的道具（迟滞门槛）。

## 公共层仅评估资源是否仍有用。
func _pickup_is_useful(config: PickupConfig) -> bool:
	if config == null:
		return false
	## 孤注零血行动拒收治疗与护盾，去捡只会站在道具上原地打转。
	if _target.is_last_stand_active() and (config.heal_amount > 0 or config.shield_cells > 0):
		return false
	## 支援类候选一律复用执行层预演：support_radius、孤注免疗、已倒地等条件只在 can_apply_support_pickup 里算一次，
	## 公共层不再手写距离扫描（C02：ALLY_HEAL 曾完全没有距离检查，ALLY_SHIELD 曾写死 160px）。
	if config.pickup_type in [PickupConfig.PickupType.REINFORCEMENT_BEACON, PickupConfig.PickupType.TACTICAL_BATTERY, PickupConfig.PickupType.ALLY_SHIELD, PickupConfig.PickupType.ALLY_HEAL]:
		return _target.can_apply_support_pickup(config)
	match config.pickup_type:
		PickupConfig.PickupType.MEDKIT:
			## C052：自身满血但96px内有可转交的缺血队友时同样有用。
			return _target.current_hp < _target.max_hp or _target.medkit_overflow_target() != null
		PickupConfig.PickupType.SHIELD:
			return _target.shield_cells < float(GameState.get_max_shield_cells(GameState.role_of(_target)))
		PickupConfig.PickupType.SPIRAL:
			return maxf(_target.sprint_time_left, _target.form_buff_time_left) < 1.5
	return true

## 子类可按自身形态调整补给偏好。
func _pickup_weight(_config: PickupConfig) -> float:
	return 1.0

## 无地图网格时沿安全墙边移动，不引入任何武器决策。
## 候选按"贴近期望 + 延续上次滑向"打分：旧版固定顺序取第一个可走方向，
## 贴墙后撤时每走两步几何一变就换到另一侧，左右来回抽搐；期望方向本身可走时仍优先回到期望。
func _wall_slide_direction(desired: Vector2) -> Vector2:
	var best: Vector2 = Vector2.ZERO
	var best_score: float = -INF
	for direction: Vector2 in [desired, desired.rotated(PI / 4.0), desired.rotated(-PI / 4.0), desired.orthogonal(), -desired.orthogonal()]:
		if not _segment_clear(_target.global_position, _target.global_position + direction * 18.0):
			continue
		var score: float = direction.dot(desired) + direction.dot(_slide_last) * 0.6
		if score > best_score:
			best_score = score
			best = direction
	_slide_last = best.normalized()
	return best

var _slide_last: Vector2 = Vector2.ZERO ## 上一次沿墙滑动的方向。
## 建立16px网格，用真实World碰撞检测剔除墙体格。
func _build_grid() -> void:
	var ground: TileMapLayer = _target.get_tree().current_scene.get_node_or_null("GroundTileMapLayer") as TileMapLayer
	if ground == null:
		return
	var used: Rect2i = ground.get_used_rect()
	var begin: Vector2 = ground.to_global(ground.map_to_local(used.position))
	var end: Vector2 = ground.to_global(ground.map_to_local(used.end - Vector2i.ONE))
	## 网格点存"让身体圆心落在格心"的节点位置：身体在脚下，节点要比格心高出偏移量，
	## 否则贴着下方墙的一格窄路会被误判为整格不可走。
	var body_offset: Vector2 = _body_offset()
	_grid_origin = begin - body_offset
	var size: Vector2i = Vector2i(roundi((end.x - begin.x) / 16.0) + 1, roundi((end.y - begin.y) / 16.0) + 1)
	_grid = AStarGrid2D.new()
	_grid.region = Rect2i(Vector2i.ZERO, size)
	_grid.cell_size = Vector2(16.0, 16.0)
	_grid.offset = begin - body_offset
	_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_grid.update()
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = _body_radius()
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = circle
	query.collision_mask = 17
	query.collide_with_areas = false
	var space: PhysicsDirectSpaceState2D = _target.get_world_2d().direct_space_state
	for y: int in range(size.y):
		for x: int in range(size.x):
			var id: Vector2i = Vector2i(x, y)
			var world: Vector2 = begin + Vector2(id) * 16.0 ## 格心 = 身体圆心
			query.transform = Transform2D(0.0, world)
			var cell: Vector2i = ground.local_to_map(ground.to_local(world))
			var solid: bool = ground.get_cell_source_id(cell) < 0 or not space.intersect_shape(query, 1).is_empty()
			_grid.set_point_solid(id, solid)

## 无阻挡直接前往；有墙时才沿AStar路径走。
func _toward(goal: Vector2, stop_distance: float) -> Vector2:
	var position: Vector2 = _target.global_position
	## 高移速（轻装+疾行+收刀+黑雾可超过4px/帧）一步就会越过2~3px的停止圈和路径点，
	## 下一帧再折返 = 原地抽搐；停止与换点阈值至少覆盖一帧位移，常速下数值不变。
	var step: float = _frame_step()
	if position.distance_to(goal) <= maxf(stop_distance, step):
		return Vector2.ZERO
	_update_toward_stall()
	if _force_path_left <= 0.0 and _segment_clear(position, goal):
		return _unstick(position.direction_to(goal))
	if _grid == null:
		_build_grid()
	if _grid == null:
		return _wall_slide_direction(position.direction_to(goal))
	if _repath_timer <= 0.0 or goal.distance_to(_last_goal) > 24.0:
		_repath_timer = 0.35
		_last_goal = goal
		var from: Vector2i = _nearest_open(position)
		var to: Vector2i = _nearest_open(goal)
		var astar_began: int = Time.get_ticks_usec()
		_path = _grid.get_point_path(from, to, true)
		AI_COUNTERS.add_astar(astar_began)
		_path_index = 0
	while _path_index < _path.size() and position.distance_to(_path[_path_index]) < maxf(2.5, step * 1.1):
		_path_index += 1
	## 路径拉直：重算路径的起点是"最近格心"，常在身后半格，直接追它会先回头再前进（每0.35秒一次的小抽搐）；
	## 下一个路径点能以身体宽度直达就跳过当前点。每帧最多前探3个点控制射线开销。
	for lookahead: int in range(3):
		if _path_index + 1 >= _path.size():
			break
		var here: Vector2 = _path[_path_index]
		var after: Vector2 = _path[_path_index + 1]
		## 当前点就在本格附近且位于路径走向的身后（追它要先回头），即使下一点不能直达也跳过。
		var behind: bool = position.distance_to(here) < 16.0 and (here - position).dot(after - here) <= 0.0
		if not behind and not _segment_clear(position, after):
			break
		_path_index += 1
	if _path_index >= _path.size():
		return _wall_slide_direction(position.direction_to(goal))
	return _unstick(position.direction_to(_path[_path_index]))

## 停滞计时：上一帧真的给了大半速输入、实际位移却不到预期两成，就是身体顶在墙角。
## 按"输入对位移"而非"位置变化"判定：调用方有意缩小输入（接刀减速）时不会误判为卡住。
## 同一物理帧可能多次调用 _toward，只累计一次。
func _update_toward_stall() -> void:
	var frame: int = Engine.get_physics_frames()
	if frame == _toward_stall_frame:
		return
	_toward_stall_frame = frame
	_force_path_left = maxf(0.0, _force_path_left - _decision_delta)
	var issued: Vector2 = _target.ai_move_input
	var expected: float = _actual_move_speed() * issued.length()
	if issued.length() > 0.5 and _target.dodge_time_left <= 0.0 and _target.get_real_velocity().length() < expected * 0.2:
		_toward_stall += _decision_delta
	else:
		_toward_stall = 0.0

## 墙角防卡：0.3 秒推不动就改走通畅的轴向分量或沿墙切线；
## 0.9 秒仍不动说明直线检查漏判了凸墙角，强制改走网格寻路 1.2 秒并立即重算路径（直线与寻路两支都适用）。
func _unstick(direction: Vector2) -> Vector2:
	if _toward_stall < 0.3:
		return direction
	var position: Vector2 = _target.global_position
	var axis_x: Vector2 = Vector2(signf(direction.x), 0.0)
	var axis_y: Vector2 = Vector2(0.0, signf(direction.y))
	var first: Vector2 = axis_x if absf(direction.x) >= absf(direction.y) else axis_y
	var second: Vector2 = axis_y if first == axis_x else axis_x
	var chosen: Vector2 = direction
	for candidate: Vector2 in [first, second, direction.orthogonal(), -direction.orthogonal()]:
		if candidate != Vector2.ZERO and _segment_clear(position, position + candidate * 10.0):
			chosen = candidate
			break
	if _toward_stall >= 0.9:
		_toward_stall = 0.0
		_repath_timer = 0.0
		_force_path_left = 1.2
	return chosen

var _toward_stall: float = 0.0 ## 有输入却推不动的累计时间。
var _toward_stall_frame: int = -1 ## 防止同帧重复累计。
var _force_path_left: float = 0.0 ## 直线漏判墙角后强制走网格路径的剩余秒数。

## 与角色 velocity 公式一致的实际移速：弑君者常态/黑雾倍率与收刀击杀加速都算上，
## 风险预测、队距分离和防过冲共用，避免极限移速构筑下预测落后于真实位移。
func _actual_move_speed() -> float:
	var speed: float = _target._get_effective_move_spped()
	if _target.role_id == "kingslayer":
		speed *= _target.sprint_speed_multiplier if _target.sprint_time_left > 0.0 else _target.normal_speed_multiplier
	return speed * _target.kill_speed_multiplier()

## 一帧满速输入的实际位移（决策间隔为0的单步测试按60Hz计）。
func _frame_step() -> float:
	return _actual_move_speed() * maxf(_decision_delta, 1.0 / 60.0)

## 真实身体碰撞半径 + 0.5px 余量；网格与直线检查都以它为准（原写死 5.5 小于身体 6.0，会规划出挤不过的墙角）。
func _body_radius() -> float:
	if is_instance_valid(_target):
		var collider: CollisionShape2D = _target.get_node_or_null("CollisionShape2D") as CollisionShape2D
		if collider != null and collider.shape is CircleShape2D:
			return (collider.shape as CircleShape2D).radius * maxf(absf(collider.global_scale.x), absf(collider.global_scale.y)) + 0.5
	return 6.5

## 碰撞圆圆心相对节点原点的偏移：W 6px、弑君者 5px 落在脚下。
## 旧版避墙射线从节点原点出发，比真实身体高出5~6px——向下走时以为"前方无墙"而身体已顶住（实测卡墙主因），
## 向上走则提前判定被挡。所有避墙几何（直线检查、网格可走格、队形落点）都以真实圆心为准。
func _body_offset() -> Vector2:
	if is_instance_valid(_target):
		var collider: CollisionShape2D = _target.get_node_or_null("CollisionShape2D") as CollisionShape2D
		if collider != null:
			return collider.global_position - _target.global_position
	return Vector2.ZERO

## 三条射线保留身体宽度，避免直走在墙角撞死；射线沿真实身体圆心平移。
func _segment_clear(a: Vector2, b: Vector2) -> bool:
	var center: Vector2 = _body_offset()
	var side: Vector2 = a.direction_to(b).orthogonal() * _body_radius()
	for offset: Vector2 in [center, center + side, center - side]:
		var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(a + offset, b + offset, 17)
		AI_COUNTERS.add_ray()
		if not _target.get_world_2d().direct_space_state.intersect_ray(query).is_empty():
			return false
	return true

## 寻找最近可走格，允许目标站在格边缘。
func _nearest_open(point: Vector2) -> Vector2i:
	var center: Vector2i = Vector2i(((point - _grid_origin) / 16.0).round())
	var best: Vector2i = _grid.region.position
	var distance: float = INF
	for y: int in range(_grid.region.position.y, _grid.region.end.y):
		for x: int in range(_grid.region.position.x, _grid.region.end.x):
			var candidate: Vector2i = Vector2i(x, y)
			if _grid.is_point_solid(candidate):
				continue
			var value: float = Vector2(candidate).distance_squared_to(Vector2(center))
			if value < distance:
				distance = value
				best = candidate
	return best


var _pursuit_id: int = 0 ## 低压力追敌站位缓存。
var _pursuit_goal: Vector2 = Vector2.ZERO
var _pursuit_left: float = 0.0
var _decision_delta: float = 0.0 ## 真实决策间隔。
var _pursuit_stall: float = 0.0 ## 追敌失进展恢复。
var _pursuit_anchor: Vector2 = Vector2(INF, INF)
var _blocked_enemy_id: int = 0
var _blocked_left: float = 0.0
var _blocked_point: Vector2 = Vector2.ZERO
var _blocked_goal: Vector2 = Vector2(INF, INF) ## 停滞时正要去的站位。

## 六名及以下余敌主动清场；更多敌人看局部压力，迫近伤害仍优先避险。
func _has_low_combat_pressure() -> bool:
	if _position_risk(_target.global_position, 0.65) >= 0.7:
		return false
	var enemies: Array[Enemy] = _scan_enemies()
	if enemies.size() <= 6:
		return not enemies.is_empty()
	var nearby: int = 0
	for enemy: Enemy in enemies:
		var distance: float = _target.global_position.distance_to(enemy.global_position)
		if enemy is Boss and distance < 260.0:
			return false
		if distance < 120.0 and _point_line_clear(_target.global_position, enemy.global_position):
			nearby += 1
	return nearby < 4

## 强化进攻仅在有生命余量或护盾、且短期没有迫近伤害时启用。
func _has_empowered_offense() -> bool:
	## 孤注零血行动期间免疫伤害、击杀还能续时：全力进攻，躲避只会白白耗掉时间。
	if _in_last_stand():
		return true
	var active: bool = _target.sprint_time_left > 0.0 if _target.role_id == "kingslayer" else _target.form_buff_time_left > 0.0
	return active and (_target.current_hp >= 2 or _target.shield_cells >= 1) and _position_risk(_target.global_position, 0.45) < 0.7

## 孤注II的零血行动是否正在进行（只有弑君者带该系列，其余角色恒为 false）。
func _in_last_stand() -> bool:
	return is_instance_valid(_target) and _target.is_last_stand_active()

## 沿八个攻击轴选择可达站位；近战刀光可穿墙，身体寻路仍避墙。
func _pursue_enemy_move(enemy: Enemy, attack_distance: float) -> Vector2:
	if _grid == null:
		_build_grid()
	if _grid == null:
		return _toward(enemy.global_position, attack_distance)
	var id: int = enemy.get_instance_id()
	if id != _pursuit_id or _target.global_position.distance_to(_pursuit_anchor) >= 4.0:
		_pursuit_anchor = _target.global_position
		_pursuit_stall = 0.0
	else:
		_pursuit_stall += _decision_delta
	if _pursuit_stall >= 1.5:
		_blocked_enemy_id = id
		_blocked_left = 3.0
		_blocked_point = _target.global_position
		_blocked_goal = _pursuit_goal ## 走不到的那个站位本身也要避开，否则"保持原站位"加分会把它再选回来。
		_pursuit_stall = 0.0
		_pursuit_left = 0.0
		_repath_timer = 0.0
	if id != _pursuit_id or _pursuit_left <= 0.0 or enemy.global_position.distance_to(_pursuit_goal) > attack_distance + 30.0:
		## 同一目标重选站位时偏向原落点：隔墙目标的两侧站位代价接近，旧逻辑每 0.6 秒可能来回换边（来回踱步）。
		var blocked: bool = _blocked_left > 0.0 and id == _blocked_enemy_id
		var keep_goal: bool = id == _pursuit_id and not blocked and _firing_position_valid(_pursuit_goal, enemy)
		var previous_goal: Vector2 = _pursuit_goal
		_pursuit_id = id
		_pursuit_left = 1.0
		var from: Vector2i = _nearest_open(_target.global_position)
		var best: float = INF
		var found: bool = false
		for radius: float in [attack_distance, attack_distance * 0.75, attack_distance * 1.15]:
			for index: int in range(8):
				var direction: Vector2 = Vector2.from_angle(float(index) * PI / 4.0)
				var point: Vector2 = enemy.global_position - direction * radius
				var cell: Vector2i = _nearest_open(point)
				var grid_point: Vector2 = _grid.get_point_position(cell)
				if point.distance_to(grid_point) > 12.0 or not _segment_clear(grid_point, point) or not _firing_position_valid(point, enemy):
					continue
				var risk: float = _position_risk(point, 0.4)
				if risk >= 0.8:
					continue
				var path: PackedVector2Array = _grid.get_point_path(from, cell)
				if path.is_empty():
					continue
				var cost: float = _target.global_position.distance_to(path[0]) + absf(radius - attack_distance) * 0.5 + risk * 48.0
				if blocked and (point.distance_to(_blocked_point) < 24.0 or point.distance_to(_blocked_goal) < 20.0):
					cost += 80.0
				elif keep_goal and point.distance_to(previous_goal) < 20.0:
					cost -= 40.0
				for step: int in range(1, path.size()):
					cost += path[step - 1].distance_to(path[step])
				if cost < best:
					best = cost
					_pursuit_goal = point
					found = true
		if not found:
			# 寻找离敌最近的可达落点，不在空路径上永久停步。
			for y: int in range(_grid.region.position.y, _grid.region.end.y):
				for x: int in range(_grid.region.position.x, _grid.region.end.x):
					var cell: Vector2i = Vector2i(x, y)
					if _grid.is_point_solid(cell):
						continue
					var point: Vector2 = _grid.get_point_position(cell)
					if not _firing_position_valid(point, enemy):
						continue
					var cost: float = point.distance_to(_target.global_position) + absf(point.distance_to(enemy.global_position) - attack_distance) * 0.5
					if cost >= best or _position_risk(point, 0.4) >= 0.8 or _grid.get_point_path(from, cell).is_empty():
						continue
					best = cost
					_pursuit_goal = point
					found = true
		if not found:
			return _wall_slide_direction(_target.global_position.direction_to(enemy.global_position))
	return _toward(_pursuit_goal, 3.0)

## 子弹通路：默认与 World 直线一致；碎骨在"优势枪位"下覆写为可穿内障（与 Bullet 的实际放行一致）。
func _shot_path_clear(a: Vector2, b: Vector2) -> bool:
	return _point_line_clear(a, b)

## A reachable firing tile must also match the actual snapped projectile directions.
func _firing_position_valid(point: Vector2, enemy: Enemy) -> bool:
	if _target.role_id == "kingslayer":
		return true
	var offset: Vector2 = enemy.global_position - point
	if offset.length() < 32.0 or offset.length() > 260.0 or not _shot_path_clear(point, enemy.global_position):
		return false
	var direction: Vector2 = _target.snap_attack_direction(offset)
	var radius: float = enemy.config.collision_radius if enemy.config != null else 5.0
	if _target.role_id == "skullshatterer":
		for angle: float in [-8.0, 0.0, 8.0]:
			if absf(offset.cross(direction.rotated(deg_to_rad(angle)))) <= radius + 2.0:
				return true
		return false
	return absf(offset.cross(direction)) <= radius * 0.75

## 重试时清空导航和输入，显式绑定保持不变。
func reset_brain() -> void:
	_pursuit_id = 0
	_pursuit_left = 0.0
	_pursuit_stall = 0.0
	_pursuit_anchor = Vector2(INF, INF)
	_blocked_enemy_id = 0
	_blocked_left = 0.0
	_blocked_goal = Vector2(INF, INF)
	_steer_clock = 0.0
	_follow_running = false
	_spacing_active = false
	_steer_hold_until = 0.0
	_steer_changes.clear()
	_steer_direction = Vector2.ZERO
	_steer_changed_at = -INF
	_slide_last = Vector2.ZERO
	_toward_stall = 0.0
	_force_path_left = 0.0
	_pickup_ignore.clear()
	_pickup_contact_id = 0
	_pickup_contact = 0.0
	_pickup_commit_id = 0
	_clear_ai_inputs()
	_target = target_body as SquadActor
	_grid = null
	_path.clear()
	_path_index = 0
	_repath_timer = 0.0
	_last_goal = Vector2(INF, INF)
	_risk_frame = -1
	_shared_risk_frame = -1 ## 共享风险名单一并作废，重置后的首次判断重新扫描。
	_scan_frame = -1
	_motion_last = Vector2.ZERO
	cover_active = false
	_cover_left = 0.0
	_cover_retry = 0.0
	cover_seek_count = 0
	cover_reached_count = 0
	_cover_reached = false
	cover_los_blocked_frames = 0
## 预测扫描每物理帧最多一次，避免每个候选方向递归整棵场景树。
var _risk_frame: int = -1
var _projectile_cache: Array[Node2D] = []
var _bomb_cache: Array[BombMarker] = []
var _telegraph_cache: Array[Floor2Telegraph] = []
var _laser_cache: Array[Node] = [] ## 第三章预警和实射共用激光自身预测。
var _exploding_cache: Array[Enemy] = []
var _motion_last: Vector2 = Vector2.ZERO
var _motion_hold: float = 0.0

## 整棵场景树的风险扫描每物理帧只做一次、全队 AI 共用（三名队员各扫一遍曾是大批敌人同屏时的主要开销）。
static var _shared_risk_frame: int = -1 ## 共享风险名单所在物理帧。
static var _shared_risk_scene: int = 0 ## 共享名单所属场景实例（同帧换场景时重扫）。
static var _shared_projectiles: Array[Node2D] = [] ## 共享：真实弹体。
static var _shared_bombs: Array[BombMarker] = [] ## 共享：追踪爆炸标记。
static var _shared_telegraphs: Array[Floor2Telegraph] = [] ## 共享：第二层预警。
static var _shared_lasers: Array[Node] = [] ## 共享：第三章激光。
static var _shared_exploding: Array[Enemy] = [] ## 共享：正在爆炸的敌人。

## 缓存真实弹体、追踪爆炸和已死亡正在爆炸的敌人；同帧同场景直接取共享名单（只读使用，换帧换成新数组）。
func _refresh_risk_sources() -> void:
	var frame: int = Engine.get_physics_frames()
	if frame == _risk_frame:
		return
	_risk_frame = frame
	var scene: Node = get_tree().current_scene
	var scene_id: int = scene.get_instance_id() if scene != null else 0
	if frame != _shared_risk_frame or scene_id != _shared_risk_scene:
		_shared_risk_frame = frame
		_shared_risk_scene = scene_id
		_shared_projectiles = []
		_shared_bombs = []
		_shared_telegraphs = []
		_shared_lasers = []
		_shared_exploding = []
		_collect_risk_sources(get_tree(), scene)
		for node: Node in get_tree().get_nodes_in_group(&"chapter3_hazard"):
			if node.has_method("ai_danger_at") and not node.is_queued_for_deletion():
				_shared_lasers.append(node)
		for node: Node in get_tree().get_nodes_in_group(&"floor2_hazard"):
			var hazard: Floor2Telegraph = node as Floor2Telegraph
			if hazard != null and not hazard.is_queued_for_deletion() and hazard.damage > 0 and is_instance_valid(hazard.source) and not hazard.source.is_dead and not hazard.source.is_queued_for_deletion():
				_shared_telegraphs.append(hazard)
		for node: Node in get_tree().get_nodes_in_group(&"enemy"):
			var enemy: Enemy = node as Enemy
			if enemy != null and enemy.is_exploding and not enemy.is_queued_for_deletion():
				_shared_exploding.append(enemy)
	_projectile_cache = _shared_projectiles
	_bomb_cache = _shared_bombs
	_telegraph_cache = _shared_telegraphs
	_laser_cache = _shared_lasers
	_exploding_cache = _shared_exploding

## 弹体与庞贝追踪爆炸可挂在敌人或容器下：按各自登记的组收集，只取当前场景内、
## 自身与上级都未待释放的实例（与旧的整树递归同一结果，大批单位同屏时不再逐节点遍历）。
## C01：反射后的 RangedBullet 是友方弹，按真实阵营过滤——名单每物理帧重建，弹体中途翻面下一帧自然恢复；
## BossBullet 没有反射概念，保持全收。
static func _collect_risk_sources(tree: SceneTree, scene: Node) -> void:
	if scene == null:
		return
	for group: StringName in [&"enemy_bullet", &"boss_bullet"]:
		for node: Node in tree.get_nodes_in_group(group):
			if node is RangedBullet and not (node as RangedBullet).is_hostile_flight():
				continue
			if (node is RangedBullet or node is BossBullet) and _live_in_scene(node, scene):
				_shared_projectiles.append(node as Node2D)
	for node: Node in tree.get_nodes_in_group(&"bomb_marker"):
		var bomb: BombMarker = node as BombMarker
		if bomb != null and not bomb._exploded and bomb.damage > 0 and _live_in_scene(bomb, scene):
			_shared_bombs.append(bomb)

## 节点位于 scene 之下（或就是 scene），且沿途没有待释放的节点。
static func _live_in_scene(node: Node, scene: Node) -> bool:
	var cursor: Node = node
	while cursor != null:
		if cursor.is_queued_for_deletion():
			return false
		if cursor == scene:
			return true
		cursor = cursor.get_parent()
	return false

## 通用风险以真实敌人速度、碰撞半径和弹道最近点计算。
## 台上不吃近身风险（与逐个敌人判断等价，提到循环外只读一次）；查询点在本人附近时只看附近敌人。
func _position_risk(point: Vector2, horizon: float = 0.45, motion: Vector2 = Vector2.ZERO) -> float:
	_refresh_risk_sources()
	var risk: float = 0.0
	var elevated: bool = _target.get("is_elevated") == true
	if not elevated:
		## 敌人位置/速度/接触半径/权重每帧打成紧凑表，几十个敌人逐个读属性曾是安全走位的主要开销。
		var table: RiskTable = _risk_table(point)
		var lead: float = minf(horizon, 0.2)
		var predicted_self: Vector2 = point + motion * lead
		for index: int in range(table.positions.size()):
			var distance: float = predicted_self.distance_to(table.positions[index] + table.velocities[index] * lead)
			var contact: float = table.contacts[index]
			var influence: float = contact + 22.0
			if distance < influence and _point_line_clear(point, table.positions[index]):
				risk += pow(maxf(0.0, (influence - distance) / maxf(influence - contact, 1.0)), 2.0) * table.weights[index]
	for enemy: Enemy in _exploding_cache:
		if not is_instance_valid(enemy) or enemy.config == null:
			continue
		if point.distance_to(enemy.global_position) < enemy.config.explode_radius + 8.0 and _point_line_clear(point, enemy.global_position):
			risk += 6.0
	for projectile: Node2D in _projectile_cache:
		if not is_instance_valid(projectile) or projectile.is_queued_for_deletion():
			continue
		var heading: Vector2 = projectile.get("direction")
		var speed: float = float(projectile.get("speed"))
		var relative: Vector2 = projectile.global_position - point
		var relative_speed: Vector2 = heading * speed - motion
		var time: float = clampf(-relative.dot(relative_speed) / maxf(relative_speed.length_squared(), 1.0), 0.0, horizon)
		var closest: float = (relative + relative_speed * time).length()
		if closest < 16.0 and _point_line_clear(projectile.global_position, projectile.global_position + heading * speed * time):
			risk += (1.0 - closest / 16.0) * 4.0 * (1.0 - time / maxf(horizon + 0.15, 0.15))
	for hazard: Floor2Telegraph in _telegraph_cache:
		if _target.get("is_elevated") == true and is_instance_valid(hazard) and (hazard.sector_angle > 0.0 or hazard.lane_length > 0.0):
			continue
		if is_instance_valid(hazard) and hazard._remaining <= horizon + 0.15 and hazard._contains_target(point + motion * maxf(hazard._remaining, 0.0)):
			risk += 5.0
	for bomb: BombMarker in _bomb_cache:
		if is_instance_valid(bomb) and bomb._timer <= horizon + 0.2 and (point + motion * maxf(minf(bomb._timer, horizon), 0.0)).distance_to(bomb.global_position) <= bomb.blast_radius + 6.0:
			risk += 6.0
	risk += chapter3_laser_risk(_laser_cache, point, motion, horizon)
	return risk

const RISK_NEAR_QUERY: float = 80.0 ## 查询点离本人不超过此距离（px）才用附近名单。
const RISK_NEAR_RADIUS: float = 280.0 ## 附近名单半径：接触半径+22（≤约60）+双方0.2秒预测位移（各≤约60）再加查询偏移80，留足余量。
var _near_frame: int = -1 ## 附近名单所在物理帧。
var _near_origin: Vector2 = Vector2(INF, INF) ## 附近名单的圆心（建名单时本人位置）。
var _near_source: Array[Enemy] = [] ## 建附近名单时用的完整名单（名单重扫即重建）。
var _near_enemies: Array[Enemy] = [] ## 本帧本人周围 RISK_NEAR_RADIUS 内的敌人。

## 近身风险要看的敌人：远处查询用完整名单；本人附近的查询（安全走位每帧十几次）只看半径内的敌人，
## 名单外的敌人离查询点超过任何接触影响距离，结果与逐个检查完全一致。
func _risk_enemies(point: Vector2) -> Array[Enemy]:
	var all: Array[Enemy] = _scan_enemies()
	var origin: Vector2 = _target.global_position
	if point.distance_to(origin) > RISK_NEAR_QUERY:
		return all
	var frame: int = Engine.get_physics_frames()
	if frame != _near_frame or not is_same(all, _near_source) or origin.distance_to(_near_origin) > 1.0:
		_near_frame = frame
		_near_source = all
		_near_origin = origin
		_near_enemies = []
		for enemy: Enemy in all:
			if enemy.global_position.distance_squared_to(origin) <= RISK_NEAR_RADIUS * RISK_NEAR_RADIUS:
				_near_enemies.append(enemy)
	return _near_enemies

## 近身风险用的敌人紧凑表：与名单一一对应的位置、速度、接触半径与威胁权重。
class RiskTable:
	var source: Array[Enemy] = [] ## 建表所用名单（名单换了就重建）。
	var frame: int = -1 ## 建表所在物理帧。
	var positions: PackedVector2Array = PackedVector2Array() ## 敌人位置。
	var velocities: PackedVector2Array = PackedVector2Array() ## 敌人速度。
	var contacts: PackedFloat32Array = PackedFloat32Array() ## 接触半径：无配置17，否则 max(12, 碰撞半径+8)。
	var weights: PackedFloat32Array = PackedFloat32Array() ## 快速小型×1.35、精英×1.4。

	## 按名单重建。
	func build(list: Array[Enemy], at_frame: int) -> void:
		source = list
		frame = at_frame
		positions.resize(list.size())
		velocities.resize(list.size())
		contacts.resize(list.size())
		weights.resize(list.size())
		for index: int in range(list.size()):
			var enemy: Enemy = list[index]
			positions[index] = enemy.global_position
			velocities[index] = enemy.velocity
			contacts[index] = 17.0 if enemy.config == null else maxf(12.0, enemy.config.collision_radius + 8.0)
			var weight: float = 1.0
			if enemy.config != null:
				weight = 1.35 if enemy.config.enemy_type == EnemyConfig.EnemyType.FAST_SMALL else 1.0
				weight *= 1.4 if enemy.config.is_elite else 1.0
			weights[index] = weight

var _near_table: RiskTable = RiskTable.new() ## 附近名单的紧凑表。
var _all_table: RiskTable = RiskTable.new() ## 完整名单的紧凑表。

## 查询点对应名单的紧凑表（同帧同名单复用）。
func _risk_table(point: Vector2) -> RiskTable:
	var list: Array[Enemy] = _risk_enemies(point)
	var table: RiskTable = _near_table if is_same(list, _near_enemies) else _all_table
	var frame: int = Engine.get_physics_frames()
	if table.frame != frame or not is_same(table.source, list):
		table.build(list, frame)
	return table

## 一条World射线判断攻击是否被实际掩体挡住。
func _point_line_clear(a: Vector2, b: Vector2) -> bool:
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(a, b, 1)
	AI_COUNTERS.add_ray()
	return _target.get_world_2d().direct_space_state.intersect_ray(query).is_empty()

## 受击威胁选择方向；兼顾目标、短期运动预测与墙角逃生空间。
func _safe_motion(preferred: Vector2, speed: float, horizon: float = 0.35) -> Vector2:
	var candidates: Array[Vector2] = [Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP, Vector2(0.7071, 0.7071), Vector2(-0.7071, 0.7071), Vector2(0.7071, -0.7071), Vector2(-0.7071, -0.7071)]
	if preferred.length_squared() > 0.01:
		candidates.append(preferred.normalized())
	var best: Vector2 = Vector2.ZERO
	var best_score: float = -INF
	var last_score: float = -INF
	for direction: Vector2 in candidates:
		var motion: Vector2 = direction * speed
		var endpoint: Vector2 = _target.global_position + motion * horizon
		if direction != Vector2.ZERO and not _segment_clear(_target.global_position, _target.global_position + direction * 15.0):
			continue
		var risk: float = _position_risk(_target.global_position, horizon, motion)
		risk += _position_risk(endpoint, 0.15) * 0.6
		var score: float = -risk * 4.0 + direction.dot(preferred.normalized()) * 1.4
		if direction != Vector2.ZERO:
			if not _segment_clear(_target.global_position, endpoint):
				score -= 2.5
			if not _segment_clear(endpoint, endpoint + direction * 16.0):
				score -= 0.8
			## 惯性加分只在确实想移动时给：想站定（偏好为零）时惯性会让角色沿旧方向一直漂移，
			## 随后被距离分支拉回 = 来回抽搐；风险相同则站定（零向量排在候选首位）。
			if preferred.length_squared() > 0.01:
				score += direction.dot(_motion_last) * 0.75
		if direction != Vector2.ZERO and direction.is_equal_approx(_motion_last):
			last_score = score
		if score > best_score:
			best_score = score
			best = direction
	## 选向迟滞：整片区域都危险时（爆圈里各方向风险相近），候选分数只差零点几就逐帧横跳；
	## 上一帧的方向仍可走且分数差不到0.8就继续沿它撤离，明显更安全的方向仍会立即接管。
	## 想站定且无明显风险时不套用（否则又会沿旧方向漂移）。
	if last_score > -INF and last_score >= best_score - 0.8 and (preferred.length_squared() > 0.01 or best_score < -2.0):
		best = _motion_last
	_motion_last = best
	return best

## 伙伴倒地时先判断附近敌人与爆炸，危险现场不可直接开始救援。
func _can_rescue(partner: SquadActor) -> bool:
	if partner == null or not partner.is_downed:
		return false
	if _position_risk(partner.global_position, 0.6) > 0.7:
		return false
	for enemy: Enemy in _scan_enemies():
		if enemy.global_position.distance_to(partner.global_position) < 40.0 and _point_line_clear(enemy.global_position, partner.global_position):
			return false
	return true

## 目标评分包含远程/快速/精英威胁与队友正在受攻击的位置。
func _enemy_priority(enemy: Enemy, partner: SquadActor = null) -> float:
	var distance: float = _target.global_position.distance_to(enemy.global_position)
	var weight: float = 1.0
	if enemy.config != null:
		match enemy.config.enemy_type:
			EnemyConfig.EnemyType.RANGED:
				weight = 2.0
			EnemyConfig.EnemyType.FAST_SMALL:
				weight = 1.8 if distance < 100.0 else 1.1
			EnemyConfig.EnemyType.BOMBER:
				weight = 1.35
			EnemyConfig.EnemyType.BOSS:
				weight = 1.4
		weight *= 1.35 if enemy.config.is_elite else 1.0
	if partner != null and enemy.global_position.distance_to(partner.global_position) < 45.0:
		weight *= 1.65
	if enemy.get_meta(&"battle_priority", false):
		weight *= 2.4
	var stalled_penalty: float = 1000.0 if _blocked_left > 0.0 and enemy.get_instance_id() == _blocked_enemy_id else 0.0
	## 隔墙敌人降低优先级：有可见敌人时不再盯着墙后的敌人来回找路。
	if not _point_line_clear(_target.global_position, enemy.global_position):
		weight /= 1.8
	return distance / weight + stalled_penalty
## 掩体计数来自真实选点与World射线，可供训练统计而非测试专用决策。
var cover_seek_count: int = 0
var cover_reached_count: int = 0
var _cover_reached: bool = false
var cover_los_blocked_frames: int = 0
var cover_active: bool = false
var cover_goal: Vector2 = Vector2.ZERO
var _cover_left: float = 0.0
var _cover_retry: float = 0.0

## 低血量或密集弹幕时短暂找附近可达掩体，之后恢复输出避免永久躲藏。
func _cover_move() -> Vector2:
	_refresh_risk_sources()
	var shooters: Array[Enemy] = []
	for enemy: Enemy in _scan_enemies():
		if enemy.config != null and (enemy.config.enemy_type == EnemyConfig.EnemyType.RANGED or enemy.config.enemy_type == EnemyConfig.EnemyType.BOSS) and enemy.global_position.distance_to(_target.global_position) < 260.0:
			shooters.append(enemy)
	if shooters.is_empty() or _has_low_combat_pressure() or _has_empowered_offense():
		cover_active = false
		return Vector2.ZERO
	# 眼前Boss可在短窗击败且没有迫近伤害时，恢复输出，避免反复躲藏延长消耗战。
	if shooters.size() == 1 and shooters[0] is Boss and _position_risk(_target.global_position, 0.55) < 0.7 and _point_line_clear(_target.global_position, shooters[0].global_position):
		if shooters[0].current_hp <= _target.estimate_threat_damage(shooters[0].global_position, 1.5):
			cover_active = false
			return Vector2.ZERO
	if cover_active and _cover_left <= 0.0:
		cover_active = false
		_cover_retry = 3.0
	if not cover_active and _cover_retry <= 0.0 and (_target.current_hp <= 1 or _projectile_cache.size() >= 4 or _position_risk(_target.global_position, 0.55) > 2.0):
		_cover_retry = 0.8
		if _grid == null:
			_build_grid()
		if _grid != null:
			var best_score: float = -INF
			var best_point: Vector2 = Vector2.ZERO
			var best_path_length: float = 0.0
			var from: Vector2i = _nearest_open(_target.global_position)
			for y: int in range(_grid.region.position.y, _grid.region.end.y):
				for x: int in range(_grid.region.position.x, _grid.region.end.x):
					var id: Vector2i = Vector2i(x, y)
					if _grid.is_point_solid(id):
						continue
					var point: Vector2 = _grid.get_point_position(id)
					var distance: float = point.distance_to(_target.global_position)
					if distance < 16.0 or distance > 96.0:
						continue
					var blocked: int = _cover_blockers(point, shooters)
					if blocked == 0 or _position_risk(point, 0.25) > 1.2:
						continue
					var route: PackedVector2Array = _grid.get_point_path(from, id)
					if route.is_empty():
						continue
					var route_length: float = _target.global_position.distance_to(route[0])
					for path_index: int in range(1, route.size()):
						route_length += route[path_index - 1].distance_to(route[path_index])
					var score: float = float(blocked) * 4.0 - distance / 32.0 - _position_risk(point, 0.25) * 3.0
					if score > best_score:
						best_score = score
						best_point = point
						best_path_length = route_length
			if best_score > -INF:
				cover_goal = best_point
				cover_active = true
				_cover_left = clampf(best_path_length / maxf(_target._get_effective_move_spped(), 1.0) + 0.6, 1.0, 3.0)
				cover_seek_count += 1
				_cover_reached = false
	if cover_active:
		if not _cover_reached and _target.global_position.distance_to(cover_goal) <= 9.0:
			cover_reached_count += 1
			_cover_reached = true
		if _cover_blockers(_target.global_position, shooters) > 0:
			cover_los_blocked_frames += 1
		return _toward(cover_goal, 7.0)
	return Vector2.ZERO

## 掩体必须确实阻断敌方射手到候选点的射线。
func _cover_blockers(point: Vector2, shooters: Array[Enemy]) -> int:
	var count: int = 0
	for enemy: Enemy in shooters:
		if not _point_line_clear(enemy.global_position, point):
			count += 1
	return count
## 弑君者安全普通走位保持0.18秒、0.35秒最多两次转向；迫近伤害立即解除保持。
func _stabilize_move(desired: Vector2) -> Vector2:
	var reversal: Vector2 = _hold_reversal(desired)
	if reversal != desired:
		return reversal
	if _spacing_active:
		if _steer_direction.is_zero_approx() or desired.normalized().dot(_steer_direction) < 0.99:
			_steer_changed_at = _steer_clock
		_steer_direction = desired.normalized()
		return desired
	var melee: bool = _target.role_id == "kingslayer"
	var window: float = 0.35 if melee else 0.15
	var maximum: int = 2 if melee else 3
	while not _steer_changes.is_empty() and _steer_clock - _steer_changes[0] >= window:
		_steer_changes.pop_front()
	if desired.length_squared() < 0.01:
		return Vector2.ZERO
	var direction: Vector2 = Vector2.from_angle(roundf(desired.angle() / (PI / 4.0)) * PI / 4.0)
	if _steer_direction.is_zero_approx():
		_steer_direction = direction
		_steer_changed_at = _steer_clock
		_steer_hold_until = _steer_clock + 0.18 if melee else _steer_clock
	elif direction.dot(_steer_direction) < 0.99:
		var speed: float = _actual_move_speed()
		var retained: Vector2 = _steer_direction * desired.length()
		var retained_safe: bool = _segment_clear(_target.global_position, _target.global_position + retained * 18.0) and _position_risk(_target.global_position, 0.4, retained * speed) <= 0.7
		if _steer_changes.size() >= maximum or melee and _steer_clock < _steer_hold_until:
			if retained_safe:
				return retained
			# 安全方向已失效，立即允许新的避险或转弯方向，不能因防抖停在危险处。
			if not _segment_clear(_target.global_position, _target.global_position + desired * 15.0) or _position_risk(_target.global_position, 0.4, desired * speed) > 0.7:
				return Vector2.ZERO
		_steer_changes.append(_steer_clock)
		_steer_direction = direction
		_steer_changed_at = _steer_clock
		_steer_hold_until = _steer_clock + 0.18 if melee else _steer_clock
	return desired

## 反向防抖：刚换到的方向不到 REVERSAL_HOLD 秒就要掉头（含"停一帧再掉头"）时，
## 只要原方向仍无墙、无迫近伤害就继续走完这一小段——两个决策分支在边界上来回切换是"抽搐"的主要来源。
## 原方向不安全时立即放行，避险优先。返回 desired 表示不干预。
func _hold_reversal(desired: Vector2) -> Vector2:
	if desired.length_squared() < 0.01 or _steer_direction.is_zero_approx():
		return desired
	if desired.normalized().dot(_steer_direction) >= -0.5 or _steer_clock - _steer_changed_at >= REVERSAL_HOLD:
		return desired
	var retained: Vector2 = _steer_direction * desired.length()
	if not _segment_clear(_target.global_position, _target.global_position + retained * 18.0):
		return desired
	if _position_risk(_target.global_position, 0.4, retained * _actual_move_speed()) > 0.7:
		return desired
	return retained

const REVERSAL_HOLD: float = 0.25 ## 掉头前原方向至少保持的秒数（普通转向仍按各角色原保持窗口）。
var _steer_changed_at: float = -INF ## 最近一次采用新方向的时刻。

## 正式阵型允许调整队距，原型仍沿用原角色默认值。
func _cohesion_limit(role: String) -> float:
	return float(squad_manager.call("get_cohesion_limit", role)) if squad_manager != null and squad_manager.has_method("get_cohesion_limit") else (180.0 if role == "w" else 170.0)


## 激光早期预警也预测到实际发射后，风险几何只由激光自身提供。
static func chapter3_laser_risk(sources: Array[Node], point: Vector2, motion: Vector2, horizon: float) -> float:
	var risk: float = 0.0
	for source: Node in sources:
		if not is_instance_valid(source) or source.is_queued_for_deletion():
			continue
		var lookahead: float = maxf(horizon, 0.8)
		var warning: Variant = source.get("warning_duration")
		var elapsed: Variant = source.get("_elapsed")
		if warning != null and elapsed != null:
			lookahead = maxf(lookahead, float(warning) - float(elapsed) + 0.6)
		risk += float(source.call("ai_danger_at", point, motion, lookahead))
	return risk


## 单人托管和三名队友使用同一横向脱线选择；无威胁时不干扰战术走位。
static func chapter3_laser_escape(actor: Node2D, preferred: Vector2, speed: float) -> Dictionary:
	var sources: Array[Node] = []
	for source: Node in actor.get_tree().get_nodes_in_group(&"chapter3_hazard"):
		if source.has_method("ai_danger_at") and not source.is_queued_for_deletion():
			sources.append(source)
	var point: Vector2 = actor.global_position
	var standing: float = chapter3_laser_risk(sources, point, Vector2.ZERO, 0.8)
	var moving: float = chapter3_laser_risk(sources, point, preferred * speed, 0.8)
	if standing <= 0.0 and moving <= 0.0:
		return {"active": false, "move": preferred}
	var side: Vector2 = Vector2.ZERO
	for source: Node in sources:
		## 该组现在同时装了激光与炮弹（C05）：炮弹没有 warning_duration/_elapsed，
		## 不能直接 float(null)，否则每帧刷 SCRIPT ERROR 并把整段避险算坏。
		var source_horizon: float = 1.0
		var warning: Variant = source.get("warning_duration")
		var elapsed: Variant = source.get("_elapsed")
		if warning != null and elapsed != null:
			source_horizon = maxf(1.0, float(warning) - float(elapsed) + 0.6)
		var source_motion: Vector2 = Vector2.ZERO if standing > 0.0 else preferred * speed
		if float(source.call("ai_danger_at", point, source_motion, source_horizon)) > 0.0 and source.has_method("ai_escape_direction"):
			side += source.call("ai_escape_direction", point) as Vector2
	side = side.normalized()
	var retained: Vector2 = actor.get_meta(&"caster_laser_evade", Vector2.ZERO) as Vector2
	var best: Vector2 = Vector2.ZERO
	var best_score: float = -INF
	var candidates: Array[Vector2] = [Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP, Vector2(1, 1).normalized(), Vector2(-1, 1).normalized(), Vector2(1, -1).normalized(), Vector2(-1, -1).normalized()]
	for direction: Vector2 in candidates:
		var motion: Vector2 = direction * speed
		var endpoint: Vector2 = point + motion * 0.35
		if not direction.is_zero_approx() and not chapter3_escape_corridor_clear(actor, point, endpoint):
			continue
		var future_risk: float = chapter3_laser_risk(sources, point, motion, 0.8)
		var endpoint_risk: float = chapter3_laser_risk(sources, endpoint, Vector2.ZERO, 0.8) if standing <= 0.0 else 0.0
		var score: float = -future_risk * 4.0 - endpoint_risk * 8.0 + absf(direction.dot(side)) * 2.0 + direction.dot(side) * 0.2 + direction.dot(retained) * 1.0
		if standing <= 0.0:
			score += direction.dot(preferred.normalized()) * 0.5
		if score > best_score:
			best_score = score
			best = direction
	actor.set_meta(&"caster_laser_evade", best)
	return {"active": true, "move": best}


## 使用角色真实碰撞形状扫过完整逃生段，避免射线漏掉墙角或高台。
static func chapter3_escape_corridor_clear(actor: Node2D, start: Vector2, endpoint: Vector2) -> bool:
	var shape_node: CollisionShape2D = actor.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape_node == null or shape_node.shape == null:
		return false
	var body: CollisionObject2D = actor as CollisionObject2D
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = shape_node.shape
	query.transform = Transform2D(0.0, start + shape_node.position)
	query.motion = endpoint - start
	query.collision_mask = body.collision_mask if body != null else 17
	query.collide_with_areas = false
	if body != null:
		query.exclude = [body.get_rid()]
	var fractions: PackedFloat32Array = actor.get_world_2d().direct_space_state.cast_motion(query)
	return fractions.is_empty() or fractions[0] >= 0.99
