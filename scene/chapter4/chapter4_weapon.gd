## ===== Animation-gated weapons and cancellable finite vehicle barrages =====
extends Node

const BOSS_AURAS: Script = preload("res://scene/chapter5/chapter5_boss_auras.gd")
const SUPPORT_LASER_HIT_SCALE: float = 0.4 ## 我方萨卡兹术士激光单跳伤害占攻击力比例（0.3秒一跳，扫射约四跳）。
const SUPPORT_SHOT_HIT_CHANCE: float = 0.75 ## 我方支援非激光直射（弩手、整合运动术士）每发对锁定目标的命中率。

signal shot_released(origin: Vector2, direction: Vector2, damage: float)
signal shell_released(point: Vector2, flight: float, damage: float)
signal cycle_finished

var _beam: Node2D = null ## Reuse finite caster sweep and its AI danger geometry.

var kind: String = "idle" ## One exclusive weapon cycle; never overlap bullets and shells.
var _source: WeakRef = null
var _target: WeakRef = null
var _data: Chapter4ActorConfig = null
var _sprite: AnimatedSprite2D = null
var _shell_cd: float = 0.0
var _waiting: bool = false
var _fallback_left: float = 0.0
var _started: bool = false
var _elapsed: float = 0.0
var _events: Array[Dictionary] = []
var _aim: Vector2 = Vector2.RIGHT
var _point: Vector2 = Vector2.ZERO
var _cycle: int = 0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _delay_left: float = 0.0 ## 截击III：本轮起手动画前额外等待的准备时间（只延长准备，不改飞行与冷却）。
var support_hit_chance: float = SUPPORT_SHOT_HIT_CHANCE ## 我方直射命中率；测试可设为0或1得到确定结果。

## Bind weak ownership; attack resources remain editable per species.
func setup(actor: Enemy, data: Chapter4ActorConfig) -> void:
	_source = weakref(actor)
	_data = data
	_sprite = actor.get_node("AnimatedSprite2D") as AnimatedSprite2D
	_shell_cd = data.shell_cooldown
	_rng.seed = actor.get_instance_id()
	_sprite.animation_finished.connect(_animation_finished)

## The actor uses this guard to preserve attack poses and prevent a second cycle.
func busy() -> bool:
	return kind != "idle"

## 第五层预警：迫击炮锁定落点 / 自爆引信剩余；没有预警时返回INF。
func telegraph_point() -> Vector2:
	if kind == "mortar" and _waiting:
		return _point
	return Vector2(INF, INF)

## 自爆引信已过比例（0..1）；未在引信中返回 -1。
func fuse_progress() -> float:
	if kind != "fuse" or not _waiting or _data.fuse_seconds <= 0.0:
		return -1.0
	return clampf(1.0 - _fallback_left / _data.fuse_seconds, 0.0, 1.0)

## Start a telegraphed attack; vehicle cannon reload is independent of ordinary fire.
## 起手、推进与释放统一检查攻击抑制（沉默力场 + 眩晕），沉默中不起手，已起手未释放的事件随之取消。
func begin(target: Node2D) -> bool:
	var actor: Enemy = _actor()
	if busy() or actor == null or not actor.call("target_is_alive", target) or actor.is_attack_suppressed():
		return false
	_target = weakref(target)
	_point = _target_point(target)
	_aim = actor.global_position.direction_to(_point)
	_cycle += 1
	kind = "laser" if _data.actor_id == "arts_master" or _data.weapon_mode == "laser" else ("shot" if _data.ranged else "melee")
	if _data.weapon_mode == "mortar":
		kind = "mortar" ## 第五层：起手即锁定落点，预警动画结束才发射一枚。
	elif _data.weapon_mode in ["self_destruct", "proximity_blast"]:
		kind = "fuse"
	elif _data.weapon_mode in ["heal", "repulsor", "grapple"]:
		kind = _data.weapon_mode
	elif _data.actor_id in ["armored_car", "helicopter"] and _shell_cd <= 0.0:
		kind = "shell"
	elif _data.actor_id == "weilong" and _cycle % 2 == 0:
		kind = "shell"
	_started = false
	_elapsed = 0.0
	_events.clear()
	_delay_left = actor.consume_windup_delay()
	if _delay_left > 0.0:
		_waiting = false
		_sprite.flip_h = (_aim.x > 0.0) if _data.attack_faces_left else (_aim.x < 0.0)
		return true
	_start_animation()
	return true

## 自爆小车引信启动后独立计时，原来的目标撤走或倒下也会引爆。
func _cycle_target_valid(actor: Enemy, target: Node2D) -> bool:
	return (kind == "fuse" and _data.weapon_mode == "proximity_blast") or bool(actor.call("target_is_alive", target))

## 截击：本轮已起手、尚未首次释放（含截击III延长的等待）时取消；首发之后的点射/炮击不受影响。
## 冷却由单位在起手时设定，取消后照常进入，不会下一帧立即重开同一攻击。
func try_interrupt() -> bool:
	if not busy() or _started or (is_instance_valid(_beam) and bool(_beam.call("is_released"))):
		return false
	cancel()
	return true

## Attack progress follows the live aura; target checks, windup penalties and fuses keep real time.
func _physics_process(delta: float) -> void:
	var attack_rate: float = BOSS_AURAS.attack_rate_scale(_actor())
	_shell_cd = maxf(0.0, _shell_cd - delta * attack_rate)
	if not busy():
		return
	var actor: Enemy = _actor()
	var target: Node2D = _target.get_ref() as Node2D if _target != null else null
	if actor == null or actor.is_dead or actor.is_attack_suppressed() or not _cycle_target_valid(actor, target):
		cancel()
		return
	if _delay_left > 0.0:
		_delay_left = maxf(0.0, _delay_left - delta)
		if _delay_left <= 0.0:
			_start_animation()
		return
	if kind == "laser":
		if not is_instance_valid(_beam) or _beam.is_queued_for_deletion():
			_finish()
		elif actor.is_attack_suppressed():
			cancel()
		else:
			_started = bool(_beam.call("is_released"))
		return
	if kind != "fuse" and _waiting:
		_sprite.speed_scale = attack_rate
	if _started:
		_elapsed += delta * attack_rate
	if _waiting:
		if _fallback_left > 0.0:
			_fallback_left -= delta * (1.0 if kind == "fuse" else attack_rate)
			if _fallback_left <= 0.0:
				_animation_finished()
		if _data.attack_release_advance > 0.0 and _sprite.animation == &"attack" and _sprite.frame == _sprite.sprite_frames.get_frame_count(&"attack") - 1:
			var last_duration: float = _sprite.sprite_frames.get_frame_duration(&"attack", _sprite.frame) / _sprite.sprite_frames.get_animation_speed(&"attack")
			if (1.0 - _sprite.frame_progress) * last_duration <= _data.attack_release_advance:
				_animation_finished()
		return
	_dispatch()

## Stop queued attacks without keeping stale actors or targets alive.
func cancel() -> void:
	if is_instance_valid(_sprite) and kind != "fuse":
		_sprite.speed_scale = 1.0
		var actor: Enemy = _actor()
		if busy() and actor != null and not actor.is_dead and _sprite.animation == &"attack":
			if _sprite.sprite_frames.has_animation(&"move"):
				_sprite.play(&"move")
			else:
				_sprite.stop()
	if is_instance_valid(_beam):
		_beam.queue_free()
	_beam = null
	_events.clear()
	_delay_left = 0.0
	_waiting = false
	_fallback_left = 0.0
	kind = "idle"
	_target = null

## Resolve the weak shooter before accessing scene nodes.
func _actor() -> Enemy:
	return _source.get_ref() as Enemy if _source != null and is_instance_valid(_source.get_ref()) else null

## Use actual body centers, including the playable characters' lowered foot colliders.
func _target_point(target: Node2D) -> Vector2:
	var collider: CollisionShape2D = target.get_node_or_null("CollisionShape2D") as CollisionShape2D
	return collider.global_position if collider != null else target.global_position

## Measure every authored frame's duration, including the last frame's complete display time.
func _animation_duration() -> float:
	var frames: SpriteFrames = _sprite.sprite_frames
	if not frames.has_animation(&"attack") or frames.get_animation_speed(&"attack") <= 0.0:
		return 0.18
	var duration: float = 0.0
	for index: int in range(frames.get_frame_count(&"attack")):
		duration += frames.get_frame_duration(&"attack", index) / frames.get_animation_speed(&"attack")
	return duration

## Replay the attack from its first frame and keep source artwork facing the locked aim.
func _start_animation() -> void:
	_waiting = true
	_sprite.flip_h = (_aim.x > 0.0) if _data.attack_faces_left else (_aim.x < 0.0)
	if kind == "fuse":
		_fallback_left = maxf(_data.fuse_seconds, 0.05)
		return
	if _sprite.sprite_frames.has_animation(&"attack"):
		_sprite.stop()
		_sprite.play(&"attack")
		_sprite.speed_scale = BOSS_AURAS.attack_rate_scale(_actor())
	else:
		_fallback_left = _animation_duration()
	if kind == "laser":
		_emit_laser()

## Release only after animation_finished; the displayed last frame supplies the muzzle.
func _animation_finished() -> void:
	if not _waiting or (_sprite.animation != &"attack" and _fallback_left <= 0.0 and _sprite.sprite_frames.has_animation(&"attack")):
		return
	_waiting = false
	var actor: Enemy = _actor()
	var target: Node2D = _target.get_ref() as Node2D if _target != null else null
	if actor == null or actor.is_dead or actor.is_attack_suppressed() or not _cycle_target_valid(actor, target):
		cancel()
		return
	if kind == "heal":
		_emit_healing_shot(actor, target)
		_finish()
		return
	if kind in ["repulsor", "grapple"]:
		_emit_displacement_shot(actor)
		_finish()
		return
	if kind == "laser":
		return
	if kind == "melee":
		actor.call("_release_melee", target)
		_finish()
		return
	if kind == "mortar":
		_started = true
		_emit_shell(_point)
		_finish()
		return
	if kind == "fuse":
		_started = true
		_finish()
		actor.call("self_destruct")
		return
	if not _started:
		_started = true
		_elapsed = 0.0
		_point = _target_point(target)
		_aim = projectile_origin().direction_to(_point)
		_build_events()
	_dispatch()

## Build finite shot/shell schedules; no timer coroutine can outlive a cancelled cycle.
func _build_events() -> void:
	if kind == "shell":
		for pass_index: int in range(_data.shell_passes):
			var start_at: float = float(pass_index) * (float(_data.shell_count - 1) * _data.shell_gap + _data.shell_pass_gap)
			for index: int in range(_data.shell_count):
				var point: Vector2 = _point
				if _data.actor_id == "helicopter":
					point += _aim.orthogonal() * float(pass_index) * 48.0
					point += _aim * (float(index) - float(_data.shell_count - 1) / 2.0) * _data.shell_line_spacing
				elif _data.actor_id == "armored_car":
					point += Vector2.from_angle(_rng.randf_range(-PI, PI)) * _rng.randf_range(0, _data.shell_deviation)
				_events.append({"at":start_at + float(index) * _data.shell_gap, "point":point})
	else:
		for cluster: int in range(_data.burst_count):
			for bullet: int in range(_data.burst_size):
				_events.append({"at":float(cluster) * _data.burst_gap + float(bullet) * _data.bullet_gap, "first":bullet == 0, "prepared":cluster == 0})

## Prepare later clusters early enough to finish their animation at the 1.5-second boundary.
func _dispatch() -> void:
	if _events.is_empty():
		_finish()
		return
	var event: Dictionary = _events[0]
	if kind == "shot" and bool(event.get("first", false)) and not bool(event.get("prepared", false)):
		if _elapsed < float(event.at) - _animation_duration():
			return
		var target: Node2D = _target.get_ref() as Node2D
		var desired: Vector2 = projectile_origin().direction_to(_target_point(target))
		var correction: float = clampf(_aim.angle_to(desired), -deg_to_rad(_data.correction_degrees), deg_to_rad(_data.correction_degrees))
		_aim = _aim.rotated(correction)
		event.prepared = true
		_start_animation()
		return
	while not _waiting and not _events.is_empty() and _elapsed + 0.0001 >= float(_events[0].at):
		if kind == "shot" and bool(_events[0].get("first", false)) and not bool(_events[0].get("prepared", false)):
			_dispatch() ## A long frame must not skip the next cluster animation.
			return
		event = _events.pop_front()
		if kind == "shell":
			_emit_shell(event.point)
		else:
			if _data.actor_id == "weilong":
				for angle: float in [-10.0, 0.0, 10.0]:
					_emit_bullet(_aim.rotated(deg_to_rad(angle)))
			elif _direct_fire():
				_resolve_direct_shot()
			else:
				var spread: float = _rng.randf_range(-_data.spread_degrees, _data.spread_degrees) if _data.burst_size > 1 else 0.0
				_emit_bullet(_aim.rotated(deg_to_rad(spread)))
	if _events.is_empty():
		_finish()

## Transform the reviewed final-frame pixel through centering, flip, offset and parent transforms.
func projectile_origin() -> Vector2:
	var texture: Texture2D = _sprite.sprite_frames.get_frame_texture(_sprite.animation, _sprite.frame)
	var anchor: Vector2 = _data.projectile_anchor
	if anchor.x < 0.0:
		return _sprite.global_position
	var local_point: Vector2 = anchor - texture.get_size() * 0.5
	if _sprite.flip_h:
		local_point.x = -local_point.x
	if _sprite.flip_v:
		local_point.y = -local_point.y
	return _sprite.to_global(local_point + _sprite.offset)

## Keep projectiles under the room rather than a moving formation node.
func _projectile_parent(actor: Enemy) -> Node:
	return get_tree().current_scene if get_tree().current_scene != null else actor.get_parent()

## 治疗弹起手后重新对准目标身体，发出后沿直线飞行。
func _emit_healing_shot(actor: Enemy, target: Node2D) -> void:
	var origin: Vector2 = projectile_origin()
	var heading: Vector2 = origin.direction_to(_target_point(target))
	if heading.is_zero_approx():
		return
	var bullet: RangedBullet = preload("res://scene/battle/layer3/layer3_healing_projectile.gd").new()
	bullet.speed = _data.projectile_speed
	bullet.max_lifetime = (_data.attack_range + 12.0) / bullet.speed
	bullet.set("shooter_ref", weakref(actor))
	bullet.set("healing_amount", _data.healing_amount)
	bullet.setup(heading, 0.0)
	_projectile_parent(actor).add_child(bullet)
	bullet.global_position = origin

## 特种兵按起手时锁定的方向发射，弹体沿途检测单位与墙体。
func _emit_displacement_shot(actor: Enemy) -> void:
	var origin: Vector2 = projectile_origin()
	var heading: Vector2 = origin.direction_to(_point)
	if heading.is_zero_approx():
		heading = _aim if not _aim.is_zero_approx() else Vector2.RIGHT
	var bullet: RangedBullet = preload("res://scene/chapter5/rhodes_specialist_projectile.gd").new()
	bullet.speed = _data.projectile_speed
	bullet.max_lifetime = (_data.attack_range + actor.global_position.distance_to(origin)) / bullet.speed
	bullet.set("shooter_ref", weakref(actor))
	bullet.set("attacker_team", actor.get("team"))
	bullet.set("is_hook", kind == "grapple")
	bullet.set("displacement_distance", _data.displacement_distance)
	bullet.setup(heading, _data.attack_damage)
	_projectile_parent(actor).add_child(bullet)
	bullet.call("start_at", origin)
	shot_released.emit(origin, heading, _data.attack_damage)

## Reuse the compatible reflection bullet and each species' actual artwork.
func _emit_bullet(direction: Vector2) -> void:
	var actor: Enemy = _actor()
	if actor == null:
		return
	var origin: Vector2 = projectile_origin()
	var bullet: RangedBullet = preload("res://scene/chapter4/chapter4_projectile.gd").new()
	bullet.set("attacker_team", actor.get("team"))
	bullet.set("size_multiplier", 0.5 if actor.get("team") == "enemy" else 1.0)
	bullet.set("art_scale", 3.0 if _data.actor_id == "police_ranged" else 2.0)
	bullet.hit_radius = 4.0 if _data.actor_id == "police_ranged" else 3.0
	if _data.actor_id in ["armored_car", "helicopter"]:
		bullet.set("art_scale", bullet.get("HEAVY_ART_SCALE"))
		bullet.hit_radius = float(bullet.get("HEAVY_HIT_RADIUS"))
	bullet.speed = 115.0 if _data.actor_id == "weilong" else _data.projectile_speed
	bullet.max_lifetime = 2.8 if _data.actor_id == "weilong" else maxf(1, _data.attack_range / bullet.speed + 0.5)
	bullet.shooter_ref = weakref(actor)
	var battle: Node = actor.call("boss_controller") as Node
	bullet.boss_controller_ref = weakref(battle) if is_instance_valid(battle) else null
	bullet.setup(direction, _data.attack_damage)
	bullet.damage_kind = &"spell" if _data.actor_id == "rhodes_caster" else &"projectile"
	if _data.actor_id == "weilong":
		bullet.configure_pixel_visual(Color(0.95, 0.69, 0.38), true)
	else:
		var textures: Dictionary = {"rhodes_caster":preload("res://resources/texture/floor4/projectiles/spell.png"), "police_ranged":preload("res://resources/texture/floor4/projectiles/crossbow.png"), "armored_car":preload("res://resources/texture/floor4/projectiles/car_bullet.png"), "helicopter":preload("res://resources/texture/floor4/projectiles/car_bullet.png")}
		bullet.set("artwork", textures.get(_data.actor_id, preload("res://resources/texture/floor4/projectiles/sniper.png")))
	_projectile_parent(actor).add_child(bullet)
	bullet.global_position = origin
	shot_released.emit(origin, direction, _data.attack_damage)

## 我方支援的非激光直射（弩手、整合运动术士）改为直接判定；敌方直射、迫击炮与激光不经过这里。
func _direct_fire() -> bool:
	var actor: Enemy = _actor()
	return actor != null and actor.get("team") != "enemy"

## 直接判定一发：不生成子弹演员与命中特效，按 support_hit_chance 掷一次，命中由单位按原友方子弹口径结算。
## 仍发出 shot_released，攻击计数照常；未命中不造成伤害，也不画任何提示。
func _resolve_direct_shot() -> void:
	var actor: Enemy = _actor()
	var target: Node2D = _target.get_ref() as Node2D if _target != null else null
	if actor == null or target == null:
		return
	shot_released.emit(projectile_origin(), _aim, _data.attack_damage)
	if _rng.randf() >= support_hit_chance:
		return
	var kind: StringName = &"spell" if _data.actor_id == "rhodes_caster" else &"projectile"
	actor.call("_release_direct_shot", target, kind, _data.attack_range + _data.projectile_speed * 0.5)

## Emit locked, warned shells with independent damage and flight time.
func _emit_shell(point: Vector2) -> void:
	var actor: Enemy = _actor()
	if actor == null:
		return
	var shell: Node2D = preload("res://scene/chapter4/chapter4_shell.gd").new()
	var flight: float = _rng.randf_range(_data.shell_flight_min, _data.shell_flight_max)
	shell.set("source", actor)
	shell.set("start", projectile_origin())
	shell.set("landing", point)
	var battle: Node = actor.call("boss_controller") as Node
	shell.set("boss_controller_ref", weakref(battle) if is_instance_valid(battle) else null)
	shell.set("damage", _data.shell_damage)
	shell.set("duration", flight)
	shell.set("blast_radius", _data.shell_radius)
	shell.set("attacker_team", actor.get("team"))
	shell.set("vehicle_shell", _data.actor_id != "weilong")
	_projectile_parent(actor).add_child(shell)
	shell_released.emit(point, flight, _data.shell_damage)
	_shell_cd = _data.shell_cooldown

## A finished finite cycle permits the actor's ordinary cooldown to begin another attack.
func _finish() -> void:
	if is_instance_valid(_sprite) and kind != "fuse":
		_sprite.speed_scale = 1.0
	kind = "idle"
	_waiting = false
	_target = null
	cycle_finished.emit()
## Purple aircraft weapon shares caster warning, wall clipping, spell damage and AI avoidance.
## weapon_mode=laser（我方萨卡兹术士）沿用第三章红色激光原样，单跳伤害按 SUPPORT_LASER_HIT_SCALE 折算，
## 一轮扫射对单个目标约等于原一发法术弹；同线多名敌人都会被扫到。
func _emit_laser() -> void:
	var actor: Enemy = _actor()
	var target: Node2D = _target.get_ref() as Node2D if _target != null else null
	if actor == null or actor.is_attack_suppressed() or not is_instance_valid(target):
		cancel()
		return
	_beam = preload("res://scene/chapter3/chapter3_caster_laser.gd").new() as Node2D
	_beam.set("source", actor)
	_beam.set("target", target)
	_beam.set("source_offset", projectile_origin() - actor.global_position)
	_beam.set("attacker_team", actor.get("team"))
	_beam.set("reach", _data.attack_range)
	var sarkaz: bool = _data.weapon_mode == "laser"
	_beam.set("damage", _data.attack_damage * (SUPPORT_LASER_HIT_SCALE if sarkaz else 1.0))
	_beam.set("warning_duration", _animation_duration())
	_beam.set("direction", projectile_origin().direction_to(target.global_position).rotated(deg_to_rad(25.0)))
	if not sarkaz:
		_beam.set("palette", PackedColorArray([Color("a55aff"), Color("c17aff"), Color("6829be"), Color("b653ff"), Color("f0d5ff"), Color("cf8bff")]))
	_projectile_parent(actor).add_child(_beam)
