## ===== 奖励房效果池生成引擎（纯逻辑） =====
## 规格：docs/effects.md「效果池抽取算法」+ 附录 A（已定口径）。
##
## 输入一份请求（阶段 / 池类型 / 实际尺寸 / 已有效果 / 解锁状态 / 防饿死计数），
## 输出这一池的候选效果 id。调用方负责把返回的
## 新计数写回，这样引擎可以被探针用固定种子反复驱动。
##
## 两条路径只由**实际候选数量**决定（strategy_for_size），不看 special 布尔或 pool_type：
##   * standard（实际3/4候选）：每个位置都按基础稀有度概率 → 角色防饿死(1/1.15/1.3) → 同档等概率；
##     数值与机制共用一份资格（growth 与 build 只是同一规则的别名），整池同系列不重复；
##     忽略 slots / guaranteed_rarity / 高阶槽倍率 / 同角色降权，没有数值配额或机制保底。
##   * special5（实际5候选）：保持 P5 之前的旧算法逐项不变——旧槽位、稀有度保底、
##     高阶槽倍率与同池同角色0.8降权；候选仍按请求的 pool_type（现有调用均为 high_build）。
## 两条路径共用硬资格过滤（章节、解锁、前置、覆盖式等级、Lv4开关与楼层上限）和同一份角色饿死计数。
## 普通路径里前置不合法的候选：W 改投对应低级效果（抽中引信而没有惊喜I时出惊喜I），其余角色直接不进池；
## 五选一的稀有度保底不能被低级效果顶替，不合法候选一律不进池。
extends RefCounted
class_name EffectPoolEngine

const POOL_GROWTH: String = "growth" ## 普通池别名（与 build 资格相同，兼容旧记录）
const POOL_BUILD: String = "build" ## 普通池别名：普通3/4候选统一用它过滤资格
const POOL_HIGH: String = "high_build" ## 旧五选一高阶池：成员逐条保持 P5 之前
const STRATEGY_STANDARD: String = "standard" ## 普通3/4候选的唯一抽样流程
const STRATEGY_SPECIAL5: String = "special5" ## 现有五选一的旧生成流程
const SPECIAL_POOL_SIZE: int = 5 ## 实际候选数达到它才走旧五选一
const PREREQ_SUBSTITUTE_ROLES: Array[String] = ["w"] ## 这些角色的不合法候选改投对应低级效果，占位权重保留在所抽稀有度档。

## 连续两池未出现后轻微补偿，最高1.3倍；不强制指定角色。
const STARVATION_FACTORS: Array[float] = [1.0,1.15,1.3]
## 旧五选一专用：同池已经出现过的角色略降权（普通池不使用）。
const SAME_ROLE_FACTOR: float = 0.8
## 旧五选一专用：高阶槽对稀有度3+的倍率（普通池不使用）。
const HIGH_SLOT_RARITY_BOOST: float = 3.0
static var _floor4_rates: Dictionary = {} ## 第四层独立概率，不改变前三层表。
## 阶段 → 追赶区最高直出等级（§六 B：前期 I、中期 II、后期 III）
const STAGE_DIRECT_CEILING: Dictionary = {
	"chapter1": 1, "chapter2": 1, "trio_joined": 2, "trio_mid": 2, "late": 3, "final": 3,
}


## 唯一路径判定：只看奖励实际尺寸；生成、预览与领取资格检查都走这里。
static func strategy_for_size(size: int) -> String:
	return STRATEGY_SPECIAL5 if size >= SPECIAL_POOL_SIZE else STRATEGY_STANDARD


## 请求的路径；缺 size 时按普通三选一处理。
static func strategy_of(request: Dictionary) -> String:
	return strategy_for_size(maxi(int(request.get("size",3)),1))


## 第四层起所有候选都有Lv4资格；更早楼层只认请求自带的开关，前三层仍由章节过滤排除。
static func lv4_open(request: Dictionary) -> bool:
	return bool(request.get("lv4_enabled",false)) or int(request.get("chapter",0)) >= 4


## 资格过滤使用的池类型：普通路径统一为 build，旧五选一沿用请求的 pool_type。
static func eligibility_pool(request: Dictionary) -> String:
	if strategy_of(request) == STRATEGY_STANDARD:
		return POOL_BUILD
	return str(request.get("pool_type",POOL_HIGH))


## 旧五选一槽位：按阶段给"每个槽的最低稀有度"（只供 special5 与旧调试调用）。
static func default_slots(stage: String, pool_type: String, size: int) -> Array:
	var slots: Array = []
	var high_tier: bool = pool_type == POOL_HIGH
	if stage == "final" and high_tier:
		## 最终阶段：1 个至少 Lv2、中间至少 Lv3、最后 1 个高阶槽
		for index: int in range(size):
			if index == 0:
				slots.append({"min": 2, "high": false})
			elif index < size - 1:
				slots.append({"min": 3, "high": false})
			else:
				slots.append({"min": 2, "high": true})
		return slots
	if stage == "late" and high_tier:
		## 后期：1 普通、1 至少 Lv2、其余至少 Lv3
		for index: int in range(size):
			if index == 0:
				slots.append({"min": 0, "high": false})
			elif index == 1:
				slots.append({"min": 2, "high": false})
			else:
				slots.append({"min": 3, "high": false})
		return slots
	if stage == "trio_mid" and high_tier:
		## 三人中期：2 普通、1 至少 Lv2、其余至少 Lv3
		for index: int in range(size):
			if index < 2:
				slots.append({"min": 0, "high": false})
			elif index == 2:
				slots.append({"min": 2, "high": false})
			else:
				slots.append({"min": 3, "high": false})
		return slots
	if stage == "trio_joined":
		## 三人刚集齐：最后一个槽至少 Lv2
		for index: int in range(size):
			slots.append({"min": 2 if index == size - 1 else 0, "high": false})
		return slots
	for index: int in range(size):
		slots.append({"min": 0, "high": false})
	return slots


## 生成一池候选。request 键：
##   stage, chapter(实际章节，缺省0), pool_type, size, role_effects, unlocked, starvation,
##   lv4_enabled(可选，仍受章节上限约束；第四层起恒视为开启), max_rarity(可选楼层上限), rarity_rates(可选稀有度表覆盖，第五层后段)；
##   仅旧五选一读取 slots / guaranteed_rarity；旧 protection/tag_profile/核心保护参数一律忽略。
## 返回：effect_ids / forced / degraded / log / candidate_count 以及更新后的计数表。
static func generate(request: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	if strategy_of(request) == STRATEGY_SPECIAL5:
		return _generate_special5(request,rng)
	return _generate_standard(request,rng)


## 普通3/4候选：每个位置做同一件事——抽稀有度、抽角色、同档等概率抽效果，再排除同系列。
## 候选不足就返回实际数量；整池结束后统一更新一次角色饿死计数。
static func _generate_standard(request: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var stage: String = str(request.get("stage","chapter1"))
	var size: int = maxi(int(request.get("size",3)),1)
	var chapter: int = int(request.get("chapter",0))
	var enabled4: bool = lv4_open(request)
	var unlocked: Dictionary = request.get("unlocked",{})
	var starvation: Dictionary = _copy(request.get("starvation",{}))
	var candidates: Array[Dictionary] = _build_candidates(stage,POOL_BUILD,unlocked,request.get("role_effects",{}),enabled4,chapter,int(request.get("max_rarity",0)),true)
	var chosen: Array[String] = []
	var log: Array[String] = []
	for slot_index: int in range(size):
		var available: Array[int] = _available_rarities(candidates,chosen)
		if available.is_empty():
			break
		var rarity: int = _roll_rarity(stage,0,false,enabled4,rng,available,chapter,request.get("rarity_rates",{}))
		if rarity <= 0:
			break ## 剩余候选全在0权重档：按实际数量返回，不越档补位
		var pick: String = _pick(candidates,chosen,rarity,rng,starvation,false)
		if pick.is_empty():
			break
		chosen.append(pick)
		log.append("位%d 稀有度%d ← %s" % [slot_index+1,rarity,pick])
	_apply_starvation(unlocked,chosen,starvation,candidates)
	return {"effect_ids":chosen,"forced":[],"degraded":0,"log":log,"protection":{},"lv4_protection":{},"starvation":starvation,"candidate_count":candidates.size()}


## 旧五选一：P5 之前的生成流程逐行保留（槽位、保底、高阶槽倍率、同角色降权）。
static func _generate_special5(request: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var stage: String = str(request.get("stage","chapter1"))
	var pool_type: String = str(request.get("pool_type",POOL_BUILD))
	var size: int = maxi(int(request.get("size",3)),1)
	var unlocked: Dictionary = request.get("unlocked",{})
	var starvation: Dictionary = _copy(request.get("starvation",{}))
	var candidates: Array[Dictionary] = _build_candidates(stage,pool_type,unlocked,request.get("role_effects",{}),lv4_open(request),int(request.get("chapter",0)),int(request.get("max_rarity",0)))
	var slots: Array = request.get("slots",[])
	if slots.is_empty():
		slots = default_slots(stage,pool_type,size)
	var chosen: Array[String] = []
	var forced: Array[String] = []
	var log: Array[String] = []
	var degraded: int = 0
	## 隐藏房等明确配置的稀有度保底保留，但不指定核心系列；危机等级可再追加一个保底槽。
	for guaranteed: int in [int(request.get("guaranteed_rarity",0)), int(request.get("extra_guaranteed_rarity",0))]:
		if guaranteed <= 0:
			continue
		var eligible: Array[int] = _available_rarities(candidates,chosen)
		var guaranteed_rarity: int = 0
		for rarity: int in eligible:
			if rarity >= guaranteed and (guaranteed_rarity == 0 or rarity < guaranteed_rarity):
				guaranteed_rarity = rarity
		if guaranteed_rarity > 0:
			var pick: String = _pick(candidates,chosen,guaranteed_rarity,rng,starvation)
			if not pick.is_empty():
				chosen.append(pick)
				forced.append(pick)
	for slot_index: int in range(slots.size()):
		if chosen.size() >= size:
			break
		var available: Array[int] = _available_rarities(candidates,chosen)
		if available.is_empty():
			break
		var spec: Dictionary = slots[slot_index]
		var rarity: int = _roll_rarity(stage,int(spec.get("min",0)),bool(spec.get("high",false)),lv4_open(request),rng,available,int(request.get("chapter",0)),request.get("rarity_rates",{}))
		if rarity <= 0:
			degraded += 1
			rarity = _roll_rarity(stage,0,false,lv4_open(request),rng,available,int(request.get("chapter",0)),request.get("rarity_rates",{}))
		if rarity <= 0:
			break
		var pick: String = _pick(candidates,chosen,rarity,rng,starvation)
		if not pick.is_empty():
			chosen.append(pick)
			log.append("槽%d 稀有度%d ← %s" % [slot_index+1,rarity,pick])
	_apply_starvation(unlocked,chosen,starvation,candidates)
	return {"effect_ids":chosen,"forced":forced,"degraded":degraded,"log":log,"protection":{},"lv4_protection":{},"starvation":starvation,"candidate_count":candidates.size()}


## 列出合法候选（领取资格检查与预览用）；按请求 size 选同一路径的资格池，缺 size 视为普通三选一。
static func candidate_weights(request: Dictionary) -> Array:
	var candidates: Array[Dictionary] = _build_candidates(str(request.get("stage","chapter1")),eligibility_pool(request),request.get("unlocked",{}),request.get("role_effects",{}),lv4_open(request),int(request.get("chapter",0)),int(request.get("max_rarity",0)),strategy_of(request) == STRATEGY_STANDARD)
	var result: Array = []
	var seen: Dictionary = {}
	for row: Dictionary in candidates:
		var id: String = str(row["effect_id"])
		if seen.has(id):
			continue
		seen[id] = true
		result.append({"effect_id":id,"label":EffectCatalog.effect_label(id),"rarity":int(EffectCatalog.effect_row(id).get("rarity",0)),"weight":1.0})
	return result


## 兼容旧调试调用；构筑、核心保护和系列延续不再改变效果权重。
static func weight_for(effect_id: String, _request: Dictionary, _drawn_tags: Array[String] = [], _drawn_numeric: bool = false) -> float:
	return 0.0 if EffectCatalog.effect_row(effect_id).is_empty() else 1.0


# ---------------------------------------------------------------- 候选构建

## Eligibility Filter（§十九 第 4 步）：解锁、阶段、稀有度开放、前置/顺序、池类型、是否进池。
## max_rarity > 0 时只保留不高于该稀有度的等级（第一层只投放稀有度1）。
## allow_stand_ins 时 W 的不合法候选仍占一行，但 effect_id 换成对应低级效果、rarity 保留所抽档位，后续抽取与同系列排除无需区分。
static func _build_candidates(stage: String, pool_type: String, unlocked: Dictionary,
		role_effects: Dictionary, lv4_enabled: bool, chapter: int = 0, max_rarity: int = 0, allow_stand_ins: bool = false) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var rules: Dictionary = {"stage_index": EffectCatalog.stage_index(stage), "ceiling": int(STAGE_DIRECT_CEILING.get(stage, 1)),
		"pool_type": pool_type, "lv4_enabled": lv4_enabled, "chapter": chapter, "max_rarity": max_rarity}
	for series_key: Variant in EffectCatalog.all_series_ids():
		var series_id: String = str(series_key)
		var series: Dictionary = EffectCatalog.series_row(series_id)
		if series.is_empty() or RunMode.min_floor_of(series) > chapter:
			continue
		var character: String = str(series.get("character", ""))
		if not bool(unlocked.get(character, false)):
			continue
		var owned: Dictionary = role_effects.get(character, {}) as Dictionary
		if float(series.get("min_attack", 0.0)) > 0.0 and float(series["min_attack"]) > _candidate_attack(character, owned):
			continue
		if _excluded(series, owned):
			continue
		var requirements_met: bool = _missing_requirement(series, owned).is_empty()
		var substitutes: bool = allow_stand_ins and PREREQ_SUBSTITUTE_ROLES.has(character)
		if not requirements_met and not substitutes:
			continue ## 跨系列硬前置（引信要先有小丑盒子）未满足：整条系列不进候选
		var current: int = int(owned.get(series_id, 0))
		for level_value: Variant in EffectCatalog.levels_of(series_id):
			var level: int = int(level_value)
			if level <= current:
				continue ## 覆盖式：已有更高/同级不再出
			var row: Dictionary = _offered_row(series_id, level, rules)
			if row.is_empty():
				continue
			## 复制一份再标注（catalog 的行是共享缓存，绝不能就地改）
			var annotated: Dictionary = {}
			if requirements_met and _level_reachable(series_id, level, current, rules):
				annotated = row.duplicate()
			elif substitutes and (not requirements_met or str(series.get("kind", "")) != EffectCatalog.KIND_NUMERIC):
				var stand_in: Dictionary = _stand_in_row(series_id, level - 1, owned, rules)
				if stand_in.is_empty():
					continue
				annotated = stand_in.duplicate()
				annotated["rarity"] = row["rarity"]
				annotated["stands_in_for"] = row["effect_id"]
			else:
				continue
			annotated["owned"] = current > 0
			result.append(annotated)
	return result


## 攻击门槛基于请求中的构筑，加入本局公共攻击、藏品与在场角色临时攻击；不扣候选自己的代价。
static func _candidate_attack(character: String, owned: Dictionary) -> float:
	var attack: float = 1.0
	for series_key: Variant in owned:
		attack += EffectCatalog.stat(str(series_key), int(owned[series_key]), "damage")
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var state: Node = tree.root.get_node_or_null("GameState") if tree != null else null
	if state != null:
		attack += float(state.get("damage_bonus"))
	attack += CollectibleCatalog.stat("attack_bonus", character)
	if tree != null:
		for member: Node in tree.get_nodes_in_group(&"player"):
			if member.has_method("effect_role") and str(member.call("effect_role")) == character:
				var temporary: Variant = member.get("temp_damage_bonus")
				attack += float(temporary) if temporary != null else 0.0
				if member.has_method("w_vigor_basic_damage"):
					attack += float(member.call("w_vigor_basic_damage"))
				break
	return attack

## 单个等级本身是否开放投放（不看持有状态）：永久解锁、危机门槛、稀有度上限、Lv4开关、阶段与池类型；不开放返回空表。
static func _offered_row(series_id: String, level: int, rules: Dictionary) -> Dictionary:
	var row: Dictionary = EffectCatalog.level_row(series_id, level)
	if row.is_empty() or not _level_open(series_id, level):
		return {}
	var rarity: int = int(row.get("rarity", 0))
	var max_rarity: int = int(rules["max_rarity"])
	if rarity <= 0 or (max_rarity > 0 and rarity > max_rarity):
		return {}
	var lv4_enabled: bool = bool(rules["lv4_enabled"])
	## Lv4 只在请求开启且第四层起投放
	if rarity >= 4 and (not lv4_enabled or int(rules["chapter"]) in [1, 2, 3]):
		return {}
	if not lv4_enabled and not bool(row.get("pool_enabled", true)):
		return {}
	## 稀有度没到开放的阶段
	if int(row.get("min_stage", 1)) > int(rules["stage_index"]):
		return {}
	var pools: Array = row.get("allowed_pool_types", [])
	return row if pools.has(str(rules["pool_type"])) else {}


## 永久解锁与本局危机门槛：两者都放行才算开放（非正式局永久解锁恒为开放，探针结果不变）。
static func _level_open(series_id: String, level: int) -> bool:
	return PermanentUnlocks.effect_available(series_id, level) and EffectCatalog.crisis_allowed(series_id, level)


## 追赶区（≤ 阶段上限）可直出；投资区与核心系列必须严格 +1。
## 直出跳过的低等级也须开放，不能借高等级绕过低等级的解锁与危机门槛。
static func _level_reachable(series_id: String, level: int, current: int, rules: Dictionary) -> bool:
	if level == current + 1:
		return true
	if level > mini(EffectCatalog.direct_drop_level(series_id), int(rules["ceiling"])):
		return false
	for lower: int in range(current + 1, level):
		if not EffectCatalog.level_row(series_id, lower).is_empty() and not _level_open(series_id, lower):
			return false
	return true


## 不合法候选的替代：前置缺失时沿前置链找到缺的系列，否则取本系列 top_level 以下最高的合法等级；都不合法返回空表。
static func _stand_in_row(series_id: String, top_level: int, owned: Dictionary, rules: Dictionary) -> Dictionary:
	var series: Dictionary = EffectCatalog.series_row(series_id)
	if series.is_empty() or RunMode.min_floor_of(series) > int(rules["chapter"]) or _excluded(series, owned):
		return {}
	var missing: Dictionary = _missing_requirement(series, owned)
	if not missing.is_empty():
		return _stand_in_row(str(missing["series"]), int(missing["level"]), owned, rules)
	var current: int = int(owned.get(series_id, 0))
	for level: int in range(top_level, current, -1):
		if _level_reachable(series_id, level, current, rules):
			var row: Dictionary = _offered_row(series_id, level, rules)
			if not row.is_empty():
				return row
	return {}


## 本局互斥：已持有互斥系列时这条系列彻底不进候选，也不改投其他效果。
static func _excluded(series: Dictionary, owned: Dictionary) -> bool:
	for excluded: Variant in series.get("excludes", []):
		if int(owned.get(str(excluded), 0)) > 0:
			return true
	return false


## 第一条未满足的跨系列硬前置 {series, level}；全部满足返回空表。只做资格判断，不改任何概率。
static func _missing_requirement(series: Dictionary, owned: Dictionary) -> Dictionary:
	var needs: Variant = series.get("requires", {})
	if not (needs is Dictionary):
		return {}
	for key: Variant in (needs as Dictionary).keys():
		var minimum: int = int((needs as Dictionary)[key])
		if int(owned.get(str(key), 0)) < minimum:
			return {"series": str(key), "level": minimum}
	return {}


## 连续未出现的角色轻量加权（0/1次=1.0、2次=1.15、3次及以上=1.3），不强制占槽。
static func _starvation_factor(misses: int) -> float:
	return STARVATION_FACTORS[clampi(misses-1,0,STARVATION_FACTORS.size()-1)]


## 同池排除同系列的所有等级，确保不会用升级版占据另一个候选位。
static func _unused(candidates: Array[Dictionary], chosen: Array[String]) -> Array[Dictionary]:
	var series: Array[String] = []
	for id: String in chosen:
		series.append(str(EffectCatalog.effect_row(id).get("series_id","")))
	var result: Array[Dictionary] = []
	for row: Dictionary in candidates:
		if not series.has(str(row["series_id"])):
			result.append(row)
	return result


## 只对尚有合法候选的稀有度抽取，缺档时重分配概率而不偷偷升档。
static func _available_rarities(candidates: Array[Dictionary], chosen: Array[String]) -> Array[int]:
	var result: Array[int] = []
	for row: Dictionary in _unused(candidates,chosen):
		var rarity: int = int(row["rarity"])
		if not result.has(rarity):
			result.append(rarity)
	result.sort()
	return result


## 严格抽一个稀有度；只在有候选且权重为正的档位归一化，0权重不自然出现。
## minimum / high 只有旧五选一槽位会传入，普通池恒为 0 / false。
## 第四层起读独立表；override 非空时整表替换（第五层后段）。
static func _roll_rarity(stage: String, minimum: int, high: bool, enabled4: bool, rng: RandomNumberGenerator, available: Array[int], chapter: int = 0, override: Dictionary = {}) -> int:
	var rates: Dictionary = EffectCatalog.rarity_rates(stage)
	if chapter >= 4 and stage == "final":
		if _floor4_rates.is_empty():
			var rules: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://resources/config/chapter4_rewards.json"))
			_floor4_rates = rules.get("effect_rarity_rates",{})
		if not _floor4_rates.is_empty():
			rates = _floor4_rates
	if not override.is_empty():
		rates = override
	## 第四层稀有度4按危机等级取独立权重，其余档沿用当前表。
	if chapter == 4:
		rates = rates.duplicate()
		rates["4"] = CrisisLevel.floor4_rarity4_weight()
	var total: float = 0.0
	var weights: Dictionary = {}
	for rarity: int in available:
		var value: float = float(rates.get(str(rarity),0.0))
		if rarity < minimum or (rarity == 4 and not enabled4):
			value = 0.0
		if high and rarity >= 3:
			value *= HIGH_SLOT_RARITY_BOOST
		weights[rarity] = value
		total += value
	if total <= 0.0:
		return -1
	var roll: float = rng.randf()*total
	for rarity: int in available:
		var weight: float = float(weights[rarity])
		if weight <= 0.0:
			continue
		roll -= weight
		if roll < 0.0:
			return rarity
	return available.back()


## 同稀有度内先按饿死权重随机角色，再等概率随机效果。
## spread_roles 只给旧五选一：同池已出现的角色再乘 SAME_ROLE_FACTOR；普通池传 false。
static func _pick(candidates: Array[Dictionary], chosen: Array[String], rarity: int, rng: RandomNumberGenerator, starvation: Dictionary, spread_roles: bool = true) -> String:
	var by_role: Dictionary = {}
	for row: Dictionary in _unused(candidates,chosen):
		if int(row["rarity"]) == rarity:
			var role: String = str(row["character"])
			if not by_role.has(role):
				by_role[role] = []
			(by_role[role] as Array).append(str(row["effect_id"]))
	if by_role.is_empty():
		return ""
	var weights: Dictionary = {}
	var total: float = 0.0
	var roles: Array = by_role.keys()
	roles.sort()
	for value: Variant in roles:
		var role: String = str(value)
		var weight: float = role_weight(role,chosen,starvation,spread_roles)
		weights[role] = weight
		total += weight
	var roll: float = rng.randf()*total
	var selected: String = str(roles.back())
	for value: Variant in roles:
		var role: String = str(value)
		roll -= float(weights[role])
		if roll < 0.0:
			selected = role
			break
	var effects: Array = by_role[selected]
	return str(effects[rng.randi_range(0,effects.size()-1)])


## 单个角色在本次抽取中的权重（纯函数，供回归直接核对）：饿死补偿 ×（旧五选一才有的同池降权）。
static func role_weight(role: String, chosen: Array[String], starvation: Dictionary, spread_roles: bool) -> float:
	var weight: float = _starvation_factor(int(starvation.get(role,0)))
	if not spread_roles:
		return weight
	var appearances: int = 0
	for id: String in chosen:
		if str(EffectCatalog.effect_row(id)["character"]) == role:
			appearances += 1
	return weight*pow(SAME_ROLE_FACTOR,appearances)


## 整池结束后更新一次：出现即清零；未出现且本请求确有合法候选才加1。
static func _apply_starvation(unlocked: Dictionary, chosen: Array[String],
		starvation: Dictionary, candidates: Array[Dictionary]) -> void:
	var appeared: Dictionary = {}
	for effect_id: String in chosen:
		var row: Dictionary = EffectCatalog.effect_row(effect_id)
		appeared[str(row.get("character", ""))] = true
	for role_key: Variant in unlocked.keys():
		var character: String = str(role_key)
		if not bool(unlocked[character]):
			continue
		if appeared.has(character):
			starvation[character] = 0
		else:
			var has_candidate: bool = false
			for row: Dictionary in candidates:
				if str(row.get("character", "")) == character:
					has_candidate = true
					break
			if has_candidate:
				starvation[character] = int(starvation.get(character, 0)) + 1


# ---------------------------------------------------------------- 小工具

## 深拷贝字典参数，非字典返回空表。
static func _copy(value: Variant) -> Dictionary:
	if value is Dictionary:
		return (value as Dictionary).duplicate(true)
	return {}
