## ===== 第四层终局：警戒对白、撤退、中央蓝门、米莎，随后进入第五层初始房 =====
## 第五层博士关底复用同一入口：战后剧情、中央蓝门、渐黑，随后进入终局房 chapter5_finale。
extends Node

const FLOOR5_START: String = "res://scene/chapter5/chapter5_start.tscn" ## 第四层终局后的第五层初始房。
const FINALE_ROOM: String = "res://scene/chapter5/chapter5_finale.tscn" ## 博士关底中央蓝门之后的终局房。
const DOCTOR_GATE_ID: String = "Blue6" ## 博士关底的中央蓝门。
var doctor_ending: bool = false ## 本节点是博士关底的终局。
var phase: String = "waiting" ## waiting/intro/combat/outro/gate/fade/misha/floor5/continued。
var _room: Node2D = null ## 仅挂在第四层最终Boss房。
var _gate: Chapter4Door = null ## 实际中央八叶蓝门。
var _entrance: Area2D = null ## 仅战后开放，实际主控进入触发。
var _guide: CanvasLayer = null ## 战后入口信标。
var _pointer: Node2D = null
var _pulse: float = 0.0
var _overlay: CanvasLayer = null ## 黑幕与未完待续结尾。
var _black: ColorRect = null ## 两秒缓慢渐黑。
var _fade_started: int = 0 ## 真实时钟不受开发加速影响。
const FADE_SECONDS: float = 2.0

## 保持终局叙事处理，不依赖被冻结的房间。
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_room = get_parent() as Node2D

## 第一波敌人生成前播放，重试沿用已看标记。
func play_intro() -> void:
	phase = "intro"
	await (load("res://scene/systems/campaign_dialogue.gd") as Script).call("play_once", _room, "chapter4_boss_intro")
	if is_inside_tree():
		phase = "combat"

## 最后共享血条与余敌清除后接撤退对白，不走VICTORY。
func battle_finished() -> void:
	if phase in ["outro", "gate", "fade", "misha", "continued"]:
		return
	phase = "outro"
	await get_tree().process_frame
	if not is_inside_tree():
		return
	await (load("res://scene/systems/campaign_dialogue.gd") as Script).call("play_once", _room, "chapter4_boss_outro")
	if not is_inside_tree() or not is_instance_valid(_room):
		return
	_present_loot()
	_open_central_gate()

## 博士生命归零：播放战后剧情后开放中央蓝门；米莎被夺时换成她不在场的版本。
func begin_doctor_ending() -> void:
	doctor_ending = true
	phase = "outro"
	var story: String = "chapter5_boss_outro_taken" if MishaState.taken() else "chapter5_boss_outro"
	await (load("res://scene/systems/campaign_dialogue.gd") as Script).call("play_once", _room, story)
	if is_inside_tree() and is_instance_valid(_room):
		_open_central_gate(DOCTOR_GATE_ID)

## 撤退对白后开放Boss搜刮；关闭后可按Tab重开，进入中央蓝门即放弃未领项目。
func _present_loot() -> void:
	var loot_ui: Node = _room.get("loot_ui") as Node
	if loot_ui == null:
		return
	loot_ui.set("presentation_busy", false)
	if not Chapter4Rewards.items(str(_room.get("loot_key"))).is_empty():
		loot_ui.call("show_loot")

## 通过门编号或实际Boss规则定位中央门，复用原蓝门视觉并增加战后入口。
func _open_central_gate(gate_id: String = "") -> void:
	if gate_id.is_empty():
		var rules: Resource = _room.get_node("WaveSpawner").get("boss_rules") as Resource
		gate_id = str(rules.get("central_gate_id"))
	for door: Node in _room.get("door_list"):
		if str(door.get("gate_id")) == gate_id:
			_gate = door as Chapter4Door
			break
	if _gate == null:
		push_error("Finale central gate missing")
		return
	_gate.restore_enemy_control()
	_gate.exit_open = true
	_gate.queue_redraw()
	for projectile: Node in get_tree().get_nodes_in_group("enemy_bullet"):
		if _room.is_ancestor_of(projectile):
			projectile.queue_free()
	_entrance = Area2D.new()
	_entrance.name = "FinaleEntrance"
	_entrance.collision_layer = 0
	_entrance.collision_mask = 2
	_entrance.position = _gate.position + Vector2(0, 28)
	var shape: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = Vector2(float(_gate.door_columns) * 16.0, 40)
	## 竖向大门的入口在出兵一侧，沿门叶铺开。
	if _gate.door_rows > 1:
		_entrance.position = _gate.position + _gate.spawn_offset * 0.5
		rectangle.size = Vector2(48, float(_gate.door_rows) * 16.0)
	shape.shape = rectangle
	_entrance.add_child(shape)
	_room.add_child(_entrance)
	_entrance.body_entered.connect(_on_entered)
	_guide = CanvasLayer.new()
	_guide.layer = 96
	add_child(_guide)
	_pointer = Node2D.new()
	_pointer.name = "EntranceBeacon"
	_pointer.draw.connect(_draw_pointer)
	_guide.add_child(_pointer)
	_update_pointer()
	phase = "gate"

## 入口离屏时指向屏外，入屏后双箭头悬停在实际可碰撞入口上方。
func _update_pointer() -> void:
	var screen: Rect2 = get_viewport().get_visible_rect().grow(-32.0)
	var point: Vector2 = _entrance.get_global_transform_with_canvas().origin
	var anchor: Vector2 = point.clamp(screen.position, screen.end)
	var heading: Vector2 = Vector2.DOWN if screen.has_point(point) else anchor.direction_to(point)
	_pointer.rotation = heading.angle()
	_pointer.position = (anchor + heading * (sin(_pulse * 5.0) * 3.0 - (26.0 if screen.has_point(point) else 0.0))).round()

## 暗边保证浅色场地也能辨别方向。
func _draw_pointer() -> void:
	for x: float in [-10.0, 0.0]:
		var points: PackedVector2Array = PackedVector2Array([Vector2(x - 7, -9), Vector2(x, 0), Vector2(x - 7, 9)])
		_pointer.draw_polyline(points, Color("#162e48"), 7.0)
		_pointer.draw_polyline(points, Color("#88efff"), 3.0)

## 队友、支援和战斗期间误触均不能提前进入结尾。
func _on_entered(body: Node) -> void:
	if phase != "gate" or get_tree().paused or body == null or not body.is_in_group("player"):
		return
	var squad: Node = _room.get_node("MainlineSquad")
	if not bool(squad.call("can_exit", body)):
		return
	phase = "fade"
	_start_fade.call_deferred()

## 冻结战场并保留碰撞注册；接下来只有叙事和结尾按钮继续运行。
func _start_fade() -> void:
	_guide.hide()
	Chapter4Rewards.abandon(str(_room.get("loot_key")))
	var squad: Node = _room.get_node("MainlineSquad")
	squad.call("save_party")
	squad.set("cinematic", true)
	for body: Node in _room.find_children("*", "CollisionObject2D", true, false):
		(body as CollisionObject2D).disable_mode = CollisionObject2D.DISABLE_MODE_MAKE_STATIC
	_room.process_mode = Node.PROCESS_MODE_DISABLED
	_overlay = CanvasLayer.new()
	_overlay.name = "CampaignEnding"
	_overlay.layer = 120
	add_child(_overlay)
	_black = ColorRect.new()
	_black.color = Color(0, 0, 0, 0)
	_overlay.add_child(_black)
	_black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade_started = Time.get_ticks_msec()

## 真时间两秒渐黑，黑幕后再播放米莎，不与战后引导抢镜。
func _process(_delta: float) -> void:
	if phase == "gate" and is_instance_valid(_entrance):
		_pulse += _delta
		_update_pointer()
		return
	if phase != "fade" or _black == null:
		return
	var progress: float = clampf(float(Time.get_ticks_msec() - _fade_started) / (FADE_SECONDS * 1000.0), 0.0, 1.0)
	_black.color.a = progress
	if progress >= 1.0:
		phase = "misha"
		_finish_story.call_deferred()

## 米莎完整说完后进入第五层初始房；博士关底直接进入终局房。队伍状态已在渐黑前保存，换房失败才就地显示未完待续。
func _finish_story() -> void:
	if not doctor_ending:
		await (load("res://scene/systems/campaign_dialogue.gd") as Script).call("play_once", _room, "chapter4_ending")
		if not is_inside_tree():
			return
		GameState.current_level_index += 1
	phase = "floor5"
	get_tree().paused = false
	if preload("res://scene/world/room_transition.gd").go(FINALE_ROOM if doctor_ending else FLOOR5_START) != OK:
		push_error("Finale could not open the next room")
		show_to_be_continued()

## 黑幕上显示TO BE CONTINUED与行动档案入口；第五层初始房出口直接调用，未经渐黑时先冻结房间。
func show_to_be_continued() -> void:
	if phase == "continued":
		return
	if _overlay == null:
		var squad: Node = _room.get_node_or_null("MainlineSquad")
		if squad != null:
			squad.call("save_party")
			squad.set("cinematic", true)
		_room.process_mode = Node.PROCESS_MODE_DISABLED
		_overlay = CanvasLayer.new()
		_overlay.name = "CampaignEnding"
		_overlay.layer = 120
		add_child(_overlay)
		_black = ColorRect.new()
		_black.color = Color.BLACK
		_overlay.add_child(_black)
		_black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	phase = "continued"
	var center: CenterContainer = CenterContainer.new()
	_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 28)
	center.add_child(column)
	var title: Label = Label.new()
	title.name = "ToBeContinued"
	title.text = "TO BE CONTINUED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", preload("res://resources/font/IPix.ttf"))
	title.add_theme_font_size_override("font_size", 38)
	column.add_child(title)
	var restart: Button = Button.new()
	restart.name = "OpenSummary"
	restart.text = "查看行动档案"
	restart.add_theme_font_override("font", preload("res://resources/font/IPix.ttf"))
	restart.add_theme_font_size_override("font_size", 18)
	restart.pressed.connect(_restart)
	column.add_child(restart)
	restart.grab_focus()

## 黑屏后屏蔽战斗输入；未完待续仍支持键盘确认重新开局。
func _input(event: InputEvent) -> void:
	if phase not in ["fade", "misha", "continued"]:
		return
	if phase == "continued":
		if event is InputEventMouse:
			return
		if event.is_action_pressed("ui_accept"):
			_restart()
	## 重新开局可能已立即换场，离树后不再访问视口。
	if is_inside_tree():
		get_viewport().set_input_as_handled()

## 通关：生成胜利档案、删除本局存档并清空成长与剧情标记，进入结算画面（可再来一局）。
func _restart() -> void:
	if phase == "summary":
		return
	phase = "summary"
	get_tree().paused = false
	get_node("/root/SaveManager").call("end_run", true)
