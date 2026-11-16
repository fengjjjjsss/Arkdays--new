## ===== 队内碎骨：按原队伍体型显示，待机时脚底固定并轻微呼吸 =====
extends "res://scene/actors/skullshatterer_visual.gd"

const ACTOR_BODY_SCALE: float = 0.9
var breath_scale: float = 1.0
var melee_active: bool = false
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
	var idle: bool = not locomotion_moving and action_name == "idle" and not melee_active
	_idle_motion_clock = fmod(_idle_motion_clock + delta, 1.0) if idle else 0.0
	breath_scale = 1.0 + sin(_idle_motion_clock * TAU) * 0.015 if idle else 1.0
	_update_pose()
	queue_redraw()

## 正面和侧向使用同一套身体帧，平持、射击与抬炮都沿用同一个托炮点。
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
