## ===== “冠军”穿刺手：战斗模式第二层平行Boss（2-8 马拉松大赛） =====
## 优先追当前主控（主控倒地或不在场时按Boss威胁选人），转向按固定角速度进行：越快转弯半径越大，越容易因惯性撞上墙或高台。
## 锁定后至少追4秒、带加速时一直追到这次冲刺结束才换人，连续切换主控甩不掉它；当前目标倒地或离场时立即换人。
## 穿过高台缝隙的气流时，顺风加速一层（移速×1.75、伤害+1，最多4层），逆风减一层；没有加速时逆风无效。
## 我方的减速、晕眩、浮空、击退、虚弱、吸引与嘲讽对它都不生效，每次改为相当于一次逆风减速（1秒内只算一次）。
## 带加速撞墙或撞高台：自身晕眩(n+1)秒并清空加速；4层撞高台会把高台撞毁，台上目标同样受伤并晕眩，相邻缝隙的气流随之消失。
## 带加速撞到队员：造成(1+n)点伤害，穿刺手和目标一起晕眩(n+1)秒并清空加速；原伤害达到4时卡肉停顿并迸出火星。
## 没有加速时身体接触只造成1点伤害（每名队员1秒冷却）。晕眩结束后先蓄势片刻再起跑。
## 动作图集（96x88格，只有侧面，朝左时水平翻转）：move 行走、idle 待机、windup 蓄势、charge 冲刺、impact 撞击、stun 晕眩、death 倒下。
extends Enemy

## ===== 信号与参数 =====

signal crashed(kind: StringName, level: int) ## 带加速撞击后通知房间与测试：kind 为 wall／platform／actor，level 为撞击时的加速层数。
signal level_changed(level: int) ## 加速层数变化（含减速与撞击清零）。

const SPARKS: Script = preload("res://scene/effects/piercer_sparks.gd") ## 卡肉时的火星飞溅。
const BOSS_DROPS: Script = preload("res://scene/items/collectible_boss_drops.gd") ## 专属藏品C071前进号的掉落与计时。
const BOSS_ID: String = "sarkaz_piercer" ## 专属藏品、永久解锁与掉落计时共用的Boss身份。
const AIR_GROUP: StringName = &"piercer_air_currents" ## 房间气流节点所在的组。
const AIRBORNE_KEY: StringName = &"operator_airborne" ## 浮空标记（与干员浮空状态同名）。
const MAX_LEVEL: int = 4 ## 加速层数上限。
const SPEED_STEP: float = 1.75 ## 每层加速的移速倍率。
const TURN_RATE: float = 2.6 ## 每秒最大转向角（弧度），与速度无关：越快转弯半径越大。
const FLOW_ALIGN: float = 0.2 ## 前进方向与气流方向的点积超过该值才算顺风或逆风，擦边掠过不算。
const CRASH_ALIGN: float = 0.3 ## 撞面法线与前进方向的反向点积超过该值才算撞上，贴墙滑行不算。
const HIT_REACH: float = 12.0 ## 碰撞半径之外再多算的撞人距离（px），约为队员身体半径加一点余量。
const CONTACT_DAMAGE: float = 1.0 ## 没有加速时的接触伤害。
const CONTACT_COOLDOWN: float = 1.0 ## 没有加速时对同一名队员的接触冷却（秒）。
const HEAVY_HIT_DAMAGE: float = 4.0 ## 原伤害达到该值时卡肉并迸出火星。
const HIT_STOP_SECONDS: float = 0.12 ## 卡肉停顿时长。
const CONTROL_COOLDOWN: float = 1.0 ## 控制效果折算减速的最短间隔，持续减速领域不会一帧清空加速。
const WINDUP_SECONDS: float = 0.35 ## 晕眩结束后原地蓄势的时长。
const LOOKAHEAD_POINTS: int = 4 ## 绕路时最多向前看几个路线点。
const PLAN_INTERVAL: float = 0.22 ## 路线与风口候选的重算间隔。
const WIND_REACH: float = 144.0 ## 只为附近的风口改变追击路线。
const WIND_PLAN_SECONDS: float = 2.5 ## 追风被地形或队员打断后，重新选路。
const WIND_RUNOUT: float = 20.0 ## 风口出口外保留的基础转弯余量。
const ARC_STEP: float = 0.12 ## 按当前速度向前试跑时每段弧线的间隔。
const ARC_STEPS: int = 7 ## 预看约0.84秒的转弯空间。
const ORBIT_SECONDS: float = 0.9 ## 选定一侧转开后保持方向，避免在障碍前左右反复转向。
const TRAIL_INTERVAL: float = 0.05 ## 两层以上加速时残影的生成间隔。
const TRAIL_SECONDS: float = 0.22 ## 残影淡出时长。
const CHARGE_TINT: Color = Color(1.0, 0.55, 0.25, 1.0) ## 满层加速时的橙色发光，按层数插值。
const STUN_TINT: Color = Color(0.75, 0.75, 0.85, 1.0) ## 晕眩时的灰色。
const DISPLAY_SCALE: float = 0.8 ## 图集显示倍率：比普通萨卡兹兵高大一圈。
const FOOT_OFFSET_Y: float = -20.0 ## 图集偏移（纹素）：格内脚底基线落在原点下方约11世界像素（碰撞圈下沿）。
const LOCK_SECONDS: float = 4.0 ## 锁定一名队员后的最短追击时间，期间切换主控不换人。
## 各动作脚底中线相对格中心的纹素偏移（朝右时），让身体而不是长枪对齐节点原点。
const BODY_OFFSET_X: Dictionary = {&"move": 0.0, &"idle": 2.0, &"windup": 7.0, &"charge": 7.0, &"impact": 3.0, &"stun": 3.0, &"death": 2.0}

## ===== 运行状态 =====

var level: int = 0 ## 当前加速层数（0—4）。
var heading: Vector2 = Vector2.DOWN ## 当前前进方向，按 TURN_RATE 逐帧转向目标。
var crash_count: int = 0 ## 带加速撞击次数（测试与诊断统计）。
var control_count: int = 0 ## 被我方控制效果折算成减速的次数（含没有加速时的空折算）。
var stun_left: float = 0.0 ## 自身晕眩剩余秒数（撞击造成，不按Boss晕眩衰减）。
var windup_left: float = 0.0 ## 晕眩后蓄势剩余秒数。
var _hit_stop_left: float = 0.0 ## 卡肉剩余秒数。
var _control_left: float = 0.0 ## 控制折算冷却剩余秒数。
var lock_left: float = 0.0 ## 当前目标的锁定剩余秒数。
var _contact_left: Dictionary = {} ## 队员实例 id -> 接触冷却剩余秒数。
var _zone: int = -1 ## 当前所在的气流缝隙；-1 表示不在缝隙里。
var _network: RefCounted = null ## 场景折线图，网格寻路仍使用父类的全图网格。
var _entry: Vector2 = Vector2.INF ## 从风口上游接近，避免逆穿。
var _launch_cd: float = 0.0
var _launch_warning: float = 0.0
var _launch_left: float = 0.0
var _foot_start: bool = false
var _pass_cd: float = 10.0
var _pass_left: float = 0.0
var _pass_goal: Vector2 = Vector2.ZERO
var _final_used: bool = false
var _final_left: float = 0.0
var _boost_turn: float = 0.0
var _plan_left: float = 0.0 ## 距下一次更新追击路线的秒数。
var _wind_goal: Vector2 = Vector2.INF ## 当前准备穿越的风口出口。
var _wind_left: float = 0.0 ## 当前穿越计划的剩余时间。
var _wind_zone: int = -1 ## 当前选中的风口。
var _wind_braking: bool = false ## 已选风口用来减速还是加速。
var _wind_flow: Vector2 = Vector2.ZERO ## 选定时的风向，改变后重新选路。
var _orbit_left: float = 0.0 ## 保持当前绕行方向的剩余秒数。
var _orbit_sign: float = 0.0 ## 1顺时针，-1逆时针。
var _nav_query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new() ## 复用冲刺净空检查的碰撞查询。
var _trail_left: float = 0.0 ## 距下一个残影的秒数。
var _facing: float = 1.0 ## 1 朝右、-1 朝左。
var _hud: BossHud = null ## 顶部血条。
var _hud_hp: float = -1.0 ## 血条上次刷新的生命，变化时才刷新。

## ===== 生命周期 =====

## 建立血条，初始朝向锁定队员；出场即开始专属掉落计时。
func _ready() -> void:
	super._ready()
	var room: Node2D = get_parent() as Node2D
	if room != null and room.has_meta(&"route_network_router"):
		_network = room.get_meta(&"route_network_router") as RefCounted
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = _collision_radius() + 0.1
	_nav_query.shape = circle
	_nav_query.collision_mask = 1 | 16
	_nav_query.exclude = [get_rid()]
	add_to_group(&"chapter3_hazard")
	BOSS_DROPS.begin(self)
	_hud = BossHud.new()
	add_child(_hud)
	_hud.setup(self, "PiercerHUD")
	var target: Player = _find_player()
	if target != null and target.global_position.distance_to(global_position) > 0.5:
		heading = global_position.direction_to(target.global_position)

## 自写的追击循环：吸收控制、转向受限的直冲、气流加减速、撞墙与撞人结算；晕眩、蓄势与卡肉期间原地不动。
func _physics_process(delta: float) -> void:
	_advance_effect_status(delta)
	if is_dead:
		return
	BOSS_DROPS.advance(self, delta)
	_update_targeting(delta)
	status.update(delta)
	_control_left = maxf(0.0, _control_left - delta)
	lock_left = maxf(0.0, lock_left - delta)
	_absorb_controls()
	_update_hit_blink(delta)
	_sync_elite_outline()
	_tick_contacts(delta)
	_tick_race(delta)
	_refresh_hud()
	if _hit_stop_left > 0.0:
		_hit_stop_left -= delta
		velocity = Vector2.ZERO
		return
	if stun_left > 0.0:
		stun_left = maxf(0.0, stun_left - delta)
		velocity = Vector2.ZERO
		_play(&"stun")
		_update_tint()
		if stun_left <= 0.0:
			windup_left = WINDUP_SECONDS
		return
	var target: Player = _find_player()
	if windup_left > 0.0:
		windup_left = maxf(0.0, windup_left - delta)
		velocity = Vector2.ZERO
		if target != null:
			_steer(delta, target.global_position)
			_face(heading)
		_play(&"windup")
		_update_tint()
		return
	if target == null:
		velocity = Vector2.ZERO
		_play(&"idle")
		_update_tint()
		return
	var goal: Vector2 = _steer_point(delta, target.global_position)
	if _race_action(delta, goal, target):
		return
	velocity = heading * current_speed() * (2.5 if _launch_left > 0.0 else 1.0)
	move_and_slide()
	_check_air_current()
	if level > 0:
		if not _check_actor_hit():
			_check_crash()
	else:
		_check_contact()
	_update_visuals(delta)

## 致命一击后结算专属掉落、收起血条，再走基类死亡流程。
func _die() -> void:
	if is_dead:
		return
	_clear_pass_mark()
	BOSS_DROPS.settle(self, BOSS_ID)
	if _hud != null and is_instance_valid(_hud):
		_hud.stop_low_hp_tween()
		_hud.visible = false
	animated_sprite.self_modulate = Color.WHITE
	_apply_body_offset(&"death")
	super._die()

## 身体接触由追击循环统一结算。
func _on_touch_body_entered(_body: Node2D) -> void:
	pass

## 动作图集按固定倍率显示，脚底对齐碰撞圈下沿。
func _apply_sprite_density() -> void:
	_apply_body_offset(&"move")

## ===== 锁定 =====

## 锁定期内或带加速冲刺中一直追当前目标；可以换人时优先锁定当前主控，主控倒地、不在场或不可选时按Boss威胁选人。
func _find_player() -> Player:
	var current: Player = _combat_target
	if _target_alive(current) and (lock_left > 0.0 or level > 0):
		return current
	var lead: Player = controlled_lead()
	var chosen: Player = lead if lead != null else super._find_player()
	if chosen != null and chosen != current:
		_combat_target = chosen
		lock_left = LOCK_SECONDS
		_reset_navigation_route()
		_plan_left = 0.0
		_wind_zone = -1
	return chosen

## 目标仍可追：存活、未倒地、在场且可选。
func _target_alive(actor: Player) -> bool:
	return is_instance_valid(actor) and not actor.is_queued_for_deletion() and actor.current_hp > 0 and actor.get("is_downed") != true and _can_target(actor)

## 当前主控（存活、未倒地）；没有队伍或找不到时返回空。
func controlled_lead() -> Player:
	var tree: SceneTree = get_tree()
	var state: Node = tree.root.get_node_or_null("GameState") if tree != null else null
	if state == null:
		return null
	var role: String = str(state.call("normalize_role", str(state.get("squad_controlled_role"))))
	if role.is_empty():
		return null
	for node: Node in tree.get_nodes_in_group(PLAYER_GROUP_NAME):
		var actor: Player = node as Player
		if actor == null or actor.current_hp <= 0 or actor.get("is_downed") == true or actor.is_queued_for_deletion():
			continue
		if str(state.call("role_of", actor)) == role and _can_target(actor):
			return actor
	return null

## ===== 移动 =====

## 当前移速：基础移速乘以加速倍率；控制效果已折算成减速，外部减速不再叠乘。
func current_speed() -> float:
	if config == null:
		return 0.0
	return config.move_speed * pow(SPEED_STEP, float(level))

## 当前撞击伤害：基础攻击1，每层加速+1。
func charge_damage() -> float:
	return CONTACT_DAMAGE + float(level)

## 零至一层先绕路找顺风口。高速追击时，前方转不过去才主动找逆风。
func _steer_point(delta: float, goal: Vector2) -> Vector2:
	var currents: Node2D = get_tree().get_first_node_in_group(AIR_GROUP) as Node2D
	_wind_left -= delta
	if _wind_zone >= 0 and (_wind_left <= 0.0 or currents == null or currents.call("flow", _wind_zone) != _wind_flow):
		_wind_zone = -1
		_plan_left = 0.0
	var close: bool = global_position.distance_squared_to(goal) < 72.0 * 72.0
	if level <= 1 and currents != null:
		if _wind_zone >= 0 and _entry.is_finite() and global_position.distance_to(_entry) <= 9.0:
			_entry = Vector2.INF
			_plan_left = 0.0
		_plan_left -= delta
		if _plan_left <= 0.0:
			_plan_left = PLAN_INTERVAL
			if _wind_zone < 0:
				_select_tailwind(currents)
			_plan_chase(_entry if _entry.is_finite() else (_wind_goal if _wind_zone >= 0 else goal))
		var waypoint: Vector2 = _entry if _entry.is_finite() else (_wind_goal if _wind_zone >= 0 else goal)
		return _chase_point(waypoint)
	if close and level < 3 and _wind_zone >= 0:
		_wind_zone = -1
		_plan_left = 0.0
	_plan_left -= delta
	if _plan_left <= 0.0:
		_plan_left = PLAN_INTERVAL
		_plan_chase(goal)
		if currents != null:
			var chase: Vector2 = _chase_point(goal)
			var braking: bool = level >= 3 and _arc_clear_steps(chase, 0.0) < ARC_STEPS
			if _wind_zone >= 0 and level >= 3 and braking != _wind_braking:
				_wind_zone = -1
			if _wind_zone < 0 and (braking or (level < MAX_LEVEL and not close)):
				_find_wind_run(currents, chase, braking)
	var point: Vector2 = _chase_point(_wind_goal if _wind_zone >= 0 else goal)
	return _avoid_crash(delta, point)

## 被高台挡住时先接入折线路网，验证整段的身体净空；接不上或路网出口到不了目标时走全图网格。
func _plan_chase(goal: Vector2) -> void:
	nav_path.clear()
	nav_path_index = 0
	if not _uses_ground_routes() or _ground_segment_clear(global_position, goal):
		return
	if _network != null:
		var roads: PackedVector2Array = _network.call("road_points", global_position, goal)
		var previous: Vector2 = global_position
		roads.append(goal)
		var clear: bool = roads.size() > 1
		for point: Vector2 in roads:
			if not _ground_segment_clear(previous, point):
				clear = false
				break
			previous = point
		if clear:
			nav_path = roads
			return
	nav_path = _ground_routes.call("find_path", global_position, goal)

## 在路线前方挑身体能直达的点，避免在每个格心或折线交点急转。
func _chase_point(goal: Vector2) -> Vector2:
	if _ground_segment_clear(global_position, goal):
		return goal
	var last: int = mini(nav_path.size() - 1, nav_path_index + LOOKAHEAD_POINTS)
	var arrival: float = maxf(5.0, current_speed() * 0.08)
	for index: int in range(last, nav_path_index - 1, -1):
		var point: Vector2 = nav_path[index]
		if point.distance_to(global_position) > arrival and _ground_segment_clear(global_position, point):
			nav_path_index = index
			return point
	return goal

## 穿风口前检查进风角与出口余量，优先挑顺路的可达风口。
func _find_wind_run(currents: Node2D, goal: Vector2, braking: bool) -> void:
	var zones: Array = currents.get("zones")
	var best: float = INF
	var chase_direction: Vector2 = global_position.direction_to(goal)
	for index: int in range(zones.size()):
		var flow: Vector2 = currents.call("flow", index)
		if index == _zone or flow == Vector2.ZERO:
			continue
		var crossing: Vector2 = -flow if braking else flow
		var center: Vector2 = currents.to_global((zones[index]["rect"] as Rect2).get_center())
		var approach: Vector2 = center - global_position
		if approach.length_squared() > WIND_REACH * WIND_REACH or approach.dot(crossing) < 22.0:
			continue
		var direction: Vector2 = approach.normalized()
		var min_alignment: float = 0.72 if braking or level >= 2 else 0.0
		if direction.dot(crossing) < 0.82 or direction.dot(heading) < min_alignment:
			continue
		if not braking and level >= 2 and direction.dot(chase_direction) < 0.85:
			continue
		var exit: Vector2 = center + crossing * WIND_RUNOUT
		var exit_speed: float = current_speed() / SPEED_STEP if braking else current_speed() * SPEED_STEP
		var runout: Vector2 = center + crossing * (WIND_RUNOUT + exit_speed / TURN_RATE)
		if not _ground_segment_clear(global_position, center) or not _ground_segment_clear(center, runout):
			continue
		var score: float = approach.length() + exit.distance_to(goal) * (0.25 if braking else 0.75)
		if score < best:
			best = score
			_wind_zone = index
			_wind_flow = flow
			_wind_braking = braking
			_wind_goal = center
			_wind_left = WIND_PLAN_SECONDS

## 比较直追与两侧转向的预估净空。选中安全弧线后持续绕一段，障碍变化时仍可提早退出。
func _avoid_crash(delta: float, point: Vector2) -> Vector2:
	if level == 0:
		_orbit_left = 0.0
		return point
	_orbit_left = maxf(0.0, _orbit_left - delta)
	if _orbit_left > 0.0 and _arc_clear_steps(point, _orbit_sign) >= ARC_STEPS:
		return global_position + heading.rotated(_orbit_sign * PI * 0.5) * 64.0
	var direct: int = _arc_clear_steps(point, 0.0)
	if direct == ARC_STEPS:
		_orbit_left = 0.0
		return point
	var preferred: float = 1.0 if heading.cross(point - global_position) >= 0.0 else -1.0
	var first: int = _arc_clear_steps(point, preferred)
	var second: int = _arc_clear_steps(point, -preferred)
	if maxi(first, second) <= direct:
		_orbit_left = 0.0
		return point
	_orbit_sign = preferred if first >= second else -preferred
	_orbit_left = ORBIT_SECONDS
	return global_position + heading.rotated(_orbit_sign * PI * 0.5) * 64.0

## 按实际转向速度和身体半径试跑，返回撞到实体前能走完的段数。
func _arc_clear_steps(goal: Vector2, turn: float) -> int:
	var start: Vector2 = global_position
	var forward: Vector2 = heading
	var step: float = current_speed() * ARC_STEP
	var max_turn: float = TURN_RATE * ARC_STEP
	for index: int in range(ARC_STEPS):
		var angle: float = forward.angle_to(start.direction_to(goal)) if turn == 0.0 else turn * max_turn
		var rotation: float = clampf(angle, -max_turn, max_turn)
		var finish: Vector2 = start + forward.rotated(rotation * 0.5) * step
		if not _ground_segment_clear(start, finish):
			return index
		if turn == 0.0 and Geometry2D.get_closest_point_to_segment(goal, start, finish).distance_to(goal) <= _collision_radius():
			return ARC_STEPS
		forward = forward.rotated(rotation)
		start = finish
	return ARC_STEPS

## 以实际身体检查直通段，供路网、风口挑选和弧线预测复用。
func _ground_segment_clear(start: Vector2, finish: Vector2) -> bool:
	_nav_query.transform = Transform2D(0.0, start)
	_nav_query.motion = finish - start
	var travel: PackedFloat32Array = get_world_2d().direct_space_state.cast_motion(_nav_query)
	return travel.is_empty() or travel[0] >= 0.999

## 按最大角速度把前进方向转向目标点。
func _steer(delta: float, point: Vector2) -> void:
	if point.distance_to(global_position) < 0.5:
		return
	var desired: Vector2 = global_position.direction_to(point)
	var angle: float = heading.angle_to(desired)
	var step: float = TURN_RATE * delta * (1.6 if _pass_left > 0.6 or _boost_turn > 0.0 else 1.0)
	heading = heading.rotated(clampf(angle, -step, step)).normalized()

## ===== 气流与控制 =====

## 进入一道缝隙时按前进方向与气流方向判定：顺风加一层，逆风减一层（没有加速时不减）。
func _check_air_current() -> void:
	var currents: Node = get_tree().get_first_node_in_group(AIR_GROUP)
	if currents == null:
		return
	var zone: int = int(currents.call("zone_at", global_position))
	if zone == _zone:
		return
	_zone = zone
	if _wind_zone >= 0 and zone == _wind_zone:
		_wind_zone = -1
		_plan_left = 0.0
	if zone < 0:
		return
	var flow: Vector2 = currents.call("flow", zone)
	if flow == Vector2.ZERO:
		return
	var along: float = heading.dot(flow)
	if along > FLOW_ALIGN and level < MAX_LEVEL:
		_set_level(level + 1)
	elif along < -FLOW_ALIGN and level > 0:
		_set_level(level - 1)

## 修改加速层数并通知。
func _set_level(value: int) -> void:
	var clamped: int = clampi(value, 0, MAX_LEVEL)
	if clamped == level:
		return
	if clamped > level and _final_left > 0.0:
		_boost_turn = 0.5
	_launch_left = 0.0
	_launch_warning = 0.0
	if clamped < 2:
		_pass_left = 0.0
		_clear_pass_mark()
	level = clamped
	_plan_left = 0.0
	_wind_zone = -1
	_orbit_left = 0.0
	level_changed.emit(level)

## 撞击自晕有独立计时，星圈直接跟随有效状态。
func _has_visual_stun() -> bool:
	return stun_left > 0.0


## 把本帧挂上的我方控制全部撤掉；有任何一项就折算成一次减速。
func _absorb_controls() -> void:
	var controlled: bool = false
	if status.stun_time_left > 0.0:
		status.stun_time_left = 0.0
		controlled = true
	if status.weaken_time_left > 0.0:
		status.weaken_time_left = 0.0
		status.call("_reset_weaken")
		controlled = true
	if external_slow_multiplier < 1.0 or _slow_time_left > 0.0:
		external_slow_multiplier = 1.0
		_slow_time_left = 0.0
		controlled = true
	if has_meta(AIRBORNE_KEY):
		remove_meta(AIRBORNE_KEY)
		var affliction: Node = get_node_or_null("OperatorAfflictions")
		if affliction != null:
			affliction.set("airborne_left", 0.0)
		controlled = true
	if _lure_left > 0.0 or _lure_target != null:
		_lure_left = 0.0
		_lure_target = null
		controlled = true
	for key: Variant in _effect_speeds.keys():
		if float((_effect_speeds[key] as Dictionary).get("move", 1.0)) < 1.0:
			_effect_speeds.erase(key)
			controlled = true
	if _knockback_velocity != Vector2.ZERO:
		_knockback_velocity = Vector2.ZERO
		controlled = true
	if controlled:
		absorb_control()

## 一次控制效果相当于一次逆风：有加速时减一层（1秒内只算一次），没有加速时无效。
func absorb_control() -> void:
	if _control_left > 0.0:
		return
	_control_left = CONTROL_COOLDOWN
	control_count += 1
	if level > 0:
		_set_level(level - 1)

## 击退不位移，折算为一次减速。
func knock_back(_direction: Vector2, _distance: float) -> void:
	absorb_control()

## 区域支援的击退同样折算为一次减速。
func apply_knockback(_direction: Vector2, _distance: float) -> void:
	absorb_control()

## 嘲讽不改锁定，折算为一次减速。
func taunt(_actor: Player, _seconds: float) -> void:
	absorb_control()

## ===== 撞击 =====

## 带加速时撞上地面队员：造成(1+n)伤害，双方晕眩(n+1)秒；台上队员只在撞毁高台时受伤。
func _check_actor_hit() -> bool:
	var reach: float = _collision_radius() + HIT_REACH
	for node: Node in get_tree().get_nodes_in_group(PLAYER_GROUP_NAME):
		var actor: Player = node as Player
		if actor == null or actor.current_hp <= 0 or _target_is_elevated(actor):
			continue
		if actor.global_position.distance_to(global_position) > reach:
			continue
		strike_actor(actor)
		return true
	return false

## 撞人结算（测试也直接调用）：伤害、双方晕眩、清空加速；原伤害达到4时卡肉并迸出火星。
func strike_actor(actor: Player) -> void:
	var hit_level: int = level
	var damage: float = charge_damage()
	var stun: float = float(hit_level + 1)
	_show_release(heading, true, Vector2.INF, 0.0, COMBAT_FEEDBACK.Weapon.CONTACT)
	actor.receive_attack(boss_aura_damage(damage, &"direct"), &"melee", self)
	if actor.status != null:
		actor.status.apply_stun(stun)
	_contact_left[actor.get_instance_id()] = CONTACT_COOLDOWN
	if damage >= HEAVY_HIT_DAMAGE:
		_hit_stop_left = HIT_STOP_SECONDS
		SPARKS.burst(get_parent(), actor.global_position, heading)
	_play(&"impact")
	_finish_crash(&"actor", hit_level, stun)

## 移动后检查是否正面撞上墙或高台。
func _check_crash() -> void:
	for index: int in range(get_slide_collision_count()):
		var hit: KinematicCollision2D = get_slide_collision(index)
		var collider: Object = hit.get_collider()
		if collider is Enemy or collider is Player:
			continue
		if heading.dot(hit.get_normal()) > -CRASH_ALIGN:
			continue
		if collider is TacticalPlatform:
			crash_platform(collider as TacticalPlatform)
		else:
			crash_wall()
		return

## 撞墙：自身晕眩(n+1)秒并清空加速。
func crash_wall() -> void:
	var hit_level: int = level
	_play(&"impact")
	_finish_crash(&"wall", hit_level, float(hit_level + 1))

## 撞高台：4层时撞毁高台、伤害并晕眩台上目标、关闭相邻缝隙的气流；自身同样晕眩(n+1)秒。
func crash_platform(platform: TacticalPlatform) -> void:
	var hit_level: int = level
	if hit_level >= MAX_LEVEL and not platform.destroyed:
		_show_release(heading, true, Vector2.INF, 0.0, COMBAT_FEEDBACK.Weapon.CONTACT)
		var occupant: Object = platform.occupant.get_ref() if platform.occupant != null else null
		if occupant is Player:
			var rider: Player = occupant as Player
			rider.receive_attack(boss_aura_damage(charge_damage(), &"direct"), &"melee", self)
			if rider.status != null:
				rider.status.apply_stun(float(hit_level + 1))
		var currents: Node = get_tree().get_first_node_in_group(AIR_GROUP)
		if currents != null:
			currents.call("disable_platform", platform)
		platform.destroy_platform()
		_hit_stop_left = HIT_STOP_SECONDS
		SPARKS.burst(get_parent(), global_position + heading * _collision_radius(), heading)
	_play(&"impact")
	_finish_crash(&"platform", hit_level, float(hit_level + 1))

## 撞击收尾：清空加速、进入晕眩、通知房间；晕眩后蓄势再从当前朝向起步。
func _finish_crash(kind: StringName, hit_level: int, stun: float) -> void:
	crash_count += 1
	stun_left = maxf(stun_left, stun)
	_set_level(0)
	crashed.emit(kind, hit_level)

## 没有加速时的身体接触：1点伤害，每名队员1秒冷却。
func _check_contact() -> void:
	var reach: float = _collision_radius() + HIT_REACH
	for node: Node in get_tree().get_nodes_in_group(PLAYER_GROUP_NAME):
		var actor: Player = node as Player
		if actor == null or actor.current_hp <= 0 or _target_is_elevated(actor):
			continue
		if actor.global_position.distance_to(global_position) > reach:
			continue
		if float(_contact_left.get(actor.get_instance_id(), 0.0)) > 0.0:
			continue
		_contact_left[actor.get_instance_id()] = CONTACT_COOLDOWN
		_show_release(global_position.direction_to(actor.global_position), true, Vector2.INF, 0.0, COMBAT_FEEDBACK.Weapon.CONTACT)
		actor.receive_attack(boss_aura_damage(CONTACT_DAMAGE, &"direct"), &"melee", self)

## 推进接触冷却。
func _tick_contacts(delta: float) -> void:
	for key: Variant in _contact_left.keys():
		var left: float = float(_contact_left[key]) - delta
		if left <= 0.0:
			_contact_left.erase(key)
		else:
			_contact_left[key] = left

## ===== 表现 =====

## 按状态选动作、朝向与发光，两层以上加速时留下残影。
func _update_visuals(delta: float) -> void:
	_play(&"charge" if level > 0 or _launch_left > 0.0 else &"move")
	_face(heading)
	_update_tint()
	if level < 2 and _launch_left <= 0.0:
		return
	_trail_left -= delta
	if _trail_left <= 0.0:
		_trail_left = TRAIL_INTERVAL
		_spawn_trail()

## 图集只画了朝右：朝左时把显示倍率取负，偏移随之镜像。
func _face(direction: Vector2) -> void:
	if absf(direction.x) > 0.05:
		_facing = -1.0 if direction.x < 0.0 else 1.0
	animated_sprite.scale = Vector2(DISPLAY_SCALE * _facing, DISPLAY_SCALE)

## 按动作对齐身体中线与脚底。
func _apply_body_offset(animation: StringName) -> void:
	animated_sprite.scale = Vector2(DISPLAY_SCALE * _facing, DISPLAY_SCALE)
	animated_sprite.offset = Vector2(float(BODY_OFFSET_X.get(animation, 0.0)), FOOT_OFFSET_Y)

## 加速层数越高越橙，晕眩时发灰。
func _update_tint() -> void:
	if stun_left > 0.0:
		animated_sprite.self_modulate = STUN_TINT
		return
	animated_sprite.self_modulate = Color.WHITE.lerp(CHARGE_TINT, float(level) / float(MAX_LEVEL))

## 播放动作：撞击动作播完前不被打断；缺失的动作退回 move。
func _play(animation: StringName) -> void:
	var frames: SpriteFrames = animated_sprite.sprite_frames
	if frames == null:
		return
	if animated_sprite.animation == &"impact" and animated_sprite.is_playing() and animation != &"stun":
		return
	var chosen: StringName = animation if frames.has_animation(animation) else &"move"
	if not frames.has_animation(chosen):
		return
	if animated_sprite.animation != chosen or not animated_sprite.is_playing():
		animated_sprite.play(chosen)
	_apply_body_offset(chosen)

## 当前帧的半透明残影，留在房间里淡出。
func _spawn_trail() -> void:
	var frames: SpriteFrames = animated_sprite.sprite_frames
	var room: Node = get_parent()
	if frames == null or room == null or not frames.has_animation(animated_sprite.animation):
		return
	var ghost: Sprite2D = Sprite2D.new()
	ghost.texture = frames.get_frame_texture(animated_sprite.animation, animated_sprite.frame)
	ghost.global_position = animated_sprite.global_position
	ghost.scale = animated_sprite.scale
	ghost.offset = animated_sprite.offset
	ghost.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	ghost.modulate = Color(CHARGE_TINT.r, CHARGE_TINT.g, CHARGE_TINT.b, 0.5)
	ghost.z_index = z_index - 1
	room.add_child(ghost)
	var tween: Tween = ghost.create_tween()
	tween.tween_property(ghost, "modulate:a", 0.0, TRAIL_SECONDS)
	tween.tween_callback(ghost.queue_free)

## 生命变化时刷新血条。
func _refresh_hud() -> void:
	if _hud == null or is_equal_approx(current_hp, _hud_hp):
		return
	_hud_hp = current_hp
	_hud.refresh()

## ===== 抢跑、超车与最后一圈 =====

## 比较全部风口的上游入口，直入优先。即使都在背面，也用路网绕到入口侧。
func _select_tailwind(currents: Node2D) -> void:
	_entry = Vector2.INF
	var zones: Array = currents.get("zones")
	var best: float = INF
	for index: int in range(zones.size()):
		var flow: Vector2 = currents.call("flow", index)
		if flow == Vector2.ZERO:
			continue
		var gap: Rect2 = zones[index]["rect"]
		var center: Vector2 = currents.to_global(gap.get_center())
		var entry: Vector2 = center - flow * (absf(gap.size.dot(flow)) * 0.5 + 16.0)
		var direct: bool = index != _zone and global_position.direction_to(center).dot(flow) > 0.85 and _ground_segment_clear(global_position, center)
		var approach: Vector2 = center if direct else entry
		var cost: float = global_position.distance_to(approach) + (0.0 if direct else entry.distance_to(center))
		if not _ground_segment_clear(global_position, approach):
			cost += 80.0
		cost += (1.0 - heading.dot(global_position.direction_to(approach))) * 18.0
		if cost < best:
			best = cost
			_wind_zone = index
			_wind_goal = center
			_wind_flow = flow
			_wind_left = 6.0
			_entry = Vector2.INF if direct else entry

## 真实时间计最后一圈，冷却时钟在此期间走双倍。
func _tick_race(delta: float) -> void:
	if not _final_used and current_hp <= float(max_hp) * 0.4:
		_final_used = true
		_final_left = 20.0
		PixelFx.shockwave(self, global_position, 52.0)
	var elapsed: float = delta + minf(delta, _final_left)
	_final_left = maxf(0.0, _final_left - delta)
	_launch_cd -= elapsed if not _foot_start else delta
	_pass_cd -= elapsed
	_launch_left = maxf(0.0, _launch_left - delta)
	_boost_turn = maxf(0.0, _boost_turn - delta)
	_pass_left = maxf(0.0, _pass_left - delta)
	if _pass_left <= 0.6:
		_clear_pass_mark()
	queue_redraw()

## 抢跑只改变奔跑速度，不凭空增加撞击层。无气流时蓄势才给保底一层。
func _race_action(delta: float, goal: Vector2, target: Player) -> bool:
	if level == 0 and _launch_cd <= 0.0 and _launch_warning <= 0.0:
		_foot_start = _wind_zone < 0
		_launch_cd = 6.0 if _foot_start else 8.0
		_launch_warning = 0.45
	if _launch_warning > 0.0:
		velocity = Vector2.ZERO
		_play(&"windup")
		_steer(delta, goal)
		_face(heading)
		_launch_warning = maxf(0.0, _launch_warning - delta)
		if _launch_warning <= 0.0:
			SPARKS.burst(get_parent(), global_position, -heading)
			if _foot_start and _wind_zone < 0:
				_set_level(1)
			elif _wind_zone >= 0:
				_launch_left = 1.5
		return true
	if level >= 2 and _pass_cd <= 0.0:
		_pass_cd = 10.0
		_pass_left = 1.4
		_pass_goal = target.global_position + target.velocity * 0.5
		set_meta(&"battle_mark_id", target.get_instance_id())
		add_to_group(&"battle_warning")
		SPARKS.burst(get_parent(), global_position, -heading)
	if _pass_left > 0.6:
		_steer(delta, _pass_goal)
	elif _pass_left <= 0.0:
		if level == 0 and _wind_zone >= 0 and global_position.distance_to(goal) > 0.5:
			heading = global_position.direction_to(goal)
		else:
			_steer(delta, goal)
	return false

## 抢跑画逐渐闭合的起跑圈，超车显示预判点，锁向后箭头只沿实际朝向。
func _draw() -> void:
	if is_dead:
		return
	if _final_left > 0.0:
		draw_arc(Vector2.ZERO, 15.0, -PI / 2.0, TAU * _final_left / 20.0 - PI / 2.0, 30, Color.ORANGE_RED, 2.0)
	if _launch_warning > 0.0:
		draw_arc(Vector2.ZERO, 13.0 + 24.0 * _launch_warning, 0, TAU, 24, Color.GOLD, 2.0)
	if _launch_warning > 0.0 or _pass_left > 0.0:
		var end: Vector2 = to_local(_pass_goal) if _pass_left > 0.6 else heading * 48.0
		var tint: Color = Color.ORANGE_RED if _pass_left > 0.0 else Color.GOLD
		draw_dashed_line(Vector2.ZERO, end, tint, 2.0, 6.0)
		for side: float in [-0.55, 0.55]:
			draw_line(end, end - end.normalized().rotated(side) * 9.0, tint, 2.0)

## 进入锁向段后不再点名，碰撞和控制降层也会撤销点名。
func _clear_pass_mark() -> void:
	if is_in_group(&"battle_warning"):
		remove_from_group(&"battle_warning")
		remove_meta(&"battle_mark_id")

## 把双方的相对运动投影到短时冲刺线上，避免只看预测终点漏掉高速穿越。
func ai_danger_at(point: Vector2, motion: Vector2, horizon: float) -> float:
	if is_dead or stun_left > 0.0 or windup_left > 0.0 or (level == 0 and _launch_left <= 0.0 and _launch_warning <= 0.0):
		return 0.0
	var wait: float = _launch_warning
	if wait > horizon:
		return 0.0
	var approach: Vector2 = global_position.direction_to(_pass_goal) if _pass_left > 0.6 else heading
	var pace: float = current_speed() * (2.5 if level == 0 and not _foot_start else 1.0)
	var relative: Vector2 = approach * pace - motion
	var offset: Vector2 = point + motion * wait - global_position
	var impact: float = clampf(offset.dot(relative) / maxf(0.01, relative.length_squared()), 0.0, minf(0.8, horizon - wait))
	return 4.0 if (offset - relative * impact).length() <= _collision_radius() + HIT_REACH else 0.0

## 优先横向躲开冲刺。
func ai_escape_direction(point: Vector2) -> Vector2:
	var side: Vector2 = heading.orthogonal()
	return side if (point - global_position).dot(side) >= 0.0 else -side
