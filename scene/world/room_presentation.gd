## ===== 房间呈现：保留注册身份，只清洗玩家看到的标题与路线类别 =====
extends RefCounted
class_name RoomPresentation

## 去掉开头的关卡编号；保留原名正文，不修改注册表或开发菜单。
static func title_without_number(value: String) -> String:
	var prefix: RegEx = RegEx.new()
	prefix.compile("(?i)^\\s*[0-9]+\\s*-\\s*(?:NO\\.?\\s*)?[0-9]+(?:\\s*[·:：、]\\s*|\\s+|(?=[^0-9A-Za-z]))")
	return prefix.sub(value, "").strip_edges()

const EARLY_REGISTRY: String = "res://resources/config/early_floor_rooms.json"
const CHAPTER4_REGISTRY: String = "res://resources/config/chapter4_rooms.json"
static var _tiers_by_path: Dictionary = {} ## 两份路线注册表合并的 场景路径 -> 房型，首次查询时建立。

## 出口只显示目的地区域类别，未知事件及未登记类别统一保持未知。
static func area_label(tier: String) -> String:
	match tier:
		"normal":
			return "战斗的区域"
		"hard":
			return "危险的区域"
		"extreme":
			return "凶险的区域"
		"boss":
			return "险路恶敌"
		"reward", "shop", "start":
			return "安全的角落"
		_:
			return "未知的区域"

## 任意出口按目的地场景给出区域类别：固定门、章首、商店、事件与路线门统一口径。
static func area_for_path(path: String) -> String:
	if path.is_empty():
		return ""
	if is_boss_destination(path):
		return area_label("boss")
	return area_label(tier_for_destination(path))

## 目的地房型：先查路线注册表，再按场景命名归类（章首/教程/奖励/商店为安全，事件为未知）。
static func tier_for_destination(path: String) -> String:
	path = RunMode.canonical(path)
	if _tiers_by_path.is_empty():
		for registry: String in [EARLY_REGISTRY, CHAPTER4_REGISTRY]:
			var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(registry))
			if data is Dictionary:
				for row: Dictionary in (data as Dictionary).get("rooms", []):
					var scene_path: String = str(row.get("scene_path", ""))
					if not scene_path.is_empty():
						_tiers_by_path[scene_path] = str(row.get("tier", "normal"))
	if _tiers_by_path.has(path):
		return str(_tiers_by_path[path])
	var base: String = path.get_file().get_basename()
	if path.contains("/events/") or base.contains("_event_"):
		return "event"
	if base.contains("shop"):
		return "shop"
	if base == "tutorial" or base.ends_with("_start") or base.contains("reward") or path == "res://scene/chapter4/chapter4_room.tscn":
		return "start"
	if base.begins_with("floor1_") or base.begins_with("floor2_") or base.begins_with("chapter3_"):
		return "normal"
	return "event"

## 固定出口和开发直达同样按目的地判断Boss，不依赖随机路线实例。
static func is_boss_destination(path: String) -> bool:
	if RunMode.canonical(path) in [RunMode.LAYER1_BOSS_ROOM, "res://scene/floor2/floor2_arena.tscn", RunMode.LAYER2_BOSS_ROOM, "res://scene/chapter4/chapter4_boss.tscn"]:
		return true
	return false


## 共用出口字牌，按字体原生点阵排字后缩至世界尺寸，避免小字号描边吃掉笔画。
static func route_label() -> Label:
	var label: Label = Label.new()
	label.name = "RouteTitle"
	label.position = Vector2(-36, 21)
	label.size = Vector2(96, 20)
	label.scale = Vector2(0.75, 0.75)
	label.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override(&"font", preload("res://resources/font/IPix.ttf"))
	label.add_theme_font_size_override(&"font_size", 16)
	label.add_theme_color_override(&"font_outline_color", Color("#101820"))
	label.add_theme_constant_override(&"outline_size", 4)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
