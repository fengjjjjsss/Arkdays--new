## ===== 黑蓑：完整动作、隐身与四向幻影 =====
extends Enemy

signal defeated()
const SLASH_FX: Script = preload("res://scene/chapter4/chapter4_slash_fx.gd")
const HUD: Script = preload("res://scene/ui/boss_hud.gd")
const PLATFORM_WATCH: Script = preload("res://scene/chapter4/chapter4_platform_watch.gd")
const CLONE: Script = preload("res://resources/enemies/common/heisuo_clone.gd")
@export var platform_execution_seconds: float = 10.0 ## 同一高台连续驻留斩杀时限。
@export var slash_radius: float = 76.8 ## 前方半圆半径。
@export var slash_damage: float = 4.0 ## 挥砍物伤。
@export var thrust_width: float = 64.0 ## 冲刺扫掠宽度。
@export var thrust_length: float = 160.0 ## 最长冲刺距离。
@export var thrust_damage: float = 3.5 ## 突刺物伤。
@export var thrust_speed: float = 400.0 ## 真实位移速度。
@export var windup_seconds: float = 0.4 ## 蓄力提示时间。
@export var attack_cooldown: float = 1.4 ## 普攻恢复后间隔。
@export var stealth_seconds: float = 5.0 ## 完全隐身最大持续。
@export var stealth_cooldown: float = 5.0 ## 出现结束后冷却。
@export var stealth_early_after: float = 1.5 ## 靠近目标可提前出现。
@export var clone_cooldown: float = 20.0 ## 分身技能冷却。
@export var clone_wait_seconds: float = 1.0 ## 幻影结束后等待。
@export var sprite_density: float = 0.65 ## 约36px原画本体缩到24px。
var battle_started: bool = false
var action: StringName = &"dormant" ## 动作期间不允许普通隐身。
var facing: Vector2 = Vector2.DOWN
var _clock: float = 0.0
var _attack_left: float = 1.0
var _stealth_left: float = 5.0
var _clone_left: float = 20.0
var _action_duration: float = 0.8
var _hit_done: bool = false
var _dash_fx_left: float = 0.0 ## 冲刺刀光发射间隔，仅视觉。
var _dash_remaining: float = 0.0
var _dash_hits: Dictionary = {}
var _clones: Array[Node2D] = []
var _clone_center: Vector2 = Vector2.ZERO
var _hud: CanvasLayer = null
var _alternating: bool = false
var _saved_layer: int = 4
var _resume_attack: bool = false
var _platform_watch: RefCounted = PLATFORM_WATCH.new() ## 高台计时独立于隐身与普通索敌。

## 基类保留生命、命中与掉落；关闭接触伤害，脚锚贴合地图。
func _ready() -> void:
	super._ready()
	set_meta(&"chapter4_unit", true)
	add_to_group(&"heisuo_boss")
	_saved_layer = collision_layer
	collision_mask = 1 | 16
	touch_damage_area.monitoring = false
	animated_sprite.scale = Vector2.ONE * sprite_density
	animated_sprite.position = Vector2(0.0, -21.0 * sprite_density)
	configure_damage_volume(Vector2(25.0, 26.0), Vector2(0.0, -13.65))
	_pose(&"move")
	animated_sprite.pause()

## 房间按开始按钮后调用，重复调用无副作用。
func start_battle() -> void:
	if battle_started or is_dead:
		return
	battle_started = true
	action = &"idle"
	_hud = HUD.new() as CanvasLayer
	add_child(_hud)
	_hud.call("setup", self, "BossHUD")
	set_chase_player()
	_pose(&"move")

## 自身计时而非异步队列，暂停自然冻结整个技能。
func _physics_process(delta: float) -> void:
	if is_dead or not battle_started:
		return
	_update_platform_watch(delta)
	_advance_effect_status(delta)
	_update_targeting(delta)
	_update_external_slow(delta)
	status.update(delta)
	_update_hit_blink(delta)
	_attack_left = maxf(0.0, _attack_left - delta * get_attack_rate_scale())
	_clone_left = maxf(0.0, _clone_left - delta * get_attack_rate_scale())
	if action not in [&"vanish", &"hidden", &"appear"]:
		_stealth_left = maxf(0.0, _stealth_left - delta)
	if status.is_stunned():
		animated_sprite.pause()
		return
	if not animated_sprite.is_playing() and action != &"hidden":
		animated_sprite.play(animated_sprite.animation, -1.0 if action == &"appear" else 1.0)
	if is_attack_suppressed() and action in [&"slash", &"thrust", &"clones"]:
		_cancel_attacks()
		action = &"idle"
		_attack_left = attack_cooldown
		_pose(&"move")
	_clock += delta
	velocity = Vector2.ZERO
	var target: Player = _find_player()
	match action:
		&"vanish":
			if _clock >= _action_duration:
				action = &"hidden"
				_clock = 0.0
				animated_sprite.visible = false
		&"hidden":
			if _clock >= stealth_seconds or (target != null and _clock >= stealth_early_after and global_position.distance_to(target.global_position) <= slash_radius):
				_begin_appear(true)
			else:
				_move(target, delta, false)
		&"appear":
			if _clock >= _action_duration:
				action = &"idle"
				collision_layer = _saved_layer
				status.break_stealth()
				_stealth_left = stealth_cooldown
				if _resume_attack and target != null and not is_attack_suppressed():
					_begin_attack(target)
				else:
					_pose(&"move")
		&"slash":
			if not _hit_done and _clock >= windup_seconds:
				_hit_done = true
				_slash_hit()
			if _clock >= _action_duration:
				_finish_attack()
		&"thrust":
			if _clock >= windup_seconds and _dash_remaining > 0.0:
				_dash_step(delta)
			if _clock >= _action_duration and _dash_remaining <= 0.0:
				_finish_attack()
		&"clones":
			if not _hit_done and _clock >= windup_seconds:
				_hit_done = true
				_spawn_clones()
			if _hit_done and _clones_finished():
				action = &"clone_wait"
				_clock = 0.0
				_pose(&"move")
				animated_sprite.pause()
		&"clone_wait":
			if _clock >= clone_wait_seconds:
				_begin_vanish(true)
		&"idle":
			if target == null:
				return
			facing = global_position.direction_to(target.global_position)
			if not is_attack_suppressed() and _clone_left <= 0.0:
				_begin_clones(target.global_position)
			elif _stealth_left <= 0.0:
				_begin_vanish(false)
			elif not is_attack_suppressed() and _attack_left <= 0.0 and global_position.distance_to(target.global_position) <= thrust_length:
				_begin_attack(target)
			else:
				_move(target, delta, true)
	queue_redraw()

## 黑蓑普通追击不锁定高台目标，保留地面目标既有威胁排序。
func _can_target(candidate: Player) -> bool:
	return not PLATFORM_WATCH.elevated(candidate) and super._can_target(candidate)

## 超时高台角色单独斩杀，不因没有可追击地面目标而停表。
func _update_platform_watch(delta: float) -> void:
	var due: Array[Node2D] = _platform_watch.call("step", self, delta, platform_execution_seconds, battle_started and not is_dead)
	for target: Node2D in due:
		if target.get("dev_invincible") == true:
			continue
		var effect: Node2D = SLASH_FX.spawn(self, facing, slash_radius, SLASH_FX.SILVER)
		if effect != null:
			effect.global_position = target.global_position
		PLATFORM_WATCH.execute_target(target)

## 第四章复用地面路由，避免启用第三章专属伤害上限。
func _uses_chapter3_ground_routes() -> bool:
	if _ground_routes == null:
		_ground_routes = GROUND_ROUTES.for_room(get_parent())
	return _ground_routes != null

## 共享地面寻路避开墙与地图边界，隐身沿真实路线移动。
func _move(target: Player, delta: float, animate: bool) -> void:
	if target == null:
		return
	var target_position: Vector2 = target.global_position
	var direction: Vector2 = _compute_move_direction(delta, target_position)
	velocity = direction * _get_speed()
	move_and_slide()
	_repath_if_needed(delta, target_position)
	if animate:
		if direction.length_squared() > 0.01:
			facing = direction
			_pose(&"move")
		else:
			animated_sprite.pause()

## 动作期间拒绝隐身，分身后的强制隐身只从等待状态进入。
func _begin_vanish(force: bool = false) -> void:
	if is_dead or action not in [&"idle", &"clone_wait"] or (not force and _stealth_left > 0.0):
		return
	action = &"vanish"
	_clock = 0.0
	velocity = Vector2.ZERO
	_resume_attack = false
	status.apply_stealth(stealth_seconds + 3.0)
	collision_layer = 0
	_pose(&"down")

## 出现严格倒放消散，出现完成才恢复伤害和索敌。
func _begin_appear(attack_after: bool) -> void:
	action = &"appear"
	_clock = 0.0
	_resume_attack = attack_after
	animated_sprite.visible = true
	_pose(&"down", true)

## 隐身转换期间也无敌；保留通用隐匿契约供队友AI判断。
func is_stealthed() -> bool:
	return action in [&"dormant", &"vanish", &"hidden", &"appear"] or super.is_stealthed()

## 黑蓑隐身由动作与 visible 控制；消散/出现动画期间保持原来的淡影，不随普通敌人完全隐形。
func stealth_alpha() -> float:
	return 0.25

## 兼容现有队员策略的Boss无敌排除接口。
func is_centurion_invulnerable() -> bool:
	return is_stealthed()

## 全部命中入口都最终通过此函数，法术、爆炸和近战统一屏蔽。
func _take_damage(amount: float, source: Player = null, damage_kind: StringName = &"direct", ignore_defense: bool = false, defense_scale: float = 1.0) -> void:
	if is_dead or is_stealthed():
		return
	super._take_damage(amount, source, damage_kind, ignore_defense, defense_scale)
	if is_instance_valid(_hud):
		_hud.call("refresh")

## 挥砍和正交突刺轮换，起手锁定朝向并播放完整八帧动作。
func _begin_attack(target: Player) -> void:
	facing = global_position.direction_to(target.global_position)
	_alternating = not _alternating
	action = &"slash" if _alternating else &"thrust"
	if action == &"thrust":
		facing = cardinal_direction(facing)
	_dash_hits.clear()
	_dash_fx_left = 0.0
	_dash_remaining = _clear_distance(global_position, facing, thrust_length)
	_hit_done = false
	_clock = 0.0
	_pose(action)
	_action_duration = maxf(_action_duration, windup_seconds + _dash_remaining / thrust_speed)

## 突刺四正交方向吸附，不产生斜向视觉或判定。
func cardinal_direction(direction: Vector2) -> Vector2:
	if absf(direction.x) > absf(direction.y):
		return Vector2.RIGHT if direction.x >= 0.0 else Vector2.LEFT
	return Vector2.DOWN if direction.y >= 0.0 else Vector2.UP

## 前方半圆只命中一次，墙遮挡不会隔墙扣血。
func _slash_hit() -> void:
	SLASH_FX.spawn(self, facing, slash_radius, SLASH_FX.SILVER)
	for node: Node in get_tree().get_nodes_in_group(&"player"):
		var player: Player = node as Player
		if player == null or player.current_hp <= 0.0:
			continue
		var offset: Vector2 = player.global_position - global_position
		if offset.length() <= slash_radius and offset.dot(facing) >= 0.0 and _clear_distance(global_position, offset.normalized(), offset.length()) >= offset.length() - 1.0:
			player.receive_attack(resolve_outgoing_damage(slash_damage), &"melee", self)

## 突刺使用真实移动前后位置扫掠，撞墙即结束，命中集防重复。
func _dash_step(delta: float) -> void:
	var previous: Vector2 = global_position
	var step: float = minf(_dash_remaining, thrust_speed * delta)
	velocity = facing * step / maxf(delta, 0.0001)
	move_and_slide()
	var traveled: float = previous.distance_to(global_position)
	_dash_remaining = maxf(0.0, _dash_remaining - traveled)
	_sweep_targets(previous, global_position, thrust_width, thrust_damage, _dash_hits)
	_dash_fx_left -= delta
	if traveled > 0.1 and _dash_fx_left <= 0.0:
		SLASH_FX.spawn_thrust(self, facing, minf(64.0, _dash_remaining + traveled))
		_dash_fx_left = 0.08
	if traveled < step * 0.8:
		_dash_remaining = 0.0

## 每帧扫掠线段按宽度命中存活队员，依真实墙遮挡过滤。
func _sweep_targets(start: Vector2, finish: Vector2, width: float, damage: float, hits: Dictionary) -> void:
	for node: Node in get_tree().get_nodes_in_group(&"player"):
		var player: Player = node as Player
		if player == null or player.current_hp <= 0.0 or hits.has(player.get_instance_id()):
			continue
		var travel: Vector2 = finish - start
		var along: float = (player.global_position - start).dot(travel.normalized())
		if along < 0.0 or along > travel.length() + 0.001:
			continue
		var nearest: Vector2 = Geometry2D.get_closest_point_to_segment(player.global_position, start, finish)
		var offset: Vector2 = player.global_position - nearest
		if offset.length() <= width * 0.5 and _clear_distance(nearest, offset.normalized(), offset.length()) >= offset.length() - 1.0:
			hits[player.get_instance_id()] = true
			player.receive_attack(resolve_outgoing_damage(damage), &"melee", self)

## 墙射线限制路线；幻影出生位置也不跨越中心附近墙壁。
func _clear_distance(origin: Vector2, direction: Vector2, length: float) -> float:
	if length <= 0.001:
		return 0.0
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(origin, origin + direction * length, 1 | 16)
	query.hit_from_inside = true
	query.exclude = [get_rid()]
	var hit: Dictionary = get_world_2d().direct_space_state.intersect_ray(query)
	return maxf(0.0, origin.distance_to(hit["position"]) - 6.0) if not hit.is_empty() else length

## 分身锁定一个中心，完整蓄力后四方向同时冲刺。
func _begin_clones(center: Vector2) -> void:
	action = &"clones"
	_clock = 0.0
	_hit_done = false
	_clone_center = center
	_clone_left = clone_cooldown
	_pose(&"thrust")

## 幻影不注册enemy、不持有血量，每个独立一次伤害。
func _spawn_clones() -> void:
	_clones.clear()
	for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		var distance: float = _clear_distance(_clone_center, direction, thrust_length)
		var clone: Node2D = CLONE.new() as Node2D
		get_parent().add_child(clone)
		clone.call("setup", self, _clone_center + direction * distance, _clone_center, -direction)
		_clones.append(clone)

## 幻影全部到达/撞墙/消散完毕才开始一秒等待。
func _clones_finished() -> bool:
	for clone: Node2D in _clones:
		if is_instance_valid(clone) and not bool(clone.get("finished")):
			return false
	return true

## 普攻恢复完成后重置间隔，冷却不截断动画。
func _finish_attack() -> void:
	action = &"idle"
	_attack_left = attack_cooldown
	_pose(&"move")

## 动作名根据前后侧匹配现有资源，反放用于出现。
func _pose(kind: StringName, reverse: bool = false) -> void:
	var suffix: String = "side" if absf(facing.x) > absf(facing.y) else "back" if facing.y < 0.0 else "front"
	var animation: StringName = StringName(str(kind) + "_" + suffix)
	animated_sprite.flip_h = suffix == "side" and facing.x < 0.0
	if kind == &"move" and animated_sprite.animation == animation and animated_sprite.is_playing():
		return
	animated_sprite.play(animation, -1.0 if reverse else 1.0, reverse)
	_action_duration = float(animated_sprite.sprite_frames.get_frame_count(animation)) / animated_sprite.sprite_frames.get_animation_speed(animation)

## 实际提示跟起手锁定方向，分身显示四条中心汇聚带。
func _draw() -> void:
	if action not in [&"slash", &"thrust", &"clones"] or _clock >= windup_seconds:
		return
	var color: Color = Color(0.9, 0.2, 0.25, 0.25)
	if action == &"slash":
		var points: PackedVector2Array = PackedVector2Array([Vector2.ZERO])
		for index: int in range(25):
			points.append(Vector2.from_angle(facing.angle() - PI * 0.5 + PI * float(index) / 24.0) * slash_radius)
		draw_colored_polygon(points, color)
	else:
		var directions: Array[Vector2] = []
		if action == &"thrust":
			directions.append(facing)
		else:
			directions.assign([Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT])
		var origin: Vector2 = Vector2.ZERO if action == &"thrust" else to_local(_clone_center)
		for direction: Vector2 in directions:
			var perpendicular: Vector2 = direction.orthogonal() * thrust_width * 0.5
			var distance: float = thrust_length
			draw_colored_polygon(PackedVector2Array([origin - perpendicular, origin + perpendicular, origin + direction * distance + perpendicular, origin + direction * distance - perpendicular]), color)

## 中断与死亡清除幻影，不能留下异步伤害队列。
func _cancel_attacks() -> void:
	_dash_remaining = 0.0
	_hit_done = true
	for clone: Node2D in _clones:
		if is_instance_valid(clone):
			clone.set("finished", true)
			clone.queue_free()
	_clones.clear()
	queue_redraw()

## 保留击杀事件和掉落生命周期，立即发胜利信号并清空血条。
func _die() -> void:
	_platform_watch.call("reset")
	_cancel_attacks()
	action = &"dead"
	animated_sprite.visible = true
	collision_layer = 0
	if is_instance_valid(_hud):
		_hud.queue_free()
	super._die()
	defeated.emit()

## 死亡用当前方向消散完整帧，基类回调负责掉落和释放。
func _play_death_animation() -> void:
	_pose(&"down")

## 只有死亡动作结束才释放，消散与出现不误触发死亡。
func _on_animation_finished() -> void:
	if is_dead:
		_try_drop_pickup()
		queue_free()

## 房间释放也清除挂在房间上的幻影。
func _exit_tree() -> void:
	_platform_watch.call("reset")
	_cancel_attacks()
