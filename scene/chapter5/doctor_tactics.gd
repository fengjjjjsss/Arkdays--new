## ===== 博士战术评估：只读快照 -> 候选战术评分 -> 配兵（模板+贪心补短板），不碰节点与血量 =====
## 中央保卫最优先；其余候选为经济、推进、救门、夺门、护旗、火力、斩首、包围、红门奇袭、反击/总攻、重整与保存资源。
## 硬过滤（费用/额度/冷却/合法目标）在配兵时完成；软评分扣受挫惩罚；接近时用独立种子随机选择。
extends RefCounted
class_name DoctorTactics

const TIE_MARGIN: float = 0.05 ## 分差小于此值视为接近，随机择一。
const SWITCH_MARGIN: float = 0.15 ## 切换主计划需超过当前计划这么多。
const SAVE_SCORE: float = 0.22 ## 低于“保存资源”分的计划不执行，不硬填额度。
const PENALTY_WEIGHT: float = 0.18 ## 受挫惩罚折算到分数的系数。
const URGENT: Array[String] = ["central", "save_gate", "economy", "guard_income"] ## 不因为Boss攒费而推迟的计划。

var last_scores: Array[Dictionary] = [] ## 最近一轮候选与分数（开发调试视图读取）。

## 一轮评估：返回按分数降序的候选计划（含“保存资源”）。
func evaluate(snapshot: Dictionary, ledger: DoctorLedger, region_of: Callable = Callable()) -> Array[Dictionary]:
	var plans: Array[Dictionary] = []
	var gates: Array = snapshot.get("gates", []) as Array
	var front: Vector2 = snapshot.get("front", Vector2(INF, INF)) as Vector2
	var friendly_center: Vector2 = snapshot.get("friendly_center", Vector2(INF, INF)) as Vector2
	var cost_ratio: float = clampf(ledger.available_cost() / ledger.cost_cap(), 0.0, 1.0)
	var pressure: float = 0.0
	for raw: Variant in gates:
		var gate: Dictionary = raw as Dictionary
		if bool(gate["captured"]):
			if int(gate["friendly_near"]) <= 2:
				plans.append(_plan("recapture", 0.42 + (0.25 if bool(gate["central"]) else 0.0) + cost_ratio * 0.1, gate["point"] as Vector2, ["melee", "cheap", "fast"], 1, "recapture", str(gate["id"])))
			continue
		var threat: float = clampf(float(gate["progress"]) * 1.4 + float(gate["friendly_near"]) / 10.0 - float(gate.get("hostile_near", 0)) / 12.0, 0.0, 1.0)
		pressure = maxf(pressure, threat)
		if bool(gate["central"]) and threat > 0.2:
			var central: Dictionary = _plan("central", 0.85 + threat * 0.5, gate["point"] as Vector2, ["line", "melee", "boss", "artillery"], 2, "defend", str(gate["id"]))
			central["emergency"] = true
			plans.append(central)
		elif threat > 0.3:
			var save: Dictionary = _plan("save_gate", 0.5 + threat * 0.4, gate["point"] as Vector2, ["melee", "line", "fast"], 1, "defend", str(gate["id"]))
			save["emergency"] = threat > 0.75
			save["hopeless"] = float(gate["progress"]) > 0.85 and int(gate["doctor_near"]) == 0 and not bool(gate["central"])
			plans.append(save)
	var flags_live: int = int(snapshot.get("flags_live", 0))
	var economy_point: Vector2 = snapshot.get("rear", Vector2(INF, INF)) as Vector2
	if flags_live < 2 and economy_point.is_finite():
		plans.append(_plan("economy", 0.52 - 0.18 * float(flags_live) - pressure * 0.3 + (0.12 if float(snapshot.get("time", 0.0)) < 40.0 else 0.0), economy_point, ["income"], 1, "hold", ""))
	for raw: Variant in snapshot.get("flags_threatened", []) as Array:
		plans.append(_plan("guard_income", 0.58, raw as Vector2, ["melee", "fast", "cheap"], 1, "hold", ""))
	if front.is_finite():
		plans.append(_plan("push", 0.3 + cost_ratio * 0.3, front, ["melee", "ranged", "line"], 1, "attack", ""))
	for raw: Variant in snapshot.get("engaged_front", []) as Array:
		if int(snapshot.get("artillery_live", 0)) == 0:
			plans.append(_plan("fire_support", 0.48, raw as Vector2, ["artillery"], 1, "hold", ""))
			break
	for raw: Variant in snapshot.get("isolated_players", []) as Array:
		plans.append(_plan("decapitate", 0.42 + cost_ratio * 0.08, raw as Vector2, ["fast", "assault"], 1, "attack", "")) ## 机会战术：低于经济与救门，冷却由指挥节点控制。
	if int(snapshot.get("friendly_count", 0)) >= 8 and friendly_center.is_finite() and friendly_center.x > float(snapshot.get("deep_x", 520.0)):
		var encircle: Dictionary = _plan("encircle", 0.6 + pressure * 0.2 + minf(0.1, float(int(snapshot.get("friendly_count", 0)) - 8) * 0.02), friendly_center, ["melee", "fast", "line"], 2, "attack", "")
		encircle["directions"] = 2
		plans.append(encircle)
	for raw: Variant in snapshot.get("open_reds", []) as Array:
		plans.append(_plan("red_raid", 0.34 + cost_ratio * 0.08, raw as Vector2, ["fast", "cheap"], 1, "attack", ""))
	if bool(snapshot.get("boss_ready", false)) and front.is_finite():
		var counter: Dictionary = _plan("counter" if pressure > 0.35 else "all_out", 0.42 + pressure * 0.3 + cost_ratio * 0.25, front, ["boss"], 1, "attack", "")
		counter["save_for"] = "boss"
		plans.append(counter)
	if int(snapshot.get("recent_losses", 0)) >= 2:
		plans.append(_plan("regroup", 0.4, economy_point if economy_point.is_finite() else front, ["line", "ranged"], 1, "hold", ""))
	plans.append(_plan("save", SAVE_SCORE, Vector2(INF, INF), [], 0, "", ""))
	for plan: Dictionary in plans:
		if str(plan["type"]) in ["save", "central"]:
			continue
		var target: Vector2 = plan["target"] as Vector2
		plan["region"] = str(region_of.call(target)) if region_of.is_valid() and target.is_finite() else ""
		plan["score"] = float(plan["score"]) - ledger.loss_penalty(str(plan["region"]), str(plan["type"])) * PENALTY_WEIGHT
		if bool(plan.get("hopeless", false)):
			plan["score"] = float(plan["score"]) * 0.3 ## 无法挽救的侧门放弃，不持续向死地添兵。
	plans.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["score"]) > float(b["score"]))
	last_scores = plans.duplicate(true)
	return plans

## 在接近的高分计划中用独立随机源择一；与当前计划比较切换门槛和最短承诺。
## 不信任传入顺序：先剔除不可执行（分数≤0）的计划并按分数重排，再按真实最高分计算近分。
func choose(plans: Array[Dictionary], current: Dictionary, now: float, rng: RandomNumberGenerator) -> Dictionary:
	var ranked: Array[Dictionary] = []
	for plan: Dictionary in plans:
		if float(plan["score"]) > 0.0:
			ranked.append(plan)
	if ranked.is_empty():
		return {}
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["score"]) > float(b["score"]))
	var top: float = float(ranked[0]["score"])
	var close: Array[Dictionary] = []
	for plan: Dictionary in ranked:
		if top - float(plan["score"]) <= TIE_MARGIN:
			close.append(plan)
	var pick: Dictionary = close[rng.randi_range(0, close.size() - 1)] if close.size() > 1 else ranked[0]
	if current.is_empty() or now >= float(current.get("commit_until", 0.0)):
		return pick
	if bool(pick.get("emergency", false)) and not bool(current.get("emergency", false)):
		return pick
	if float(pick["score"]) > float(current.get("score", 0.0)) + SWITCH_MARGIN:
		return pick
	for plan: Dictionary in ranked:
		if str(plan["type"]) == str(current["type"]) and str(plan["gate"]) == str(current["gate"]):
			plan["id"] = current.get("id", 0)
			plan["commit_until"] = current.get("commit_until", 0.0)
			return plan
	return current

## 配兵：按计划角色从可用槽贪心挑选；同类多槽只看最低价可用槽。返回槽ID列表（可能为空）。
## allowed：本模式可用编制过滤（接管教学只用小编制），在挑选前生效。
## saving：正在为Boss攒费时，非紧急计划不动用会让费用跌破该价格的编制。
func pick_slots(plan: Dictionary, ledger: DoctorLedger, saving_price: int = 0, allowed: Callable = Callable()) -> Array[String]:
	var wanted: Array = plan.get("roles", []) as Array
	var count: int = int(plan.get("count", 0))
	var result: Array[String] = []
	if wanted.is_empty() or count <= 0:
		return result
	var cost_left: float = ledger.available_cost()
	var quota_left: int = ledger.available_quota()
	var used_definitions: Dictionary = {}
	for round_index: int in range(count):
		var best_slot: String = ""
		var best_value: float = -INF
		var seen: Dictionary = {}
		for entry: Dictionary in ledger.slots:
			var definition_id: String = str(entry["definition_id"])
			if seen.has(definition_id) or str(entry["state"]) != DoctorLedger.READY or result.has(str(entry["slot_id"])):
				continue
			if allowed.is_valid() and not bool(allowed.call(definition_id)):
				continue
			var price: int = ledger.price_of(str(entry["slot_id"]))
			var quota: int = ledger.quota_of(str(entry["slot_id"]))
			var cheapest: bool = true
			for other: Dictionary in ledger.slots:
				if str(other["definition_id"]) == definition_id and str(other["state"]) == DoctorLedger.READY and not result.has(str(other["slot_id"])) and ledger.price_of(str(other["slot_id"])) < price:
					cheapest = false
			if not cheapest:
				continue
			seen[definition_id] = true
			if float(price) > cost_left + 0.0001 or quota > quota_left:
				continue
			if saving_price > 0 and str(plan["type"]) not in URGENT and not bool(plan.get("emergency", false)) and not ledger.roster.has_role(definition_id, "boss") and cost_left - float(price) < float(saving_price):
				continue
			var match_count: int = 0
			for role: Variant in wanted:
				if ledger.roster.has_role(definition_id, str(role)):
					match_count += 1
			if match_count == 0:
				continue
			var value: float = float(match_count) * 2.0 + float(quota) * 0.6 - float(price) / 25.0 - (1.5 if used_definitions.has(definition_id) else 0.0)
			if float(price) > cost_left / float(count - round_index) + 0.0001:
				value -= 3.0 ## 多队计划按剩余队数分摊费用，避免一队吃光预算让另一翼落空。
			if str(plan["type"]) in ["economy"]:
				value = -float(price)
			if value > best_value:
				best_value = value
				best_slot = str(entry["slot_id"])
		if best_slot.is_empty():
			break
		result.append(best_slot)
		cost_left -= float(ledger.price_of(best_slot))
		quota_left -= ledger.quota_of(best_slot)
		used_definitions[str(ledger.slot(best_slot)["definition_id"])] = true
	return result

## 按模式收窄计划角色：去掉不可用角色（接管不出Boss），角色全被去掉的计划整项剔除；保持原有分数顺序。
func restrict_roles(plans: Array[Dictionary], banned: Array[String]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for plan: Dictionary in plans:
		var roles: Array = plan.get("roles", []) as Array
		var kept: Array = []
		for role: Variant in roles:
			if not banned.has(str(role)):
				kept.append(role)
		if not roles.is_empty() and kept.is_empty():
			continue
		plan["roles"] = kept
		result.append(plan)
	return result

## 构造一个候选计划。
func _plan(type: String, score: float, target: Vector2, roles: Array, count: int, order: String, gate: String) -> Dictionary:
	return {"type": type, "score": score, "target": target, "roles": roles, "count": count, "order": order, "gate": gate, "emergency": false}
