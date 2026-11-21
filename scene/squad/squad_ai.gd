extends AIController
class_name SquadAI

## ===== W独立策略：原远程托管配合公共队伍支援能力 =====
const AI_COUNTERS: Script = preload("res://scene/systems/ai_counters.gd") ## 只读诊断计数（默认关闭）
var squad_manager: Node = null ## 显式队伍来源。
var _support: SquadAIBase = null
var _fire_target: Enemy = null ## 持续射击同一伤敌，避免群怪里逐帧分散火力。
var _fire_lock_left: float = 0.0
var _escape_left: float = 0.0
var _retreating: bool = false ## 正在后撤拉开射距；离开后撤距离+12px才停，避免卡在边界来回反向。
var _escape_goal: Vector2 = Vector2.ZERO
var _escape_valid: bool = false
var cover_seek_count: int = 0 ## 真正选择掩体的次数。
var cover_los_blocked_frames: int = 0 ## 真实被掩体阻断射手视线的帧数。
var cover_reached_count: int = 0
var cover_active: bool = false

## 公共层通过组合复用；W继续继承现有远程AIController。
func _ready() -> void:
	process_physics_priority = -10
	_support = load("res://scene/squad/squad_ai_base.gd").new() as SquadAIBase
	add_child(_support)

## 生存走位优先于救援读条，先清理围住伙伴的敌人再靠近。
func _physics_process(delta: float) -> void:
	_ensure_target()
	var actor: SquadActor = _target as SquadActor
	if actor == null:
		return
	_support.target_body = actor
	_support.enabled = enabled
	_support.squad_manager = squad_manager
	if not _support._prepare(delta):
		_clear_ai_inputs()
		return
	_elapsed += delta
	_fire_lock_left = maxf(0.0, _fire_lock_left - delta)
	_escape_left = maxf(0.0, _escape_left - delta)
	_bomb_left = maxf(0.0, _bomb_left - delta)
	var partner: SquadActor = _support._partner()
	var item: Pickup = _support._choose_safe_pickup()
	var threat: Enemy = _sticky_threat(_best_tactical_enemy(partner, false), partner)
	var aim: Enemy = _choose_fire_target(partner, threat)
	var move: Vector2 = Vector2.ZERO
	var aggressive: bool = _support._has_empowered_offense()
	var pursuit: bool = _support._has_low_combat_pressure() or aggressive
	var branch: String = "threat"
	if partner != null and partner.is_downed and _support._can_rescue(partner):
		branch = "rescue"
		move = _support._support_move(partner)
	elif item != null and not aggressive:
		branch = "pickup"
		move = _support._toward(item.global_position, 2.0)
	elif threat != null:
		var offset: Vector2 = threat.global_position - actor.global_position
		var distance: float = offset.length()
		var retreat_distance: float = 50.0 if aggressive else 80.0
		var approach_limit: float = 110.0 if aggressive else 155.0
		if threat.config != null and threat.config.move_speed >= 90.0:
			retreat_distance = 75.0 if aggressive else 100.0
		if pursuit and (distance > approach_limit or not _shot_lines_up(threat)):
			move = _support._pursue_enemy_move(threat, 74.0 if aggressive else 100.0)
		elif not _support._point_line_clear(actor.global_position, threat.global_position):
			## 隔墙：去一个能看见它、距离合适的可达射击位，而不是贴着墙直冲——
			## 旧逻辑冲到看见后落进后撤距离又退回墙后，形成来回踱步。
			move = _support._pursue_enemy_move(threat, retreat_distance + 20.0)
		elif distance < retreat_distance or _retreating and distance < retreat_distance + 12.0:
			_retreating = true
			move = _support._wall_slide_direction(-offset.normalized())
		elif distance > approach_limit:
			move = _support._toward(threat.global_position, 90.0 if aggressive else 135.0)
		if distance >= retreat_distance + 12.0:
			_retreating = false
		if not pursuit and partner != null and not partner.is_downed and actor.global_position.distance_to(partner.global_position) > _support._cohesion_limit("w"):
			move = _support._toward(partner.global_position, 100.0)
	else:
		branch = "follow"
		move = _support._support_move(partner)
	move = _crowd_escape(move)
	if _escape_valid:
		branch = "crowd"
	var cover_move: Vector2 = _support._cover_move()
	if _support.cover_active:
		branch = "cover"
		move = cover_move
		actor.is_rescuing = false
	cover_seek_count = _support.cover_seek_count
	cover_reached_count = _support.cover_reached_count
	cover_los_blocked_frames = _support.cover_los_blocked_frames
	cover_active = _support.cover_active
	move = _support._separate_teammates(move)
	var speed: float = _support._actual_move_speed()
	var risk: float = _support._position_risk(actor.global_position, 0.65, move * speed)
	if risk > 0.35 or (not pursuit and threat != null):
		branch += "+safe"
		move = _support._safe_motion(move, speed, 0.42)
		if risk > 0.8:
			actor.is_rescuing = false
	## 投盒收益每帧只算一次：驻台"能不能输出"的判断与放盒决策共用同一结果。
	var bomb_ready: bool = GameState.w_bomb_unlocked and _bomb_worth_placing(actor)
	_update_rooftop(actor, branch, threat, delta, bomb_ready)
	if bomb_ready and _bomb_left <= 0.0:
		if actor.try_place_time_bomb():
			_bomb_left = BOMB_SPACING
	_support.debug_branch = branch
	var laser_escape: Dictionary = SquadAIBase.chapter3_laser_escape(actor, move, speed)
	if bool(laser_escape["active"]):
		actor.is_rescuing = false
		actor.ai_move_input = laser_escape["move"] as Vector2
	else:
		actor.ai_move_input = _support._stabilize_move(move)
	actor.ai_shoot_input = actor.global_position.direction_to(aim.global_position) if auto_aim and aim != null else Vector2.ZERO

## 附近3名以上地面敌人才放盒；扩容/充能构筑也不在同一点连放（旧版每帧判定，4格会瞬间叠成一摞）。
## 惊喜IV：自己的盒子在场时枪被锁，场上已有一个就不再放，免得长时间无法开火；移除负面后不再锁枪。
## 覆盖半径只读 Player.time_bomb_radius()（含惊喜与全局爆炸缩放），AI 里不再抄一份 85px。
func _bomb_worth_placing(actor: SquadActor) -> bool:
	var origin: Vector2 = actor.w_box_aim if actor.is_elevated else actor.global_position ## 揭瓦：台上按准心评估
	var radius: float = actor.time_bomb_radius() ## 每帧只读一次，避免反复查 GameState/藏品表
	var nearby: int = 0
	for enemy: Enemy in _support._scan_enemies():
		if origin.distance_to(enemy.global_position) <= radius and not enemy.is_air and not enemy.reflects_attacks():
			nearby += 1
	if nearby < _bomb_target_count(radius, actor.is_elevated):
		return false
	var gun_locks: bool = GameState.get_role_series_stat("w", "surprise", "box_blocks_gun") > 0.0
	for node: Node in get_tree().get_nodes_in_group(&"w_time_bomb"):
		var bomb: Node2D = node as Node2D
		if bomb == null or bomb.is_queued_for_deletion() or bomb.get("source") != actor or bomb.get("_exploded") == true:
			continue
		if gun_locks or bomb.global_position.distance_to(origin) < BOMB_STACK_RADIUS:
			return false
	return true

const BOMB_RADIUS_BASELINE: float = 57.6 ## 惊喜I 的实测生效半径（96×0.6），门槛归一化的基准线。
## 投盒人数门槛按真实半径归一化：半径缩小时圈内敌人自然更少，门槛同步下调（台上2人/地面3人为基准）；
## 半径不小于基准时保持原门槛，不给放大半径的构筑凭空加等待。
func _bomb_target_count(radius: float, elevated: bool) -> int:
	var base: int = 2 if elevated else 3
	if radius <= 0.0 or radius >= BOMB_RADIUS_BASELINE:
		return base
	return clampi(int(ceil(float(base) * radius / BOMB_RADIUS_BASELINE)), 1, base)

const BOMB_SPACING: float = 1.2 ## 两次放盒最短间隔（秒）。
const ROOFTOP_IDLE_LEAVE: float = 3.0 ## 揭瓦：台上持续零输出这么久后下台重新对线（兜底）。
const ROOFTOP_BLIND_LEAVE: float = 1.2 ## 揭瓦：准心有人但枪线与投盒都无效，超过这么久立刻下台（审计实测12.1秒零输出）。
const ROOFTOP_REENTRY_CD: float = 4.0 ## 揭瓦：主动下台后这段时间内不再主动登台，避免"下台—上台—再下台"振荡。
const ROOFTOP_ENGAGE_RANGE: float = 140.0 ## 揭瓦：威胁在此距离内才值得登台投盒。
var _rooftop_idle: float = 0.0 ## 揭瓦：台上零输出累计秒数。
var _rooftop_blind: float = 0.0 ## 揭瓦：准心有人但既开不了枪也投不了盒的累计秒数。
var _rooftop_reentry_cd: float = 0.0 ## 揭瓦：AI主动下台后禁止再次主动登台的剩余秒数。

## 揭瓦（AI W）：只走 W 的合法上下台入口，不伪造玩家输入，也不主动交接。
## 地面：有威胁、身边有空台且不在下台冷却里才登台；台上：准心追最近地面敌人，
## 只有"真的能输出"（枪线成立或投盒值得）才算有效驻台，救援/拾取或长时间零输出时下台。
func _update_rooftop(actor: SquadActor, branch: String, threat: Enemy, delta: float, bomb_ready: bool) -> void:
	_rooftop_reentry_cd = maxf(0.0, _rooftop_reentry_cd - delta)
	if not actor.can_mount_platform() or actor.mount_cooldown > 0.0 or actor._transition_left > 0.0:
		if actor.is_elevated:
			_aim_rooftop_box(actor)
		return
	if actor.is_elevated:
		var target: Enemy = _aim_rooftop_box(actor)
		## W01：准心有人不等于能输出——八向枪线打不到、又不值得投盒时按"白站"计时。
		var engaged: bool = target != null and (_shot_lines_up(target) or bomb_ready)
		_rooftop_idle = 0.0 if engaged else _rooftop_idle + delta
		_rooftop_blind = _rooftop_blind + delta if target != null and not engaged else 0.0
		if branch.begins_with("rescue") or branch.begins_with("pickup") or _rooftop_idle >= ROOFTOP_IDLE_LEAVE or _rooftop_blind >= ROOFTOP_BLIND_LEAVE:
			if actor.request_w_platform_toggle():
				_rooftop_idle = 0.0
				_rooftop_blind = 0.0
				_rooftop_reentry_cd = ROOFTOP_REENTRY_CD
		return
	_rooftop_idle = 0.0
	_rooftop_blind = 0.0
	## 刚下台的冷却期内不再主动登台：台上站位固定、无法靠普通移动重新对线，否则会反复上下。
	if _rooftop_reentry_cd > 0.0:
		return
	if not branch.begins_with("threat") or threat == null or actor.global_position.distance_to(threat.global_position) > ROOFTOP_ENGAGE_RANGE:
		return
	var stand: TacticalPlatform = actor._nearest_free_platform()
	if stand != null and stand.global_position.distance_to(actor.global_position) <= stand.interaction_radius:
		actor.request_w_platform_toggle()

## 台上准心对准射程内最近的地面敌人；返回该敌人（没有则 null，准心不动）。
func _aim_rooftop_box(actor: SquadActor) -> Enemy:
	var best: Enemy = null
	var best_gap: float = SquadActor.W_AIM_RANGE
	for enemy: Enemy in _support._scan_enemies():
		if enemy.is_air or enemy.reflects_attacks():
			continue
		var gap: float = actor.global_position.distance_to(enemy.global_position)
		if gap <= best_gap:
			best = enemy
			best_gap = gap
	if best != null:
		actor.w_box_aim = best.global_position
	return best
const BOMB_STACK_RADIUS: float = 40.0 ## 自己的盒子在此半径内就不再叠放。
var _bomb_left: float = 0.0 ## 距离下一次允许放盒的剩余秒数。

## 八向实际射线必须覆盖敌人真实受击范围，且弹道第一个受击者就是它：与 Bullet 的扫掠同掩码预演。
func _shot_lines_up(enemy: Enemy) -> bool:
	return _shot_path_hits_target(_target.global_position, enemy)

## 从某点起手的弹道是否真的会命中这个敌人：几何容差过后还要过"首个受击者"预演。
func _shot_path_hits_target(from: Vector2, enemy: Enemy) -> bool:
	if enemy == null:
		return false
	var actor: SquadActor = _target as SquadActor
	if actor == null:
		return false
	var offset: Vector2 = enemy.global_position - from
	var direction: Vector2 = actor.snap_attack_direction(offset)
	if direction == Vector2.ZERO:
		return false
	## W05：容差读真实受击半径（旧版只用 75% 身体半径，边缘命中被判成没射线）。
	if absf(offset.cross(direction)) > _enemy_hit_radius(enemy):
		return false
	var endpoint: Vector2 = from + direction * offset.dot(direction)
	return _first_shot_enemy(from, endpoint) == enemy

## 敌人真实受击半径：优先读碰撞体圆形半径（含 global_scale），拿不到时退回配置半径。
func _enemy_hit_radius(enemy: Enemy) -> float:
	var actor: SquadActor = _target as SquadActor
	if actor != null:
		var real_radius: float = actor.get_thrust_target_radius(enemy)
		if real_radius > 0.0:
			return real_radius
	return enemy.config.collision_radius if enemy.config != null else 5.0

## 首个受击者预演：与真实弹体同一掩码（World | EnemyBody）打一条射线，返回最先命中的敌人。
## 命中 World／残骸或什么都没打到时返回 null，调用方据此区分"打不到"与"前面站着别人"。
func _first_shot_enemy(from: Vector2, to: Vector2) -> Enemy:
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(from, to, 1 | 8)
	query.collide_with_areas = true
	query.collide_with_bodies = true
	AI_COUNTERS.add_ray()
	var hit: Dictionary = _target.get_world_2d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return null
	var node: Node = hit.get("collider") as Node
	while node != null and not (node is Enemy):
		node = node.get_parent()
	return node as Enemy

## 优先快速逼近、精英和远程敌人，射击必须拥有真实墙体射线。
## W04：弹道第一个受击者是反伤敌人时只降权（不是排除），保证完全无解时仍会选走位目标而不是彻底停摆。
func _best_tactical_enemy(partner: SquadActor, require_sight: bool) -> Enemy:
	var best: Enemy = null
	var best_score: float = INF
	var reflectors_present: bool = false
	for peer: Enemy in _support._scan_enemies():
		if peer.reflects_attacks():
			reflectors_present = true
			break
	for enemy: Enemy in _support._scan_enemies():
		if enemy.reflects_attacks():
			continue
		var distance: float = _target.global_position.distance_to(enemy.global_position)
		if require_sight and distance > SHOOT_RANGE:
			continue
		if require_sight and (not _shot_lines_up(enemy) or not _safe_finishing_shot(enemy, partner)):
			continue
		var score: float = _support._enemy_priority(enemy, partner)
		if _support._has_empowered_offense() and _shot_lines_up(enemy):
			score *= 0.65
		if require_sight:
			score *= lerpf(0.45, 1.0, float(enemy.current_hp) / float(maxi(enemy.max_hp, 1)))
		if enemy.config != null and enemy.config.move_speed >= 90.0 and distance < 90.0:
			score *= 0.45
		if enemy.config != null and enemy.config.explode_on_death and distance < enemy.config.explode_radius + 35.0:
			score *= 0.65
		## 有视野需求时上面已经被"首个受击者预演"挡掉了，这里只补走位选敌的那一档惩罚。
		if not require_sight and reflectors_present and _reflector_blocks_shot(enemy):
			score *= 1.6
		if score < best_score:
			best_score = score
			best = enemy
	return best

## 打这个敌人的弹道第一个受击者是不是别人（反伤敌人）：只用于降权，不改"能不能开火"的判定。
func _reflector_blocks_shot(enemy: Enemy) -> bool:
	var offset: Vector2 = enemy.global_position - _target.global_position
	var direction: Vector2 = _target.snap_attack_direction(offset)
	if direction == Vector2.ZERO:
		return false
	var endpoint: Vector2 = _target.global_position + direction * offset.dot(direction)
	var first: Enemy = _first_shot_enemy(_target.global_position, endpoint)
	return first != null and first != enemy and first.reflects_attacks()

## W03：锁定与公共候选保持同一存活、隐匿、无敌规则，旧目标失效后立即释放。
func _combat_target_valid(enemy: Enemy) -> bool:
	return is_instance_valid(enemy) and enemy.is_inside_tree() and not enemy.is_dead and not enemy.is_queued_for_deletion() and not enemy.is_stealthed() and not enemy.reflects_attacks() and not (enemy.has_method("is_centurion_invulnerable") and enemy.call("is_centurion_invulnerable"))

## 威胁目标防抖：原目标仍可攻击时，新目标的评分须好 25% 以上才换，避免两名距离相近的敌人逐帧互换。
func _sticky_threat(candidate: Enemy, partner: SquadActor) -> Enemy:
	var previous: Enemy = _threat_previous
	var valid: bool = is_instance_valid(previous) and _combat_target_valid(previous)
	if valid and candidate != null and candidate != previous:
		if _support._enemy_priority(candidate, partner) > _support._enemy_priority(previous, partner) * 0.75:
			candidate = previous
	_threat_previous = candidate
	return candidate

var _threat_previous: Enemy = null ## 上一帧的威胁目标（防抖用）。

## 原远程打分仅能看见公共层判定安全有用的道具。
func _scan_pickups() -> Array[Node]:
	return _support._scan_pickups() if _support != null and _support._target != null else []
## 重试同时清空远程托管防卡死、方向历史和公共导航。
func reset_brain() -> void:
	_fire_target = null
	_threat_previous = null
	_fire_lock_left = 0.0
	_escape_left = 0.0
	_retreating = false
	_escape_valid = false
	_bomb_left = 0.0
	_rooftop_idle = 0.0
	_rooftop_blind = 0.0
	_rooftop_reentry_cd = 0.0
	cover_seek_count = 0
	cover_reached_count = 0
	cover_los_blocked_frames = 0
	cover_active = false
	_clear_ai_inputs()
	_reset_runtime_state()
	_elapsed = 0.0
	_flip_timestamps.clear()
	_jitter_lock_timer = 0.0
	_jitter_lock_dir = Vector2.RIGHT
	_forced_dir = Vector2.RIGHT
	if _support != null:
		_support.target_body = target_body
		_support.reset_brain()
## 射杀自爆虫前检查两名成员，避免远程引爆友军脚边炸弹。
func _safe_finishing_shot(enemy: Enemy, partner: SquadActor) -> bool:
	if enemy.config == null or not enemy.config.explode_on_death:
		return true
	var actor: SquadActor = _target as SquadActor
	var damage: float = 1.0 + actor.temp_damage_bonus
	var state: Node = get_node_or_null("/root/GameState")
	if state != null:
		damage += int(round(float(state.call("get_damage_bonus", state.call("role_of", actor)))))
	var combined_damage: float = damage
	if partner != null and not partner.is_downed and partner.role_id == "kingslayer" and partner.global_position.distance_to(enemy.global_position) <= partner.melee_range + 10.0:
		combined_damage += (partner.sprint_damage if partner.sprint_time_left > 0.0 else partner.melee_damage) + partner.temp_damage_bonus
	if enemy.current_hp > combined_damage:
		return true
	## W06：引爆误伤要看全队，不能只看 get_partner() 返回的那一个人（三人队会漏掉第三人）。
	if _blast_endangers(enemy, partner):
		return false
	return true

## 引爆前检查全队：任一存活成员站在真实爆炸圈内且没有翻滚余雾/无敌保护，就先别开枪。
## 显式传入的 partner 一定参与判定（调用方已经知道它是谁），再叠上全队名单，避免名单拿不到时漏人。
func _blast_endangers(enemy: Enemy, partner: SquadActor = null) -> bool:
	var actor: SquadActor = _target as SquadActor
	if _member_in_blast(actor, enemy) or _member_in_blast(partner, enemy):
		return true
	for member: SquadActor in _support.squad_members():
		if _member_in_blast(member, enemy):
			return true
	return false

## 单个成员是否真的会被这次爆炸伤到：圈内、没有翻滚保护、也没有无敌。
func _member_in_blast(member: SquadActor, enemy: Enemy) -> bool:
	if member == null or member.is_downed or enemy.config == null:
		return false
	var radius: float = enemy.config.explode_radius + 8.0
	if member.global_position.distance_to(enemy.global_position) > radius:
		return false
	if member.dodge_protection_left >= 0.12:
		return false
	if member.is_invincible and member.invincible_time_left >= 0.12:
		return false
	return true
## 短时集中火力；目标死亡、失去视线或快速敌人迫近时立即重选。
func _choose_fire_target(partner: SquadActor, threat: Enemy) -> Enemy:
	var valid: bool = is_instance_valid(_fire_target) and _combat_target_valid(_fire_target) and _target.global_position.distance_to(_fire_target.global_position) <= SHOOT_RANGE
	var urgent: bool = threat != null and threat.config != null and threat.config.move_speed >= 90.0 and _target.global_position.distance_to(threat.global_position) < 45.0
	if valid and _fire_lock_left > 0.0 and not urgent and _shot_lines_up(_fire_target) and _safe_finishing_shot(_fire_target, partner):
		return _fire_target
	_fire_target = _best_tactical_enemy(partner, true)
	_fire_lock_left = 1.0
	return _fire_target

## 多面围攻时寻找真实可达的低密度落点，避免只后退到另一队敌人身前。
func _crowd_escape(fallback: Vector2) -> Vector2:
	var enemies: Array[Enemy] = _support._scan_enemies()
	var nearby: int = 0
	for enemy: Enemy in enemies:
		if _target.global_position.distance_to(enemy.global_position) < 110.0 and _support._point_line_clear(_target.global_position, enemy.global_position):
			nearby += 1
	if nearby < 5:
		_escape_valid = false
		return fallback
	if _escape_left <= 0.0:
		_escape_left = 0.65
		_escape_valid = false
		if _support._grid == null:
			_support._build_grid()
		if _support._grid == null:
			return fallback
		var from: Vector2i = _support._nearest_open(_target.global_position)
		var best: float = INF
		for radius: float in [40.0, 72.0, 104.0]:
			for direction_index: int in range(8):
				var direction: Vector2 = Vector2.from_angle(float(direction_index) * PI / 4.0)
				var goal_id: Vector2i = _support._nearest_open(_target.global_position + direction * radius)
				var path: PackedVector2Array = _support._grid.get_point_path(from, goal_id)
				if path.size() < 2:
					continue
				var goal: Vector2 = path[path.size() - 1]
				var length: float = 0.0
				var route_risk: float = 0.0
				for index: int in range(1, path.size()):
					length += path[index - 1].distance_to(path[index])
					route_risk += _crowd_density(path[index], enemies)
				if length > 170.0:
					continue
				var score: float = _crowd_density(goal, enemies) * 3.0 + route_risk / float(path.size()) + length / 160.0 + _support._position_risk(goal, 0.3) * 2.0
				if score < best:
					best = score
					_escape_goal = goal
					_escape_valid = true
	return _support._toward(_escape_goal, 7.0) if _escape_valid else fallback

## 以近未来敌人位置估算路径密度，墙后的敌人不压制当前格。
func _crowd_density(point: Vector2, enemies: Array[Enemy]) -> float:
	var density: float = 0.0
	for enemy: Enemy in enemies:
		var distance: float = point.distance_to(enemy.global_position + enemy.velocity * 0.3)
		if distance < 100.0 and _support._point_line_clear(point, enemy.global_position):
			density += pow(1.0 - distance / 100.0, 2.0)
			if distance < 22.0:
				density += 3.0
	return density
