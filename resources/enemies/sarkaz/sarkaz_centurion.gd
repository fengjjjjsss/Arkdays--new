## ===== 百夫长：驻场指挥、剑术与焚毁高台 =====
extends Enemy

const BOSS_DROPS: Script = preload("res://scene/items/collectible_boss_drops.gd") ## Boss独立掉落，原有奖励保持。

signal third_phase_started()
signal platforms_destroyed()
signal defeated()

const HAZARD: Script = preload("res://scene/effects/centurion_hazard.gd")
const SUMMON: PackedScene = preload("res://resources/enemies/sarkaz/enemy_sarkaz_caster.tscn") ## 二阶段召唤普通术士（用户指定）。
const PHASE3_FRAMES: SpriteFrames = preload("res://resources/animation/sarkaz/enemy_sarkaz_centurion_phase3_frames.tres") ## 三阶段红化大剑原画。
const HUD: Script = preload("res://scene/ui/boss_hud.gd")
const WAVE_PERIOD_PHASE1: float = 10.0 ## 一阶段指挥台波周期。
const WAVE_PERIOD_PHASE2: float = 15.0 ## 二阶段台波召唤周期：比一阶段延长 50%（用户指定）。
const WAVE_EXPAND_DURATION: float = 0.65 ## 冲击波扩散时长：比 0.5 稍慢（用户要求速度稍降）。
const SLASH_SPEED_SCALE: float = 1.8 ## 挥剑动作整体加快 80%（用户要求）：所有挥剑时间点都按它折算。
const SLASH_WINDUP: float = 0.4 / SLASH_SPEED_SCALE ## 起手到第一斩。
const SLASH_GAP: float = 0.4 / SLASH_SPEED_SCALE ## 三连斩之间。
const SLASH_END_PHASE3: float = 1.45 / SLASH_SPEED_SCALE ## 三阶段整段挥剑结束。
const SLASH_END_PHASE2: float = 0.9 / SLASH_SPEED_SCALE ## 二阶段单斩结束。
const SUMMON_LIMIT: int = 2 ## 二阶段同时存在的召唤术士上限（旧实现写 3 但循环内不累加，一次能召满全场）。
## 三阶段火柱（用户要求）：升起 1 秒预警，肆虐 8 秒，消失时迅速收缩 0.2 秒；
## 这一整段（9.2 秒）百夫长剑插地施法，不做别的动作。
const FIRE_WARNING: float = 1.0
const FIRE_DURATION: float = 8.0
const FIRE_FADE: float = 0.2 ## 与 centurion_hazard.ROAMING_FIRE_FADE 一致。
const FIRE_CHANNEL: float = FIRE_WARNING + FIRE_DURATION + FIRE_FADE
var _battle: bool = false
var _resonance_cd: float = 8.5
var _beam: Node2D = null
var _leap_cd: float = 6.0
var _leap_start: Vector2 = Vector2.ZERO
var _landing: Vector2 = Vector2.ZERO
var _ruins: Array[Vector2] = [] ## 转阶段前锁存，焚城只在原高台处触发。
var _inferno_cd: float = 0.0
var _inferno_next: bool = false
var _rage_used: bool = false
var _rage_left: float = 0.0
var _combo: int = 1
var _finisher: bool = false
var _casts: Array[Node2D] = []
var phase: int = 1 ## 一阶段由清波推进，三阶段由35%血量推进。
var transitioning: bool = false ## 九次全台冲击期间无敌。
var action: String = "idle" ## 插剑、挥斩、台波、冲刺或转场。
var facing: Vector2 = Vector2.DOWN ## 起手锁定方向。
var _action_time: float = 0.0
var _action_index: int = 0
var _attack_left: float = 2.0
var _wave_left: float = 6.0
var _charge_left: float = 9.0
var _fire_left: float = 8.0
var _locked_platforms: Array[Node2D] = []
var _lock_markers: Array[Node2D] = [] ## Visual-only markers belong to the current platform action.
var _dash_direction: Vector2 = Vector2.RIGHT
var _dash_initial: Vector2 = Vector2.RIGHT
var _dash_blade_left: float = 0.0
var _dash_sweep: Node2D = null
var _hud: CanvasLayer = null
var _visual: Node2D = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _fire_spots: Array[Vector2] = [] ## 合法火柱落点缓存（摧台后清空重扫）。

## 使用独立像素帧与共享血条，驻场身体没有隐藏碰撞伤害。
func _ready() -> void:
	super._ready()
	_battle = RunMode.is_battle()
	set_meta(&"chapter3_unit", true)
	add_to_group(&"centurion_boss")
	_rng.randomize()
	animated_sprite.position = Vector2(0, -20)
	_visual = load("res://scene/effects/centurion_visual.gd").new() as Node2D
	add_child(_visual)
	_visual.set("boss", self)
	_hud = HUD.new() as CanvasLayer
	add_child(_hud)
	_hud.call("setup", self, "BossHUD")
	set_chase_player()
	_pose("idle")

## 阶段节点特效（程序化像素特效，docs/pixel_fx.md），纯视觉。
const FX_SHIELD_BREAK: PixelFxPreset = preload("res://resources/fx/pixel/centurion_shield_break.tres")
const FX_ROAR: PixelFxPreset = preload("res://resources/fx/pixel/centurion_roar.tres")
const FX_RUBBLE: PixelFxPreset = preload("res://resources/fx/pixel/centurion_rubble.tres")
const FX_SUMMON: PixelFxPreset = preload("res://resources/fx/pixel/centurion_summon.tres")
const FX_DEATH: PixelFxPreset = preload("res://resources/fx/pixel/centurion_death.tres")

## 无敌可被AI识别，攻击也不能积累一阶段伤害。
func is_centurion_invulnerable() -> bool:
	return phase == 1 or transitioning

## 只有全部普通波与驻守清完才解锁第二阶段。
func begin_second_phase() -> void:
	if is_dead or phase != 1:
		return
	_cancel_action()
	phase = 2
	BOSS_DROPS.begin(self)
	_boss_phase = 1
	GameState.note_leader_phase_one_ended(self) ## 挑战者：护罩阶段结束即一阶段结束
	## 黑色保护罩碎裂：暗色碎片四散 + 灰环，读作"现在打得动了"。
	PixelFx.spawn(self, FX_SHIELD_BREAK, global_position + Vector2(0, -20))
	_attack_left = 1.2
	_wave_left = 5.0
	_charge_left = 8.0
	AudioManager.play_bgm("boss")
	_pose("idle")

## 一阶段与转场阻挡伤害，二阶段阈值截断防止一击跳过摧台。
func _take_damage(amount: float, source: Player = null, damage_kind: StringName = &"direct", ignore_defense: bool = false, defense_scale: float = 1.0) -> void:
	if is_centurion_invulnerable() or is_dead or amount <= 0.0:
		return
	var actual: float = resolve_received_damage(amount, damage_kind, ignore_defense, defense_scale, source)
	if phase == 2 and current_hp - actual <= float(max_hp) * 0.35:
		actual = maxf(0.0, current_hp - float(max_hp) * 0.35)
		if actual > 0.0:
			_apply_resolved_damage(actual, source, damage_kind)
		else:
			_try_switch_boss_phase()
	else:
		super._take_damage(amount, source, damage_kind, ignore_defense, defense_scale)
	if is_instance_valid(_hud):
		_hud.call("refresh")

## 35%生命触发全台九波；转场动作不被技能或静默跳过。
func _try_switch_boss_phase() -> void:
	if phase != 2 or current_hp > float(max_hp) * 0.35:
		return
	_cancel_action()
	phase = 3
	_boss_phase = 2
	transitioning = true
	## 进入三阶段的深红咆哮：白闪 + 双层深红冲击环 + 上升火星（无判定）。
	PixelFx.spawn(self, FX_ROAR, global_position + Vector2(0, -16))
	## 三阶段换用"大剑红化"原画（用户要求：不画火焰，直接改动画原画）。
	_apply_phase_three_frames()
	_locked_platforms = _platforms()
	if _battle:
		if is_instance_valid(_beam):
			_beam.queue_free()
		for platform: Node2D in _locked_platforms:
			_ruins.append(platform.global_position)
	_show_platform_locks(4.55)
	action = "transition"
	_action_time = 0.0
	_action_index = 0
	_attack_left = 1.4
	_charge_left = 5.0
	_fire_left = 8.0
	third_phase_started.emit()
	_pose("plant")

## 百夫长原画就是 64px 一格的 Boss 体型（不是第三章杂兵那种 4 倍细节重建帧），
## 不参与 `Enemy._apply_sprite_density()` 的减半，保持原世界尺寸（脚锚 `position.y=-20`、保护罩都按原尺寸设计）。
func _apply_sprite_density() -> void:
	if animated_sprite != null:
		animated_sprite.scale = Vector2.ONE

## 三阶段换用红化大剑原画：只换图集，动画名与帧序完全一致。
func _apply_phase_three_frames() -> void:
	if animated_sprite == null or PHASE3_FRAMES == null:
		return
	var current: StringName = animated_sprite.animation
	animated_sprite.sprite_frames = PHASE3_FRAMES
	_apply_sprite_density()
	if animated_sprite.sprite_frames.has_animation(current):
		animated_sprite.play(current)

## 每个技能完整执行，驻场前不移动，解锁后沿真实地面网格追击。
func _physics_process(delta: float) -> void:
	BOSS_DROPS.advance(self, delta)
	if is_dead:
		return
	var manager: Node = get_parent().get_node_or_null("MainlineSquad")
	if manager != null and (bool(manager.get("cinematic")) or bool(manager.get("failed"))):
		return
	var spawner: WaveSpawner = get_parent().get_node_or_null("WaveSpawner") as WaveSpawner
	if phase == 1 and spawner != null and spawner.get_current_wave_index() < 0:
		return
	_advance_effect_status(delta)
	_hold_sprite_anchor()
	_update_targeting(delta)
	_update_external_slow(delta)
	_update_hit_blink(delta)
	if _battle and not transitioning:
		_tick_battle(delta)
	_attack_left = maxf(0.0, _attack_left - delta * get_attack_rate_scale() * (1.25 if _rage_left > 0.0 else 1.0))
	_wave_left = maxf(0.0, _wave_left - delta * get_attack_rate_scale())
	_charge_left = maxf(0.0, _charge_left - delta * get_attack_rate_scale())
	_fire_left = maxf(0.0, _fire_left - delta * get_attack_rate_scale())
	velocity = Vector2.ZERO
	if transitioning:
		_step_platform_waves(delta, true)
		return
	if is_attack_suppressed():
		_cancel_action()
		if phase > 1:
			_move_toward_target(delta)
		else:
			_pose("idle")
		return
	if action != "idle":
		_step_action(delta)
		return
	var target: Player = _find_player()
	if target == null or target.current_hp <= 0.0:
		_pose("idle")
		return
	## 一阶段原地插剑呼吸、不转向（用户要求）：只在二阶段起才追着玩家转身体。
	if phase > 1:
		facing = global_position.direction_to(target.global_position)
		if facing == Vector2.ZERO:
			facing = Vector2.DOWN
	if _battle and phase < 3 and _resonance_cd <= 0.0 and _wave_left > 4.6 and _platforms().size() >= 2:
		_begin_resonance()
	elif phase < 3 and _wave_left <= 0.0 and not _platforms().is_empty() and not is_instance_valid(_beam):
		_begin_platform_waves()
	elif _battle and phase > 1 and _leap_cd <= 0.0:
		_begin_leap(target)
	elif _battle and phase == 3 and _inferno_next and _inferno_cd <= 0.0:
		_begin_inferno()
	elif phase > 1 and _charge_left <= 0.0:
		_begin_charge(target.global_position)
	elif phase == 3 and _fire_left <= 0.0 and not _inferno_next:
		_begin_fire()
	elif _attack_left <= 0.0:
		_begin_attack()
	elif phase > 1:
		_move_toward_target(delta)
	else:
		_pose("idle")

## 地面四向网格沿用章三实现，不穿过墙与高台。
func _move_toward_target(delta: float) -> void:
	var target: Player = _find_player()
	if target == null:
		_pose("idle")
		return
	if global_position.distance_to(target.global_position) <= 42.0:
		_pose("idle")
		return
	_repath_if_needed(delta, target.global_position)
	velocity = _compute_move_direction(delta, target.global_position) * _get_speed() * (1.4 if _rage_left > 0.0 else 1.0)
	move_and_slide()
	if velocity.length_squared() > 1.0:
		facing = velocity.normalized()
		_pose("move")
	else:
		_pose("idle")

## 取消未释放的攻击，但已经飞出的剑气与火柱保留自身生命周期。
func _cancel_action() -> void:
	if action == "leap" and _action_time < 1.0:
		global_position = _leap_start
	for cast: Node2D in _casts:
		if is_instance_valid(cast) and not cast.get("_fired"):
			cast.queue_free()
	_casts.clear()
	_finisher = false
	_hold_sprite_anchor()
	for marker: Node2D in _lock_markers:
		if is_instance_valid(marker):
			marker.queue_free()
	_lock_markers.clear()
	action = "idle"
	_action_time = 0.0
	_action_index = 0
	if is_instance_valid(_dash_sweep):
		_dash_sweep.queue_free()
	_dash_sweep = null
	velocity = Vector2.ZERO

## 第一阶段对每名存活队员锁定脚下位置，预警不追人。
func _begin_attack() -> void:
	_action_time = 0.0
	_action_index = 0
	if phase == 1:
		action = "plant"
		_attack_left = 3.0
		_pose("plant")
		for node: Node in get_tree().get_nodes_in_group(&"player"):
			var actor: Player = node as Player
			if actor != null and actor.current_hp > 0.0 and actor.get("is_downed") != true:
				_spawn_hazard("pillar", actor.global_position, Vector2.ZERO, {"radius": 14.4})
	else:
		action = "slash"
		_combo = 5 if _rage_left > 0.0 else (3 if phase == 3 else 1)
		_attack_left = 1.4 if phase == 3 else 2.0
		_pose("slash_windup")
		_spawn_hazard("sweep", global_position, facing, {"warning_duration": 0.4, "duration": 0.25, "radius": 32.0, "follow_source": true})

## 二阶段一斩，三阶段三斩依次释放扇形剑气；每斩遵守现有无敌帧。
func _step_action(delta: float) -> void:
	if action == "waves":
		_step_platform_waves(delta, false)
		return
	if action == "charge":
		_step_charge(delta)
		return
	_action_time += delta * (1.25 if action == "slash" and _combo == 5 else 1.0)
	if action == "leap":
		_step_leap()
	elif action == "inferno":
		if _action_time >= 1.6:
			_cancel_action()
	elif action == "plant":
		if _action_time >= 1.1:
			_cancel_action()
	elif action == "slash":
		var count: int = _combo
		while _action_index < count and _action_time >= SLASH_WINDUP + SLASH_GAP * float(_action_index):
			var offset: float = deg_to_rad(15.0 * (float(_action_index) - float(count - 1) * 0.5))
			var aim: Vector2 = facing.rotated(offset)
			## 三连斩"正放-倒放-正放"：劈下 / 抬回 / 再劈下，看起来像连环出三剑（用户要求）。
			var forward: bool = _action_index % 2 == 0
			_pose("slash" if forward else "slash_windup")
			_release_blade(aim)
			if _action_index > 0:
				_spawn_hazard("sweep", global_position, aim, {"warning_duration": 0.0, "duration": 0.25, "radius": 32.0, "follow_source": true})
			_action_index += 1
		if _action_time >= (SLASH_END_PHASE3 + SLASH_GAP * 2.0 if count == 5 else (SLASH_END_PHASE3 if phase == 3 else SLASH_END_PHASE2)):
			_cancel_action()
	elif action == "fire":
		## 火柱肆虐全程剑插地施法：不移动、不转向、不出其他招式（用户要求）。
		## 姿态在 `_begin_fire` 里摆好即可，这里**不**每帧重放动画（会一直回到第 0 帧）。
		if _action_time >= FIRE_CHANNEL:
			_cancel_action()
			_pose("idle")

## 逐次剑气只伤害一次，可伤台上，达到射程或墙体即消散。
func _release_blade(direction: Vector2) -> void:
	_spawn_hazard("blade", global_position, direction, {"reach": 240.0 if phase == 3 else 180.0, "speed": 180.0})

## 优先有人高台，再随机补足三座；敌人占台也算占用。
func _begin_platform_waves() -> void:
	var candidates: Array[Node2D] = _platforms()
	candidates.shuffle()
	_locked_platforms.clear()
	for platform: Node2D in candidates:
		var occupant: WeakRef = platform.get("occupant") as WeakRef
		if occupant != null and is_instance_valid(occupant.get_ref()):
			_locked_platforms.append(platform)
			if _locked_platforms.size() == 3:
				break
	for platform: Node2D in candidates:
		if _locked_platforms.size() >= 3:
			break
		if platform not in _locked_platforms:
			_locked_platforms.append(platform)
	_show_platform_locks(2.15)
	action = "waves"
	_action_time = 0.0
	_action_index = 0
	_wave_left = WAVE_PERIOD_PHASE2 if phase == 2 else WAVE_PERIOD_PHASE1
	_pose("plant")

## 普通三次台波，转场九次全台波；最后一波结束后才召唤或摧台。
func _step_platform_waves(delta: float, finale: bool) -> void:
	_action_time += delta
	var count: int = 9 if finale else 3
	var interval: float = 0.5 if finale else 0.8
	while _action_index < count and _action_time >= float(_action_index) * interval:
		for platform: Node2D in _locked_platforms:
			if is_instance_valid(platform):
				_spawn_hazard("wave", platform.global_position, Vector2.ZERO, {"warning_duration": 0.0, "inspire": phase == 1, "duration": WAVE_EXPAND_DURATION})
		_action_index += 1
	if _action_time < float(count - 1) * interval + 0.55:
		return
	if finale:
		for platform: Node2D in _locked_platforms:
			if is_instance_valid(platform):
				PixelFx.spawn(self, FX_RUBBLE, platform.global_position)
				platform.call("destroy_platform")
		_fire_spots.clear() ## 台面变成可走碎石：落点缓存作废，下次施法重扫。
		transitioning = false
		platforms_destroyed.emit()
	elif phase == 2:
		_summon_casters()
	_cancel_action()
	_pose("idle")

## 每个空置锁定台召唤一名普通术士；同时存在量按 SUMMON_LIMIT 封顶（用户要求减少）。
func _summon_casters() -> void:
	var living: int = 0
	for node: Node in get_tree().get_nodes_in_group(&"centurion_summon"):
		if node is Enemy and not (node as Enemy).is_dead:
			living += 1
	for platform: Node2D in _locked_platforms:
		if living >= SUMMON_LIMIT or not is_instance_valid(platform):
			continue
		var occupant: WeakRef = platform.get("occupant") as WeakRef
		if occupant != null and is_instance_valid(occupant.get_ref()):
			continue
		var caster: Enemy = SUMMON.instantiate() as Enemy
		caster.position = platform.position
		caster.set_meta(&"room_health_exempt", true)
		get_parent().add_child(caster)
		caster.add_to_group(&"centurion_summon")
		if not bool(platform.call("try_mount_enemy", caster)):
			caster.queue_free()
			continue
		## 本次调用里已经召唤的也要计入，否则一轮就会把每个空台全部填满。
		living += 1
		caster.modulate.a = 0.0
		caster.create_tween().tween_property(caster, "modulate:a", 1.0, 0.65)
		caster.set("_cooldown", 1.4)
		_spawn_hazard("summon", platform.global_position, Vector2.ZERO, {"duration": 0.8})
		PixelFx.spawn(self, FX_SUMMON, platform.global_position + Vector2(0, -6))
		var spawner: WaveSpawner = get_parent().get_node_or_null("WaveSpawner") as WaveSpawner
		if spawner != null:
			spawner.register_existing_enemy(caster)
		living += 1

## 短蓄力后旋转冲刺，方向最多相对起手修正30度，容易冲过头。
func _begin_charge(target: Vector2) -> void:
	action = "charge"
	_finisher = _rage_left > 0.0
	_action_time = 0.0
	_dash_direction = global_position.direction_to(target)
	if _dash_direction == Vector2.ZERO:
		_dash_direction = Vector2.RIGHT
	_dash_initial = _dash_direction
	_dash_blade_left = 0.6
	_charge_left = 10.0 if phase == 2 else 8.0
	_pose("charge_windup")
	_dash_sweep = _spawn_hazard("sweep", global_position, _dash_direction, {"warning_duration": 0.8, "duration": 2.0, "radius": 48.0 if phase == 3 else 32.0, "follow_source": true, "full_circle": true})

## 冲刺由真实身体扫墙终止；三阶段旋转过程每0.6秒追加一轮剑气。
func _step_charge(delta: float) -> void:
	var previous: float = _action_time
	_action_time += delta
	var active_delta: float = maxf(0.0, minf(_action_time, 2.8) - maxf(previous, 0.8))
	if _action_time < 0.8:
		return
	var target: Player = _find_player()
	if target != null:
		var desired: float = global_position.direction_to(target.global_position).angle()
		var offset: float = wrapf(desired - _dash_initial.angle(), -PI, PI)
		desired = _dash_initial.angle() + clampf(offset, -PI / 6.0, PI / 6.0)
		_dash_direction = Vector2.from_angle(rotate_toward(_dash_direction.angle(), desired, deg_to_rad(45.0) * active_delta))
	facing = _dash_direction
	velocity = _dash_direction * 190.0 * external_slow_multiplier * (1.4 if _rage_left > 0.0 else 1.0)
	if test_move(global_transform, velocity * active_delta):
		_end_charge()
		return
	# Physics ticks remain authoritative; bounded direct steps aid deterministic verification.
	move_and_collide(velocity * active_delta)
	_pose("spin")
	if phase == 3:
		_dash_blade_left -= active_delta
		if _dash_blade_left <= 0.0:
			_dash_blade_left += 0.6
			for offset: float in [-15.0, 0.0, 15.0]:
				_release_blade(facing.rotated(deg_to_rad(offset)))
	if _action_time >= 2.8:
		_end_charge()

## 剧情五根、战斗四根火柱从合法地面出生，预警后快速游走并间歇弱追踪。
## 整段火柱肆虐期间（FIRE_CHANNEL）保持"剑插地施法"：由 `_step_action` 锁住动作与移动。
func _begin_fire() -> void:
	action = "fire"
	_action_time = 0.0
	_fire_left = 12.0
	_inferno_next = _battle and not _ruins.is_empty()
	_pose("plant")
	var positions: Array[Vector2] = _collect_fire_spots().duplicate()
	positions.shuffle()
	for index: int in range(mini(4 if _battle else 5, positions.size())):
		_spawn_hazard("roaming_fire", positions[index], Vector2.from_angle(_rng.randf_range(-PI, PI)),
			{"warning_duration": FIRE_WARNING, "speed": 75.0, "duration": FIRE_DURATION})

## 合法地面落点：真房源扫一次就缓存（原来每次施法都要遍历全部地面格并逐格 new 两个对象，
## 实测一次性开销 ~2.5ms，是施法瞬间的卡顿源）。摧台改变可走区域时清空重扫。
func _collect_fire_spots() -> Array[Vector2]:
	if not _fire_spots.is_empty():
		return _fire_spots
	var ground: TileMapLayer = get_parent().get_node_or_null("GroundTileMapLayer") as TileMapLayer
	if ground == null:
		return _fire_spots
	var shape: CircleShape2D = CircleShape2D.new()
	shape.radius = 9.0
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.collision_mask = 1
	query.collide_with_areas = false
	for cell: Vector2i in ground.get_used_cells():
		var data: TileData = ground.get_cell_tile_data(cell)
		if data == null:
			continue
		var blocked: bool = false
		for layer: int in range(ground.tile_set.get_physics_layers_count()):
			if data.get_collision_polygons_count(layer) > 0:
				blocked = true
		if blocked:
			continue
		var point: Vector2 = ground.to_global(ground.map_to_local(cell))
		query.transform = Transform2D(0.0, point)
		if get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty():
			_fire_spots.append(point)
	return _fire_spots

## 高台列表只保留仍存在且未摧毁的平台。
func _platforms() -> Array[Node2D]:
	var result: Array[Node2D] = []
	for node: Node in get_tree().get_nodes_in_group(&"tactical_platform"):
		if node is Node2D and node.get_parent() == get_parent() and not node.is_queued_for_deletion() and not bool(node.get_meta(&"destroyed", false)):
			result.append(node as Node2D)
	return result

## 所有伤害特效由独立危险节点承担，离开房间自动释放。
func _spawn_hazard(kind: String, origin: Vector2, direction: Vector2, options: Dictionary = {}) -> Node2D:
	var hazard: Node2D = HAZARD.new() as Node2D
	hazard.call("configure", kind, origin, direction, self, options)
	get_parent().add_child(hazard)
	return hazard

## 呼吸已烘焙进 idle 动画（只动头肩，脚与剑不动）；精灵锚点始终固定在脚下。
func _hold_sprite_anchor() -> void:
	if animated_sprite != null:
		animated_sprite.position = Vector2(0, -20)

## 独立原作参考动作帧，移动朝向采用四向八帧行走；静止时换成插剑呼吸待机（用户要求）。
func _pose(pose: String) -> void:
	var animation: StringName = StringName(pose)
	var frames: SpriteFrames = animated_sprite.sprite_frames
	if pose == "move" or (pose == "idle" and (frames == null or not frames.has_animation(&"idle"))):
		var side: String = "front" if facing.y >= 0.0 else "back"
		if absf(facing.x) > absf(facing.y):
			side = "left" if facing.x < 0.0 else "right"
		animation = StringName("move_" + side)
	if frames != null and frames.has_animation(animation):
		## 四个方向的八帧步态相同，转向时沿用脚步相位。
		var turn: bool = pose == "move" and animated_sprite.animation != animation and String(animated_sprite.animation).begins_with("move_")
		var stride: int = animated_sprite.frame
		var progress: float = animated_sprite.frame_progress
		animated_sprite.play(animation)
		if turn:
			animated_sprite.set_frame_and_progress(stride, progress)
	## 挥剑姿态按 1.8 倍速播放；两帧以下的美术看不出差别，真正让动作变快的是 SLASH_* 时间常量。
	animated_sprite.speed_scale = SLASH_SPEED_SCALE * (1.25 if _combo == 5 else 1.0) if pose in ["slash", "slash_windup"] else 1.0
	animated_sprite.flip_h = false
	if _visual != null:
		_visual.queue_redraw()

## 起手保持目标锁，避免三连斩途中切换队员改变方向。
func _target_action_locked() -> bool:
	return action != "idle"

## 取消冲刺并通知房间，余波由房间管理不随Boss死亡取消。
func _die() -> void:
	if is_instance_valid(_beam):
		_beam.queue_free()
	BOSS_DROPS.settle(self, "sarkaz_centurion")
	_cancel_action()
	if is_inside_tree():
		PixelFx.spawn(self, FX_DEATH, global_position + Vector2(0, -16))
	super._die()
	defeated.emit()

## 伤害只来自可见攻击，不附加身体接触伤害。
func _on_touch_body_entered(_body: Node2D) -> void:
	pass

## Only actual locked platforms display demon eyes, through the last ring's expansion.
func _show_platform_locks(seconds: float) -> void:
	for marker: Node2D in _lock_markers:
		if is_instance_valid(marker):
			marker.queue_free()
	_lock_markers.clear()
	for platform: Node2D in _locked_platforms:
		if is_instance_valid(platform):
			_lock_markers.append(_spawn_hazard("platform_lock", platform.global_position, Vector2.ZERO, {"warning_duration": 0.0, "duration": seconds}))

## ===== 第二层战斗模式专用招式 =====

## 专属招式按战斗秒计时，血战仅触发一次。
func _tick_battle(delta: float) -> void:
	_resonance_cd -= delta
	if phase > 1:
		_leap_cd -= delta
	_inferno_cd -= delta
	_rage_left = maxf(0.0, _rage_left - delta)
	if not _rage_used and phase == 3 and current_hp <= float(max_hp) * 0.2:
		_rage_used = true
		_rage_left = 15.0
		PixelFx.spawn(self, FX_ROAR, global_position + Vector2(0, -18))
		_attack_left = 0.0
	if _rage_used:
		animated_sprite.self_modulate = Color(1.3, 0.67, 0.56) if _rage_left > 0.0 else Color.WHITE

## 选最远的一对高台形成可穿越的地面危险带，不与震波重叠。
func _begin_resonance() -> void:
	var towers: Array[Node2D] = _platforms()
	towers.shuffle()
	var start: Vector2 = towers[0].global_position
	var end: Vector2 = towers[1].global_position
	for tower: Node2D in towers:
		if start.distance_squared_to(tower.global_position) > start.distance_squared_to(end):
			end = tower.global_position
	_beam = _spawn_hazard("resonance", start, end - start, {"endpoint": end, "warning_duration": 1.5, "duration": 3.0, "radius": 7.0, "damage": 2.0})
	_resonance_cd = 18.0
	_pose("plant")
	action = "plant"
	_action_time = 0.0

## 从目标向起跳点回退寻找可站立处，允许跨越高台，落点最远128像素。
func _begin_leap(target: Player) -> void:
	action = "leap"
	_leap_cd = 14.0
	_action_time = 0.0
	_leap_start = global_position
	_landing = global_position.move_toward(target.global_position, 128.0)
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	var shape: CircleShape2D = CircleShape2D.new()
	shape.radius = _collision_radius()
	query.shape = shape
	query.collision_mask = 17
	query.exclude = [get_rid()]
	while _landing.distance_to(_leap_start) > 0.5:
		query.transform = Transform2D(0.0, _landing)
		if get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty():
			break
		_landing = _landing.move_toward(_leap_start, 4.0)
	var cast: Node2D = _spawn_hazard("rupture", _landing, facing, {"warning_duration": 1.0, "duration": 1.2, "radius": 40.0, "damage": 2.0, "damage_kind": &"melee"})
	cast.set_meta(&"battle_mark_id", target.get_instance_id())
	cast.add_to_group(&"battle_warning")
	_casts.append(cast)
	_pose("charge_windup")

## 起跳后用抛物线抬高角色，落地后保持1.2秒硬直。
func _step_leap() -> void:
	var progress: float = clampf((_action_time - 0.4) / 0.6, 0.0, 1.0)
	global_position = _leap_start.lerp(_landing, progress)
	animated_sprite.position.y = -20.0 - 144.0 * progress * (1.0 - progress)
	if progress >= 1.0 and _action_index == 0:
		_action_index = 1
		_pose("plant")
		PixelFx.spawn(self, FX_RUBBLE, global_position)
	elif progress > 0.0 and progress < 1.0:
		_pose("spin")
	if _action_time >= 2.2:
		_cancel_action()

## 与游走火柱交替，原台位无放回抽取三处。
func _begin_inferno() -> void:
	action = "inferno"
	_action_time = 0.0
	_inferno_next = false
	_inferno_cd = 22.0
	_fire_left = maxf(_fire_left, 4.0)
	_pose("plant")
	_ruins.shuffle()
	for index: int in range(mini(3, _ruins.size())):
		_casts.append(_spawn_hazard("inferno", _ruins[index], Vector2.ZERO, {"warning_duration": 1.2, "radius": 40.0, "damage": 2.5}))

## 血战旋冲无论撞墙还是到时都接一次正面重劈。
func _end_charge() -> void:
	var cleave: bool = _finisher
	_cancel_action()
	if not cleave:
		_pose("idle")
		return
	action = "plant"
	_pose("slash")
	_spawn_hazard("sweep", global_position, facing, {"radius": 48.0, "damage": 2.0, "warning_duration": 0.25, "duration": 0.24})
	_release_blade(facing)
