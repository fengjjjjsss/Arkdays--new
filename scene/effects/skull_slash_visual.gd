## ===== 碎骨刺刀黑色刀光：独立复用Boss像素月牙 =====
extends "res://scene/actors/skullshatterer_visual.gd"

## 刀光不用身体、武器或火焰，不运行Boss的Sprite显示管理。
func _ready() -> void:
	set_process(false)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_index = 7

## progress负数隐藏；半径与真实近战范围一致，不跟身体尺寸缩放。
func set_slash(progress: float, direction: Vector2, radius: float) -> void:
	slash_trail_points.clear()
	slash_trail_rim.clear()
	visible = progress >= 0.0
	if not visible:
		queue_redraw()
		return
	action_name = "slash"
	action_progress = clampf(progress, 0.0, 1.0)
	aim_direction = direction.normalized() if direction.length_squared() > 0.001 else Vector2.RIGHT
	body_facing = -1.0 if aim_direction.x < -0.05 else 1.0
	locomotion_facing = &"left" if body_facing < 0.0 else &"right"
	slash_trail_radius = maxf(radius, 1.0)
	crouch_amount = 0.35 * (1.0 - action_progress)
	var sweep: float = 1.0 - pow(1.0 - action_progress, 2.0)
	weapon_angle = aim_direction.angle() + body_facing * lerpf(-1.15, 1.35, sweep)
	_build_slash_trail()
	queue_redraw()

## 即使误启用process也不接管共用BodySprite的可见性。
func _process(_delta: float) -> void:
	pass

## 仅复用黑色填充、紫色像素边缘和刀尖残影，身体和炮管由Actor层绘制。
func _draw() -> void:
	if visible:
		_draw_slash_trail()
