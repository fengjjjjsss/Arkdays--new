## ===== 真实窗口全屏、比例、HUD与角色面板验收 =====
## 使用有渲染窗口的Godot运行；不保存截图。
extends SceneTree

var _failures: int = 0
var _checks: int = 0

## autoload初始化后开始，窗口测试不干预其它Godot进程。
func _initialize() -> void:
	_run.call_deferred()

## 汇总断言而不中断协程，任何失败都会返回非零状态。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("WINDOW_DISPLAY_FAIL: " + label)

## 让操作系统窗口事件和实际渲染完成。
func _settle() -> void:
	for index: int in range(8):
		await process_frame

## 输入真实快捷键事件，覆盖暂停与UI抢占时的输入路径。
func _key(code: Key, alt: bool = false, echo: bool = false) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = code
	event.pressed = true
	event.alt_pressed = alt
	event.echo = echo
	Input.parse_input_event(event)
	event = InputEventKey.new()
	event.keycode = code
	event.alt_pressed = alt
	Input.parse_input_event(event)

## 检查逻辑控制边界，不将物理像素和Canvas坐标混用。
func _inside(control: Control, label: String) -> void:
	var bounds: Rect2 = control.get_global_rect()
	_check(bounds.position.x >= -0.1 and bounds.position.y >= -0.1 and bounds.end.x <= 1152.1 and bounds.end.y <= 648.1, label + " within logical canvas: " + str(bounds))

## 保存真实GPU画面，打印物理窗口与逻辑画布尺寸供外部复核。
## 三种宽高比下保持镜头视域，测试暂停全屏与原窗口还原。
func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("WINDOW_DISPLAY requires a rendered Windows window")
		quit(1)
		return
	var manager: Node = root.get_node("WindowManager")
	_check(manager.process_mode == Node.PROCESS_MODE_ALWAYS, "shortcut works while paused")
	_check(root.content_scale_size == Vector2i(1152, 648), "project base canvas")
	_check(root.content_scale_aspect == Window.CONTENT_SCALE_ASPECT_KEEP, "keep aspect ratio")
	_check(root.min_size == Vector2i(768, 432), "minimum window")
	print("WINDOW_API: ", {"engine": Engine.get_version_info(), "window_fullscreen": Window.MODE_FULLSCREEN, "keep": Window.CONTENT_SCALE_ASPECT_KEEP})
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	state.set("kingslayer_unlocked", true)
	state.set("skullshatterer_unlocked", true)
	change_scene_to_file("res://scene/chapter3/chapter3_sandridge.tscn")
	await scene_changed
	await _settle()
	await create_timer(3.4).timeout
	paused = true
	var panel: Node = root.get_node("CharacterPanel")
	panel.set_process(false)
	panel.call("_open")
	var body: Control = panel.get("_panel") as Control
	var hud: Control = current_scene.find_child("PartyHUD", true, false) as Control
	var camera: Camera2D = current_scene.get_node("MainlineSquad").get("_camera") as Camera2D
	var zoom_before: Vector2 = camera.zoom
	_check((panel.call("visible_roles") as Array).size() == 3, "three-role character panel")
	var windows: Array[Vector2i] = [Vector2i(1920, 1080), Vector2i(1920, 1200), Vector2i(2520, 1080), Vector2i(768, 432)]
	var names: Array[String] = ["display_16_9", "display_16_10", "display_ultrawide", "display_minimum"]
	for index: int in range(windows.size()):
		root.mode = Window.MODE_WINDOWED
		root.size = windows[index]
		await _settle()
		_check(root.get_visible_rect().size.is_equal_approx(Vector2(1152, 648)), names[index] + " fixed logical view")
		var stretch: Vector2 = root.get_stretch_transform().get_scale()
		_check(is_equal_approx(stretch.x, stretch.y), names[index] + " uniform scale")
		_check(camera.zoom == zoom_before, names[index] + " unchanged world camera")
		_inside(body, names[index] + " character panel")
		_inside(hud, names[index] + " party HUD")
	root.size = Vector2i(1024, 576)
	root.position = Vector2i(90, 100)
	await _settle()
	var saved_size: Vector2i = root.size
	var saved_position: Vector2i = root.position
	_key(KEY_F11)
	await _settle()
	_check(root.mode == Window.MODE_FULLSCREEN, "F11 enters fullscreen while paused")
	_inside(body, "fullscreen character panel")
	_inside(hud, "fullscreen HUD")
	_check(camera.zoom == zoom_before and root.get_visible_rect().size.is_equal_approx(Vector2(1152, 648)), "fullscreen world view preserved")
	_key(KEY_F11, false, true)
	await _settle()
	_check(root.mode == Window.MODE_FULLSCREEN, "repeat key does not toggle")
	_key(KEY_ENTER, true)
	await _settle()
	_check(root.mode == Window.MODE_WINDOWED, "AltEnter exits fullscreen")
	_check(root.size == saved_size, "previous window size restored")
	_check(root.position.distance_to(saved_position) <= 2.0, "previous window position restored")
	root.mode = Window.MODE_MAXIMIZED
	await _settle()
	_key(KEY_ENTER, true)
	await _settle()
	_check(root.mode == Window.MODE_FULLSCREEN, "AltEnter enters fullscreen from maximized")
	_key(KEY_F11)
	await _settle()
	_check(root.mode == Window.MODE_MAXIMIZED, "previous maximized state restored")
	panel.call("_close")
	paused = false
	print("WINDOW_DISPLAY_PASS: checks=", _checks, " failures=", _failures)
	quit(0 if _failures == 0 else 1)
