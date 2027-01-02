## ===== 角色面板：按住 B 查看已入队角色的属性与已拥有效果 =====
## 用户口径（2026-10-06 二次修订）：
##   * **按住期间一直显示**——用逐帧轮询按键状态，而不是只在"按下/松开"事件里开关
##     （松开事件丢失、窗口失焦、暂停等情况都不会把它关掉）；
##   * **从初始房就能看**：注册为 autoload，任何房间都自带，不依赖某个场景挂载；
##   * **没入队的角色不留位置**（不显示"未入队"占位）；
##   * 每列结构：头像 → 角色名 → 六行两列属性（生命/护盾上限、防御/技能储备、攻击力/攻击倍率、
##     攻速/技能cd、暴击率/暴击倍率）→ 已获得效果（**一个效果名一行**、不带括号、没有就留空）。
##
## 纯只读覆盖层：不暂停、不改任何玩法状态；键鼠按住 B、手柄按住 BACK(select)。
extends CanvasLayer

const HOLD_KEY: Key = KEY_B
const PAD_BUTTON: int = JOY_BUTTON_BACK
const PORTRAITS: Script = preload("res://scene/ui/squad_portraits.gd")
const ROLE_ORDER: Array[String] = ["w", "kingslayer", "skull"]
const COLUMN_WIDTH: float = 230.0
const PAPER_PAD_X: float = 108.0 ## 纸面左右内容边距之和（MenuStyle.paper_panel）
const PAPER_PAD_Y: float = 116.0 ## 纸面上下内容边距之和
const AVATAR_SIZE: int = 48
const REFRESH_INTERVAL: float = 0.25 ## 打开状态下刷新数值的间隔
const EFFECT_LIST_HEIGHT: float = 176.0

## 六行两列的属性标签顺序（左、右交替，与用户给的示例一致）。
const STAT_ROWS: Array[Array] = [
	["hp", "shield_max"],
	["defense", "capacity"],
	["attack", "damage_scale"],
	["fire_rate", "skill_cd"],
	["crit_chance", "crit_damage"],
	["magic_resistance"],
]
const STAT_LABELS: Dictionary = {
	"hp": "生命",
	"shield_max": "护盾上限",
	"defense": "防御",
	"magic_resistance": "法抗",
	"capacity": "技能储备",
	"attack": "攻击力",
	"damage_scale": "攻击倍率",
	"fire_rate": "攻速",
	"skill_cd": "技能cd",
	"crit_chance": "暴击率",
	"crit_damage": "暴击倍率",
}

var _panel: PanelContainer = null
var _row: HBoxContainer = null
var _columns: Dictionary = {} ## role -> {column, name, portrait, stats: Dictionary, effects: VBoxContainer}
var _visible: bool = false
var _detail_text: String = "" ## 兼容详情查询；实际说明由共享悬浮小窗展示。
var _collectibles_grid: GridContainer = null
var _collectibles_signature: String = ""
var _entry_controls: Array[Control] = [] ## 方向键导航的只读效果与藏品条目。
var _effects_signature: Dictionary = {}
var _refresh_left: float = 0.0
var _crisis_label: Label = null ## 面板顶部的本局危机等级。


func _ready() -> void:
	layer = 9
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()


func _process(delta: float) -> void:
	if _title_playing():
		if _visible:
			_close()
		return
	## 轮询按住状态：这是"按着 B 面板还会消失"的根因修复（不再依赖松开事件）
	var held: bool = Input.is_action_pressed("character_panel") or Input.is_joy_button_pressed(0, PAD_BUTTON)
	if held and not _visible:
		_open()
	elif not held and _visible:
		_close()
	if not _visible:
		return
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_refresh_left = REFRESH_INTERVAL
		_refresh()


## 只读面板打开时方向键导航，确认仅展示详情，不授予或消费奖励。
func _input(event: InputEvent) -> void:
	if not _visible or _panel == null or _title_playing():
		return
	var detail_ui: Script = load("res://scene/ui/reward_detail_ui.gd") as Script
	detail_ui.call("navigate", _panel, event, _entry_controls)


func _notification(what: int) -> void:
	## 场景切换/退出时确保不留一个"卡住"的面板
	if what == NOTIFICATION_PREDELETE or what == NOTIFICATION_EXIT_TREE:
		_visible = false


## 面板是否打开（探针/测试用）。
func is_open() -> bool:
	return _visible


## 当前显示的列（只含已入队角色；测试与探针用）。
func visible_roles() -> Array[String]:
	var roles: Array[String] = []
	for role: String in ROLE_ORDER:
		var parts: Dictionary = _columns.get(role, {})
		if parts.is_empty():
			continue
		if (_parts_control(parts) as Control).visible:
			roles.append(role)
	return roles


## 某角色当前显示的属性文本（测试用；key 见 STAT_LABELS）。
func stat_text(role: String, key: String) -> String:
	var parts: Dictionary = _columns.get(role, {})
	var stats: Dictionary = parts.get("stats", {})
	var label: Label = stats.get(key) as Label
	return label.text if label != null else ""


## 某角色当前显示的效果行（测试用）。
func effect_texts(role: String) -> Array[String]:
	var texts: Array[String] = []
	var parts: Dictionary = _columns.get(role, {})
	var box: VBoxContainer = parts.get("effects") as VBoxContainer
	if box == null:
		return texts
	for child: Node in box.get_children():
		if child is Button:
			texts.append((child as Button).text)
		elif child is Label:
			texts.append((child as Label).text)
	return texts


func _parts_control(parts: Dictionary) -> Control:
	return parts.get("column") as Control


func _open() -> void:
	if _panel == null or _title_playing():
		return
	_refresh()
	MenuStyle.Motion.enter(_panel)
	_visible = true
	_refresh_left = REFRESH_INTERVAL
	call_deferred("_focus_first_entry")


## 等待布局完成后把方向焦点移到首个可读条目。
func _focus_first_entry() -> void:
	if not _visible:
		return
	for entry: Control in _entry_controls:
		if is_instance_valid(entry) and entry.is_visible_in_tree():
			entry.grab_focus()
			return


func _close() -> void:
	if _panel != null:
		var detail_ui: Script = load("res://scene/ui/reward_detail_ui.gd") as Script
		detail_ui.call("hide_details", _panel)
		MenuStyle.Motion.leave(_panel)
	_visible = false
	if _panel != null:
		var focused: Control = _panel.get_viewport().gui_get_focus_owner()
		if focused != null and _panel.is_ancestor_of(focused):
			focused.release_focus()


## 组装面板骨架（内容每次刷新时重算）。
func _build() -> void:
	_panel = PanelContainer.new()
	_panel.name = "CharacterPanelBody"
	_panel.visible = false
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.theme = MenuStyle.paper_theme()
	_panel.add_theme_stylebox_override("panel", MenuStyle.paper_panel())
	add_child(_panel)
	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	_panel.add_child(body)
	_crisis_label = Label.new()
	_crisis_label.name = "CrisisLevel"
	_crisis_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_crisis_label.add_theme_font_size_override("font_size", 14)
	body.add_child(_crisis_label)
	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", 10)
	body.add_child(_row)
	for role: String in ROLE_ORDER:
		_row.add_child(_build_column(role))
	var collection_scroll: ScrollContainer = ScrollContainer.new()
	collection_scroll.name = "CollectibleList"
	collection_scroll.custom_minimum_size = Vector2(0.0, 88.0)
	collection_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	collection_scroll.follow_focus = true
	body.add_child(collection_scroll)
	_collectibles_grid = GridContainer.new()
	_collectibles_grid.name = "CollectibleIcons"
	_collectibles_grid.add_theme_constant_override("h_separation", 4)
	_collectibles_grid.add_theme_constant_override("v_separation", 4)
	collection_scroll.add_child(_collectibles_grid)
	_panel.visible = false
	_center_panel()


## 单列：头像 / 角色名 / 六行两列属性 / 效果名列表。
func _build_column(role: String) -> Control:
	var column: VBoxContainer = VBoxContainer.new()
	column.custom_minimum_size = Vector2(COLUMN_WIDTH, 0.0)
	column.add_theme_constant_override("separation", 3)
	var portrait: TextureRect = TextureRect.new()
	portrait.texture = PORTRAITS.call("hud_portrait", _portrait_role(role), AVATAR_SIZE) as Texture2D
	portrait.custom_minimum_size = Vector2(0.0, float(AVATAR_SIZE))
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	portrait.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(portrait)
	var name_label: Label = Label.new()
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.add_theme_font_size_override("font_size", 22)
	column.add_child(name_label)
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 2)
	column.add_child(grid)
	var stats: Dictionary = {}
	for pair: Array in STAT_ROWS:
		for key: Variant in pair:
			var label: Label = Label.new()
			label.add_theme_font_size_override("font_size", 13)
			grid.add_child(label)
			stats[str(key)] = label
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(COLUMN_WIDTH, EFFECT_LIST_HEIGHT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	column.add_child(scroll)
	var effect_box: VBoxContainer = VBoxContainer.new()
	effect_box.add_theme_constant_override("separation", 1)
	effect_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(effect_box)
	_columns[role] = {"column": column, "name": name_label, "portrait": portrait,
		"stats": stats, "effects": effect_box}
	return column


## 头像脚本用的是未归一化的角色键（碎骨是 skullshatterer）。
func _portrait_role(role: String) -> String:
	return "skullshatterer" if role == "skull" else role


## 每次刷新：未入队的列直接隐藏（不留位置），入队的列重算属性与效果名。
func _refresh() -> void:
	var shown: int = 0
	_crisis_label.text = CrisisLevel.label(GameState.crisis_level)
	for role: String in ROLE_ORDER:
		var parts: Dictionary = _columns.get(role, {})
		if parts.is_empty():
			continue
		var column: Control = _parts_control(parts)
		var unlocked: bool = bool(GameState.unlocked_roles().get(role, false))
		column.visible = unlocked
		if not unlocked:
			continue
		shown += 1
		var name_label: Label = parts["name"] as Label
		name_label.text = EffectCatalog.character_name(role)
		var stats: Dictionary = parts["stats"] as Dictionary
		var values: Dictionary = _stat_values(role)
		for key: Variant in values.keys():
			var label: Label = stats.get(str(key)) as Label
			if label != null:
				label.text = "%s %s" % [str(STAT_LABELS.get(str(key), str(key))), str(values[key])]
		_rebuild_effects(parts["effects"] as VBoxContainer, role)
	_rebuild_collectibles()
	_refresh_navigation()
	MenuStyle.wear_ink(_panel)
	_center_panel(shown)


## 面板居中：列数变化时重新按内容宽度定位（隐藏的列不占位）。
func _center_panel(shown: int = 0) -> void:
	if _panel == null:
		return
	var count: int = shown if shown > 0 else _columns.size()
	var width: float = COLUMN_WIDTH * float(maxi(count, 1)) + 10.0 * float(maxi(count - 1, 0)) + PAPER_PAD_X
	var height: float = float(AVATAR_SIZE) + EFFECT_LIST_HEIGHT + 270.0 + PAPER_PAD_Y - 24.0 + 26.0
	if _collectibles_grid != null:
		_collectibles_grid.columns = maxi(1, int((width - PAPER_PAD_X) / 44.0))
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.offset_left = -width * 0.5
	_panel.offset_right = width * 0.5
	_panel.offset_top = -height * 0.5 + MenuStyle.Motion.shift(_panel)
	_panel.offset_bottom = height * 0.5 + MenuStyle.Motion.shift(_panel)


## 十一个属性的当前值（都走既有的每角色访问器/成员节点，没有该角色时退回纯数据）。
func _stat_values(role: String) -> Dictionary:
	var member: Node = _find_member(role)
	var hp_text: String = "—"
	var defense_text: String = _number(GameState.get_defense_bonus(role))
	if member != null:
		hp_text = "%s/%d" % [_number(float(member.get("current_hp"))), int(member.call("get_max_health"))]
		if member.has_method("get_defense"):
			defense_text = _number(float(member.call("get_defense")))
	var attack_text: String = _number(1.0 + GameState.get_damage_bonus(role))
	if member != null and member.has_method("get_attack_damage"):
		attack_text = _number(float(member.call("get_attack_damage")))
	var interval: float = 0.0
	if member != null and member.has_method("_get_effective_fire_interval"):
		interval = float(member.call("_get_effective_fire_interval"))
	elif member != null and member.has_method("get_attack_interval"):
		interval = float(member.call("get_attack_interval"))
	var crit_bonus: float = GameState.get_crit_chance_bonus(role)
	if member != null and member.has_method("get_unscathed_crit_bonus"):
		crit_bonus += float(member.call("get_unscathed_crit_bonus"))
	var fire_text: String = "—" if interval <= 0.0 else "%.2f次/秒" % (1.0 / interval)
	return {
		"hp": hp_text,
		"shield_max": "%d" % GameState.get_max_shield_cells(role),
		"defense": defense_text,
		"magic_resistance": _number(GameState.get_magic_resistance_bonus(role)),
		"capacity": "%d" % GameState.get_skill_capacity(role),
		"attack": attack_text,
		"damage_scale": "×%s" % _number(_damage_scale_of(role)),
		"fire_rate": fire_text,
		"skill_cd": "%.1f秒" % _recharge_seconds(role),
		"crit_chance": "%d%%" % roundi(CombatRules.crit_chance(role, crit_bonus) * 100.0),
		"crit_damage": "×%s" % _number(CombatRules.crit_damage(role, GameState.get_crit_damage_bonus(role))),
	}


## 伤害倍率：碎骨基础 0.5（多段攻击的统一下调），另两人基础 1.0，再加上效果池的倍率加成。
func _damage_scale_of(role: String) -> float:
	var base: float = 0.5 if role == "skull" else 1.0
	return base + GameState.get_damage_scale(role)


## 技能冷却：W 的小丑盒 6 秒、弑君者翻滚 2 秒、碎骨天降 5 秒，再减去「充能」的减免。
func _recharge_seconds(role: String) -> float:
	var member: Node = _find_member(role)
	if role == "w" and member != null and member.has_method("_bomb_recharge_duration"):
		return float(member.call("_bomb_recharge_duration"))
	if role == "kingslayer" and member != null and member.has_method("get_dodge_recharge_duration"):
		return float(member.call("get_dodge_recharge_duration"))
	if role == "skull" and member != null and member.has_method("_grenade_recharge_interval"):
		return float(member.call("_grenade_recharge_interval"))
	var base: float = 6.0 if role == "w" else 4.5 if role == "skull" else 2.0
	return maxf(0.5, base - GameState.get_recharge_reduction(role)) * GameState.skill_cooldown_multiplier(role)


## 已获得效果：**一个效果名一行**（如「攻击III」），没有括号、没有前缀、没有时不显示任何字。
func _rebuild_effects(box: VBoxContainer, role: String) -> void:
	var levels: Dictionary = GameState.get_role_effects(role)
	var fallback_count: int = int(GameState.chapter4_fallback_counts.get(role, 0))
	var signature: String = str(levels) + ":" + str(fallback_count) + ":" + str(GameState.effect_drawback_removals)
	if str(_effects_signature.get(role, "")) == signature:
		return
	_effects_signature[role] = signature
	for child: Node in box.get_children():
		box.remove_child(child)
		child.queue_free()
	var keys: Array = levels.keys()
	keys.sort()
	for key: Variant in keys:
		var series_id: String = str(key)
		var level: int = int(levels[key])
		if level <= 0:
			continue
		var row: Dictionary = EffectCatalog.level_row(series_id, level)
		if row.is_empty():
			continue
		var button: Button = Button.new()
		button.text = str(row.get("display", series_id))
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		MenuStyle.apply_paper_button(button, 13)
		button.custom_minimum_size = Vector2(COLUMN_WIDTH - 12.0, 24.0)
		button.set_meta("series_id", series_id)
		button.set_meta("effect_level", level)
		var detail_ui: Script = load("res://scene/ui/reward_detail_ui.gd") as Script
		var color: Color = detail_ui.call("effect_color", EffectCatalog.rarity(series_id, level))
		MenuStyle.mark_paper_rarity(button, color)
		button.pressed.connect(show_effect_detail.bind(series_id, level))
		box.add_child(button)
		detail_ui.call("attach", _panel, button, EffectCatalog.level_label(series_id, level), EffectCatalog.description_of(series_id, level), color)
	if fallback_count > 0:
		var fallback: Button = Button.new()
		fallback.text = "微量成长 ×%d" % fallback_count
		fallback.alignment = HORIZONTAL_ALIGNMENT_LEFT
		MenuStyle.apply_paper_button(fallback, 13)
		var fallback_description: String = "攻速与移速各 +%.1f%%。每次领取增加0.1%%，可重复叠加。" % (float(fallback_count) * 0.1)
		var detail_ui: Script = load("res://scene/ui/reward_detail_ui.gd") as Script
		var color: Color = detail_ui.call("effect_color", 1)
		MenuStyle.mark_paper_rarity(fallback, color)
		fallback.pressed.connect(_show_fallback_detail.bind(fallback_count))
		box.add_child(fallback)
		detail_ui.call("attach", _panel, fallback, "微量成长", fallback_description, color)

## 队伍藏品只有图案，数量与效果留在鼠标/方向焦点详情中。
func _rebuild_collectibles() -> void:
	var signature: String = str(GameState.collectibles) + str(GameState.collectible_run_state.get("used", {}))
	if _collectibles_signature == signature:
		return
	_collectibles_signature = signature
	for child: Node in _collectibles_grid.get_children():
		_collectibles_grid.remove_child(child)
		child.queue_free()
	for collectible_id: String in GameState.collectibles:
		var count: int = int(GameState.collectibles[collectible_id])
		if count <= 0:
			continue
		var button: Button = Button.new()
		button.name = "Collectible_" + collectible_id
		button.custom_minimum_size = Vector2(40.0, 40.0)
		button.icon = load(Chapter4Rewards.collectible_icon(collectible_id)) as Texture2D
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 32)
		button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		button.set_meta("collectible_id", collectible_id)
		_collectibles_grid.add_child(button)
		var row: Dictionary = CollectibleCatalog.row(collectible_id)
		var rarity: String = str(row.get("rarity", "普通"))
		var color: Color = Color("f2cc65") if rarity == "特殊" else Color("b890ef") if rarity == "稀有" else Color("68b9ef")
		var title: String = Chapter4Rewards.collectible_label(collectible_id)
		if count > 1:
			title += " ×%d" % count
		var description: String = Chapter4Rewards.collectible_description(collectible_id)
		var status_text: String = CollectibleCatalog.status_text(collectible_id)
		if not status_text.is_empty():
			description += "\n" + status_text
		var detail_ui: Script = load("res://scene/ui/reward_detail_ui.gd") as Script
		detail_ui.call("attach", _panel, button, title, description, color)


## 只保留已解锁角色与当前持有藏品，刷新属性不重建焦点条目。
func _refresh_navigation() -> void:
	_entry_controls.clear()
	for role: String in ROLE_ORDER:
		var parts: Dictionary = _columns.get(role, {})
		if parts.is_empty() or not _parts_control(parts).visible:
			continue
		var effects: VBoxContainer = parts.get("effects") as VBoxContainer
		for child: Node in effects.get_children():
			if child is Button:
				_entry_controls.append(child as Control)
	for child: Node in _collectibles_grid.get_children():
		if child is Button:
			_entry_controls.append(child as Control)


## 默认效果单独显示累计百分比，避免假造系列注册记录。
func _show_fallback_detail(count: int) -> void:
	_detail_text = "攻速与移速各 +%.1f%%。每次领取增加0.1%%，可重复叠加。" % (float(count) * 0.1)


## 点击/确认只查看说明，不影响当前战斗及效果等级。
func show_effect_detail(series_id: String, level: int) -> void:
	_detail_text = EffectCatalog.description_of(series_id, level)
	for entry: Control in _entry_controls:
		if str(entry.get_meta("series_id", "")) == series_id and int(entry.get_meta("effect_level", 0)) == level:
			entry.grab_focus()
			return


## 供回归确认详情与奖励选择一致。
func detail_text() -> String:
	return _detail_text



func _find_member(role: String) -> Node:
	var scene: Node = get_tree().current_scene
	if scene == null:
		return null
	var squad: Node = scene.get_node_or_null("MainlineSquad")
	if squad != null:
		for member: Node in squad.get("members") as Array:
			if GameState.role_of(member) == role:
				return member
	var player: Node = scene.get_node_or_null("Player")
	if player != null and GameState.role_of(player) == role:
		return player
	return null


## 去掉多余小数：1.0 → "1"、1.5 → "1.5"。
func _number(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(int(roundf(value)))
	return "%.1f" % value


## 关卡标题期间始终屏蔽只读面板，即使本 autoload 在暂停或房间禁用时仍会处理输入。
func _title_playing() -> bool:
	var room: Node = get_tree().current_scene
	if room == null:
		return false
	## 开始界面与结算档案不是战斗房，面板一律屏蔽。
	if room.is_in_group(&"menu_scene"):
		return true
	if room.scene_file_path == "res://scene/tutorial.tscn" and bool(room.get("_intro_playing")):
		return true
	var ui: Node = room.get_node_or_null("UI")
	return ui != null and bool(ui.get("level_intro_playing"))
