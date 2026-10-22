## ===== 效果正负文案：真实富文本详情与角色面板回归 =====
extends "res://_tools/tests/support/test_harness.gd"

var layout_enabled: bool = false ## 显式原生 --layout 验证窗口与文本布局。

## 等待 autoload 初始化完成。
func _initialize() -> void:
	layout_enabled = OS.get_cmdline_user_args().has("--layout")
	_run.call_deferred()

## 不中断后续独立回归。
## 验证所有文案不变，冷却缩短/削弱敌人为绿，自身代价为红，混合段落可同窗阅读。
func _run() -> void:
	for id_value: Variant in EffectCatalog.all_effect_ids():
		var row: Dictionary = EffectCatalog.effect_row(str(id_value))
		var markup: String = EffectCatalog.description_bbcode(str(row["series_id"]), int(row["level"]))
		var label: RichTextLabel = RichTextLabel.new()
		label.bbcode_enabled = true
		label.text = markup
		_check(label.get_parsed_text() == str(row["description"]), "plain description preserved: " + str(id_value))
		label.free()
	var mixed: String = EffectCatalog.description_bbcode("w_surprise", 2)
	_check(mixed.contains("[color=#79d591]扩大小丑盒子爆炸范围，伤害+1，"), "damage and range buffs green")
	_check(mixed.contains("[color=#f08080]充能时间+1秒[/color]"), "longer recharge red")
	_check(not EffectCatalog.description_bbcode("w_recharge", 1).contains("f08080"), "shorter cooldown remains positive")
	_check(not EffectCatalog.description_bbcode("w_aftermath", 2).contains("f08080"), "enemy attack slow remains positive")
	_check(EffectCatalog.description_bbcode("sk_supply", 1).contains("[color=#f08080]对队友造成0.5法伤[/color]"), "friendly fire separately red")
	var host: Control = Control.new()
	root.add_child(host)
	var target: Button = Button.new()
	target.text = "mixed effect"
	host.add_child(target)
	RewardDetailUI._show(host, target, "稀有度标题", EffectCatalog.description_of("w_surprise", 2), Color("c393ff"))
	var detail: RichTextLabel = host.get_node("RewardDetailLayer/RewardDetails/Body/Text") as RichTextLabel
	_check(detail != null and detail.fit_content and not detail.scroll_active, "popup uses readable content-sized rich text")
	_check(detail.text.contains("[color=#c393ff]稀有度标题[/color]"), "title retains rarity color")
	_check(detail.text.contains("[color=#f08080]充能时间+1秒[/color]"), "shared popup shows negative segment")
	_check(detail.get_parsed_text() == "稀有度标题\n\n" + EffectCatalog.description_of("w_surprise", 2), "popup preserves visible description")
	var suffix: String = "\n\n确认后删除该系列全部等级。"
	_check(EffectCatalog.format_description_text(EffectCatalog.description_of("w_surprise", 2) + suffix).ends_with("[/color]" + suffix), "shop removal warning stays outside benefit color")
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	state.call("grant_effect", "w_surprise_1")
	state.call("grant_effect", "w_surprise_2")
	var panel: Node = root.get_node("CharacterPanel")
	panel.call("_open")
	panel.call("show_effect_detail", "w_surprise", 2)
	_check(str(panel.call("detail_text")) == EffectCatalog.description_of("w_surprise", 2), "B panel detail retains registered text")
	var body: Control = panel.get("_panel") as Control
	var panel_detail: RichTextLabel = body.get_node_or_null("RewardDetailLayer/RewardDetails/Body/Text") as RichTextLabel
	_check(panel_detail != null and panel_detail.text.contains("[color=#f08080]充能时间+1秒[/color]"), "B panel focus uses the same mixed colors")
	panel.call("_close")
	if layout_enabled:
		await _check_layout(host, target)
	host.queue_free()
	await process_frame
	print("EFFECT_COLORS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)

## 原生窗口在宽屏与4:3尺寸下实际排版，验证长混合说明在边缘换行与收边。
func _check_layout(host: Control, target: Button) -> void:
	_check(DisplayServer.get_name() != "headless", "layout uses native renderer")
	if DisplayServer.get_name() == "headless":
		return
	host.theme = load("res://resources/ui/floor2_shared_theme.tres") as Theme
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background: ColorRect = ColorRect.new()
	background.color = Color("111a28")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(background)
	host.move_child(background, 0)
	var heading: Label = Label.new()
	heading.position = Vector2(48, 44)
	heading.add_theme_font_size_override("font_size", 24)
	heading.text = "效果说明：正面绿色 / 负面红色"
	host.add_child(heading)
	var note: Label = Label.new()
	note.position = Vector2(48, 90)
	note.text = "标题保留稀有度色；同一效果的收益与代价分别着色。"
	host.add_child(note)
	var dimensions: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(960, 720)]
	var series: Array[String] = ["w_surprise", "sk_supply"]
	var names: Array[String] = ["W·惊喜II", "碎骨·物资I"]
	for index: int in range(dimensions.size()):
		DisplayServer.window_set_size(dimensions[index])
		for frame: int in range(12):
			await process_frame
		var bounds: Rect2 = root.get_visible_rect()
		target.position = bounds.end - Vector2(260, 70)
		target.size = Vector2(220, 36)
		target.text = names[index]
		RewardDetailUI._show(host, target, names[index], EffectCatalog.description_of(series[index], 2 if index == 0 else 1), Color("c393ff"))
		for frame: int in range(6):
			await process_frame
		var popup: PanelContainer = host.get_node("RewardDetailLayer/RewardDetails") as PanelContainer
		var text: RichTextLabel = popup.get_node("Text") as RichTextLabel
		_check(DisplayServer.window_get_size() == dimensions[index], "requested native window dimensions applied")
		_check(bounds.size == Vector2(1152, 648), "fixed logical canvas retained with letterboxing")
		_check(popup.size.x > 0 and popup.size.y > 0 and text.size.x > 0 and text.size.y > 0, "popup and rich text have nonzero layout")
		_check(bounds.encloses(popup.get_global_rect()), "edge popup stays inside logical canvas")
		_check(popup.get_global_rect().encloses(text.get_global_rect()), "rich text stays inside popup")
		_check(float(text.get_content_height()) <= text.size.y + 1.0, "all wrapped text fits without clipping")
		_check(text.text.contains("[color=#79d591]") and text.text.contains("[color=#f08080]"), "both benefit and drawback colors rendered")
		print("EFFECT_COLORS_LAYOUT window=%s canvas=%s popup=%s text=%s content_height=%d" % [dimensions[index], bounds.size, popup.get_global_rect(), text.get_global_rect(), text.get_content_height()])
