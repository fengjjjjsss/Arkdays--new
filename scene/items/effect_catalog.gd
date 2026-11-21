## ===== Effect catalogue: 奖励房效果注册表的单一来源读取器 =====
## 数据文件 resources/config/effects/effects.json —— **生成产物，不要手改**。
## 唯一源是 docs/effects.md（正文 + 附录 A 合并为准）；改完跑
## `python _tools/data/build_effects_json.py` 重新生成，再用 `--check` 校验，两者不一致会报错。
##
## 覆盖式等级：同一系列只保留最高等级（拥有 攻击III 即该系列为 3 级，取值 +1.5）。
## 本目录按 (series_id, level) 提供数值、稀有度、标签与文案，供 GameState 与效果池生成使用。
##
## 文件缺失或损坏时 ensure_loaded() 返回 false：调用方一律回退到旧行为（共享标量），
## 因此"尚未投放任何效果"时与旧版本逐帧一致。
extends RefCounted
class_name EffectCatalog

const REGISTRY_PATH: String = "res://resources/config/effects/effects.json"

const KIND_NUMERIC: String = "numeric" ## 纯数值成长系列（攻击/防御/扩容/充能/厚盾）
const KIND_CORE: String = "core" ## 核心系列，严格逐级、禁止直出
const KIND_MECHANIC: String = "mechanic" ## 机制升级系列，可配置最高直出等级
const KIND_SINGLE: String = "single" ## 独立效果，无升级链

static var _loaded: bool = false
static var _valid: bool = false
static var _series: Dictionary = {} ## series_id -> 系列行
static var _levels: Dictionary = {} ## "series_id|level" -> 等级行（已并入系列上下文）
static var _by_id: Dictionary = {} ## effect_id -> 等级行
static var _order: Array[String] = [] ## 系列出现顺序，保持文件顺序
static var _rarity_rates: Dictionary = {} ## stage 名 -> {rarity: 权重}
static var _character_names: Dictionary = {} ## character -> 显示名（W / 弑君者 / 碎骨）
static var _label_separator: String = "·" ## UI 文案里的角色与效果分隔符
static var _stage_index: Dictionary = {} ## stage 名 -> 序号（1..6，来自 _schema.stage_index）

## 惰性读取一次注册表；重复调用只读一次。
static func ensure_loaded() -> bool:
	if _loaded:
		return _valid
	_loaded = true
	_valid = false
	if not FileAccess.file_exists(REGISTRY_PATH):
		push_warning("Effect registry missing: %s" % REGISTRY_PATH)
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(REGISTRY_PATH))
	if not (parsed is Dictionary):
		push_warning("Effect registry is not a JSON object: %s" % REGISTRY_PATH)
		return false
	var root: Dictionary = parsed as Dictionary
	var schema: Variant = root.get("_schema", {})
	if schema is Dictionary:
		var stage_map: Variant = (schema as Dictionary).get("stage_index", {})
		if stage_map is Dictionary:
			_stage_index = (stage_map as Dictionary).duplicate(true)
	var rates: Variant = root.get("rarity_rates", {})
	if rates is Dictionary:
		_rarity_rates = (rates as Dictionary).duplicate(true)
	var names: Variant = root.get("character_names", {})
	if names is Dictionary:
		_character_names = (names as Dictionary).duplicate(true)
	var separator: Variant = root.get("label_separator", null)
	if separator != null and not str(separator).is_empty():
		_label_separator = str(separator)
	var raw_series: Variant = root.get("series", [])
	if not (raw_series is Array):
		return false
	for entry: Variant in raw_series as Array:
		if not (entry is Dictionary):
			continue
		_register_series(entry as Dictionary)
	_valid = not _series.is_empty()
	return _valid

## 单个系列入库，并把每个等级行展开成可独立检索的效果行。
static func _register_series(row: Dictionary) -> void:
	var series_id: String = str(row.get("series_id", ""))
	if series_id.is_empty():
		return
	var character: String = str(row.get("character", ""))
	var kind: String = str(row.get("kind", KIND_MECHANIC))
	var name: String = str(row.get("name", series_id))
	_series[series_id] = row
	if not _order.has(series_id):
		_order.append(series_id)
	var raw_levels: Variant = row.get("levels", [])
	if not (raw_levels is Array):
		return
	for level_entry: Variant in raw_levels as Array:
		if not (level_entry is Dictionary):
			continue
		var level_row: Dictionary = level_entry as Dictionary
		var level: int = int(level_row.get("level", 0))
		if level <= 0:
			continue
		var merged: Dictionary = level_row.duplicate(true)
		merged["series_id"] = series_id
		merged["character"] = character
		merged["series_name"] = name
		merged["kind"] = kind
		merged["max_direct_drop_level"] = int(row.get("max_direct_drop_level", 1))
		merged["effect_id"] = effect_id(character, series_id, level)
		_levels["%s|%d" % [series_id, level]] = merged
		_by_id[str(merged["effect_id"])] = merged


## 注册表是否可用（不可用时所有查询返回空值，调用方走旧口径）。
static func is_ready() -> bool:
	return ensure_loaded()


## effect_id 由系列与等级确定性生成（series_id 全局唯一），供存档与探针比对。
static func effect_id(character: String, series_id: String, level: int) -> String:
	return "%s_%d" % [series_id, level]


## 系列在本局模式下可直接刷出的最高等级：战斗模式优先取 battle_max_direct_drop_level，缺省与剧情模式同取 max_direct_drop_level。
static func direct_drop_level(series_id: String) -> int:
	var row: Dictionary = series_row(series_id)
	var direct: int = int(row.get("max_direct_drop_level", 1))
	if RunMode.is_battle():
		return int(row.get("battle_max_direct_drop_level", direct))
	return direct


## 系列行（含 name/kind/max_direct_drop_level/allowed_pool_types）。
static func series_row(series_id: String) -> Dictionary:
	if not ensure_loaded():
		return {}
	var row: Variant = _series.get(series_id, null)
	if row is Dictionary:
		return row as Dictionary
	return {}


## 某一等级的效果行；越界返回空字典。
static func level_row(series_id: String, level: int) -> Dictionary:
	if not ensure_loaded():
		return {}
	var row: Variant = _levels.get("%s|%d" % [series_id, level], null)
	if row is Dictionary:
		return row as Dictionary
	return {}


## 按 effect_id 查效果行（grant_effect 与 UI 使用）。
static func effect_row(target_effect_id: String) -> Dictionary:
	if not ensure_loaded():
		return {}
	var row: Variant = _by_id.get(target_effect_id, null)
	if row is Dictionary:
		return row as Dictionary
	return {}


## 该系列的全部等级（升序），供生成算法判断"下一等级"。
static func levels_of(series_id: String) -> Array:
	var result: Array = []
	if not ensure_loaded():
		return result
	var row: Dictionary = series_row(series_id)
	var raw_levels: Variant = row.get("levels", [])
	if not (raw_levels is Array):
		return result
	for entry: Variant in raw_levels as Array:
		if not (entry is Dictionary):
			continue
		var level_row_value: Dictionary = entry as Dictionary
		var level: int = int(level_row_value.get("level", 0))
		if level > 0:
			result.append(level)
	result.sort()
	return result


## 最高等级（1 级系列返回 1；未知系列返回 0）。
static func max_level(series_id: String) -> int:
	var levels: Array = levels_of(series_id)
	if levels.is_empty():
		return 0
	return int(levels[levels.size() - 1])


## 当前等级的下一等级；已满级或未知返回 0。
static func next_level(series_id: String, current_level: int) -> int:
	var maximum: int = max_level(series_id)
	if current_level >= maximum:
		return 0
	for value: Variant in levels_of(series_id):
		var level: int = int(value)
		if level > current_level:
			return level
	return 0


## 危机门槛：本局危机等级达到该级 min_crisis（缺省0）才允许进入候选、升级或授予。
static func crisis_allowed(series_id: String, level: int) -> bool:
	return int(level_row(series_id, level).get("min_crisis", 0)) <= CrisisLevel.current()


## 某一等级的稀有度（Lv1~Lv4）；未知返回 0。
static func rarity(series_id: String, level: int) -> int:
	return int(level_row(series_id, level).get("rarity", 0))


## 某一等级是否允许进入效果池（效果表的启用开关）。
static func pool_enabled(series_id: String, level: int) -> bool:
	return bool(level_row(series_id, level).get("pool_enabled", true))


## 该效果属于哪些池类型（growth / build / high_build）。
static func allowed_pool_types(target_effect_id: String) -> Array:
	var row: Dictionary = effect_row(target_effect_id)
	if row.is_empty():
		return []
	var own: Variant = row.get("allowed_pool_types", null)
	if own is Array:
		return own as Array
	var series: Dictionary = series_row(str(row.get("series_id", "")))
	var inherited: Variant = series.get("allowed_pool_types", [])
	if inherited is Array:
		return inherited as Array
	return []


## 等级行的数值表（如 {"damage": 1.5} 或 {"damage_scale": 0.3, "damage_flat": 0.5}）。
static func stats_of(series_id: String, level: int) -> Dictionary:
	var row: Dictionary = level_row(series_id, level)
	var stats: Variant = row.get("stats", {})
	return stats as Dictionary if stats is Dictionary else {}


## 单个数值项，缺省 0.0。
static func stat(series_id: String, level: int, stat_key: String) -> float:
	var stats: Dictionary = stats_of(series_id, level)
	return float(stats.get(stat_key, 0.0))


## 某一等级的全部标签（等级行优先，缺省继承系列）。
static func tags_of(series_id: String, level: int) -> Array:
	var row: Dictionary = level_row(series_id, level)
	var own: Variant = row.get("tags", null)
	if own is Array:
		return own as Array
	var series: Dictionary = series_row(series_id)
	var inherited: Variant = series.get("tags", [])
	return inherited as Array if inherited is Array else []


## 展示文案：等级行优先，缺省由系列名 + 罗马数字等级拼出。
static func display_of(series_id: String, level: int) -> String:
	var row: Dictionary = level_row(series_id, level)
	var text: String = str(row.get("display", ""))
	if not text.is_empty():
		return text
	return "%s%s" % [str(row.get("series_name", series_id)), roman(level)]


## 阶段名 → 序号（1=第一章 … 6=最终阶段）；未知阶段回退 1。
static func stage_index(stage: String) -> int:
	ensure_loaded()
	var value: Variant = _stage_index.get(stage, null)
	if value == null:
		return 1
	return int(value)


## 按序号取阶段名（越界回退到最近的合法阶段）。
static func stage_name(index: int) -> String:
	ensure_loaded()
	var wanted: int = clampi(index, 1, 6)
	for key: Variant in _stage_index.keys():
		if int(_stage_index[key]) == wanted:
			return str(key)
	return "chapter1"


## 角色显示名（W / 弑君者 / 碎骨）。
static func character_name(character: String) -> String:
	ensure_loaded()
	var value: Variant = _character_names.get(character, null)
	if value == null:
		return character
	return str(value)


## UI 文案『角色·效果』（用户口径：效果名前加"名字·"）。
static func effect_label(target_effect_id: String) -> String:
	var row: Dictionary = effect_row(target_effect_id)
	if row.is_empty():
		return target_effect_id
	return "%s%s%s" % [character_name(str(row.get("character", ""))), _label_separator,
		str(row.get("display", target_effect_id))]


## 同上，但手上只有 (系列 id, 等级) 时用（生成算法与探针）。
static func level_label(series_id: String, level: int) -> String:
	var row: Dictionary = level_row(series_id, level)
	if row.is_empty():
		return series_id
	return "%s%s%s" % [character_name(str(row.get("character", ""))), _label_separator,
		str(row.get("display", series_id))]


## 阿拉伯数字转罗马数字（I~V 足够，超出按十进制回退）。
static func roman(level: int) -> String:
	match level:
		1: return "I"
		2: return "II"
		3: return "III"
		4: return "IV"
		5: return "V"
	return str(level)


## 某一角色已注册的系列 id 列表。
static func series_ids_for(character: String) -> Array:
	var result: Array = []
	if not ensure_loaded():
		return result
	for series_id: String in _order:
		var row: Dictionary = series_row(series_id)
		if str(row.get("character", "")) == character:
			result.append(series_id)
	return result


## 注册表里全部效果 id（生成算法遍历候选时使用）。
static func all_effect_ids() -> Array:
	var result: Array = []
	if not ensure_loaded():
		return result
	var keys: Array = _by_id.keys()
	keys.sort()
	for key: Variant in keys:
		result.append(str(key))
	return result


## 全部系列 id（保持文件顺序）。
static func all_series_ids() -> Array:
	var result: Array = []
	if not ensure_loaded():
		return result
	for series_id: String in _order:
		result.append(series_id)
	return result


## 某阶段的稀有度权重表；缺省返回空字典，由调用方决定兜底。
static func rarity_rates(stage: String) -> Dictionary:
	if not ensure_loaded():
		return {}
	var row: Variant = _rarity_rates.get(stage, null)
	if row is Dictionary:
		return row as Dictionary
	return {}


## 已注册的效果总数（探针与校验脚本比对用）。
static func effect_count() -> int:
	if not ensure_loaded():
		return 0
	return _by_id.size()


## 测试与热重载用：清空缓存，下次查询重新读文件。
static func reset_cache() -> void:
	_loaded = false
	_valid = false
	_series = {}
	_levels = {}
	_by_id = {}
	_order = []
	_rarity_rates = {}


## 选择卡片及角色面板详情共用同一段说明。
static func description_of(series_id: String, level: int) -> String:
	return _display_description(series_id, level, str(level_row(series_id, level).get("description", "")))

## 通过本局状态过滤已移除的代价；动态取autoload，避免目录预编译依赖战斗节点。
static func _display_description(series_id: String, level: int, text: String) -> String:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var state: Node = tree.root.get_node_or_null("GameState") if tree != null else null
	if state != null and bool(state.call("effect_drawbacks_removed", series_id)):
		return EffectDrawbacks.description_without_drawbacks(series_id, level, text)
	return text

## 直出高等级时跳过的低等级说明（由低到高，每行「名称：说明」），供详情栏补全；已持有的等级与纯数值系列不列，数值系列每级说明自成一体。
static func skipped_level_lines(series_id: String, owned_level: int, level: int) -> PackedStringArray:
	var lines: PackedStringArray = PackedStringArray()
	if str(series_row(series_id).get("kind", "")) == KIND_NUMERIC:
		return lines
	for value: Variant in levels_of(series_id):
		var lower: int = int(value)
		if lower > owned_level and lower < level:
			lines.append("%s：%s" % [display_of(series_id, lower), description_of(series_id, lower)])
	return lines

## 简洁提示省去后台数值；没有专属短文案时沿用选择说明。
static func summary_of(series_id: String, level: int) -> String:
	var row: Dictionary = level_row(series_id, level)
	return _display_description(series_id, level, str(row.get("short_description", row.get("description", ""))))


## UI 正负效果色，与稀有度标题颜色分别管理。
const BENEFIT_COLOR: String = "79d591"
const DRAWBACK_COLOR: String = "f08080"
const INACTIVE_COLOR: String = "8f98a3" ## 数值系列中非当前等级的灰色。

## 明确列举现行效果的代价；不按「降低」或减号猜测，避免把减冷却、削弱敌人标红。
const DRAWBACK_PARTS: Array[String] = [
	"充能时间+1秒", "中心敌人获得2秒隐匿", "盒子存在时W无法发射子弹",
	"但中心队友晕眩0.5秒", "但敌人的爆炸攻击更容易锁定W", "隐匿期间攻击速度降低",
	"但可能被敌人拆除", "但引爆时间增加1秒", "使自己", "之后普通暴击率短暂降低",
	"或立即结束附近其他敌人的晕眩", "若周围不存在敌人，则向弑君者发射", "但猎物会狂暴",
	"期间无法获得护盾和治疗，倒地后救援时长翻倍", "使攻击来源短时间内优先攻击弑君者",
	"翻滚充能时间增加0.5秒", "充能代价", "其中敌人移动速度提高15%",
	"压制期间无法普通射击", "但刺刀攻击时无法同时普通射击", "但攻击速度降低15%",
	"攻速代价", "灼烧区存在时碎骨无法登上高台", "但爆炸范围缩小15%", "范围代价",
	"榴弹充能速度降低15%", "对队友造成0.5法伤", "但敌人能更快地拆除盒子",
	"但在高台上时防御-1、法抗-1",
	"普通攻击对其他敌人伤害减半", "但每格充能时间+0.5秒",
	"额外掉落物存在时间减半", "小丑盒子伤害-0.5", "子弹伤害-1",
	"但敌方爆炸更易锁定W", "隐匿时攻速降低", "普攻对其他敌人伤害减半",
	"但攻速降低15%", "对未流血敌人直接近战伤害-0.5", "非隐匿时攻击-0.5",
	"对未流血敌人的直接近战伤害-0.5", "但引爆时间+1秒", "套娃生成的盒子引爆时间额外+1秒",
	"伤害逐次×75%", "爆炸中心我方单位浮空2秒", "爆炸中心的我方单位浮空2秒",
	"榴弹充能时间+0.5秒", "高台普通射击攻速-15%", "攻击速度略微降低", "基础伤害-1",
	"该敌人在爆炸前死亡时，盒子消失", "吸附中的盒子无法用于换形", "并损坏",
]

## 转义 BBCode 起始符，防止普通说明文本被误作标签。
static func escape_bbcode(text: String) -> String:
	return text.replace("[", "[lb]")

## 纯数值系列共用数字模板，逐项展示全等级；固定不变的附加值只写一次。
static func _numeric_description(series_id: String, level: int) -> String:
	var series: Dictionary = series_row(series_id)
	if str(series.get("kind", "")) != KIND_NUMERIC and not (series.get("tags", []) as Array).has("纯数值"):
		return ""
	var number: RegEx = RegEx.new()
	number.compile("[0-9]+(?:\\.[0-9]+)?")
	var levels: Array = levels_of(series_id)
	var template: String = ""
	var values: Array = []
	for value: Variant in levels:
		var description: String = description_of(series_id, int(value))
		var own_template: String = number.sub(description, "{value}", true)
		if not template.is_empty() and own_template != template:
			return ""
		template = own_template
		values.append(number.search_all(description))
	var text: String = description_of(series_id, level)
	var matches: Array[RegExMatch] = number.search_all(text)
	var result: String = ""
	var cursor: int = 0
	for index: int in range(matches.size()):
		var current: RegExMatch = matches[index]
		result += escape_bbcode(text.substr(cursor, current.get_start() - cursor))
		var distinct: Dictionary = {}
		for row: Array in values:
			distinct[(row[index] as RegExMatch).get_string()] = true
		if distinct.size() <= 1:
			result += escape_bbcode(current.get_string())
		else:
			var ladder: PackedStringArray = PackedStringArray()
			for offset: int in range(levels.size()):
				var color: String = BENEFIT_COLOR if int(levels[offset]) == level else INACTIVE_COLOR
				ladder.append("[color=#%s]%s[/color]" % [color, (values[offset][index] as RegExMatch).get_string()])
			result += ("[color=#%s]/[/color]" % INACTIVE_COLOR).join(ladder)
		cursor = current.get_end()
	return result + escape_bbcode(text.substr(cursor))

## 数字作为整体比较，避免1.5升级为2.5时只把其中一位标绿。
static func _description_tokens(text: String) -> Array[RegExMatch]:
	var tokenizer: RegEx = RegEx.new()
	tokenizer.compile("[0-9]+(?:\\.[0-9]+)?%?|[\\s\\S]")
	return tokenizer.search_all(text)

## 与上一实际等级做最长公共子序列比较，只标记新增或变更的内容。
static func _upgrade_colors(text: String, previous: String) -> PackedStringArray:
	var colors: PackedStringArray = PackedStringArray()
	colors.resize(text.length())
	colors.fill("")
	if previous.is_empty():
		return colors
	var current_tokens: Array[RegExMatch] = _description_tokens(text)
	var old_tokens: Array[RegExMatch] = _description_tokens(previous)
	var width: int = old_tokens.size() + 1
	var lengths: PackedInt32Array = PackedInt32Array()
	lengths.resize((current_tokens.size() + 1) * width)
	for i: int in range(current_tokens.size() - 1, -1, -1):
		for j: int in range(old_tokens.size() - 1, -1, -1):
			if current_tokens[i].get_string() == old_tokens[j].get_string():
				lengths[i * width + j] = lengths[(i + 1) * width + j + 1] + 1
			else:
				lengths[i * width + j] = maxi(lengths[(i + 1) * width + j], lengths[i * width + j + 1])
	var i: int = 0
	var j: int = 0
	while i < current_tokens.size():
		if j < old_tokens.size() and current_tokens[i].get_string() == old_tokens[j].get_string():
			i += 1
			j += 1
		elif j < old_tokens.size() and lengths[i * width + j + 1] > lengths[(i + 1) * width + j]:
			j += 1
		else:
			var token: RegExMatch = current_tokens[i]
			for offset: int in range(token.get_start(), token.get_end()):
				## 标点与空白保持普通色，避免升级片段边界出现绿色逗号。
				if not "，。；：、 \n".contains(text[offset]):
					colors[offset] = BENEFIT_COLOR
			i += 1
	return colors

## 连续同色片段合并成独立标签，代价优先于升级色，不嵌套标签。
static func _colored_description(text: String, colors: PackedStringArray) -> String:
	for part: String in DRAWBACK_PARTS:
		var start: int = text.find(part)
		while start >= 0:
			for offset: int in range(start, start + part.length()):
				colors[offset] = DRAWBACK_COLOR
			start = text.find(part, start + part.length())
	var result: String = ""
	var start: int = 0
	while start < text.length():
		var finish: int = start + 1
		while finish < text.length() and colors[finish] == colors[start]:
			finish += 1
		var part: String = escape_bbcode(text.substr(start, finish - start))
		result += part if colors[start].is_empty() else "[color=#%s]%s[/color]" % [colors[start], part]
		start = finish
	return result

## 全量说明统一展示：数值等级梯度，或相对上一等级的升级片段；一级和独立效果不泛绿。
static func description_bbcode(series_id: String, level: int) -> String:
	var numeric: String = _numeric_description(series_id, level)
	if not numeric.is_empty():
		return numeric
	var text: String = description_of(series_id, level)
	var previous: String = ""
	for value: Variant in levels_of(series_id):
		if int(value) >= level:
			break
		previous = description_of(series_id, int(value))
	return _colored_description(text, _upgrade_colors(text, previous))

## 优先用标题识别同文案的不同角色系列；附加的商店警示保持普通文字色。
static func format_description_text(text: String, effect_title: String = "") -> String:
	var matched: Dictionary = {}
	var matched_length: int = 0
	for target_id: Variant in all_effect_ids():
		var row: Dictionary = effect_row(str(target_id))
		var description: String = description_of(str(row.get("series_id", "")), int(row.get("level", 0)))
		if description.is_empty() or not text.begins_with(description):
			continue
		if not effect_title.is_empty() and effect_title != effect_label(str(target_id)) and effect_title != str(row.get("display", "")):
			continue
		if effect_title == effect_label(str(target_id)):
			matched = row
			matched_length = description.length()
			break
		if description.length() > matched_length:
			matched = row
			matched_length = description.length()
	if matched.is_empty():
		return escape_bbcode(text)
	return description_bbcode(str(matched.get("series_id", "")), int(matched.get("level", 0))) + escape_bbcode(text.substr(matched_length))
