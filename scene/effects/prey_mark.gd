## ===== 追猎标记：猎物身上的「叉」 =====
## 用户口径（2026-10-06）：**把斩击的月牙缩小后交叉摆放**——两片小月牙（0° 与 90°）叠成 X，
## 红色，与处决十字斩同一套配色；作为敌人子节点跟随、轻微呼吸，压在身体之上。
##
## 像素规则与弑君者刀光一致：所有轮廓采样到 2px 网格后用 `is_point_in_polygon` 逐格判定，
## 不做抗锯齿、不用平滑多边形。
extends Node2D

const CELL: int = 2 ## 与弑君者刀光同一套 2px 像素栅格
const OUTER: float = 6.0 ## 弧半径（px）
const WIDTH_RATIO: float = 0.55 ## 月牙厚度占半径的比例
## 单片月牙是一段"离圆心 r 处的弧"——直接两片叠起来只会拼成 V/环。
## 所以每片沿自身方向**反向平移弧半径**，让弧顶正好落在敌人中心：两条弧都穿过圆心，
## 交叉后才是真正的「叉」。张开角取小一些，两片就各是一道略带弧度的斜杠。
const SWEEP_DEG: float = 110.0
const BASE_ANGLES_DEG: Array[float] = [45.0, 135.0] ## 两片月牙各自的朝向（互相垂直）
const TINT: Color = Color(1.0, 0.22, 0.28) ## 与处决十字斩的核心红一致

var _time: float = 0.0


func _ready() -> void:
	z_as_relative = false
	z_index = 9 ## 压在敌人身体之上
	add_to_group(&"prey_mark")


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	var pulse: float = 1.0 + 0.1 * sin(_time * 6.0)
	var alpha: float = 0.7 + 0.3 * sin(_time * 6.0)
	for index: int in range(BASE_ANGLES_DEG.size()):
		_draw_crescent(BASE_ANGLES_DEG[index], OUTER * pulse, Color(TINT.r, TINT.g, TINT.b, alpha))


## 单片月牙：以 direction_deg 为轴、左右各张开 SWEEP_DEG/2 的弧带；
## 厚度按 sin 在两端收细、中间饱满（与 kingslayer_effects 的刀光同一公式）。
func _draw_crescent(direction_deg: float, outer: float, color: Color) -> void:
	var inner: float = outer * (1.0 - WIDTH_RATIO)
	var half: float = SWEEP_DEG * 0.5
	var start: float = direction_deg - half
	var finish: float = direction_deg + half
	var steps: int = maxi(12, int(ceil((finish - start) / 6.0)))
	## 沿自身方向反向平移弧半径，让弧顶穿过原点（敌人中心）——这是成「叉」的关键
	var axis: Vector2 = Vector2.from_angle(deg_to_rad(direction_deg))
	var shift: Vector2 = -axis * ((outer + inner) * 0.5)
	var points: PackedVector2Array = PackedVector2Array()
	var inside: PackedVector2Array = PackedVector2Array()
	for index: int in range(steps + 1):
		var fraction: float = float(index) / float(steps)
		var direction: Vector2 = Vector2.from_angle(deg_to_rad(lerpf(start, finish, fraction)))
		var inner_radius: float = outer - (outer - inner) * sin(fraction * PI)
		points.append(direction * outer + shift)
		inside.append(direction * inner_radius + shift)
	inside.reverse()
	points.append_array(inside)
	_rasterize(points, color)


## 逐 2px 单元判定后画实心小块，保持硬边像素观感。
func _rasterize(points: PackedVector2Array, color: Color) -> void:
	if points.size() < 3 or color.a <= 0.0:
		return
	var bounds: Rect2 = Rect2(points[0], Vector2.ZERO)
	for point: Vector2 in points:
		bounds = bounds.expand(point)
	var left: int = int(floor(bounds.position.x / float(CELL))) * CELL
	var top: int = int(floor(bounds.position.y / float(CELL))) * CELL
	for y: int in range(top, int(ceil(bounds.end.y)), CELL):
		for x: int in range(left, int(ceil(bounds.end.x)), CELL):
			if Geometry2D.is_point_in_polygon(Vector2(x + 1, y + 1), points):
				draw_rect(Rect2(Vector2(x, y), Vector2(CELL, CELL)), color)
