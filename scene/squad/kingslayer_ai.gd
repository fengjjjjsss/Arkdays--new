extends "res://scene/squad/squad_ai_base.gd"
class_name KingslayerAI

## ===== 弑君者独立近战策略：刀距边缘、择机突进和真实危急闪避 =====
@export var target_lock_duration: float = 0.9 ## 保持同一敌人，避免逐帧改向。
@export var reaction_interval: float = 0.18 ## 有限反应速度，不完美读心。
@export var offensive_dodge_cooldown: float = 1.2 ## 避免连续消耗突进储能。
@export var survival_hp: float = 1.0 ## 生命不高于此值且无护盾时进入保命走位。
@export var crowd_radius: float = 30.0 ## 贴身包围计数半径（敌人中心距离）。
var _combat_target: Enemy = null
var _lock_left: float = 0.0
var _reaction_left: float = 0.0
var _offense_left: float = 0.0
var _explosive_wait: float = 0.0 ## 当前目标是"一刀致死的自爆敌人"且一直留给队友处理的累计秒数。
const DIRECTIONS: Array[Vector2] = [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP, Vector2(0.7071, 0.7071), Vector2(-0.7071, 0.7071), Vector2(0.7071, -0.7071), Vector2(-0.7071, -0.7071)]

## 支援优先，近战移动和闪避不借用远程射击算法。
func _physics_process(delta: float) -> void:
	if not _prepare(delta):
		return
	## 救援与拾取会跳过选敌；无论本帧走哪个分支，都先释放已死亡/隐匿/直接释放的旧起刀对象。
	if not is_instance_valid(_combat_target) or _combat_target.is_dead or _combat_target.is_queued_for_deletion() or not _can_target_enemy(_combat_target):
		_combat_target = null
		_lock_left = 0.0
	_lock_left = maxf(_lock_left - delta, 0.0)
	_reaction_left = maxf(_reaction_left - delta, 0.0)
	_offense_left = maxf(_offense_left - delta, 0.0)
	var explosive_pending: bool = is_instance_valid(_combat_target) and not _combat_target.is_dead and _combat_target.config != null and _combat_target.config.explode_on_death and _combat_target.current_hp <= _target.get_attack_damage()
	_explosive_wait = _explosive_wait + delta if explosive_pending else 0.0
	var partner: SquadActor = _partner()
	var move: Vector2 = Vector2.ZERO
	if partner != null and partner.is_downed and _can_rescue(partner):
		debug_branch = "rescue"
		move = _support_move(partner)
	else:
		var item: Pickup = _choose_safe_pickup()
		var survive: bool = _survival_mode(partner)
		if item != null and not _has_empowered_offense():
			debug_branch = "pickup"
			move = _toward(item.global_position, 2.0)
		else:
			_choose_combat_target()
			if survive and not _safe_finisher(_combat_target):
				debug_branch = "survive"
				move = _survive_move(partner)
			elif _combat_target != null and (partner == null or _has_low_combat_pressure() or _has_empowered_offense() or _target.global_position.distance_to(partner.global_position) <= _cohesion_limit("kingslayer")):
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
	## 保命模式，或有队友依托时被两名以上近敌贴身，更早切换到安全走位；孤身作战保留原门槛以免不敢出刀。
	var supported: bool = partner != null and not partner.is_downed
	var risk_limit: float = 0.75 if _survival_mode(partner) or supported and _crowd_count(_target.global_position, crowd_radius + 8.0) >= 2 else 1.1
	if not last_stand and _position_risk(_target.global_position, 0.4, move * speed) > risk_limit:
		debug_branch += "+safe"
		move = _safe_motion(move, speed, 0.3)
		_target.is_rescuing = false
	if "ai_allow_melee" in _target:
		_target.set("ai_allow_melee", _melee_safe_to_commit())
	## K01：把"打谁、朝哪"写给执行层，起刀不再由执行层自己在全组里挑最近者。
	_target.ai_attack_target = _combat_target
	_target.ai_attack_dir = _target.snap_attack_direction(_target.global_position.direction_to(_combat_target.global_position)) if _combat_target != null else Vector2.ZERO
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
	## 打了就走：两刀之间被多名近敌贴着时退到刀距外缘，冷却快结束再切回去；
	## 已掉血且有队友依托、或2血无护盾时两名即撤，否则要三名，自爆目标不撤以免拖着不杀。
	var partner: SquadActor = _partner()
	var wounded: bool = _target.current_hp < float(_target.get_max_health()) and _target.shield_cells < 1.0
	var crowd_limit: int = 2 if wounded and partner != null and not partner.is_downed or _target.current_hp <= 2.0 and _target.shield_cells < 1.0 else 3
	var explosive: bool = _combat_target.config != null and _combat_target.config.explode_on_death
	## 致死自爆目标留给远程队友；队友没有视线时把它引向队友，而不是隔着刀距原地对峙。
	if explosive and _unsafe_finishing_target(_combat_target) and partner != null and not partner.is_downed and _target.global_position.distance_to(partner.global_position) > 36.0 and not _point_line_clear(partner.global_position, _combat_target.global_position):
		return _toward(partner.global_position, 32.0)
	if not aggressive and not explosive and not _combat_target is Boss and _target._attack_elapsed < 0.0 and _target._attack_cooldown > 0.15 and distance < radius + 4.0 and _crowd_count(_target.global_position, radius + 6.0) >= crowd_limit:
		return _wall_slide_direction(-offset.normalized() if distance > 0.1 else Vector2.LEFT) * 0.85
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
		var retreat: Vector2 = _wall_slide_direction(away)
		## 被自爆目标逼到墙角时沿墙侧移脱离爆圈，否则远程队友顾忌误伤不敢补枪，双方原地对峙。
		if retreat.is_zero_approx() and explosive:
			retreat = _safe_motion(away, _actual_move_speed(), 0.3)
		return retreat * correction
	return Vector2.ZERO

## 当前形态的真实刀距来自角色配置，数值调整无需复制到AI。
func _attack_radius() -> float:
	return _target.get_attack_radius()

## 保命模式：有存活队友可依托时，残血无护盾，或2血无护盾且被三名以上近敌围住；孤注与强化期间不保命。
func _survival_mode(partner: SquadActor) -> bool:
	if partner == null or partner.is_downed or _in_last_stand() or _has_empowered_offense() or _target.shield_cells >= 1.0:
		return false
	if _target.current_hp <= survival_hp:
		return true
	return _target.current_hp <= 2.0 and _crowd_count(_target.global_position, 48.0) >= 3

## 某点附近的可见存活敌人数量（包围与站位判断共用）。
func _crowd_count(point: Vector2, radius: float) -> int:
	var count: int = 0
	for enemy: Enemy in _scan_enemies():
		if point.distance_to(enemy.global_position) <= radius:
			count += 1
	return count

## 保命期间仍可收割：一刀能杀、身边没有别的敌人、且接近途中风险低。
func _safe_finisher(enemy: Enemy) -> bool:
	if enemy == null or enemy is Boss or _unsafe_finishing_target(enemy) or enemy.current_hp > _target.get_attack_damage():
		return false
	if _crowd_count(enemy.global_position, 40.0) > 1:
		return false
	return _position_risk(_target.global_position.lerp(enemy.global_position, 0.6), 0.3) < 0.6

## 保命走位：向队友跟随位靠拢，同时按距离加权远离72px内的敌人。
func _survive_move(partner: SquadActor) -> Vector2:
	var follow: Vector2 = _support_move(partner)
	var away: Vector2 = Vector2.ZERO
	for enemy: Enemy in _scan_enemies():
		var offset: Vector2 = _target.global_position - enemy.global_position
		var distance: float = offset.length()
		if distance > 0.1 and distance < 72.0:
			away += offset / distance * (72.0 - distance) / 72.0
	if away.is_zero_approx():
		return follow
	return _wall_slide_direction((follow + away.normalized() * 1.5).normalized())

## 状态强化不再额外偏好（避免与主控抢）；状态强化期间扳机过载与穿甲弹不叠加，不去捡。
func _pickup_weight(config: PickupConfig) -> float:
	if _target.sprint_time_left > 0.0 and config.pickup_type in [PickupConfig.PickupType.RAPID, PickupConfig.PickupType.PIERCE]:
		return INF
	return 1.0

## 扫描真实敌方弹体，计算迫近方向和短期最近距离。
## 复用全队共享的本帧弹体名单（按组收集），只剔除本帧内已释放或待释放的弹体。
func _incoming_projectiles() -> Array[Node2D]:
	_refresh_risk_sources()
	var projectiles: Array[Node2D] = []
	for raw: Variant in _projectile_cache:
		if is_instance_valid(raw) and not (raw as Node).is_queued_for_deletion():
			projectiles.append(raw as Node2D)
	return projectiles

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
		if offset.length() < 24.0:
			close_count += 1
			preferred += offset.normalized()
			if offset.length() < 14.0:
				emergency = true
	if close_count >= 2:
		danger = true
		emergency = true
	elif close_count > 0 and _target.current_hp <= 2 and _target.shield_cells < 1.0:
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
		## K04：只豁免执行层真的会吃掉的那一发（RangedBullet + 敌对飞行 + 真实刀距 + 斩击窗口），
		## Boss 弹等不可防反的弹体照常交闪避。
		if deflect_until > 0.0 and _target.can_deflect_projectile(projectile) and along / maxf(speed, 1.0) <= deflect_until:
			continue
		if along > 0.0 and lateral < 13.0 and along / maxf(speed, 1.0) < 0.42:
			danger = true
			emergency = emergency or along / maxf(speed, 1.0) < 0.25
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
	if not is_instance_valid(_combat_target) or _combat_target.is_dead or _combat_target.is_queued_for_deletion() or _combat_target.reflects_attacks() or _offense_left > 0.0 or _target.dodge_time_left > 0.0 or _target.is_rescuing or cover_active:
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

## 下一次翻滚的真实位移：角色侧统一合并余势、孤注与实时闪步倍率，AI 不再重复相乘。
func _dodge_distance() -> float:
	return _target.dodge_travel_distance()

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
	_explosive_wait = 0.0
	## K01：重试后不留下上一局的起刀目标/方向，执行层回到"没有指定"的状态。
	if is_instance_valid(_target):
		_target.ai_attack_target = null
		_target.ai_attack_dir = Vector2.ZERO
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
## 立即爆炸的致死斩击需已有保护，否则把自爆虫交给远程伙伴处理；刀光会扫到反伤敌人时也收刀。
## K02：自爆判定按真实刀扇/突刺几何（不是整圆距离），身后的自爆虫不再取消安全的正面刀。
func _melee_safe_to_commit() -> bool:
	if _blade_reaches_reflector():
		return false
	if _target.dodge_protection_left >= 0.2 or _target.is_invincible and _target.invincible_time_left >= 0.2:
		return true
	var damage: float = _target.get_attack_damage()
	for enemy: Enemy in _scan_enemies():
		if enemy.config == null or not enemy.config.explode_on_death or enemy.current_hp > damage:
			continue
		## 爆伤是否落在自己身上仍按整圆距离判（爆炸是圆的），刀光能不能扫到才按方向几何判。
		if _target.global_position.distance_to(enemy.global_position) > enemy.config.explode_radius + 8.0:
			continue
		if not _blade_reaches_enemy(enemy):
			continue
		if not _can_finish_explosive(enemy):
			return false
	return true

## 这一刀是否会真的扫到该敌人：刀圈整圆、普通刀/突刺按已起手方向；
## 还没起手时按"这一刀会朝哪砍"预演，几何仍由角色侧 `_attack_contains` 单点提供。
func _blade_reaches_enemy(enemy: Enemy) -> bool:
	var offset: Vector2 = enemy.global_position - _target.global_position
	var reach: float = _target.get_thrust_target_radius(enemy) if _target.attack_override == SquadActor.AttackOverride.THRUST else _target._melee_body_reach(enemy)
	if _target.attack_override == SquadActor.AttackOverride.SPIN or _target._attack_elapsed >= 0.0:
		return _target._attack_contains(offset, reach)
	var predicted: Vector2 = _attack_intent_direction()
	if predicted == Vector2.ZERO:
		return offset.length() <= _attack_radius()
	var previous: Vector2 = _target._attack_dir
	_target._attack_dir = predicted
	var reached: bool = _target._attack_contains(offset, reach)
	_target._attack_dir = previous
	return reached

## 未起手时这一刀会朝哪砍：只有"选定的目标确实在刀距内"才谈得上方向（执行层就是朝它起手）；
## 没有可及目标时返回 ZERO，由调用方退回整圆判定——那时执行层会自己挑最近的敌人，任何方向都可能砍到。
func _attack_intent_direction() -> Vector2:
	if not is_instance_valid(_combat_target) or _combat_target.is_dead or _combat_target.is_queued_for_deletion():
		return Vector2.ZERO
	var offset: Vector2 = _combat_target.global_position - _target.global_position
	var reach: float = _target.get_thrust_target_radius(_combat_target) if _target.attack_override == SquadActor.AttackOverride.THRUST else _target._melee_body_reach(_combat_target)
	if offset.length() > _attack_radius() + reach:
		return Vector2.ZERO
	return _target.snap_attack_direction(offset)
## 刀圈持续判定，普通刀与突刺只看已起手的真实方向；未起刀时旧方向不算，免得卡住砍别的敌人。
func _blade_reaches_reflector() -> bool:
	if _target._attack_elapsed < 0.0 and _target.attack_override != SquadActor.AttackOverride.SPIN:
		return false
	for enemy: Enemy in _scan_enemies():
		if not enemy.reflects_attacks():
			continue
		var reach: float = _target.get_thrust_target_radius(enemy) if _target.attack_override == SquadActor.AttackOverride.THRUST else _target._melee_body_reach(enemy)
		if _target._attack_contains(enemy.global_position - _target.global_position, reach):
			return true
	return false

## 无队友时可用护盾或安全生命代价清自爆虫，再利用真实受击保护。
func _can_finish_explosive(enemy: Enemy) -> bool:
	if _target.dodge_protection_left >= 0.2 or _target.is_invincible and _target.invincible_time_left >= 0.2 or _in_last_stand():
		return true
	## C005：护盾被这一次爆炸击破时免疫溢出，1 格盾就够（与 Player.receive_attack 同一判据）。
	if _target.has_guardian() and _target.shield_cells >= 1.0:
		return true
	## K05：护盾只按实际点数吸收、溢出进生命，必须按数值判存活，不能只看"有盾"。
	if not _survives_blast(enemy):
		return false
	var partner: SquadActor = _partner()
	if partner != null and not partner.is_downed:
		## 留给队友3秒仍未处理（无视线或顾忌误伤）时，生命充裕就自己吃下爆炸收尾，避免双方原地对峙。
		return _explosive_wait >= 3.0
	return true

## 真实爆炸结算后还能站着：护盾只吸收有限点数，溢出进生命（Player.receive_attack 同一口径）。
## 判据 生命 + 护盾 >= 爆炸伤害 + 1，即爆炸后至少剩 1 点生命；用 >= 而不是 > 是因为
## "刚好扛住"（剩 1 点）属于活着，> 会把它判成必死（审计验收用例 1.5 血 + 0.5 盾 vs 1 点爆炸）。
func _survives_blast(enemy: Enemy) -> bool:
	if enemy.config == null:
		return false
	var blast: float = enemy.resolve_outgoing_damage(enemy.config.explode_damage * enemy.damage_multiplier)
	return _target.current_hp + _target.shield_cells >= blast + 1.0
## 无保护的致死自爆目标暂交给远程队友，优先清其他实际可攻击威胁。
func _unsafe_finishing_target(enemy: Enemy) -> bool:
	if enemy.config == null or not enemy.config.explode_on_death:
		return false
	var damage: float = _target.get_attack_damage()
	return enemy.current_hp <= damage and not _can_finish_explosive(enemy)


## AI不自动锁定隐匿或反伤中的敌人，真实近战范围命中保持独立判定。
func _can_target_enemy(enemy: Enemy) -> bool:
	return enemy != null and not enemy.is_stealthed() and not enemy.reflects_attacks() and _target.can_attack_enemy(enemy)
