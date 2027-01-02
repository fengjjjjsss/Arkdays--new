## ===== 共用搜刮：奖励列表、效果选择与右上货币 =====
## 基于技能 choice_list 的焦点输入方式；沿用项目共享主题与容器布局。
extends CanvasLayer
class_name Chapter4LootUI

const DETAILS: Script = preload("res://scene/ui/reward_detail_ui.gd")
const SHARED_THEME: Theme = preload("res://resources/ui/floor2_shared_theme.tres")
const INGOT_ICON: Texture2D = preload("res://resources/texture/rewards/originium_ingot.png")
var room_key: String = "" ## 同一路线的同一房间只有一个奖励身份。
var phase: String = "closed" ## closed、list 或 effect。
var _room: Node = null ## 房间负责实际出口与离开时放弃奖励。
var _overlay: Control = null ## 模态背景，阻止鼠标穿透。
var _panel: PanelContainer = null ## 容器布局的搜刮正文。
var _box: VBoxContainer = null ## 可滚动的项目或效果列表。
var _title: Label = null ## 页面标题。
var _subtitle: Label = null ## 占领快照或选择提示。
var _footer: Button = null ## 返回或继续探索。
var _money: Label = null ## 当前本局源石锭。
var presentation_busy: bool = false ## 完成提示与必要对白结束前不开放搜刮或出口。
var _reopen: Button = null ## 暂时关掉搜刮后可以重新打开。
var _effect_item: String = "" ## 当前正在查看的效果奖励。
var _owns_pause: bool = false ## 只恢复本界面主动施加的暂停。

## 房间安装后建立HUD与唯一模态面板。
func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_hud()
	_build_overlay()
	move_child(get_node("RunEconomy"), get_child_count() - 1)
	_refresh_hud()

## 源石锭右上显示，搜刮重开按钮位于其下。
func _build_hud() -> void:
	var hud: Control = Control.new()
	hud.name = "RunEconomy"
	hud.theme = SHARED_THEME
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_money = build_ingot_counter(hud)
	_reopen = Button.new()
	_reopen.text = "Tab  搜刮"
	_reopen.add_theme_font_size_override("font_size", 12)
	_reopen.pressed.connect(show_loot)
	hud.add_child(_reopen)
	_reopen.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_reopen.offset_left = -128
	_reopen.offset_right = -16
	_reopen.offset_top = 50
	_reopen.offset_bottom = 80


## 短面板以容器居中，长奖励列表保留滚动。
func _build_overlay() -> void:
	_overlay = Control.new()
	_overlay.name = "LootOverlay"
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade: ColorRect = ColorRect.new()
	shade.color = Color(0.015, 0.025, 0.04, 0.88)
	_overlay.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center: CenterContainer = CenterContainer.new()
	_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel = PanelContainer.new()
	_panel.name = "LootPanel"
	_panel.theme = SHARED_THEME
	_panel.add_theme_stylebox_override("panel", MenuStyle.paper_panel())
	_panel.custom_minimum_size = Vector2(720, 390)
	center.add_child(_panel)
	var margins: MarginContainer = MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margins.add_theme_constant_override("margin_" + side, 4)
	_panel.add_child(margins)
	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	margins.add_child(body)
	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 34) ## 与暂停菜单标题同字号
	_title.add_theme_color_override("font_color", MenuStyle.PAPER_INK)
	body.add_child(_title)
	var rule: ColorRect = ColorRect.new()
	rule.color = MenuStyle.PAPER_INK
	rule.custom_minimum_size.y = 2
	body.add_child(rule)
	_subtitle = Label.new()
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.add_theme_font_size_override("font_size", 13)
	_subtitle.add_theme_color_override("font_color", MenuStyle.PAPER_INK_DIM)
	body.add_child(_subtitle)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.name = "LootScroll"
	scroll.follow_focus = true
	scroll.custom_minimum_size = Vector2(0, 232)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	_box = VBoxContainer.new()
	_box.name = "LootItems"
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override("separation", 8)
	scroll.add_child(_box)
	_footer = Button.new()
	_footer.custom_minimum_size.y = 40
	MenuStyle.apply_paper_button(_footer, 22)
	_footer.pressed.connect(_footer_pressed)
	body.add_child(_footer)
	_overlay.hide()

## 战斗和商店共用右对齐的余额底板，按位数向左扩展，避免浅色地面淹没图标与数字。
static func build_ingot_counter(hud: Control) -> Label:
	var plate: PanelContainer = PanelContainer.new()
	plate.name = "IngotCounter"
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var background: StyleBoxFlat = StyleBoxFlat.new()
	background.bg_color = Color(0.05, 0.08, 0.12, 0.88)
	background.expand_margin_left = 6
	background.expand_margin_right = 6
	plate.add_theme_stylebox_override("panel", background)
	var row: HBoxContainer = HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_END
	hud.add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	row.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	row.offset_left = -156
	row.offset_right = -16
	row.offset_top = 12
	row.offset_bottom = 44
	row.add_child(plate)
	var bar: HBoxContainer = HBoxContainer.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_constant_override("separation", 6)
	plate.add_child(bar)
	bar.add_child(_icon(INGOT_ICON))
	var amount: Label = Label.new()
	amount.name = "OriginiumIngots"
	amount.add_theme_font_size_override("font_size", 16)
	bar.add_child(amount)
	return amount

## 图标只作为展示，保持原图比例和最近邻过滤。
static func _icon(texture: Texture2D) -> TextureRect:
	var icon: TextureRect = TextureRect.new()
	icon.texture = texture
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.custom_minimum_size = Vector2(30, 30)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon

## 打开搜刮清单不提前抽取后面的效果池。
func show_loot() -> void:
	if presentation_busy or room_key.is_empty() or not GameState.chapter4_loot.has(room_key):
		return
	phase = "list"
	_open()
	_clear_rows()
	_title.text = "搜刮！"
	_subtitle.text = ""
	_subtitle.hide()
	for item: Dictionary in Chapter4Rewards.items(room_key):
		if str(item["kind"]) == "opening_choice" and not bool(item["claimed"]) and not bool(item["abandoned"]):
			_show_opening(item)
			return
	for item: Dictionary in Chapter4Rewards.items(room_key):
		if bool(item["claimed"]) or bool(item["abandoned"]):
			continue
		var kind: String = str(item["kind"])
		var text: String = ""
		if kind == "effect":
			text = "效果"
		elif kind in ["event_heal","event_shield"]:
			text = ("医疗补给" if kind == "event_heal" else "护盾补给") + " %.1f" % float(item["amount"])
		elif kind == "currency":
			text = "%d 源石锭" % int(item["amount"])
			if not str(item.get("label", "")).is_empty():
				text = "%s    %s" % [str(item["label"]), text] ## P4插曲额外锭单列，避免与基础锭混为一项
		elif kind == "misha_growth":
			text = "米莎成长"
		else:
			text = Chapter4Rewards.collectible_label(str(item["collectible_id"]))
		var button: Button = _button(text)
		button.name = str(item["id"])
		if kind == "effect":
			_tint(button, DETAILS.effect_color(int(item["size"]) - 1))
		if kind == "effect":
			button.disabled = not Chapter4Rewards.effect_available(room_key, str(item["id"]))
			button.pressed.connect(open_effect.bind(str(item["id"])))
			if button.disabled:
				button.tooltip_text = "先领取前面的效果奖励"
		else:
			button.pressed.connect(claim_item.bind(str(item["id"])))
			if kind == "currency":
				button.icon = INGOT_ICON
			elif kind == "misha_growth":
				var growth_id: String = MishaState.next_effect_id()
				if not growth_id.is_empty():
					var growth_color: Color = DETAILS.effect_color(int(EffectCatalog.effect_row(growth_id).get("rarity", 1)))
					_tint(button, growth_color)
					DETAILS.attach(_overlay, button, Chapter4Rewards.effect_label(growth_id), Chapter4Rewards.effect_description(growth_id), growth_color)
			elif kind == "collectible":
				button.icon = load(Chapter4Rewards.collectible_icon(str(item["collectible_id"]))) as Texture2D
				DETAILS.attach(_overlay, button, Chapter4Rewards.collectible_label(str(item["collectible_id"])), Chapter4Rewards.collectible_description(str(item["collectible_id"])), Color("f3ca64"))
		button.add_theme_constant_override("icon_max_width", 32)
	if _box.get_child_count() == 0:
		_description("已领取完毕")
	_footer.text = "继续探索"
	MenuStyle.wear_ink(_panel)
	_focus_first()
	_refresh_hud()

## 老档开局补给：选定前只列三个选项，选定后回到普通搜刮清单。
func _show_opening(item: Dictionary) -> void:
	_title.text = "选择一份补给"
	var options: Array = item["options"]
	for index: int in range(options.size()):
		var option: String = str(options[index])
		var button: Button = _button(Chapter4Rewards.opening_label(option))
		button.name = option
		button.pressed.connect(choose_opening.bind(str(item["id"]), option))
	_footer.text = "继续探索"
	MenuStyle.wear_ink(_panel)
	_focus_first()
	_refresh_hud()

## 领取开局补给后刷新清单；惊喜I会解锁技能，同步队伍状态。
func choose_opening(item_id: String, option: String) -> void:
	if not Chapter4Rewards.claim_opening(room_key, item_id, option):
		return
	var squad: Node = _room.get_node_or_null("MainlineSquad") if is_instance_valid(_room) else null
	if squad != null:
		squad.call("save_party")
	show_loot()

## 展开当前独立效果池；后端缓存确保返回再进入不会重抽。
func open_effect(item_id: String) -> void:
	var options: Array[String] = Chapter4Rewards.effect_options(room_key, item_id)
	if options.is_empty():
		return
	phase = "effect"
	_effect_item = item_id
	_open()
	_clear_rows()
	_title.text = "选择一个效果"
	_subtitle.text = ""
	_subtitle.hide()
	var tutorial: bool = false
	for item: Dictionary in Chapter4Rewards.items(room_key):
		if str(item["id"]) == item_id:
			tutorial = bool(item.get("tutorial_surprise", false)) and options.has("w_surprise_1")
	var recommended: Button = null
	for index: int in range(options.size()):
		var effect_id: String = options[index]
		var button: Button = _button("%d  %s" % [index + 1, Chapter4Rewards.effect_label(effect_id)])
		if tutorial and effect_id == "w_surprise_1":
			recommended = button
		button.pressed.connect(choose_effect.bind(effect_id))
		var rarity: int = int(EffectCatalog.effect_row(effect_id).get("rarity", 1))
		_tint(button, DETAILS.effect_color(rarity))
		DETAILS.attach(_overlay, button, Chapter4Rewards.effect_label(effect_id), Chapter4Rewards.effect_description(effect_id), DETAILS.effect_color(rarity))
	_footer.text = "返回搜刮列表"
	MenuStyle.wear_ink(_panel)
	_focus_first()
	if recommended != null:
		recommended.grab_focus()

## 返回只切换界面，不消费效果池或改变缓存候选。
func back_to_loot() -> void:
	show_loot()

## 领取效果后刷新角色实际射击计时器及跨房状态。
func choose_effect(effect_id: String) -> void:
	if phase != "effect" or not Chapter4Rewards.claim_effect(room_key, _effect_item, effect_id):
		return
	var squad: Node = _room.get_node_or_null("MainlineSquad") if is_instance_valid(_room) else null
	if squad != null:
		for member: Node in squad.get("members"):
			var timer: Timer = member.get("shooting_timer") as Timer
			if timer != null:
				timer.wait_time = float(member.call("_get_effective_fire_interval"))
		squad.call("save_party")
	show_loot()

## 领取货币或藏品后更新列表与本局持有展示。
func claim_item(item_id: String) -> void:
	if Chapter4Rewards.claim_item(room_key, item_id):
		show_loot()

## 关闭列表仍可在本房重开；真正离开由房间作废剩余奖励。
func close_loot() -> void:
	phase = "closed"
	DETAILS.hide_details(_overlay)
	MenuStyle.Motion.leave(_overlay)
	if _owns_pause:
		get_tree().paused = false
		_owns_pause = false
	_refresh_hud()

## 模态输入先于共享UI的暂停菜单和角色操作处理。
func _input(event: InputEvent) -> void:
	if phase == "closed":
		if not presentation_busy and not get_tree().paused and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_TAB and _reopen.visible:
			show_loot()
			get_viewport().set_input_as_handled()
		return
	var controls: Array[Control] = []
	for child: Node in _box.get_children():
		if child is Button:
			controls.append(child as Control)
	controls.append(_footer)
	if DETAILS.navigate(_overlay, event, controls):
		return
	if event.is_action_pressed("ui_cancel"):
		if phase == "effect":
			back_to_loot()
		else:
			close_loot()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_accept"):
		var focused: Control = get_viewport().gui_get_focus_owner()
		if focused is Button and not (focused as Button).disabled:
			(focused as Button).pressed.emit()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo and phase == "effect":
		var index: int = int(event.keycode) - KEY_1
		var options: Array[String] = Chapter4Rewards.effect_options(room_key, _effect_item)
		if index >= 0 and index < options.size():
			choose_effect(options[index])
			get_viewport().set_input_as_handled()

## 后端状态可被开发工具重置，HUD每帧读取当前本局值。
func _process(_delta: float) -> void:
	_refresh_hud()

## 只关闭本界面拥有的暂停，避免换房后留在冻结状态。
func _exit_tree() -> void:
	if _owns_pause:
		get_tree().paused = false

## 展示背景并停止战场计时。
func _open() -> void:
	if MenuStyle.Motion.active(_overlay):
		MenuStyle.Motion.swap(_panel)
	else:
		MenuStyle.Motion.enter(_overlay)
		MenuStyle.Motion.enter(_panel)
	if not get_tree().paused:
		_owns_pause = true
		get_tree().paused = true

## 清理上一页节点，避免旧按钮仍接收点击。
func _clear_rows() -> void:
	DETAILS.hide_details(_overlay)
	for child: Node in _box.get_children():
		_box.remove_child(child)
		child.queue_free()
	(_box.get_parent() as ScrollContainer).scroll_vertical = 0

## 创建列表按钮，正文均通过容器自动排版。
func _button(text: String) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.custom_minimum_size.y = 42
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	MenuStyle.apply_paper_button(button, 22)
	_box.add_child(button)
	return button

## 长效果描述自动换行并参与滚动布局。
func _description(text: String) -> void:
	var label: Label = Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", MenuStyle.PAPER_INK_DIM)
	_box.add_child(label)

## 键盘与手柄从首个可领取项目开始。
func _focus_first() -> void:
	for child: Node in _box.get_children():
		if child is Button and not (child as Button).disabled:
			(child as Button).grab_focus()
			return
	_footer.grab_focus()

## 返回按钮依页面状态执行返回或关闭。
func _footer_pressed() -> void:
	if phase == "effect":
		back_to_loot()
	else:
		close_loot()

## 右上仅展示货币余额；搜刮入口在清场呈现结束后出现。
func _refresh_hud() -> void:
	_money.text = str(GameState.originium_ingots)
	_reopen.visible = not presentation_busy and not room_key.is_empty() and GameState.chapter4_loot.has(room_key) and phase == "closed"


## 纸面上稀有度以左侧色条标出；选中反为墨底时文字取稀有度色。
func _tint(button: Button, color: Color) -> void:
	MenuStyle.mark_paper_rarity(button, color)

## 战斗清场先播完成条和剧情；安全奖励房不播放完成条。
func present_after_clear(story_id: String = "", with_banner: bool = true) -> void:
	presentation_busy = true
	if with_banner:
		## 换房打断完成条时，树仍在拆除中，is_inside_tree()尚为true；必须按返回值停止，否则会向忙碌的房间add_child。
		var completed: bool = await (load("res://scene/ui/completion_banner.gd") as Script).call("play_once", _room)
		if not completed:
			return
	if not is_inside_tree() or not is_instance_valid(_room):
		return
	if not story_id.is_empty():
		await (load("res://scene/systems/campaign_dialogue.gd") as Script).call("play_once", _room, story_id)
	if not is_inside_tree() or not is_instance_valid(_room):
		return
	presentation_busy = false
	show_loot()
