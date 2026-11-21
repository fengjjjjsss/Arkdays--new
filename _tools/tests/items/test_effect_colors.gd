## ===== 效果等级文案：数值梯度、升级高亮与真实UI回归 =====
extends "res://_tools/tests/support/test_harness.gd"

var layout_enabled: bool = false ## 显式原生 --layout 验证窗口与文本布局。

## 等待 autoload 初始化完成。
func _initialize() -> void:
	layout_enabled = OS.get_cmdline_user_args().has("--layout")
	_run.call_deferred()

## 不中断后续独立回归。
## 核对数值全级展示、完整说明只高亮升级内容，B面板与选择共用着色。
func _run() -> void:
	for id_value: Variant in EffectCatalog.all_effect_ids():
		var row: Dictionary = EffectCatalog.effect_row(str(id_value))
		var markup: String = EffectCatalog.description_bbcode(str(row["series_id"]), int(row["level"]))
		var label: RichTextLabel = RichTextLabel.new()
		label.bbcode_enabled = true
		label.text = markup
		_check(not label.get_parsed_text().is_empty() and not label.get_parsed_text().contains("[color="), "valid visible description: " + str(id_value))
		var series: Dictionary = EffectCatalog.series_row(str(row["series_id"]))
		if str(row["kind"]) != EffectCatalog.KIND_NUMERIC and not (series.get("tags", []) as Array).has("纯数值"):
			_check(label.get_parsed_text() == str(row["description"]), "complete mechanism description preserved: " + str(id_value))
		label.free()
	var rewards: Script = load("res://scene/chapter4/chapter4_rewards.gd") as Script
	var mixed: String = EffectCatalog.description_bbcode("w_surprise", 2)
	_check(mixed.contains("伤害+1[/color]"), "upgraded damage value green")
	_check(mixed.contains("[color=#f08080]充能时间+1秒[/color]"), "longer recharge red")
	_check(not EffectCatalog.description_bbcode("w_recharge", 1).contains("f08080"), "shorter cooldown remains positive")
	_check(not EffectCatalog.description_bbcode("w_aftermath", 2).contains("f08080"), "enemy attack slow remains positive")
	_check(EffectCatalog.description_bbcode("sk_supply", 1).contains("[color=#f08080]对队友造成0.5法伤[/color]"), "friendly fire separately red")
	for series_id: String in ["sk_heavy_shell", "sk_vantage", "sk_long_blade", "w_ricochet"]:
		_check(EffectCatalog.description_bbcode(series_id, 1).contains("f08080"), "numeric downside stays red: " + series_id)
	var numeric: String = EffectCatalog.description_bbcode("w_attack", 3)
	_check(numeric.contains("[color=#79d591]1.5[/color]"), "current numeric level green")
	for value: String in ["0.5", "1", "2", "3"]:
		_check(numeric.contains("[color=#8f98a3]%s[/color]" % value), "other numeric level gray: " + value)
	var numeric_label: RichTextLabel = RichTextLabel.new()
	numeric_label.bbcode_enabled = true
	numeric_label.text = numeric
	_check(numeric_label.get_parsed_text() == "伤害+0.5/1/1.5/2/3", "attack ladder shows every level")
	numeric_label.text = EffectCatalog.description_bbcode("sk_attack", 3)
	_check(numeric_label.get_parsed_text() == "伤害倍率+0.1/0.2/0.3/0.4/0.5，并额外伤害+0.5", "multiple numeric fields preserve fixed bonus")
	numeric_label.text = EffectCatalog.description_bbcode("w_recharge", 1)
	_check(numeric_label.get_parsed_text() == "技能冷却-1/3秒", "cooldown keeps sign and unit")
	_check(EffectCatalog.description_bbcode("ks_insight", 2).contains("[color=#79d591]10[/color]"), "numeric tagged mechanic also shows ladder")
	_check(not EffectCatalog.description_bbcode("w_surprise", 1).contains("79d591"), "first mechanic level neutral")
	_check(not EffectCatalog.description_bbcode("w_white_fuse", 1).contains("79d591"), "single positive effect neutral")
	var upgrade: String = EffectCatalog.description_bbcode("ks_charge", 2)
	_check(upgrade.contains("[color=#79d591]2[/color]") and upgrade.contains("[color=#79d591]0.3[/color]"), "whole changed numbers green")
	_check(not upgrade.begins_with("[color=#79d591]"), "inherited positive text neutral")
	numeric_label.text = EffectCatalog.description_bbcode("sk_bayonet", 3)
	_check(numeric_label.get_parsed_text() == EffectCatalog.description_of("sk_bayonet", 3), "mechanic complete description preserved")
	_check(numeric_label.get_parsed_text().contains("20%") and numeric_label.text.contains("f08080"), "high level retains earlier range and drawback")
	numeric_label.free()
	_check(not str(rewards.call("effect_description", "sk_bayonet_3")).contains("低级效果"), "choice directly shows full current effect")
	_check(EffectCatalog.format_description_text("技能冷却-1秒", "碎骨·充能I") == EffectCatalog.description_bbcode("sk_recharge", 1), "shared text resolved by character title")
	_check(EffectCatalog.format_description_text("护盾上限+1", "藏品说明") == "护盾上限+1", "non-effect text does not turn into numeric ladder")
	_check(not EffectCatalog.description_bbcode("ks_backstab", 1).contains("f08080"), "backstab self reference is not a drawback")
	var host: Control = Control.new()
	root.add_child(host)
	var target: Button = Button.new()
	target.text = "mixed effect"
	host.add_child(target)
	RewardDetailUI._show(host, target, "W·惊喜II", EffectCatalog.description_of("w_surprise", 2), Color("c393ff"))
	var detail: RichTextLabel = host.get_node("RewardDetailLayer/RewardDetails/Body/Text") as RichTextLabel
	_check(detail != null and detail.fit_content and not detail.scroll_active, "popup uses readable content-sized rich text")
	_check(detail.text.contains("[color=#c393ff]W·惊喜II[/color]"), "title retains rarity color")
	_check(detail.text.contains("[color=#f08080]充能时间+1秒[/color]"), "shared popup shows negative segment")
	_check(detail.get_parsed_text() == "W·惊喜II\n\n" + EffectCatalog.description_of("w_surprise", 2), "popup preserves visible description")
	var suffix: String = "\n\n确认后移除该系列负面，保留等级与正面能力。"
	_check(EffectCatalog.format_description_text(EffectCatalog.description_of("w_surprise", 2) + suffix).ends_with(suffix), "shop removal warning stays outside benefit color")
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
	state.call("grant_effect", "w_attack_3")
	panel.call("_close")
	panel.call("_open")
	panel.call("show_effect_detail", "w_attack", 3)
	body = panel.get("_panel") as Control
	panel_detail = body.get_node_or_null("RewardDetailLayer/RewardDetails/Body/Text") as RichTextLabel
	_check(panel_detail != null and panel_detail.text.contains(numeric), "B panel shows numeric ladder with current level")
	RewardDetailUI._show(host, target, "W·攻击III", str(rewards.call("effect_description", "w_attack_3")), Color("c393ff"))
	_check(detail.text.contains(numeric), "selection popup uses identical numeric ladder")
	panel.call("_close")
	state.call("reset_run")
	state.set("role_effect_levels", {"w": {"w_surprise": 2}})
	panel.call("_open")
	panel.call("show_effect_detail", "w_surprise", 2)
	_check(bool(state.call("cleanse_effect", "w", "w_surprise")), "B panel fixture removes only downside")
	panel.call("_close")
	panel.call("_open")
	panel.call("show_effect_detail", "w_surprise", 2)
	body = panel.get("_panel") as Control
	panel_detail = body.get_node_or_null("RewardDetailLayer/RewardDetails/Body/Text") as RichTextLabel
	_check(panel_detail != null and not panel_detail.text.contains("充能时间") and not panel_detail.text.contains("f08080"), "B panel replaces cached old downside description")
	_check(panel_detail != null and panel_detail.get_parsed_text().contains("伤害+1"), "B panel retains positive ability")
	RewardDetailUI._show(host, target, "W·惊喜II", EffectCatalog.description_of("w_surprise", 2), Color("c393ff"))
	_check(not detail.text.contains("充能时间") and detail.get_parsed_text().contains("伤害+1"), "selection popup shows effective cleansed description")
	panel.call("_close")
	state.call("reset_run")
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
	heading.text = "效果说明：升级绿色 / 代价红色"
	host.add_child(heading)
	var note: Label = Label.new()
	note.position = Vector2(48, 90)
	note.text = "完整效果保留普通色，仅升级部分绿色，代价红色。"
	host.add_child(note)
	root.get_node("GameSettings").set("fullscreen", false)
	root.mode = Window.MODE_WINDOWED
	await process_frame
	var dimensions: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(960, 720), Vector2i(1280, 720)]
	var series: Array[String] = ["w_surprise", "sk_supply", "w_attack"]
	var names: Array[String] = ["W·惊喜II", "碎骨·军需II", "W·攻击III"]
	for index: int in range(dimensions.size()):
		root.size = dimensions[index]
		for frame: int in range(12):
			await process_frame
		var bounds: Rect2 = root.get_visible_rect()
		target.position = bounds.end - Vector2(260, 70)
		target.size = Vector2(220, 36)
		target.text = names[index]
		RewardDetailUI._show(host, target, names[index], EffectCatalog.description_of(series[index], 3 if index == 2 else 2), Color("c393ff"))
		for frame: int in range(6):
			await process_frame
		var popup: PanelContainer = host.get_node("RewardDetailLayer/RewardDetails") as PanelContainer
		var text: RichTextLabel = popup.get_node("Body/Text") as RichTextLabel
		_check(DisplayServer.window_get_size() == dimensions[index], "requested native window dimensions applied: actual=%s mode=%s" % [DisplayServer.window_get_size(), root.mode])
		_check(bounds.size == Vector2(1152, 648), "fixed logical canvas retained with letterboxing")
		_check(popup.size.x > 0 and popup.size.y > 0 and text.size.x > 0 and text.size.y > 0, "popup and rich text have nonzero layout")
		_check(bounds.encloses(popup.get_global_rect()), "edge popup stays inside logical canvas")
		_check(popup.get_global_rect().encloses(text.get_global_rect()), "rich text stays inside popup")
		_check(float(text.get_content_height()) <= text.size.y + 1.0, "all wrapped text fits without clipping")
		_check(text.text.contains("[color=#79d591]") and text.text.contains("[color=#8f98a3]" if index == 2 else "[color=#f08080]"), "required upgrade and secondary colors rendered")
		await RenderingServer.frame_post_draw
		var output: String = "D:/myproject/_artifacts/effect_ui"
		DirAccess.make_dir_recursive_absolute(output)
		_check(root.get_texture().get_image().save_png(output.path_join("effect_%d.png" % index)) == OK, "layout screenshot saved")
		print("EFFECT_COLORS_LAYOUT window=%s canvas=%s popup=%s text=%s content_height=%d" % [dimensions[index], bounds.size, popup.get_global_rect(), text.get_global_rect(), text.get_content_height()])
