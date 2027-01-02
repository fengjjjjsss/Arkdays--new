## ===== 陈与星熊：双阶段动作、有限技能槽与共享生命 =====
extends Enemy
signal defeated(boss: Node)
@export var boss_role: String = "chen" ## 共用脚本由场景声明身份。
var strike: Node2D = null ## 双人技共用一个时钟，由陈推进。
var _tech_left: float = 5.0
var _return_left: float = 0.0
var _ranged_window: float = 0.0
var _reflect_cd: Dictionary = {}
var controller: Node = null ## 房间负责门、技能特效与唯一HUD。
var shared_pool: bool = false ## 最终战仅由房间扣共享生命。
var phase: int = 1 ## 二阶段不回血。
var transition_left: float = 0.0 ## 转阶段两秒无敌。
var facing: Vector2 = Vector2.DOWN ## 命中半圆锁定真实朝向。
var active: bool = false ## 配置前不行动、不受伤。
var action: StringName = &"idle" ## 攻击期间不移动。
var thorns_left: float = 0.0 ## 荆棘剩余加防与逐击反伤时间。
var _attack_left: float = 1.0 ## 有限普通攻击冷却。
var _swing_left: float = 0.0 ## 只有一个尚未结算的挥砍。
var _wait_left: float = 3.0 ## 陈出生整备时间。
var _patrol_index: int = 0 ## 巡逻终点后陈驻守中央。
var _patrol_finished: bool = false ## 回到中央后只在中央开阔区低速索敌。
var _center_bounds: Rect2 = Rect2() ## 从实际场景战术区域读取，避免追出巷区。
var _patrol: PackedVector2Array = PackedVector2Array()
var _skill_left: Dictionary = {} ## 每类一个有限冷却槽。
var _ultimate_effect: WeakRef = null ## 直接读取剑气或旋盾实体的生命期。
var _ultimate_charge_seconds: float = 0.0 ## 首次等待或当前轮的回充区间。
var _swing_visual_emitted: bool = false ## 每次攻击仅在实挥帧发出一次刀光。
var _swing_fx: Node2D = null ## 本次实挥刀光在中断时同步移除。
var _dragon_pending: bool = false ## 剑气由出刀帧发出，取消攻击时同步取消。
var _chosen_target: WeakRef = null ## 双Boss只保留弱目标，优先分开索敌。
@export var focus_trigger_seconds: float = 2.0 ## Continuous split chasing before a joint attack.
@export var focus_duration_seconds: float = 9.0 ## Bounded same-target attack window.
@export var focus_cooldown_seconds: float = 12.0 ## Split-target interval between joint attacks.
var _split_chase_left: float = 0.0 ## Only Chen advances the shared pursuit decision.
var _focus_left: float = 0.0 ## Remaining joint order, independent of swing animation.
var _focus_cooldown: float = 0.0 ## Prevents repeated target switching every frame.
var _focus_target: WeakRef = null ## Released, downed and elevated targets invalidate the order.
var _focus_axis: Vector2 = Vector2.RIGHT ## Stable opposite approach slots during one order.
@export var dash_distance: float = 80.0 ## 陈每次突进最多五格，不产生伤害。
@export var dash_seconds: float = 0.22 ## 位移时长，不提供无敌。
@export var dash_cooldown_seconds: float = 7.0 ## 一组最多两次，结束后开始冷却。
var _dash_left: float = 0.0 ## 当前突进剩余时间。
var _dash_cooldown: float = 2.0 ## 二阶段首次突进短暂整备。
var _dash_count: int = 0 ## 当前连续突进次数，上限二。
var _dash_direction: Vector2 = Vector2.ZERO ## 每次起步锁方向，不逐帧追踪。
var _dash_target: WeakRef = null ## 连续突进不保留裸目标引用。
const BOSS_SEPARATION: float = 64.0 ## 四格地面距离。
const BOSS_MAX_DISTANCE: float = 128.0 ## 两Boss最多相隔八格。
var arrival_active: bool = false ## 空中浮现与落地蹲起期间无敌且不行动。
var _arrival_elapsed: float = 0.0 ## 演员本地有限入场槽。
const ARRIVAL_FADE: float = 0.45
const ARRIVAL_DROP: float = 0.55
const ARRIVAL_CROUCH: float = 0.36
const ARRIVAL_HEIGHT: float = 112.0
var _shared_death: bool = false ## 防止共享生命被独立死亡截断。

## 配置生命和动画沿用Enemy，关闭接触伤害。
func _ready() -> void:
	super._ready()
	set_meta(&"chapter4_unit", true)
	add_to_group(&"chapter4_hostile")
	add_to_group(&"chapter4_dual_boss")
	collision_layer = 4 | 256
	collision_mask = 1 | 16 | 128
	touch_damage_area.monitoring = false
	## 468px格、本体117纹素（4纹素/世界像素），显示为29.25世界像素；脚锚在格中心下方58纹素。
	animated_sprite.scale = Vector2.ONE * (23.4 * 1.25 / 117.0)
	animated_sprite.position = Vector2.ZERO
	animated_sprite.offset = Vector2(0.0, -58.0)
	configure_damage_volume(Vector2(26.0, 29.25), Vector2(0.0, -14.625))
	animated_sprite.frame_changed.connect(_on_swing_frame_changed)
	_pose(&"move")
	animated_sprite.pause()

## 房间决定初始阶段；共享战直接启用二阶段，不附加回血。
func configure_boss(battle: Node, initial_phase: int, use_shared_pool: bool = false) -> void:
	controller = battle
	shared_pool = use_shared_pool
	phase = clampi(initial_phase, 1, 2)
	active = true
	_wait_left = 3.0 if boss_role == "chen" and phase == 1 else 0.0
	_patrol_index = 0
	_patrol_finished = false
	_build_patrol()
	_reset_skill_slots()
	_begin_arrival()

## 空中出现只移动精灵，地面脚点和受击体积保持真实落点。
func _begin_arrival() -> void:
	_cancel_swing()
	arrival_active = true
	_arrival_elapsed = 0.0
	_pose(&"move")
	animated_sprite.pause()
	animated_sprite.frame = 0
	animated_sprite.position = Vector2(0.0, -ARRIVAL_HEIGHT)
	animated_sprite.modulate.a = 0.0
	velocity = Vector2.ZERO

## 先浮现再加速落下；着地使用倒地前两帧正放再倒放。
func _step_arrival(delta: float) -> void:
	_arrival_elapsed += delta
	if _arrival_elapsed < ARRIVAL_FADE:
		animated_sprite.modulate.a = clampf(_arrival_elapsed / ARRIVAL_FADE, 0.0, 1.0)
		return
	animated_sprite.modulate.a = 1.0
	var drop_progress: float = clampf((_arrival_elapsed - ARRIVAL_FADE) / ARRIVAL_DROP, 0.0, 1.0)
	animated_sprite.position.y = -ARRIVAL_HEIGHT * (1.0 - drop_progress * drop_progress)
	if _arrival_elapsed < ARRIVAL_FADE + ARRIVAL_DROP:
		return
	if _arrival_elapsed < ARRIVAL_FADE + ARRIVAL_DROP + ARRIVAL_CROUCH:
		if animated_sprite.sprite_frames.has_animation(&"down"):
			animated_sprite.animation = &"down"
			animated_sprite.pause()
			var index: int = clampi(int((_arrival_elapsed - ARRIVAL_FADE - ARRIVAL_DROP) / (ARRIVAL_CROUCH / 4.0)), 0, 3)
			animated_sprite.frame = [0, 1, 1, 0][index]
		return
	finish_arrival()

## 完成入场恢复脚点与透明度；开发和测试可显式完成该有限动画。
func finish_arrival() -> void:
	arrival_active = false
	animated_sprite.position = Vector2.ZERO
	animated_sprite.modulate.a = 1.0
	action = &"idle"
	_pose(&"move")
	animated_sprite.pause()

## 仅使用实际检查点和中央开阔区，绕墙由共用地面网格完成。
func _build_patrol() -> void:
	_patrol.clear()
	_center_bounds = Rect2()
	var field_zone: Node2D = get_parent().get_node_or_null("TacticalZones/OpenField") as Node2D
	if field_zone != null:
		var cells: Rect2i = field_zone.get_meta(&"zone_rect", Rect2i()) as Rect2i
		_center_bounds = Rect2(Vector2(cells.position) * 16.0, Vector2(cells.size) * 16.0)
	var names: Array[String] = ["north_apron", "north_flank", "warehouse_lane", "warehouse_mouth", "courtyard_mouth", "courtyard", "courtyard_mouth", "southeast_mouth", "south_service_lane", "southeast_mouth", "northeast_mouth", "staggered_lane", "northeast_mouth", "field_center"]
	if boss_role == "hoshiguma":
		var field: Node2D = get_parent().get_node_or_null("Checkpoints/field_center") as Node2D
		if field != null:
			## 以真实格心为基准，中央六点环线不进入四个巷区或高台占地。
			for offset: Vector2 in [Vector2.ZERO, Vector2(0, -128), Vector2(96, -96), Vector2(64, 176), Vector2(-96, 160), Vector2(-96, -96)]:
				_patrol.append(field.global_position + offset)
		return
	for marker_name: String in names:
		var marker: Node2D = get_parent().get_node_or_null("Checkpoints/" + marker_name) as Node2D
		if marker != null:
			_patrol.append(marker.global_position)

## 阶段转换取消来源技能与挥砍，保持剩余血量。
func force_phase_two() -> void:
	if phase >= 2 or is_dead:
		return
	phase = 2
	GameState.note_leader_phase_one_ended(self) ## 挑战者：只认真实的一阶段结束
	transition_left = _rule_duration(&"phase_invulnerability_seconds", 2.0)
	_wait_left = 0.0
	thorns_left = 0.0
	queue_redraw()
	_cancel_swing()
	_cancel_source_skills()
	_reset_skill_slots()

## 二阶段冷却从转换开始重置；无无限协程或独立计时器。
func _reset_skill_slots() -> void:
	_dash_cooldown = 2.0
	_ultimate_effect = null
	_skill_left = {"restore": 16.0 if phase == 2 and boss_role == "chen" else 18.0, "secondary": 12.0 if phase == 2 and boss_role == "chen" else 16.0 if phase == 2 else 20.0, "effect": 24.0 if boss_role == "chen" else 20.0}
	if phase == 2:
		## 二阶段首轮尽早展示独立技能，后续仍使用原长CD。
		_ultimate_charge_seconds = 2.0 if boss_role == "chen" else 2.5
		_skill_left["effect"] = _ultimate_charge_seconds
		_skill_left["secondary"] = 6.0 if boss_role == "chen" else 8.0
		_skill_left["restore"] = 5.0

## 状态、无敌、攻击和技能均受物理帧驱动，死亡没有残留伤害。
func _physics_process(delta: float) -> void:
	if is_dead or not active:
		return
	_advance_effect_status(delta)
	status.update(delta)
	_update_external_slow(delta)
	_update_hit_blink(delta)
	if arrival_active:
		velocity = Vector2.ZERO
		_step_arrival(delta)
		return
	transition_left = maxf(0.0, transition_left - delta)
	thorns_left = maxf(0.0, thorns_left - delta)
	if RunMode.is_battle():
		_tech_left = maxf(0.0, _tech_left - delta)
		_return_left = maxf(0.0, _return_left - delta)
		_ranged_window = maxf(0.0, _ranged_window - delta)
		for id: int in _reflect_cd.keys():
			_reflect_cd[id] -= delta
			if _reflect_cd[id] <= 0.0:
				_reflect_cd.erase(id)
	_tick_joint_focus(delta)
	queue_redraw()
	velocity = Vector2.ZERO
	if transition_left > 0.0:
		return
	if status.is_stunned() or is_attack_suppressed():
		_cancel_swing()
		animated_sprite.pause()
		return
	if is_instance_valid(strike):
		if strike.get("leader") == self:
			strike.call("advance", delta)
		return
	if RunMode.is_battle() and _tech_left <= 0.0 and (phase == 2 or boss_role == "hoshiguma") and can_begin_tech():
		var victim: Node2D = _pick_boss_target()
		if phase == 1 and boss_role == "hoshiguma" and victim == null:
			var nearest: float = 280.0
			for candidate: Node2D in get_tree().get_nodes_in_group(&"player"):
				if _target_alive(candidate) and not _target_on_platform(candidate) and global_position.distance_to(candidate.global_position) <= nearest and _visible_target(candidate):
					nearest = global_position.distance_to(candidate.global_position)
					victim = candidate
		if victim != null and global_position.distance_to(victim.global_position) <= 280.0:
			_tech_left = 14.0 if boss_role == "chen" else 18.0
			_begin_tech("combo" if boss_role == "chen" else "shield", victim)
			return
	var attack_rate: float = get_attack_rate_scale()
	_attack_left = maxf(0.0, _attack_left - delta * attack_rate)
	_dash_cooldown = maxf(0.0, _dash_cooldown - delta)
	if has_meta(&"group_wall") and action != &"attack":
		_tick_skills(delta)
		facing = get_meta(&"group_wall")
		velocity = facing * minf(25.0, _get_speed())
		move_and_slide()
		_pose(&"move")
		return
	if action == &"dash":
		_step_dash(delta)
		return
	_tick_skills(delta)
	if action == &"attack":
		## 攻速状态中途变化也同步动画，和唯一伤害槽使用同一倍率。
		animated_sprite.speed_scale = attack_rate
		_swing_left -= delta * attack_rate
		if _swing_left <= 0.0:
			_resolve_swing()
			action = &"idle"
			_pose(&"move")
		return
	_wait_left = maxf(0.0, _wait_left - delta)
	if _wait_left > 0.0:
		animated_sprite.pause()
		return
	var target: Node2D = _pick_boss_target()
	if target != null and _attack_left <= 0.0 and not _needs_separation():
		var offset: Vector2 = target.global_position - global_position
		var radius: float = 48.0 if boss_role == "chen" else 44.0
		if offset.length() <= radius and (phase == 2 or _central_guard_active() or facing.dot(offset.normalized()) >= 0.0) and _visible_target(target):
			if (phase == 2 or _central_guard_active()) and offset.length_squared() > 0.01:
				facing = offset.normalized()
			_begin_swing()
			return
	if not get_meta(&"battle_formation", false) and _try_begin_dash(target):
		return
	var goal: Vector2 = global_position
	if (phase == 2 or _central_guard_active()) and target != null:
		goal = target.global_position
	elif not _patrol.is_empty():
		goal = _patrol[_patrol_index]
		if global_position.distance_to(goal) < 8.0:
			if _patrol_index + 1 < _patrol.size():
				_patrol_index += 1
			elif boss_role == "hoshiguma":
				_patrol_index = 0
			else:
				_patrol_finished = true
			goal = _patrol[_patrol_index]
	goal = _separation_goal(goal)
	var direction: Vector2 = _compute_move_direction(delta, goal) if global_position.distance_to(goal) > 3.0 else Vector2.ZERO
	velocity = direction * _get_speed() * (1.4 if phase == 2 else 1.0)
	move_and_slide()
	_repath_if_needed(delta, goal)
	if direction.length_squared() > 0.001:
		facing = direction.normalized()
		_pose(&"move")
	else:
		animated_sprite.pause()

## 仅陈二阶段追击地面目标时突进；保持既有协同接近位置。
func _try_begin_dash(target: Node2D, follow_up: bool = false) -> bool:
	if boss_role != "chen" or phase != 2 or not _target_alive(target) or _target_on_platform(target):
		return false
	if (not follow_up and _dash_cooldown > 0.0) or _dash_count >= 2 or _needs_separation():
		return false
	if global_position.distance_to(target.global_position) <= 56.0:
		return false
	var goal: Vector2 = _separation_goal(target.global_position)
	var direction: Vector2 = _compute_move_direction(0.0, goal)
	if direction.length_squared() < 0.001:
		return false
	_dash_direction = direction.normalized()
	_dash_left = maxf(0.01, dash_seconds)
	_dash_count += 1
	_dash_target = weakref(target)
	action = &"dash"
	facing = _dash_direction
	_pose(&"move")
	return true

## 用真实脚部碰撞推进；遇墙、失去目标或距离约束立即收尾。
func _step_dash(delta: float) -> void:
	var target: Node2D = _dash_target.get_ref() as Node2D if _dash_target != null else null
	if not _target_alive(target) or _target_on_platform(target) or _needs_separation():
		_finish_dash(false)
		return
	var speed: float = maxf(0.0, dash_distance) / maxf(0.01, dash_seconds)
	var step: float = minf(delta, _dash_left)
	var other: Node2D = _other_boss()
	var next_point: Vector2 = global_position + _dash_direction * speed * step
	if other != null and (next_point.distance_to(other.global_position) < BOSS_SEPARATION or next_point.distance_to(other.global_position) > BOSS_MAX_DISTANCE):
		_finish_dash(false)
		return
	var before: Vector2 = global_position
	velocity = _dash_direction * speed * step / maxf(delta, 0.000001)
	move_and_slide()
	_dash_left = maxf(0.0, _dash_left - delta)
	var blocked: bool = global_position.distance_to(before) < speed * step * 0.5
	if blocked or global_position.distance_to(target.global_position) <= 40.0:
		_finish_dash(false)
	elif _dash_left <= 0.0:
		_finish_dash(true)

## 最多接续一次；收尾可立即接普通斩击，伤害仍由原挥砍结算。
func _finish_dash(allow_follow_up: bool) -> void:
	var target: Node2D = _dash_target.get_ref() as Node2D if _dash_target != null else null
	action = &"idle"
	_dash_left = 0.0
	velocity = Vector2.ZERO
	if allow_follow_up and _try_begin_dash(target, true):
		return
	_dash_count = 0
	_dash_target = null
	_dash_cooldown = maxf(0.0, dash_cooldown_seconds)
	if _target_alive(target) and not _target_on_platform(target) and not _needs_separation() and global_position.distance_to(target.global_position) <= 48.0 and _visible_target(target):
		facing = global_position.direction_to(target.global_position)
		_begin_swing()

## 陈完成四巷巡逻并实际回到中央后，启用一阶段中央警戒。
func _central_guard_active() -> bool:
	return phase == 1 and boss_role == "chen" and _patrol_finished and _center_bounds.has_area()

## 优先主线玩家组，只有不存在存活玩家才追击支援。
func _pick_boss_target() -> Node2D:
	var focused: Node2D = _joint_focus_target()
	if focused != null:
		_chosen_target = weakref(focused)
		return focused
	var candidates: Array[Node] = get_tree().get_nodes_in_group(&"player")
	if phase == 1:
		candidates.append_array(get_tree().get_nodes_in_group(&"chapter4_support"))
	var best: Node2D = _nearest_alive(candidates)
	if best == null:
		best = _nearest_alive(get_tree().get_nodes_in_group(&"chapter4_support"))
	_chosen_target = weakref(best) if best != null else null
	return best

## Both actors read one Chen-owned focus order, avoiding conflicting independent locks.
func _joint_focus_target() -> Node2D:
	if phase != 2 or arrival_active:
		return null
	var other: Node2D = _other_boss()
	if other == null or other.get("phase") != 2 or other.get("arrival_active") == true:
		return null
	var leader: Node2D = self if boss_role == "chen" else other
	var reference: WeakRef = leader.get("_focus_target") as WeakRef
	var target: Node = reference.get_ref() as Node if reference != null else null
	return target as Node2D if float(leader.get("_focus_left")) > 0.0 and _target_alive(target) and not _target_on_platform(target) else null

## Select the ground target with the shortest combined worst-case approach.
func _select_joint_target(other: Node2D) -> Node2D:
	var candidates: Array[Node] = get_tree().get_nodes_in_group(&"player")
	var best: Node2D = null
	var best_cost: float = INF
	for candidate: Node in candidates:
		if not _target_alive(candidate) or _target_on_platform(candidate):
			continue
		var target: Node2D = candidate as Node2D
		var here: float = _focus_path_cost(global_position, target.global_position)
		var there: float = _focus_path_cost(other.global_position, target.global_position)
		var cost: float = maxf(here, there) + (here + there) * 0.25
		if cost < best_cost:
			best = target
			best_cost = cost
	return best

## Use authored ground paths for joint target selection rather than choosing through walls.
func _focus_path_cost(origin: Vector2, destination: Vector2) -> float:
	if _ground_routes == null:
		return origin.distance_to(destination)
	var path: PackedVector2Array = _ground_routes.call("find_path", origin, destination)
	if path.is_empty():
		return INF
	var length: float = 0.0
	var previous: Vector2 = origin
	for point: Vector2 in path:
		length += previous.distance_to(point)
		previous = point
	return length + previous.distance_to(destination)

## Sustained split pursuit or conflicting far targets triggers a finite joint attack.
func _tick_joint_focus(delta: float) -> void:
	if boss_role != "chen":
		return
	var other: Node2D = _other_boss()
	if phase != 2 or other == null or other.get("phase") != 2 or other.get("arrival_active") == true:
		_focus_left = 0.0
		_focus_target = null
		_split_chase_left = 0.0
		return
	if _focus_left > 0.0:
		_focus_left = maxf(0.0, _focus_left - maxf(delta, 0.0))
		if _focus_left <= 0.000001 or _joint_focus_target() == null:
			_focus_left = 0.0
			_focus_target = null
			_focus_cooldown = focus_cooldown_seconds
		return
	_focus_cooldown = maxf(0.0, _focus_cooldown - maxf(delta, 0.0))
	var own: Node2D = _chosen_target.get_ref() as Node2D if _chosen_target != null else null
	var other_ref: WeakRef = other.get("_chosen_target") as WeakRef
	var theirs: Node2D = other_ref.get_ref() as Node2D if other_ref != null else null
	var split: bool = _target_alive(own) and _target_alive(theirs) and own != theirs and not _target_on_platform(own) and not _target_on_platform(theirs)
	var kited: bool = split and ((global_position.distance_to(own.global_position) > 64.0 and other.global_position.distance_to(theirs.global_position) > 64.0) or (own.global_position.distance_to(theirs.global_position) > BOSS_MAX_DISTANCE and global_position.distance_to(other.global_position) > 112.0))
	_split_chase_left = _split_chase_left + maxf(delta, 0.0) if kited and _focus_cooldown <= 0.0 else 0.0
	if _split_chase_left + 0.000001 < focus_trigger_seconds:
		return
	var target: Node2D = _select_joint_target(other)
	_split_chase_left = 0.0
	if target == null:
		return
	_focus_target = weakref(target)
	_focus_left = focus_duration_seconds
	var approach: Vector2 = target.global_position - (global_position + other.global_position) * 0.5
	_focus_axis = approach.normalized().orthogonal() if approach.length_squared() > 0.01 else Vector2.RIGHT

## 其他存活Boss共享弱索敌与距离，离场不留下引用。
func _other_boss() -> Node2D:
	for node: Node in get_tree().get_nodes_in_group(&"chapter4_dual_boss"):
		if node != self and node.get_parent() == get_parent() and _target_alive(node) and node.get("active") == true:
			return node as Node2D
	return null

## 攻击前先尝试拉开四格，完成中的挥砍仍正常收尾。
func _needs_separation() -> bool:
	var other: Node2D = _other_boss()
	return other != null and (global_position.distance_to(other.global_position) < BOSS_SEPARATION - 1.0 or global_position.distance_to(other.global_position) > BOSS_MAX_DISTANCE)

## 通过原地面路径移动拉开距离，不直接移动或穿墙。
func _separation_goal(goal: Vector2) -> Vector2:
	var other: Node2D = _other_boss()
	if other == null:
		return goal
	var distance: float = global_position.distance_to(other.global_position)
	if distance > BOSS_MAX_DISTANCE:
		return other.global_position + other.global_position.direction_to(global_position) * (BOSS_MAX_DISTANCE - 16.0)
	var focused: Node2D = _joint_focus_target()
	if focused != null:
		var leader: Node2D = self if boss_role == "chen" else other
		var axis: Vector2 = leader.get("_focus_axis") as Vector2
		return focused.global_position + axis * (36.0 if boss_role == "chen" else -36.0)
	if distance >= BOSS_SEPARATION:
		return goal
	var away: Vector2 = global_position - other.global_position
	if away.length_squared() < 0.01:
		away = Vector2.LEFT if boss_role == "chen" else Vector2.RIGHT
	return other.global_position + away.normalized() * (BOSS_SEPARATION + 4.0)

## 排除已释放、倒地、死亡及离场节点，巡逻时只看前方近距目标。
func _nearest_alive(candidates: Array[Node]) -> Node2D:
	var best: Node2D = null
	var distance: float = INF
	var other: Node2D = _other_boss()
	var claimed: WeakRef = other.get("_chosen_target") as WeakRef if other != null else null
	var previous: Node = _chosen_target.get_ref() as Node if _chosen_target != null else null
	for node: Node in candidates:
		if not _target_alive(node) or _target_on_platform(node):
			continue
		var candidate: Node2D = node as Node2D
		var offset: Vector2 = candidate.global_position - global_position
		if _central_guard_active():
			if not _center_bounds.has_point(candidate.global_position):
				continue
		elif phase == 1 and (offset.length() > (48.0 if boss_role == "chen" else 44.0) or facing.dot(offset.normalized()) < 0.0):
			continue
		var score: float = offset.length_squared()
		if claimed != null and claimed.get_ref() == candidate:
			score += 1000000.0
		if candidate == previous:
			score *= 0.8
		if score < distance:
			distance = score
			best = candidate
	return best

## 存活契约适配Player和第四章支援，不缓存裸目标。
func _target_alive(node: Node) -> bool:
	return is_instance_valid(node) and node is Node2D and node.is_inside_tree() and not node.is_queued_for_deletion() and node.get("is_dead") != true and node.get("is_downed") != true and (node.get("current_hp") == null or float(node.get("current_hp")) > 0.0)

## 高台角色不进入地面索敌或普通挥击；长时间驻台由房间独立处罚。
func _target_on_platform(node: Node) -> bool:
	if not is_instance_valid(node):
		return false
	if preload("res://scene/chapter4/chapter4_platform_watch.gd").elevated(node):
		return true
	var platform_ref: Variant = node.get("platform")
	if platform_ref is WeakRef:
		return is_instance_valid((platform_ref as WeakRef).get_ref())
	return platform_ref is Node and is_instance_valid(platform_ref)

## 墙体遮挡攻击，角色实体不会遮住挥砍。
func _visible_target(target: Node2D) -> bool:
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, target.global_position, 1 | 16, [get_rid()])
	return get_world_2d().direct_space_state.intersect_ray(query).is_empty()

## 攻击锁朝向，刀光由实挥帧触发；八帧完整播放结束仍只结算一次。
func _begin_swing() -> void:
	_swing_visual_emitted = false
	_swing_fx = null
	## 同方向再次攻击必须从零帧开始，否则上一段残帧可能跳过实挥回调。
	animated_sprite.stop()
	action = &"attack"
	_pose(&"attack")
	_swing_left = float(animated_sprite.sprite_frames.get_frame_count(animated_sprite.animation)) / animated_sprite.sprite_frames.get_animation_speed(animated_sprite.animation)
	_attack_left = 1.6 if phase == 1 else 1.1
	velocity = Vector2.ZERO

## 原图实挥：陈四向第3帧；星熊侧向第2帧、正背第3帧（均为0基）。
func _on_swing_frame_changed() -> void:
	if _swing_visual_emitted or action != &"attack" or is_dead or arrival_active or transition_left > 0.0 or status.is_stunned() or is_attack_suppressed():
		return
	var key_frame: int = 2 if boss_role == "hoshiguma" and animated_sprite.animation in [&"attack_left", &"attack_right"] else 3
	if animated_sprite.frame != key_frame:
		return
	_swing_visual_emitted = true
	if _dragon_pending:
		_dragon_pending = false
		_effect("dragon")
	var radius: float = 48.0 if boss_role == "chen" else 44.0
	var tint: Color = Color(0.76, 0.94, 1.0) if boss_role == "chen" else Color(0.65, 1.0, 0.77)
	_swing_fx = preload("res://scene/chapter4/chapter4_slash_fx.gd").spawn(self, facing, radius, tint, 0.30)
	## 触发帧已有可见刃首，下一绘制帧无需再等视觉起步。
	if _swing_fx != null:
		_swing_fx.set("_elapsed", 1.0 / 60.0)

## 半圆逐目标结算一次；弱点击只选择更高最终伤害的类型。
func _resolve_swing() -> void:
	if is_dead or arrival_active or transition_left > 0.0 or status.is_stunned() or is_attack_suppressed():
		return
	var radius: float = 48.0 if boss_role == "chen" else 44.0
	var amount: float = (3.0 if boss_role == "chen" else 2.0) + _damage_bonus()
	for node: Node in get_tree().get_nodes_in_group(&"player") + get_tree().get_nodes_in_group(&"chapter4_support"):
		if not _target_alive(node) or _target_on_platform(node):
			continue
		var target: Node2D = node as Node2D
		var offset: Vector2 = target.global_position - global_position
		if offset.length() <= radius and facing.dot(offset.normalized()) >= 0.0 and _visible_target(target):
			var hit_kind: StringName = _weakpoint_kind(target, amount) if boss_role == "chen" else &"direct"
			_hit_target(target, amount + (preload("res://scene/chapter5/chapter5_boss_auras.gd").spell_bonus(self) if hit_kind == &"spell" else 0.0), hit_kind)

## 物理保底半点与法术无保底一致；只发送原始伤害一次，目标负责扣防。
func _weakpoint_kind(target: Node, amount: float) -> StringName:
	var defense: float = float(target.call("get_defense")) if target.has_method("get_defense") else 0.0
	var resistance: float = float(target.call("get_magic_resistance")) if target.has_method("get_magic_resistance") else 0.0
	return &"spell" if maxf(0.0, amount + preload("res://scene/chapter5/chapter5_boss_auras.gd").spell_bonus(self) - resistance) > maxf(0.5, amount - defense) else &"direct"

## 支援与玩家沿用真实伤害接口，避免重复减防。
func _hit_target(target: Node, amount: float, kind: StringName) -> void:
	if not _target_alive(target):
		return
	if target.has_method("take_unit_damage"):
		target.call("take_unit_damage", amount, kind, "enemy")
	elif target.has_method("take_damage"):
		target.call("receive_attack", amount, kind, self) if target.has_method("receive_attack") else target.call("take_damage", amount, kind)

## 读取房间光环，自身是否豁免由房间统一判定。
func _damage_bonus() -> float:
	return float(controller.call("boss_damage_bonus", self)) if is_instance_valid(controller) and controller.has_method("boss_damage_bonus") else 0.0

## 荆棘反伤使用独立基础值，不受陈或其他攻击光环加成。
func _thorns_damage() -> float:
	return 1.0

## 星熊技能防御仅作用于自己，其他光环由房间统一给出。
func get_defense_before_theft() -> float:
	var aura: float = float(controller.call("boss_defense_bonus", self)) if is_instance_valid(controller) and controller.has_method("boss_defense_bonus") else 0.0
	return super.get_defense_before_theft() + aura + (1.0 if thorns_left > 0.0 else 0.0)

## 每帧冷却槽最多尝试一次，失败保持就绪并适度退避。
func _tick_skills(delta: float) -> void:
	for key: String in _skill_left:
		_skill_left[key] = maxf(0.0, float(_skill_left[key]) - delta)
	if float(_skill_left.get("restore", 1.0)) <= 0.0:
		var restored: bool = _restore_gate()
		_skill_left["restore"] = (16.0 if boss_role == "chen" and phase == 2 else 18.0) if restored else 1.0
	if float(_skill_left.get("secondary", 1.0)) <= 0.0:
		var success: bool = false
		if boss_role == "chen":
			success = _call_bool("boss_execute_support", [self, 160.0]) if phase == 2 else _call_bool("boss_reinforce_gate", [self])
		elif phase == 2 and not _effect_active("shield"):
			thorns_left = 4.0 if RunMode.is_battle() else _rule_duration(&"thorns_seconds", Chapter4BossRules.THORNS_SECONDS)
			queue_redraw()
			success = true
			_effect("thorns")
		elif phase == 1:
			success = _call_bool("boss_lock_gate", [self, _rule_duration(&"lock_seconds", 8.0)])
		_skill_left["secondary"] = (12.0 if boss_role == "chen" else 16.0) if phase == 2 and success else 20.0 if success else 1.0
	if phase == 2 and float(_skill_left.get("effect", 1.0)) <= 0.0:
		if boss_role == "chen":
			if action != &"attack" and not _dragon_pending:
				var cast_target: Node2D = _pick_boss_target()
				if cast_target != null and global_position.distance_squared_to(cast_target.global_position) > 0.01:
					facing = cast_target.global_position.direction_to(global_position) * -1.0
				_dragon_pending = true
				_begin_swing()
				_skill_left["effect"] = 24.0
		elif thorns_left <= 0.0 and not _effect_active("shield"):
			_skill_left["effect"] = 20.0
			_effect("shield")

## 来源旋盾存活时不允许荆棘；缺失房间接口保留测试替身兼容。
func _effect_active(kind: String) -> bool:
	return _call_bool("boss_effect_active", [self, kind])

## 陈二阶段立刻还门加增援；星熊二阶段还门加八秒锁。
func _restore_gate() -> bool:
	var delay: float = 0.0 if phase == 2 else 3.0 if boss_role == "chen" else 2.0
	return _call_bool("boss_restore_gate", [self, delay, phase == 2 and boss_role == "chen", _rule_duration(&"lock_seconds", 8.0) if phase == 2 and boss_role == "hoshiguma" else 0.0])

## 优先读取房间的可编辑Boss规则，测试替身及缺失字段保留默认。
func _rule_duration(key: StringName, fallback: float) -> float:
	if not is_instance_valid(controller):
		return fallback
	var rules: Resource = controller.get("boss_rules") as Resource
	if rules == null:
		return fallback
	var value: Variant = rules.get(key)
	return maxf(0.0, float(value)) if value is float or value is int else fallback

## 可选房间接口缺失时技能失败，不产生无主队列。
func _call_bool(method: String, arguments: Array) -> bool:
	return bool(controller.callv(method, arguments)) if is_instance_valid(controller) and controller.has_method(method) else false

## 技能特效和伤害生命周期属于房间，离场统一取消。
func _effect(kind: String) -> void:
	if is_instance_valid(controller) and controller.has_method("boss_spawn_effect"):
		var effect: Variant = controller.call("boss_spawn_effect", self, kind)
		if effect is Node2D:
			_ultimate_effect = weakref(effect)
			_ultimate_charge_seconds = maxf(0.001, float(_skill_left["effect"]) - float(effect.get("lifetime")))

## 二阶段大招从技能槽充能，出刀前保持满格；启动后跟随技能实体显示剩余时间。
func ultimate_meter() -> Vector2:
	if phase != 2 or is_dead or arrival_active:
		return Vector2(-1.0, 0.0)
	var effect: Node = _ultimate_effect.get_ref() as Node if _ultimate_effect != null else null
	if is_instance_valid(effect) and bool(effect.get("active")):
		return Vector2(1.0 - float(effect.get("age")) / maxf(float(effect.get("lifetime")), 0.001), 1.0)
	if _dragon_pending:
		return Vector2(1.0, 0.0)
	return Vector2(1.0 - float(_skill_left.get("effect", 0.0)) / maxf(_ultimate_charge_seconds, 0.001), 0.0)

## 无敌状态也供现有队员AI过滤。
func is_centurion_invulnerable() -> bool:
	return not active or arrival_active or transition_left > 0.0

## 星熊荆棘期间逐击反伤，供队友AI回避。
func reflects_attacks() -> bool:
	return boss_role == "hoshiguma" and thorns_left > 0.0

## 所有原有Player命中入口转到有来源的统一结算。
func _take_damage(amount: float, source: Player = null, damage_kind: StringName = &"direct", ignore_defense: bool = false, defense_scale: float = 1.0) -> void:
	receive_boss_damage(amount, source, damage_kind, ignore_defense, defense_scale)

## 第四章支援可用此接口保留实际来源，反伤永不波及任意最近单位。
func receive_boss_damage(amount: float, source: Node = null, kind: StringName = &"direct", ignore_defense: bool = false, defense_scale: float = 1.0) -> void:
	if is_dead or is_centurion_invulnerable() or amount <= 0.0:
		return
	var reflect: bool = boss_role == "hoshiguma" and thorns_left > 0.0 and _target_alive(source)
	var reduced: float = resolve_received_damage(amount, kind, ignore_defense, defense_scale, source)
	if RunMode.is_battle():
		if is_instance_valid(strike):
			reduced *= float(strike.call("damage_scale", self, source))
		elif boss_role == "chen" and phase == 2 and _return_left <= 0.0 and kind not in [&"melee", BLEED_DAMAGE_KIND] and _target_alive(source) and global_position.distance_to((source as Node2D).global_position) > 48.0:
			if _ranged_window > 0.0 and can_begin_tech():
				_return_left = 10.0
				_begin_tech("return", source as Node2D)
			_ranged_window = 1.0
	if reduced > 0.0:
		if shared_pool:
			if is_instance_valid(controller) and controller.has_method("damage_shared_pool"):
				## 共享血池同样走藏品队伍命中钩子，与普通扣血口径一致
				var party_role: String = CollectibleCombat.party_role(source)
				var dealt: float = CollectibleCombat.modify_hit(self, reduced, source, party_role) if not party_role.is_empty() else reduced
				if kind != BLEED_DAMAGE_KIND:
					dealt *= CollectibleCombat.vulnerability_multiplier(self) ## 裂伤固定0.5，与普通扣血口径一致不吃易伤
				damage_receipt_serial += 1
				controller.call("damage_shared_pool", dealt, source)
				_trigger_hit_blink(source as Node2D, kind)
				if not party_role.is_empty():
					CollectibleCombat.after_hit(self, source)
		else:
			super._apply_resolved_damage(reduced, source as Player, kind)
			if not is_dead and phase == 1 and current_hp <= float(max_hp) * 0.5:
				force_phase_two()
	if reflect and not is_dead and _target_alive(source):
		if RunMode.is_battle() and is_in_group(&"chapter4_dual_boss"):
			if _reflect_cd.has(source.get_instance_id()):
				return
			_reflect_cd[source.get_instance_id()] = 0.5
		var hit_positions: Array[Vector2] = [(source as Node2D).global_position]
		preload("res://scene/chapter4/chapter4_skill_flash.gd").spawn(self, &"thorns", hit_positions)
		_hit_target(source, _thorns_damage(), &"spell")

## 兼容无来源队伍攻击；正常敌方伤害不能命中同阵营。
func take_unit_damage(amount: float, kind: StringName, attacker_team: String) -> void:
	if attacker_team != "enemy":
		receive_boss_damage(amount, null, kind)

## 普通死亡不能独立释放共享Boss，只有房间终结可以进入死亡流程。
func _die() -> void:
	if is_dead or (shared_pool and not _shared_death):
		return
	_cancel_swing()
	_cancel_source_skills()
	active = false
	arrival_active = false
	animated_sprite.position = Vector2.ZERO
	animated_sprite.modulate.a = 1.0
	thorns_left = 0.0
	queue_redraw()
	action = &"dead"
	collision_layer = 0
	collision_mask = 0
	super._die()
	defeated.emit(self)

## 房间共享池耗尽后同步调用两位Boss的唯一死亡入口。
func die_from_shared_pool() -> void:
	if is_dead:
		return
	_shared_death = true
	current_hp = 0.0
	_die()

## 清除单个挥砍槽，不连接延迟伤害信号。
func _cancel_swing() -> void:
	if is_instance_valid(strike):
		strike.call("cancel")
	if action == &"dash":
		_dash_cooldown = maxf(0.0, dash_cooldown_seconds)
	_dash_left = 0.0
	_dash_count = 0
	_dash_target = null
	if _dragon_pending and phase == 2 and not is_dead:
		## 出刀前遭眩晕等中断只短暂退避，不浪费完整剑气冷却。
		_skill_left["effect"] = minf(float(_skill_left.get("effect", 1.0)), 1.0)
	_dragon_pending = false
	if is_instance_valid(_swing_fx):
		_swing_fx.queue_free()
	_swing_fx = null
	action = &"idle"
	_swing_left = 0.0
	velocity = Vector2.ZERO

## 来源转换、死亡和场景离开均解除未完成门施法及特效。
func _cancel_source_skills() -> void:
	if is_instance_valid(controller) and controller.has_method("boss_cancel_skills"):
		controller.call("boss_cancel_skills", self)

## 外部释放同样清理来源，房间可能已先退出。
func _exit_tree() -> void:
	if is_instance_valid(strike):
		strike.call("cancel")
	_cancel_source_skills()

## 使用原生上下左右动作，保持实际朝向与视觉一致。
func _pose(kind: StringName) -> void:
	var suffix: String = "right" if absf(facing.x) > absf(facing.y) and facing.x > 0.0 else "left" if absf(facing.x) > absf(facing.y) else "back" if facing.y < 0.0 else "front"
	var animation: StringName = StringName(str(kind) + "_" + suffix)
	if not animated_sprite.sprite_frames.has_animation(animation):
		return
	animated_sprite.speed_scale = get_attack_rate_scale() if kind == &"attack" else 1.0
	animated_sprite.flip_h = false
	if kind == &"move":
		_play_directional_move(animation)
	else:
		animated_sprite.play(animation)

## 荆棘为脚下椭圆黑刺环，随技能周期轻微转动，不覆盖人物或改变防御。
func _draw() -> void:
	if thorns_left <= 0.0 or is_dead:
		return
	var center: Vector2 = Vector2(0.0, 1.0)
	var dark: Color = Color("#10141b")
	var rim: Color = Color("#3b4655")
	var ring: PackedVector2Array = PackedVector2Array()
	for index: int in range(49):
		var angle: float = TAU * float(index) / 48.0
		ring.append(center + Vector2(cos(angle) * 18.0, sin(angle) * 8.0))
	draw_polyline(ring, dark, 3.0, false)
	draw_polyline(ring, rim, 1.0, false)
	for index: int in range(12):
		var angle: float = TAU * float(index) / 12.0 + thorns_left * 0.18
		var root_point: Vector2 = center + Vector2(cos(angle) * 18.0, sin(angle) * 8.0)
		var outward: Vector2 = Vector2(cos(angle), sin(angle) * 0.65)
		var side: Vector2 = outward.orthogonal().normalized()
		var tip: Vector2 = root_point + outward * 5.0
		draw_colored_polygon(PackedVector2Array([root_point + side * 2.0, tip, root_point - side * 2.0]), dark)
		draw_line(root_point, tip, rim, 1.0, false)

## 阵型指令与场上大招优先，普攻可在合击前收尾。
func can_begin_tech() -> bool:
	return active and not is_dead and not arrival_active and transition_left <= 0.0 and not status.is_stunned() and not is_attack_suppressed() and not is_instance_valid(strike) and not get_meta(&"battle_formation", false) and not _dragon_pending and thorns_left <= 0.0 and not _effect_active("dragon" if boss_role == "chen" else "shield")

## 第四层共享池与第五层编队复用，发起者固定为陈。
func try_pair_strike(hoshi: Node2D) -> bool:
	if not RunMode.is_battle() or boss_role != "chen" or not can_begin_tech() or not is_instance_valid(hoshi) or hoshi.get("boss_role") != "hoshiguma" or not hoshi.call("can_begin_tech"):
		return false
	var target: Node2D = _pick_boss_target()
	if target == null:
		return false
	_begin_tech("pair", target, hoshi)
	return true

## 单人技与合击使用同一种可中断节点。
func _begin_tech(kind: String, target: Node2D, partner: Node2D = null) -> void:
	var skill: Node2D = preload("res://scene/chapter4/lungmen_strike.gd").new()
	add_child(skill)
	skill.call("begin", self, kind, target, partner)
