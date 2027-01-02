## ===== 第二层：整合运动五种敌人，复用基类导航与掉落 =====
extends Enemy

enum Role { HOUND, SOLDIER, SCAVENGER, RIOTER, CASTER }
@export var role: Role = Role.SOLDIER ## 场景选择具体战斗行为
const PROJECTILE: PackedScene = preload("res://scene/ranged_bullet.tscn")
const HOUND_BITE_INTERVAL: float = 1.2 ## 猎狗贴身咬击间隔，长于玩家1秒受击无敌。
var _cooldown: float = 1.6 ## 出生后保留反应时间
var _windup: float = 0.0 ## 攻击蓄力期间停止移动
## 此批兵种没有独立攻击图集，以实际蓄力比例驱动提亮。
var _windup_duration: float = 0.0
var _aim: Vector2 = Vector2.RIGHT ## 施法开始锁定方向
var _hazards: Array[Node2D] = [] ## 死亡取消尚未结算的攻击

## 猎狗身体仍为4px，咬击区域6.5px覆盖到玩家碰撞体12px的站距，不扩张窄路碰撞体。
func _ready() -> void:
	super._ready()
	if role == Role.HOUND:
		var shape: CircleShape2D = touch_damage_area.get_node("CollisionShape2D").shape as CircleShape2D
		if shape != null:
			shape.radius = 6.5

## 复用导航后推进蓄力；无视野不能启动隔墙攻击。
func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if is_dead:
		return
	var suppressed: bool = is_attack_suppressed()
	if suppressed:
		_windup = 0.0
		animated_sprite.self_modulate = Color.WHITE
	if _windup <= 0.0:
		if absf(velocity.x) > 1.0:
			animated_sprite.flip_h = velocity.x < 0.0
		if velocity.length_squared() <= 1.0:
			animated_sprite.pause()
		elif not animated_sprite.is_playing():
			animated_sprite.play(config.move_animation_name)
	if suppressed:
		return
	if _windup > 0.0:
		_windup = maxf(0.0, _windup - delta)
		var tint: Color = Color(1.2, 0.7, 0.6) if role == Role.RIOTER else Color(0.7, 1.1, 1.4)
		var progress: float = 1.0 - clampf(_windup / maxf(_windup_duration, 0.001), 0.0, 1.0)
		animated_sprite.self_modulate = Color.WHITE.lerp(tint, 0.35 + 0.65 * progress)
		if _windup <= 0.0:
			animated_sprite.self_modulate = Color.WHITE
			if role == Role.CASTER:
				_fire_spell()
			elif role == Role.RIOTER:
				_show_release(_aim, true, Vector2.INF, 24.0, COMBAT_FEEDBACK.Weapon.CONTACT)
		return
	_cooldown = maxf(0.0, _cooldown - delta * get_attack_rate_scale())
	if role == Role.HOUND:
		_bite_overlapping_player()
		return
	if role != Role.RIOTER and role != Role.CASTER:
		return
	var player: Player = _find_player()
	if player == null or player.current_hp <= 0 or _cooldown > 0.0:
		return
	var distance: float = global_position.distance_to(player.global_position)
	if not _has_sight(player.global_position):
		return
	if role == Role.RIOTER and distance < 33.0:
		_begin_smash()
	elif role == Role.CASTER and distance < 185.0:
		_windup = 0.65 + consume_windup_delay()
		_cooldown = 3.2
	if _windup > 0.0:
		_aim = global_position.direction_to(player.global_position)
		_windup_duration = _windup
		animated_sprite.flip_h = _aim.x < 0.0
		animated_sprite.pause()

## 蓄力固定位置；术士有视野时保持距离，无视野继续寻路。
func _compute_move_direction(delta: float, target_pos: Vector2) -> Vector2:
	if _windup > 0.0:
		return Vector2.ZERO
	var player: Player = _find_player()
	if role == Role.HOUND and nav_mode == NavMode.CHASE_PLAYER and player != null and player.current_hp > 0:
		var bite_point: Vector2 = _bite_point(player)
		var gap: float = global_position.distance_to(bite_point)
		if gap < 18.0 and (nav_mode == NavMode.CHASE_PLAYER or gap < 10.0) and _has_sight(player.global_position):
			# 保留追击速度，但身体停在咬击距离；被玩家穿过时退到外侧。
			var toward: Vector2 = global_position.direction_to(bite_point)
			if toward == Vector2.ZERO:
				toward = Vector2.RIGHT
			var correction: float = clampf((gap - 12.0) / maxf(_get_speed() * delta, 0.001), -1.0, 1.0)
			return toward * correction
	if role == Role.CASTER and nav_mode == NavMode.CHASE_PLAYER and player != null:
		if global_position.distance_to(player.global_position) < 105.0 and _has_sight(player.global_position):
			return Vector2.ZERO
	return super._compute_move_direction(delta, target_pos)

## 玩家碰撞体在脚下，站距按它计算，四个方向贴身都能真正咬到。
func _bite_point(player: Player) -> Vector2:
	var body: Node2D = player.get_node_or_null("CollisionShape2D") as Node2D
	return body.global_position if body != null else player.global_position

## 入区回调只触发一次；站着不动的玩家按固定间隔继续挨咬。
func _bite_overlapping_player() -> void:
	if _cooldown > 0.0:
		return
	for body: Node2D in touch_damage_area.get_overlapping_bodies():
		if body is Player and (body as Player).current_hp > 0:
			_on_touch_body_entered(body)
			return

## 咬击两排齿尖合拢，持刀单位才显示挥刀。
func _contact_weapon() -> int:
	if role == Role.HOUND:
		return COMBAT_FEEDBACK.Weapon.BITE
	return COMBAT_FEEDBACK.Weapon.STANDARD if role in [Role.SOLDIER, Role.SCAVENGER] else super._contact_weapon()

## 猎狗每次咬击都重置间隔，入区与持续咬击不在同一时刻叠加。
func _on_touch_body_entered(body: Node2D) -> void:
	super._on_touch_body_entered(body)
	if role == Role.HOUND and body is Player:
		_cooldown = HOUND_BITE_INTERVAL

## 仅检测 World 层，士兵和友方身体不会阻止施法。
func _has_sight(target: Vector2) -> bool:
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, target, 1)
	return get_world_2d().direct_space_state.intersect_ray(query).is_empty()

## 暴徒原地圆形重击，预警期间玩家可以离开。精英倍率直接落到重击伤害上。
func _begin_smash() -> void:
	_windup = 0.85
	_cooldown = 3.4
	var marker: Floor2Telegraph = Floor2Telegraph.new()
	marker.source = self
	marker.duration = _windup
	marker.blast_radius = 24.0
	marker.damage = resolve_outgoing_damage(2.0 if is_elite else 1.5)
	add_child(marker)
	marker.top_level = true
	marker.global_position = global_position
	_hazards.append(marker)

## 固定蓄力开始的瞄准方向，三发慢速可躲扇形法术。精英术士弹丸伤害更高。
func _fire_spell() -> void:
	_show_release(_aim, false, Vector2.INF, 0.0, COMBAT_FEEDBACK.Weapon.CASTER)
	var spell_damage: float = (1.0 if is_elite else 0.5) + (1.0 if _prey_enraged and _prey_suppressed <= 0.0 else 0.0)
	for angle: float in [-12.0, 0.0, 12.0]:
		var bullet: RangedBullet = PROJECTILE.instantiate() as RangedBullet
		bullet.hostile_source_ref = weakref(self)
		if bullet == null:
			continue
		bullet.speed = 80.0
		bullet.max_lifetime = 2.6
		bullet.damage_kind = &"spell"
		bullet.setup(_aim.rotated(deg_to_rad(angle)), spell_damage)
		bullet.configure_pixel_visual(Color(0.7, 0.25, 1.0))
		add_child(bullet)
		bullet.top_level = true
		bullet.global_position = global_position
		_hazards.append(bullet)
	_play_sfx(AudioManager.SFX_SHOOT, -12.0)

## 死亡取消预警和飞行法术；掉落由 EnemyConfig 概率及道具池控制。
func _die() -> void:
	for hazard: Node2D in _hazards:
		if is_instance_valid(hazard):
			if hazard is RangedBullet:
				hazard.set("_has_hit", true)
				hazard.set("damage", 0)
			hazard.queue_free()
	_hazards.clear()
	animated_sprite.self_modulate = Color.WHITE
	super._die()


## 截击：只有术士的施法蓄力是"尚未释放"的普通攻击准备；取消后不发弹，沿用起手时已设定的冷却。
## 暴徒重击的地面预警在起手时就已落地生效，猎狗/士兵/拾荒者只有接触伤害，均不适用。
func try_interrupt_basic_attack() -> bool:
	if is_dead or role != Role.CASTER or _windup <= 0.0:
		return false
	_windup = 0.0
	animated_sprite.self_modulate = Color.WHITE
	return true

## 蓄力施法或重击预警期间保持原目标。
func _target_action_locked() -> bool:
	return _windup > 0.0 or super._target_action_locked()
