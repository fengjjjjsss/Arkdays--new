## ===== 碎骨刺刀黑色刀光：独立复用Boss像素月牙 =====
extends "res://scene/actors/skullshatterer_visual.gd"

var weapon_visual: Node2D = null ## 使用队员本帧握点、枪身比例与动作角。

## 刀光不用身体、武器或火焰，不运行Boss的Sprite显示管理。
func _ready() -> void:
	set_process(false)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_as_relative = false
	z_index = PixelFxLayer.STRIKE_Z

## progress负数隐藏；半径与真实近战范围一致，不跟身体尺寸缩放。
func set_slash(progress: float, direction: Vector2, radius: float) -> void:
	visible = progress >= 0.0
	if not visible:
		queue_redraw()
		return
	action_name = "slash"
	action_progress = clampf(progress, 0.0, 1.0)
	aim_direction = direction.normalized() if direction.length_squared() > 0.001 else Vector2.RIGHT
	body_facing = -1.0 if aim_direction.x < -0.05 or (absf(aim_direction.x) <= 0.05 and aim_direction.y < 0.0) else 1.0
	slash_trail_radius = maxf(radius, 1.0)
	if is_instance_valid(weapon_visual):
		weapon_angle = float(weapon_visual.get("weapon_angle"))
	_build_slash_trail()
	queue_redraw()

## 外观与刀光节点独立，先换算到同一空间再画刀尖。
func bayonet_tip() -> Vector2:
	if not is_instance_valid(weapon_visual):
		return super.bayonet_tip()
	return to_local(weapon_visual.to_global(weapon_visual.call("bayonet_tip")))

## 即使误启用process也不接管共用BodySprite的可见性。
func _process(_delta: float) -> void:
	pass

## 仅复用黑色填充、紫色像素边缘和刀尖残影，身体和炮管由Actor层绘制。
func _draw() -> void:
	if visible:
		_draw_slash_trail()
