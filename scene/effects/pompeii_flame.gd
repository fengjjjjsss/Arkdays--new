## ===== 庞贝橘黄弧形火焰：持续复燃与瞬移燃尽 =====
extends Node2D

## 燃尽模式固定在闪现原地，持续模式跟随 Boss。
var burning_out: bool = false
## 独立视觉时钟，不影响技能伤害和冷却。
var flame_clock: float = 0.0
## 燃尽总时长（秒）。
const BURNOUT_DURATION: float = 0.65
## 十束火苗沿壳底错落排布，左右两侧的尖端都弯向中心。
const ROOTS: Array[Vector2] = [
	Vector2(-17, 5), Vector2(-14, 8), Vector2(-10, 10), Vector2(-7, 12), Vector2(-3, 13),
	Vector2(2, 13), Vector2(6, 12), Vector2(10, 10), Vector2(14, 8), Vector2(17, 5),
]
const SWEEPS: Array[float] = [10.0, 7.0, 7.0, 4.0, 2.0, -1.5, -4.0, -7.0, -8.0, -10.0]
const HEIGHTS: Array[float] = [24.0, 19.0, 25.0, 20.0, 16.0, 19.0, 17.0, 24.0, 20.0, 25.0]
const WIDTHS: Array[float] = [2.7, 2.3, 3.0, 2.4, 2.0, 2.2, 2.4, 2.7, 2.2, 2.8]
## 瞬移只在原地留下四束较短的余焰。
const EMBER_INDICES: Array[int] = [1, 3, 6, 8]
const FLAME_CORE: Color = Color("fff36b")
const FLAME_TIP: Color = Color("ff6e0a")
const FLAME_ROOT: Color = Color("ffba37")
## 每束0.9秒一轮；错相点燃，最后约0.2秒完全熄灭。
const FLAME_CYCLE: float = 0.9
const IGNITION_OFFSETS: Array[float] = [0.0, 0.52, 0.21, 0.72, 0.39, 0.85, 0.09, 0.60, 0.30, 0.46]

## 将火焰绘制在壳体前方，保留硬边像素轮廓。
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
		var remaining: float = clampf(1.0 - (time + float(index) * 0.012) / 0.58, 0.0, 1.0)
		return Vector2(pow(remaining, 1.3), remaining)
	var age: float = fposmod(time / FLAME_CYCLE + IGNITION_OFFSETS[index], 1.0)
	if age < 0.38:
		var growth: float = age / 0.38
		return Vector2(growth, minf(growth * 3.0, 1.0))
	if age < 0.78:
		var fade: float = (age - 0.38) / 0.4
		return Vector2(pow(1.0 - fade, 0.7), 1.0 - fade)
	return Vector2.ZERO

## 火苗上段向内收弯，半透明橘焰内叠一像素亮黄焰芯。
func _draw() -> void:
	var time: float = floorf(flame_clock * 18.0) / 18.0
	var progress: float = clampf(flame_clock / BURNOUT_DURATION, 0.0, 1.0) if burning_out else 0.0
	for index: int in range(ROOTS.size()):
		if burning_out and not EMBER_INDICES.has(index):
			continue
		var envelope: Vector2 = _tongue_envelope(index, time)
		var height: int = int(HEIGHTS[index] * envelope.x)
		var opacity: float = envelope.y
		var foot: Vector2 = ROOTS[index]
		var sweep: float = SWEEPS[index] * envelope.x
		var previous_center: float = foot.x
		for row: int in range(height):
			var rise: float = float(row) / float(height)
			var taper: float = pow(1.0 - rise, 0.85)
			var center: float = roundf(foot.x + sweep * rise * rise)
			var width: float = maxf(1.0, roundf(WIDTHS[index] * taper * minf(envelope.x * 2.0, 1.0)))
			## 连接前一行的中心，保留一像素宽的火尖。
			var left: float = minf(center, previous_center) - floorf(width * 0.5)
			var color: Color = FLAME_ROOT.lerp(FLAME_TIP, rise)
			color.a = opacity * lerpf(0.64, 0.38, rise)
			var y: float = foot.y - float(row)
			draw_rect(Rect2(left, y, width + absf(center - previous_center), 1.0), color)
			if rise < 0.72:
				var core_alpha: float = opacity * lerpf(0.76, 0.40, rise / 0.72)
				draw_rect(Rect2(center, y, 1.0, 1.0), Color(FLAME_CORE, core_alpha))
			previous_center = center
		_draw_sparks(index, time, (1.0 - progress) if burning_out else 1.0)
	if burning_out:
		_draw_ash(progress)

## 火星从不同高度错时脱离火舌，向上漂移并逐渐消失。
func _draw_sparks(index: int, time: float, opacity: float) -> void:
	var seed: float = float(index) * 0.193
	var age: float = fposmod(time * (0.8 + float(index) * 0.07) + seed, 1.0)
	var origin: Vector2 = ROOTS[index]
	var drift: float = SWEEPS[index] * age + sin(float(index) * 2.1 + age * 4.0) * 2.0
	var point: Vector2 = Vector2(roundf(origin.x + drift), roundf(origin.y - 8.0 - age * 28.0))
	var alpha: float = (1.0 - age) * opacity * 0.6
	if age > 0.25:
		draw_rect(Rect2(point, Vector2.ONE), Color(FLAME_TIP if index % 2 == 0 else FLAME_ROOT, alpha))

## 燃尽后少量烟灰上浮，地面不形成封闭光环。
func _draw_ash(progress: float) -> void:
	for index: int in range(4):
		var age: float = clampf(progress - float(index) * 0.08, 0.0, 1.0)
		var point: Vector2 = Vector2(roundf(-9.0 + float(index) * 6.0 + sin(age * 7.0 + float(index)) * 3.0), roundf(3.0 - age * 27.0))
		var color: Color = Color("3a2930", sin(age * PI) * (1.0 - progress) * 0.65)
		draw_rect(Rect2(point, Vector2(2, 2)), color)