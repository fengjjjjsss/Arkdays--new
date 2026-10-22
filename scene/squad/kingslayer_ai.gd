extends "res://scene/squad/squad_ai_base.gd"
class_name KingslayerAI

## ===== 弑君者独立近战策略：刀距边缘、择机突进和真实危急闪避 =====
@export var target_lock_duration: float = 0.9 ## 保持同一敌人，避免逐帧改向。
@export var reaction_interval: float = 0.18 ## 有限反应速度，不完美读心。
@export var offensive_dodge_cooldown: float = 1.2 ## 避免连续消耗突进储能。
var _combat_target: Enemy = null
var _lock_left: float = 0.0
var _reaction_left: float = 0.0
var _offense_left: float = 0.0
const DIRECTIONS: Array[Vector2] = [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP, Vector2(0.7071, 0.7071), Vector2(-0.7071, 0.7071), Vector2(0.7071, -0.7071), Vector2(-0.7071, -0.7071)]

## 支援优先，近战移动和闪避不借用远程射击算法。
func _physics_process(delta: float) -> void:
	if not _prepare(delta):
		return
	_lock_left = maxf(_lock_left - delta, 0.0)
	_reaction_left = maxf(_reaction_left - delta, 0.0)
	_offense_left = maxf(_offense_left - delta, 0.0)
	var partner: SquadActor = _partner()
	var move: Vector2 = Vector2.ZERO
	if partner != null and partner.is_downed and _can_rescue(partner):
		debug_branch = "rescue"
		move = _support_move(partner)
	else:
		var item: Pickup = _choose_safe_pickup()
		if item != null and not _has_empowered_offense():
			debug_branch = "pickup"
			move = _toward(item.global_position, 2.0)
		else:
			_choose_combat_target()
			if _combat_target != null and (partner == null or _has_low_combat_pressure() or _has_empowered_offense() or _target.global_position.distance_to(partner.global_position) <= _cohesion_limit("kingslayer")):
				debug_branch = "combat"
				move = _combat_move()
			else:
				debug_branch = "follow"
				move = _support_move(partner)
	## 孤注零血行动免疫伤害：不闪避、不找掩体、不避险，只追击续时。
	var last_stand: bool = _in_last_stand()
	if _reaction_left <= 0.0:
		_reaction_left = reaction_interval
		if not last_stand:
			_try_emergency_dodge()
	var cover_move: Vector2 = _cover_move()
	var target_alive: bool = is_instance_valid(_combat_target) and not _combat_target.is_dead
	if not cover_active and (partner == null or not partner.is_downed) and (last_stand or target_alive and _roll_through_value(_combat_target) >= 1.0 or _position_risk(_target.global_position, 0.8) < 0.7):
		_try_offensive_dodge()
	if cover_active:
		debug_branch = "cover"
		move = cover_move
		_target.is_rescuing = false
	move = _separate_teammates(move)
	var speed: float = _actual_move_speed()
	if not last_stand and _position_risk(_target.global_position, 0.4, move * speed) > 1.1:
		debug_branch += "+safe"
		move = _safe_motion(move, speed, 0.3)
		_target.is_rescuing = false
	if "ai_allow_melee" in _target:
		_target.set("ai_allow_melee", _melee_safe_to_commit())
	var laser_escape: Dictionary = chapter3_laser_escape(_target, move, speed)
	if bool(laser_escape["active"]):
		_target.is_rescuing = false
		_target.ai_move_input = laser_escape["move"] as Vector2
	else:
		_target.ai_move_input = _stabilize_move(move)
	_target.ai_shoot_input = Vector2.ZERO

## 稳定锁敌；死亡立即重新选择，锁定到期才重新比较距离。
func _choose_combat_target() -> void:
	if is_instance_valid(_combat_target) and not _combat_target.is_dead and not _combat_target.is_queued_for_deletion() and not (_combat_target.has_method("is_centurion_invulnerable") and _combat_target.call("is_centurion_invulnerable")) and _can_target_enemy(_combat_target) and _lock_left > 0.0 and not _unsafe_finishing_target(_combat_target):
		var urgent: Enemy = null
		for enemy: Enemy in _scan_enemies():
			if not _can_target_enemy(enemy):
				continue
			var distance: float = _target.global_position.distance_to(enemy.global_position)
			if enemy.config != null and enemy.config.move_speed >= 90.0 and distance < 65.0 and _enemy_priority(enemy, _partner()) < _enemy_priority(_combat_target, _partner()) * 0.65:
				urgent = enemy
				break
		if urgent == null:
			return
		_combat_target = urgent
		_lock_left = target_lock_duration
		return
	_combat_target = null
	var best_score: float = INF
	for enemy: Enemy in _scan_enemies():
		if not _can_target_enemy(enemy):
			continue
		var score: float = _enemy_priority(enemy, _partner())
		if _has_empowered_offense() and _target.global_position.distance_to(enemy.global_position) <= _attack_radius():
			score *= 0.6
		if _unsafe_finishing_target(enemy):
			score += 10000.0
		if score < best_score:
			best_score = score
			_combat_target = enemy
	_lock_left = target_lock_duration

## 普通保持刀距边缘，健康强化进入稍内侧刀圈；刀光可隔墙，身体不穿墙。
func _combat_move() -> Vector2:
	var radius: float = _attack_radius()
	var aggressive: bool = _has_empowered_offense()
	var inset: float = 8.0 if aggressive else 3.0
	var offset: Vector2 = _combat_target.global_position - _target.global_position
	var distance: float = offset.length()
	if _combat_target is Boss and _combat_target._combat_target == _target and (_combat_target as Boss)._attack_timer <= 0.65 and _target.dodge_charges == 0 and distance < 90.0:
		return _wall_slide_direction(-offset.normalized())
	if _combat_target.config != null and _combat_target.config.explode_on_death:
		var damage: float = _target.get_attack_damage()
		if _combat_target.current_hp <= damage and not _can_finish_explosive(_combat_target):
			radius = maxf(radius, _combat_target.config.explode_radius + 14.0)
	if (not _combat_target is Boss and _has_low_combat_pressure() or aggressive) and not _unsafe_finishing_target(_combat_target):
		var snapped: Vector2 = _target.snap_attack_direction(offset)
		var aligned: bool = _target.can_thrust_hit(offset, _target.get_thrust_target_radius(_combat_target), snapped) if _target.attack_override == SquadActor.AttackOverride.THRUST else true
		if distance > radius + 6.0 or _target.attack_override == SquadActor.AttackOverride.THRUST and not aligned:
			return _pursue_enemy_move(_combat_target, radius - inset)
	if not _segment_clear(_target.global_position, _combat_target.global_position):
		return _toward(_combat_target.global_position, radius - inset) if distance > radius else Vector2.ZERO
	if distance > radius - inset + 2.0:
		# 接刀最后一小段减速，风险预测不把自己当成会继续穿过敌人身体。
		var speed: float = _actual_move_speed()
		var approach: float = clampf((distance - radius + inset) / maxf(speed * 0.2, 1.0), 0.05, 1.0)
		return _toward(_combat_target.global_position, radius - inset) * approach
	if distance < radius - inset - 3.0:
		var away: Vector2 = -offset.normalized() if distance > 0.1 else Vector2.LEFT
		var correction: float = clampf((radius - inset - distance) / 12.0, 0.2, 1.0)
		return _wall_slide_direction(away) * correction
	return Vector2.ZERO

## 当前形态的真实刀距来自角色配置，数值调整无需复制到AI。
func _attack_radius() -> float:
	return _target.get_attack_radius()

## 弑君者优先近邻形态强化；状态强化期间扳机过载与穿甲弹不叠加，不去捡。
func _pickup_weight(config: PickupConfig) -> float:
	if _target.sprint_time_left > 0.0 and config.pickup_type in [PickupConfig.PickupType.RAPID, PickupConfig.PickupType.PIERCE]:
		return INF
	return 0.45 if config.pickup_type == PickupConfig.PickupType.SPIRAL else 1.0

## 扫描真实敌方弹体，计算迫近方向和短期最近距离。
func _incoming_projectiles() -> Array[Node2D]:
	var projectiles: Array[Node2D] = []
	_collect_projectiles(get_tree().current_scene, projectiles)
	return projectiles

## 子弹可能挂在场景中间容器，递归收集避免漏检。
func _collect_projectiles(node: Node, projectiles: Array[Node2D]) -> void:
	if node == null:
		return
	if (node is RangedBullet or node is BossBullet) and not node.is_queued_for_deletion():
		projectiles.append(node as Node2D)
	for child: Node in node.get_children():
		_collect_projectiles(child, projectiles)

## 即将命中的子弹或贴身围攻才闪避，救援时也允许中断避险。
func _try_emergency_dodge() -> bool:
	if _target.dodge_charges <= 0 or _target.dodge_time_left > 0.0 or _target.dodge_protection_left > 0.0:
		return false
	var preferred: Vector2 = Vector2.ZERO
	var emergency: bool = false
	var danger: bool = false
	var close_count: int = 0
	for enemy: Enemy in _scan_enemies():
		var offset: Vector2 = _target.global_position - enemy.global_position
		if enemy is Boss and enemy._combat_target == _target and (enemy as Boss)._attack_timer <= 0.28 and offset.length() < 88.0:
			danger = true
			emergency = true
			preferred += offset.normalized().orthogonal() * 3.0
		if offset.length() < 21.0:
			close_count += 1
			preferred += offset.normalized()
			if offset.length() < 14.0:
				emergency = true
	if close_count >= 2:
		danger = true
		emergency = true
	elif close_count > 0 and _target.current_hp <= 1:
		danger = true
		emergency = true
	if emergency:
		danger = true
	## 防反：斩击0.08~0.30秒窗口内刀距里的敌弹会被抵消/反射，窗口内到达的子弹不必交闪避。
	var deflect_until: float = -1.0
	if _target._ks_stat("counter", "deflect_level") >= 1.0 and _target._attack_elapsed >= 0.0 and _target._attack_elapsed < 0.30:
		deflect_until = 0.30 - maxf(_target._attack_elapsed, 0.08)
	for projectile: Node2D in _incoming_projectiles():
		var heading: Vector2 = projectile.get("direction")
		var speed: float = float(projectile.get("speed"))
		var offset: Vector2 = _target.global_position - projectile.global_position
		var along: float = offset.dot(heading)
		var lateral: float = absf(offset.cross(heading))
		if deflect_until > 0.0 and along / maxf(speed, 1.0) <= deflect_until:
			continue
		if along > 0.0 and lateral < 11.0 and along / maxf(speed, 1.0) < 0.38:
			danger = true
			emergency = emergency or along / maxf(speed, 1.0) < 0.23
			var side: Vector2 = heading.orthogonal()
			if side.dot(offset) < 0.0:
				side = -side
			preferred += side * 2.0
	for hazard: Floor2Telegraph in _active_telegraphs():
		if hazard._remaining <= 0.28 and hazard._contains_target(_target.global_position):
			danger = true
			emergency = true
			var away: Vector2 = hazard.global_position.direction_to(_target.global_position)
			if hazard.sector_angle > 0.0:
				away -= hazard.global_transform.x.normalized()
			if away.is_zero_approx():
				away = Vector2.UP
			preferred += away.normalized() * 3.0
	_refresh_risk_sources()
	for bomb: BombMarker in _bomb_cache:
		if is_instance_valid(bomb) and bomb._timer <= 0.28 and _target.global_position.distance_to(bomb.global_position) <= bomb.blast_radius + 6.0:
			danger = true
			emergency = true
			var away: Vector2 = bomb.global_position.direction_to(_target.global_position)
			preferred += (away if not away.is_zero_approx() else Vector2.UP) * 3.0
	if not danger or (_target.dodge_charges == 1 and not emergency):
		return false
	var pending_hit: bool = _target._attack_elapsed >= 0.0 and not _target._attack_hit
	if pending_hit and not emergency:
		return false
	var direction: Vector2 = _safe_dodge_direction(preferred)
	if direction == Vector2.ZERO:
		return false
	_target.is_rescuing = false
	if _target.request_dodge(direction):
		_offense_left = offensive_dodge_cooldown
		return true
	return false

## 安全直线路径突进，只在落点进入刀圈且不贴脸时使用。
func _try_offensive_dodge() -> bool:
	if not is_instance_valid(_combat_target) or _combat_target.is_dead or _combat_target.is_queued_for_deletion() or _offense_left > 0.0 or _target.dodge_time_left > 0.0 or _target.is_rescuing or cover_active:
		return false
	var radius: float = _attack_radius()
	var offset: Vector2 = _combat_target.global_position - _target.global_position
	var distance: float = offset.length()
	if _try_roll_through(offset):
		return true
	if distance <= radius or _target._attack_elapsed >= 0.0 or _combat_target.config != null and _combat_target.config.explode_on_death:
		return false
	if _target.dodge_charges < 2 and not (_has_empowered_offense() and not _combat_target is Boss):
		var damage: float = _target.get_attack_damage()
		if _target.dodge_charges == 0 or _combat_target.current_hp > damage:
			return false
	var direction: Vector2 = offset.normalized()
	var landing: Vector2 = _target.global_position + direction * _dodge_distance()
	var remaining: float = landing.distance_to(_combat_target.global_position)
	if remaining < maxf(radius - 10.0, 21.0) or remaining > radius - 1.0:
		return false
	if not _segment_clear(_target.global_position, _combat_target.global_position) or not _segment_clear(_target.global_position, landing):
		return false
	if _position_danger(landing) > 1.0:
		return false
	if _target.request_dodge(direction):
		_offense_left = 0.7 if _has_empowered_offense() else offensive_dodge_cooldown
		return true
	return false

## 翻滚穿敌构筑（绕袭暴击/追猎标记/踏敌击退）：贴身时主动从敌人身上滚过去，
## 收益未兑现才滚（绕袭暴击还没用掉、目标还不是猎物），始终保留一格应急储能。
func _try_roll_through(offset: Vector2) -> bool:
	if _roll_through_value(_combat_target) < 1.0 or _target.dodge_charges <= 1 or _target._attack_elapsed >= 0.0:
		return false
	if _combat_target.config != null and _combat_target.config.explode_on_death or _combat_target is Boss:
		return false
	var distance: float = offset.length()
	var reach: float = _dodge_distance()
	## 穿敌判定半径14px：至少要能越过敌人身体再落地，太远则先靠近。
	if distance < 10.0 or distance > reach * 0.6:
		return false
	var direction: Vector2 = offset.normalized()
	var landing: Vector2 = _target.global_position + direction * reach
	if not _segment_clear(_target.global_position, landing) or _position_danger(landing) > 1.0:
		return false
	if _target.request_dodge(direction):
		_offense_left = 0.7 if _has_empowered_offense() else offensive_dodge_cooldown
		return true
	return false

## 这次翻滚穿过目标能兑现多少效果收益；未持有对应系列时恒为0，行为与旧版一致。
func _roll_through_value(enemy: Enemy) -> float:
	if enemy == null:
		return 0.0
	var value: float = 0.0
	if _target._ks_stat("raid", "dodge_crit_chance") > 0.0 and _target.next_attack_crit_bonus <= 0.0:
		value += 1.0
	if _target._ks_stat("hunt", "prey_on_roll") > 0.0 and not _target.is_prey(enemy):
		value += 1.0
	if _target._ks_stat("tread", "roll_knockback") > 0.0:
		value += 0.3
	return value

## 下一次翻滚的真实位移：余势与孤注（低血量）会放大，落点检查必须按实际距离。
func _dodge_distance() -> float:
	var scale: float = maxf(1.0, _target.next_dodge_scale)
	if _target.current_hp <= 1.0:
		scale = maxf(scale, _target._ks_stat("last_stand", "low_hp_dodge_scale"))
	return 48.0 * scale

## 从真实可走的翻滚方向中选择安全落点；四周全堵时保留充能。
func _safe_dodge_direction(preferred: Vector2) -> Vector2:
	var best: Vector2 = Vector2.ZERO
	var score: float = -INF
	var reach: float = _dodge_distance()
	for direction: Vector2 in DIRECTIONS:
		var point: Vector2 = _target.global_position + direction * reach
		if not _segment_clear(_target.global_position, point):
			continue
		var candidate: float = direction.dot(preferred.normalized()) * 2.0 - _position_danger(point) * 3.0
		if candidate > score:
			score = candidate
			best = direction
	return best if score > -4.0 else Vector2.ZERO

## 落点附近的敌人与即将经过的子弹构成危险分数。
func _position_danger(point: Vector2) -> float:
	var score: float = _position_risk(point, 0.4)
	for enemy: Enemy in _scan_enemies():
		var distance: float = point.distance_to(enemy.global_position)
		if distance < 24.0:
			score += (24.0 - distance) / 12.0
	for projectile: Node2D in _incoming_projectiles():
		var heading: Vector2 = projectile.get("direction")
		var speed: float = float(projectile.get("speed"))
		var offset: Vector2 = point - projectile.global_position
		var along: float = offset.dot(heading)
		if along > 0.0 and along < speed * 0.45 and absf(offset.cross(heading)) < 12.0:
			score += 2.0
	for hazard: Floor2Telegraph in _active_telegraphs():
		if hazard._remaining <= 0.5 and hazard._contains_target(point):
			score += 4.0
	return score
## 重试不继承旧敌目标、反应等待或突进冷却。
func reset_brain() -> void:
	super.reset_brain()
	_combat_target = null
	_lock_left = 0.0
	_reaction_left = 0.0
	_offense_left = 0.0
## 只观察真正有伤害且攻击者存活的当前地面预警。
func _active_telegraphs() -> Array[Floor2Telegraph]:
	var hazards: Array[Floor2Telegraph] = []
	for node: Node in get_tree().get_nodes_in_group(&"floor2_hazard"):
		var hazard: Floor2Telegraph = node as Floor2Telegraph
		if hazard == null or hazard.is_queued_for_deletion() or hazard.damage <= 0:
			continue
		if not is_instance_valid(hazard.source) or hazard.source.is_dead or hazard.source.is_queued_for_deletion():
			continue
		hazards.append(hazard)
	return hazards
## 立即爆炸的致死斩击需已有保护，否则把自爆虫交给远程伙伴处理。
func _melee_safe_to_commit() -> bool:
	if _target.dodge_protection_left >= 0.2 or _target.is_invincible and _target.invincible_time_left >= 0.2:
		return true
	var damage: float = _target.get_attack_damage()
	for enemy: Enemy in _scan_enemies():
		if enemy.config != null and enemy.config.explode_on_death and enemy.current_hp <= damage:
			var distance: float = _target.global_position.distance_to(enemy.global_position)
			if distance <= _attack_radius() and distance <= enemy.config.explode_radius + 8.0 and not _can_finish_explosive(enemy):
				return false
	return true
## 无队友时可用护盾或安全生命代价清自爆虫，再利用真实受击保护。
func _can_finish_explosive(enemy: Enemy) -> bool:
	if _target.dodge_protection_left >= 0.2 or _target.is_invincible and _target.invincible_time_left >= 0.2 or _in_last_stand():
		return true
	if _target.shield_cells > 0:
		return true
	var partner: SquadActor = _partner()
	if partner != null and not partner.is_downed:
		return false
	var blast: float = enemy.resolve_outgoing_damage(enemy.config.explode_damage * enemy.damage_multiplier)
	return _target.current_hp > blast + 1
## 无保护的致死自爆目标暂交给远程队友，优先清其他实际可攻击威胁。
func _unsafe_finishing_target(enemy: Enemy) -> bool:
	if enemy.config == null or not enemy.config.explode_on_death:
		return false
	var damage: float = _target.get_attack_damage()
	return enemy.current_hp <= damage and not _can_finish_explosive(enemy)


## AI不自动锁定隐匿敌人，真实近战范围命中保持独立判定。
func _can_target_enemy(enemy: Enemy) -> bool:
	return enemy != null and not enemy.is_stealthed() and _target.can_attack_enemy(enemy)
