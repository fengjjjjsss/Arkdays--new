## ===== 开始界面碎骨：正面站立、空手 =====
## 复用可玩碎骨的正面身体、短袖与黑兜帽像素，不绘制炮管/刺刀、火焰与炮口闪光。
## 只用于开始界面，不参与战斗。
extends "res://scene/actors/skull_actor_visual.gd"


## 只画身体：正面朝向由开始界面 set_locomotion(&"down") 决定，武器层整体省略。
func _draw() -> void:
	if not is_instance_valid(body_sprite) or body_sprite.sprite_frames == null:
		return
	_draw_body()
	draw_set_transform(Vector2.ZERO)
