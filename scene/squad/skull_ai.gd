## ===== 碎骨独立AI：地面跟队射击、高台架枪、弹爆危险撤收 =====
extends SquadAIBase
class_name SkullAI

## ===== 输出真值：射程、散弹形态与命中宽度 =====
const GUN_RANGE: float = 260.0 ## 普通枪线可命中的最远距离；与 squad_ai_base.gd 的 _firing_position_valid 同口径。
const SKY_RANGE: float = 200.0 ## 托管天降的评估距离（含 0.6 秒落弹延迟的保守射程）；主控准心可移全图，不受此限。
const BLAST_GRACE: float = 2.0 ## 普通枪线命中宽度的余量（px）；沿用旧版 radius + 2 的口径。
const ELEVATED_JITTER_DEG: float = 6.0 ## 台上普通形态每发独立随机偏角（±6°），与 SkullActor._fire_bullets 同源。
const SPREAD_GROUND: Array[float] = [-8.0, 0.0, 8.0] ## 地面普通/强化的固定三方向偏角（度），与 SkullActor._fire_bullets 同源。
const SKY_RING_HALF: float = 0.5 ## 天降采样第一圈半径 = 半爆半径。
const SKY_RING_FULL: float = 1.0 ## 天降采样第二圈半径 = 全爆半径。
const SKY_RING_SAMPLES: int = 8 ## 天降采样方向数（八向）。
const BEST_SCORE_FACTOR: float = 0.4 ## 评分最低倍率：对线0.5 × 精英0.8。

## ===== 驻台与危险撤台门 =====
const TARGET_LOST_GRACE: float = 0.7 ## 短暂丢目标（隐匿/无敌/反伤过滤）的宽限秒数；必须 < 普通白站耐心 1.2。
const REFUSAL_LIMIT: int = 2 ## 天降连续被执行器拒绝的次数上限：达到即视为该通道无输出。
const EXIT_BLAST_HORIZON: float = 0.8 ## 出口爆炸判定窗口：覆盖下台过渡 0.2s 与落地后重新评估的余量。

## ===== 选台与机动 =====
const REDEPLOY_PLATFORM_BONUS: float = 48.0 ## 转进II：换台收益的等效距离减项（px）；只减收益，不越过硬门。
const PLATFORM_SEARCH_RANGE: float = 240.0 ## 选台搜索上限：钩爪 220 上限再加 20px 步行余量。
const HOOK_MARGIN: float = 8.0 ## 钩爪保留余量：gap ≤ hook_range - 8 才敢勾。

## ===== 优势枪位穿障（与 Bullet 的实际放行同构） =====
const VANTAGE_PASS_LIMIT: int = 64 ## 单段最多穿过的内障碍面数，与 bullet.gd 同值。
const VANTAGE_PASS_STEP: float = 0.5 ## 穿障后从命中点前移的续扫距离（px），与 bullet.gd 同值。

var _decision_left: float = 0.0 ## 榴弹决策节奏。
var _unproductive_platform: float = 0.0 ## 看得见却打不出：驻台白站计时。
var _no_target_left: float = 0.0 ## 看不见目标（隐匿/无敌/反伤过滤）的累计秒数。
var _refusals: int = 0 ## 天降被执行器连续拒绝的次数。
var _platform_retry: float = 0.0 ## 避免危险撤收后立即回台。
var _vantage_frame: int = -1 ## 放行矩形的缓存物理帧。
var _vantage_cache: Rect2 = Rect2() ## 本帧优势枪位放行矩形（无区域 = 不启用穿透）。

## ===== 主决策循环：每帧分流台上/地面，公共输入先写、执行后置 =====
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
	## 枪线第一个敌人是反伤体时不开枪：子弹会先打到它并反噬（W04 同族结论，托管侧必须自己回避）。
	var shootable: bool = enemy != null and not _reflector_blocks_gun(actor.global_position, enemy.global_position)
	actor.ai_shoot_input = actor.global_position.direction_to(enemy.global_position) if shootable else Vector2.ZERO
	actor.ai_allow_melee = false
	var danger: float = _position_risk(actor.global_position, 0.65)
	if actor.is_elevated:
		_elevated_step(actor, enemy, partner, danger, delta)
		return
	_ground_step(actor, enemy, partner, danger)

## 台上决策：先用"真的能输出"累计白站，再按四步安全门决定是否撤台，最后才按 0.6 秒节奏动准心。
## 撤台动作必须排在天降请求之前：request_platform_toggle 会被抬炮/后坐锁直接拒绝。
func _elevated_step(actor: SkullActor, enemy: Enemy, partner: SquadActor, danger: float, delta: float) -> void:
	actor.ai_move_input = Vector2.ZERO
	## 真清场看 enemy 组里还活着的单位（不按隐匿/无敌过滤）：只有这样才能和"名单被过滤空"区分开。
	## _scan_enemies() 在收集阶段就剔除隐匿与百夫长无敌，拿它的空否当"清场"会让 S5 的宽限永久失效。
	var cleared: bool = false
	if enemy != null:
		_no_target_left = 0.0
	else:
		_no_target_left += delta
		var alive_in_group: int = 0
		for node: Node in get_tree().get_nodes_in_group(&"enemy"):
			var living: Enemy = node as Enemy
			if living != null and not living.is_dead and not living.is_queued_for_deletion():
				alive_in_group += 1
		cleared = alive_in_group == 0
	## 有输出三判据任一成立即不算白站；连续被拒的天降不再算输出。
	## "看不见"只走 _no_target_left 宽限，不混入"看得见打不出"的白站计时（两者撤台理由不同）。
	var producing: bool = enemy != null and _can_output(actor, enemy, true)
	if enemy == null or producing:
		_unproductive_platform = 0.0
	else:
		_unproductive_platform += delta
	## 架枪：台上射速更高、下台还有补能收益，多等一会儿再判定白站。
	var patience: float = 2.4 if actor._ks_stat("mount_gun", "elevated_fire_bonus") > 0.0 else 1.2
	## 真清场立即走；只是被隐匿/无敌/反伤过滤掉时给 TARGET_LOST_GRACE 宽限，别为一次丢感知重付共享CD。
	var lost: bool = enemy == null and (cleared or _no_target_left >= TARGET_LOST_GRACE)
	var leave: bool = danger > 0.45 or lost or _unproductive_platform > patience or (partner != null and partner.is_downed)
	if leave and _platform_exit_safe(actor) and actor.request_platform_toggle():
		_platform_retry = 3.0
		return
	if enemy != null and _decision_left <= 0.0:
		_update_sky_aim(actor, enemy)
		_decision_left = 0.6

## 地面决策：斩击请求与执行器同口径；随后按救援/拾取/选台/追击优先级写移动输入。
func _ground_step(actor: SkullActor, enemy: Enemy, partner: SquadActor, danger: float) -> void:
	_unproductive_platform = 0.0
	_no_target_left = 0.0
	_refusals = 0
	## 刀光本就穿墙，地面斩击不再做视线检查；改判"附近存在真的砍得到的敌人"，避免空扣一格。
	if enemy != null and _slash_target_in_reach(actor):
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
				var gap: float = actor.global_position.distance_to(platform.global_position)
				if gap <= platform.interaction_radius and actor.request_platform_toggle():
					actor.ai_move_input = Vector2.ZERO
					return
				## 机动贝塔：交互半径外但钩爪够得着时，勾到同一座要选的台，不再白走一段。
				if _try_hook_mount(actor, platform, gap):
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

## ===== 台上输出评估、天降回执与危险撤台门 =====
## 台上准心与主动E天降：落点由 _grenade_point_for 给出，请求必须接收回执。
## 强化期由自动五榴弹接管（主动E会被无限哨兵拒绝），无弹/无合法点交给 _can_output 判，不重复计拒绝。
func _update_sky_aim(actor: SkullActor, enemy: Enemy) -> void:
	var point: Vector2 = _grenade_point_for(actor, enemy)
	if point.is_finite():
		actor.grenade_aim = point
	if actor.form_buff_time_left > 0.0:
		_refusals = 0
		return
	if actor.global_position.distance_to(enemy.global_position) > SKY_RANGE:
		_refusals = 0
		return
	## -1 是无限哨兵：正面判"有没有弹"，绝不直接拿 grenade_charges 与 0 比较。
	if not (actor.has_infinite_stock() or actor.grenade_charges > 0):
		return
	if not point.is_finite():
		return
	if actor.request_grenade():
		_refusals = 0
	else:
		_refusals += 1

## 危险撤台的四步安全门（顺序即优先级，改之前先读 S6 的复现几何）：
## 1) 出口可站立（find_exit 有限值）；2) 出口不被真实爆圈覆盖，台上安全而出口被覆盖直接否决；
## 3) 激光出口风险不高于台上；4) 全过才允许调用 request_platform_toggle。
func _platform_exit_safe(actor: SkullActor) -> bool:
	_refresh_risk_sources()
	if not is_instance_valid(actor.platform):
		return true
	var exit_point: Vector2 = actor.platform.find_exit(actor)
	if not exit_point.is_finite():
		return false
	var standing_covered: bool = _blast_covers(actor.global_position, EXIT_BLAST_HORIZON)
	if _blast_covers(exit_point, EXIT_BLAST_HORIZON):
		## 台上安全、出口在圈内 = S6 的"从圈外被送进圈内"；两边都在圈内时只允许往更远处落。
		if not standing_covered:
			return false
		if _blast_distance(exit_point) <= _blast_distance(actor.global_position):
			return false
	var standing_laser: float = chapter3_laser_risk(_laser_cache, actor.global_position, Vector2.ZERO, 0.8)
	return chapter3_laser_risk(_laser_cache, exit_point, Vector2.ZERO, 0.8) <= standing_laser

## 该点在 horizon 秒内是否真的会被炸到：读真实爆炸半径与倒计时，不带 _position_risk 的 +6px 余量。
## 危险分只回答"附近有没有威胁"，撤台门要回答"脚会不会真被炸"，两者不能混用。
func _blast_covers(point: Vector2, horizon: float) -> bool:
	_refresh_risk_sources()
	for bomb: BombMarker in _bomb_cache:
		if not is_instance_valid(bomb) or bomb._exploded or bomb._timer > horizon:
			continue
		if point.distance_to(bomb.global_position) <= bomb.blast_radius:
			return true
	for enemy: Enemy in _exploding_cache:
		if not is_instance_valid(enemy) or enemy.config == null:
			continue
		if point.distance_to(enemy.global_position) <= enemy.config.explode_radius:
			return true
	return false

## 到最近爆炸源的"距离减半径"：大于 0 表示在本次爆圈之外，越大越安全；没有爆炸源时为 INF。
## 用于两处都被覆盖时选更远的一侧（_position_risk 对圈内圈外都给 6.0，不能拿来比高低）。
func _blast_distance(point: Vector2) -> float:
	_refresh_risk_sources()
	var nearest: float = INF
	for bomb: BombMarker in _bomb_cache:
		if not is_instance_valid(bomb) or bomb._exploded:
			continue
		nearest = minf(nearest, point.distance_to(bomb.global_position) - bomb.blast_radius)
	for enemy: Enemy in _exploding_cache:
		if not is_instance_valid(enemy) or enemy.config == null:
			continue
		nearest = minf(nearest, point.distance_to(enemy.global_position) - enemy.config.explode_radius)
	return nearest

## ===== 地面机动：钩爪登台与主动斩击请求 =====
## 机动贝塔：交互半径外但钩爪够得着时，把准心指到台心再走同一个上下台入口。
## 失败立即把准心还原成默认枪口方向，避免残留准心把后续钩爪引到别的台。
func _try_hook_mount(actor: SkullActor, platform: TacticalPlatform, gap: float) -> bool:
	var hook_range: float = actor._ks_stat("mobility_beta", "hook_range")
	if hook_range <= 0.0 or gap > hook_range - HOOK_MARGIN:
		return false
	actor.grenade_aim = platform.global_position
	if actor.request_platform_toggle():
		return true
	actor.grenade_aim = actor.global_position + actor._last_gun_direction * 64.0
	return false

## 地面斩击请求与执行器同口径：附近存在 can_attack_enemy 且在真实刀距内的目标才请求，不空扣一格。
## 刀光本就穿墙（squad_actor 的 _resolve_slash 不做遮挡判定），因此这里故意不做视线检查。
func _slash_target_in_reach(actor: SkullActor) -> bool:
	if actor.grenade_charges <= 0:
		return false
	var reach: float = actor.get_attack_radius()
	for enemy: Enemy in _scan_enemies():
		## 反伤体（星熊荆棘期间）由队友 AI 回避：托管不该只为“刀距内有敌人”就起刀。
		if not actor.can_attack_enemy(enemy) or enemy.reflects_attacks():
			continue
		if actor.global_position.distance_to(enemy.global_position) <= reach:
			return true
	return false

## ===== 选敌、散弹形态与优势枪位穿透 =====

## 地面追击站位用碎骨自己的枪线判据（地面形态），替代基类里给碎骨写死的三散弹副本（单向真值源）。
func _firing_position_valid(point: Vector2, enemy: Enemy) -> bool:
	if enemy == null or point.distance_to(enemy.global_position) < 32.0:
		return false
	return _gun_aligned_from(point, enemy, false)

## 优先具有有效八向射线的敌人，未对线时继续靠近寻找站位。
func _choose_enemy() -> Enemy:
	var best: Enemy = null
	var score: float = INF
	for enemy: Enemy in _scan_enemies():
		if enemy.reflects_attacks():
			continue
		var value: float = _target.global_position.distance_to(enemy.global_position)
		if enemy.get_meta(&"battle_priority", false):
			value *= 0.42
		## 距离乘最低倍率仍不优于当前最佳，就不必做对线与视线射线判断，结果不变。
		if value * BEST_SCORE_FACTOR >= score:
			continue
		if _shot_aligned(enemy):
			value *= 0.5
		elif not _shot_path_clear(_target.global_position, enemy.global_position):
			value *= 1.8 ## 枪线被挡的敌人降级，优先打子弹真的能飞过去的。
		if enemy.is_elite:
			value *= 0.8
		if value < score:
			score = value
			best = enemy
	return best

## 检查当前形态的实际枪线，避免任意角度瞄准被八向吸附后打空。
func _shot_aligned(enemy: Enemy) -> bool:
	var actor: SkullActor = _target as SkullActor
	if actor == null:
		return false
	return _gun_aligned_from(actor.global_position, enemy, actor.is_elevated)

## 在指定起点评估某形态能否命中：形态作为显式参数，不再读当前 is_elevated（登台前评估用得到）。
## 台上普通：首发 + 4 发各随机 ±6°，按角度容差判；台上强化：没有普通枪线（自动五榴弹接管）；
## 地面普通：固定 ±8° 三发；地面强化：三枚 ±8° 飞行榴弹，命中宽度用真实爆炸半径。
func _gun_aligned_from(origin: Vector2, enemy: Enemy, elevated: bool) -> bool:
	if enemy == null:
		return false
	var actor: SkullActor = _target as SkullActor
	if actor == null:
		return false
	var offset: Vector2 = enemy.global_position - origin
	if offset.length_squared() <= 0.0001 or offset.length() > GUN_RANGE:
		return false
	var aim: Vector2 = _target.snap_attack_direction(offset)
	if aim.is_zero_approx():
		return false
	if not _shot_path_clear(origin, enemy.global_position):
		return false
	if _reflector_blocks_gun(origin, enemy.global_position):
		return false
	var radius: float = enemy.config.collision_radius if enemy.config != null else 5.0
	var buffed: bool = actor.form_buff_time_left > 0.0
	if elevated:
		if buffed:
			return false
		return _jitter_covers(offset, aim, ELEVATED_JITTER_DEG, radius + BLAST_GRACE)
	var width: float = actor.grenade_blast_radius() if buffed else radius + BLAST_GRACE
	for angle: float in SPREAD_GROUND:
		var direction: Vector2 = aim.rotated(deg_to_rad(angle))
		if offset.dot(direction) > 0.0 and absf(offset.cross(direction)) <= width:
			return true
	return false

## 从起点朝目标射击时，弹道上第一个被命中的敌人是不是反伤体（荆棘开着）。
## 先与 SkullActor._fire_bullets 一样吸附八向，再检查中心线与两条 ±8° 散弹线；
## 台上的 ±6° 连续随机锥仍以这三条线作粗筛，不视为完整的随机锥覆盖证明。
## 任一条检查枪线的第一个敌人是反伤体就不开枪，避免已知的反噬。
func _reflector_blocks_gun(origin: Vector2, endpoint: Vector2) -> bool:
	if origin.distance_squared_to(endpoint) <= 0.0001:
		return false
	var base: Vector2 = _target.snap_attack_direction(endpoint - origin)
	for angle: float in [0.0, 8.0, -8.0]:
		var direction: Vector2 = base.rotated(deg_to_rad(angle))
		var ray_end: Vector2 = origin + direction * (origin.distance_to(endpoint) / maxf(base.dot(direction), 0.01))
		if _first_enemy_is_reflector(origin, ray_end):
			return true
	return false

## 一条射线上第一个被命中的敌人是不是反伤体（掩码 1|8、含 Area 与 Body，与真实弹体同口径）。
func _first_enemy_is_reflector(origin: Vector2, endpoint: Vector2) -> bool:
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(origin, endpoint, 1 | 8)
	query.collide_with_areas = true
	query.collide_with_bodies = true
	AI_COUNTERS.add_ray()
	var hit: Dictionary = _target.get_world_2d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return false
	var node: Node = hit.get("collider") as Node
	while node != null and not (node is Enemy):
		node = node.get_parent()
	var first: Enemy = node as Enemy
	return first != null and first.reflects_attacks()

## 台上随机散弹的角度容差：瞄准角与目标角的差 ≤ 随机上限 + 该距离下命中宽度的半张角。
## 等价于"五发里至少有一发的垂直偏差落在命中宽度内"，不再假装是固定五条枪线。
func _jitter_covers(offset: Vector2, aim: Vector2, jitter_deg: float, width: float) -> bool:
	var distance: float = offset.length()
	if distance <= 0.0001 or aim.is_zero_approx():
		return false
	var reach: float = PI if distance <= width else asin(clampf(width / distance, 0.0, 1.0))
	return absf(offset.angle_to(aim)) <= reach + deg_to_rad(jitter_deg) + 0.0001

## 优势枪位下的子弹通路：矩形内障碍放行、矩形外照常阻断，与 Bullet._sweep_segment 同构。
## 逐次 intersect_ray(mask=1)：命中点落在放行矩形内则排除该 RID、从命中点前移 0.5px 续扫，最多 64 次。
func _shot_path_clear(a: Vector2, b: Vector2) -> bool:
	var rect: Rect2 = _vantage_rect()
	if not rect.has_area():
		return _point_line_clear(a, b)
	var direction: Vector2 = a.direction_to(b)
	if direction.is_zero_approx():
		return true
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(a, b, 1)
	var ignored: Array[RID] = []
	var passes: int = 0
	while passes < VANTAGE_PASS_LIMIT:
		query.exclude = ignored
		AI_COUNTERS.add_ray()
		var hit: Dictionary = _target.get_world_2d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			return true
		var point: Vector2 = hit["position"]
		if not rect.has_point(point):
			return false
		var rid: RID = hit["rid"]
		ignored.append(rid)
		passes += 1
		query.hit_from_inside = false
		query.from = point + direction * VANTAGE_PASS_STEP
	return false

## 优势枪位放行矩形：只有"台上 + 真持 vantage 系列"才启用，地面或没该效果时返回空矩形 = 旧的 World 直线。
## 矩形由角色按地面外框算，这里每物理帧只取一次（选台会连续问很多次）。
func _vantage_rect() -> Rect2:
	var actor: SkullActor = _target as SkullActor
	if actor == null or not actor.is_elevated:
		return Rect2()
	if actor._ks_stat("vantage", "elevated_bullet_ignores_obstacles") <= 0.0:
		return Rect2()
	var frame: int = Engine.get_physics_frames()
	if frame != _vantage_frame:
		_vantage_frame = frame
		_vantage_cache = actor.vantage_pass_rect()
	return _vantage_cache

## 天降落点：敌人脚下 → 半爆半径环 → 全爆半径环，八向采样，只返回 can_drop_at 为真的点。
## 找不到合法落点返回 Vector2.INF，调用方据此判"这条输出通道当前不可用"。
func _grenade_point_for(actor: SkullActor, enemy: Enemy) -> Vector2:
	if actor == null or enemy == null:
		return Vector2.INF
	var blast: float = maxf(actor.grenade_blast_radius(), 1.0)
	var center: Vector2 = enemy.global_position
	if actor.can_drop_at(center):
		return center
	for ratio: float in [SKY_RING_HALF, SKY_RING_FULL]:
		for index: int in range(SKY_RING_SAMPLES):
			var point: Vector2 = center + Vector2.from_angle(float(index) * TAU / float(SKY_RING_SAMPLES)) * blast * ratio
			if actor.can_drop_at(point):
				return point
	return Vector2.INF

## 台上"还能输出"的三条判据，任一成立即不算白站：
## ①制高光环已成型（high_ground_delay 1.5s，不能用裸半径）且敌人在光环内；
## ②枪真能出手（未锁枪、非抬炮/过渡）且当前形态的枪线对得上；
## ③库存可用（含无限哨兵）且天降评估距离内有合法落点，且没被连续拒绝到上限。
func _can_output(actor: SkullActor, enemy: Enemy, elevated: bool) -> bool:
	if actor == null or enemy == null:
		return false
	if elevated and _high_ground_covers(actor, actor.global_position, enemy, true):
		return true
	if actor.gun_output_ready() and _gun_aligned_from(actor.global_position, enemy, elevated):
		return true
	if _refusals >= REFUSAL_LIMIT:
		return false
	if not (actor.has_infinite_stock() or actor.grenade_charges > 0):
		return false
	if actor.global_position.distance_to(enemy.global_position) > SKY_RANGE:
		return false
	return _grenade_point_for(actor, enemy).is_finite()

## 光环覆盖：active_only 为真时必须已成型（当前站位判定）；候选台评估"登台后能形成"，只看半径与延迟。
func _high_ground_covers(actor: SkullActor, origin: Vector2, enemy: Enemy, active_only: bool) -> bool:
	if actor == null or enemy == null:
		return false
	if active_only:
		if not actor.is_high_ground_active():
			return false
	elif actor._ks_stat("high_ground", "high_ground_delay") <= 0.0:
		return false
	var aura: float = actor._ks_stat("high_ground", "high_ground_radius")
	return aura > 0.0 and origin.distance_to(enemy.global_position) <= aura

## ===== 选台：覆盖判据与转进II收益 =====
## 只选择附近、空置、站位安全且能覆盖当前敌人的固定高台。
## 硬门（风险 < 0.6、能否覆盖）先判死；转进II 的换台收益只作距离减项，绝不越过硬门。
func _choose_platform(enemy: Enemy) -> TacticalPlatform:
	var actor: SkullActor = _target as SkullActor
	if actor == null or enemy == null:
		return null
	if actor.mount_cooldown > 0.0 and actor.speed_buff_time_left <= 0.0:
		return null
	var best: TacticalPlatform = null
	var score: float = PLATFORM_SEARCH_RANGE
	for node: Node in get_tree().get_nodes_in_group(&"tactical_platform"):
		var platform: TacticalPlatform = node as TacticalPlatform
		if platform == null or (platform.occupant != null and is_instance_valid(platform.occupant.get_ref())):
			continue
		var value: float = actor.global_position.distance_to(platform.global_position)
		if value > PLATFORM_SEARCH_RANGE or not _platform_covers(actor, platform, enemy):
			continue
		if _position_risk(platform.global_position, 0.5) >= 0.6:
			continue
		## 转进II：上该台构成"换台"时给一点等效距离收益；首次登台与同台上下不计（角色侧判死）。
		if actor.redeploy_switch_value(platform):
			value -= REDEPLOY_PLATFORM_BONUS
		if value < score:
			score = value
			best = platform
	return best

## 候选台的覆盖判据：光环能罩住 / 台上普通枪线对得上 / 天降能落一个合法点，三条任一即可。
## 这里取代了旧的"台心离敌人 160px + 地面三散弹表"——那张表与登台后的真实火力无关。
func _platform_covers(actor: SkullActor, platform: TacticalPlatform, enemy: Enemy) -> bool:
	if _high_ground_covers(actor, platform.global_position, enemy, false):
		return true
	if _gun_aligned_from(platform.global_position, enemy, true):
		return true
	if platform.global_position.distance_to(enemy.global_position) > SKY_RANGE:
		return false
	return _grenade_point_for(actor, enemy).is_finite()
