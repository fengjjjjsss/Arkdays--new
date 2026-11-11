## ===== 资源池扩充P4：分层战斗插曲——配置、房内冻结计划与一次性奖励账本 =====
## 只负责“这房要不要插曲、插哪一个、发什么回报”；出生、推进与清场仍归两套原调度器，
## 运行时目标追踪由 BattleInterludeTask 负责。计划与状态存在 GameState.chapter4_events
## （重试保留、新局清空），随机源由本局独立盐与房间身份派生，不消耗选路、援军或效果池序列。
extends RefCounted
class_name BattleInterlude

const CONFIG_PATH: String = "res://resources/config/battle_interludes.json"
const STATE_PREFIX: String = "interlude:" ## 房间计划键前缀，与事件账本共用跨房容器但互不重名。
const SALT_KEY: String = "interlude:run_salt" ## 每局生成一次的独立盐。
const TERMINAL_STATES: Array[String] = ["success", "escaped", "cancelled"] ## 终态不可重掷或倒退。
const EARLY_THEMES: Array[String] = ["transport", "elite_escort", "burst"] ## 前三层主题。
const CHAPTER4_THEMES: Array[String] = ["supply_convoy", "crossfire", "rhodes_elite", "weilong_assault"] ## 第四层新编队。
const CHAPTER5_THEMES: Array[String] = ["elite_supply_convoy", "artillery_rush", "elite_air_escort", "breach_column", "command_sweep"] ## 第五层独立白名单。
const LAYER3_THEMES: Array[String] = ["crossfire", "rhodes_elite", "weilong_assault"] ## 战斗模式第三层：第四层同名主题的缩编版。
const LAYER3_PREFIX: String = "l3_" ## 战斗模式第三层房间ID前缀；候选的 floor 记规则层3。
static var _config: Dictionary = {} ## 首次使用读取的唯一配置。
static var forced: Dictionary = {} ## 专项/开发显式指定：{"candidate":id} / {"theme":t} / {"none":true}，可带"room"限定；正式局为空。

## 专项/开发显式指定（工具脚本经 load() 调用，避免直接写静态变量）；传空字典恢复正式概率。
static func set_forced(value: Dictionary) -> void:
	forced = value.duplicate(true)

## 读取唯一插曲配置；解析失败返回空字典，所有房间按“无候选”处理。
static func config() -> Dictionary:
	if _config.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		if parsed is Dictionary:
			_config = parsed as Dictionary
	return _config

## 全局规则表（概率、撤离半径、超时等）。
static func rules() -> Dictionary:
	return config().get("rules", {}) as Dictionary

## 按层读取一次性回报：源石锭数量与本层合法补给小池。
static func reward_rules(floor_index: int) -> Dictionary:
	return (config().get("rewards", {}) as Dictionary).get(str(clampi(floor_index, 1, 5)), {}) as Dictionary

## 第五层独立章节：主题表（替换模板、可替换原模板、难度）、预算与错峰参数。
static func chapter5() -> Dictionary:
	return config().get("chapter5", {}) as Dictionary

## 战斗模式第三层独立章节：主题表、预算（结构同第五层）。
static func layer3() -> Dictionary:
	return config().get("layer3", {}) as Dictionary

## 房间是否为战斗模式第三层门战图（第五层战场、第四层门战流程，回报按第三层）。
static func is_layer3_room(room_id: String) -> bool:
	return room_id.begins_with(LAYER3_PREFIX)

## 主题对应的出生短提示。
static func hint(theme: String) -> String:
	return str((config().get("hints", {}) as Dictionary).get(theme, ""))

## 某房在指定难度下的已审核候选（深拷贝，调用方不能改写配置）。
static func candidates_for(floor_index: int, room_id: String, tier: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for value: Variant in config().get("candidates", []):
		var row: Dictionary = value as Dictionary
		if int(row.get("floor", 0)) != floor_index or str(row.get("room", "")) != room_id:
			continue
		var tiers: Array = row.get("tiers", rules().get("eligible_tiers", ["normal", "hard", "extreme"])) as Array
		if not tiers.has(tier):
			continue
		result.append(row.duplicate(true))
	return result

## 按ID查候选（深拷贝）。
static func candidate(candidate_id: String) -> Dictionary:
	for value: Variant in config().get("candidates", []):
		var row: Dictionary = value as Dictionary
		if str(row.get("id", "")) == candidate_id:
			return row.duplicate(true)
	return {}

## 只有普通战斗房难度可出现插曲；教程、Boss、奖励、商店、事件、隐藏一律排除。
static func eligible_tier(tier: String) -> bool:
	return (rules().get("eligible_tiers", ["normal", "hard", "extreme"]) as Array).has(tier)

## 纯计划生成：同种子同结果，不读写任何全局状态；一万次抽样测试直接调用它。
static func generate_plan(floor_index: int, room_id: String, tier: String, seed_value: int) -> Dictionary:
	var plan: Dictionary = {"version": 1, "floor": floor_index, "room": room_id, "tier": tier, "type": "none", "candidate": "", "state": "none", "seed": seed_value, "reason": "", "ingots": 0, "supply": "", "ingots_issued": false, "supply_issued": false, "hint_shown": false}
	if not eligible_tier(tier):
		plan["reason"] = "tier"
		return plan
	var candidates: Array[Dictionary] = []
	for row: Dictionary in candidates_for(floor_index, room_id, tier):
		if validate_candidate(row).is_empty():
			candidates.append(row)
	if candidates.is_empty():
		plan["reason"] = "no_candidate"
		return plan
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var chosen: Dictionary = {}
	var forced_room: String = str(forced.get("room", ""))
	if not forced.is_empty() and (forced_room.is_empty() or forced_room == room_id):
		if bool(forced.get("none", false)):
			plan["reason"] = "forced_none"
			return plan
		for row: Dictionary in candidates:
			if str(row["id"]) == str(forced.get("candidate", "")) or (not forced.has("candidate") and str(row["theme"]) == str(forced.get("theme", ""))):
				chosen = row
				break
		if chosen.is_empty():
			plan["reason"] = "forced_missing"
			return plan
	else:
		if rng.randf() >= clampf(float(rules().get("room_chance", 0.3)), 0.0, 1.0):
			plan["reason"] = "roll"
			return plan
		var total: float = 0.0
		for row: Dictionary in candidates:
			total += maxf(float(row.get("weight", 1.0)), 0.0)
		var roll: float = rng.randf() * total
		chosen = candidates[candidates.size() - 1]
		for row: Dictionary in candidates:
			roll -= maxf(float(row.get("weight", 1.0)), 0.0)
			if roll < 0.0:
				chosen = row
				break
	var reward: Dictionary = reward_rules(floor_index)
	var pool: Array = reward.get("supply", []) as Array
	plan["type"] = str(chosen["theme"])
	plan["candidate"] = str(chosen["id"])
	plan["state"] = "pending"
	plan["ingots"] = int(reward.get("ingots", 0))
	plan["supply"] = str(pool[rng.randi_range(0, pool.size() - 1)]) if not pool.is_empty() else ""
	return plan

## 静态校验一条候选；返回错误文本（空数组=合法）。场景内Marker与路径由运行时再验。
static func validate_candidate(row: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	var theme: String = str(row.get("theme", ""))
	var floor_index: int = int(row.get("floor", 0))
	if is_layer3_room(str(row.get("room", ""))):
		if floor_index != 3:
			errors.append("%s: 第三层候选的 floor 应为3" % row.get("id"))
		errors.append_array(layer3_errors(row))
	elif floor_index in [1, 2, 3]:
		if not EARLY_THEMES.has(theme):
			errors.append("%s: theme %s 不属于前三层" % [row.get("id"), theme])
		if floor_index == 1 and theme != "transport":
			errors.append("%s: 第一层只允许运输" % row.get("id"))
		if floor_index == 2 and theme == "burst":
			errors.append("%s: 急射组只在第三层" % row.get("id"))
		if int(row.get("wave", 0)) < 1:
			errors.append("%s: 首波不投放插曲" % row.get("id"))
		if theme == "transport" and ((row.get("route", []) as Array).is_empty() or str(row.get("evac", "")).is_empty()):
			errors.append("%s: 运输缺少路线或撤离点" % row.get("id"))
		if theme == "elite_escort" and str(row.get("replace_with", "")).is_empty():
			errors.append("%s: 精英押送缺少精英原型" % row.get("id"))
	elif floor_index == 4:
		if not CHAPTER4_THEMES.has(theme):
			errors.append("%s: theme %s 不属于第四层" % [row.get("id"), theme])
		if Chapter4UnitCatalog.template(str(row.get("template", ""))).is_empty():
			errors.append("%s: 模板不存在 %s" % [row.get("id"), row.get("template")])
		var tiers: Array = row.get("tiers", []) as Array
		if theme == "supply_convoy" and (tiers.has("normal") or tiers.has("hard")):
			errors.append("%s: 军需车队只进高难" % row.get("id"))
		if tiers.has("normal"):
			errors.append("%s: 第四层新编队不进普通图" % row.get("id"))
		if theme == "supply_convoy" and ((row.get("route", []) as Array).is_empty() or str(row.get("evac_gate", "")).is_empty()):
			errors.append("%s: 军需车队缺少路线或撤离门" % row.get("id"))
		errors.append_array(chapter4_budget_errors(row))
	elif floor_index == 5:
		errors.append_array(chapter5_errors(row))
	else:
		errors.append("%s: 非法楼层" % row.get("id"))
	return errors

## 第四层替换预算：按演员、载具、威龙与A2数量增量判断，编队上限语义保持“按编队计”。
static func chapter4_budget_errors(row: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	var before: Array[String] = Chapter4UnitCatalog.roster(str(row.get("replaces", "")), 0)
	var after: Array[String] = Chapter4UnitCatalog.roster(str(row.get("template", "")), 0)
	var budget: Dictionary = config().get("chapter4_budget", {}) as Dictionary
	if after.size() - before.size() > int(budget.get("max_actor_increase", 10)):
		errors.append("%s: 人数增量%d超预算" % [row.get("id"), after.size() - before.size()])
	if count_roles(after, ["armored_car", "helicopter"]) - count_roles(before, ["armored_car", "helicopter"]) > int(budget.get("max_vehicle_increase", 1)):
		errors.append("%s: 载具增量超预算" % row.get("id"))
	if count_roles(after, ["weilong"]) - count_roles(before, ["weilong"]) > int(budget.get("max_weilong_increase", 1)):
		errors.append("%s: 威龙增量超预算" % row.get("id"))
	if count_roles(after, ["arts_master"]) - count_roles(before, ["arts_master"]) > int(budget.get("max_arts_master_increase", 0)):
		errors.append("%s: 法术大师增量超预算" % row.get("id"))
	if count_roles(before, ["arts_master"]) > 0:
		errors.append("%s: 不替换已放入法术大师的固定编队" % row.get("id"))
	return errors

## 第五层静态校验：主题在独立白名单内、模板与原槽模板对应主题表、首波不放、
## 指挥清剿只进高难、军需车队有路线与撤离门，人数/载具/威龙/A2增量不超第五层预算。
static func chapter5_errors(row: Dictionary) -> Array[String]:
	return _themed_errors(row, chapter5(), CHAPTER5_THEMES, "第五层")

## 战斗模式第三层静态校验：口径同第五层，主题表与预算取 layer3 章节。
static func layer3_errors(row: Dictionary) -> Array[String]:
	return _themed_errors(row, layer3(), LAYER3_THEMES, "第三层")

## 第三、五层共用：主题表限定模板、可替换原槽与难度，首波不放，人数/载具/威龙/A2增量不超本层预算。
static func _themed_errors(row: Dictionary, section: Dictionary, themes: Array[String], label: String) -> Array[String]:
	var errors: Array[String] = []
	var theme: String = str(row.get("theme", ""))
	var table: Dictionary = (section.get("themes", {}) as Dictionary).get(theme, {}) as Dictionary
	if not themes.has(theme) or table.is_empty():
		return ["%s: theme %s 不属于%s" % [row.get("id"), theme, label]]
	if str(row.get("template", "")) != str(table.get("template", "")) or Chapter5UnitCatalog.template(str(row.get("template", ""))).is_empty():
		errors.append("%s: 模板 %s 不是主题模板" % [row.get("id"), row.get("template")])
	if not (table.get("replaces", []) as Array).has(str(row.get("replaces", ""))):
		errors.append("%s: 原槽 %s 不可被 %s 替换" % [row.get("id"), row.get("replaces"), theme])
	if int(row.get("wave", 0)) < 1:
		errors.append("%s: 首波不投放插曲" % row.get("id"))
	for tier: Variant in row.get("tiers", []) as Array:
		if not (table.get("tiers", []) as Array).has(str(tier)):
			errors.append("%s: %s 不进 %s" % [row.get("id"), theme, str(tier)])
	if theme == "elite_supply_convoy" and ((row.get("route", []) as Array).is_empty() or str(row.get("evac_gate", "")).is_empty()):
		errors.append("%s: 精英军需车队缺少路线或撤离门" % row.get("id"))
	var before: Array[String] = Chapter5UnitCatalog.roster(str(row.get("replaces", "")), 0)
	var after: Array[String] = Chapter5UnitCatalog.roster(str(row.get("template", "")), 0)
	var budget: Dictionary = section.get("budget", {}) as Dictionary
	var vehicles: Array = ["armored_car", "helicopter", "c5_armored_car_elite", "c5_helicopter_elite"]
	if after.size() - before.size() > int(budget.get("max_actor_increase", 3)):
		errors.append("%s: 人数增量%d超预算" % [row.get("id"), after.size() - before.size()])
	if count_roles(after, vehicles) - count_roles(before, vehicles) > int(budget.get("max_vehicle_increase", 0)):
		errors.append("%s: 载具增量超预算" % row.get("id"))
	if count_roles(after, ["weilong"]) - count_roles(before, ["weilong"]) > int(budget.get("max_weilong_increase", 0)):
		errors.append("%s: 威龙增量超预算" % row.get("id"))
	if count_roles(after, ["arts_master"]) - count_roles(before, ["arts_master"]) > int(budget.get("max_arts_master_increase", 0)):
		errors.append("%s: 法术大师增量超预算" % row.get("id"))
	return errors

## 统计一份roster里属于给定职业集合的人数。
static func count_roles(roster: Array[String], roles: Array) -> int:
	var count: int = 0
	for role: String in roster:
		if roles.has(role):
			count += 1
	return count

## 取 GameState（避免敌人编译链在无autoload上下文静态引用全局名）。
static func _state() -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("GameState") if tree != null else null

## 跨房持久容器：GameState.chapter4_events；无GameState时返回空字典（纯计划测试）。
static func _events() -> Dictionary:
	var gs: Node = _state()
	return gs.get("chapter4_events") as Dictionary if gs != null else {}

## 本局独立盐：首次需要时生成，新局随 reset_run 一并清空。
static func run_salt() -> int:
	var gs: Node = _state()
	if gs == null:
		return 0
	var events: Dictionary = gs.get("chapter4_events") as Dictionary
	if not events.has(SALT_KEY):
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.randomize()
		events[SALT_KEY] = {"salt": rng.randi()}
	return int((events[SALT_KEY] as Dictionary).get("salt", 0))

## 房间入口：冻结并返回本房计划；同房重开/重试读回同一份，不重抽。
static func plan_for(floor_index: int, room_id: String, tier: String, room_key: String) -> Dictionary:
	var gs: Node = _state()
	var seed_value: int = hash("%d|%s|interlude" % [run_salt(), room_key])
	if gs == null:
		return generate_plan(floor_index, room_id, tier, seed_value)
	var events: Dictionary = gs.get("chapter4_events") as Dictionary
	var key: String = STATE_PREFIX + room_key
	if events.has(key) and str((events[key] as Dictionary).get("room", "")) == room_id:
		return events[key] as Dictionary
	var plan: Dictionary = generate_plan(floor_index, room_id, tier, seed_value)
	events[key] = plan
	return plan

## 读取已冻结计划（可写引用）；没有则返回空字典。
static func record(room_key: String) -> Dictionary:
	var events: Dictionary = _events()
	return events.get(STATE_PREFIX + room_key, {}) as Dictionary

## 状态推进：终态只写一次，pending/active 之间可因重试重新进入。
static func set_state(plan: Dictionary, state: String) -> bool:
	if plan.is_empty() or TERMINAL_STATES.has(str(plan.get("state", ""))) or str(plan.get("type", "none")) == "none":
		return false
	plan["state"] = state
	return true

## 清场搜刮生成后调用：成功的插曲把额外源石锭作为独立一项并入原清单，只发一次。
static func append_loot(room_key: String) -> bool:
	var plan: Dictionary = record(room_key)
	if plan.is_empty() or str(plan.get("state", "")) != "success" or bool(plan.get("ingots_issued", false)):
		return false
	var gs: Node = _state()
	if gs == null:
		return false
	var loot: Dictionary = (gs.get("chapter4_loot") as Dictionary).get(room_key, {}) as Dictionary
	if loot.is_empty() or bool(loot.get("abandoned", false)):
		return false
	plan["ingots_issued"] = true
	var amount: int = CrisisLevel.scale_interlude_ingots(int(plan.get("ingots", 0)))
	if amount <= 0:
		return false
	var list: Array = loot["items"] as Array
	list.append({"id": "loot_%d" % list.size(), "ordinal": list.size(), "kind": "currency", "claimed": false, "abandoned": false, "amount": amount, "collectible_id": "", "size": 0, "pool_type": "", "special": false, "lv4_enabled": false, "source": "interlude"})
	return true
