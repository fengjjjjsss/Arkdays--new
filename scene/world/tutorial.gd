extends Node2D
class_name TutorialRoom

## 初始房：瓦片教学房间。由开始界面"新游戏"进入，直接显示房间标题与章首对白；
## 地板上小像素文字提示操作；右侧红门进入第一关 map0。

## 出口触发半径（px）
const EXIT_RANGE := 42.0
## 红门出口世界坐标（右侧 cell(18,7) 中心）
const EXIT_POS := Vector2(296, 120)
## 像素字体（细笔画）
const PIXEL_FONT: Font = preload("res://resources/font/IPix.ttf")
## 新号开局奖励房：W 在这里引导挑选惊喜I
const NEWCOMER_REWARD: String = "res://scene/floor1/floor1_tutorial_reward.tscn"

@onready var _player: Player = $Player

var _intro_playing: bool = true ## 房间标题和开场对白期间不接受角色操作。
var _pause: CanvasLayer = null ## 暂停菜单（与战斗房共用 scene/ui/pause_menu.gd）。


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var am: Node = get_node_or_null("/root/AudioManager")
	if am != null and am.has_method("play_campaign_bgm"):
		am.call("play_campaign_bgm", self, "main")
	_build_floor_hints()
	_build_exit_hint()
	_pause = (load("res://scene/ui/pause_menu.gd") as Script).new() as CanvasLayer
	_pause.name = "PauseScreen"
	add_child(_pause)
	_pause.connect("resume_requested", func() -> void: _pause.call("close"))
	# 开屏已移到独立开始界面（scene/title_screen.tscn）；等瓦片铺好直接播放房间标题
	_player.process_mode = Node.PROCESS_MODE_DISABLED
	await get_tree().physics_frame
	await get_tree().physics_frame
	_begin_room()


func _physics_process(_delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		return
	if not _intro_playing:
		_check_exit()


## Esc 打开暂停菜单（菜单打开后由菜单自己处理 Esc）。
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not get_tree().paused and not bool(_pause.call("is_open")):
		get_viewport().set_input_as_handled()
		_pause.call("open")


## 进入初始房：锁住角色，显示"初始房"白字，之后接章首对白。
func _begin_room() -> void:
	if not is_inside_tree():
		return
	get_tree().paused = false
	_player.process_mode = Node.PROCESS_MODE_DISABLED
	_show_level_intro()


## 出口检测：玩家走进红门区域 → 满血进入下一房；新号先进初次补给奖励房，
## 本存档已击败过庞贝则直接进入本局抽到的平行图（0-1 / 0-2）。
func _check_exit() -> void:
	if _player.global_position.distance_to(EXIT_POS) > EXIT_RANGE:
		return
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.set("current_level_index", 1 if _veteran() else 0)
		gs.set("player_hp", -1)
		gs.set("player_shield", 0)
	preload("res://scene/world/room_transition.gd").go(NEWCOMER_REWARD if not _veteran() else _first_battle_path())


## 本存档已首次击败庞贝：开局自带惊喜I，不再经过初次补给奖励房。
func _veteran() -> bool:
	var saves: Node = get_node_or_null("/root/SaveManager")
	return saves != null and bool(saves.call("veteran_start"))


## 出口目标：本局抽到的平行图（虫虫游乐场／旋转木马，本局只抽一次）。
func _first_battle_path() -> String:
	if GameState.floor1_parallel_path.is_empty():
		GameState.floor1_parallel_path = "res://scene/floor1/floor1_%d.tscn" % randi_range(1, 2)
	return GameState.floor1_parallel_path


## 地板小像素文字提示（IPix 细笔画字体，铺在地板上）
func _build_floor_hints() -> void:
	var move_label: Label = _make_floor_label(Vector2(96, 64), "WASD / 左摇杆  移动")
	add_child(move_label)
	var shoot_label: Label = _make_floor_label(Vector2(96, 88), "↑ ↓ ← → / 右摇杆  射击")
	add_child(shoot_label)
	var panel_label: Label = _make_floor_label(Vector2(96, 112), "按住 B  查看角色面板")
	add_child(panel_label)


## 出口小提示（红门上方）
func _build_exit_hint() -> void:
	var target: String = _first_battle_path().get_file().get_basename().trim_prefix("floor1_")
	var text: String = "出口 → 0-" + target if _veteran() else "出口 → 初次补给"
	var exit_label: Label = _make_floor_label(EXIT_POS + Vector2(0, -30), text, Color(0.6, 1.0, 0.7))
	add_child(exit_label)


## 地板文字标签：小字号像素字体（细笔画）、带描边
func _make_floor_label(pos: Vector2, text: String, color: Color = Color.WHITE) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.position = pos - Vector2(0, 8)
	l.add_theme_font_override("font", PIXEL_FONT)
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0.1, 0.1, 0.2, 1.0))
	l.add_theme_constant_override("outline_size", 5)
	l.z_index = 3
	return l


## 进入房间：全屏白字"初始房"（淡入淡出）
func _show_level_intro() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	var label: Label = Label.new()
	label.text = "初始房"
	label.add_theme_font_override("font", PIXEL_FONT)
	label.add_theme_font_size_override("font_size", 72)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_color_override("font_outline_color", Color(0.1, 0.1, 0.2, 1))
	label.add_theme_constant_override("outline_size", 8)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(label)
	label.modulate.a = 0.0
	var tw: Tween = create_tween()
	tw.tween_property(label, "modulate:a", 1.0, 0.4)
	tw.tween_interval(1.4)
	tw.tween_property(label, "modulate:a", 0.0, 0.7)
	tw.tween_callback(_finish_intro.bind(layer))

## 标题完全消失后恢复玩家，并由既有对白组件安全接续章首剧情。
func _finish_intro(layer: CanvasLayer) -> void:
	layer.queue_free()
	_player.process_mode = Node.PROCESS_MODE_INHERIT
	await (load("res://scene/systems/campaign_dialogue.gd") as Script).call("play_once", self, "floor1_intro")
	if is_inside_tree():
		_intro_playing = false
		AudioManager.play_campaign_bgm(self)
