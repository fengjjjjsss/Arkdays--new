## ===== 马拉松大赛的缝隙气流：八座高台围成一圈，相邻高台之间的缝隙各有一股朝内或朝外的气流 =====
## 房间按高台环的顺序传入高台节点，这里自动算出缝隙矩形与朝外方向；穿刺手与其他单位进缝隙时查询 zone_at／flow。
## 方向由房间定时重抽（reroll）；高台被撞毁后，与它相邻的两道缝隙不再有气流。
## 画面：沿风向拉长原气流动画，并在风带上叠加顺风移动的亮色箭头，换向时闪白。
extends Node2D

## ===== 参数 =====

const GROUP: StringName = &"piercer_air_currents" ## 穿刺手与房间按组找到本节点。
const FRAMES: SpriteFrames = preload("res://resources/animation/sarkaz/sarkaz_piercer_fx_frames.tres") ## 穿刺手特效图集。
const STREAMS_PER_GAP: int = 3 ## 每道缝隙并排的气流动画数。
const STREAM_SCALE: Vector2 = Vector2(0.75, 1.62) ## 保持气流束宽度，沿风向将拖尾拉长到约78像素。
const ARROW_LENGTH: float = 80.0 ## 箭头沿风带前进的距离。
const ARROW_SPACING: float = 28.0 ## 轮流穿过每条风带的箭头间距。
const ARROW_SPEED: float = 58.0 ## 箭头的流动速度。
const ARROW_LIGHT: Color = Color(0.84, 1.0, 1.0)
const ARROW_SHADOW: Color = Color(0.15, 0.24, 0.28)
const STREAM_OFFSET: Vector2 = Vector2(0, -4) ## 气流画面在格内偏下，向上回正到格心。
const FLOW_ALPHA: float = 0.8 ## 气流动画的不透明度。
const FLASH_COLOR: Color = Color(1.6, 1.6, 1.6, 1.0) ## 换向闪光的提亮倍率。
const FLASH_SECONDS: float = 0.35 ## 换向闪光时长。

## ===== 状态 =====

var zones: Array[Dictionary] = [] ## 每道缝隙：rect 区域、outward 朝外方向、sign 当前方向（1朝外／-1朝内）、active 是否还有气流、platforms 相邻高台、streams 气流动画。
var change_count: int = 0 ## 已换向的次数（测试与诊断统计）。
var _flash_left: float = 0.0 ## 换向闪光剩余秒数。
var _arrow_phase: float = 0.0 ## 沿风向平移的距离，按箭头间距循环。

## 加入组，压在角色下面。
func _ready() -> void:
	add_to_group(GROUP)
	z_index = -1

## 按环上顺序的高台建立缝隙：相邻两座高台之间夹出的矩形，朝外方向背离环心；每道缝隙摆好气流动画。
func setup(ring: Array[TacticalPlatform], center: Vector2) -> void:
	for zone: Dictionary in zones:
		for stream: Node in zone["streams"]:
			stream.queue_free()
	zones.clear()
	for index: int in range(ring.size()):
		var a: TacticalPlatform = ring[index]
		var b: TacticalPlatform = ring[(index + 1) % ring.size()]
		var rect: Rect2 = gap_between(a, b)
		if rect.size.x <= 0.0 or rect.size.y <= 0.0:
			continue
		var outward: Vector2 = Vector2.ZERO
		var mid: Vector2 = rect.get_center()
		if is_equal_approx(a.position.y, b.position.y):
			outward = Vector2(0.0, signf(mid.y - center.y))
		else:
			outward = Vector2(signf(mid.x - center.x), 0.0)
		var zone: Dictionary = {"rect": rect, "outward": outward, "sign": 1, "active": true, "platforms": [a, b], "streams": _make_streams(rect, outward)}
		zones.append(zone)
		_orient(zone)

## 沿缝隙宽度等距摆放几股气流动画。
func _make_streams(rect: Rect2, outward: Vector2) -> Array[AnimatedSprite2D]:
	var streams: Array[AnimatedSprite2D] = []
	var side: Vector2 = Vector2(-outward.y, outward.x)
	var width: float = absf(rect.size.dot(side))
	for lane: int in range(STREAMS_PER_GAP):
		var stream: AnimatedSprite2D = AnimatedSprite2D.new()
		stream.name = "AirStream"
		stream.sprite_frames = FRAMES
		stream.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		stream.show_behind_parent = true
		stream.scale = STREAM_SCALE
		stream.offset = STREAM_OFFSET
		stream.modulate.a = FLOW_ALPHA
		stream.position = rect.get_center() + side * ((float(lane) + 0.5) * width / float(STREAMS_PER_GAP) - width * 0.5)
		add_child(stream)
		stream.play(&"air")
		stream.frame = lane % maxi(1, FRAMES.get_frame_count(&"air"))
		streams.append(stream)
	return streams

## 气流动画按当前方向旋转（画面朝上），失效的缝隙隐藏。
func _orient(zone: Dictionary) -> void:
	var direction: Vector2 = (zone["outward"] as Vector2) * float(int(zone["sign"]))
	for stream: AnimatedSprite2D in zone["streams"]:
		stream.rotation = direction.angle() + PI * 0.5
		stream.visible = bool(zone["active"])
	queue_redraw()

## 两座同行或同列高台之间的缝隙矩形（房间坐标）；不在同一行列时返回空矩形。
static func gap_between(a: TacticalPlatform, b: TacticalPlatform) -> Rect2:
	var half_a: Vector2 = a.platform_size * 0.5
	var half_b: Vector2 = b.platform_size * 0.5
	if is_equal_approx(a.position.y, b.position.y):
		var left: float = minf(a.position.x, b.position.x)
		var right: float = maxf(a.position.x, b.position.x)
		var x0: float = left + (half_a.x if a.position.x <= b.position.x else half_b.x)
		var x1: float = right - (half_b.x if a.position.x <= b.position.x else half_a.x)
		return Rect2(Vector2(x0, a.position.y - half_a.y), Vector2(x1 - x0, half_a.y * 2.0))
	if is_equal_approx(a.position.x, b.position.x):
		var top: float = minf(a.position.y, b.position.y)
		var bottom: float = maxf(a.position.y, b.position.y)
		var y0: float = top + (half_a.y if a.position.y <= b.position.y else half_b.y)
		var y1: float = bottom - (half_b.y if a.position.y <= b.position.y else half_a.y)
		return Rect2(Vector2(a.position.x - half_a.x, y0), Vector2(half_a.x * 2.0, y1 - y0))
	return Rect2()

## 每道缝隙各自随机朝内或朝外，并闪一下提示换向。
func reroll(rng: RandomNumberGenerator) -> void:
	for zone: Dictionary in zones:
		zone["sign"] = 1 if rng.randf() < 0.5 else -1
		_orient(zone)
	change_count += 1
	_arrow_phase = 0.0
	_flash_left = FLASH_SECONDS
	modulate = FLASH_COLOR

## 房间坐标点所在的缝隙下标（含已失效的缝隙）；不在任何缝隙里返回 -1。
func zone_at(world_position: Vector2) -> int:
	var point: Vector2 = to_local(world_position)
	for index: int in range(zones.size()):
		if (zones[index]["rect"] as Rect2).has_point(point):
			return index
	return -1

## 缝隙当前的气流方向（单位向量）；失效或越界返回零向量。
func flow(index: int) -> Vector2:
	if index < 0 or index >= zones.size() or not bool(zones[index]["active"]):
		return Vector2.ZERO
	return (zones[index]["outward"] as Vector2) * float(int(zones[index]["sign"]))

## 指定缝隙设定方向（1朝外／-1朝内），供测试与调试使用。
func set_sign(index: int, value: int) -> void:
	if index >= 0 and index < zones.size():
		zones[index]["sign"] = 1 if value >= 0 else -1
		_orient(zones[index])

## 高台被撞毁：与它相邻的缝隙失去气流。返回本次关闭的缝隙数。
func disable_platform(platform: Node) -> int:
	var closed: int = 0
	for zone: Dictionary in zones:
		if bool(zone["active"]) and platform in (zone["platforms"] as Array):
			zone["active"] = false
			_orient(zone)
			closed += 1
	return closed

## 仍有气流的缝隙数。
func active_count() -> int:
	var count: int = 0
	for zone: Dictionary in zones:
		count += 1 if bool(zone["active"]) else 0
	return count

## 画风带上的箭头；实色暗边让箭尖在亮地砖上仍然可见。
func _draw() -> void:
	for index: int in range(zones.size()):
		var direction: Vector2 = flow(index)
		if direction == Vector2.ZERO:
			continue
		var rect: Rect2 = zones[index]["rect"]
		var side: Vector2 = direction.orthogonal()
		var spread: float = absf(rect.size.dot(side)) * 0.2
		for lane: int in range(-1, 2, 2):
			var center: Vector2 = rect.get_center() + side * spread * float(lane)
			var distance: float = fposmod(_arrow_phase + float(lane + 1) * ARROW_SPACING * 0.25, ARROW_SPACING)
			while distance < ARROW_LENGTH:
				var tip: Vector2 = (center + direction * (distance - ARROW_LENGTH * 0.5)).round()
				var tail: Vector2 = tip - direction * 6.0
				var points: PackedVector2Array = PackedVector2Array([tail + side * 5.0, tip, tail - side * 5.0])
				var alpha: float = clampf(minf(distance, ARROW_LENGTH - distance) / 10.0, 0.0, 1.0)
				draw_polyline(points, Color(ARROW_SHADOW, alpha * 0.88), 4.0)
				draw_polyline(points, Color(ARROW_LIGHT, alpha), 2.0)
				distance += ARROW_SPACING

## 推进箭头和换向闪光。
func _process(delta: float) -> void:
	_arrow_phase = fposmod(_arrow_phase + ARROW_SPEED * delta, ARROW_SPACING)
	queue_redraw()
	if _flash_left > 0.0:
		_flash_left = maxf(0.0, _flash_left - delta)
		if _flash_left <= 0.0:
			modulate = Color.WHITE
