## ===== 结算画面：外勤小队行动档案 =====
## 以纸质档案/简历的形式结算一局：结局印章、止步位置或胜利、本局时间、源石锭、
## 全队藏品，以及每名小队成员的简历卡（头像、姓名、本局获得的效果）。
## 数据由 SaveManager.end_run() 在清空本局前生成（pending_summary）。
extends Control

const PORTRAITS: Script = preload("res://scene/ui/squad_portraits.gd")
const DETAIL_UI: Script = preload("res://scene/ui/reward_detail_ui.gd")
const INK: Color = Color("2a251f")
const INK_SOFT: Color = Color("6b604f")
const RULE: Color = Color("ab9f86")
const STAMP_RED: Color = Color("a3262a")
const STAMP_GREEN: Color = Color("2f6b3a")
## 头像栏只显示小队成员姓名。
const PROFILES: Dictionary = {
	"w": "W",
	"kingslayer": "弑君者",
	"skull": "碎骨",
}

const LOCKED_NAME: String = "？？？" ## 未解锁条目的占位名称。
const ENDING_SACRIFICE: String = "skull_sacrifice" ## 碎骨抱弹冲向博士的结局。
const ENDING_RESULT: String = "达成了结局：不可原谅" ## 该结局的行动结果，不盖印章。
## 效果系列 id 前缀 -> 头像角色（解锁页图标）。
const EFFECT_PORTRAITS: Dictionary = {"w_": "w", "ks_": "kingslayer", "sk_": "skullshatterer"}

var _summary: Dictionary = {}
var _buttons: Array[Button] = []
var _record_page: Control = null ## 第一页：行动档案。
var _unlock_page: Control = null ## 第二页：本局永久解锁与总进度。
var _stamp: Control = null ## 结局印章只盖在第一页。
var _page_button: Button = null ## 两页切换按钮。


func _ready() -> void:
	add_to_group(&"menu_scene")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_tree().paused = false
	var saves: Node = get_node_or_null("/root/SaveManager")
	if saves != null:
		_summary = (saves.get("pending_summary") as Dictionary).duplicate(true)
		if _summary.is_empty():
			_summary = saves.call("build_summary", get_node("/root/GameState"), null, false) as Dictionary
	var audio: Node = get_node_or_null("/root/AudioManager")
	if audio != null:
		audio.call("play_campaign_bgm", self)
	_build()
	var fade: ColorRect = ColorRect.new()
	fade.color = Color.WHITE if _sacrifice() else Color.BLACK
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(fade)
	var tween: Tween = create_tween()
	tween.tween_property(fade, "color:a", 0.0, 0.6)
	tween.tween_callback(fade.queue_free)
	if _buttons.size() > 1:
		MenuStyle.focus_later(_buttons[1]) ## 默认焦点仍是"再来一局"；第一个按钮是翻页。


## 背景：深色桌面 + 斜向细纹。
func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("101217"))
	for x: int in range(-int(size.y), int(size.x), 12):
		draw_line(Vector2(float(x), size.y), Vector2(float(x) + size.y, 0.0), Color(1, 1, 1, 0.025), 1.0)


func _victory() -> bool:
	return bool(_summary.get("victory", false))


## 本局是否走到碎骨抱弹的结局。
func _sacrifice() -> bool:
	return str(_summary.get("ending", "")) == ENDING_SACRIFICE


func _build() -> void:
	var paper: PanelContainer = PanelContainer.new()
	paper.name = "Dossier"
	paper.theme = MenuStyle.paper_theme()
	paper.add_theme_stylebox_override("panel", MenuStyle.paper_panel())
	paper.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	paper.offset_left = 40.0
	paper.offset_right = -40.0
	paper.offset_top = 24.0
	paper.offset_bottom = -24.0
	add_child(paper)
	var page: VBoxContainer = VBoxContainer.new()
	page.add_theme_constant_override("separation", 8)
	paper.add_child(page)
	page.add_child(_header())
	page.add_child(_rule())
	var body: HBoxContainer = HBoxContainer.new()
	body.name = "RecordPage"
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 18)
	page.add_child(body)
	body.add_child(_record_column())
	body.add_child(_divider())
	body.add_child(_squad_column())
	_record_page = body
	_unlock_page = _unlock_body()
	_unlock_page.visible = false
	page.add_child(_unlock_page)
	page.add_child(_rule())
	page.add_child(_footer())
	MenuStyle.wear_ink(paper)
	_add_stamp(paper)


func _divider() -> ColorRect:
	var divider: ColorRect = ColorRect.new()
	divider.color = RULE
	divider.custom_minimum_size = Vector2(2.0, 0.0)
	return divider


## 在行动档案与本局解锁两页之间切换；印章只属于第一页。
func show_unlock_page(unlock_visible: bool) -> void:
	_record_page.visible = not unlock_visible
	_unlock_page.visible = unlock_visible
	MenuStyle.Motion.swap(_unlock_page if unlock_visible else _record_page)
	if _stamp != null:
		_stamp.visible = not unlock_visible
	if _page_button != null:
		_page_button.text = "行动档案" if unlock_visible else _unlock_button_text()


func _unlock_button_text() -> String:
	return "本局解锁 (%d)" % (_summary.get("run_unlocks", []) as Array).size()


func _toggle_page() -> void:
	show_unlock_page(not _unlock_page.visible)


## 第二页：左栏列出本局新解锁的内容，右栏是全部永久解锁的进度。
func _unlock_body() -> Control:
	var body: HBoxContainer = HBoxContainer.new()
	body.name = "UnlockPage"
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 18)
	var status: Array = _summary.get("unlock_status", []) as Array
	var by_id: Dictionary = {}
	for value: Variant in status:
		by_id[str((value as Dictionary).get("id", ""))] = value
	var fresh: Array = _summary.get("run_unlocks", []) as Array
	var left: VBoxContainer = _page_column("RunUnlocks", 470.0)
	left.add_child(MenuStyle.label("本局解锁  %d 项" % fresh.size(), 18, INK))
	left.add_child(MenuStyle.label("解锁内容从下一局起进入对应奖励池，仍需在奖励、商店或Boss战中正常获得。", 13, INK_SOFT))
	var list: VBoxContainer = _scroll_list(left, "FreshList")
	if fresh.is_empty():
		list.add_child(MenuStyle.label("—— 本局没有达成新的解锁条件 ——", 14, INK_SOFT))
	for value: Variant in fresh:
		var row: Dictionary = by_id.get(str(value), PermanentUnlocks.entry(str(value))) as Dictionary
		if not row.is_empty():
			list.add_child(_unlock_card(row))
	body.add_child(left)
	body.add_child(_divider())
	var right: VBoxContainer = _page_column("UnlockProgress", 0.0)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var unlocked: int = 0
	for value: Variant in status:
		if bool((value as Dictionary).get("unlocked", false)):
			unlocked += 1
	right.add_child(MenuStyle.label("永久解锁进度  %d / %d" % [unlocked, status.size()], 18, INK))
	right.add_child(MenuStyle.label("其余藏品与效果初始开放；单局与单场条件每局重新计算。", 13, INK_SOFT))
	var progress_list: VBoxContainer = _scroll_list(right, "ProgressList")
	var pending: Array = []
	for value: Variant in status:
		if not bool((value as Dictionary).get("unlocked", false)):
			pending.append(value)
	pending.sort_custom(_closer_first)
	if pending.is_empty() and not status.is_empty():
		progress_list.add_child(MenuStyle.label("—— 全部内容均已解锁 ——", 14, INK_SOFT))
	for value: Variant in pending:
		progress_list.add_child(_progress_row(value as Dictionary))
	body.add_child(right)
	return body


func _page_column(column_name: String, width: float) -> VBoxContainer:
	var column: VBoxContainer = VBoxContainer.new()
	column.name = column_name
	column.custom_minimum_size = Vector2(width, 0.0)
	column.add_theme_constant_override("separation", 6)
	return column


func _scroll_list(column: VBoxContainer, list_name: String) -> VBoxContainer:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var list: VBoxContainer = VBoxContainer.new()
	list.name = list_name
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	scroll.add_child(list)
	return list


## 进度比例高的排前面，方便玩家看到"差一点"的目标。
func _closer_first(a: Variant, b: Variant) -> bool:
	return _ratio(a as Dictionary) > _ratio(b as Dictionary)


func _ratio(row: Dictionary) -> float:
	return clampf(float(row.get("progress", 0.0)) / maxf(1.0, float(row.get("goal", 1))), 0.0, 1.0)


## 本局解锁卡片：图标、名称、类别与达成条件。
func _unlock_card(row: Dictionary) -> Control:
	var card: PanelContainer = PanelContainer.new()
	card.name = "Unlock_" + str(row.get("id", ""))
	var box: StyleBoxFlat = MenuStyle.panel_box(Color("e6dfcc"), RULE)
	box.set_content_margin_all(8.0)
	card.add_theme_stylebox_override("panel", box)
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	card.add_child(line)
	line.add_child(_unlock_icon(row, 40.0))
	var text: VBoxContainer = VBoxContainer.new()
	text.add_theme_constant_override("separation", 0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(text)
	var kind: String = "藏品" if str(row.get("type", "")) == "collectible" else "效果"
	text.add_child(MenuStyle.label("%s（%s）" % [str(row.get("title", "")), kind], 17, STAMP_GREEN))
	var detail: Label = MenuStyle.label("【%s】%s" % [str(row.get("category", "")), str(row.get("condition", ""))], 13, INK)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_child(detail)
	card.tooltip_text = _target_description(row)
	return card


## 未解锁条目一行：黑影图标、隐藏名称、条件与进度（单局/单场条件只标注口径）；不给悬停说明，避免提前剧透。
func _progress_row(row: Dictionary) -> Control:
	var line: HBoxContainer = HBoxContainer.new()
	line.name = "Pending_" + str(row.get("id", ""))
	line.add_theme_constant_override("separation", 8)
	line.mouse_filter = Control.MOUSE_FILTER_PASS
	var icon: TextureRect = _unlock_icon(row, 24.0)
	icon.name = "Silhouette"
	## 只保留轮廓：颜色压成纯黑，透明度不变。
	icon.modulate = Color(0.0, 0.0, 0.0, 1.0)
	line.add_child(icon)
	var text: VBoxContainer = VBoxContainer.new()
	text.add_theme_constant_override("separation", 0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(text)
	text.add_child(MenuStyle.label(LOCKED_NAME, 14, INK))
	var condition: Label = MenuStyle.label(str(row.get("condition", "")), 12, INK_SOFT)
	condition.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_child(condition)
	var scope: String = str(row.get("scope", "profile"))
	var progress_text: String = "单场条件"
	if scope == "profile":
		progress_text = "%d / %d" % [int(row.get("progress", 0.0)), int(row.get("goal", 1))]
	elif scope == "run":
		progress_text = "本局 %d / %d" % [int(row.get("progress", 0.0)), int(row.get("goal", 1))]
	elif scope == "event":
		progress_text = "未达成"
	var progress: Label = MenuStyle.label(progress_text, 13, INK_SOFT)
	progress.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(progress)
	return line


## 藏品用自身图标，效果用所属角色头像。
func _unlock_icon(row: Dictionary, edge: float) -> TextureRect:
	var icon: TextureRect = TextureRect.new()
	icon.custom_minimum_size = Vector2(edge, edge)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var target: String = str(row.get("target", ""))
	if str(row.get("type", "")) == "collectible":
		var icon_path: String = Chapter4Rewards.collectible_icon(target)
		if not icon_path.is_empty() and ResourceLoader.exists(icon_path):
			icon.texture = load(icon_path) as Texture2D
	else:
		for prefix: String in EFFECT_PORTRAITS:
			if target.begins_with(prefix):
				icon.texture = PORTRAITS.call("hud_portrait", str(EFFECT_PORTRAITS[prefix]), int(edge)) as Texture2D
	return icon


## 悬停说明：藏品效果，或效果系列已锁等级的说明。
func _target_description(row: Dictionary) -> String:
	var target: String = str(row.get("target", ""))
	if str(row.get("type", "")) == "collectible":
		return "%s\n%s" % [Chapter4Rewards.collectible_label(target), Chapter4Rewards.collectible_description(target)]
	var lines: PackedStringArray = PackedStringArray([str(row.get("title", target))])
	var levels: Array[int] = []
	for value: Variant in row.get("levels", []) as Array:
		levels.append(int(value)) ## JSON 等级是 float，转 int 再比较。
	for level_value: Variant in EffectCatalog.levels_of(target):
		var level: int = int(level_value)
		if levels.is_empty() or levels.has(level):
			var level_row: Dictionary = EffectCatalog.level_row(target, level)
			lines.append("%s：%s" % [str(level_row.get("display", target)), EffectCatalog.description_of(target, level)])
	return "\n".join(lines)


func _header() -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	var title: Label = MenuStyle.label("ARKDAYS!  外勤小队行动档案", 26, INK)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var date: Label = MenuStyle.label("归档日期  %s" % str(_summary.get("date", "")), 14, INK_SOFT)
	date.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(date)
	return row


func _rule() -> ColorRect:
	var line: ColorRect = ColorRect.new()
	line.color = RULE
	line.custom_minimum_size = Vector2(0.0, 2.0)
	return line


## 左栏：结局、止步位置、时长、源石锭与藏品。
func _record_column() -> Control:
	var column: VBoxContainer = VBoxContainer.new()
	column.name = "Record"
	column.custom_minimum_size = Vector2(330.0, 0.0)
	column.add_theme_constant_override("separation", 6)
	var result: String = ENDING_RESULT if _sacrifice() else "任务完成" if _victory() else "行动中止"
	column.add_child(_field("行动结果", result, STAMP_RED if _sacrifice() or not _victory() else STAMP_GREEN, 24))
	var place: String = ("%s\n%s" % [str(_summary.get("floor_label", "")), str(_summary.get("room_title", ""))]).strip_edges()
	column.add_child(_field("抵达终点" if _victory() else "止步于", place if not place.is_empty() else "未知区域", INK, 20))
	column.add_child(_field("本局时间", MenuStyle.format_duration(float(_summary.get("play_seconds", 0.0))), INK, 20))
	column.add_child(_field("危机等级", str(int(_summary.get("crisis_level", CrisisLevel.default_level()))), INK, 20))
	var crisis_unlocked: int = int(_summary.get("crisis_unlocked_now", -1))
	if crisis_unlocked >= 0:
		var unlock_note: Label = MenuStyle.label("已解锁危机等级 %d" % crisis_unlocked, 16, STAMP_GREEN)
		unlock_note.name = "CrisisUnlocked"
		column.add_child(unlock_note)
	column.add_child(_field("剩余源石锭", str(int(_summary.get("ingots", 0))), INK, 20))
	var collectibles: Dictionary = _summary.get("collectibles", {}) as Dictionary
	var owned: Array[String] = []
	for key: Variant in collectibles.keys():
		if int(collectibles[key]) > 0:
			owned.append(str(key))
	owned.sort()
	column.add_child(MenuStyle.label("全队藏品  %d 件" % owned.size(), 16, INK_SOFT))
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var list: VBoxContainer = VBoxContainer.new()
	list.name = "Collectibles"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 2)
	scroll.add_child(list)
	if owned.is_empty():
		list.add_child(MenuStyle.label("—— 未取得藏品 ——", 14, INK_SOFT))
	for collectible_id: String in owned:
		list.add_child(_collectible_row(collectible_id, int(collectibles[collectible_id])))
	return column


func _field(title: String, value: String, color: Color, font_size: int) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.add_child(MenuStyle.label(title, 13, INK_SOFT))
	var value_label: Label = MenuStyle.label(value, font_size, color)
	value_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(value_label)
	return box


## 藏品一行：图标 + 名称（数量），悬停显示说明。
func _collectible_row(collectible_id: String, count: int) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	var icon: TextureRect = TextureRect.new()
	var icon_path: String = Chapter4Rewards.collectible_icon(collectible_id)
	if not icon_path.is_empty() and ResourceLoader.exists(icon_path):
		icon.texture = load(icon_path) as Texture2D
	icon.custom_minimum_size = Vector2(28.0, 28.0)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	row.add_child(icon)
	var title: String = Chapter4Rewards.collectible_label(collectible_id)
	if count > 1:
		title += " ×%d" % count
	var rarity: String = str(CollectibleCatalog.row(collectible_id).get("rarity", "普通"))
	var color: Color = Color("8a5d12") if rarity == "特殊" else Color("5b3a8c") if rarity == "稀有" else Color("27507a")
	var name_label: Label = MenuStyle.label(title, 15, color)
	name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(name_label)
	row.tooltip_text = "%s\n%s" % [title, Chapter4Rewards.collectible_description(collectible_id)]
	return row


## 右栏：每名成员一张简历卡。
func _squad_column() -> Control:
	var column: VBoxContainer = VBoxContainer.new()
	column.name = "Squad"
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 8)
	column.add_child(MenuStyle.label("小队成员", 18, INK))
	var cards: HBoxContainer = HBoxContainer.new()
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cards.add_theme_constant_override("separation", 10)
	column.add_child(cards)
	for member: Variant in _summary.get("members", []) as Array:
		cards.add_child(_member_card(member as Dictionary))
	return column


func _member_card(member: Dictionary) -> Control:
	var role: String = str(member.get("role", "w"))
	var profile_name: String = str(PROFILES.get(role, role))
	var card: PanelContainer = PanelContainer.new()
	card.name = "Card_" + role
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var card_box: StyleBoxFlat = MenuStyle.panel_box(Color("e6dfcc"), RULE)
	card_box.set_content_margin_all(10.0)
	card.add_theme_stylebox_override("panel", card_box)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	card.add_child(column)
	var top: HBoxContainer = HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	column.add_child(top)
	var frame: PanelContainer = PanelContainer.new()
	frame.add_theme_stylebox_override("panel", MenuStyle.panel_box(Color("2a2e38"), INK))
	top.add_child(frame)
	var portrait: TextureRect = TextureRect.new()
	portrait.texture = PORTRAITS.call("hud_portrait", "skullshatterer" if role == "skull" else role, 56) as Texture2D
	portrait.custom_minimum_size = Vector2(56.0, 56.0)
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	frame.add_child(portrait)
	var identity: VBoxContainer = VBoxContainer.new()
	identity.add_theme_constant_override("separation", 0)
	top.add_child(identity)
	identity.add_child(MenuStyle.label(profile_name, 22, INK))
	var line: ColorRect = _rule()
	line.custom_minimum_size = Vector2(0.0, 1.0)
	column.add_child(line)
	var effects: Array[Array] = _effect_rows(member)
	column.add_child(MenuStyle.label("本局效果  %d 项" % effects.size(), 13, INK_SOFT))
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var list: VBoxContainer = VBoxContainer.new()
	list.name = "Effects"
	list.add_theme_constant_override("separation", 1)
	scroll.add_child(list)
	if effects.is_empty():
		list.add_child(MenuStyle.label("——", 14, INK_SOFT))
	for entry: Array in effects:
		var effect_label: Label = MenuStyle.label(str(entry[0]), 15, entry[1] as Color)
		effect_label.mouse_filter = Control.MOUSE_FILTER_PASS
		effect_label.tooltip_text = str(entry[2])
		list.add_child(effect_label)
		var brief: Label = MenuStyle.label(str(entry[3]), 12, INK_SOFT)
		brief.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		brief.custom_minimum_size = Vector2(150.0, 0.0)
		list.add_child(brief)
	return card


## [显示名, 颜色, 完整说明, 简短说明]；颜色按稀有度在纸面上压暗以保证对比度。
func _effect_rows(member: Dictionary) -> Array[Array]:
	var rows: Array[Array] = []
	var levels: Dictionary = member.get("effects", {}) as Dictionary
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
		var color: Color = (DETAIL_UI.call("effect_color", EffectCatalog.rarity(series_id, level)) as Color).darkened(0.45)
		rows.append([str(row.get("display", series_id)), color, EffectCatalog.description_of(series_id, level), EffectCatalog.summary_of(series_id, level)])
	var fallback: int = int(member.get("fallback", 0))
	if fallback > 0:
		var text: String = "攻速与移速各 +%.1f%%。" % (float(fallback) * 0.1)
		rows.append(["微量成长 ×%d" % fallback, INK_SOFT, text, text])
	return rows


func _footer() -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 40)
	for entry: Array in [[_unlock_button_text(), _toggle_page, "Summary_本局解锁"], ["再来一局", _restart, "Summary_再来一局"], ["返回标题", _to_title, "Summary_返回标题"]]:
		var button: Button = MenuStyle.paper_button(str(entry[0]), 22)
		button.name = str(entry[2])
		button.pressed.connect(entry[1] as Callable)
		row.add_child(button)
		_buttons.append(button)
	_page_button = _buttons[0]
	return row


## 斜盖的结局印章，压在左栏右上角；达成结局时只显示结局文字。
func _add_stamp(paper: Control) -> void:
	if _sacrifice():
		return
	var stamp: PanelContainer = PanelContainer.new()
	stamp.name = "Stamp"
	var color: Color = STAMP_GREEN if _victory() else STAMP_RED
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(color.r, color.g, color.b, 0.06)
	box.border_color = Color(color.r, color.g, color.b, 0.85)
	box.set_border_width_all(4)
	box.set_content_margin_all(8.0)
	box.content_margin_left = 16.0
	box.content_margin_right = 16.0
	stamp.add_theme_stylebox_override("panel", box)
	var text: Label = MenuStyle.label("行动成功" if _victory() else "全员倒地", 30, Color(color.r, color.g, color.b, 0.85))
	stamp.add_child(text)
	stamp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stamp)
	_stamp = stamp
	stamp.position = Vector2(paper.offset_left + 210.0, paper.offset_top + 66.0)
	stamp.rotation = deg_to_rad(-12.0)


func _restart() -> void:
	get_node("/root/SaveManager").call("restart_after_summary")


func _to_title() -> void:
	get_node("/root/SaveManager").call("return_to_title")
