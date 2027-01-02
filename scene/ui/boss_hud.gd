## =============================================================================
## Boss 顶部血条，单人和共享血池共用。专名保留，生命变化和技能时钟用图形表达。
## =============================================================================
extends CanvasLayer
class_name BossHud

## HUD 层号：UI 的 HUD 是 1，关卡名白字是 100
const HUD_LAYER: int = 8
const DEFAULT_TOP: float = 12.0 ## 独立血条的默认上边距。
## 血条尺寸（px）
const BAR_SIZE: Vector2 = Vector2(320.0, 8.0)
## 与第一/二层一致的像素字体与共享主题
const PIXEL_FONT: Font = preload("res://resources/font/IPix.ttf")
const SHARED_THEME: Theme = preload("res://resources/ui/floor2_shared_theme.tres")
## 名字颜色（与第二层 HUD 的浅黄一致）
const TITLE_COLOR: Color = Color(1.0, 1.0, 0.35)
## 低血闪烁阈值（HP 比例）与颜色
const LOW_HP_RATIO: float = 0.3
const LOW_HP_COLOR: Color = Color(1.0, 0.45, 0.35, 1.0)

var _title: Label = null
var _bar: ProgressBar = null
var _enemy: Enemy = null
## 受击残条只覆盖刚刚扣除的区间，与真实生命分开。
var _trail: ColorRect = null
var _hold_left: float = 0.0
var _low_hp_tween: Tween = null
var _ultimate_panel: VBoxContainer = null ## 只在接入技能时钟的战斗中显示。
var _ultimate_bars: Array[ProgressBar] = []
var _ultimate_icons: Array[SkillIcon] = []
var _ultimate_charge_style: StyleBoxFlat = null
var _ultimate_active_style: StyleBoxFlat = null


## 剑刃和盾面按角色选择，双人出场顺序不影响识别。
class SkillIcon extends Control:
	var role: StringName = &""

	## 角色没变时保留已绘制的图形。
	func set_role(value: StringName) -> void:
		if value == role:
			return
		role = value
		visible = not role.is_empty()
		queue_redraw()

	## 斜剑配横挡，盾牌配中脊。轮廓与配色分别对应两人的挥击。
	func _draw() -> void:
		if role == &"chen":
			draw_line(Vector2(3, 10), Vector2(11, 2), Color("1b3041"), 5.0)
			draw_line(Vector2(2, 11), Vector2(11, 2), Color("a8ddff"), 2.0)
			draw_line(Vector2(2, 7), Vector2(6, 11), Color("ffe0a0"), 2.0)
		elif role == &"hoshiguma":
			var edge: PackedVector2Array = PackedVector2Array([Vector2(2, 2), Vector2(12, 2), Vector2(11, 8), Vector2(7, 12), Vector2(3, 8)])
			draw_colored_polygon(edge, Color("19433d"))
			edge.append(edge[0])
			draw_polyline(edge, Color("96efbb"), 2.0)
			draw_line(Vector2(7, 3), Vector2(7, 10), Color("96efbb"), 2.0)


## 建立 HUD 并绑定到一个敌人。标题只显示 Boss 名字（不显示阶段名）。
func setup(enemy: Enemy, hud_name: String) -> void:
	_enemy = enemy
	name = hud_name
	layer = HUD_LAYER
	var panel: VBoxContainer = VBoxContainer.new()
	panel.name = "Panel"
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.offset_left = -160.0
	panel.offset_right = 160.0
	panel.offset_top = DEFAULT_TOP
	panel.offset_bottom = 46.0
	panel.theme = SHARED_THEME
	panel.add_theme_constant_override("separation", 4)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)

	_title = Label.new()
	_title.name = "Title"
	_title.add_theme_font_override("font", PIXEL_FONT)
	_title.add_theme_font_size_override("font_size", 16)
	_title.add_theme_color_override("font_color", TITLE_COLOR)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(_title)

	_bar = ProgressBar.new()
	_bar.name = "Bar"
	_bar.custom_minimum_size = BAR_SIZE
	_bar.step = 0.0
	_bar.show_percentage = false
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(_bar)

	_trail = ColorRect.new()
	_trail.name = "DamageTrail"
	_trail.color = Color("ffe9ae")
	_trail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.add_child(_trail)
	_trail.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_trail.offset_top = 1.0
	_trail.offset_bottom = -1.0
	_trail.hide()
	set_process(false)

	refresh()


## 将整组控件上下平移，用于多条独立Boss血条和接管共存。
func set_top_offset(top: float) -> void:
	var panel: VBoxContainer = _bar.get_parent() as VBoxContainer
	var shift: float = top - panel.offset_top
	if not is_zero_approx(shift):
		panel.position.y += shift


## 从绑定的单位刷新专名、血量和技能时钟。
func refresh() -> void:
	if _bar == null or _title == null or _enemy == null or not is_instance_valid(_enemy):
		return
	if _enemy.config == null:
		return
	show_health(_enemy.config.display_name, _enemy.current_hp, _enemy.max_hp)
	if _enemy.has_method("ultimate_meter"):
		set_ultimate_meter(0, _enemy.call("ultimate_meter") as Vector2)


## 真实血条立即更新。连击只延伸残条，不反复重置停留时间。
func show_health(title: String, health: float, maximum: float) -> void:
	maximum = maxf(maximum, 1.0)
	var new_pool: bool = _title.text != title or _bar.max_value != maximum
	var previous: float = _bar.ratio
	_title.text = title
	_bar.max_value = maximum
	_bar.value = health
	var current: float = _bar.ratio
	if new_pool or current > previous:
		_trail.hide()
		set_process(false)
	elif current < previous:
		if not _trail.visible:
			_trail.set_anchor(SIDE_RIGHT, previous, true)
			_hold_left = 0.085
			_trail.show()
			set_process(true)
		_trail.set_anchor(SIDE_LEFT, current, true)
	if current <= LOW_HP_RATIO:
		_start_low_hp_tween()
	elif _low_hp_tween != null:
		stop_low_hp_tween()


## 短暂停留后缓出收拢，使用最小回收速度让小额伤害也能完整结束。
func _process(delta: float) -> void:
	if _hold_left > 0.0:
		_hold_left = maxf(0.0, _hold_left - delta)
		return
	var gap: float = _trail.anchor_right - _trail.anchor_left
	var edge: float = move_toward(_trail.anchor_right, _trail.anchor_left, maxf(0.24 * delta, gap * (1.0 - exp(-10.0 * delta))))
	_trail.set_anchor(SIDE_RIGHT, edge, true)
	if is_equal_approx(edge, _trail.anchor_left):
		_trail.hide()
		set_process(false)


## 大招条以真实剩余时间为基准，释放后先快后慢回缩，结束时归零。
func set_ultimate_meter(index: int, meter: Vector2, role: StringName = &"") -> void:
	if meter.x < 0.0 and index >= _ultimate_bars.size():
		return
	while index >= _ultimate_bars.size():
		_add_ultimate_row()
	var bar: ProgressBar = _ultimate_bars[index]
	(bar.get_parent() as HBoxContainer).visible = meter.x >= 0.0
	_ultimate_icons[index].set_role(role)
	var ratio: float = clampf(meter.x, 0.0, 1.0)
	var running: bool = meter.y > 0.0
	bar.value = ratio * ratio if running else ratio
	var fill: StyleBoxFlat = _ultimate_active_style if running else _ultimate_charge_style
	if bar.get_theme_stylebox("fill") != fill:
		bar.add_theme_stylebox_override("fill", fill)


## 在共用血条下按需建立紧凑细条，双Boss共血时可各自标明来源。
func _add_ultimate_row() -> void:
	if _ultimate_panel == null:
		_ultimate_panel = VBoxContainer.new()
		_ultimate_panel.name = "UltimateMeters"
		_ultimate_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ultimate_panel.add_theme_constant_override("separation", 2)
		_bar.get_parent().add_child(_ultimate_panel)
		_ultimate_charge_style = StyleBoxFlat.new()
		_ultimate_charge_style.bg_color = Color("#e6be60")
		_ultimate_active_style = StyleBoxFlat.new()
		_ultimate_active_style.bg_color = Color("#7fd0e3")
	var row: HBoxContainer = HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ultimate_panel.add_child(row)
	var icon: SkillIcon = SkillIcon.new()
	icon.custom_minimum_size = Vector2(14, 14)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.hide()
	row.add_child(icon)
	_ultimate_icons.append(icon)
	var bar: ProgressBar = ProgressBar.new()
	bar.custom_minimum_size.y = 5.0
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.max_value = 1.0
	bar.step = 0.0
	bar.add_theme_stylebox_override("background", _bar.get_theme_stylebox("background"))
	row.add_child(bar)
	_ultimate_bars.append(bar)


## 只在跨入低血区时启动一次呼吸效果。
func _start_low_hp_tween() -> void:
	if _low_hp_tween != null or _bar == null:
		return
	_low_hp_tween = create_tween().set_loops()
	_low_hp_tween.tween_property(_bar, "modulate", LOW_HP_COLOR, 0.35)
	_low_hp_tween.tween_property(_bar, "modulate", Color.WHITE, 0.35)


## 治疗或换人时取消低血色调。
func stop_low_hp_tween() -> void:
	if _low_hp_tween != null:
		_low_hp_tween.kill()
		_low_hp_tween = null
		if is_instance_valid(_bar):
			_bar.modulate = Color.WHITE


## 与 Boss 同生命周期：退出时收干净循环 Tween
func _exit_tree() -> void:
	stop_low_hp_tween()
