## ===== 百夫长视觉：无敌保护罩 + 旋转剑带（三阶段大剑的红色已直接烘进动画原画） =====
extends Node2D

var boss: Enemy = null ## 身体由真实像素动作表驱动。
var _time: float = 0.0
var _proxy: Node2D = null ## 低分辨率特效层（over 层）里的绘制代理。
var _cv: CanvasItem = null ## 本次绘制目标。
const PALETTE: PackedColorArray = [
	Color(0.02, 0.02, 0.03), Color(0.15, 0.15, 0.19), Color(0.6, 0.02, 0.08),
	Color(0.22, 0.16, 0.19), Color(0.8, 0.13, 0.15),
]

## 特效置于角色与危险预警之上：预警圈 z=9，压在其下会把效果整片吃掉。
func _ready() -> void:
	z_index = 10
	## 保护罩与旋转剑带画进像素特效层，与角色像素同栅格（docs/assets.md）。
	_proxy = PixelFx.proxy_for(self, PALETTE, &"over")
	if _proxy != null:
		_proxy.draw.connect(_render)

## 动画按游戏时钟推进，暂停时自然冻结。
func _process(delta: float) -> void:
	_time += delta
	queue_redraw()

## 一阶段/转场无敌的黑色像素保护罩：两像素网格八边形罩体 + 呼吸微光边缘。
## 半透明填充（不是纯黑盖住本体）保证仍看得见插剑姿态，同时明确"打不动"。
func _draw_invulnerable_shield() -> void:
	var center: Vector2 = Vector2(0, -20)
	var pulse: float = 0.5 + 0.5 * sin(_time * 3.2)
	var body: Color = Color(0.02, 0.02, 0.03, 0.26 + 0.10 * pulse)
	var edge: Color = Color(0.15, 0.15, 0.19, 0.72 + 0.18 * pulse)
	var points: PackedVector2Array = PackedVector2Array()
	for index: int in range(8):
		var angle: float = TAU * float(index) / 8.0
		points.append(center + _pixel(Vector2(cos(angle) * 23.0, sin(angle) * 29.0)))
	_cv.draw_colored_polygon(points, body)
	var closed: PackedVector2Array = points.duplicate()
	closed.append(points[0])
	_cv.draw_polyline(closed, edge, 2.0)

## 将轮廓点吸附两像素网格，保持硬边像素表现。
func _pixel(point: Vector2) -> Vector2:
	return (point / 2.0).round() * 2.0

## 只保留无敌保护罩与冲刺旋转剑带。
## 三阶段大剑的"红色剑身 + 黑色边缘"由 `_tools/assets/build_centurion_phase3.py` 直接改原画，
## 由 `sarkaz_centurion._apply_phase_three_frames()` 在三阶段换图集，运行时不再叠加火焰。
func _draw() -> void:
	if is_instance_valid(_proxy):
		_proxy.global_position = global_position.round()
		_proxy.queue_redraw()
		return
	_render()

## 实际绘制：画到代理或自身。
func _render() -> void:
	_cv = _proxy if is_instance_valid(_proxy) else self
	if not is_instance_valid(boss) or boss.is_dead:
		return
	if boss.has_method("is_centurion_invulnerable") and bool(boss.call("is_centurion_invulnerable")):
		_draw_invulnerable_shield()
	var action: String = str(boss.get("action"))
	var phase: int = int(boss.get("phase"))
	if action != "charge" or float(boss.get("_action_time")) < 0.8:
		return
	var direction: Vector2 = Vector2.from_angle(_time * 18.0)
	var reach: float = 48.0 if phase == 3 else 32.0
	for index: int in range(20):
		var point: Vector2 = Vector2.from_angle(direction.angle() - float(index) * 0.06) * reach
		_cv.draw_rect(Rect2(_pixel(point) - Vector2.ONE, Vector2(3, 3)), Color(0.6, 0.02, 0.08, 1.0 - float(index) / 22.0))
	# 真正的弧形剑带：绕当前方向 ±40° 画弧，避免径向直线横穿身体（会被读成调试轴心十字）。
	var half: float = deg_to_rad(40.0)
	_cv.draw_arc(Vector2.ZERO, reach, direction.angle() - half, direction.angle() + half, 16, Color(0.22, 0.16, 0.19), 6.0)
	_cv.draw_arc(Vector2.ZERO, maxf(2.0, reach - 2.0), direction.angle() - half * 0.94, direction.angle() + half * 0.94, 16, Color(0.8, 0.13, 0.15), 2.0)
