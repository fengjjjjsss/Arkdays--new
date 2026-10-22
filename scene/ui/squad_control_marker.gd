extends Node2D

## ===== 绘在队员之前的扁平脚下标记，独立于上层救援条 =====
var squad_manager: Node = null
const HALF_SIZE: Vector2 = Vector2(5.5, 2.25)

## 切换主控与移动都刷新世界位置。
func _process(_delta: float) -> void:
	queue_redraw()

## 小椭圆位于脚底，仍用蓝色识别主控。
func _draw() -> void:
	if squad_manager == null:
		return
	var members: Array = squad_manager.get("members")
	if members.is_empty():
		return
	var index: int = int(squad_manager.get("controlled_index"))
	var member: Node2D = members[index] as Node2D
	if not is_instance_valid(member) or bool(member.get("is_downed")):
		return
	var center: Vector2 = to_local(member.global_position + Vector2(0, 9))
	var points: PackedVector2Array = PackedVector2Array()
	for step: int in range(25):
		points.append(center + Vector2.from_angle(TAU * float(step) / 24.0) * HALF_SIZE)
	draw_polyline(points, Color(0.3, 0.9, 1.0, 0.85), 1.0, false)
