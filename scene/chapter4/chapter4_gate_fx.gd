## ===== Boss门控标记：蓝白夺门与绿白护盾封锁 =====
extends Node2D
const WARNING: Color = Color(0.60, 0.87, 1.0, 0.94) ## 蓝白夺门读条。
const LOCKED: Color = Color(0.58, 1.0, 0.73, 0.91) ## 绿白锁门。
var _columns: int = 3 ## 门叶宽度，每叶16px。
var _warnings: Array[Dictionary] = [] ## 只接收门状态的视觉副本。
var _locks: Array[Dictionary] = [] ## 多来源独立保存。
var _pulse: float = 0.0 ## 暂停冻结呼吸时钟。

## 绘制在门精灵上面，环与图标避开门上方现有文字。
func _ready() -> void:
	z_index = 6
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	visible = false
	set_process(false)

## 状态立即同步；计时只由既有门逻辑推进，视觉不改占领判定。
func set_gate_state(columns: int, warnings: Array[Dictionary], locks: Array[Dictionary]) -> void:
	_columns = columns
	_warnings = warnings
	_locks = locks
	visible = not _warnings.is_empty() or not _locks.is_empty()
	set_process(visible)
	queue_redraw()

## 仅动画颜色呼吸，持续时间完全读取既有技能状态。
func _process(delta: float) -> void:
	_pulse += delta
	queue_redraw()

## 返回门组的包围标记范围；三叶48px、八叶128px共用一套坐标。
func bracket_rect() -> Rect2:
	var width: float = float(_columns) * 16.0
	return Rect2(-width * 0.5 - 3.0, -21.0, width + 6.0, 28.0)

## 蓝白夺门弧放右侧；护盾覆盖门叶且不显示封锁倒计时。
func _draw() -> void:
	if not _warnings.is_empty():
		_draw_warning()
	if not _locks.is_empty():
		_draw_lock()

## 右侧倒计时不覆盖标签，也不越过北墙门的画布上边界。
func warning_timer_center() -> Vector2:
	return Vector2(bracket_rect().end.x + 12.0, -8.0)

## 角括不覆盖标签；每秒一段的弧明确表现三秒或两秒夺门。
func _draw_warning() -> void:
	var color: Color = WARNING
	color.a *= 0.75 + 0.25 * (0.5 + 0.5 * sin(_pulse * 9.0))
	var rect: Rect2 = bracket_rect()
	for horizontal: float in [-1.0, 1.0]:
		for vertical: float in [-1.0, 1.0]:
			var corner: Vector2 = Vector2(rect.position.x if horizontal < 0.0 else rect.end.x, rect.position.y if vertical < 0.0 else rect.end.y)
			draw_polyline(PackedVector2Array([corner + Vector2(-horizontal * 7.0, 0.0), corner, corner + Vector2(0.0, -vertical * 6.0)]), color, 2.0, false)
	for index: int in range(_warnings.size()):
		var entry: Dictionary = _warnings[index]
		var total: float = maxf(float(entry["duration"]), 0.01)
		var ratio: float = clampf(float(entry["left"]) / total, 0.0, 1.0)
		var radius: float = maxf(4.0, 9.0 - float(index) * 2.0)
		_draw_segmented_timer(warning_timer_center(), radius, ratio, clampi(ceili(total), 1, 12), color)
	var center: Vector2 = warning_timer_center()
	var pointer: PackedVector2Array = PackedVector2Array([center + Vector2(-3.0, -2.0), center + Vector2(0.0, 1.0), center + Vector2(3.0, -2.0)])
	draw_polyline(pointer, color.lerp(Color.WHITE, 0.45), 1.0, false)

## 每段背景很暗，剩余时间按角度擦除，暂停时不自行减少。
func _draw_segmented_timer(center: Vector2, radius: float, ratio: float, segments: int, color: Color) -> void:
	var arc: float = TAU / float(segments)
	for segment: int in range(segments):
		var begin: float = -PI * 0.5 + float(segment) * arc + 0.10
		var end: float = begin + arc - 0.20
		var background: Color = color
		background.a *= 0.18
		draw_arc(center, radius, begin, end, 8, background, 1.0, false)
		var fraction: float = clampf(ratio * float(segments) - float(segment), 0.0, 1.0)
		if fraction > 0.001:
			draw_arc(center, radius, begin, lerpf(begin, end, fraction), 8, color, 2.0, false)

## 绿白护盾包住门叶；边缘呼吸只表示封锁生效，不映射剩余时间。
func _draw_lock() -> void:
	var color: Color = LOCKED
	color.a *= 0.80 + 0.20 * (0.5 + 0.5 * sin(_pulse * 5.0))
	var half: float = float(_columns) * 8.0 + 2.0
	var outline: PackedVector2Array = PackedVector2Array([
		Vector2(-half, -23.0), Vector2(half, -23.0), Vector2(half, -5.0),
		Vector2(half * 0.55, 3.0), Vector2(0.0, 8.0), Vector2(-half * 0.55, 3.0),
		Vector2(-half, -5.0)])
	var fill: Color = color
	fill.a *= 0.14
	draw_colored_polygon(outline, fill)
	var closed: PackedVector2Array = outline.duplicate()
	closed.append(outline[0])
	draw_polyline(closed, color, 2.0, false)
	var crest: PackedVector2Array = PackedVector2Array([
		Vector2(-6.0, -16.0), Vector2(6.0, -16.0), Vector2(6.0, -8.0),
		Vector2(0.0, -3.0), Vector2(-6.0, -8.0), Vector2(-6.0, -16.0)])
	var bright: Color = color.lerp(Color.WHITE, 0.40)
	draw_polyline(crest, bright, 1.0, false)
	draw_line(Vector2(0.0, -13.0), Vector2(0.0, -7.0), bright, 1.0, false)
