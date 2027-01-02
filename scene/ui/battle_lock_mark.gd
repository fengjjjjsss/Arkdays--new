## ===== 被点名队员的头像准星，跟随预警实体生命周期 =====
extends Control

var member_id: int = 0 ## 常驻头像对应的队员。
var phase: float = 0.0 ## 仅在点名期间收拢。
var marked: bool = false

## 标记只提供显示，不拦截鼠标。
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

## 多名施法者可以标记同一队员，最后一个结束才撤标。
func _process(delta: float) -> void:
	var active: bool = false
	for source: Node in get_tree().get_nodes_in_group(&"battle_warning"):
		if not source.is_queued_for_deletion() and source.get_meta(&"battle_mark_id", 0) == member_id:
			active = true
			break
	if marked or active:
		phase = phase + delta if active else 0.0
		marked = active
		queue_redraw()

## 描边四角和顶部三角与倒地遮罩区分。
func _draw() -> void:
	if not marked:
		return
	var pad: float = 2.0 + roundf(1.0 + sin(phase * 15.0))
	for corner: Vector2 in [Vector2.ONE, Vector2(-1, 1), -Vector2.ONE, Vector2(1, -1)]:
		var p: Vector2 = size * 0.5 + corner * (size * 0.5 - Vector2.ONE * pad)
		var points: PackedVector2Array = PackedVector2Array([p - Vector2(corner.x * 7.0, 0), p, p - Vector2(0, corner.y * 7.0)])
		draw_polyline(points, Color("36131d"), 4)
		draw_polyline(points, Color("ffba54"), 2)
	draw_colored_polygon(PackedVector2Array([Vector2(size.x/2-5, 0),Vector2(size.x/2+5, 0),Vector2(size.x/2, 7)]), Color("ff553b"))
