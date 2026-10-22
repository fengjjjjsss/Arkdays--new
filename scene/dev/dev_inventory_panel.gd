## ===== 开发构筑面板：两个目录共用现行注册表，直接调整本局持有状态 =====
extends PanelContainer

var _columns: Dictionary = {} ## 两类表格各自独立显示。
var _heading: Label = null ## 当前表格标题。
var _lists: Dictionary = {} ## 类别到列表控件。
var _searches: Dictionary = {} ## 类别到搜索栏。
var _details: Dictionary = {} ## 类别到详情文字。
var _adds: Dictionary = {} ## 类别到获取按钮。
var _removes: Dictionary = {} ## 类别到删除按钮。
var _selected: Dictionary = {} ## 类别到选中条目ID。
var _was_paused: bool = false ## 恢复打开前的暂停状态。

## 建立两类独立表格，每次只显示当前类别。
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	offset_left = 30.0
	offset_top = 24.0
	offset_right = -30.0
	offset_bottom = -24.0
	add_theme_font_override("font", load("res://resources/font/IPix.ttf"))
	var outer: VBoxContainer = VBoxContainer.new()
	add_child(outer)
	var heading: Label = Label.new()
	_heading = heading
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer.add_child(heading)
	var columns: HBoxContainer = HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(columns)
	_build_column(columns, "effect", "角色效果 · 按角色与等级选择")
	_build_column(columns, "collectible", "全队藏品")
	var back: Button = Button.new()
	back.text = "返回开发菜单"
	back.pressed.connect(close)
	outer.add_child(back)
	hide()

## 每列独立搜索、选择、查看说明与修改持有状态。
func _build_column(parent: HBoxContainer, kind: String, title: String) -> void:
	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(column)
	_columns[kind] = column
	var label: Label = Label.new()
	label.text = title
	column.add_child(label)
	var search: LineEdit = LineEdit.new()
	search.placeholder_text = "搜索名称、角色或ID"
	column.add_child(search)
	_searches[kind] = search
	search.text_changed.connect(func(_text: String) -> void: _refresh(kind))
	var list: ItemList = ItemList.new()
	list.name = "Effects" if kind == "effect" else "Collectibles"
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.custom_minimum_size = Vector2(0.0, 180.0)
	list.item_selected.connect(_select.bind(kind))
	column.add_child(list)
	_lists[kind] = list
	var detail: RichTextLabel = RichTextLabel.new()
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.scroll_active = true
	detail.custom_minimum_size.y = 100.0
	column.add_child(detail)
	_details[kind] = detail
	var actions: HBoxContainer = HBoxContainer.new()
	column.add_child(actions)
	var add: Button = Button.new()
	add.text = "获取指定等级" if kind == "effect" else "获取一件"
	add.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add.pressed.connect(_change.bind(kind, false))
	actions.add_child(add)
	_adds[kind] = add
	var remove: Button = Button.new()
	remove.text = "删除该系列" if kind == "effect" else "删除一件"
	remove.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	remove.pressed.connect(_change.bind(kind, true))
	actions.add_child(remove)
	_removes[kind] = remove

## 打开时冻结战斗，关闭后恢复原先暂停状态。
func open(kind: String = "effect") -> void:
	if not _columns.has(kind):
		return
	if visible:
		return
	_was_paused = get_tree().paused
	get_tree().paused = true
	for key: String in _columns:
		(_columns[key] as Control).visible = key == kind
	_heading.text = "开发工具 · %s（仅调整本局，不永久解锁）" % ("角色效果" if kind == "effect" else "全队藏品")
	show()
	_refresh("effect")
	_refresh("collectible")
	(_searches[kind] as LineEdit).grab_focus()

## 不改变外部暂停菜单所持有的暂停状态。
func close() -> void:
	if not visible:
		return
	hide()
	get_tree().paused = _was_paused

## 读取完整目录，不受章节、招募或永久解锁过滤。
func entries(kind: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if kind == "effect":
		for id: String in EffectCatalog.all_effect_ids():
			var row: Dictionary = EffectCatalog.effect_row(id)
			result.append({"id": id, "label": EffectCatalog.effect_label(id), "description": EffectCatalog.description_of(str(row["series_id"]), int(row["level"])), "enabled": true})
	else:
		for row: Dictionary in CollectibleCatalog.config().get("collectibles", []):
			result.append({"id": str(row["collectible_id"]), "label": str(row["display_name"]), "description": str(row.get("description", "")), "enabled": bool(row.get("enabled", false))})
	return result

## 刷新持有标记并保留原选项与滚动位置。
func _refresh(kind: String) -> void:
	var list: ItemList = _lists[kind] as ItemList
	var scroll: float = list.get_v_scroll_bar().value
	var query: String = (_searches[kind] as LineEdit).text.strip_edges().to_lower()
	list.clear()
	for row: Dictionary in entries(kind):
		var id: String = str(row["id"])
		var label: String = str(row["label"])
		if not query.is_empty() and not (label + " " + id).to_lower().contains(query):
			continue
		var status: String = ""
		if kind == "effect":
			var effect: Dictionary = EffectCatalog.effect_row(id)
			var level: int = GameState.get_effect_level(str(effect["character"]), str(effect["series_id"]))
			status = " [持有%s]" % EffectCatalog.roman(level) if level > 0 else ""
		else:
			var count: int = int(GameState.collectibles.get(id, 0))
			status = " [持有%d]" % count if count > 0 else ""
		if not bool(row["enabled"]):
			status += " [未实现]"
		var index: int = list.add_item(label + status + " · " + id)
		list.set_item_metadata(index, row)
		list.set_item_tooltip(index, str(row["description"]))
		if str(_selected.get(kind, "")) == id:
			list.select(index)
	list.get_v_scroll_bar().set_deferred("value", scroll)
	_update_detail(kind)

## 记录选中ID，详情和按钮状态跟随当前真实持有量。
func _select(index: int, kind: String) -> void:
	var row: Dictionary = (_lists[kind] as ItemList).get_item_metadata(index)
	_selected[kind] = str(row["id"])
	_update_detail(kind)

## 无有效选项时禁用按钮，避免误操作。
func _update_detail(kind: String) -> void:
	var list: ItemList = _lists[kind] as ItemList
	var selected: PackedInt32Array = list.get_selected_items()
	(_adds[kind] as Button).disabled = true
	(_removes[kind] as Button).disabled = true
	(_details[kind] as RichTextLabel).text = "选择条目查看说明。"
	if selected.is_empty():
		return
	var row: Dictionary = list.get_item_metadata(selected[0])
	var id: String = str(row["id"])
	(_details[kind] as RichTextLabel).text = str(row["label"]) + "\n" + str(row["description"])
	if kind == "effect":
		var effect: Dictionary = EffectCatalog.effect_row(id)
		var level: int = GameState.get_effect_level(str(effect["character"]), str(effect["series_id"]))
		(_adds[kind] as Button).disabled = level >= int(effect["level"])
		(_removes[kind] as Button).disabled = level <= 0
	else:
		var count: int = int(GameState.collectibles.get(id, 0))
		(_adds[kind] as Button).disabled = not bool(row["enabled"]) or (bool(CollectibleCatalog.row(id).get("unique", true)) and count > 0)
		(_removes[kind] as Button).disabled = count <= 0

## 点击后立即刷新，两列共用一次状态更新。
func _change(kind: String, remove: bool) -> void:
	if change_entry(kind, str(_selected.get(kind, "")), remove):
		_refresh("effect")
		_refresh("collectible")

## 开发授予跳过掉落前置；效果只升不降，删除清空该系列并同步检查点。
func change_entry(kind: String, id: String, remove: bool) -> bool:
	if kind == "effect":
		var row: Dictionary = EffectCatalog.effect_row(id)
		if row.is_empty():
			return false
		var role: String = GameState.normalize_role(str(row["character"]))
		var series: String = str(row["series_id"])
		var levels: Dictionary = GameState.get_role_effects(role)
		var current: int = int(levels.get(series, 0))
		if (remove and current <= 0) or (not remove and current >= int(row["level"])):
			return false
		if remove:
			levels.erase(series)
		else:
			levels[series] = int(row["level"])
		GameState.role_effect_levels[role] = levels
		if not GameState.room_checkpoint.is_empty():
			GameState.room_checkpoint["role_effects"] = GameState.role_effect_levels.duplicate(true)
	elif kind == "collectible":
		var row: Dictionary = CollectibleCatalog.row(id)
		if row.is_empty():
			return false
		var count: int = int(GameState.collectibles.get(id, 0))
		if remove:
			if count <= 0:
				return false
			if count == 1:
				GameState.collectibles.erase(id)
			else:
				GameState.collectibles[id] = count - 1
		else:
			if not bool(row.get("enabled", false)) or (bool(row.get("unique", true)) and count > 0):
				return false
			GameState.collectibles[id] = count + 1
	else:
		return false
	GameState.apply_collectible_capacity()
	for actor: Node in get_tree().get_nodes_in_group(&"player"):
		if actor.has_method("get_max_health"):
			actor.set("current_hp", minf(float(actor.get("current_hp")), float(actor.call("get_max_health"))))
			actor.emit_signal("hp_changed", float(actor.get("current_hp")))
	return true