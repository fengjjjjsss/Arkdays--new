## ===== 设置面板：开始界面与暂停菜单共用 =====
## 两页：通用（音乐/音效音量、特效质量、全屏、垂直同步）与键位（逐项改键、恢复默认）。
## 暂停时也要能操作，所以整块 PROCESS_MODE_ALWAYS；Esc 或"返回"关闭并发出 closed。
extends PanelContainer

signal closed

var _tabs: TabContainer = null
var _music: HSlider = null
var _sfx: HSlider = null
var _music_value: Label = null
var _sfx_value: Label = null
var _quality: OptionButton = null
var _fullscreen: CheckButton = null
var _vsync: CheckButton = null
var _key_buttons: Dictionary = {} ## action -> Button
var _conflict_label: Label = null
var _listening_action: String = "" ## 正在等待新按键的动作。


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = MenuStyle.paper_theme()
	custom_minimum_size = Vector2(760.0, 560.0)
	add_theme_stylebox_override("panel", MenuStyle.paper_panel())
	_build()
	MenuStyle.wear_ink(self)
	_settings().settings_changed.connect(_refresh)
	_refresh()


func _settings() -> Node:
	return get_node("/root/GameSettings")


## 打开时把焦点放到第一项，键盘/手柄可直接操作。
func focus_first() -> void:
	_tabs.current_tab = 0
	MenuStyle.focus_later(_music)


func _build() -> void:
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	add_child(column)
	var title: Label = Label.new()
	title.text = "设置"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 34)
	column.add_child(title)
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_tabs)
	_tabs.add_child(_build_general())
	_tabs.add_child(_build_keys())
	_tabs.set_tab_title(0, "通用")
	_tabs.set_tab_title(1, "键位")
	_tabs.tab_changed.connect(_on_tab_changed)
	var back: Button = MenuStyle.paper_button("返回", 22)
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back.pressed.connect(_close)
	column.add_child(back)


## 同步切换可交互页，再展开新内容。
func _on_tab_changed(index: int) -> void:
	MenuStyle.Motion.swap(_tabs.get_tab_control(index))


func _build_general() -> Control:
	var grid: GridContainer = GridContainer.new()
	grid.name = "General"
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 14)
	_music = _slider()
	_music_value = Label.new()
	_music.value_changed.connect(func(value: float) -> void:
		_settings().call("set_music_volume", value / 100.0))
	_add_row(grid, "音乐音量", _music, _music_value)
	_sfx = _slider()
	_sfx_value = Label.new()
	_sfx.value_changed.connect(func(value: float) -> void:
		_settings().call("set_sfx_volume", value / 100.0))
	_add_row(grid, "音效音量", _sfx, _sfx_value)
	_quality = OptionButton.new()
	for quality_name: String in ["高", "中", "低"]:
		_quality.add_item(quality_name)
	_quality.item_selected.connect(func(index: int) -> void:
		_settings().call("set_fx_quality", index))
	_add_row(grid, "特效质量", _quality, _hint("影响爆炸与法术粒子数量"))
	_fullscreen = CheckButton.new()
	_fullscreen.toggled.connect(func(on: bool) -> void:
		_settings().call("set_fullscreen", on))
	_add_row(grid, "全屏显示", _fullscreen, _hint("F11 / Alt+Enter 也可切换"))
	_vsync = CheckButton.new()
	_vsync.toggled.connect(func(on: bool) -> void:
		_settings().call("set_vsync", on))
	_add_row(grid, "垂直同步", _vsync, _hint(""))
	var margin: MarginContainer = _margin(grid)
	margin.name = "通用"
	return margin


func _build_keys() -> Control:
	var outer: VBoxContainer = VBoxContainer.new()
	outer.add_theme_constant_override("separation", 6)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0.0, 270.0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	outer.add_child(scroll)
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 4)
	scroll.add_child(grid)
	for pair: Array in _settings().call("rebindable_actions") as Array:
		var action: String = str(pair[0])
		var label: Label = Label.new()
		label.text = str(pair[1])
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(label)
		var button: Button = MenuStyle.paper_button("", 22)
		button.custom_minimum_size = Vector2(170.0, 36.0)
		button.pressed.connect(_listen.bind(action))
		grid.add_child(button)
		_key_buttons[action] = button
	_conflict_label = Label.new()
	_conflict_label.add_theme_font_size_override("font_size", 13)
	_conflict_label.add_theme_color_override("font_color", MenuStyle.PAPER_ALERT)
	_conflict_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	outer.add_child(_conflict_label)
	var reset: Button = MenuStyle.paper_button("恢复默认键位", 22)
	reset.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	reset.pressed.connect(func() -> void:
		_listening_action = ""
		_settings().call("reset_keys"))
	outer.add_child(reset)
	var margin: MarginContainer = _margin(outer)
	margin.name = "键位"
	return margin


func _slider() -> HSlider:
	var slider: HSlider = HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 5.0
	slider.custom_minimum_size = Vector2(240.0, 24.0)
	return slider


func _hint(text: String) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", MenuStyle.PAPER_INK_DIM)
	return label


func _add_row(grid: GridContainer, title: String, control: Control, tail: Control) -> void:
	var label: Label = Label.new()
	label.text = title
	grid.add_child(label)
	grid.add_child(control)
	grid.add_child(tail)


func _margin(child: Control) -> MarginContainer:
	var margin: MarginContainer = MarginContainer.new()
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 14)
	margin.add_child(child)
	return margin


## 把设置值同步到控件（不触发回写）。
func _refresh() -> void:
	var settings: Node = _settings()
	_music.set_value_no_signal(roundf(float(settings.get("music_volume")) * 100.0))
	_sfx.set_value_no_signal(roundf(float(settings.get("sfx_volume")) * 100.0))
	_music_value.text = "%d%%" % roundi(_music.value)
	_sfx_value.text = "%d%%" % roundi(_sfx.value)
	_quality.select(int(settings.get("fx_quality")))
	_fullscreen.set_pressed_no_signal(bool(settings.call("is_fullscreen")))
	_vsync.set_pressed_no_signal(bool(settings.get("vsync")))
	var conflicts: Array[String] = []
	for action: Variant in _key_buttons.keys():
		var button: Button = _key_buttons[action] as Button
		if str(action) == _listening_action:
			button.text = "按下新按键…"
			continue
		button.text = str(settings.call("key_label", str(action)))
		var clashes: Array = settings.call("conflicts_of", str(action)) as Array
		if not clashes.is_empty():
			conflicts.append("「%s」" % button.text)
	_conflict_label.text = "" if conflicts.is_empty() else "提示：%s 同时绑定了多个动作。" % "、".join(_unique(conflicts))


func _unique(values: Array[String]) -> PackedStringArray:
	var result: PackedStringArray = PackedStringArray()
	for value: String in values:
		if not result.has(value):
			result.append(value)
	return result


func _listen(action: String) -> void:
	_listening_action = action
	_refresh()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not MenuStyle.Motion.active(self):
		return
	if not _listening_action.is_empty():
		if event is InputEventKey and event.pressed and not event.echo:
			var key: InputEventKey = event as InputEventKey
			var action: String = _listening_action
			_listening_action = ""
			if key.keycode != KEY_ESCAPE:
				var code: int = int(key.physical_keycode) if key.physical_keycode != KEY_NONE else int(key.keycode)
				_settings().call("set_action_key", action, code)
			_refresh()
			var button: Button = _key_buttons.get(action) as Button
			if button != null:
				button.grab_focus()
			get_viewport().set_input_as_handled()
		elif event is InputEventMouseButton and event.pressed:
			_listening_action = ""
			_refresh()
		return
	if event.is_action_pressed("ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo and _tabs.get_viewport().gui_get_focus_owner() != null:
		## PageUp / PageDown 在两页之间切换。
		var key_event: InputEventKey = event as InputEventKey
		if key_event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN]:
			_tabs.current_tab = 1 - _tabs.current_tab
			get_viewport().set_input_as_handled()


func _close() -> void:
	_listening_action = ""
	MenuStyle.Motion.leave(self)
	closed.emit()
