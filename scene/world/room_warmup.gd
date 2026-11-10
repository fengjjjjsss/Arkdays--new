## ===== 换房黑屏预载：进入第四、五层房间前把本层可能出场的演员配置（连同精灵帧与纹理）读进内存并常驻 =====
## 编队首次出场时同步读盘曾造成一两百毫秒卡顿；RoomFade 在全黑期间逐个调用 warm_next()，右下角显示 Loading。
## 预载按层而非按房：本层全部敌方编制、援军抽签池与Boss集团的Boss场景，整局只读一次，之后换房不再等待。
extends RefCounted

static var _held: Dictionary = {} ## 已预载的演员：id -> [配置或Boss场景, ...]；整局常驻，出场时直接命中资源缓存。
static var _pending: Array[String] = [] ## 本次换房待预载的演员ID。

## 按目标场景所在层排队待预载的演员；返回待载数量（0 表示无需等待）。
static func prepare(path: String) -> int:
	_pending.clear()
	for id: String in floor_actor_ids(path):
		if not _held.has(id) and not _pending.has(id):
			_pending.append(id)
	return _pending.size()

## 预载队列中的下一个演员；返回剩余数量。
static func warm_next() -> int:
	if _pending.is_empty():
		return 0
	warm_actor(_pending.pop_front())
	return _pending.size()

## 读入一个演员并常驻：普通演员取其配置（含精英派生与发色变体），Boss集团的Boss取场景与基础配置。
static func warm_actor(id: String) -> void:
	if _held.has(id) or id.is_empty():
		return
	var resources: Array = []
	if Chapter5BossCatalog.is_boss_actor(id):
		resources.append(load(EnemyPaths.scene_path(id)))
		resources.append(load(EnemyPaths.config_path(id)))
	else:
		resources.append(Chapter4UnitCatalog.actor_config(id))
	_held[id] = resources

## 是否已预载（测试/审计）。
static func is_warm(id: String) -> bool:
	return _held.has(id)

## 目标场景所在层可能出场的全部演员ID；不是第四、五层房间时为空。
static func floor_actor_ids(path: String) -> Array[String]:
	var file: String = path.get_file()
	var templates: Array[String] = []
	if file.begins_with("chapter5_"):
		templates = Chapter5UnitCatalog.all_hostile_template_ids()
		for id: Variant in Chapter5UnitCatalog.TEMPLATES:
			templates.append(str(id))
	elif file.begins_with("chapter4_"):
		templates = Chapter4UnitCatalog.template_ids()
	elif file.begins_with("layer3_"):
		## 战斗模式第三层：本层编制与四位干员单人Boss。
		for id: Variant in Chapter5UnitCatalog.TEMPLATES:
			if str(id).begins_with("l3_"):
				templates.append(str(id))
		for id: Variant in Chapter5BossCatalog.SOLO_GROUPS:
			templates.append(str(id))
	else:
		return []
	var result: Array[String] = []
	for template_id: String in templates:
		for id: String in template_actor_ids(template_id):
			if not result.has(id):
				result.append(id)
	for id: String in ReinforcementCatalog.actor_ids():
		if not result.has(id):
			result.append(id)
	return result

## 编制可能出场的全部演员ID：固定编制、显式槽位、第五层复用名册与混编抽签池。
static func template_actor_ids(template_id: String) -> Array[String]:
	var result: Array[String] = []
	var data: Dictionary = Chapter4UnitCatalog.template(template_id)
	for key: Variant in data.get("fixed", {}) as Dictionary:
		result.append(str(key))
	for value: Variant in data.get("order", []) as Array:
		result.append(str(value))
	if str(data.get("mix", "")) == "police":
		result.append_array(["police_melee", "police_ranged"])
	elif str(data.get("mix", "")) == "rhodes":
		result.append_array(["rhodes_melee", "rhodes_defender", "rhodes_sniper", "rhodes_caster"])
	for value: Variant in Chapter5UnitCatalog.REUSED_ROSTERS.get(template_id, []) as Array:
		result.append(str(value))
	if template_id.begins_with("l3_"):
		for value: String in Chapter5UnitCatalog.roster(template_id, 0):
			if not result.has(value):
				result.append(value)
	return result
