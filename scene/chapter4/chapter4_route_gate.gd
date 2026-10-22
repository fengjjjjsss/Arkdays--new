## ===== 第四章路线出口：沿用荧光信标与主控判定 =====
extends "res://scene/world/level_gate.gd"
var option_id: String = "" ## 路线候选的唯一地图编号。
var _option_title: String = "" ## 区域类别在实际出口下方显示。
var _title_label: Label = null ## 世界空间标签。

## 基础出口建立后添加地图选项标记。
func _ready() -> void:
	super._ready()
	_title_label = Label.new()
	_title_label.position = Vector2(-70, 22)
	_title_label.size = Vector2(140, 20)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_override(&"font", preload("res://resources/font/IPix.ttf"))
	_title_label.add_theme_font_size_override(&"font_size", 10)
	add_child(_title_label)
	_title_label.text = _option_title
	_title_label.hide()

## 更新区域类别文字，选项身份与原始地图名仍由固定路线保存。
func set_option_title(value: String) -> void:
	_option_title = (preload("res://scene/world/room_presentation.gd") as Script).title_without_number(value)
	if _title_label != null:
		_title_label.text = _option_title

## 开门时显示明确的下一房地图选项。
func activate() -> void:
	if option_id.is_empty():
		return
	super.activate()
	if _title_label != null:
		_title_label.show()

## 关门时同步隐藏选项标签。
func deactivate() -> void:
	super.deactivate()
	if _title_label != null:
		_title_label.hide()

## 不自动推进固定关卡序号，交给房间原子提交路线选择。
func _try_transition(body: Node) -> void:
	if gate_active and not option_id.is_empty():
		get_parent().call("take_exit", option_id, body)
