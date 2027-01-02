## ===== 队内碎骨：按原队伍体型显示，待机时脚底固定并轻微呼吸 =====
extends "res://scene/actors/skullshatterer_visual.gd"

const ACTOR_BODY_SCALE: float = 0.9
var breath_scale: float = 1.0
var melee_time: float = -1.0 ## 地面刺刀计时与独立刀光共用角色攻击时钟。
var _idle_motion_clock: float = 0.0

## 队内碎骨与Boss共享贴图，保留队伍的身体和武器比例。
func configure(sprite: AnimatedSprite2D) -> void:
	super.configure(sprite)
	sprite.scale *= ACTOR_BODY_SCALE
	_align_body_sprite()
	weapon_scale_factor = 0.85
	_update_pose()

## 待机呼吸每秒一次，纵向幅度为百分之一点五。
func _process(delta: float) -> void:
	super._process(delta)
	var idle: bool = not locomotion_moving and action_name == "idle" and melee_time < 0.0
	_idle_motion_clock = fmod(_idle_motion_clock + delta, 1.0) if idle else 0.0
	breath_scale = 1.0 + sin(_idle_motion_clock * TAU) * 0.015 if idle else 1.0
	_update_pose()
	queue_redraw()

## 朝天炮先垂直发射，再绕握点落回平持；普攻后半段也平滑收炮。
func _update_pose() -> void:
	super._update_pose()
	if action_name == "idle" and melee_time >= 0.0:
		_swing_bayonet()
		return
	if action_name != "grenade_fire" and action_name != "shoot":
		return
	var recover_at: float = 0.34 if action_name == "grenade_fire" else 0.55
	var recovery: float = smoothstep(recover_at, 1.0, action_progress)
	if recovery <= 0.0:
		return
	var rest_angle: float = _carry_angle()
	if action_name == "shoot" and absf(aim_direction.x) > 0.05:
		rest_angle = PI if aim_direction.x < 0.0 else 0.0
	weapon_angle = lerp_angle(weapon_angle, rest_angle, recovery)
	weapon_muzzle_point = _launcher_point(LAUNCHER_MUZZLE)


## 挥刀收势前使用空手底图与独立炮身，连射或抬炮时优先瞄准。
func _uses_carry_frame() -> bool:
	return melee_time < 0.0 and super._uses_carry_frame()

## 0.12 秒蓄势，0.20 秒刺刀经过目标，0.42 秒收回。伤害和刀光由角色处理。
func _swing_bayonet() -> void:
	var windup: float = smoothstep(0.0, 0.12, melee_time)
	var sweep: float = smoothstep(0.12, 0.28, melee_time)
	var recovery: float = smoothstep(0.28, 0.42, melee_time)
	var turn: float = -1.0 if locomotion_facing in [&"left", &"up"] else 1.0
	var angle: float = lerp_angle(_carry_angle(), aim_direction.angle(), windup)
	weapon_angle = lerp_angle(angle + turn * (sweep * 1.7 - windup * 0.85), _carry_angle(), recovery)
	var drive: float = smoothstep(0.12, 0.20, melee_time) * (1.0 - recovery)
	body_lean = turn * (drive * 0.16 - windup * (1.0 - sweep) * 0.05)
	crouch_amount = 0.45 * windup * (1.0 - recovery)
	weapon_muzzle_point = _launcher_point(LAUNCHER_MUZZLE)

## 五点钟和侧身的平持、射击与抬炮共用托炮点。
func _holds_stock() -> bool:
	return locomotion_facing != &"up" and (action_name in ["idle", "shoot"] or _uses_grenade_stock())

## 围绕脚底伸缩，炮的握点跟随身体变换。
func _body_transform_scale() -> Vector2:
	return super._body_transform_scale() * Vector2(1.0, breath_scale)

## 黑焰环按队内碎骨的体型缩放。
func _draw_aura(front: bool) -> void:
	draw_set_transform(Vector2(0.0, 12.0 * (1.0 - ACTOR_BODY_SCALE)), 0.0, Vector2.ONE * ACTOR_BODY_SCALE)
	_draw_flames(front)
	draw_set_transform(Vector2.ZERO)
