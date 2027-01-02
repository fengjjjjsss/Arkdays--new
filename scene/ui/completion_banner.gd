## ===== 清场徽记：上缘滑入、勾线点亮、余光向两侧收散 =====
extends CanvasLayer

signal finished
const DURATION: float = 0.42
var _mark: Control
var _elapsed: float = 0.0
var _done: bool = false
var _cancelled: bool = false

## 搜刮层在等待期间持有出口锁。房间、输入和碰撞继续工作，换房唤醒等待方。
static func play_once(room: Node) -> bool:
	if not is_instance_valid(room) or not room.is_inside_tree() or room.is_queued_for_deletion():
		return false
	var banner: CanvasLayer = room.get_node_or_null("MissionComplete") as CanvasLayer
	if banner == null:
		banner = (load("res://scene/ui/completion_banner.gd") as Script).new() as CanvasLayer
		banner.name = "MissionComplete"
		room.add_child(banner)
	if not bool(banner.get("_done")):
		await banner.finished
	var completed: bool = not bool(banner.get("_cancelled"))
	if completed:
		banner.queue_free()
	return completed and is_instance_valid(room) and room.is_inside_tree() and not room.is_queued_for_deletion()

## 徽记不接收指针或键盘事件，暂停菜单打开时一同暂停。
func _ready() -> void:
	layer = 7
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_mark = Control.new()
	_mark.name = "ClearSeal"
	_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mark.draw.connect(_draw_seal)
	add_child(_mark)
	_layout()

## 逐帧推进，短暂卡帧仍能看见完整勾线。
func _process(delta: float) -> void:
	_elapsed += minf(delta, 0.05)
	_layout()
	if _elapsed >= DURATION and not _done:
		_done = true
		finished.emit()

## 让开场中角色和两侧常驻信息。
func _layout() -> void:
	var view: Vector2 = get_viewport().get_visible_rect().size
	var t: float = _elapsed / DURATION
	var reveal: float = 1.0 - pow(1.0 - clampf(t * 3.0, 0.0, 1.0), 3.0)
	var fade: float = smoothstep(0.67, 1.0, t)
	_mark.position = (Vector2(view.x * 0.5, view.y * 0.24) + Vector2(-22.0 * (1.0 - reveal), -8.0 * fade)).round()
	_mark.modulate.a = reveal * (1.0 - fade)
	_mark.queue_redraw()

## 墨底菱章，左右金线从章边展开，最后留下两点高光。
func _draw_seal() -> void:
	var t: float = _elapsed / DURATION
	var gold: Color = Color("#f6ca66")
	var ink: Color = Color("#121d27")
	var edge: float = roundf(28.0 + 64.0 * smoothstep(0.0, 0.6, t))
	for side: float in [-1.0, 1.0]:
		var start: Vector2 = Vector2(side * (20.0 + 47.0 * smoothstep(0.54, 1.0, t)), 0)
		var end: Vector2 = Vector2(side * edge, 0)
		_mark.draw_line(start, end, ink, 5.0)
		_mark.draw_line(start, end, gold, 2.0)
		_mark.draw_rect(Rect2(end + Vector2(side * 6.0 - 2.0, -2), Vector2(4, 4)), gold)
	var points: PackedVector2Array = PackedVector2Array([Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP])
	for i: int in range(points.size()):
		points[i] *= 22.0
	_mark.draw_colored_polygon(points.slice(0, 4), ink)
	_mark.draw_polyline(points, gold, 2.0)
	var bend: Vector2 = Vector2(-3, 7)
	var tip: Vector2 = Vector2(-10, 0).lerp(bend, smoothstep(0.1, 0.26, t))
	_mark.draw_line(Vector2(-10, 0), tip, Color.WHITE, 4.0)
	if t > 0.26:
		_mark.draw_line(bend, bend.lerp(Vector2(10, -7), smoothstep(0.26, 0.46, t)), Color.WHITE, 4.0)

## 场景提前离树时取消后续搜刮和剧情。
func _exit_tree() -> void:
	if not _done:
		_done = true
		_cancelled = true
		finished.emit()
