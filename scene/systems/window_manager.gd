## ===== 跨场景全屏切换：固定逻辑画布，保留窗口状态 =====
extends Node

var _windowed_size: Vector2i = Vector2i(1152, 648) ## 切入全屏之前的窗口尺寸。
var _windowed_position: Vector2i = Vector2i.ZERO ## 切入全屏之前的窗口位置。
var _windowed_mode: Window.Mode = Window.MODE_WINDOWED ## 同时保留最大化状态。

## 暂停和UI覆盖层期间仍接收窗口快捷键。
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_window().min_size = Vector2i(768, 432)

## F11或Alt+Enter仅在首次按下切换，避免按住重复触发。
func _input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	var key: InputEventKey = event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.keycode == KEY_F11 or (key.alt_pressed and key.keycode in [KEY_ENTER, KEY_KP_ENTER]):
		toggle_fullscreen()
		get_viewport().set_input_as_handled()

## 全屏使用桌面分辨率；keep伸缩保留比例、视野与所有UI的逻辑位置。
func toggle_fullscreen() -> void:
	var window: Window = get_window()
	if window.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]:
		window.mode = Window.MODE_WINDOWED
		window.size = _windowed_size
		window.position = _windowed_position
		if _windowed_mode == Window.MODE_MAXIMIZED:
			window.mode = Window.MODE_MAXIMIZED
	else:
		_windowed_size = window.size
		_windowed_position = window.position
		_windowed_mode = window.mode
		window.mode = Window.MODE_FULLSCREEN
