## ===== 清场短提示：左入、停留半秒、右出 =====
extends CanvasLayer

signal finished ## 播放完成或节点退出都会唤醒等待方。
var _label: Label = null ## 居中任务完成字样。
var _started_ms: int = 0 ## UI时钟不受游戏变速影响。
var _elapsed: float = 0.0 ## 使用真实帧时间，不依赖战场时钟。
var _done: bool = false ## 防止重复发送结束信号。
var _cancelled: bool = false ## 换房时被拆树打断，而非正常播完。
const SLIDE: float = 0.24
const HOLD: float = 0.5

## 只冻结所属房间，保留原process_mode；换房取消也不会遗留暂停。
## 返回true表示正常播完；false表示房间无效或换房取消，调用方应停止后续呈现。
static func play_once(room: Node) -> bool:
	if not is_instance_valid(room) or not room.is_inside_tree():
		return false
	var banner: CanvasLayer = (load("res://scene/ui/completion_banner.gd") as Script).new() as CanvasLayer
	banner.name = "MissionComplete"
	var previous: int = room.process_mode
	var body_modes: Dictionary = {}
	var pending: Array[Node] = [room]
	while not pending.is_empty():
		var node: Node = pending.pop_back() as Node
		if node is CollisionObject2D:
			body_modes[node.get_instance_id()] = (node as CollisionObject2D).disable_mode
			(node as CollisionObject2D).disable_mode = CollisionObject2D.DISABLE_MODE_MAKE_STATIC
		pending.append_array(node.get_children())
	room.add_child(banner)
	room.process_mode = Node.PROCESS_MODE_DISABLED
	await banner.finished
	var cancelled: bool = bool(banner.get("_cancelled"))
	if is_instance_valid(room) and room.is_inside_tree() and not room.is_queued_for_deletion():
		room.process_mode = previous
	for id: int in body_modes:
		var object: Object = instance_from_id(id)
		if object is CollisionObject2D and not (object as Node).is_queued_for_deletion():
			(object as CollisionObject2D).disable_mode = int(body_modes[id]) as CollisionObject2D.DisableMode
	if is_instance_valid(banner):
		banner.queue_free()
	return not cancelled

## 提示自身持续处理，父房间冻结时不接收移动或射击输入。
func _ready() -> void:
	_started_ms = Time.get_ticks_msec()
	layer = 95
	process_mode = Node.PROCESS_MODE_ALWAYS
	_label = Label.new()
	_label.name = "MissionCompleteText"
	_label.text = "任务完成"
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_override("font", preload("res://resources/font/IPix.ttf"))
	_label.add_theme_font_size_override("font_size", 38)
	_label.add_theme_color_override("font_color", Color("f3ca64"))
	_label.add_theme_color_override("font_outline_color", Color("141a20"))
	_label.add_theme_constant_override("outline_size", 6)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)
	_layout()

## 插值只改变屏幕位置，停留段严格为0.5秒。
func _process(_delta: float) -> void:
	_elapsed = float(Time.get_ticks_msec() - _started_ms) / 1000.0
	_layout()
	if _elapsed >= SLIDE * 2.0 + HOLD and not _done:
		_done = true
		finished.emit()

## 按当前画布计算位置，窗口变化不裁字。
func _layout() -> void:
	var size: Vector2 = get_viewport().get_visible_rect().size
	_label.size = Vector2(size.x, 64)
	var x: float = 0.0
	if _elapsed < SLIDE:
		x = -size.x * pow(1.0 - clampf(_elapsed / SLIDE, 0.0, 1.0), 3.0)
	elif _elapsed > SLIDE + HOLD:
		x = size.x * pow(clampf((_elapsed - SLIDE - HOLD) / SLIDE, 0.0, 1.0), 3.0)
	_label.position = Vector2(x, size.y * 0.43 - 32.0)

## 短提示期间吞掉操作，避免沿用清场前按键误触奖励。
func _input(_event: InputEvent) -> void:
	get_viewport().set_input_as_handled()

## 场景被外部切走时也结束等待，不保留悬挂协程。
func _exit_tree() -> void:
	if not _done:
		_done = true
		_cancelled = true
		finished.emit()
