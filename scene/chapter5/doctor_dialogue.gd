## ===== 博士对白：点名与战术台词的无阻塞字幕；优先级、冷却、有限队列，过时丢弃，可撤回 =====
## 不暂停、不需点击、不阻塞部署；只为已提交的真实计划发话，取消的计划撤回尚未显示或正在显示的台词。
## 指令显示在HUD博士半身像右侧气泡中，沿用优先级、撤回与冷却。
extends Node

const QUEUE_LIMIT: int = 3 ## 队列上限，满时丢弃最低优先级。
const SHOW_SECONDS: float = 2.4 ## 每句显示时长。
const STALE_SECONDS: float = 3.0 ## 排队超过此时长视为过时丢弃。
const REPEAT_COOLDOWN: float = 12.0 ## 同句冷却。
const LOW_PRIORITY_GAP: float = 6.0 ## 可沉默的普通补兵台词最短间隔。

var queue: Array[Dictionary] = [] ## {text, priority, key, at}。
var current: Dictionary = {} ## 正在显示的台词。
var spoken: Array[String] = [] ## 实际显示过的台词（测试与审计，定长）。
var _bubble: Control ## 已解锁的指令通讯框。
var _label: Label = null ## 字幕。
var _left: float = 0.0 ## 当前句剩余显示时长。
var _clock: float = 0.0 ## 对白时钟（随场景暂停）。
var _last_said: Dictionary = {} ## 台词 -> 上次显示时刻。
var _last_low: float = -INF ## 上次低优先级台词时刻。

## 字幕挂到HUD博士右侧的气泡容器。
func attach(container: Control) -> void:
	_bubble = container
	_bubble.hide()
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 3)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.add_child(column)
	var header: HBoxContainer = HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(header)
	var speaker: Label = MenuStyle.label("博士", 12, MenuStyle.GOLD)
	speaker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speaker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(speaker)
	var levels: HBoxContainer = HBoxContainer.new()
	levels.mouse_filter = Control.MOUSE_FILTER_IGNORE
	levels.add_theme_constant_override("separation", 2)
	header.add_child(levels)
	for i: int in range(4):
		var bar: ColorRect = ColorRect.new()
		bar.custom_minimum_size = Vector2(3, 3 + 3 * i)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.size_flags_vertical = Control.SIZE_SHRINK_END
		bar.color = MenuStyle.GOLD
		levels.add_child(bar)
	_label = MenuStyle.label("", 16, Color.WHITE)
	_label.name = "DoctorLine"
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.custom_minimum_size = Vector2(354, 34)
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_label)

## 申请一句台词；droppable=true 的普通补兵在冷却内直接沉默。
func say(text: String, priority: int, key: String, droppable: bool = false) -> void:
	if text.is_empty():
		return
	if _clock - float(_last_said.get(text, -INF)) < REPEAT_COOLDOWN and priority < 2:
		return
	if droppable and _clock - _last_low < LOW_PRIORITY_GAP:
		return
	queue.append({"text": text, "priority": priority, "key": key, "at": _clock, "droppable": droppable})
	queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["priority"]) > int(b["priority"]) or (int(a["priority"]) == int(b["priority"]) and float(a["at"]) < float(b["at"])))
	while queue.size() > QUEUE_LIMIT:
		queue.pop_back()

## 撤回某次计划的台词：排队中的删除，正在显示的立即收起。
func retract(key: String) -> void:
	for index: int in range(queue.size() - 1, -1, -1):
		if str(queue[index]["key"]) == key:
			queue.remove_at(index)
	if str(current.get("key", "")) == key:
		current = {}
		_left = 0.0
		if _label != null:
			_label.text = ""
			_bubble.hide()

## 清空（终局、退房）。
func clear() -> void:
	queue.clear()
	current = {}
	_left = 0.0
	if _label != null:
		_label.text = ""
		_bubble.hide()

## 推进显示；过时的排队台词丢弃。
func _process(delta: float) -> void:
	_clock += delta
	if _left > 0.0:
		_left -= delta
		if _bubble != null and _left <= 0.085:
			_bubble.modulate.a = clampf(_left / 0.085, 0.0, 1.0)
		if _left <= 0.0:
			current = {}
			if _label != null:
				_label.text = ""
				_bubble.hide()
		return
	while not queue.is_empty():
		var next: Dictionary = queue.pop_front()
		if _clock - float(next["at"]) > STALE_SECONDS:
			continue
		current = next
		_left = SHOW_SECONDS
		_last_said[str(next["text"])] = _clock
		if bool(next.get("droppable", false)):
			_last_low = _clock
		spoken.append(str(next["text"]))
		while spoken.size() > 32:
			spoken.remove_at(0)
		if _label != null:
			_label.text = str(next["text"])
			MenuStyle.Motion.enter(_bubble)
		break
