## ===== 碎骨独立AI：地面跟队射击、高台架枪、弹爆危险撤收 =====
extends SquadAIBase
class_name SkullAI

var _decision_left: float = 0.0 ## 榴弹决策节奏。
var _unproductive_platform: float = 0.0 ## Leave a platform that cannot reach its target.
var _platform_retry: float = 0.0 ## 避免危险撤收后立即回台。
const SPREAD_ELEVATED: Array[float] = [-6.0, -3.0, 0.0, 3.0, 6.0] ## 台上五散弹偏角（度）。
const SPREAD_GROUND: Array[float] = [-8.0, 0.0, 8.0] ## 地面三散弹偏角（度）。
const BEST_SCORE_FACTOR: float = 0.4 ## 评分最低倍率：对线0.5 × 精英0.8。

## 先写输入再由碎骨执行，沿用公共导航和安全支援。
func _physics_process(delta: float) -> void:
	if not _prepare(delta):
		return
	var actor: SkullActor = _target as SkullActor
	if actor == null:
		return
	_decision_left = maxf(0.0, _decision_left - delta)
	_platform_retry = maxf(0.0, _platform_retry - delta)
	var partner: SquadActor = _partner()
	var enemy: Enemy = _choose_enemy()
	actor.ai_shoot_input = actor.global_position.direction_to(enemy.global_position) if enemy != null else Vector2.ZERO
	actor.ai_allow_melee = false
	var danger: float = _position_risk(actor.global_position, 0.65)
	if actor.is_elevated:
		actor.ai_move_input = Vector2.ZERO
		## 制高光环覆盖到敌人就算在输出（虚弱/冻结破防），即使枪被压制II锁住也不算白站。
		var aura: float = actor._ks_stat("high_ground", "high_ground_radius")
		var weakening: bool = enemy != null and aura > 0.0 and actor.global_position.distance_to(enemy.global_position) <= aura
		var unreachable: bool = enemy != null and not weakening and not _shot_aligned(enemy) and (actor.global_position.distance_to(enemy.global_position) > 160.0 or actor.grenade_charges <= 0)
		_unproductive_platform = _unproductive_platform + delta if unreachable else 0.0
		## 架枪：台上射速更高、下台还有补能收益，多等一会儿再判定白站。
		var patience: float = 2.4 if actor._ks_stat("mount_gun", "elevated_fire_bonus") > 0.0 else 1.2
		var laser_risk: float = chapter3_laser_risk(_laser_cache, actor.global_position, Vector2.ZERO, 0.8)
		var safe_exit: bool = true
		if laser_risk > 0.0 and is_instance_valid(actor.platform):
			var exit_point: Vector2 = actor.platform.find_exit(actor)
			safe_exit = exit_point.is_finite() and chapter3_laser_risk(_laser_cache, exit_point, Vector2.ZERO, 0.8) < laser_risk
		if safe_exit and (danger > 0.45 or enemy == null or _unproductive_platform > patience or (partner != null and partner.is_downed)) and actor.request_platform_toggle():
			_platform_retry = 3.0
			return
		if enemy != null and _decision_left <= 0.0:
			var point: Vector2 = enemy.global_position
			if actor.global_position.distance_to(point) <= 160.0:
				actor.grenade_aim = point
				if actor.form_buff_time_left <= 0.0:
					actor.request_grenade()
			_decision_left = 0.6
		return
	_unproductive_platform = 0.0
	if enemy != null and actor.global_position.distance_to(enemy.global_position) <= actor.get_attack_radius() and _point_line_clear(actor.global_position, enemy.global_position):
		actor.request_ground_slash()
	var move: Vector2 = Vector2.ZERO
	if partner != null and partner.is_downed:
		move = _support_move(partner)
	else:
		var item: Pickup = _choose_safe_pickup()
		if item != null:
			move = _toward(item.global_position, 2.0)
		elif enemy != null:
			var platform: TacticalPlatform = _choose_platform(enemy)
			if platform != null and danger < 0.4 and _platform_retry <= 0.0:
				if actor.global_position.distance_to(platform.global_position) <= platform.interaction_radius and actor.request_platform_toggle():
					actor.ai_move_input = Vector2.ZERO
					return
				var side: Vector2 = platform.global_position.direction_to(actor.global_position)
				move = _toward(platform.global_position + side * 24.0, 2.0)
			else:
				var offset: Vector2 = enemy.global_position - actor.global_position
				## 只有看得见（同侧）的近敌才后撤；隔墙的近敌不后撤，否则会在墙两边来回踱步。
				if offset.length() < 60.0 and _point_line_clear(actor.global_position, enemy.global_position):
					move = _wall_slide_direction(-offset.normalized())
				elif offset.length() > 110.0 or not _shot_aligned(enemy):
					move = _pursue_enemy_move(enemy, 90.0)
		else:
			move = _support_move(partner)
	move = _separate_teammates(move)
	var speed: float = _actual_move_speed()
	if danger > 0.3:
		move = _safe_motion(move, speed, 0.4)
		actor.is_rescuing = false
	var laser_escape: Dictionary = chapter3_laser_escape(actor, move, speed)
	if bool(laser_escape["active"]):
		actor.is_rescuing = false
		actor.ai_move_input = laser_escape["move"] as Vector2
	else:
		actor.ai_move_input = _stabilize_move(move)

## 优先具有有效八向射线的敌人，未对线时继续靠近寻找站位。
func _choose_enemy() -> Enemy:
	var best: Enemy = null
	var score: float = INF
	for enemy: Enemy in _scan_enemies():
		if enemy.reflects_attacks():
			continue
		var value: float = _target.global_position.distance_to(enemy.global_position)
		## 距离乘最低倍率仍不优于当前最佳，就不必做对线与视线射线判断，结果不变。
		if value * BEST_SCORE_FACTOR >= score:
			continue
		if _shot_aligned(enemy):
			value *= 0.5
		elif not _point_line_clear(_target.global_position, enemy.global_position):
			value *= 1.8 ## 隔墙敌人降级，优先打看得见的。
		if enemy.is_elite:
			value *= 0.8
		if value < score:
			score = value
			best = enemy
	return best

## 检查三散弹的实际方向，避免任意角度瞄准被八向吸附后打空。
func _shot_aligned(enemy: Enemy) -> bool:
	return _shot_aligned_from(_target.global_position, enemy)

## Platform choice uses its actual firing origin, not the current ground position.
## 视线与偏角无关：任一散弹几何上对准后只打一次视线射线。
func _shot_aligned_from(origin: Vector2, enemy: Enemy) -> bool:
	var offset: Vector2 = enemy.global_position - origin
	var aim: Vector2 = _target.snap_attack_direction(offset)
	var spread: Array[float] = SPREAD_ELEVATED if (_target as SkullActor).is_elevated else SPREAD_GROUND
	var radius: float = enemy.config.collision_radius if enemy.config != null else 5.0
	for angle: float in spread:
		var direction: Vector2 = aim.rotated(deg_to_rad(angle))
		if offset.dot(direction) > 0.0 and absf(offset.cross(direction)) <= radius + 2.0:
			return _point_line_clear(origin, enemy.global_position)
	return false

## 只选择附近、空置且能覆盖当前敌人的固定高台。
func _choose_platform(enemy: Enemy) -> TacticalPlatform:
	var actor: SkullActor = _target as SkullActor
	if actor.mount_cooldown > 0.0 and actor.speed_buff_time_left <= 0.0:
		return null
	var best: TacticalPlatform = null
	var score: float = 160.0
	for node: Node in get_tree().get_nodes_in_group(&"tactical_platform"):
		var platform: TacticalPlatform = node as TacticalPlatform
		if platform == null or (platform.occupant != null and is_instance_valid(platform.occupant.get_ref())):
			continue
		if platform.global_position.distance_to(enemy.global_position) > 160.0 or not _shot_aligned_from(platform.global_position, enemy):
			continue
		var value: float = actor.global_position.distance_to(platform.global_position)
		if value < score and _position_risk(platform.global_position, 0.5) < 0.6:
			score = value
			best = platform
	return best
