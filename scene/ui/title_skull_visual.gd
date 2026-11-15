## ===== 开始界面碎骨：复用游戏内正面待机、呼吸与持炮 =====
extends "res://scene/actors/skull_actor_visual.gd"

## 封面视觉与队友处于同一绘制层，避免遮盖菜单。
func configure(sprite: AnimatedSprite2D) -> void:
	super.configure(sprite)
	z_index = 0
