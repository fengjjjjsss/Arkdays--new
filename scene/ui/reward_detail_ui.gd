## ===== 奖励与只读列表共享：方向导航与旁侧详情 =====
extends RefCounted
class_name RewardDetailUI

## 四档效果颜色：绿、蓝、紫、金。
static func effect_color(level: int) -> Color:
	return [Color("79d591"), Color("71b8ff"), Color("c393ff"), Color("f3ca64")][clampi(level - 1, 0, 3)]

const FLAVOR_COLOR: Color = Color("8f98a3") ## 藏品背景小字的灰色。
const FLAVOR_FONT_SIZE: int = 13 ## 背景小字字号，与暂停菜单提示同为13px（规则正文见 TEXT_FONT_SIZE）。
const TEXT_FONT_SIZE: int = 22 ## 规则正文字号，与暂停菜单按钮同为22px。
const POPUP_WIDTH: float = 360.0 ## 正文最小宽度；22px 字号下保证每行约15字。
const FLAVOR_GAP: int = 8 ## 规则正文与背景小字之间的真实间距。

## 每个宿主只保留一个详情窗，鼠标与键盘共用；flavor 是可选小字，当前藏品与角色效果都不传。
static func attach(host: Control, target: Control, title: String, description: String, color: Color, flavor: String = "") -> void:
	target.focus_mode = Control.FOCUS_ALL
	target.mouse_entered.connect(_show.bind(host, target, title, description, color, flavor))
	target.focus_entered.connect(_show.bind(host, target, title, description, color, flavor))
	target.mouse_exited.connect(_hide.bind(host, target))
	target.focus_exited.connect(_hide.bind(host, target))
	if target is Button:
		(target as Button).pressed.connect(_show.bind(host, target, title, description, color, flavor))

## 生成小窗并限定在当前逻辑画布内；背景小字是独立 Label（纯文本不解析BBCode），空值时隐藏不占位。
static func _show(host: Control, target: Control, title: String, description: String, color: Color, flavor: String = "") -> void:
	if not is_instance_valid(target) or not target.is_visible_in_tree():
		return
	var popup: PanelContainer = host.get_node_or_null("RewardDetailLayer/RewardDetails") as PanelContainer
	if popup == null:
		popup = PanelContainer.new()
		popup.name = "RewardDetails"
		popup.hide()
		popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
		popup.z_index = 100
		var style: StyleBoxFlat = StyleBoxFlat.new()
		## 作战简报风格：纸面窗口旁的墨色便签卡，浅色稀有度/增减益字色在深底上保持可读。
		style.bg_color = Color(MenuStyle.PAPER_INK.r, MenuStyle.PAPER_INK.g, MenuStyle.PAPER_INK.b, 0.98)
		style.set_border_width_all(2)
		style.border_width_left = 6
		style.shadow_color = Color(0, 0, 0, 0.45)
		style.shadow_offset = Vector2(4, 4)
		style.shadow_size = 1
		style.content_margin_left = 12
		style.content_margin_right = 12
		style.content_margin_top = 10
		style.content_margin_bottom = 10
		popup.add_theme_stylebox_override("panel", style)
		var layer: Control = Control.new()
		layer.name = "RewardDetailLayer"
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		host.add_child(layer)
		layer.add_child(popup)
		var body: VBoxContainer = VBoxContainer.new()
		body.name = "Body"
		body.mouse_filter = Control.MOUSE_FILTER_IGNORE
		body.add_theme_constant_override("separation", FLAVOR_GAP)
		popup.add_child(body)
		var label: RichTextLabel = RichTextLabel.new()
		label.name = "Text"
		label.custom_minimum_size.x = POPUP_WIDTH
		label.bbcode_enabled = true
		label.fit_content = true
		label.scroll_active = false
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_font_size_override("normal_font_size", TEXT_FONT_SIZE)
		var font: Font = load(MenuStyle.FONT_PATH) as Font
		if font != null:
			label.add_theme_font_override("normal_font", font)
			label.add_theme_font_override("bold_font", font)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		body.add_child(label)
		var flavor_label: Label = Label.new()
		flavor_label.name = "Flavor"
		flavor_label.custom_minimum_size.x = POPUP_WIDTH
		flavor_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		flavor_label.add_theme_font_size_override("font_size", FLAVOR_FONT_SIZE)
		if font != null:
			flavor_label.add_theme_font_override("font", font)
		flavor_label.add_theme_color_override("font_color", FLAVOR_COLOR)
		flavor_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		body.add_child(flavor_label)
	var text: RichTextLabel = popup.get_node("Body/Text") as RichTextLabel
	text.text = "[color=#%s]%s[/color]\n\n%s" % [color.to_html(false), EffectCatalog.escape_bbcode(title), EffectCatalog.format_description_text(description, title)]
	text.add_theme_color_override("default_color", MenuStyle.PAPER_FACE)
	var flavor_node: Label = popup.get_node("Body/Flavor") as Label
	flavor_node.text = flavor.strip_edges()
	flavor_node.visible = not flavor_node.text.is_empty()
	(popup.get_theme_stylebox("panel") as StyleBoxFlat).border_color = color
	var changed: bool = not popup.has_meta("target") or popup.get_meta("target") != target
	popup.set_meta("target", target)
	popup.reset_size()
	if changed and MenuStyle.Motion.active(popup):
		MenuStyle.Motion.swap(popup)
	elif changed or not MenuStyle.Motion.active(popup):
		MenuStyle.Motion.enter(popup)
	_place.call_deferred(host.get_instance_id(), target.get_instance_id(), popup.get_instance_id())

## 布局完成后优先放在条目右侧，空间不足时放左侧。
static func _place(host_id: int, target_id: int, popup_id: int) -> void:
	var host: Control = instance_from_id(host_id) as Control
	var target: Control = instance_from_id(target_id) as Control
	var popup: PanelContainer = instance_from_id(popup_id) as PanelContainer
	if host == null or target == null or popup == null:
		return
	if target.is_queued_for_deletion() or popup.get_meta("target", null) != target:
		return
	if not host.is_inside_tree() or not target.is_inside_tree() or not popup.is_inside_tree():
		return
	var bounds: Rect2 = host.get_viewport_rect()
	var rect: Rect2 = target.get_global_rect()
	## 用条目最终落点排版，防止滑入期间抢到焦点的说明停在半途。
	var ancestor: Control = target
	while ancestor != null:
		rect.position.y -= MenuStyle.Motion.shift(ancestor)
		if ancestor == host:
			break
		ancestor = ancestor.get_parent_control()
	var point: Vector2 = Vector2(rect.end.x + 10, rect.position.y)
	if point.x + popup.size.x > bounds.end.x - 8:
		point.x = rect.position.x - popup.size.x - 10
	if point.x < 8:
		## 两侧都放不下（居中的宽窗口）：贴在条目下方，下方不够再放上方，至少不遮住当前条目。
		point.x = rect.position.x + 24.0
		point.y = rect.end.y + 6.0
		if point.y + popup.size.y > bounds.end.y - 8:
			point.y = rect.position.y - popup.size.y - 6.0
	point.x = clampf(point.x, 8, maxf(8, bounds.end.x - popup.size.x - 8))
	point.y = clampf(point.y, 8, maxf(8, bounds.end.y - popup.size.y - 8))
	popup.global_position = point + Vector2.DOWN * (MenuStyle.Motion.shift(popup) + MenuStyle.Motion.shift(host))

## 条目退出时只关闭属于自己的说明。
static func _hide(host: Control, target: Control) -> void:
	var popup: Control = host.get_node_or_null("RewardDetailLayer/RewardDetails") as Control
	if popup != null and popup.get_meta("target", null) == target:
		MenuStyle.Motion.leave(popup)

## 清页与关闭页面时主动隐藏说明。
static func hide_details(host: Control) -> void:
	var popup: Control = host.get_node_or_null("RewardDetailLayer/RewardDetails") as Control
	if popup != null:
		MenuStyle.Motion.leave(popup)

## 根据几何方向选择最近可见条目；单列左右也能向前后移动。
static func navigate(host: Control, event: InputEvent, controls: Array[Control]) -> bool:
	var direction: Vector2 = Vector2.ZERO
	if event.is_action_pressed("ui_up"):
		direction = Vector2.UP
	elif event.is_action_pressed("ui_down"):
		direction = Vector2.DOWN
	elif event.is_action_pressed("ui_left"):
		direction = Vector2.LEFT
	elif event.is_action_pressed("ui_right"):
		direction = Vector2.RIGHT
	var accept: bool = event.is_action_pressed("ui_accept")
	if event is InputEventKey:
		accept = accept or (event.pressed and not event.echo and event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE])
	if direction == Vector2.ZERO and not accept:
		return false
	var valid: Array[Control] = []
	for control: Control in controls:
		if is_instance_valid(control) and control.is_visible_in_tree() and not (control is Button and (control as Button).disabled):
			valid.append(control)
	var current: Control = host.get_viewport().gui_get_focus_owner()
	if not valid.is_empty():
		if not valid.has(current):
			valid[0].grab_focus()
		elif accept:
			if current is Button:
				(current as Button).pressed.emit()
		else:
			var best: Control = null
			var distance: float = INF
			var origin: Vector2 = current.get_global_rect().get_center()
			for candidate: Control in valid:
				var offset: Vector2 = candidate.get_global_rect().get_center() - origin
				var forward: float = offset.dot(direction)
				if candidate == current or forward <= 1:
					continue
				var score: float = forward + absf(offset.cross(direction)) * 3.0
				if score < distance:
					distance = score
					best = candidate
			if best == null:
				var step: int = -1 if direction == Vector2.LEFT or direction == Vector2.UP else 1
				best = valid[posmod(valid.find(current) + step, valid.size())]
			best.grab_focus()
	host.get_viewport().set_input_as_handled()
	return true
