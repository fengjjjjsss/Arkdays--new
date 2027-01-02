## ===== 博士HUD：博士态势半身像、指令气泡、生命条、费用/额度、23槽部署名册（情报分级遮蔽）、红色冷却遮罩、费用不足变暗与对白字幕 =====
## 情报：0 只有半身像、生命条与指令气泡（费用机制与回费单位改由开战剧情 chapter5_doctor_intro 交代）；1 编制；2 冷却与状态、额度；3 下次费用；4 当前费用与实际回复速度。
## 未知内容不画、不高亮、无提示框；名册按初始费用从低到高排列；头像取实际队长素材首帧，只裁一次并缓存；只在数值变化时改文本。
## 接管插曲：不画博士本人与额度，蓝色时间条替换生命条，名册在时间条下居中。
extends CanvasLayer

const PIXEL_FONT: Font = preload("res://resources/font/IPix.ttf")
const SHARED_THEME: Theme = preload("res://resources/ui/floor2_shared_theme.tres")
const CARD_SIZE: Vector2 = Vector2(28, 28) ## 单张槽卡尺寸。
## 下排每个青点为一费，上排每个金块为十费。上下两排分色，低分辨率下仍可比较相邻费用。
class PriceRail extends Control:
	var cost: int = -1
	var marks: Vector2i ## 十位与个位的点亮格数。

	## 只在结算后下次价格改变时重画。
	func update_price(value: int) -> void:
		if value != cost:
			cost = value
			marks = Vector2i(floori(cost / 10.0), cost % 10)
			queue_redraw()

	## 用同一把十进制刻尺表达所有费用，不按单卡宽度取整。
	func _draw() -> void:
		draw_rect(Rect2(0, 0, 28, 12), Color("#101925ed"))
		for i: int in range(9):
			var x: float = 1.0 + i * 3.0
			draw_rect(Rect2(x, 1, 2, 5), Color("#ffcf6e") if i < marks.x else Color("#353d48"))
			draw_rect(Rect2(x, 7, 2, 4), Color("#83f4ff") if i < marks.y else Color("#253443"))

const BAR_WIDTH: float = 720.0 ## 血条与单行23槽名册共用宽度。
const PORTRAIT_SCRIPT: Script = preload("res://scene/chapter5/doctor_portrait.gd")
const REFRESH_SECONDS: float = 0.1 ## 卡片刷新间隔（冷却遮罩低频更新）。
const COOLDOWN_TINT: Color = Color(0.85, 0.08, 0.08, 0.55) ## 半透明红色冷却遮罩。
const UNAFFORDABLE_TINT: Color = Color(0.0, 0.0, 0.0, 0.62) ## 费用不足时压暗头像的遮罩。
const TIME_COLOR: Color = Color(0.25, 0.55, 0.95) ## 接管时间条的蓝色。
const TAKEOVER_LIFT: float = 78.0 ## 接管不画半身像，时间条与名册上移的距离。
const TAKEOVER_SPEECH: Vector2 = Vector2(155, 92) ## 接管时指令气泡位于名册下方居中。

var _top: Control = null ## 按视口等比收放的指挥区。
var _body: Control = null ## 五态博士半身像，手掌允许覆盖生命条。
var _speech: PanelContainer = null ## 博士右侧指令气泡。
var _cost_box: Control = null ## 情报4解锁的部署费用区。
var _cost_label: Label = null ## 可用部署费用整数。
var _regen: ProgressBar = null ## 一点费用的回复进度。
var _controller: Node = null ## 博士指挥。
var _hp_bar: ProgressBar = null ## 博士生命条。
var _hp_label: Label = null ## 生命标题。
var _economy: Control = null ## 额度格，分组显示可用与已占。
var _quota: Vector2i = Vector2i.ZERO
var _grid: GridContainer = null ## 固定单行头像，不滚动。
var _cards: Dictionary = {} ## 槽ID -> 头像、冷却及费用遮罩。
var _portraits: Dictionary = {} ## 演员ID -> 头像纹理缓存（编制卡片取队长，部署虚影取每名成员）。
var _refresh_left: float = 0.0 ## 刷新节流。
var _intel_shown: int = -1 ## 已应用的情报等级。
var _text_cache: Dictionary = {} ## 控件 -> 上次文本，避免无变化重设。
var _loss: ColorRect = null ## 生命条上被攻陷门组扣除的区间。
var _loss_tween: Tween = null
var _income_tween: Tween = null
var _finished: bool = false ## 战斗已结束，HUD 冻结。
var _debug: Label = null ## 开发构建 F9 调试视图：候选得分、当前目标、不部署原因与账本。

## 建立整套HUD；dialogue 节点的字幕挂在本层。
func setup(controller: Node, dialogue: Node) -> void:
	_controller = controller
	layer = 8
	_top = Control.new()
	_top.name = "DoctorTop"
	_top.theme = SHARED_THEME
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.size = Vector2(900, 176)
	add_child(_top)
	_hp_bar = _bar(Vector2(0, 98), Vector2(BAR_WIDTH, 14), TIME_COLOR if _takeover() else Color(0.78, 0.16, 0.2))
	_hp_bar.name = "DoctorHealth"
	_hp_bar.z_index = 3
	_hp_bar.max_value = 100.0
	_hp_bar.value = 100.0
	_top.add_child(_hp_bar)
	_hp_label = _label(12, Color(0.96, 0.96, 0.9))
	_hp_label.position = Vector2(0, 78)
	_top.add_child(_hp_label)
	_grid = GridContainer.new()
	_grid.name = "DoctorRoster"
	_grid.position = Vector2(0, 120)
	_grid.columns = 23
	_grid.add_theme_constant_override("h_separation", 2)
	_grid.add_theme_constant_override("v_separation", 2)
	_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.add_child(_grid)
	_economy = Control.new()
	_economy.name = "DeploymentSlots"
	_economy.size = Vector2(148, 12)
	_economy.position = Vector2(738, 98)
	_economy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_economy.draw.connect(_draw_quota)
	_top.add_child(_economy)
	_cost_box = Control.new()
	_cost_box.name = "DoctorDeploymentCost"
	_cost_box.position = Vector2(738, 117)
	_cost_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.add_child(_cost_box)
	var icon: Polygon2D = Polygon2D.new()
	icon.polygon = PackedVector2Array([Vector2(13, 0), Vector2(26, 13), Vector2(13, 26), Vector2(0, 13)])
	icon.color = Color(0.34, 0.72, 0.76)
	_cost_box.add_child(icon)
	var inset: Polygon2D = Polygon2D.new()
	inset.polygon = PackedVector2Array([Vector2(13, 5), Vector2(21, 13), Vector2(13, 21), Vector2(5, 13)])
	inset.color = Color("#18303c")
	icon.add_child(inset)
	_cost_label = _label(25, Color(0.93, 0.98, 1.0))
	_cost_label.position = Vector2(38, -4)
	_cost_box.add_child(_cost_label)
	_regen = _bar(Vector2(37, 28), Vector2(110, 4), Color(0.35, 0.82, 0.84))
	_regen.name = "DoctorCostRecovery"
	_regen.max_value = 1.0
	_cost_box.add_child(_regen)
	_body = PORTRAIT_SCRIPT.new() as Control
	_body.name = "DoctorPortrait"
	_body.position = Vector2(270, -4)
	_body.size = Vector2(180, 104)
	_body.z_index = 2
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.add_child(_body)
	_speech = PanelContainer.new()
	_speech.name = "DoctorSpeech"
	_speech.position = Vector2(470, 14)
	_speech.size = Vector2(410, 58)
	_speech.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speech.add_theme_stylebox_override("panel", MenuStyle.comm_panel())
	_speech.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_top.add_child(_speech)
	_loss = ColorRect.new()
	_loss.name = "DamageTrail"
	_loss.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_loss.color = Color("#ffe9ae")
	_loss.hide()
	_hp_bar.add_child(_loss)
	if dialogue != null:
		dialogue.call("attach", _speech)
	_speech.visible = false
	if _takeover():
		_arrange_takeover()
	get_viewport().size_changed.connect(_layout)
	_layout()
	if OS.is_debug_build():
		_debug = _label(9, Color(0.75, 1.0, 0.75))
		_debug.name = "DoctorDebug"
		_debug.position = Vector2(12, 120)
		_debug.visible = false
		add_child(_debug)
	_apply_intel(true)

## 接管布局：藏起博士本人，时间条换下生命条，其余控件上移填补半身像的位置。
func _arrange_takeover() -> void:
	_body.visible = false
	_hp_bar.name = "DoctorTakeoverTime"
	_hp_bar.max_value = maxf(1.0, float(_controller.get("takeover_total")))
	_hp_bar.value = _hp_bar.max_value
	for control: Control in [_hp_bar, _hp_label, _grid, _cost_box]:
		control.position.y -= TAKEOVER_LIFT
	_speech.position = TAKEOVER_SPEECH

## 每帧节流刷新；生命条每帧直读账本。
func _process(delta: float) -> void:
	if _controller == null or not is_instance_valid(_controller):
		return
	var ledger: DoctorLedger = _controller.get("ledger") as DoctorLedger
	if _takeover():
		_hp_bar.value = maxf(0.0, float(_controller.get("takeover_left")))
		_hp_bar.visible = not _finished
		_hp_label.visible = false
	else:
		_hp_bar.value = float(ledger.hp)
		var directive: Node = _controller.get("directives") as Node
		var title: String = "博士"
		if is_instance_valid(directive):
			var left: float = float(directive.get("orders_end")) - ledger.time
			if left > 0:
				title += "   总攻 %02d" % ceili(left)
			elif left > -10:
				title += "   整备 %02d" % ceili(left + 10)
			_hp_label.modulate = Color("ffaf65") if left > 0 else Color("81dcff") if left > -10 else Color.WHITE
		_set_text(_hp_label, title)
	var strategy: DoctorStrategy = _controller.get("strategy") as DoctorStrategy
	if strategy != null:
		_body.call("set_posture", strategy.posture)
	_regen.value = 1.0 if ledger.cost >= ledger.cost_cap() else fposmod(ledger.cost, 1.0)
	if _finished:
		return
	_refresh_left -= delta
	if _refresh_left > 0.0:
		return
	_refresh_left = REFRESH_SECONDS
	_apply_intel(false)
	_layout()
	_refresh_cards(ledger)
	if _debug != null and _debug.visible:
		_debug.text = debug_text()

## 开发构建 F9 开关调试视图（正式导出不建该控件）。
func _unhandled_key_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if _debug != null and key != null and key.pressed and not key.echo and key.keycode == KEY_F9:
		_debug.visible = not _debug.visible
		get_viewport().set_input_as_handled()

## 调试文本：账本、当前计划、前四候选与最近解释。
func debug_text() -> String:
	var ledger: DoctorLedger = _controller.get("ledger") as DoctorLedger
	var plan: Dictionary = _controller.get("plan") as Dictionary
	var lines: PackedStringArray = PackedStringArray()
	lines.append("费用 %.1f(预留%.0f)/%d  额度 %d+%d/%d  生命 %d%%  事务 %d" % [ledger.cost, ledger.reserved_cost, int(ledger.cost_cap()), ledger.quota_used, ledger.reserved_quota, ledger.quota_cap(), ledger.hp, (_controller.get("jobs") as Array).size()])
	var strategy: DoctorStrategy = _controller.get("strategy") as DoctorStrategy
	if strategy != null:
		var posture_scores: PackedStringArray = PackedStringArray()
		for key: String in DoctorStrategy.POSTURES:
			posture_scores.append("%s%.2f" % [str(DoctorStrategy.NAMES[key]), float(strategy.scores.get(key, 0.0))])
		lines.append("态势 %s  [%s]" % [strategy.display_name(), " ".join(posture_scores)])
	var profile: DoctorProfile = _controller.get("profile") as DoctorProfile
	if profile != null:
		lines.append(profile.describe())
	lines.append("计划 %s %.2f -> %s" % [str(plan.get("type", "-")), float(plan.get("score", 0.0)), str(plan.get("target", "-"))])
	var scores: Array = (_controller.get("tactics") as DoctorTactics).last_scores
	for index: int in range(mini(4, scores.size())):
		lines.append("  %s %.2f" % [str(scores[index]["type"]), float(scores[index]["score"])])
	var history: Array = _controller.get("decision_log") as Array
	for index: int in range(maxi(0, history.size() - 4), history.size()):
		var entry: Dictionary = history[index]
		lines.append("  [%.0f] %s %s %s" % [float(entry.get("time", 0.0)), str(entry.get("event", "")), str(entry.get("plan", entry.get("slot", ""))), str(entry.get("note", entry.get("reason", "")))])
	return "\n".join(lines)

## 情报等级变化时重建可见层级（只在变化时执行）。
func _apply_intel(force: bool) -> void:
	var ledger: DoctorLedger = _controller.get("ledger") as DoctorLedger
	var level: int = 4 if _takeover() else ledger.intel_level()
	if level == _intel_shown and not force:
		return
	_intel_shown = level
	_grid.visible = level >= 1
	if level >= 1 and _cards.is_empty():
		_build_cards(ledger)
	_economy.visible = level >= 2 and not _takeover()
	_cost_box.visible = level >= 4

## 名册显示顺序：按初始费用从低到高，同价保持名册原序，同种编制因此仍相邻。
func _sorted_slots(ledger: DoctorLedger) -> Array[Dictionary]:
	var rank: Dictionary = {}
	for index: int in range(ledger.slots.size()):
		rank[str(ledger.slots[index]["slot_id"])] = index
	var order: Array[Dictionary] = ledger.slots.duplicate()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var price_a: int = ledger.roster.price(str(a["definition_id"]), 0)
		var price_b: int = ledger.roster.price(str(b["definition_id"]), 0)
		return price_a < price_b if price_a != price_b else int(rank[str(a["slot_id"])]) < int(rank[str(b["slot_id"])]))
	return order

## 一槽一卡，按初始费用排列、顺序固定；本模式不可用的编制不建卡。
func _build_cards(ledger: DoctorLedger) -> void:
	var allowed_count: int = 0
	for entry: Dictionary in ledger.slots:
		if bool(_controller.call("allows", str(entry["definition_id"]))):
			allowed_count += 1
	_grid.columns = maxi(1, allowed_count)
	if _takeover():
		_grid.position.x = (BAR_WIDTH - float(allowed_count) * (CARD_SIZE.x + 2.0) + 2.0) * 0.5
	for entry: Dictionary in _sorted_slots(ledger):
		var definition_id: String = str(entry["definition_id"])
		if not bool(_controller.call("allows", definition_id)):
			continue
		var root: Control = Control.new()
		root.custom_minimum_size = CARD_SIZE
		root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var back: ColorRect = ColorRect.new()
		back.color = Color(0.08, 0.1, 0.14, 0.82)
		back.size = CARD_SIZE
		back.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(back)
		var portrait: TextureRect = TextureRect.new()
		portrait.texture = _portrait(ledger, definition_id)
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.position = Vector2(2, 2)
		portrait.size = Vector2(CARD_SIZE.x - 4, CARD_SIZE.x - 4)
		portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(portrait)
		if definition_id == "flag":
			var flag: ColorRect = ColorRect.new()
			flag.color = Color(0.32, 0.62, 0.95)
			flag.position = Vector2(3, 3)
			flag.size = Vector2(7, 5)
			flag.mouse_filter = Control.MOUSE_FILTER_IGNORE
			root.add_child(flag)
		var dim: ColorRect = ColorRect.new()
		dim.color = UNAFFORDABLE_TINT
		dim.position = portrait.position
		dim.size = portrait.size
		dim.visible = false
		dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(dim)
		var mask: ColorRect = ColorRect.new()
		mask.color = COOLDOWN_TINT
		mask.position = portrait.position
		mask.size = portrait.size
		mask.visible = false
		mask.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(mask)
		var deployed: ColorRect = ColorRect.new()
		deployed.position = Vector2(2, 0)
		deployed.size = Vector2(CARD_SIZE.x - 4, 2)
		var point: Polygon2D = Polygon2D.new()
		point.polygon = PackedVector2Array([Vector2(7, 2), Vector2(17, 2), Vector2(12, 7)])
		deployed.add_child(point)
		deployed.mouse_filter = Control.MOUSE_FILTER_IGNORE
		deployed.hide()
		root.add_child(deployed)
		var price: PriceRail = PriceRail.new()
		price.name = "PriceRail"
		price.position = Vector2(0, CARD_SIZE.y)
		price.size = Vector2(CARD_SIZE.x, 12)
		price.mouse_filter = Control.MOUSE_FILTER_IGNORE
		price.hide()
		root.add_child(price)
		_grid.add_child(root)
		_cards[str(entry["slot_id"])] = {"root": root, "mask": mask, "dim": dim,
			"definition_id": definition_id, "deployed": deployed, "price": price}

## 额度随预留即时扣空，每五格留一道间隙。
func _draw_quota() -> void:
	_economy.draw_rect(Rect2(Vector2.ZERO, _economy.size), Color("#111b28df"))
	for i: int in range(_quota.y):
		var x: float = 3.0 + i * 6.0 + floorf(i / 5.0) * 6.0
		_economy.draw_rect(Rect2(x, 2, 5, 8), Color("#a2e6e7") if i < _quota.x else Color("#3c5162"))

## 刷新卡片：下次部署费用不足的卡片变暗；冷却遮罩只在情报2起出现；双排费用刻度情报3起；当前费用情报4起。
func _refresh_cards(ledger: DoctorLedger) -> void:
	var level: int = _intel_shown
	if level >= 2:
		var next: Vector2i = Vector2i(ledger.available_quota(), ledger.quota_cap())
		if _quota != next:
			_quota = next
			_economy.queue_redraw()
	if level >= 4:
		_set_text(_cost_label, str(floori(ledger.available_cost())))
	for slot_id: Variant in _cards:
		var card: Dictionary = _cards[slot_id]
		var entry: Dictionary = ledger.slot(str(slot_id))
		var state: String = str(entry["state"])
		var mask: ColorRect = card["mask"] as ColorRect
		var cooling: bool = level >= 2 and state == DoctorLedger.COOLDOWN
		var cost: float = float(ledger.price_of(str(slot_id)))
		(card["dim"] as ColorRect).visible = cost > ledger.available_cost() + DoctorLedger.EPSILON
		var deployed: ColorRect = card["deployed"] as ColorRect
		deployed.visible = level >= 2 and state in [DoctorLedger.RESERVED, DoctorLedger.DESCENDING, DoctorLedger.ACTIVE]
		deployed.modulate = Color("#ffb25d") if state == DoctorLedger.ACTIVE else Color("#fff3b0")
		(deployed.get_child(0) as Polygon2D).visible = state == DoctorLedger.ACTIVE
		var price: PriceRail = card["price"] as PriceRail
		price.visible = level >= 3
		if price.visible:
			price.update_price(int(cost))
		mask.visible = cooling
		if cooling:
			var duration: float = float(ledger.roster.definition(str(card["definition_id"])).get("cooldown", 30.0))
			var ratio: float = clampf(float(entry["cooldown_left"]) / maxf(duration, 0.01), 0.0, 1.0)
			mask.size.y = ceilf((CARD_SIZE.y - 4.0) * ratio)
			mask.position.y = CARD_SIZE.y - 2.0 - mask.size.y

## 部署虚影起点：该槽头像卡在屏幕上的中心；卡片未建（情报0）或已收起时取槽栏位置的顶部中央。
func card_screen_point(slot_id: String) -> Vector2:
	var card: Dictionary = _cards.get(slot_id, {}) as Dictionary
	var root: Control = card.get("root") as Control if not card.is_empty() else null
	if root != null and root.is_visible_in_tree():
		return root.get_global_rect().get_center()
	var view: Rect2 = get_viewport().get_visible_rect()
	return Vector2(view.position.x + view.size.x * 0.58, view.position.y + 40.0)

## 部署虚影外观：成员实际素材首帧（与头像卡同法裁切，按演员缓存）。
func actor_texture(actor_id: String) -> Texture2D:
	if _portraits.has(actor_id):
		return _portraits[actor_id] as Texture2D
	var frames: SpriteFrames = null
	var animation: StringName = &"move"
	if Chapter5BossCatalog.is_boss_actor(actor_id):
		var config: EnemyConfig = Chapter5BossCatalog.boss_config(actor_id)
		if config != null:
			frames = config.enemy_frames
			animation = config.move_animation_name
	else:
		var actor: Chapter4ActorConfig = Chapter5UnitCatalog.actor_config(actor_id)
		if actor != null:
			frames = actor.enemy_frames
	var texture: Texture2D = null
	if frames != null:
		if not frames.has_animation(animation):
			var names: PackedStringArray = frames.get_animation_names()
			animation = StringName(names[0]) if not names.is_empty() else &""
		if animation != &"" and frames.get_frame_count(animation) > 0:
			texture = _cropped(frames.get_frame_texture(animation, 0))
	_portraits[actor_id] = texture
	return texture

## 直接从账本读扣血后的位置，连续失守时从上一段残条的右端接续。
func flash_damage(_gate_id: String, damage: int) -> void:
	if _loss == null or damage <= 0 or _takeover():
		return
	var ledger: DoctorLedger = _controller.get("ledger") as DoctorLedger
	_hp_bar.value = ledger.hp
	var left: float = BAR_WIDTH * _hp_bar.ratio
	var right: float = minf(BAR_WIDTH, left + BAR_WIDTH * float(damage) / _hp_bar.max_value)
	if _loss_tween != null and _loss_tween.is_valid():
		right = maxf(right, _loss.position.x + _loss.size.x)
		_loss_tween.kill()
	_loss.position = Vector2(left, 1)
	_loss.size = Vector2(right - left, 12)
	_loss.show()
	_loss_tween = _loss.create_tween()
	_loss_tween.tween_property(_loss, "size:x", 0.0, 0.42).set_delay(0.085).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_loss_tween.tween_callback(_loss.hide)

## 费用区独立亮起再回落，避免覆盖同一时刻的失守反馈。
func note_income(_source: String, amount: float) -> void:
	if _cost_box == null or _intel_shown < 4 or amount <= 0.0:
		return
	if _income_tween != null:
		_income_tween.kill()
	_cost_box.modulate = Color(1.1, 1.8, 1.6)
	_income_tween = _cost_box.create_tween()
	_income_tween.tween_property(_cost_box, "modulate", Color.WHITE, 0.45)

## 接管插曲：直接展示费用与冷却，不显示博士本人、生命与额度。
func _takeover() -> bool:
	return str(_controller.get("mode")) == "takeover"

## 战斗结束：停止刷新，卡片收起。
func set_finished(_reason: String) -> void:
	_finished = true
	if _grid != null:
		_grid.visible = false
	if _economy != null:
		_economy.visible = false
	if _cost_box != null:
		_cost_box.visible = false

## 实际队长素材首帧作为编制头像（按演员缓存，与部署虚影共用）。
func _portrait(ledger: DoctorLedger, definition_id: String) -> Texture2D:
	var definition: Dictionary = ledger.roster.definition(definition_id)
	return actor_texture(str(definition.get("leader_actor", "")))

## 素材帧四周留白很大：按非透明像素裁出角色本身（只在建卡时执行一次）。
func _cropped(source: Texture2D) -> Texture2D:
	if source == null:
		return null
	var image: Image = source.get_image()
	if image == null or image.is_empty():
		return source
	if image.is_compressed():
		image.decompress()
	var used: Rect2i = image.get_used_rect()
	if used.size.x <= 0 or used.size.y <= 0:
		return source
	var side: int = maxi(used.size.x, used.size.y)
	var square: Rect2i = Rect2i(used.position + used.size / 2 - Vector2i(side, side) / 2, Vector2i(side, side)).intersection(Rect2i(Vector2i.ZERO, image.get_size()))
	return ImageTexture.create_from_image(image.get_region(square))

## 统一像素字体标签。
func _label(size: int, color: Color) -> Label:
	var label: Label = Label.new()
	label.add_theme_font_override("font", PIXEL_FONT)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 3)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

## 只在文本变化时写入。
func _set_text(label: Label, text: String) -> void:
	if _text_cache.get(label.get_instance_id(), null) == text:
		return
	_text_cache[label.get_instance_id()] = text
	label.text = text

## 按队伍实际宽度与右上货币预留空间，容量和窗口变化时整体收放。
func _layout() -> void:
	var view: Vector2 = get_viewport().get_visible_rect().size
	var left: float = view.x * 0.18
	var room: Node = get_tree().current_scene
	var squad: Node = room.get_node_or_null("MainlineSquad") if room != null else null
	if squad != null and squad.has_method("party_hud_rect"):
		var party: Rect2 = squad.call("party_hud_rect") as Rect2
		left = maxf(left, party.end.x + 12.0)
	var reserve: float = 172.0 if room != null and room.get_node_or_null("Chapter4LootUI") != null else 16.0
	var available: float = maxf(1.0, view.x - left - reserve)
	var factor: float = minf(1.0, available / _top.size.x)
	_top.scale = Vector2.ONE * factor
	_top.position = Vector2(left, 4)

## 统一血条与费用回复条的深色底框和像素直角填色。
func _bar(at: Vector2, dimensions: Vector2, color: Color) -> ProgressBar:
	var bar: ProgressBar = ProgressBar.new()
	bar.position = at
	bar.size = dimensions
	bar.show_percentage = false
	bar.add_theme_font_size_override("font_size", 1)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back: StyleBoxFlat = StyleBoxFlat.new()
	back.bg_color = Color(0.03, 0.04, 0.06, 1.0)
	back.border_color = Color(0.4, 0.47, 0.51)
	back.set_border_width_all(1)
	var fill: StyleBoxFlat = StyleBoxFlat.new()
	fill.bg_color = color
	bar.add_theme_stylebox_override("background", back)
	bar.add_theme_stylebox_override("fill", fill)
	bar.set_deferred("size", dimensions)
	return bar
