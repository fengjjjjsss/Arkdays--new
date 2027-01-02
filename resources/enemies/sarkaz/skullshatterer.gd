## ===== 碎骨：分阶段轰炸、有限连招、可修正方向的冲刺 =====
extends Enemy

const BOSS_DROPS: Script = preload("res://scene/items/collectible_boss_drops.gd") ## Boss独立掉落，原有奖励保持。

const PROJECTILE: PackedScene = preload("res://scene/ranged_bullet.tscn")
const LAST_STAND_COMBO_LIMIT: int = 3 ## 背水连续突刺/斩击合计最多三段
const BOMBARDMENT_RADIUS: float = 160.0 ## 起手玩家位置周围十格范围随机轰炸
const CHARGE_MAX_TURN: float = PI / 6.0 ## 冲刺总修正限制为起手方向±30度
const CHARGE_TURN_SPEED: float = PI * 75.0 / 180.0 ## 每秒最多修正75度
var _attack_cd: float = 2.5 ## 枪弹/冲刺的独立调度冷却
var _grenade_cd: float = 2.5 ## 榴弹不再被普通三步循环拖慢
var _melee_cd: float = 2.5 ## 自发近战冷却，连招派生可绕过此项
var _melee_warning: float = 0.0 ## 下蹲至命中的总前摇
var _melee_recovery: float = 0.0 ## 武器扫过后的停步恢复
var _attack_index: int = 0 ## 枪弹和冲刺交替
var _charge_warning: float = 0.0
var _charge_windup_duration: float = 0.9
var _charge_left: float = 0.0
var _charge_direction: Vector2 = Vector2.RIGHT
var _charge_initial_direction: Vector2 = Vector2.RIGHT ## 总偏转围绕起手方向计算
var _charge_distance: float = 0.0
var _combo_count: int = 0 ## 同一串冲刺/斩击合计最多三次
var _combo_pause: float = 0.0 ## 三次结束后强制留出1.6秒近战休息
var _rng: RandomNumberGenerator = RandomNumberGenerator.new() ## 轰炸与派生选择，可固定种子验证
var _hazards: Array[Node2D] = []
var _visual: Node2D
var _shoot_warning: float = 0.0
var _shoot_recovery: float = 0.0
var _shoot_target: Vector2 = Vector2.ZERO
var _shoot_kind: int = 0 ## 0向天榴弹，1瞄准枪弹
var _melee_direction: Vector2 = Vector2.RIGHT
var _melee_duration: float = 0.75
var _grid: AStarGrid2D
var _ground: TileMapLayer
const MID_RANGE: Vector2 = Vector2(112.0, 144.0) ## 首阶段榴弹压制保持7到9个16px身位
const CLOSE_RANGE: Vector2 = Vector2(64.0, 80.0) ## 后两阶段保持4到5个可见玩家身位
var _spacing_target: Vector2 = Vector2.ZERO ## 缓存可走且有视线的站位
var _spacing_player: Vector2 = Vector2(INF, INF) ## 上次选择站位时的玩家位置
var _spacing_phase: int = -1 ## 转阶段立即重选站位
var _spacing_retarget_left: float = 0.0 ## 最多每0.3秒扫描一次格心
## 血条与庞贝共用同一实现（scene/ui/boss_hud.gd），保证两章 Boss UI 完全一致
const BOSS_HUD_SCRIPT: Script = preload("res://scene/ui/boss_hud.gd")
var _hud: CanvasLayer

## 初始化共用身体与武器、随机源和Boss血条。
func _ready() -> void:
	super._ready()
	BOSS_DROPS.begin(self)
	_rng.randomize()
	_visual = load("res://scene/actors/skullshatterer_visual.gd").new() as Node2D
	add_child(_visual)
	_visual.call("configure", animated_sprite)
	_visual.call("set_phase", _boss_phase)
	var hud: CanvasLayer = BOSS_HUD_SCRIPT.new() as CanvasLayer
	if hud != null:
		add_child(hud)
		hud.call("setup", self, "BossHUD")
		_hud = hud
	_update_hud()
	if get_parent() != null and bool(get_parent().get_meta(&"skull_supply_enabled", false)):
		var supply: Node = load("res://scene/actors/skullshatterer_supply.gd").new()
		supply.name = "BossSupply"
		add_child(supply)

## 冷却持续流逝，技能各自完整结束后才允许派生或下一次攻击。
func _physics_process(delta: float) -> void:
	BOSS_DROPS.advance(self, delta)
	_advance_effect_status(delta)
	if is_dead:
		return
	if _target_action_locked():
		_update_targeting(delta)
	_melee_cd = maxf(0.0, _melee_cd - delta * get_attack_rate_scale())
	_grenade_cd = maxf(0.0, _grenade_cd - delta * get_attack_rate_scale())
	_combo_pause = maxf(0.0, _combo_pause - delta)
	_spacing_retarget_left = maxf(0.0, _spacing_retarget_left - delta)
	if _melee_warning > 0.0:
		_update_hit_blink(delta)
		_step_melee_windup(delta)
		_melee_warning = maxf(0.0, _melee_warning - delta)
		if _melee_warning <= 0.0875:
			_pose("slash", (0.0875 - _melee_warning) / 0.35, _melee_direction)
		else:
			_pose("melee_windup", 1.0 - _melee_warning / _melee_duration, _melee_direction)
		if _melee_warning <= 0.0:
			_melee_recovery = 0.2625
			_pose("slash", 0.25, _melee_direction)
			_attack_cd = maxf(_attack_cd, 1.0)
		return
	if _melee_recovery > 0.0:
		_update_hit_blink(delta)
		velocity = Vector2.ZERO
		_melee_recovery = maxf(0.0, _melee_recovery - delta)
		_pose("slash", 1.0 - _melee_recovery / 0.35, _melee_direction)
		if _melee_recovery <= 0.0 and not _try_combo_followup("slash"):
			_end_combo_sequence()
		return
	if _shoot_warning > 0.0:
		_update_hit_blink(delta)
		velocity = Vector2.ZERO
		_shoot_warning = maxf(0.0, _shoot_warning - delta)
		_pose("grenade_windup" if _shoot_kind == 0 else "shoot_windup", 1.0 - _shoot_warning / 0.35, global_position.direction_to(_shoot_target))
		if _shoot_warning <= 0.0:
			if _shoot_kind == 0:
				## 竖射已在独立炮身上绘制枪口闪光和榴弹。
				_fire_grenades(_shoot_target)
			else:
				_fire_fan(_shoot_target)
			_shoot_recovery = 0.25
		return
	if _shoot_recovery > 0.0:
		_update_hit_blink(delta)
		velocity = Vector2.ZERO
		_shoot_recovery = maxf(0.0, _shoot_recovery - delta)
		_pose("grenade_fire" if _shoot_kind == 0 else "shoot", 1.0 - _shoot_recovery / 0.25, global_position.direction_to(_shoot_target))
		return
	if _charge_warning > 0.0:
		_update_hit_blink(delta)
		velocity = Vector2.ZERO
		_charge_warning = maxf(_charge_warning - delta, 0.0)
		_pose("charge_windup", 1.0 - _charge_warning / _charge_windup_duration, _charge_direction)
		if _charge_warning <= 0.0:
			_charge_left = _charge_distance / 180.0
		return
	if _charge_left > 0.0:
		_update_hit_blink(delta)
		_step_charge(delta)
		return
	if _combo_pause <= 0.0:
		_combo_count = 0
	super._physics_process(delta)
	animated_sprite.flip_h = velocity.x < -1.0
	_pose("idle", 0.0, velocity.normalized())
	_attack_cd = maxf(0.0, _attack_cd - delta * get_attack_rate_scale())
	var player: Player = _find_player()
	if player == null or player.current_hp <= 0:
		return
	if _try_begin_melee(player.global_position):
		return
	if _grenade_cd <= 0.0:
		_begin_ranged(player.global_position, 0)
		return
	if _attack_cd > 0.0:
		return
	_attack_cd = [3.0, 2.6, 2.2][_boss_phase]
	if _attack_index % 2 == 0 or _boss_phase == 0 or _combo_pause > 0.0:
		_begin_ranged(player.global_position, 1)
	else:
		_begin_charge(player.global_position)
	_attack_index += 1

## 蓄力时继续碰撞寻路靠近，刀刃开始挥动后停步；朝向仍锁定起手方向。
func _step_melee_windup(delta: float) -> void:
	_update_external_slow(delta)
	velocity = Vector2.ZERO
	var player: Player = _find_player()
	if player == null or player.current_hp <= 0 or _melee_warning <= 0.0875:
		return
	var stop_distance: float = 30.0 if _boss_phase == 2 else 24.0
	if global_position.distance_to(player.global_position) <= stop_distance:
		return
	_repath_if_needed(delta, player.global_position)
	velocity = _compute_move_direction(delta, player.global_position) * _get_speed()
	move_and_slide()

## 入场先沿原路线，见到玩家即切入战术距离；纯巡逻验证仍保留原路线。
func _get_nav_target_position() -> Vector2:
	var player: Player = _find_player()
	if nav_mode != NavMode.CHASE_PLAYER:
		if follow_after_patrol and player != null and player.current_hp > 0 and _melee_has_sight(player.global_position):
			set_chase_player()
		else:
			return super._get_nav_target_position()
	if player == null or player.current_hp <= 0:
		return global_position
	var band: Vector2 = MID_RANGE if _boss_phase == 0 else CLOSE_RANGE
	var distance: float = global_position.distance_to(player.global_position)
	if distance >= band.x and distance <= band.y and _melee_has_sight(player.global_position):
		nav_path = PackedVector2Array()
		return global_position
	if _spacing_retarget_left <= 0.0 or _spacing_phase != _boss_phase or _spacing_player.distance_to(player.global_position) >= 16.0:
		_spacing_target = _choose_spacing_target(player.global_position, band)
		_spacing_player = player.global_position
		_spacing_phase = _boss_phase
		_spacing_retarget_left = 0.3
	return _spacing_target

## 从真实身体可走格选最近的有视线站位，墙边无理想格时沿原寻路接近玩家。
func _choose_spacing_target(target: Vector2, band: Vector2) -> Vector2:
	_ensure_grid()
	if _grid == null:
		return target
	var start: Vector2i = _ground.local_to_map(_ground.to_local(global_position))
	if not _grid.is_in_boundsv(start) or _grid.is_point_solid(start):
		return target
	var best: Vector2 = target
	var best_score: float = INF
	var desired: float = (band.x + band.y) * 0.5
	for cell: Vector2i in _ground.get_used_cells():
		if _grid.is_point_solid(cell):
			continue
		var point: Vector2 = _ground.to_global(_ground.map_to_local(cell))
		var distance: float = point.distance_to(target)
		## 到点阈值为2px，目标内缩2.1px，避免停在期望范围外。
		if distance < band.x + 2.1 or distance > band.y - 2.1:
			continue
		var score: float = global_position.distance_to(point) + absf(distance - desired) * 0.5
		if score >= best_score or not _melee_has_sight_from(point, target):
			continue
		var path: Array[Vector2i] = _grid.get_id_path(start, cell)
		if path.is_empty():
			continue
		## 绕墙过远的候选让位于更短的真实格心路径。
		score = float(path.size() - 1) * 16.0 + absf(distance - desired) * 0.5
		if score < best_score:
			best_score = score
			best = point
	return best

## 站位必须能看到玩家，避免仅按欧氏距离隔墙驻留。
func _melee_has_sight_from(from: Vector2, target: Vector2) -> bool:
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(from, target, 1)
	return get_world_2d().direct_space_state.intersect_ray(query).is_empty()

## 动作进度与阶段交给独立像素驱动；攻击朝向由状态机决定。
func _pose(action: String, progress: float, direction: Vector2) -> void:
	if is_instance_valid(_visual):
		var facing: StringName = _visual.get("locomotion_facing")
		if absf(direction.x) >= absf(direction.y) and absf(direction.x) > 0.05:
			facing = &"left" if direction.x < 0.0 else &"right"
		elif absf(direction.y) > 0.05:
			facing = &"up" if direction.y < 0.0 else &"down"
		var moving: bool = action == "charge" or (action == "idle" and velocity.length_squared() > 1.0)
		_visual.call("set_locomotion", facing, moving)
		_visual.call("set_phase", _boss_phase)
		_visual.call("set_action", action, clampf(progress, 0.0, 1.0), direction)

## 分阶段榴弹起手间隔：第一阶段快压制，末阶段大范围但长冷却。
func _grenade_interval() -> float:
	return [2.0, 3.8, 7.0][_boss_phase]

## 原地开火；榴弹朝天动作和瞄准枪弹分开，并终止近战连招串。
func _begin_ranged(target: Vector2, kind: int) -> void:
	_shoot_target = target
	_shoot_kind = kind
	_shoot_warning = 0.35
	_combo_count = 0
	if kind == 0:
		_grenade_cd = _grenade_interval()
	velocity = Vector2.ZERO
	_pose("grenade_windup" if kind == 0 else "shoot_windup", 0.0, global_position.direction_to(target))

## 近身横扫仅二阶段起触发；末阶段扩大范围，连招休息期不可重启。
func _try_begin_melee(target: Vector2) -> bool:
	if _boss_phase == 0 or is_dead or _melee_cd > 0.0 or _combo_pause > 0.0 or _melee_warning > 0.0 or _melee_recovery > 0.0 or _charge_warning > 0.0 or _charge_left > 0.0 or _shoot_warning > 0.0 or _shoot_recovery > 0.0:
		return false
	if global_position.distance_to(target) > (54.0 if _boss_phase == 2 else 44.0):
		return false
	for hazard: Node2D in _hazards:
		if is_instance_valid(hazard) and not hazard.is_queued_for_deletion() and hazard is Floor2Telegraph and (hazard as Floor2Telegraph).damage > 0:
			return false
	if not _melee_has_sight(target):
		return false
	_begin_melee(target)
	return true

## 所有定向斩击仍受墙体视线限制。
func _melee_has_sight(target: Vector2) -> bool:
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, target, 1)
	return get_world_2d().direct_space_state.intersect_ray(query).is_empty()

## 前摇移动但锁方向，扇形随身体移动并在黑刀尖扫过时结算；背水半径48px。
func _begin_melee(target: Vector2, windup: float = 0.75) -> void:
	if _boss_phase == 0 or is_dead or _combo_pause > 0.0 or (_boss_phase == 2 and _combo_count >= LAST_STAND_COMBO_LIMIT):
		return
	_combo_count += 1
	_melee_cd = [3.6, 3.3, 3.0][_boss_phase]
	_melee_duration = windup
	_melee_warning = windup
	nav_path = PackedVector2Array()
	nav_repath_timer = 0.3
	velocity = Vector2.ZERO
	var aim: Vector2 = global_position.direction_to(target)
	if aim.is_zero_approx():
		aim = Vector2.LEFT if animated_sprite.flip_h else Vector2.RIGHT
	_melee_direction = aim
	_pose("melee_windup", 0.0, aim)
	var marker: Floor2Telegraph = Floor2Telegraph.new()
	marker.source = self
	marker.duration = _melee_warning
	marker.blast_radius = 48.0 if _boss_phase == 2 else 38.0
	marker.sector_angle = deg_to_rad(120.0)
	marker.damage = resolve_outgoing_damage(1.5)
	add_child(marker)
	marker.position = Vector2.ZERO
	marker.rotation = aim.angle()
	_hazards.append(marker)
	_play_sfx(AudioManager.SFX_SECRET, -10.0)

## 冲刺和斩击均可随机派生二者，第四次被硬性阻止。
func _try_combo_followup(previous: String) -> bool:
	if previous != "charge" and previous != "slash":
		return false
	if _boss_phase != 2 or is_dead or _combo_count >= LAST_STAND_COMBO_LIMIT or _combo_pause > 0.0:
		return false
	var player: Player = _find_player()
	if player == null or player.current_hp <= 0:
		return false
	var charge_first: bool = _rng.randi_range(0, 1) == 0
	var can_slash: bool = global_position.distance_to(player.global_position) <= 54.0 and _melee_has_sight(player.global_position)
	if charge_first:
		if _begin_charge(player.global_position, 0.55):
			return true
		if can_slash:
			_begin_melee(player.global_position, 0.45)
			return true
	else:
		if can_slash:
			_begin_melee(player.global_position, 0.45)
			return true
		if _begin_charge(player.global_position, 0.55):
			return true
	return false

## 连招结束后留出走位/反击时间；射击和榴弹仍独立调度。
func _end_combo_sequence() -> void:
	if _boss_phase == 2:
		_combo_pause = 1.6
		_attack_cd = maxf(_attack_cd, 1.6)
	else:
		_combo_count = 0

## 65%/35%阶段切换，突击与背水切入4到5身位战术距离。
func _try_switch_boss_phase() -> void:
	var ratio: float = float(current_hp) / float(maxi(max_hp, 1))
	var next_phase: int = 2 if ratio <= 0.35 else (1 if ratio <= 0.65 else 0)
	if next_phase != _boss_phase:
		if _boss_phase == 0 and next_phase > 0:
			GameState.note_leader_phase_one_ended(self) ## 挑战者：只认真实的一阶段结束
		_boss_phase = next_phase
		_boss_speed_multiplier = [1.0, 1.6, 1.85][_boss_phase]
		if _boss_phase > 0:
			set_chase_player()
			nav_path = PackedVector2Array()
		if is_instance_valid(_visual):
			_visual.call("set_phase", _boss_phase)
		_play_sfx(AudioManager.SFX_SECRET, -6.0)
	_update_hud()

## HUD 名称与血条交给共享的 BossHud（与庞贝同一套字体/配色/尺寸/阶段名格式）
func _update_hud() -> void:
	if _hud == null or not is_instance_valid(_hud):
		return
	_hud.call("refresh")

## 首阶段三枚三角散射，突击阶段两枚锁点，背水改玩家周围大范围随机四点轰炸。
func _fire_grenades(target: Vector2) -> void:
	velocity = Vector2.ZERO
	if _boss_phase == 2:
		for landing: Vector2 in _random_bombardment_points(target):
			_spawn_grenade(landing)
		return
	var direction: Vector2 = global_position.direction_to(target)
	if direction.is_zero_approx():
		direction = Vector2.RIGHT
	var occupied: Array[Vector2] = [target]
	_spawn_grenade(target)
	var preferred: Vector2 = target + direction.rotated(deg_to_rad(60.0)) * 48.0 if _boss_phase == 0 else target + direction.orthogonal() * 48.0
	var landing: Vector2 = _valid_grenade_target(target, preferred, occupied)
	if landing.is_finite():
		occupied.append(landing)
		_spawn_grenade(landing)
	if _boss_phase == 0:
		landing = _valid_grenade_target(target, target + direction.rotated(deg_to_rad(-70.0)) * 48.0, occupied, true)
		if landing.is_finite():
			_spawn_grenade(landing)

## 从起手玩家位置半径160px内的真实可走格随机选四点，预警固定落地坐标。
func _random_bombardment_points(center: Vector2) -> Array[Vector2]:
	var ground: TileMapLayer = get_parent().get_node_or_null("GroundTileMapLayer") as TileMapLayer
	var selected: Array[Vector2] = []
	if ground == null:
		return selected
	var candidates: Array[Vector2] = []
	for cell: Vector2i in ground.get_used_cells():
		var tile: TileData = ground.get_cell_tile_data(cell)
		if tile != null and tile.get_collision_polygons_count(0) == 0:
			var point: Vector2 = ground.to_global(ground.map_to_local(cell))
			if point.distance_squared_to(center) <= BOMBARDMENT_RADIUS * BOMBARDMENT_RADIUS and _is_grenade_floor(point):
				candidates.append(point)
	while not candidates.is_empty() and selected.size() < 4:
		var candidate: Vector2 = candidates.pop_at(_rng.randi_range(0, candidates.size() - 1))
		var separated: bool = true
		for prior: Vector2 in selected:
			if candidate.distance_to(prior) < 64.0:
				separated = false
				break
		if separated:
			selected.append(candidate)
	return selected

## 墙边寻找不同可走落点；第三枚同时拒绝退化成直线。
func _valid_grenade_target(center: Vector2, preferred: Vector2, occupied: Array[Vector2], noncollinear: bool = false) -> Vector2:
	var candidates: Array[Vector2] = [preferred]
	var side: Vector2 = center.direction_to(preferred)
	for radius: float in [48.0, 32.0, 64.0, 24.0, 80.0, 16.0]:
		for index: int in range(16):
			candidates.append(center + side.rotated(TAU * index / 16.0) * radius)
	for candidate: Vector2 in candidates:
		var distinct: bool = true
		for prior: Vector2 in occupied:
			if candidate.distance_to(prior) < 16.0:
				distinct = false
				break
		if noncollinear and occupied.size() >= 2 and absf((occupied[1] - center).cross(candidate - center)) < 128.0:
			continue
		if distinct and _is_grenade_floor(candidate):
			return candidate
	return Vector2(INF, INF)

## 原TileMap加World查询，不把墙与空画布当落点。
func _is_grenade_floor(target: Vector2) -> bool:
	var ground: TileMapLayer = get_parent().get_node_or_null("GroundTileMapLayer") as TileMapLayer
	if ground != null:
		var tile: TileData = ground.get_cell_tile_data(ground.local_to_map(ground.to_local(target)))
		if tile == null or tile.get_collision_polygons_count(0) > 0:
			return false
	var query: PhysicsPointQueryParameters2D = PhysicsPointQueryParameters2D.new()
	query.position = target
	query.collision_mask = 1
	return get_world_2d().direct_space_state.intersect_point(query).is_empty()

## 背水轰炸半径44px/预警1.6秒；前两阶段仍28px/1.2秒。坠落动画由预警层自己画。
func _spawn_grenade(target: Vector2) -> void:
	if not _is_grenade_floor(target):
		return
	var marker: Floor2Telegraph = Floor2Telegraph.new()
	marker.source = self
	marker.duration = 1.6 if _boss_phase == 2 else 1.2
	marker.blast_radius = 44.0 if _boss_phase == 2 else 28.0
	marker.damage = resolve_outgoing_damage(1.5)
	# 榴弹在爆炸前从上方快速坠落（动画归动画、判定归判定，duration 不变）
	marker.fall_from_sky = true
	add_child(marker)
	marker.top_level = true
	marker.global_position = target
	_hazards.append(marker)

## 活动时炮手由独立节点整身绘制，原始Sprite只在倒地时出现。
func _release_visible() -> bool:
	return is_instance_valid(_visual) and _visual.is_visible_in_tree() and _visual.modulate.a > 0.0

## 锁定出膛瞬间的炮口位置，后坐力与收枪不拖拽这次火光。
func _cannon_tip() -> Vector2:
	return _visual.to_global(_visual.get("weapon_muzzle_point")) if is_instance_valid(_visual) else Vector2.INF

## 三阶段枪弹扇形3/5/7发，保留既有速度和墙阻挡。
func _fire_fan(target: Vector2) -> void:
	var aim: Vector2 = global_position.direction_to(target)
	_show_release(aim, false, _cannon_tip(), 0.0, COMBAT_FEEDBACK.Weapon.CANNON)
	var count: int = 3 + _boss_phase * 2
	for index: int in range(count):
		var bullet: RangedBullet = PROJECTILE.instantiate() as RangedBullet
		bullet.hostile_source_ref = weakref(self)
		if bullet == null:
			continue
		bullet.speed = 95.0 + _boss_phase * 10.0
		bullet.max_lifetime = 2.8
		var angle: float = deg_to_rad((index - (count - 1) * 0.5) * 16.0)
		bullet.setup(aim.rotated(angle), resolve_outgoing_damage(1.0))
		bullet.configure_pixel_visual(Color(1.0, 0.45, 0.2), true)
		add_child(bullet)
		bullet.top_level = true
		bullet.global_position = global_position
		_hazards.append(bullet)
	_play_sfx(AudioManager.SFX_SHOOT, -8.0)

## 冲刺起手仍形状扫掠，途中每帧另外检查修正方向后的真实身体。
func _begin_charge(target: Vector2, windup: float = 0.9) -> bool:
	if is_dead or _combo_pause > 0.0 or (_boss_phase == 2 and _combo_count >= LAST_STAND_COMBO_LIMIT):
		return false
	var direction: Vector2 = global_position.direction_to(target)
	if direction.is_zero_approx():
		return false
	var shape: CircleShape2D = CircleShape2D.new()
	shape.radius = config.collision_radius + 0.5
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.transform = Transform2D(0.0, global_position)
	query.motion = direction * 144.0
	query.collision_mask = 1
	var fractions: PackedFloat32Array = get_world_2d().direct_space_state.cast_motion(query)
	# cast_motion 可能返回空数组：越界会中断本函数，导致 _charge_left 永不清零 →
	# 碎骨每帧卡在冲刺分支原地冻结。空数组按"前方畅通"处理。
	var fraction: float = fractions[0] if not fractions.is_empty() else 1.0
	_charge_distance = maxf(0.0, 144.0 * fraction - 1.0)
	if _charge_distance < 16.0:
		return false
	_combo_count += 1
	_charge_direction = direction
	_charge_initial_direction = direction
	_charge_windup_duration = windup
	_charge_warning = windup
	velocity = Vector2.ZERO
	_pose("charge_windup", 0.0, _charge_direction)
	return true

## 修正方向限速且限幅，玩家侧移仍能绕出追踪范围。
func _steer_charge(delta: float) -> void:
	var player: Player = _find_player()
	if player == null or player.current_hp <= 0:
		return
	var wanted: float = _charge_initial_direction.angle() + clampf(angle_difference(_charge_initial_direction.angle(), global_position.direction_to(player.global_position).angle()), -CHARGE_MAX_TURN, CHARGE_MAX_TURN)
	var turn: float = clampf(angle_difference(_charge_direction.angle(), wanted), -CHARGE_TURN_SPEED * delta, CHARGE_TURN_SPEED * delta)
	_charge_direction = Vector2.from_angle(_charge_direction.angle() + turn)

## 修正后的每一段使用圆形cast_motion，撞墙立即结束，不沿旧直线穿角。
func _step_charge(delta: float) -> void:
	_steer_charge(delta)
	_pose("charge", 1.0 - _charge_left * 180.0 / maxf(_charge_distance, 1.0), _charge_direction)
	var step: float = 180.0 * minf(delta, _charge_left)
	var shape: CircleShape2D = CircleShape2D.new()
	shape.radius = config.collision_radius + 0.5
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.transform = Transform2D(0.0, global_position)
	query.motion = _charge_direction * step
	query.collision_mask = 1
	var fractions: PackedFloat32Array = get_world_2d().direct_space_state.cast_motion(query)
	# 空数组同样兜底成"畅通"，避免越界中断冲刺分支而把碎骨冻在原地
	var fraction: float = fractions[0] if not fractions.is_empty() else 1.0
	var safe_step: float = step if fraction >= 1.0 else maxf(0.0, step * fraction - 0.1)
	velocity = _charge_direction * safe_step / maxf(delta, 0.001)
	move_and_slide()
	_charge_left = maxf(0.0, _charge_left - delta)
	if fraction < 1.0 or is_on_wall():
		_charge_left = 0.0
	if _charge_left <= 0.0:
		velocity = Vector2.ZERO
		_attack_cd = maxf(_attack_cd, 1.5)
		nav_path = PackedVector2Array()
		if not _try_combo_followup("charge"):
			_end_combo_sequence()

## 只为碎骨建立真实瓦片格心图，四向路径消除窄口斜切和过早拐弯。
func _ensure_grid() -> void:
	if _grid != null:
		return
	_ground = get_parent().get_node_or_null("GroundTileMapLayer") as TileMapLayer
	if _ground == null:
		return
	_grid = AStarGrid2D.new()
	_grid.region = _ground.get_used_rect()
	_grid.cell_size = Vector2(16, 16)
	_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	_grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	_grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	_grid.update()
	var body: CircleShape2D = CircleShape2D.new()
	body.radius = config.collision_radius + 0.25
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = body
	query.collision_mask = 1
	for cell: Vector2i in _ground.get_used_cells():
		var tile: TileData = _ground.get_cell_tile_data(cell)
		query.transform = Transform2D(0.0, _ground.to_global(_ground.map_to_local(cell)))
		var blocked: bool = tile == null or tile.get_collision_polygons_count(0) > 0 or not get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()
		_grid.set_point_solid(cell, blocked)
	for y: int in range(_grid.region.position.y, _grid.region.end.y):
		for x: int in range(_grid.region.position.x, _grid.region.end.x):
			var cell: Vector2i = Vector2i(x, y)
			if _ground.get_cell_source_id(cell) < 0:
				_grid.set_point_solid(cell, true)

## 碎骨按身体可通过的格心重寻路，其他敌人仍复用原导航。
func _repath_if_needed(delta: float, target_pos: Vector2) -> void:
	_ensure_grid()
	if _grid == null:
		super._repath_if_needed(delta, target_pos)
		return
	nav_repath_timer += delta
	var changed: bool = target_pos.distance_to(nav_last_target_position) >= 8.0
	if not nav_path.is_empty() and nav_path_index < nav_path.size() and not changed:
		return
	if nav_repath_timer < 0.3 and not nav_path.is_empty():
		return
	var start: Vector2i = _ground.local_to_map(_ground.to_local(global_position))
	var finish: Vector2i = _ground.local_to_map(_ground.to_local(target_pos))
	if not _grid.is_in_boundsv(start) or not _grid.is_in_boundsv(finish) or _grid.is_point_solid(start) or _grid.is_point_solid(finish):
		return
	var cells: Array[Vector2i] = _grid.get_id_path(start, finish)
	nav_path = PackedVector2Array()
	for cell: Vector2i in cells:
		nav_path.append(_ground.to_global(_ground.map_to_local(cell)))
	if not nav_path.is_empty():
		nav_path.append(target_pos)
	nav_path_index = 0
	nav_last_target_position = target_pos
	nav_repath_timer = 0.0

## 巡逻点同样使用身体格心图校验，不再受零半径世界导航的误过滤影响。
func set_patrol_points(points: Array[Vector2], loops: int = 0, should_chase_after: bool = true) -> void:
	if not is_inside_tree():
		super.set_patrol_points(points, loops, should_chase_after)
		return
	_ensure_grid()
	if _grid == null:
		super.set_patrol_points(points, loops, should_chase_after)
		return
	var filtered: Array[Vector2] = []
	var from: Vector2i = _ground.local_to_map(_ground.to_local(global_position))
	for point: Vector2 in points:
		var destination: Vector2i = _ground.local_to_map(_ground.to_local(point))
		if _grid.is_in_boundsv(destination) and _grid.is_in_boundsv(from) and not _grid.is_point_solid(destination) and not _grid.get_id_path(from, destination).is_empty():
			filtered.append(point)
			from = destination
	patrol_points = filtered
	patrol_loops = loops
	follow_after_patrol = should_chase_after
	_hold_patrol_position = false
	patrol_index = 0
	_patrol_lap = 0
	nav_mode = NavMode.FOLLOW_POINTS
	nav_path = PackedVector2Array()
	nav_repath_timer = 0.0

## 格心路径靠近2px才转弯，转角不提前斜切。
func _compute_move_direction(delta: float, target_pos: Vector2) -> Vector2:
	if global_position.distance_to(target_pos) <= 2.0:
		return Vector2.ZERO
	_ensure_grid()
	if _grid == null:
		return super._compute_move_direction(delta, target_pos)
	_repath_if_needed(0.0, target_pos)
	while nav_path_index < nav_path.size() and global_position.distance_to(nav_path[nav_path_index]) <= 2.0:
		nav_path_index += 1
	if nav_path_index >= nav_path.size():
		return Vector2.ZERO
	return global_position.direction_to(nav_path[nav_path_index])

## 检查点到2px才切换目标，防止入口前16px提前跳到转角后的目标。
func _advance_patrol_if_reached() -> void:
	if _grid != null and nav_mode == NavMode.FOLLOW_POINTS and not patrol_points.is_empty() and patrol_index < patrol_points.size() and global_position.distance_to(patrol_points[patrol_index]) > 2.0:
		return
	super._advance_patrol_if_reached()

## 死亡原子撤销所有危险节点，不造成击杀后伤害。
func _die() -> void:
	BOSS_DROPS.settle(self, "skullshatterer")
	_set_blink_enabled(false)
	hit_blink_time_left = 0.0
	_melee_warning = 0.0
	_melee_recovery = 0.0
	_shoot_warning = 0.0
	_shoot_recovery = 0.0
	_pose("dead", 0.0, Vector2.ZERO)
	_charge_left = 0.0
	_charge_warning = 0.0
	_combo_count = 0
	_combo_pause = 0.0
	_grenade_cd = 0.0
	for hazard: Node2D in _hazards:
		if is_instance_valid(hazard):
			if hazard is RangedBullet:
				hazard.set("_has_hit", true)
				hazard.set("damage", 0)
			hazard.queue_free()
	_hazards.clear()
	if _hud != null:
		_hud.hide()
	super._die()


## 冲刺/斩击/射击前后摇均属于动作播放，结束前不切目标。
func _target_action_locked() -> bool:
	return _melee_warning > 0.0 or _melee_recovery > 0.0 or _shoot_warning > 0.0 or _shoot_recovery > 0.0 or _charge_warning > 0.0 or _charge_left > 0.0 or super._target_action_locked()


## 二阶段开始获得一点防御，首阶段遵守普通/精英基类设定。
func get_defense_before_theft() -> float:
	return 1 if _boss_phase >= 1 else super.get_defense_before_theft()
