## ===== 暂停菜单：继续游戏 / 设置 / 返回标题 =====
## 通用房间 UI（ui.gd）与初始房（tutorial.gd）共用；打开时暂停整棵树，本层始终处理输入。
## 返回标题后可从最近一次入房自动存档继续。
extends CanvasLayer

signal resume_requested ## 玩家选择继续（按钮或 Esc），由宿主决定如何恢复。

var _dim: ColorRect = null
var _paper: PanelContainer = null ## 菜单外层的作战简报纸面
var _menu: VBoxContainer = null
var _settings: PanelContainer = null


func _ready() -> void:
	layer = 60
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_dim = ColorRect.new()
	_dim.color = Color(0.0, 0.0, 0.0, 0.62)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_dim)
	_dim.hidden.connect(_on_dim_hidden)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_paper = PanelContainer.new()
	_paper.name = "PausePaper"
	_paper.add_theme_stylebox_override("panel", MenuStyle.paper_panel())
	_paper.custom_minimum_size = Vector2(460, 0) ## 残纸焦边较宽，过窄时焦痕会压到正文
	center.add_child(_paper)
	_menu = VBoxContainer.new()
	_menu.name = "PauseMenu"
	_menu.add_theme_constant_override("separation", 10)
	_paper.add_child(_menu)
	var title: Label = MenuStyle.label("暂停", 34, MenuStyle.PAPER_INK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_menu.add_child(title)
	for entry: Array in [["继续游戏", _request_resume], ["设置", _open_settings], ["返回标题", _return_to_title]]:
		var button: Button = MenuStyle.paper_button(str(entry[0]), 22)
		button.name = "Pause_" + str(entry[0])
		button.pressed.connect(entry[1] as Callable)
		_menu.add_child(button)
	var hint: Label = MenuStyle.label("返回标题后，可从最近一次入房检查点继续", 13, MenuStyle.PAPER_INK_DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_menu.add_child(hint)
	MenuStyle.wear_ink(_paper)
	var settings_center: CenterContainer = CenterContainer.new()
	settings_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	settings_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(settings_center)
	_settings = (load("res://scene/ui/settings_menu.gd") as Script).new() as PanelContainer
	_settings.name = "PauseSettings"
	settings_center.add_child(_settings)
	_settings.hide()
	_settings.connect("closed", _on_settings_closed)


## 淡出结束后收起整层，重入时旧补间已取消。
func _on_dim_hidden() -> void:
	visible = false


## 逻辑暂停状态与退出动画分离。
func is_open() -> bool:
	return visible and MenuStyle.Motion.active(_dim)


## 打开菜单并暂停整棵树。
func open() -> void:
	visible = true
	MenuStyle.Motion.enter(_dim)
	MenuStyle.Motion.enter(_paper)
	_settings.hide()
	get_tree().paused = true
	MenuStyle.focus_later((_menu.get_node("Pause_继续游戏") as Button))


## 关闭菜单并解除暂停。
func close() -> void:
	MenuStyle.Motion.leave(_dim)
	MenuStyle.Motion.leave(_paper)
	MenuStyle.Motion.leave(_settings)
	get_tree().paused = false


func _request_resume() -> void:
	resume_requested.emit()


func _open_settings() -> void:
	MenuStyle.Motion.leave(_paper)
	MenuStyle.Motion.enter(_settings)
	_settings.call("focus_first")


func _on_settings_closed() -> void:
	MenuStyle.Motion.enter(_paper)
	MenuStyle.focus_later((_menu.get_node("Pause_设置") as Button))


func _return_to_title() -> void:
	get_tree().paused = false
	get_node("/root/SaveManager").call("return_to_title")


## 菜单打开时 Esc = 继续（设置面板打开时由设置面板先处理 Esc）。
func _unhandled_input(event: InputEvent) -> void:
	if is_open() and not MenuStyle.Motion.active(_settings) and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		resume_requested.emit()
