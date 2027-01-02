## ===== Chapter three: ordinary melee and ranged infantry =====
extends Enemy

enum Role { BLADE, GREATSWORD, SHIELDMAN, CASTER, ARCHER, MORTAR }
@export var caster_attack_interval: float = 5.0 ## Instance-level elite spell interval.
@export var caster_laser_length: float = 130.0 ## Instance-level finite spell reach.
@export var role: Role = Role.BLADE ## Fixed role selected by the unit scene.
const PROJECTILE: PackedScene = preload("res://scene/ranged_bullet.tscn")
const CASTER_ATTACK_INTERVAL: float = 5.0 ## Start-to-start interval; other enemy timings are unchanged.
const LASER: Script = preload("res://scene/chapter3/chapter3_caster_laser.gd")
var _laser: Node2D = null ## Active warning/sweep holds the attack pose.
var _sweep_side: float = 1.0 ## Alternate the initial aim offset.
const SHELL: Script = preload("res://scene/chapter3/chapter3_mortar_shell.gd")
const MORTAR_ATTACK_INTERVAL: float = 7.2 ## 炮手起手间隔：3.6→7.2 秒（用户要求削弱炮手 100%）。
var _order_wait: bool = false ## 末哨号令前摇期间暂停本单位的普通动作。
var _order_goal: Vector2 = Vector2.ZERO
var _rush_left: float = 0.0
var sentinel_flag: Node2D = null ## 第二层不灭旗帜派给本单位的扶旗目标。
var sentinel_flag_radius: float = 0.0 ## 进入旗圈后驻足，继续对附近队员作战。
var _cooldown: float = 1.4 ## Spawn reaction window.
var _windup: float = 0.0 ## Ordinary attack preparation.
var _aim: Vector2 = Vector2.RIGHT ## Direction locked at attack start.
var _aim_position: Vector2 = Vector2.ZERO ## Mortar locks a ground position.
var _attacking: bool = false ## Drives visual attack feedback.
var _burst_profile: Dictionary = {} ## P4急射组（仅弓手）：{windup, shots, gap, interval}；空=原单发攻击。
var _burst_left: int = 0 ## 首发已释放后仍排队的剩余发数；死亡/眩晕/沉默/目标失效清空。
var _burst_timer: float = 0.0 ## 距下一发的攻击时钟（与准备同用 attack_delta，不另起旁路计时）。
var _burst_target: WeakRef = null ## 起手锁定的目标，失效即取消剩余队列。
var burst_shots_fired: int = 0 ## 急射实际发射数（测试统计）。

## Set chapter three body collision to avoid walls and platform bodies.
func _ready() -> void:
	super._ready()
	collision_mask = 17
	set_meta(&"chapter3_unit", true)

## Advance ordinary attack timing; silence cancels preparation immediately.
func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if is_dead:
		_cancel_laser()
		return
	if _order_wait or _rush_left > 0.0:
		_step_order(delta)
		return
	if animated_sprite.animation == config.move_animation_name:
		if absf(velocity.x) > 1.0:
			animated_sprite.flip_h = velocity.x < 0.0
		if velocity.length_squared() <= 1.0:
			animated_sprite.pause()
		elif not animated_sprite.is_playing():
			animated_sprite.play(config.move_animation_name)
	var attack_delta: float = delta * get_centurion_attack_multiplier() * get_attack_rate_scale()
	_cooldown = maxf(0.0, _cooldown - attack_delta)
	if is_attack_suppressed():
		_cancel_laser()
		_cancel_burst()
		_windup = 0.0
		_attacking = false
		_restore_move_animation()
		queue_redraw()
		return
	## 激光有独立计时，攻速变化时也以光束开始扫射的时刻切到施法帧。
	if role == Role.CASTER and is_instance_valid(_laser) and not _laser.is_queued_for_deletion() and bool(_laser.call("is_released")):
		if animated_sprite.animation == &"attack" and animated_sprite.frame == 0:
			animated_sprite.frame = 1
	if _burst_left > 0:
		_advance_burst(attack_delta)
		return
	if _windup > 0.0:
		_windup = maxf(0.0, _windup - attack_delta)
		queue_redraw()
		if _windup <= 0.0:
			_finish_attack()
		return
	if is_instance_valid(_laser) and not _laser.is_queued_for_deletion():
		return
	if _attacking:
		_attacking = false
		if animated_sprite.animation == &"attack":
			animated_sprite.play(&"attack", 1.5)
			animated_sprite.set_frame_and_progress(2, 0.0)
	var player: Player = _find_player()
	if not _valid_target(player) or _cooldown > 0.0:
		return
	var distance: float = global_position.distance_to(player.global_position)
	if _is_melee() and _player_elevated(player):
		return
	if distance > _attack_range() or (role != Role.MORTAR and not _has_sight(player.global_position)):
		return
	_aim = global_position.direction_to(player.global_position)
	if _aim == Vector2.ZERO:
		_aim = Vector2.RIGHT
	_aim_position = player.global_position
	var delay: float = consume_windup_delay() ## 截击III：本次准备额外延长（施法激光的无害预警同步延长）
	_windup = (0.42 if _is_melee() else (0.9 if role == Role.MORTAR else (0.7 if role == Role.CASTER else 0.6))) + delay
	_cooldown = 1.5 if role == Role.BLADE else (2.2 if _is_melee() else (MORTAR_ATTACK_INTERVAL if role == Role.MORTAR else (caster_attack_interval if role == Role.CASTER else 2.5)))
	if _bursting_archer():
		_windup = float(_burst_profile.get("windup", 0.9)) + delay
		_cooldown = float(_burst_profile.get("interval", 6.5))
		_burst_target = weakref(player)
	_attacking = true
	animated_sprite.flip_h = _aim.x < 0.0
	if animated_sprite.sprite_frames.has_animation(&"attack"):
		## 三帧依次是起手、刀光或弹焰、收势。蓄力时不让弹焰提前闪过。
		animated_sprite.play(&"attack")
		animated_sprite.set_frame_and_progress(0, 0.0)
		animated_sprite.pause()
	if role == Role.CASTER:
		_start_laser(player, delay)
	queue_redraw()

## 截击：准备期（刀兵/大剑/盾兵挥砍、弓手、炮手、术士激光的无害预警）尚未首次释放时可取消；
## 冷却在起手时已设定，取消后照常进入；术士进入扫射后即为已释放，不再取消。
## 术士的准备倒计时与激光计时按不同速率推进（虚弱/鼓舞），所以术士只以激光自身状态为准：仍在无害预警才算未释放。
func try_interrupt_basic_attack() -> bool:
	if is_dead:
		return false
	if role == Role.CASTER:
		if not is_instance_valid(_laser) or _laser.is_queued_for_deletion() or bool(_laser.call("is_released")):
			return false
	elif _windup <= 0.0:
		return false
	_cancel_laser()
	_windup = 0.0
	_attacking = false
	_restore_move_animation()
	queue_redraw()
	return true

## P4急射组：只给实体弹弓手安装；激光、炮手与近战不套这个接口。
func set_burst_profile(profile: Dictionary) -> void:
	if role != Role.ARCHER or is_dead:
		return
	_burst_profile = profile.duplicate()

## 当前是否为已安装急射变体的弓手。
func _bursting_archer() -> bool:
	return role == Role.ARCHER and int(_burst_profile.get("shots", 1)) > 1

## 首发已释放后的有限连射：按攻击时钟逐发，目标失效即停，期间原地站定。
func _advance_burst(attack_delta: float) -> void:
	var target: Player = _burst_target.get_ref() as Player if _burst_target != null else null
	if not _valid_target(target):
		_cancel_burst()
		_restore_move_animation()
		return
	_burst_timer -= attack_delta
	if _burst_timer > 0.0:
		return
	_fire_bullet(_aim)
	burst_shots_fired += 1
	_burst_left -= 1
	_burst_timer += float(_burst_profile.get("gap", 0.18))

## 清掉尚未发射的连射队列（已飞出的子弹不受影响）。
func _cancel_burst() -> void:
	_burst_left = 0
	_burst_timer = 0.0
	_burst_target = null

## Identify plain sword attacks without introducing special abilities.
func _is_melee() -> bool:
	return role <= Role.SHIELDMAN

## Ignore downed allies while retaining all live squad members as targets.
func _valid_target(player: Player) -> bool:
	return is_instance_valid(player) and player.current_hp > 0.0 and player.get("is_downed") != true

## Sword infantry redirect toward a live ground ally rather than waiting below a platform.
func _find_player() -> Player:
	var selected: Player = super._find_player()
	if not _is_melee() or not _valid_target(selected) or not _player_elevated(selected):
		return selected
	var best: Player = null
	var nearest: float = INF
	for node: Node in get_tree().get_nodes_in_group(&"player"):
		var candidate: Player = node as Player
		if not _valid_target(candidate) or _player_elevated(candidate):
			continue
		var distance: float = global_position.distance_squared_to(candidate.global_position)
		if distance < nearest:
			nearest = distance
			best = candidate
	if best != null:
		_combat_target = best
		_target_switch_left = 5.0
	return best

## Platform height protects allies from ground swords.
func _player_elevated(player: Player) -> bool:
	return bool(player.get_meta(&"on_platform", false)) or (player is SkullActor and (player as SkullActor).is_elevated) or OPERATOR_FIELDS.airborne(player)

## Ordinary weapon reach is separate from body contact radius.
func _attack_range() -> float:
	if role == Role.GREATSWORD:
		return 31.0
	if _is_melee():
		return 25.0
	return 265.0 if role == Role.MORTAR else (caster_laser_length if role == Role.CASTER else 210.0)

## 扶旗命令覆盖巡逻和追击，既有诱饵仍然可将扶旗者拉走。
func _get_nav_target_position() -> Vector2:
	if is_instance_valid(sentinel_flag) and not _lure_active():
		return sentinel_flag.global_position
	return super._get_nav_target_position()

## Preparation and occupied platforms hold position; ranged units keep standoff.
func _compute_move_direction(delta: float, target_pos: Vector2) -> Vector2:
	if _order_wait or _rush_left > 0.0:
		return Vector2.ZERO
	if on_platform or bool(get_meta(&"on_platform", false)) or _windup > 0.0 or _burst_left > 0 or (is_instance_valid(_laser) and not _laser.is_queued_for_deletion()):
		return Vector2.ZERO
	if is_instance_valid(sentinel_flag) and not _lure_active():
		if global_position.distance_squared_to(target_pos) <= sentinel_flag_radius * sentinel_flag_radius * 0.64:
			return Vector2.ZERO
		return super._compute_move_direction(delta, target_pos)
	var player: Player = _find_player()
	if nav_mode == NavMode.CHASE_PLAYER and _valid_target(player):
		var distance: float = global_position.distance_to(player.global_position)
		if _is_melee() and distance < _attack_range() - 3.0:
			return Vector2.ZERO
		if not _is_melee() and distance < (160.0 if role == Role.MORTAR else 125.0) and _has_sight(player.global_position):
			return Vector2.ZERO
	return super._compute_move_direction(delta, target_pos)

## Walls block guns and spells; platform walls intentionally do not.
func _has_sight(target: Vector2) -> bool:
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, target, 1)
	return get_world_2d().direct_space_state.intersect_ray(query).is_empty()

## Resolve the prepared weapon attack once; silence also blocks release.
func _finish_attack() -> void:
	if role == Role.CASTER:
		if is_dead or is_attack_suppressed():
			_cancel_laser()
		elif not is_instance_valid(_laser):
			_start_laser(_find_player())
		return
	_attacking = false
	if is_dead or is_attack_suppressed():
		_restore_move_animation()
		return
	if _is_melee():
		_release_weapon(_aim, true)
		_swing()
	elif role == Role.MORTAR:
		_release_weapon(global_position.direction_to(_aim_position), false)
		_launch_shell(_aim_position)
	else:
		_fire_bullet(_aim)
		if _bursting_archer():
			burst_shots_fired += 1
			_burst_left = int(_burst_profile.get("shots", 1)) - 1
			_burst_timer = float(_burst_profile.get("gap", 0.18))
	queue_redraw()

## 武器攻击原始伤害取自兵种资源的 weapon_damage；出手处再经 resolve_outgoing_damage 结算。
func _weapon_damage() -> float:
	return config.weapon_damage if config != null else 0.0

## A locked-direction sword swing strikes only nearby ground allies in its arc.
func _swing() -> void:
	for candidate: Node in get_tree().get_nodes_in_group(&"player"):
		var player: Player = candidate as Player
		if not _valid_target(player) or _player_elevated(player):
			continue
		var offset: Vector2 = player.global_position - global_position
		if offset.length() <= _attack_range() and (offset.is_zero_approx() or _aim.dot(offset.normalized()) >= 0.35) and _has_sight(player.global_position):
			player.receive_attack(resolve_outgoing_damage(_weapon_damage()), &"melee", self)

## Reuse proven straight projectile collision for the ordinary archer.
func _fire_bullet(direction: Vector2) -> void:
	_release_weapon(direction, false)
	var bullet: RangedBullet = PROJECTILE.instantiate() as RangedBullet
	bullet.hostile_source_ref = weakref(self)
	bullet.speed = 132.0
	bullet.max_lifetime = 3.0
	bullet.setup(direction, resolve_outgoing_damage(_weapon_damage()))
	## 射手弹改深琥珀色，在第三层沙地上更醒目；其他兵种保留原浅黄。
	bullet.configure_pixel_visual(Color(0.78, 0.45, 0.08) if role == Role.ARCHER else Color(0.9, 0.83, 0.49), role == Role.ARCHER)
	get_parent().add_child(bullet)
	bullet.global_position = global_position

## Mortar arcs over scenery with an explicit warning at the locked landing point.
func _launch_shell(landing: Vector2) -> void:
	var shell: Node2D = SHELL.new() as Node2D
	shell.set("source", self)
	shell.set("start", global_position)
	shell.set("landing", landing)
	shell.set("damage", _weapon_damage())
	get_parent().add_child(shell)

## New sword infantry have no contact damage; damage belongs to the visible swing.
func _on_touch_body_entered(_body: Node2D) -> void:
	pass

## 出手才播放刀光或弹焰。急射每一发从同一帧开始，保持射击朝向。
func _release_weapon(direction: Vector2, melee: bool) -> void:
	if animated_sprite.sprite_frames.has_animation(&"attack"):
		animated_sprite.play(&"attack", 1.5)
		animated_sprite.set_frame_and_progress(1, 0.0)
	_show_release(direction, melee, Vector2.INF, _attack_range() if melee else 0.0)

## 实际移动与伤害不等收招，视觉播完后再交还行走动画。
func _on_animation_finished() -> void:
	if not is_dead and animated_sprite.animation == &"attack":
		if _burst_left <= 0:
			_restore_move_animation()
		return
	super._on_animation_finished()

## Resume locomotion animation after attacks or cancellation.
func _restore_move_animation() -> void:
	if not is_dead and animated_sprite.animation != config.move_animation_name:
		animated_sprite.play(config.move_animation_name)

## Display an understated directional sword warning during the windup.
## 急射弓手准备期额外画一条琥珀色瞄准线，比普通弓手的准备更显眼。
func _draw() -> void:
	if _order_wait:
		draw_dashed_line(Vector2.ZERO, to_local(_order_goal), Color("ff784690"), 1.0, 5.0)
		draw_arc(Vector2.ZERO, 12.0, 0, TAU, 20, Color.GOLD, 2.0)
	if _bursting_archer() and _windup > 0.0 and not is_dead:
		draw_line(Vector2(0, -6), Vector2(0, -6) + _aim * 22.0, Color(1.0, 0.72, 0.25, 0.85), 1.0)
		draw_rect(Rect2(Vector2(-1, -14), Vector2(2, 3)), Color(1.0, 0.85, 0.35, 1.0))
		return
	if not _attacking or not _is_melee() or is_dead:
		return
	## 预备时只亮出靠近刀尖的一截冷钢，出手后切到完整刀光。
	var reach: float = _attack_range()
	StrikeArt.cel(self, StrikeArt.IMPACTS, Vector2(48, 48), 0, StrikeArt.Impact.STEEL, Vector2.ZERO,
		Vector2(reach, reach * 1.7), _aim.angle(), Vector2(0, 0.5), Color(1, 0.62, 0.4, 0.75), _aim.x < 0.0)

## Attack windups retain their locked target.
func _target_action_locked() -> bool:
	return _windup > 0.0 or _burst_left > 0 or (is_instance_valid(_laser) and not _laser.is_queued_for_deletion()) or super._target_action_locked()

## Begin a harmless offset warning followed by the bounded tracking sweep.
func _start_laser(player: Player, extra_warning: float = 0.0) -> void:
	if not _valid_target(player):
		return
	_laser = LASER.new() as Node2D
	_laser.set("source", self)
	if extra_warning > 0.0:
		_laser.set("warning_duration", float(_laser.get("warning_duration")) + extra_warning)
	_laser.set("reach", caster_laser_length)
	_laser.set("damage", resolve_outgoing_damage(_weapon_damage()))
	_laser.set("target", player)
	_laser.set("direction", _aim.rotated(deg_to_rad(25.0) * _sweep_side))
	_sweep_side *= -1.0
	get_parent().add_child(_laser)
	_attacking = true

## Owner cancellation removes warning and live beam without another hit.
func _cancel_laser() -> void:
	if is_instance_valid(_laser):
		_laser.queue_free()
	_laser = null

## Death cancels a pending caster attack before normal death feedback.
func _die() -> void:
	if has_meta(&"pact_holder"):
		var holder: Object = (get_meta(&"pact_holder") as WeakRef).get_ref()
		if is_instance_valid(holder):
			holder.call("guard_fell", self)
	_cancel_laser()
	_cancel_burst()
	_windup = 0.0
	_attacking = false
	super._die()

## ===== 不灭旗帜：最后号令 =====

## 冻结普攻蓄势，记录指令位置。由房间统一下发与解除。
func prepare_order(goal: Vector2) -> void:
	_cancel_laser()
	_cancel_burst()
	_attacking = false
	_windup = 0.0
	_order_wait = true
	_order_goal = goal
	_aim = global_position.direction_to(goal)
	if _aim.is_zero_approx():
		_aim = Vector2.DOWN
	animated_sprite.flip_h = _aim.x < 0.0
	if animated_sprite.sprite_frames.has_animation(&"attack"):
		animated_sprite.play(&"attack")
		animated_sprite.pause()
	queue_redraw()

## 远程朝旧点齐射，近战沿固定方向突进，不再读取主控位置。
func release_order(cancelled: bool) -> void:
	_order_wait = false
	_cooldown = 1.5
	_restore_move_animation()
	queue_redraw()
	if cancelled or is_dead or is_attack_suppressed():
		return
	if _is_melee() and not on_platform:
		_rush_left = minf(0.8, global_position.distance_to(_order_goal) / 220.0)
		_release_weapon(_aim, true)
	elif role == Role.MORTAR:
		_launch_shell(_order_goal)
	else:
		_fire_bullet(_aim)

## 冲锋碰墙或接触目标后立即结束，仅触发一次原有近战结算。
func _step_order(delta: float) -> void:
	if _order_wait:
		return
	if is_attack_suppressed():
		_rush_left = 0.0
		return
	var hit: KinematicCollision2D = move_and_collide(_aim * 220.0 * minf(delta, _rush_left))
	_rush_left = maxf(0.0, _rush_left - delta)
	for node: Node in get_tree().get_nodes_in_group(&"player"):
		var player: Player = node as Player
		if _valid_target(player) and not _player_elevated(player) and global_position.distance_to(player.global_position) <= 18.0:
			_rush_left = 0.0
			break
	if hit != null or _rush_left <= 0.0:
		_rush_left = 0.0
		_swing()
		PixelFx.shockwave(self, global_position, 18.0)
