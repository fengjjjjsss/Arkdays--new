extends Node2D

## ===== 绘在队员之前的扁平脚下标记，独立于上层救援条 =====
var squad_manager: Node = null
var _last_index: int = -1
var _switch_left: float = 0.0
const SWITCH_TIME: float = 0.22
const FACING: Dictionary = {&"right": Vector2.RIGHT, &"left": Vector2.LEFT, &"up": Vector2.UP, &"down": Vector2.DOWN}

## 切人时两段弧线收拢到新主控脚下。
func _process(delta: float) -> void:
	if not is_instance_valid(squad_manager):
		return
	var index: int = int(squad_manager.get("controlled_index"))
	_switch_left = SWITCH_TIME if index != _last_index else maxf(0.0, _switch_left - delta)
	_last_index = index
	queue_redraw()

## 中空脚环在朝向处留缺口，短箭尖跟随角色正在显示的动画。
func _draw() -> void:
	if not is_instance_valid(squad_manager):
		return
	var members: Array = squad_manager.get("members")
	if _last_index < 0 or _last_index >= members.size():
		return
	var member: Node2D = members[_last_index] as Node2D
	if not is_instance_valid(member) or bool(member.get("is_downed")):
		return
	var center: Vector2 = to_local(member.global_position + Vector2(0, 9)).round()
	var direction: Vector2 = FACING.get(member.get("visual_facing"), Vector2.RIGHT)
	var pulse: float = _switch_left / SWITCH_TIME
	var radius: Vector2 = Vector2(6.0, 2.5) * (1.0 + pulse * pulse * 0.65)
	var ink: Color = Color("#102637cb")
	var tint: Color = Color("#60dcff").lerp(Color.WHITE, pulse)
	for side: float in [-1.0, 1.0]:
		var arc: PackedVector2Array = PackedVector2Array()
		for step: int in range(10):
			arc.append(center + Vector2.from_angle(direction.angle() + side * (0.62 + 0.23 * step)) * radius)
		draw_polyline(arc, ink, 1.8)
		draw_polyline(arc, tint, 0.8)
	var at: Vector2 = center + direction * radius
	var normal: Vector2 = direction.orthogonal() * 1.6
	draw_colored_polygon(PackedVector2Array([at + direction * 2.5, at + normal, at - normal]), tint)
