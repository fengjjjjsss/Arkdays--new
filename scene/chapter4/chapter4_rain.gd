## ===== 隐藏房轻雨：少量细斜线与短暂地面水圈 =====
extends Node2D
@export var room_rect: Rect2 = Rect2(16.0, 16.0, 608.0, 496.0) ## 限制在房内。
@export_range(8, 100) var drop_count: int = 58 ## 限制雨密度。
var _drops: Array[Vector3] = [] ## 位置与速度。
var _rings: Array[Vector3] = [] ## 位置与寿命。
var _ring_left: float = 0.35 ## 水圈产生间隔。
var _rng: RandomNumberGenerator = RandomNumberGenerator.new() ## 不影响战斗随机流。

## 纯绘制节点，没有碰撞、伤害或整屏遮罩。
func _ready() -> void:
	_rng.randomize()
	z_index = 6
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for index: int in range(drop_count):
		_drops.append(Vector3(_rng.randf_range(room_rect.position.x, room_rect.end.x), _rng.randf_range(room_rect.position.y, room_rect.end.y), _rng.randf_range(145.0, 210.0)))

## 固定雨滴循环，最多四个短寿命水圈，暂停时自然停止。
func _process(delta: float) -> void:
	for index: int in range(_drops.size()):
		var drop: Vector3 = _drops[index]
		drop.x -= delta * drop.z * 0.20
		drop.y += delta * drop.z
		if drop.y >= room_rect.end.y or drop.x < room_rect.position.x:
			drop.x = _rng.randf_range(room_rect.position.x, room_rect.end.x)
			drop.y = room_rect.position.y
		_drops[index] = drop
	for index: int in range(_rings.size() - 1, -1, -1):
		_rings[index].z += delta
		if _rings[index].z >= 0.45:
			_rings.remove_at(index)
	_ring_left -= delta
	if _ring_left <= 0.0:
		_ring_left = _rng.randf_range(0.28, 0.58)
		if _rings.size() < 4:
			_rings.append(Vector3(_rng.randf_range(room_rect.position.x + 5.0, room_rect.end.x - 5.0), _rng.randf_range(room_rect.position.y + 3.0, room_rect.end.y - 3.0), 0.0))
	queue_redraw()

## 裁切细暗灰雨线，小椭圆逐渐扩大并消失。
func _draw() -> void:
	var color: Color = Color(0.68, 0.75, 0.81, 0.22)
	for drop: Vector3 in _drops:
		var point: Vector2 = Vector2(drop.x, drop.y).round()
		point.x = clampf(point.x, room_rect.position.x, room_rect.end.x - 1.0)
		point.y = clampf(point.y, room_rect.position.y, room_rect.end.y - 1.0)
		var end: Vector2 = point + Vector2(-2.0, 9.0)
		end.x = clampf(end.x, room_rect.position.x, room_rect.end.x - 1.0)
		end.y = clampf(end.y, room_rect.position.y, room_rect.end.y - 1.0)
		draw_line(point, end, color, 1.0, false)
	for ring: Vector3 in _rings:
		var life: float = ring.z / 0.45
		var radius: float = lerpf(1.0, 4.0, life)
		var points: PackedVector2Array = PackedVector2Array()
		for index: int in range(13):
			var angle: float = TAU * float(index) / 12.0
			points.append((Vector2(ring.x, ring.y) + Vector2(cos(angle) * radius, sin(angle) * radius * 0.45)).round())
		draw_polyline(points, Color(0.64, 0.74, 0.79, 0.20 * (1.0 - life)), 1.0, false)
