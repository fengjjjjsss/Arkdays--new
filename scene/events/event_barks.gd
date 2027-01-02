## ===== 事件房头顶短句：沿用战斗喊话的世界投影字幕，不弹对话框、不暂停、不吃交互键 =====
extends Node

const SHARED_THEME: Theme = preload("res://resources/ui/floor2_shared_theme.tres") ## 与 SquadBarks 同一套像素字幕主题。
const CAUTIOUS_LINES: Array[String] = ["交出补给，少惹麻烦！", "前面全是军警，硬冲就是送命！", "补给没了还能再找，人没了呢？", "别吵了，先保住命再说！"] ## action=blood 一方。
const RASH_LINES: Array[String] = ["冲过去！哪有给他们的道理！", "怕什么？封锁线就那几个人！", "给了这次，下次只会要得更多！", "要交你去交，我可不当缩头乌龟！"] ## action=danger 一方，与上句一一回嘴。
const AMBIENT_LINES: Dictionary = {"merchant": ["慢慢挑，不急。", "好东西，要配有眼光的人。"], "wish": ["……微光在轻轻颤动。"], "girl": ["……有人在吗？", "好疼……"], "centurion": ["那把剑，我认得。", "博士就在前面。"]} ## 其他新事件的点缀短句，只按实物外观选取。
const SUBTITLE_SECONDS: float = 2.8 ## 每句停留时长，与战斗字幕同级别。
const REPLY_GAP: float = 1.2 ## 上一句淡出后才回嘴，两句之间留出空白。
const ROUND_REST: float = 9.0 ## 一来一回之后的长停顿，避免高频刷屏。
const START_DELAY: float = 1.2 ## 标题与队伍演出结束后再稳一下才开口。
const AMBIENT_INTERVAL: float = 16.0 ## 点缀短句间隔。
const AMBIENT_LIMIT: int = 3 ## 每房点缀句上限，说完即止。
const HEAD_OFFSET: float = 48.0 ## 世界坐标下字幕基线高度，压在实物小字标签之上。
const LOG_LIMIT: int = 32 ## 调试/测试用台词记录上限。

var spoken_log: Array[Dictionary] = [] ## 最近说过的句子：{"node_id","text","time"}，只读观察用。
var _controller_ref: WeakRef = null ## 事件控制器弱引用，房间换场后自动失效。
var _kind: String = "" ## 控制器 kind，决定吵架还是点缀。
var _canvas: CanvasLayer = null ## 与 SquadBarks 同层级的字幕画布。
var _labels: Dictionary = {} ## 说话实物 instance_id -> {"label","life","node"}。
var _ready_left: float = START_DELAY ## 演出结束后的起说倒计时。
var _started: bool = false ## 首次放行后才进入轮换。
var _wait_left: float = 0.0 ## 距下一句的剩余时间。
var _step: int = 0 ## 吵架轮次：偶数谨慎方、奇数急躁方。
var _ambient_count: int = 0 ## 本房已说点缀句数。
var _clock: float = 0.0 ## 本节点实际经过时间，只用于记录。

## 绑定事件控制器；只读取 kind 与 props，不改控制器任何状态。
func setup(controller: Node) -> void:
	_controller_ref = weakref(controller)
	_kind = str(controller.get("kind"))
	if _canvas == null:
		_canvas = CanvasLayer.new()
		_canvas.name = "EventBarkCanvas"
		_canvas.layer = 6
		add_child(_canvas)
	_ready_left = START_DELAY
	_started = false
	_wait_left = 0.0
	_step = 0
	_ambient_count = 0
	set_process(true)

## 演出期间静默；放行后按固定节奏轮流说话，不读输入、不暂停任何东西。
func _process(delta: float) -> void:
	var controller: Node = _controller() if _controller_ref != null else null
	if controller == null:
		_hide_all()
		return
	if _blocked(controller):
		_hide_all()
		if not _started:
			_ready_left = START_DELAY
		return
	_clock += delta
	if not _started:
		_ready_left -= delta
		if _ready_left > 0.0:
			return
		_started = true
		_wait_left = 0.0
	_tick_labels(delta)
	_wait_left -= delta
	if _wait_left > 0.0:
		return
	if _kind == "dispute":
		_next_dispute_line(controller)
	else:
		_next_ambient_line(controller)

## 控制器已释放时返回空，避免访问换场后的旧节点。
func _controller() -> Node:
	var node: Node = _controller_ref.get_ref() as Node
	return node if is_instance_valid(node) else null

## 暂停、关卡标题或主线队伍 cinematic（含剧情对白）期间不说话。
func _blocked(controller: Node) -> bool:
	if get_tree().paused:
		return true
	var room: Node = controller.get("room") as Node
	if room == null or not is_instance_valid(room):
		return false
	# lint:ignore node_ref — mainline_level 动态安装队伍与 UI，test_event_barks 覆盖。
	var squad: Node = room.get_node_or_null("MainlineSquad")
	var ui: Node = room.get_node_or_null("UI")
	return (squad != null and bool(squad.get("cinematic"))) or (ui != null and bool(ui.get("level_intro_playing")))

## 两名小兵轮流顶嘴；事件一旦了结就不再开新一轮。
func _next_dispute_line(controller: Node) -> void:
	if _resolved(controller):
		_wait_left = 1.0
		return
	var cautious: bool = _step % 2 == 0
	var speaker: Node2D = _speaker_for(controller, "blood" if cautious else "danger")
	if speaker == null:
		_wait_left = 1.0
		return
	var round_index: int = int(float(_step) / 2.0) % CAUTIOUS_LINES.size()
	_show(speaker, CAUTIOUS_LINES[round_index] if cautious else RASH_LINES[round_index])
	_step += 1
	_wait_left = SUBTITLE_SECONDS + (REPLY_GAP if cautious else ROUND_REST)

## 其他事件房：商人、许愿物、展示台与少女偶尔冒一句，不解释交换内容。
func _next_ambient_line(controller: Node) -> void:
	if _ambient_count >= AMBIENT_LIMIT:
		_wait_left = AMBIENT_INTERVAL
		return
	var speakers: Array[Node2D] = []
	for entry: Dictionary in _props(controller):
		var node: Node2D = entry.get("node") as Node2D
		if node != null and is_instance_valid(node) and AMBIENT_LINES.has(str(node.get("kind"))):
			speakers.append(node)
	if speakers.is_empty():
		_wait_left = 2.0
		return
	var speaker: Node2D = speakers[_ambient_count % speakers.size()]
	var lines: Array = AMBIENT_LINES[str(speaker.get("kind"))]
	_show(speaker, str(lines[int(float(_ambient_count) / float(speakers.size())) % lines.size()]))
	_ambient_count += 1
	_wait_left = SUBTITLE_SECONDS + AMBIENT_INTERVAL

## 控制器 props 每次现取，整备/抽奖重建实物后不会拿到已释放节点。
func _props(controller: Node) -> Array:
	var value: Variant = controller.get("props")
	return value as Array if value is Array else []

## 按动作找争吵双方：blood=谨慎方，danger=急躁方。
func _speaker_for(controller: Node, action: String) -> Node2D:
	for entry: Dictionary in _props(controller):
		var node: Node2D = entry.get("node") as Node2D
		if str(entry.get("action", "")) == action and node != null and is_instance_valid(node):
			return node
	return null

## 用跨房事件状态判断是否已了结（付血或进入高难路线）。
func _resolved(controller: Node) -> bool:
	var record: Variant = GameState.chapter4_events.get(str(controller.get("key")), {})
	return record is Dictionary and bool((record as Dictionary).get("resolved", false))

## 显示一句头顶字幕；同一实物复用自己的 Label。
func _show(speaker: Node2D, line: String) -> void:
	var id: int = speaker.get_instance_id()
	if not _labels.has(id):
		var label: Label = Label.new()
		label.theme = SHARED_THEME
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_size_override("font_size", 16)
		label.add_theme_color_override("font_outline_color", Color(0.03, 0.03, 0.06))
		label.add_theme_constant_override("outline_size", 3)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.hide()
		_canvas.add_child(label)
		_labels[id] = {"label": label, "life": 0.0, "node": weakref(speaker)}
	var state: Dictionary = _labels[id]
	(state["label"] as Label).text = line
	state["life"] = SUBTITLE_SECONDS
	spoken_log.append({"node_id": id, "text": line, "time": _clock})
	if spoken_log.size() > LOG_LIMIT:
		spoken_log.pop_front()
	_update_label(speaker, state)

## 推进字幕寿命并跟随实物；实物被释放时一并回收 Label。
func _tick_labels(delta: float) -> void:
	for id: int in _labels.keys():
		var state: Dictionary = _labels[id]
		var speaker: Node2D = (state["node"] as WeakRef).get_ref() as Node2D
		if speaker == null or not is_instance_valid(speaker):
			(state["label"] as Label).queue_free()
			_labels.erase(id)
			continue
		state["life"] = maxf(0.0, float(state["life"]) - delta)
		_update_label(speaker, state)

## 演出插入时立刻收起字幕，结束后不补播。
func _hide_all() -> void:
	for state: Dictionary in _labels.values():
		state["life"] = 0.0
		var label: Label = state["label"] as Label
		if is_instance_valid(label):
			label.hide()

## 与战斗喊话同法：实物画布变换投影到头顶，靠窗口边缘时夹住。
func _update_label(speaker: Node2D, state: Dictionary) -> void:
	var label: Label = state["label"] as Label
	var life: float = float(state["life"])
	label.visible = life > 0.0
	if life <= 0.0:
		return
	label.size = label.get_minimum_size()
	var transform: Transform2D = speaker.get_global_transform_with_canvas()
	var point: Vector2 = transform.origin
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var height: float = HEAD_OFFSET
	var caption: Label = speaker.get("label") as Label
	if caption != null and caption.visible:
		height = maxf(height, -caption.position.y + 3.0)
	var head_offset: float = height * transform.get_scale().y
	var origin: Vector2 = point - Vector2(label.size.x * 0.5, head_offset + label.size.y)
	# 头顶靠近交互提示时将闲话移到名称旁边，避开两行按键和交易说明。
	if origin.y < 88.0 and viewport_size.x >= 720.0:
		origin.x = point.x + 44.0 * transform.get_scale().x if point.x <= viewport_size.x * 0.5 else point.x - 44.0 * transform.get_scale().x - label.size.x
		origin.y = point.y - head_offset + 8.0
	label.position = origin.clamp(Vector2(4,4), (viewport_size - label.size - Vector2(4,4)).max(Vector2(4,4))).round()
	label.modulate.a = minf(1.0, life / 0.5)

## 当前可见的字幕文本，测试与调试只读观察。
func visible_lines() -> Array[String]:
	var result: Array[String] = []
	for state: Dictionary in _labels.values():
		var label: Label = state["label"] as Label
		if is_instance_valid(label) and label.visible:
			result.append(label.text)
	return result
