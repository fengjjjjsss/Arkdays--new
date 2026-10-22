## ===== P4插曲目标的轻量像素标记：运输货箱与撤离方向、精英/威龙下指箭头、急射琥珀点 =====
## 只画几个像素，不遮Boss与敌弹预警；挂在目标演员下，随其移动与释放。
extends Node2D

var kind: String = "elite" ## transport / elite / burst。
var evac: Vector2 = Vector2(INF, INF) ## 运输撤离点（全局坐标），只用于画方向箭头。
var height: float = -24.0 ## 目标头顶偏移，载具与飞机更高。

## 置于角色之上并保持像素采样。
func _ready() -> void:
	z_index = 8
	position = Vector2(0.0, height)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

## 运输方向箭头随目标移动重绘。
func _process(_delta: float) -> void:
	if kind == "transport":
		queue_redraw()

## 货箱 7×5 + 撤离方向三角；精英为红色下指箭头；急射为琥珀菱形。
func _draw() -> void:
	if kind == "transport":
		draw_rect(Rect2(Vector2(-4, -5), Vector2(8, 6)), Color(0.18, 0.1, 0.04, 1.0))
		draw_rect(Rect2(Vector2(-3, -4), Vector2(6, 4)), Color(0.69, 0.48, 0.24, 1.0))
		draw_rect(Rect2(Vector2(-3, -3), Vector2(6, 1)), Color(0.89, 0.76, 0.48, 1.0))
		if evac.is_finite():
			var direction: Vector2 = global_position.direction_to(evac)
			if direction.length_squared() > 0.01:
				var tip: Vector2 = direction * 11.0 + Vector2(0, -2)
				var side: Vector2 = direction.orthogonal() * 2.5
				draw_colored_polygon(PackedVector2Array([tip, tip - direction * 4.0 + side, tip - direction * 4.0 - side]), Color(0.95, 0.82, 0.4, 0.95))
	elif kind == "burst":
		draw_colored_polygon(PackedVector2Array([Vector2(0, -5), Vector2(2.5, -2.5), Vector2(0, 0), Vector2(-2.5, -2.5)]), Color(1.0, 0.72, 0.25, 1.0))
	else:
		draw_colored_polygon(PackedVector2Array([Vector2(-3.5, -5), Vector2(3.5, -5), Vector2(0, 0)]), Color(0.2, 0.02, 0.02, 1.0))
		draw_colored_polygon(PackedVector2Array([Vector2(-2.5, -4.5), Vector2(2.5, -4.5), Vector2(0, -1)]), Color(1.0, 0.25, 0.2, 1.0))
