## ===== 开始界面碎骨：从站立参考图取高分辨率正面全身 =====
extends "res://scene/actors/skull_actor_visual.gd"

const STANDING: Texture2D = preload("res://resources/texture/squad/skull_standing.png")

## 封面站姿以脚底对齐队友。
func _draw() -> void:
	if not is_instance_valid(body_sprite):
		return
	var size: Vector2 = STANDING.get_size() * (body_world_height() / STANDING.get_height())
	size.y *= breath_scale
	var origin: Vector2 = _body_origin() - Vector2(size.x * 0.5, size.y)
	draw_texture_rect(STANDING, Rect2(origin, size), false)
