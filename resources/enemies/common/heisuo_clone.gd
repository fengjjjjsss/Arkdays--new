## ===== 黑蓑一次性四向突刺幻影 =====
extends Node2D
var hold: bool = false ## 真假虚实由本体统一放行。
var damage_override: float = -1.0
var wait_left: float = 0.0
var boss: Enemy = null
var finished: bool = false
var _direction: Vector2 = Vector2.ZERO
var _dash_fx_left: float = 0.0 ## 与本体共用方向刀光，有限视觉间隔。
var _remaining: float = 0.0
var _age: float = 0.0
var _hits: Dictionary = {}
var _sprite: AnimatedSprite2D = null
var _fade_age: float = 0.0 ## 冲刺完成后的消散计时。
var _suffix: String = "front" ## 消散沿用冲刺方向。

## 幻影无实体碰撞和血量，只复用原图动画及Boss扫掠规则。
func setup(owner_boss: Enemy, origin: Vector2, center: Vector2, direction: Vector2) -> void:
	boss = owner_boss
	global_position = origin
	_direction = direction
	_remaining = origin.distance_to(center)
	_sprite = AnimatedSprite2D.new()
	_sprite.sprite_frames = boss.animated_sprite.sprite_frames
	_sprite.scale = boss.animated_sprite.scale
	_sprite.position = boss.animated_sprite.position
	_sprite.modulate = Color(0.65, 0.75, 0.85, 0.6)
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_suffix = "side" if absf(direction.x) > absf(direction.y) else "back" if direction.y < 0.0 else "front"
	_sprite.flip_h = _suffix == "side" and direction.x < 0.0
	add_child(_sprite)
	var duration: float = maxf(0.05, _remaining / float(boss.get("thrust_speed")))
	_sprite.play(StringName("thrust_" + _suffix), 0.8 / duration)

## 实际路线扫掠每个队员一次，完整动画完成后释放。
func _physics_process(delta: float) -> void:
	if not is_instance_valid(boss) or boss.is_dead:
		finished = true
		queue_free()
		return
	if finished:
		_fade_age += delta
		if _fade_age >= 0.8:
			queue_free()
		return
	if hold or wait_left > 0.0:
		_sprite.pause()
		wait_left = maxf(0.0, wait_left - delta)
		return
	if not _sprite.is_playing():
		_sprite.play()
	_age += delta
	if boss.is_attack_suppressed():
		finished = true
		queue_free()
		return
	if _remaining > 0.0:
		var previous: Vector2 = global_position
		var step: float = minf(_remaining, float(boss.get("thrust_speed")) * delta)
		var clear: float = float(boss.call("_clear_distance", previous, _direction, step))
		global_position += _direction * clear
		_remaining = maxf(0.0, _remaining - clear)
		boss.call("_sweep_targets", previous, global_position, float(boss.get("thrust_width")), damage_override if damage_override >= 0.0 else float(boss.get("thrust_damage")), _hits)
		_dash_fx_left -= delta
		if clear > 0.1 and _dash_fx_left <= 0.0:
			var trail: Node2D = preload("res://scene/chapter4/chapter4_slash_fx.gd").spawn_thrust(boss, _direction, minf(64.0, _remaining + clear))
			if trail != null:
				trail.global_position = global_position
			_dash_fx_left = 0.08
		if clear < step:
			_remaining = 0.0
	if _remaining <= 0.0:
		finished = true
		_fade_age = 0.0
		_sprite.play(StringName("down_" + _suffix))

## 与本体共享命中集合，中心交叉也只结算一次。
func mirror(shared_hits: Dictionary) -> void:
	hold = true
	_hits = shared_hits
	_sprite.modulate = Color.WHITE
	_sprite.frame = 1
	_sprite.pause()
