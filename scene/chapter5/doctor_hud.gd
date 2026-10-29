## ===== 博士HUD：顶部生命条、费用/额度、24槽纯头像固定单行（情报分级遮蔽）、红色冷却遮罩与对白字幕 =====
## 情报：0 只有生命条（费用机制与回费单位改由开战剧情 chapter5_doctor_intro 交代）；1 编制；2 冷却与状态、额度；3 下次费用；4 当前费用与实际回复速度。
## 未知内容不画、不排序、不高亮、无提示框；头像取实际队长素材首帧，只裁一次并缓存；只在数值变化时改文本。
extends CanvasLayer

const PIXEL_FONT: Font = preload("res://resources/font/IPix.ttf")
const SHARED_THEME: Theme = preload("res://resources/ui/floor2_shared_theme.tres")
const CARD_SIZE: Vector2 = Vector2(32, 32) ## 单张槽卡尺寸。
const BAR_WIDTH: float = 560.0 ## 槽栏宽度，可容纳每行13张卡。
const REFRESH_SECONDS: float = 0.1 ## 卡片刷新间隔（冷却秒数低频更新）。
const COOLDOWN_TINT: Color = Color(0.85, 0.08, 0.08, 0.55) ## 半透明红色冷却遮罩。

var _controller: Node = null ## 博士指挥。
var _hp_bar: ProgressBar = null ## 博士生命条。
var _hp_label: Label = null ## 生命标题。
var _economy: Label = null ## 费用/额度/回复速度。
var _grid: GridContainer = null ## 固定单行头像，不滚动。
var _cards: Dictionary = {} ## 槽ID -> {root, portrait, mask, timer, badge, state}。
var _portraits: Dictionary = {} ## 编制ID -> 头像纹理缓存。
var _refresh_left: float = 0.0 ## 刷新节流。
var _intel_shown: int = -1 ## 已应用的情报等级。
var _text_cache: Dictionary = {} ## 控件 -> 上次文本，避免无变化重设。
var _flash: Label = null ## 门伤害提示。
var _finished: bool = false ## 战斗已结束，HUD 冻结。
var _debug: Label = null ## 开发构建 F9 调试视图：候选得分、当前目标、不部署原因与账本。

## 建立整套HUD；dialogue 节点的字幕挂在本层。
func setup(controller: Node, dialogue: Node) -> void:
	_controller = controller
	layer = 8
	var top: VBoxContainer = VBoxContainer.new()
	top.name = "DoctorTop"
	top.theme = SHARED_THEME
	top.anchor_left = 0.18
	top.anchor_right = 0.98
	top.offset_left = 8.0
	top.offset_right = -8.0
	top.offset_top = 0.0
	top.add_theme_constant_override("separation", 3)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top)
	_hp_label = _label(12, Color(1.0, 1.0, 0.35))
	_hp_label.text = "博士"
	_hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_child(_hp_label)
	_hp_bar = ProgressBar.new()
	_hp_bar.custom_minimum_size = Vector2(320, 8)
	_hp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hp_bar.show_percentage = false
	_hp_bar.max_value = 100.0
	_hp_bar.value = 100.0
	_hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(_hp_bar)
	_economy = _label(10, Color(0.85, 0.92, 1.0))
	_economy.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_child(_economy)
	_grid = GridContainer.new()
	_grid.name = "DoctorRoster"
	_grid.columns = 24
	_grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_grid.add_theme_constant_override("h_separation", 2)
	_grid.add_theme_constant_override("v_separation", 2)
	_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(_grid)
	_flash = _label(12, Color(1.0, 0.55, 0.4))
	_flash.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_flash.modulate.a = 0.0
	top.add_child(_flash)
	if dialogue != null:
		dialogue.call("attach", top)
	if OS.is_debug_build():
		_debug = _label(9, Color(0.75, 1.0, 0.75))
		_debug.name = "DoctorDebug"
		_debug.position = Vector2(12, 120)
		_debug.visible = false
		add_child(_debug)
	_apply_intel(true)

## 每帧节流刷新；生命条每帧直读账本。
func _process(delta: float) -> void:
	if _controller == null or not is_instance_valid(_controller):
		return
	var ledger: DoctorLedger = _controller.get("ledger") as DoctorLedger
	if _takeover():
		_hp_bar.visible = false
		_set_text(_hp_label, "博士接管  %ds" % ceili(maxf(0.0, float(_controller.get("takeover_left")))) if not _finished else "博士接管结束")
	else:
		_hp_bar.value = float(ledger.hp)
		_set_text(_hp_label, "博士  %d%%" % ledger.hp)
	if _finished:
		return
	_refresh_left -= delta
	if _refresh_left > 0.0:
		return
	_refresh_left = REFRESH_SECONDS
	_apply_intel(false)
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
	_economy.visible = level >= 2

## 一槽一卡，同种编制相邻、顺序固定；本模式不可用的编制不建卡。
func _build_cards(ledger: DoctorLedger) -> void:
	var allowed_count: int = 0
	for entry: Dictionary in ledger.slots:
		if bool(_controller.call("allows", str(entry["definition_id"]))):
			allowed_count += 1
	_grid.columns = maxi(1, allowed_count)
	for entry: Dictionary in ledger.slots:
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
		var mask: ColorRect = ColorRect.new()
		mask.color = COOLDOWN_TINT
		mask.position = portrait.position
		mask.size = portrait.size
		mask.visible = false
		mask.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(mask)
		var timer: Label = _label(12, Color.WHITE)
		timer.position = portrait.position
		timer.size = portrait.size
		timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		timer.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		root.add_child(timer)
		_grid.add_child(root)
		_cards[str(entry["slot_id"])] = {"root": root, "mask": mask, "timer": timer,
			"definition_id": definition_id}

## 刷新卡片：冷却遮罩只在情报2起出现；价格角标情报3起；当前费用情报4起。
func _refresh_cards(ledger: DoctorLedger) -> void:
	var level: int = _intel_shown
	if level >= 2:
		var text: String = "额度 %d/%d" % [ledger.available_quota(), ledger.quota_cap()]
		if level >= 4:
			text = "费用 %d/%d  ·  回复 %.1f/s  ·  " % [floori(ledger.available_cost()), int(ledger.cost_cap()), ledger.income_rate()] + text
		var strategy: DoctorStrategy = _controller.get("strategy") as DoctorStrategy
		if strategy != null:
			text = "态势 %s  ·  " % strategy.display_name() + text
		_set_text(_economy, text)
	for slot_id: Variant in _cards:
		var card: Dictionary = _cards[slot_id]
		var entry: Dictionary = ledger.slot(str(slot_id))
		var state: String = str(entry["state"])
		var mask: ColorRect = card["mask"] as ColorRect
		var timer: Label = card["timer"] as Label
		var cooling: bool = level >= 2 and state == DoctorLedger.COOLDOWN
		mask.visible = cooling
		_set_text(timer, "%d" % ceili(float(entry["cooldown_left"])) if cooling else "")

## 部署虚影起点：该槽头像卡在屏幕上的中心；卡片未建（情报0）或已收起时取槽栏位置的顶部中央。
func card_screen_point(slot_id: String) -> Vector2:
	var card: Dictionary = _cards.get(slot_id, {}) as Dictionary
	var root: Control = card.get("root") as Control if not card.is_empty() else null
	if root != null and root.is_visible_in_tree():
		return root.get_global_rect().get_center()
	var view: Rect2 = get_viewport().get_visible_rect()
	return Vector2(view.position.x + view.size.x * 0.58, view.position.y + 40.0)

## 部署虚影外观：与该槽头像卡同一张队长头像（按编制缓存）。
func card_texture(slot_id: String) -> Texture2D:
	var ledger: DoctorLedger = _controller.get("ledger") as DoctorLedger
	var definition_id: String = str(ledger.slot(slot_id).get("definition_id", ""))
	return _portrait(ledger, definition_id) if not definition_id.is_empty() else null

## 门首次攻陷的伤害提示。
func flash_damage(gate_id: String, damage: int) -> void:
	if _flash == null or damage <= 0:
		return
	_flash.text = "%s 攻陷 · 博士 -%d%%" % [gate_id, damage]
	_flash.modulate.a = 1.0
	var tween: Tween = _flash.create_tween()
	tween.tween_interval(1.6)
	tween.tween_property(_flash, "modulate:a", 0.0, 0.8)

## 回费提示：情报4前不显示数额，避免泄露费用。
func note_income(source: String, amount: float) -> void:
	if _flash == null or _intel_shown < 4:
		return
	_flash.text = "%s · 博士费用 +%d" % [source, roundi(amount)]
	_flash.modulate.a = 1.0
	var tween: Tween = _flash.create_tween()
	tween.tween_interval(1.0)
	tween.tween_property(_flash, "modulate:a", 0.0, 0.6)

## 教学接管：直接展示费用、下次价格与冷却，不显示博士生命。
func _takeover() -> bool:
	return str(_controller.get("mode")) == "takeover"

## 战斗结束：停止刷新，卡片收起。
func set_finished(_reason: String) -> void:
	_finished = true
	if _grid != null:
		_grid.visible = false
	if _economy != null:
		_economy.visible = false

## 实际队长素材首帧作为头像，按编制缓存。
func _portrait(ledger: DoctorLedger, definition_id: String) -> Texture2D:
	if _portraits.has(definition_id):
		return _portraits[definition_id] as Texture2D
	var definition: Dictionary = ledger.roster.definition(definition_id)
	var leader: String = str(definition.get("leader_actor", ""))
	var frames: SpriteFrames = null
	var animation: StringName = &"move"
	if Chapter5BossCatalog.is_boss_actor(leader):
		var config: EnemyConfig = Chapter5BossCatalog.boss_config(leader)
		if config != null:
			frames = config.enemy_frames
			animation = config.move_animation_name
	else:
		var actor: Chapter4ActorConfig = Chapter5UnitCatalog.actor_config(leader)
		if actor != null:
			frames = actor.enemy_frames
	var texture: Texture2D = null
	if frames != null:
		if not frames.has_animation(animation):
			var names: PackedStringArray = frames.get_animation_names()
			animation = StringName(names[0]) if not names.is_empty() else &""
		if animation != &"" and frames.get_frame_count(animation) > 0:
			texture = _cropped(frames.get_frame_texture(animation, 0))
	_portraits[definition_id] = texture
	return texture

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
