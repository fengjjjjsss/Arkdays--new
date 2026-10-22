## ===== 庞贝深红像素火焰：交替熄灭、底部复燃的火舌与闪现燃尽 =====
extends Node2D

## 燃尽模式固定在闪现原地，持续模式跟随 Boss。
var burning_out: bool = false
## 独立视觉时钟，不影响技能伤害和冷却。
var flame_clock: float = 0.0
## 燃尽总时长（秒）。
const BURNOUT_DURATION: float = 0.65
## 不对称的附着点与火舌高度，避免环形蜡烛状排列。
const ROOTS: Array[Vector2] = [Vector2(-12, 8), Vector2(-7, 11), Vector2(1, 13), Vector2(7, 9), Vector2(13, 5)]
const HEIGHTS: Array[float] = [18.0, 24.0, 14.0, 20.0, 17.0]
const WIDTHS: Array[float] = [4.5, 4.0, 2.8, 4.5, 3.5]
## 每束0.9秒一轮；错相点燃，最后约0.2秒完全熄灭。
const FLAME_CYCLE: float = 0.9
const IGNITION_OFFSETS: Array[float] = [0.0, 0.44, 0.78, 0.22, 0.63]

## 深红火焰覆盖身体边缘，像素取整保持原游戏风格。
func _ready() -> void:
	z_index = 2
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_to_group("pompeii_embers" if burning_out else "pompeii_flame")

## 各束交替生长、熄灭和复燃；闪现燃尽只衰减，不重新点燃。
func _process(delta: float) -> void:
	flame_clock += delta
	if burning_out and flame_clock >= BURNOUT_DURATION:
		queue_free()
		return
	queue_redraw()

## 每束从底部生长，燃烧后收缩熄灭，再留出清晰的空白间隔。
func _tongue_envelope(index: int, time: float) -> Vector2:
	if burning_out:
		var remaining: float = clampf(1.0 - (time + float(index) * 0.025) / 0.58, 0.0, 1.0)
		return Vector2(pow(remaining, 1.3), remaining)
	var age: float = fposmod(time / FLAME_CYCLE + IGNITION_OFFSETS[index], 1.0)
	if age < 0.38:
		var growth: float = age / 0.38
		return Vector2(growth, minf(growth * 3.0, 1.0))
	if age < 0.78:
		var fade: float = (age - 0.38) / 0.4
		return Vector2(pow(1.0 - fade, 0.7), 1.0 - fade)
	return Vector2.ZERO

## 火舌固定根部，逐行向上点燃，轮廓收尖；只在顶部轻微偏折。
func _draw() -> void:
	var time: float = floorf(flame_clock * 18.0) / 18.0
	var progress: float = clampf(flame_clock / BURNOUT_DURATION, 0.0, 1.0) if burning_out else 0.0
	for index: int in range(ROOTS.size()):
		var envelope: Vector2 = _tongue_envelope(index, time)
		var height: int = int(HEIGHTS[index] * envelope.x)
		var opacity: float = envelope.y
		var foot: Vector2 = ROOTS[index]
		if burning_out:
			foot.y = 12.0
		var lean: float = -1.5 if index % 2 == 0 else 1.5
		for row: int in range(height):
			var rise: float = float(row) / float(height)
			var taper: float = pow(1.0 - rise, 0.65)
			var center: float = roundf(foot.x + lean * rise * rise)
			var half_width: float = WIDTHS[index] * taper * minf(envelope.x * 2.0, 1.0)
			var left: float = floorf(center - half_width)
			var width: float = maxf(1.0, ceilf(half_width * 2.0))
			draw_rect(Rect2(left, foot.y - float(row), width, 1.0), Color("641322", opacity * 0.8))
			if width >= 3.0 and rise < 0.88:
				draw_rect(Rect2(left + 1.0, foot.y - float(row), width - 2.0, 1.0), Color("b32332", opacity * 0.95))
			if width >= 5.0 and rise < 0.5:
				draw_rect(Rect2(center - 1.0, foot.y - float(row), 2.0, 1.0), Color("e14a3b", opacity * 0.8))
		_draw_sparks(index, time, (1.0 - progress) if burning_out else 1.0)
	if burning_out:
		_draw_ash(progress)

## 火星从不同高度错时脱离火舌，向上漂移并逐渐消失。
func _draw_sparks(index: int, time: float, opacity: float) -> void:
	var seed: float = float(index) * 0.193
	var age: float = fposmod(time * (0.8 + float(index) * 0.07) + seed, 1.0)
	var origin: Vector2 = ROOTS[index]
	var drift: float = sin(float(index) * 2.1 + age * 4.0) * (2.0 + age * 5.0)
	var point: Vector2 = Vector2(roundf(origin.x + drift), roundf(origin.y - 8.0 - age * 28.0))
	var alpha: float = (1.0 - age) * opacity
	if age > 0.25:
		draw_rect(Rect2(point, Vector2.ONE), Color("d94435", alpha))

## 燃尽后少量烟灰上浮，地面不形成封闭光环。
func _draw_ash(progress: float) -> void:
	for index: int in range(4):
		var age: float = clampf(progress - float(index) * 0.08, 0.0, 1.0)
		var point: Vector2 = Vector2(roundf(-9.0 + float(index) * 6.0 + sin(age * 7.0 + float(index)) * 3.0), roundf(3.0 - age * 27.0))
		var color: Color = Color("3a2930", sin(age * PI) * (1.0 - progress) * 0.65)
		draw_rect(Rect2(point, Vector2(2, 2)), color)