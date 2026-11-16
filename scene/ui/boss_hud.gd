## =============================================================================
## boss_hud.gd — Boss 顶部血条（碎骨与庞贝共用同一实现）
## =============================================================================
## 为什么抽出来：两个 Boss 各写一套血条时，"统一 UI"必然逐次漂移（字体、字号、
## 配色、尺寸、位置、阶段名格式）。这里把规格固化一次：
##   CanvasLayer(layer 8) → VBoxContainer(锚居中, ±160, top 12~46, separation 4)
##   → Label(IPix 16px, #FFFF59) + ProgressBar(320×8, 不显示百分比)
## 全部 mouse_filter = IGNORE，不抢输入。
##
## 【阶段名不能用 _boss_phase】庞贝把 `_try_switch_boss_phase()` 覆写成 `pass`
## （它的移动是评分制），所以 `_boss_phase` 恒为 0，`phase_hp_thresholds` 在它身上
## 是"死数据"。因此本脚本自己按阈值算阶段下标，两个 Boss 都能正确显示阶段名。
##
## 【循环 Tween 的坑】低血闪红是一个 `set_loops()` 的 Tween，目标是自己创建的
## ProgressBar。目标随本节点释放时 Godot 会自动 kill 绑定在创建者上的 Tween，
## 但显式 `kill()` 更稳（release 包对"目标已释放的循环 Tween"没有保护）。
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
var _low_hp_tween: Tween = null
var _ultimate_panel: VBoxContainer = null ## 只在接入技能时钟的战斗中显示。
var _ultimate_bars: Array[ProgressBar] = []
var _ultimate_labels: Array[Label] = []
var _ultimate_charge_style: StyleBoxFlat = null
var _ultimate_active_style: StyleBoxFlat = null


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
	_bar.show_percentage = false
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(_bar)

	refresh()


## 将整组控件上下平移，用于多条独立Boss血条和接管共存。
func set_top_offset(top: float) -> void:
	var panel: VBoxContainer = _bar.get_parent() as VBoxContainer
	var shift: float = top - panel.offset_top
	if not is_zero_approx(shift):
		panel.position.y += shift


## 按当前血量刷新名字与血条（只在初始化与受击时调用，别放 _physics_process）
func refresh() -> void:
	if _bar == null or _title == null or _enemy == null or not is_instance_valid(_enemy):
		return
	if _enemy.config == null:
		return
	var maximum: int = maxi(_enemy.max_hp, 1)
	_bar.max_value = float(maximum)
	_bar.value = float(_enemy.current_hp)
	# 只显示名字 + 整数数值（向上取整，内部仍按浮点结算），不显示阶段名
	var shown: int = ceili(float(_enemy.current_hp))
	_title.text = "%s   %d / %d" % [_enemy.config.display_name, shown, maximum]
	if float(_enemy.current_hp) / float(maximum) <= LOW_HP_RATIO:
		_start_low_hp_tween()
	if _enemy.has_method("ultimate_meter"):
		set_ultimate_meter(0, _enemy.call("ultimate_meter") as Vector2)


## 大招条以真实剩余时间为基准，释放后先快后慢回缩，结束时归零。
func set_ultimate_meter(index: int, meter: Vector2, caption: String = "") -> void:
	if meter.x < 0.0 and index >= _ultimate_bars.size():
		return
	while index >= _ultimate_bars.size():
		_add_ultimate_row()
	var bar: ProgressBar = _ultimate_bars[index]
	(bar.get_parent() as HBoxContainer).visible = meter.x >= 0.0
	_ultimate_labels[index].text = caption
	_ultimate_labels[index].visible = not caption.is_empty()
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
	var label: Label = Label.new()
	label.custom_minimum_size.x = 28.0
	label.add_theme_font_override("font", PIXEL_FONT)
	label.add_theme_font_size_override("font_size", 12)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(label)
	_ultimate_labels.append(label)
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


func _start_low_hp_tween() -> void:
	if _low_hp_tween != null or _bar == null:
		return
	_low_hp_tween = create_tween().set_loops()
	_low_hp_tween.tween_property(_bar, "modulate", LOW_HP_COLOR, 0.35)
	_low_hp_tween.tween_property(_bar, "modulate", Color.WHITE, 0.35)


func stop_low_hp_tween() -> void:
	if _low_hp_tween != null:
		_low_hp_tween.kill()
		_low_hp_tween = null


## 与 Boss 同生命周期：退出时收干净循环 Tween
func _exit_tree() -> void:
	stop_low_hp_tween()
