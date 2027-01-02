## ===== 菜单动效：暂停、焦点、退出期间输入和快速重开 =====
extends "res://_tools/tests/support/test_harness.gd"


## 等待自动加载完成后再创建真实菜单。
func _initialize() -> void:
	_run.call_deferred()


## 使用真实时间等待，覆盖暂停时的补间。
func _settle() -> void:
	await create_timer(0.22, true, false, true).timeout


## 复现键盘选中、按下、切页以及同帧关闭重开。
func _run() -> void:
	var menu: CanvasLayer = (load("res://scene/ui/pause_menu.gd") as Script).new() as CanvasLayer
	root.add_child(menu)
	var paper: Control = menu.get("_paper") as Control
	var settings: Control = menu.get("_settings") as Control
	var resume: Button = paper.find_child("Pause_继续游戏", true, false) as Button
	var line: ColorRect = resume.get_meta(&"_menu_accent") as ColorRect
	var holder: Control = paper.get_parent() as Control
	menu.call("open")
	check(paused and holder.position.y > 0.0, "paused slide starts below center")
	await _settle()
	check(holder.position.y == 0.0 and is_equal_approx(paper.modulate.a, 1.0), "paper settles while paused")
	check(resume.has_focus() and line.anchor_right > 0.0, "focused button is marked")
	resume.button_down.emit()
	await _settle()
	check(is_equal_approx(line.anchor_right, 1.0), "press expands accent")
	resume.button_up.emit()
	await _settle()
	check(line.anchor_right < 1.0, "release restores accent")
	menu.call("_open_settings")
	check(resume.get_focus_mode_with_override() == Control.FOCUS_NONE, "old page loses focus immediately")
	await _settle()
	check(not paper.visible and settings.visible and paused, "paused settings replaces paper")
	var tabs: TabContainer = settings.get("_tabs") as TabContainer
	tabs.current_tab = 1
	tabs.current_tab = 0
	settings.call("_close")
	await _settle()
	check(not settings.visible and paper.visible and paused, "settings returns to pause")
	menu.call("close")
	check(not paused and not bool(menu.call("is_open")), "resume never awaits animation")
	check(resume.get_mouse_filter_with_override() == Control.MOUSE_FILTER_IGNORE, "closing menu cannot catch clicks")
	menu.call("open")
	await _settle()
	check(menu.visible and paper.visible and resume.has_focus() and paused, "reopen cancels stale close")
	check(holder.position.y == 0.0, "reopen does not accumulate displacement")
	menu.call("close")
	await _settle()
	check(not menu.visible and not paused, "close hides layer")
	var standalone: PanelContainer = PanelContainer.new()
	standalone.position = Vector2(40, 60)
	root.add_child(standalone)
	MenuStyle.Motion.enter(standalone)
	check(standalone.position.y > 60.0, "standalone panel slides in")
	await process_frame
	MenuStyle.Motion.leave(standalone)
	MenuStyle.Motion.enter(standalone)
	await _settle()
	check(standalone.position == Vector2(40, 60), "interrupted slide restores layout")
	standalone.queue_free()
	menu.queue_free()
	await process_frame
	print("MENU_MOTION_CHECKS=%d FAILURES=%d" % [checks, failures])
	quit(1 if failures else 0)
