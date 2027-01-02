## ===== 公共菜单动效：逻辑立即切换，视觉按实时时间收尾 =====
extends RefCounted

const TRACK: StringName = &"_menu_motion"
const CLOSING: StringName = &"_menu_closing"
const ACCENT: StringName = &"_menu_accent"


## 在暂停与慢动作期间使用真实时间；重入时撤销旧的完成回调。
static func _replace(control: Control) -> Tween:
	var previous: Tween = control.get_meta(TRACK) as Tween if control.has_meta(TRACK) else null
	if previous != null and previous.is_valid():
		previous.kill()
	var tween: Tween = control.create_tween()
	tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_ignore_time_scale(true)
	tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	control.set_meta(TRACK, tween)
	return tween


## 退出阶段仍绘制面板，但输入和逻辑已交给下一页。
static func active(panel: Control) -> bool:
	return panel.visible and not panel.has_meta(CLOSING)


## 恢复原有递归输入配置，保留各按钮独立的禁用和焦点策略。
static func _restore(panel: Control) -> void:
	if panel.has_meta(CLOSING):
		var behavior: Vector2i = panel.get_meta(CLOSING)
		panel.mouse_behavior_recursive = behavior.x
		panel.focus_behavior_recursive = behavior.y
		panel.remove_meta(CLOSING)


## 绝对定位的窗口重算布局时，保留尚未走完的滑入距离。
static func shift(control: Control) -> float:
	return float(control.get_meta(&"_menu_shift", 0.0))


## 独立窗口直接滑入，居中面板平移宿主；其他布局容器内的页面只做展开。
## 全屏遮罩只淡入，滑入期间不会在屏幕边缘留下可点击的缝隙。
static func _reveal(progress: float, panel: Control, distance: float) -> void:
	panel.modulate.a = progress
	var holder: Control = panel.get_parent() as CenterContainer
	if holder == null and not panel.get_parent() is Container and not panel is ColorRect and panel.anchor_bottom - panel.anchor_top < 1.0:
		holder = panel
	if holder != null and (holder == panel or holder.get_child_count() == 1):
		var offset: float = roundf((1.0 - progress) * distance)
		holder.position.y += offset - shift(holder)
		holder.set_meta(&"_menu_shift", offset)
	elif panel is Container:
		panel.pivot_offset = panel.size * 0.5
		panel.scale = Vector2(1.0, lerpf(0.965, 1.0, progress))


## 首次打开或反转尚未结束的退出，直接从当前进度继续。
static func enter(panel: Control) -> void:
	var start: float = panel.modulate.a if panel.has_meta(CLOSING) else 0.0
	_restore(panel)
	panel.show()
	_reveal(start, panel, 18.0)
	_replace(panel).tween_method(_reveal.bind(panel, 18.0), start, 1.0, 0.15)


## 已经显示的面板换页时保留大半亮度，减少连续翻页的闪烁。
static func swap(page: Control) -> void:
	_restore(page)
	_reveal(0.55, page, 22.0)
	_replace(page).tween_method(_reveal.bind(page, 22.0), 0.55, 1.0, 0.11)


## 收尾仅隐藏本控件，暂停所有权与游戏流程仍由调用者同步管理。
static func leave(panel: Control) -> void:
	if not active(panel):
		return
	panel.set_meta(CLOSING, Vector2i(panel.mouse_behavior_recursive, panel.focus_behavior_recursive))
	panel.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	panel.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	var tween: Tween = _replace(panel)
	tween.tween_property(panel, "modulate:a", 0.0, 0.085).set_trans(Tween.TRANS_QUAD)
	tween.tween_callback(_finish.bind(panel))


## 在隐藏状态下还原控件，避免下次显示时累积位移。
static func _finish(panel: Control) -> void:
	panel.hide()
	_restore(panel)
	_reveal(1.0, panel, 0.0)


## 金色短线跟随悬停与焦点；内部子节点不参与宿主的列表遍历。
static func watch(button: Button) -> void:
	if button.has_meta(ACCENT):
		return
	var line: ColorRect = ColorRect.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.color = Color("f2cc65")
	button.add_child(line, false, Node.INTERNAL_MODE_BACK)
	line.anchor_top = 1.0
	line.anchor_bottom = 1.0
	line.offset_top = -4.0
	line.offset_bottom = -2.0
	button.set_meta(ACCENT, line)
	for event: Signal in [button.mouse_entered, button.mouse_exited, button.focus_entered, button.focus_exited, button.button_up, button.visibility_changed]:
		event.connect(_highlight.bind(button, line, false))
	button.button_down.connect(_highlight.bind(button, line, true))


## 按下时将短线迅速拉满并加粗，不改按钮尺寸、命中区与稀有度颜色。
static func _highlight(button: Button, line: ColorRect, down: bool) -> void:
	if not button.is_inside_tree():
		return
	var on: bool = button.is_visible_in_tree() and not button.disabled and (down or button.has_focus() or button.is_hovered())
	if not on and line.anchor_right == 0.0 and not line.has_meta(TRACK):
		return
	var width: float = 1.0 if down else (0.42 if on else 0.0)
	var duration: float = 0.045 if down else 0.105
	var tween: Tween = _replace(line).set_parallel()
	tween.tween_property(line, "anchor_right", width, duration)
	tween.tween_property(line, "offset_top", -6.0 if down else -4.0, duration)
