## ===== 第五层关底：博士战场适配（固定七波 + 博士部署 + 门伤害胜负 + 中央红门两轮 + 百夫长驰援） =====
## 只挂在 c5_boss 场景的 WaveSpawner；普通第五层房间、商店、事件仍用 Chapter5Battle。
## 胜负：博士生命（首次攻陷不同蓝门扣血，小门10%、中央40%）归零立即结束，不要求清敌；七波清完不胜利；
##   全员倒地沿正式规则结束本局，博士死亡与倒地同帧时失败优先（推迟一帧复核）。
## 占领需求恒定：小蓝门10、中央 Blue6 40，不受普通“最后一门”加需求覆盖。
## 中央 Red2 每次自然援军执行2轮既有支援抽取（每轮独立判定系列/复制/扩编）；其余门保持单轮。
## 路线网络：场景 RouteNetwork 折线走廊供我方普通援军与敌方编队行军；含猎犬或空中单位的编队与Boss集团不受限。
extends Chapter5Battle
class_name Chapter5DoctorBattle

const CENTURION_TEMPLATE: String = "c5_centurion_ally13" ## 百夫长 + 4大剑手 + 2射手 + 2术士（ID沿用旧人数）。
const CENTURION_ALLY: Script = preload("res://scene/chapter5/chapter5_centurion_ally.gd") ## 地火、回旋斩、三道旋风。
const CENTRAL_RED: String = "Red2" ## 两轮自然援军的中央红门。
const CENTRAL_ROUNDS: int = 2 ## 中央红门每次自然援军的抽取轮数。

const AVENUE: Array[String] = ["avenue_west", "avenue_mid", "avenue_east"] ## 中央援军依次建立的街道据点。
const AVENUE_GATES: Array = [["Blue0", "Blue3"], ["Blue1", "Blue2"], ["Blue5", "Blue4"]] ## 各据点上下分兵目标（先北后南）。
const LANE_SPAWN: float = 40.0 ## 中央红门上下两路的出生纵向偏移（门高十格）。
const LANE_OFFSET: float = 28.0 ## 上下两路沿街道检查点的纵向错开，避免同批队伍汇成一团。
const HOLD_REACH: float = 112.0 ## 百夫长走到大道尽头后的镇守迎敌半径；目标须站在大道上或紧贴大道。
const ENGAGE_REACH: float = 72.0 ## 百夫长行军途中前方这段距离内有敌人才转入迎战。
const ENGAGE_BEHIND: float = 24.0 ## 行军途中身后超过此距离的敌人不回头，交给成员边走边打。
const LEG_ARRIVAL: float = 24.0 ## 行军锚离路点这么近就算走完这一段。
const ROAD_REACH: float = 24.0 ## 敌人离最近大道格不超过此距离才算百夫长可接敌。
const STALL_SECONDS: float = 3.0 ## 百夫长行军中整队中心这么久几乎不动即重置锚点与路径。
const PERF_INTERVAL_MS: int = 5000 ## 开发期性能日志的写入间隔（真实毫秒）。
const RETURNED_STANDARD_OFFSET: Vector2 = Vector2(40, 0) ## 交还断旗后开场战旗立在开局站位前方的偏移。

var _centurion_routes: RefCounted = null ## 百夫长与八名卫队共用的专用大道导航。
var _avenue_arrivals: Array[int] = [0, 0, 0] ## 每处两队侧攻、一队继续推进，门权与在途人数会跳过已足额目标。
var _central_lanes: int = 0 ## 中央红门已分路的普通援军数，奇偶决定上路/下路。
var centurion_unsticks: int = 0 ## 百夫长行军卡住后重置锚点的次数（测试/审计）。
var centurion_pending: bool = false ## 百夫长已请求、等待预算整批入场。
var centurion_unit: WeakRef = null ## 已入场的百夫长编队。
var _authored_support_intervals: Dictionary = {} ## 门节点编写的自然援军间隔。
var central_round_requests: int = 0 ## 中央红门自然援军请求次数（测试/审计）。
var _doctor_defeat_pending: bool = false ## 博士生命归零，下一帧复核失败优先后结算。
var _central_gate: String = "Blue6" ## 中央蓝门。
var _central_capture: int = 40 ## 中央蓝门占领需求。
var _small_capture: int = 10 ## 小蓝门占领需求。
var _perf_file: FileAccess = null ## 开发期性能日志；随战斗节点释放自动关闭。
var _perf_next_ms: int = 0 ## 下次写日志的真实时刻；写不了文件时置为极大值停用。
var standard_planted: bool = false ## 开场战旗已判定（交还断旗才真正立起）。
var returned_standard: WeakRef = null ## 交还断旗换来的开场战旗（测试/审计）。

## 接入第五层门战后建立博士指挥并固定占领需求。
func configure(room: Node2D, door_list: Array[Chapter4Door], tier: String, seed_value: int, room_id: String = "") -> void:
	for door: Chapter4Door in door_list:
		_authored_support_intervals[door.gate_id] = door.support_interval
	super.configure(room, door_list, tier, seed_value, room_id)
	if attach_doctor("boss") != null:
		_central_gate = str(doctor.ledger.roster.gates.get("central_gate", _central_gate))
		_central_capture = int(doctor.ledger.roster.gates.get("central_capture", _central_capture))
		_small_capture = int(doctor.ledger.roster.gates.get("small_capture", _small_capture))
		doctor.doctor_defeated.connect(_on_doctor_defeated)
	_refresh_capture_requirements()

## 每帧：失败复核 -> 第五层门战流程（含博士指挥）-> 百夫长入场 -> 博士死亡复核。
## 开战即开始指挥（博士全程不露面），由父类开场流程调用 begin。
func step(delta: float) -> void:
	if completed:
		return
	_log_perf()
	if _party_failed():
		if doctor != null and doctor.active:
			doctor.stop("party_failed")
		_doctor_defeat_pending = false
	super.step(delta)
	if completed:
		return
	if not standard_planted:
		_plant_returned_standard()
	_flush_centurion()
	if _doctor_defeat_pending:
		_resolve_doctor_defeat()

## 占领需求恒定，不随剩余门数变化。
func _refresh_capture_requirements() -> void:
	for door: Chapter4Door in doors:
		if not door.initial_blue:
			continue
		var required: int = _central_capture if door.gate_id == _central_gate else _small_capture
		if door.capture_required != required:
			door.capture_required = required
			door.refresh_visual()

## 固定波调度：互斥活动批、博士部队不锁波、预算不足整批等待；七波清完与全占门都不判胜。
func _schedule_hostile_batch(delta: float) -> void:
	if not get_tree().get_nodes_in_group(&"chapter4_vehicle_wreck").is_empty():
		return
	if full_capture_hold:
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
		return
	_gap_left -= delta
	if _gap_left > 0.0:
		return
	if not response_queue.is_empty() and _dispatch_response():
		return
	if _current_wave_index < room_waves.size():
		var index: int = _current_wave_index
		_deploy_wave()
		if _batch_in_flight and _batch_kind == "wave" and doctor != null:
			doctor.on_wave_deployed(index)

## 我方援军按出生门分路；博士部署与普通敌方仍由原战术处理。
func _goal_for(unit: Chapter4Unit) -> Vector2:
	if unit.has_meta(&"centurion_ally"):
		return _centurion_avenue_goal(unit)
	if unit.team == "support":
		var source: String = str(unit.get_meta(&"doctor_support_gate", ""))
		if source == CENTRAL_RED:
			return _avenue_support_goal(unit)
		if source in ["Red0", "Red1"]:
			return _edge_support_goal(unit, source == "Red0")
	return super._goal_for(unit)

## 实例化后记录真实出生门；仅中央红门队伍获得街道检查点，不影响信标与蓝门支援。
## 中央红门普通援军轮流从门的上半/下半出生并沿上/下路行军；百夫长不分路。
func _spawn_unit(template_id: String, team_name: String, point: Vector2, source_gate_id: String = "", response_gate_id: String = "", fixed_roster: Array = [], fixed_seed: int = -1) -> Chapter4Unit:
	var nearest: Chapter4Door = null
	var lane: int = -1
	if team_name == "support":
		var distance: float = 64.0 * 64.0
		for door: Chapter4Door in doors:
			var next_distance: float = point.distance_squared_to(door.global_position + door.spawn_offset)
			if next_distance < distance:
				nearest = door
				distance = next_distance
		if nearest != null and nearest.gate_id == CENTRAL_RED and template_id != CENTURION_TEMPLATE:
			lane = _central_lanes % 2
			_central_lanes += 1
			point += Vector2(0.0, LANE_SPAWN * (-1.0 if lane == 0 else 1.0))
	var unit: Chapter4Unit = super._spawn_unit(template_id, team_name, point, source_gate_id, response_gate_id, fixed_roster, fixed_seed)
	if nearest != null and unit != null:
		unit.set_meta(&"doctor_support_gate", nearest.gate_id)
		if lane >= 0:
			unit.set_meta(&"avenue_lane", lane)
		if nearest.gate_id == CENTRAL_RED:
			_set_avenue_stage(unit, 0)
	return unit

## 按场景检查点取全局坐标，兼容地图整体位移；缺点时不返回零坐标。
func _avenue_point(stage: int) -> Vector2:
	var marker: Node2D = _room.get_node_or_null("Checkpoints/" + AVENUE[clampi(stage, 0, AVENUE.size() - 1)]) as Node2D
	return marker.global_position if marker != null else Vector2(INF, INF)

## 某队的街道检查点：上路/下路各自纵向错开，未分路的队伍取原点；路线单位再投到走廊内。
func _avenue_point_for(unit: Chapter4Unit, stage: int) -> Vector2:
	var point: Vector2 = _avenue_point(stage)
	if not point.is_finite():
		return point
	if unit.has_meta(&"avenue_lane"):
		point += Vector2(0.0, LANE_OFFSET * (-1.0 if int(unit.get_meta(&"avenue_lane")) == 0 else 1.0))
	return _on_network(point) if unit.has_meta(&"route_network") else point

## 门的身份保持稳定；门权改变只改变本次选择，不重建门节点。
func _door_by_id(id: String) -> Chapter4Door:
	for door: Chapter4Door in doors:
		if door.gate_id == id:
			return door
	return null

## 中央队伍每次只执行一段街道路线，真正抵达后才允许分兵。
func _set_avenue_stage(unit: Chapter4Unit, stage: int) -> void:
	unit.set_meta(&"avenue_stage", stage)
	unit.remove_meta(&"avenue_gate")
	var route: PackedVector2Array = PackedVector2Array()
	if stage < AVENUE.size():
		var point: Vector2 = _avenue_point_for(unit, stage)
		if point.is_finite():
			route.append(point)
	unit.set_tactical_route(route, "hold_key")

## 记录仍在向某门进发的人数，避免所有后续队伍涌向同一扇快被占完的门。
func _gate_committed_strength(gate_id: String, except: Chapter4Unit) -> float:
	var count: int = 0
	var door: Chapter4Door = _door_by_id(gate_id)
	for unit: Chapter4Unit in units:
		if unit == except or not is_instance_valid(unit) or unit.team != "support":
			continue
		var assigned: bool = str(unit.get_meta(&"avenue_gate", "")) == gate_id
		var entering: bool = door != null and unit.tactical_mode == "enter_blue" and unit.objective_position.is_equal_approx(door.global_position)
		if assigned or entering:
			count += unit.alive_members().size()
	return float(count) * CollectibleCatalog.capture_progress_per_support()

## 检查点轮换分兵：每三队保留一队继续街道主攻；上路队先攻北门、下路队先攻南门，
## 本路的门已占或在途人数足额时改攻另一扇仍有欠缺的门；未分路的队伍取欠缺更多的门。
func _avenue_branch(unit: Chapter4Unit, stage: int) -> Chapter4Door:
	var arrival: int = _avenue_arrivals[stage]
	_avenue_arrivals[stage] += 1
	if arrival % 3 == 2:
		return null
	var gates: Array = (AVENUE_GATES[stage] as Array).duplicate()
	var lane: int = int(unit.get_meta(&"avenue_lane", -1))
	if lane == 1:
		gates.reverse()
	var selected: Chapter4Door = null
	var best_need: float = 0.0
	for raw: Variant in gates:
		var door: Chapter4Door = _door_by_id(str(raw))
		if door == null or door.captured:
			continue
		var need: float = float(door.capture_required) - door.support_progress - _gate_committed_strength(door.gate_id, unit)
		if need <= 0.0:
			continue
		if lane >= 0:
			return door
		if need > best_need:
			selected = door
			best_need = need
	return selected

## 中央红门：街道控点 -> 上下分兵或继续下一控点 -> 中央蓝门；已占/在途足额门不重复添兵。
func _avenue_support_goal(unit: Chapter4Unit) -> Vector2:
	var stage: int = int(unit.get_meta(&"avenue_stage", 0))
	var assigned: String = str(unit.get_meta(&"avenue_gate", ""))
	if not assigned.is_empty():
		var flank: Chapter4Door = _door_by_id(assigned)
		if flank != null and not flank.captured:
			return _support_gate_goal(unit, flank)
		stage += 1
		_set_avenue_stage(unit, stage)
	unit.advance_checkpoints()
	if unit.checkpoints_pending():
		unit.tactical_mode = "checkpoints"
		unit.objective_position = unit.checkpoint_route[unit.checkpoint_index]
		unit.priority_target = null
		return unit.objective_position
	if stage < AVENUE.size():
		var branch: Chapter4Door = _avenue_branch(unit, stage)
		if branch != null:
			unit.set_meta(&"avenue_gate", branch.gate_id)
			return _support_gate_goal(unit, branch)
		_set_avenue_stage(unit, stage + 1)
		return _avenue_support_goal(unit)
	var central: Chapter4Door = _door_by_id(_central_gate)
	if central != null and not central.captured:
		return _support_gate_goal(unit, central)
	return _hold_avenue(unit, _avenue_point_for(unit, AVENUE.size() - 1))

## 侧面红门直接沿地图上/下缘攻蓝门，不为近处内部蓝门偏离边路。
func _edge_support_goal(unit: Chapter4Unit, north: bool) -> Vector2:
	var ids: Array[String] = []
	ids.assign(["Blue0", "Blue1", "Blue5"] if north else ["Blue3", "Blue4"])
	var selected: Chapter4Door = null
	var best: float = INF
	for id: String in ids:
		var door: Chapter4Door = _door_by_id(id)
		if door == null or door.captured:
			continue
		var distance: float = unit.center().distance_squared_to(door.global_position)
		if distance < best:
			best = distance
			selected = door
	if selected != null:
		return _support_gate_goal(unit, selected)
	var central: Chapter4Door = _door_by_id(_central_gate)
	return _support_gate_goal(unit, central) if central != null and not central.captured else unit.center()

## 进蓝门期间保留目标身份，不追逐离门诱饵。
func _support_gate_goal(unit: Chapter4Unit, door: Chapter4Door) -> Vector2:
	unit.tactical_mode = "enter_blue"
	unit.objective_position = door.global_position
	unit.priority_target = null
	return door.global_position

## 百夫长沿中央大道由西向东逐段稳步推进，不看两侧门权、不回头；走完一段立刻接下一段，最后在东段镇守。
## 前方大道上有敌人时走过去打，清掉就继续走；行军卡住时重置锚点。
func _centurion_avenue_goal(unit: Chapter4Unit) -> Vector2:
	_install_centurion_routes(unit)
	var last: int = AVENUE.size() - 1
	var leg: int = int(unit.get_meta(&"centurion_leg", 0))
	var waypoint: Vector2 = _centurion_waypoint(leg)
	while leg < last and unit.anchor_position.distance_to(waypoint) <= LEG_ARRIVAL:
		leg += 1
		unit.set_meta(&"centurion_leg", leg)
		unit.set("_path_left", 0.0)
		waypoint = _centurion_waypoint(leg)
	unit.tactical_mode = "hold_key"
	unit.objective_position = waypoint
	unit.priority_target = null
	var arrived: bool = leg == last and unit.anchor_position.distance_to(waypoint) <= LEG_ARRIVAL
	var target: Node2D = _centurion_blocker(unit, arrived)
	if target != null:
		unit.priority_target = weakref(target)
		unit.remove_meta(&"centurion_stall")
		return _centurion_routes.call("nearest_road", target.global_position) as Vector2
	if arrived:
		unit.remove_meta(&"centurion_stall")
	else:
		_unstick_centurion(unit)
	return waypoint

## 大道路点：街道据点投到最近的可走路格。
func _centurion_waypoint(leg: int) -> Vector2:
	return _centurion_routes.call("nearest_road", _avenue_point(leg)) as Vector2

## 该迎战的最近敌人：须站在大道上或紧贴大道；行军途中只看前方，镇守时四周都看。空中与台上目标不拦路。
func _centurion_blocker(unit: Chapter4Unit, holding: bool) -> Node2D:
	var center: Vector2 = unit.center()
	var reach: float = HOLD_REACH if holding else ENGAGE_REACH
	var hostiles: Array[Node2D] = []
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var actor: Node2D = node as Node2D
		if actor == null or actor.get("is_dead") == true or actor.get("is_air") == true or actor.get("on_platform") == true:
			continue
		if actor.global_position.distance_to(center) > reach or (not holding and actor.global_position.x < center.x - ENGAGE_BEHIND):
			continue
		var road: Vector2 = _centurion_routes.call("nearest_road", actor.global_position) as Vector2
		if road.distance_to(actor.global_position) <= ROAD_REACH:
			hostiles.append(actor)
	return Chapter4Tactics.nearest_friendly(center, hostiles, reach)

## 行军中整队中心连续数秒几乎不动（被身体、残骸或成员互卡）：锚点拉回实际中心所在路格并重新寻路。
func _unstick_centurion(unit: Chapter4Unit) -> void:
	var center: Vector2 = unit.center()
	var mark: Dictionary = unit.get_meta(&"centurion_stall", {}) as Dictionary
	if mark.is_empty() or center.distance_to(mark["point"] as Vector2) > 6.0:
		unit.set_meta(&"centurion_stall", {"point": center, "time": battle_time})
		return
	if battle_time - float(mark["time"]) < STALL_SECONDS:
		return
	unit.set("anchor_position", _centurion_routes.call("nearest_road", center) as Vector2)
	unit.set("_anchor_path", PackedVector2Array())
	unit.set("_path_left", 0.0)
	for member: Enemy in unit.alive_members():
		member.call("_reset_navigation_route")
	unit.set_meta(&"centurion_stall", {"point": center, "time": battle_time})
	centurion_unsticks += 1

## 整支百夫长编队采用大道导航，成员槽位也无法从沙地小巷绕行。
func _install_centurion_routes(unit: Chapter4Unit) -> void:
	if unit.has_meta(&"centurion_road_only"):
		return
	if _centurion_routes == null:
		_centurion_routes = load("res://scene/chapter5/centurion_avenue_routes.gd").new() as RefCounted
		_centurion_routes.call("setup", _room)
	unit.set_meta(&"centurion_road_only", true)
	unit.set_tactical_route(PackedVector2Array(), "hold_key")
	unit.set("_routes", _centurion_routes)
	unit.set("_anchor_path", PackedVector2Array())
	unit.set("_path_left", 0.0)
	for member: Enemy in unit.alive_members():
		member.set("_ground_routes", _centurion_routes)
		member.call("_reset_navigation_route")

## 控线队只在街道点周围迎敌；保持战略目标为街道点，成员不因首领追敌而整体跑偏。
func _hold_avenue(unit: Chapter4Unit, hold: Vector2) -> Vector2:
	unit.tactical_mode = "hold_key"
	unit.objective_position = hold
	unit.priority_target = null
	if not hold.is_finite():
		return unit.center()
	var hostiles: Array[Node2D] = []
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		if node is Node2D and absf((node as Node2D).global_position.y - hold.y) <= 48.0:
			hostiles.append(node as Node2D)
	var target: Node2D = Chapter4Tactics.nearest_friendly(hold, hostiles, 80.0)
	unit.priority_target = weakref(target) if target != null else null
	return hold

## 中央红门：每次自然到期执行2轮支援抽取；其余友方门单轮。
func _process_support_reinforcements(delta: float) -> void:
	var gs: Node = ReinforcementCatalog.state()
	var reduction: float = float(gs.call("collectible_stat", "support_interval_reduction")) if gs != null else 0.0
	for door: Chapter4Door in doors:
		var interval: float = maxf(0.1, float(_authored_support_intervals.get(door.gate_id, 20.0)) - reduction)
		if not is_equal_approx(door.support_interval, interval):
			door.support_left = minf(door.support_left, interval)
			door.support_interval = interval
		if not door.initial_blue or door.captured:
			if _team_count("support") < int(budget.get("support_formations", 12)) and _support_queue.is_empty() and door.support_due(delta):
				var rounds: int = CENTRAL_ROUNDS if door.gate_id == CENTRAL_RED else 1
				if rounds > 1:
					central_round_requests += 1
				for _round: int in range(rounds):
					_queue_support_round(door.global_position + door.spawn_offset, true)
	_flush_support_queue()

## 百夫长成员不进门被消耗；门接触结算时暂时移出登记表。
func _process_contacts(delta: float) -> void:
	var held: Array[Chapter4Unit] = []
	for unit: Chapter4Unit in units.duplicate():
		if is_instance_valid(unit) and unit.has_meta(&"centurion_ally"):
			units.erase(unit)
			held.append(unit)
	super._process_contacts(delta)
	for unit: Chapter4Unit in held:
		if is_instance_valid(unit) and not units.has(unit):
			units.append(unit)

## ===== 开发期性能日志 =====

## 只在编辑器带窗口运行时启用；无头测试与导出版本不写文件。
func _perf_enabled() -> bool:
	return OS.has_feature("editor") and DisplayServer.get_name() != "headless"

## 每5秒向 _artifacts/perf 追加一行：帧耗、对象/节点/孤儿节点、静态内存与同屏单位/弹体/特效数量。
## 节点与内存持续上涨而单位数不涨才是泄漏；随单位与弹体数一起涨是负载。
func _log_perf() -> void:
	if not _perf_enabled():
		return
	var now: int = Time.get_ticks_msec()
	if now < _perf_next_ms:
		return
	_perf_next_ms = now + PERF_INTERVAL_MS
	if _perf_file == null:
		var folder: String = ProjectSettings.globalize_path("res://").path_join("../_artifacts/perf").simplify_path()
		DirAccess.make_dir_recursive_absolute(folder)
		var stamp: String = Time.get_datetime_string_from_system().replace(":", "-")
		_perf_file = FileAccess.open(folder.path_join("doctor_boss_%s.csv" % stamp), FileAccess.WRITE)
		if _perf_file == null:
			_perf_next_ms = 1 << 62
			return
		_perf_file.store_line("seconds,fps,process_ms,physics_ms,objects,nodes,orphans,static_mb,enemies,supports,operator_bosses,bullets,fx_nodes")
	var tree: SceneTree = get_tree()
	var fx_nodes: int = 0
	for layer: Node in tree.get_nodes_in_group(&"pixel_fx_layer"):
		var canvas: Node = layer.get("canvas") as Node
		if canvas != null:
			fx_nodes += canvas.get_child_count()
	var row: Array = [battle_time, Performance.get_monitor(Performance.TIME_FPS), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, Performance.get_monitor(Performance.OBJECT_COUNT),
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, tree.get_node_count_in_group(&"enemy"),
		tree.get_node_count_in_group(&"chapter4_support"), tree.get_node_count_in_group(&"operator_boss"),
		tree.get_node_count_in_group(&"enemy_bullet"), fx_nodes]
	_perf_file.store_line("%.1f,%d,%.2f,%.2f,%d,%d,%d,%.1f,%d,%d,%d,%d,%d" % row)
	_perf_file.flush()

## ===== 在场上限 =====

## 普通敌方（固定波、敌援、卫队）只与非博士编队比较关底削减后的双上限；博士编队含击溃残兵都不占这份额度。
func _hostile_budget_fits(formations: int, actors: int) -> bool:
	var limits: Dictionary = rules.call("scaled_hostile_budget", budget, float(BOSS_AURAS.call("population_scale", _room))) as Dictionary
	var counts: Vector2i = _hostile_counts(false)
	return counts.x + formations <= int(limits["hostile_formations"]) and counts.y + actors <= int(limits["hostile_actors"])

## 博士部署沿用原关底上限并数全场敌方，不受普通敌方削减影响。
## extra_* 计入本批其它在途事务：逐单只看已落地单位时，并行两单会各自都判过，实际入场却超限。
func doctor_budget_fits(actors: int, extra_actors: int = 0, extra_formations: int = 0) -> bool:
	if completed:
		return false
	var baseline: Dictionary = {"hostile_formations": budget.get("doctor_formations", budget.get("hostile_formations", 12)), "hostile_actors": budget.get("doctor_actors", budget.get("hostile_actors", 80))}
	var limits: Dictionary = rules.call("scaled_hostile_budget", baseline, float(BOSS_AURAS.call("population_scale", _room))) as Dictionary
	var counts: Vector2i = _hostile_counts(true)
	return counts.x + 1 + extra_formations <= int(limits["hostile_formations"]) and counts.y + actors + extra_actors <= int(limits["hostile_actors"])

## 存活敌方编队数(x)与演员数(y)；include_doctor 为假时跳过来源为博士的编队。
func _hostile_counts(include_doctor: bool) -> Vector2i:
	var counts: Vector2i = Vector2i.ZERO
	for unit: Chapter4Unit in units:
		if not is_instance_valid(unit) or unit.team != "enemy":
			continue
		if not include_doctor and str(unit.get_meta(&"chapter5_source", "")) == "doctor":
			continue
		var alive: int = unit.alive_members().size()
		if alive > 0:
			counts += Vector2i(1, alive)
	return counts

## ===== 路线网络 =====

## 百夫长另走大道导航，其余沿路线网络通用规则。
func _uses_route_network(unit: Chapter4Unit) -> bool:
	return unit.template_id != CENTURION_TEMPLATE and super._uses_route_network(unit)

## ===== 百夫长 =====

## 两门首次攻陷或第3波实际开始，任一先满足时请求一次（账本幂等）；正式路线须在百夫长事件中交出魔剑。
func request_centurion(reason: String) -> void:
	if completed or doctor == null or doctor.ledger.roster == null or not centurion_allowed():
		return
	if doctor.ledger.request_centurion(reason):
		centurion_pending = true
		var ui: Node = _room.get_node_or_null("UI")
		if ui != null and ui.has_method(&"show_pickup_notice"):
			ui.call("show_pickup_notice", "百夫长率萨卡兹部队自中央红门驰援")

## 正式路线只有交出魔剑才驰援；F6/F1直达试玩没有事件，保留驰援以便观察。
func centurion_allowed() -> bool:
	if _room != null and bool(_room.get("standalone_preview")):
		return true
	return EventTransactions.centurion_pledged()

## 百夫长整批9人在支援预算允许时从中央红门入场；不足则排队，不丢弃、不截断。
func _flush_centurion() -> void:
	if not centurion_pending:
		return
	var roster: Array[String] = Chapter5UnitCatalog.roster(CENTURION_TEMPLATE, 0)
	if _team_count("support") + 1 > int(budget.get("support_formations", 12)) or support_actors() + roster.size() > int(budget.get("support_actors", 36)):
		return
	var entrance: Chapter4Door = null
	for door: Chapter4Door in doors:
		if door.gate_id == CENTRAL_RED:
			entrance = door
	if entrance == null:
		return
	centurion_pending = false
	var unit: Chapter4Unit = _spawn_unit(CENTURION_TEMPLATE, "support", entrance.global_position + entrance.spawn_offset + Vector2(24, 0), "", "", roster, support_spawn_rng.randi())
	unit.set_meta(&"centurion_ally", true)
	_install_centurion_routes(unit)
	_tag(unit, "centurion")
	var ally: Node = CENTURION_ALLY.new() as Node
	ally.name = "CenturionAlly"
	unit.add_child(ally)
	ally.call("setup", unit, self)
	centurion_unit = weakref(unit)

## ===== 萨卡兹战旗 =====

## 开战第一帧：本局在萨卡兹旗帜事件中交还了断旗，就在开局站位前方立起战旗（持续时间读事件配置）。
## 战旗沿用 C037 的吸引与冲击：主控攻击旗下敌人时发出冲击。只判定一次，重试按重新开战再立。
func _plant_returned_standard() -> void:
	standard_planted = true
	if _room == null or not EventTransactions.standard_returned():
		return
	var standard: Node2D = (load(CollectibleCombat.STANDARD_PATH) as Script).new() as Node2D
	standard.set("left", EventTransactions.standard_banner_seconds())
	standard.set("radius", float(CollectibleCatalog.parameter("C037", "radius", 64.0)))
	standard.set("damage", float(CollectibleCatalog.parameter("C037", "damage", 1.0)))
	standard.set("cooldown", float(CollectibleCatalog.parameter("C037", "cooldown", 2.0)))
	var anchor: Node2D = _room.get_node_or_null("Player") as Node2D
	standard.position = (anchor.position if anchor != null else Vector2.ZERO) + RETURNED_STANDARD_OFFSET
	standard.name = "ReturnedStandard"
	_room.add_child(standard)
	returned_standard = weakref(standard)
	var ui: Node = _room.get_node_or_null("UI")
	if ui != null and ui.has_method(&"show_pickup_notice"):
		ui.call("show_pickup_notice", "萨卡兹们立起了战旗")

## ===== 胜负 =====

## 博士生命归零：登记，下一帧复核失败优先后结算。
func _on_doctor_defeated() -> void:
	_doctor_defeat_pending = true

## 正式全员倒地（含复起失败）即本局失败。
func _party_failed() -> bool:
	var squad: Node = _room.get_node_or_null("MainlineSquad") if _room != null else null
	return squad != null and bool(squad.get("failed"))

## 失败优先；否则立即终止战斗：清除残敌与在途敌方弹体、停火堡垒，结算博士战胜利。
func _resolve_doctor_defeat() -> void:
	_doctor_defeat_pending = false
	if _party_failed() or completed:
		return
	for unit: Chapter4Unit in units.duplicate():
		if is_instance_valid(unit) and unit.team == "enemy":
			units.erase(unit)
			for member: Enemy in unit.members:
				if is_instance_valid(member):
					member.is_dead = true
					member.remove_from_group(&"enemy")
			unit.queue_free()
	_active_batch.clear()
	response_queue.clear()
	for fortress: Chapter5Fortress in fortresses:
		if is_instance_valid(fortress):
			fortress.cancel_sorties()
			fortress.set("active", false)
	for node: Node in _room.get_children():
		if node.get("attacker_team") == "enemy" or node.is_in_group(&"enemy_bullet"):
			node.queue_free()
	for door: Chapter4Door in doors:
		door.pending_units.clear()
	finish("doctor")
