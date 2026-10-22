## ===== 第四章大鲍勃商店：商品、洗效果与永久存钱罐 =====
extends CanvasLayer
class_name Chapter4ShopUI

const DETAILS: Script = preload("res://scene/ui/reward_detail_ui.gd")
const SHARED_THEME: Theme = preload("res://resources/ui/floor2_shared_theme.tres")
const INGOT_ICON: Texture2D = preload("res://resources/texture/rewards/originium_ingot.png")
const HEART_ICON: Texture2D = preload("res://resources/texture/heart.png")
const SHIELD_ICON: Texture2D = preload("res://resources/pickups/icons/icon_shield.png")
var room_key: String = "" ## 本房商品缓存身份。
var _room: Node = null ## 房间提供队伍状态和出口。
var phase: String = "closed" ## closed、shop、effect、wash、bank。
var _overlay: Control = null ## 普通Control宿主承载旁侧详情。
var _panel: PanelContainer = null ## 作战简报纸面正文。
var _box: VBoxContainer = null ## 可滚动商品和服务列表。
var _title: Label = null ## 当前页标题。
var _subtitle: Label = null ## 余额和永久进度。
var _message: Label = null ## 操作结果或锁定说明。
var _footer: Button = null ## 返回或关闭。
var _interaction_hint: Label = null ## 仅靠近商店陈设时显示按键。
var _money: Label = null ## 商店外余额展示。
var _effect_item: String = "" ## 当前效果商品身份。
var _owns_pause: bool = false ## 只解除自身建立的暂停。
var _shop_script: Script = null ## 动态加载，避免新增全局类缓存依赖。
var _progress_script: Script = null ## 永久解锁状态。

## 房间安装时仅建立UI；进入范围由房间打开。
func _ready() -> void:
	layer = 91
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	move_child(get_node("ShopEntry"), get_child_count() - 1)
	_refresh_hud()

## 容器组织主体，详情窗挂在普通Control上。
func _build() -> void:
	var hud: Control = Control.new()
	hud.name = "ShopEntry"
	hud.theme = SHARED_THEME
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bar: HBoxContainer = HBoxContainer.new()
	bar.alignment = BoxContainer.ALIGNMENT_END
	hud.add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	bar.offset_left = -156
	bar.offset_right = -16
	bar.offset_top = 12
	bar.offset_bottom = 44
	var icon: TextureRect = TextureRect.new()
	icon.texture = INGOT_ICON
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(30, 30)
	bar.add_child(icon)
	_money = Label.new()
	_money.add_theme_font_size_override("font_size", 16)
	bar.add_child(_money)
	_interaction_hint = Label.new()
	_interaction_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_interaction_hint.add_theme_font_size_override("font_size", 16)
	hud.add_child(_interaction_hint)
	_interaction_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_interaction_hint.offset_left = -180
	_interaction_hint.offset_right = 180
	_interaction_hint.offset_top = -58
	_interaction_hint.offset_bottom = -24
	_overlay = Control.new()
	_overlay.name = "ShopOverlay"
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade: ColorRect = ColorRect.new()
	shade.color = Color(0.015, 0.025, 0.04, 0.9)
	_overlay.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center: CenterContainer = CenterContainer.new()
	_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel = PanelContainer.new()
	_panel.name = "ShopPanel"
	_panel.theme = SHARED_THEME
	_panel.add_theme_stylebox_override("panel", MenuStyle.paper_panel())
	_panel.custom_minimum_size = Vector2(720, 470)
	center.add_child(_panel)
	var margin: MarginContainer = MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 4)
	_panel.add_child(margin)
	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	margin.add_child(body)
	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 34)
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
	scroll.name = "ShopScroll"
	scroll.follow_focus = true
	scroll.custom_minimum_size.y = 270
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	_box = VBoxContainer.new()
	_box.name = "ShopItems"
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override("separation", 6)
	scroll.add_child(_box)
	_message = Label.new()
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.add_theme_font_size_override("font_size", 13)
	_message.add_theme_color_override("font_color", MenuStyle.PAPER_ALERT)
	body.add_child(_message)
	_footer = Button.new()
	_footer.custom_minimum_size.y = 40
	MenuStyle.apply_paper_button(_footer, 22)
	_footer.pressed.connect(_back)
	body.add_child(_footer)
	_overlay.hide()

## 商店后端只负责经济和缓存，UI不改变随机商品规则。
func _shop() -> Script:
	if _shop_script == null:
		_shop_script = load("res://scene/chapter4/chapter4_shop.gd") as Script
	return _shop_script

## 永久进度独立于本局余额。
func _progress() -> Script:
	if _progress_script == null:
		_progress_script = load("res://scene/economy/shop_progress.gd") as Script
	return _progress_script

## 打开缓存商品列表，所有确认动作由后端原子扣款。
func show_shop() -> void:
	if room_key.is_empty():
		return
	phase = "shop"
	_open()
	_clear()
	_title.text = "商店"
	_subtitle.text = ""
	_subtitle.hide()
	for item: Dictionary in _shop().goods(room_key):
		_goods_button(item)
	var refresh: Button = _button("刷新商品    %d 源石锭" % int(_shop().refresh_price()))
	refresh.pressed.connect(_refresh_goods)
	DETAILS.attach(_overlay, refresh, "刷新商品", "更换本店商品。", Color("71b8ff"))
	var state: Dictionary = _shop().state(room_key)
	var features: Dictionary = _progress().features()
	var maximum_refreshes: int = int(features.get("refreshes", 0))
	var remaining: int = maxi(0, maximum_refreshes - int(state.get("refresh_count", 0)))
	var unlocked: bool = maximum_refreshes > 0
	refresh.disabled = not unlocked or GameState.originium_ingots < int(_shop().refresh_price())
	if not unlocked:
		refresh.text = "刷新商品 · 存钱罐解锁"
	else:
		refresh.text += " · 剩余%d次" % remaining
		refresh.disabled = refresh.disabled or remaining <= 0
	var wash: Button = _button("洗效果    %d 源石锭" % int(_shop().wash_price()))
	wash.pressed.connect(show_wash)
	DETAILS.attach(_overlay, wash, "洗掉效果", "移除一个已有效果系列。", Color("c393ff"))
	var bank: Button = _button("存钱罐")
	bank.icon = INGOT_ICON
	bank.add_theme_constant_override("icon_max_width", 28)
	bank.pressed.connect(show_bank)
	DETAILS.attach(_overlay, bank, "存钱罐", "存钱可解锁更高商店等级。", Color("f3ca64"))
	_footer.text = "继续探索"
	_focus_first()

## 售出项目保留记录；恢复商品仅在当前主控有缺额时可购买。
func _goods_button(item: Dictionary) -> void:
	var kind: String = str(item.get("kind", ""))
	var label: String = "恢复生命1点" if kind == "health" else "恢复护盾1点"
	var description: String = "为当前主控角色恢复1点生命，不增加上限。" if kind == "health" else "为当前主控角色恢复1点护盾，不增加上限。"
	var color: Color = Color("79d591")
	var texture: Texture2D = HEART_ICON if kind == "health" else SHIELD_ICON
	var flavor: String = ""
	if kind == "effect":
		label = "效果"
		description = "选取一个效果。"
		color = DETAILS.effect_color(int(item.get("size", 3)) - 1)
		texture = null
	elif kind == "collectible":
		var collectible_id: String = str(item.get("collectible_id", ""))
		label = Chapter4Rewards.collectible_label(collectible_id)
		description = Chapter4Rewards.collectible_description(collectible_id)
		flavor = Chapter4Rewards.collectible_flavor(collectible_id)
		texture = load(Chapter4Rewards.collectible_icon(collectible_id)) as Texture2D
		color = Color("f3ca64")
	var sold: bool = bool(item.get("sold", false))
	var button: Button = _button("%s    %d 源石锭%s" % [label, int(item.get("price", 0)), " · 已售出" if sold else ""])
	button.name = str(item.get("id", ""))
	button.icon = texture
	button.add_theme_constant_override("icon_max_width", 32)
	_tint(button, color)
	button.disabled = sold or GameState.originium_ingots < int(item.get("price", 0))
	if kind in ["health", "shield"] and not sold and not _can_restore(kind):
		button.disabled = true
		button.text += " · 当前已满"
		description += "\n当前主控对应数值已满，无法购买。"
	DETAILS.attach(_overlay, button, label, description, color, flavor)
	button.pressed.connect(_buy.bind(str(item.get("id", "")), kind))

## 主控实际演员优先，存档仅用于尚未安装队伍时的展示。
func _can_restore(kind: String) -> bool:
	var squad: Node = _room.get_node_or_null("MainlineSquad") if is_instance_valid(_room) else null
	if squad != null:
		var members: Array = squad.get("members")
		var index: int = int(squad.get("controlled_index"))
		if index >= 0 and index < members.size():
			var member: Node = members[index]
			if kind == "health":
				return not bool(member.get("is_downed")) and float(member.get("current_hp")) < float(member.call("get_max_health"))
			return not bool(member.get("is_downed")) and float(member.get("shield_cells")) < float(GameState.get_max_shield_cells(str(member.get("role_id"))))
	var single: Player = _room.get_node_or_null("Player") as Player if is_instance_valid(_room) else null
	if single != null:
		return single.current_hp < float(single.get_max_health()) if kind == "health" else float(single.shield_cells) < float(GameState.get_max_shield_cells("w"))
	var saved: Dictionary = GameState.squad_member_states.get(GameState.squad_controlled_role, {})
	if kind == "health":
		return float(saved.get("hp", GameState.player_hp)) < float(3 + GameState.get_max_health_bonus(GameState.squad_controlled_role))
	return float(saved.get("shield", GameState.player_shield)) < float(GameState.get_max_shield_cells(GameState.squad_controlled_role))

## 效果商品先进入候选页，其他商品直接执行购买。
func _buy(item_id: String, kind: String) -> void:
	if kind == "effect":
		open_effect(item_id)
		return
	if _shop().buy(room_key, item_id):
		_sync_party()
		AudioManager.play_sfx(AudioManager.SFX_SECRET)
		show_shop()
	else:
		_message.text = "暂时无法购买"

## 候选页只展示名称和稀有度；详情随鼠标与焦点显示。
func open_effect(item_id: String) -> void:
	var options: Array[String] = _shop().effect_options(room_key, item_id)
	if options.is_empty():
		return
	phase = "effect"
	_effect_item = item_id
	_open()
	_clear()
	_title.text = "选择一个效果"
	_subtitle.text = ""
	_subtitle.hide()
	for effect_id: String in options:
		var button: Button = _button(Chapter4Rewards.effect_label(effect_id))
		var color: Color = DETAILS.effect_color(int(EffectCatalog.effect_row(effect_id).get("rarity", 1)))
		_tint(button, color)
		DETAILS.attach(_overlay, button, Chapter4Rewards.effect_label(effect_id), Chapter4Rewards.effect_description(effect_id), color)
		button.pressed.connect(_choose_effect.bind(effect_id))
	_footer.text = "返回商店"
	_focus_first()

## 购买成功后才更新队伍和商品列表。
func _choose_effect(effect_id: String) -> void:
	if _shop().claim_effect(room_key, _effect_item, effect_id):
		_sync_party()
		AudioManager.play_sfx(AudioManager.SFX_SECRET)
		show_shop()
	else:
		_message.text = "暂时无法购买"

## 固定洗效果服务列出所有角色已经持有的完整系列。
func show_wash() -> void:
	phase = "wash"
	_clear()
	_title.text = "洗效果"
	_subtitle.text = "每次 %d 源石锭" % int(_shop().wash_price())
	_subtitle.show()
	for role_value: Variant in GameState.role_effect_levels.keys():
		var role: String = str(role_value)
		var levels: Dictionary = GameState.role_effect_levels[role]
		for series_value: Variant in levels.keys():
			var series: String = str(series_value)
			var level: int = int(levels[series_value])
			if level <= 0:
				continue
			var effect_id: String = EffectCatalog.effect_id(role, series, level)
			var button: Button = _button(Chapter4Rewards.effect_label(effect_id))
			var color: Color = DETAILS.effect_color(EffectCatalog.rarity(series, level))
			button.disabled = GameState.originium_ingots < int(_shop().wash_price())
			_tint(button, color)
			DETAILS.attach(_overlay, button, Chapter4Rewards.effect_label(effect_id), Chapter4Rewards.effect_description(effect_id) + "\n\n确认后删除该系列全部等级。", color)
			button.pressed.connect(_wash.bind(role, series))
	if _box.get_child_count() == 0:
		_note("暂无可移除效果")
	_footer.text = "返回商店"
	_focus_first()

## 删除系列后刷新实际攻击计时器与跨房队伍状态。
func _wash(role: String, series: String) -> void:
	if _shop().wash_effect(role, series):
		_sync_party()
		show_wash()
	else:
		_message.text = "暂时无法移除"

## 存款为主动确认按钮，不默认选择全部存入。
func show_bank() -> void:
	_open()
	phase = "bank"
	_clear()
	_title.text = "存钱罐"
	var status: Dictionary = _shop().bank_status()
	_subtitle.text = "罐内 %d" % int(status.get("balance", 0))
	_subtitle.show()
	var deposit: Button = _button("存入 1 源石锭")
	deposit.icon = INGOT_ICON
	deposit.add_theme_constant_override("icon_max_width", 28)
	deposit.disabled = GameState.originium_ingots < 1 or bool(status.get("jammed", false)) or int(status.get("remaining", 0)) <= 0
	deposit.pressed.connect(_deposit.bind(1))
	var cost: int = int(status.get("current_cost", 1))
	var withdraw: Button = _button("提取 1 源石锭 · 罐内扣除 %d" % cost)
	withdraw.icon = INGOT_ICON
	withdraw.add_theme_constant_override("icon_max_width", 28)
	withdraw.disabled = int(status.get("balance", 0)) < cost
	withdraw.pressed.connect(_withdraw)
	if bool(status.get("jammed", false)):
		_note("存钱罐故障，本局不能再存入。")
	else:
		_note("存钱可解锁更高商店等级。")
	_footer.text = "返回商店"
	_focus_first()

## 提款先由后端扣减罐内余额，成功后才给本局货币。
func _withdraw() -> void:
	if _shop().withdraw():
		show_bank()
		AudioManager.play_sfx(AudioManager.SFX_SECRET)
	else:
		_message.text = "无法提款"

## 每次存款成功重建余额与解锁展示。
func _deposit(amount: int) -> void:
	if _shop().deposit(amount):
		show_bank()
	else:
		_message.text = "无法存入"

## 刷新资格和次数由后端再验证，不依赖按钮可用性。
func _refresh_goods() -> void:
	if _shop().refresh(room_key):
		show_shop()
	else:
		_message.text = "暂时无法刷新"

## 后端完成修改后保存真实演员；属性乘数由共享GameState读取。
func _sync_party() -> void:
	var squad: Node = _room.get_node_or_null("MainlineSquad") if is_instance_valid(_room) else null
	if squad != null:
		for member: Node in squad.get("members"):
			var timer: Timer = member.get("shooting_timer") as Timer
			if timer != null and member.has_method("_get_effective_fire_interval"):
				timer.wait_time = float(member.call("_get_effective_fire_interval"))
		squad.call("save_party")

## 建立自身暂停，保留其他菜单的暂停所有权。
func _open() -> void:
	_overlay.show()
	if not get_tree().paused:
		get_tree().paused = true
		_owns_pause = true

## 离开商店只关闭界面，不改变未购买的缓存。
func close_shop() -> void:
	phase = "closed"
	DETAILS.hide_details(_overlay)
	_overlay.hide()
	if _owns_pause:
		get_tree().paused = false
		_owns_pause = false

## 子页返回列表；列表返回战场。
func _back() -> void:
	if phase == "shop":
		close_shop()
	else:
		show_shop()

## 四向导航与Enter、空格确认统一交给共享焦点工具。
func _input(event: InputEvent) -> void:
	if phase == "closed":
		try_interact(event)
		return
	var controls: Array[Control] = []
	for child: Node in _box.get_children():
		if child is Button:
			controls.append(child as Control)
	controls.append(_footer)
	if DETAILS.navigate(_overlay, event, controls):
		return
	if event.is_action_pressed("ui_cancel"):
		_back()
		get_viewport().set_input_as_handled()

## HUD实时同步源石锭。
func _process(_delta: float) -> void:
	_refresh_hud()

## 退出节点树只恢复自身暂停。
func _exit_tree() -> void:
	if _owns_pause:
		get_tree().paused = false

## 主列表刷新时移除上一页按钮与详情。
func _clear() -> void:
	DETAILS.hide_details(_overlay)
	_message.text = ""
	for child: Node in _box.get_children():
		_box.remove_child(child)
		child.queue_free()
	(_box.get_parent() as ScrollContainer).scroll_vertical = 0

## 按钮由容器计算位置和宽度。
func _button(text: String) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size.y = 42
	MenuStyle.apply_paper_button(button, 22)
	_box.add_child(button)
	return button

## 非交互说明自动换行。
func _note(text: String) -> void:
	var label: Label = Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", MenuStyle.PAPER_INK_DIM)
	_box.add_child(label)

## 首次焦点落在首个可用选项；每页建完后在此统一套上残损字迹。
func _focus_first() -> void:
	MenuStyle.wear_ink(_panel)
	for child: Node in _box.get_children():
		if child is Button and not (child as Button).disabled:
			(child as Button).grab_focus()
			return
	_footer.grab_focus()

## 纸面上稀有度以左侧色条标出；选中反为墨底时文字取稀有度色。
func _tint(button: Button, color: Color) -> void:
	MenuStyle.mark_paper_rarity(button, color)

## 商店入口与余额只在本房有身份时显示。
func _refresh_hud() -> void:
	if _money == null:
		return
	_money.text = str(GameState.originium_ingots)
	var target: String = interaction_target()
	_interaction_hint.visible = phase == "closed" and not get_tree().paused and not target.is_empty()
	_interaction_hint.text = "Enter / E  存钱罐" if target == "bank" else "Enter / E  交易"

## 只读取实际主控，单人商店不要求队伍节点。
func controlled_actor() -> Node2D:
	if not is_instance_valid(_room):
		return null
	var squad: Node = _room.get_node_or_null("MainlineSquad")
	if squad != null:
		if bool(squad.get("cinematic")) or bool(squad.get("failed")):
			return null
		var members: Array = squad.get("members")
		var index: int = int(squad.get("controlled_index"))
		if index >= 0 and index < members.size():
			return members[index] as Node2D
	return _room.get_node_or_null("Player") as Node2D

## 柜台、货架与商人均可交易，存钱罐近距离优先。
func interaction_target() -> String:
	var actor: Node2D = controlled_actor()
	if actor == null or room_key.is_empty():
		return ""
	var bank: Node2D = _room.get_node_or_null("PiggyBank") as Node2D
	if bank != null and actor.global_position.distance_to(bank.global_position) <= 38.0:
		return "bank"
	for node_name: String in ["Merchant", "Counter", "StockShelf"]:
		var prop: Node2D = _room.get_node_or_null(node_name) as Node2D
		if prop != null and actor.global_position.distance_to(prop.global_position) <= (88.0 if node_name == "StockShelf" else 78.0):
			return "shop"
	return ""

## 按键在原始输入阶段消费，避免E同时放技能或Enter同时穿过出口。
func try_interact(event: InputEvent) -> bool:
	if phase != "closed" or get_tree().paused or not event is InputEventKey or not event.pressed or event.echo or not InputActions.pressed(event, &"interact"):
		return false
	var target: String = interaction_target()
	if target.is_empty():
		return false
	if target == "bank":
		show_bank()
	else:
		show_shop()
	get_viewport().set_input_as_handled()
	return true
