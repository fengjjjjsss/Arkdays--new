## ===== 博士战术评估：只读快照 -> 候选战术评分 -> 配兵（模板+贪心补短板），不碰节点与血量 =====
## 中央保卫最优先；其余候选为经济、推进、救门、夺门、护旗、火力、斩首、包围、红门奇袭、反击/总攻、重整与保存资源。
## 传入战略态势时另生成态势菜单内的扩展战术（据点加固、拦截、收缩防线、侧翼、猎杀小队、伏击、远程压制、截击援军、死守核心），
## 并按菜单权重给全部候选加权；不传时保持原候选与分数（账本与情境测试直接调用）。
## 硬过滤（费用/额度/冷却/合法目标）在配兵时完成；软评分扣受挫惩罚；接近时用独立种子随机选择。
## 快照带道路图（snapshot["map"]，DoctorMap）时，拦截、伏击、收缩防线与侧翼按道路距离和来向取点；不带时用直线几何。
## 配兵可传构筑画像，按编制角色与人数加减分（不改硬过滤）。计划只挑角色；落点与命令由编制站位决定（DoctorController）。
extends RefCounted
class_name DoctorTactics

const TIE_MARGIN: float = 0.05 ## 分差小于此值视为接近，随机择一。
const SWITCH_MARGIN: float = 0.15 ## 切换主计划需超过当前计划这么多。
const SAVE_SCORE: float = 0.22 ## 低于“保存资源”分的计划不执行，不硬填额度。
const PENALTY_WEIGHT: float = 0.18 ## 受挫惩罚折算到分数的系数。
const URGENT: Array[String] = ["central", "save_gate", "economy", "guard_income"] ## 不因为Boss攒费而推迟的计划。
const PENDING_THREAT_SCALE: float = 0.7 ## 在途赴援人数折算成门威胁的折扣（人还在路上，不按已落地算满）。
## 配兵失败的“主动攒费”类原因：缺钱、缺额度、在途已满、为Boss攒费。这类不降级到下一名候选，费用留着。
const SAVE_BLOCKS: Array[String] = ["cost", "quota", "inflight", "budget"]

var last_scores: Array[Dictionary] = [] ## 最近一轮候选与分数（开发调试视图读取）。

## 门的失守威胁（0..1）：占领进度、附近我方人数（含在途赴援的折扣），减去附近敌方守军。
static func gate_threat(gate: Dictionary) -> float:
	var friendly: float = float(gate["friendly_near"]) + float(gate.get("doctor_pending", 0)) * PENDING_THREAT_SCALE
	return clampf(float(gate["progress"]) * 1.4 + friendly / 10.0 - float(gate.get("hostile_near", 0)) / 12.0, 0.0, 1.0)

## 一轮评估：返回按分数降序的候选计划（含“保存资源”）；strategy 为空时不生成扩展战术、不加权。
func evaluate(snapshot: Dictionary, ledger: DoctorLedger, region_of: Callable = Callable(), strategy: DoctorStrategy = null) -> Array[Dictionary]:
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
		var threat: float = gate_threat(gate)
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
		if int(snapshot.get("rear_live", 0)) == 0:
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
	if strategy != null:
		_extend(plans, snapshot, ledger, strategy)
	plans.append(_plan("save", SAVE_SCORE, Vector2(INF, INF), [], 0, "", ""))
	for plan: Dictionary in plans:
		if str(plan["type"]) in ["save", "central"]:
			if strategy != null and str(plan["type"]) == "central":
				plan["score"] = float(plan["score"]) * strategy.weight("central")
			continue
		var target: Vector2 = plan["target"] as Vector2
		plan["region"] = str(region_of.call(target)) if region_of.is_valid() and target.is_finite() else ""
		plan["score"] = float(plan["score"]) - ledger.loss_penalty(str(plan["region"]), str(plan["type"])) * PENALTY_WEIGHT
		if bool(plan.get("hopeless", false)):
			plan["score"] = float(plan["score"]) * 0.3 ## 无法挽救的侧门放弃，不持续向死地添兵。
		if strategy != null:
			plan["score"] = float(plan["score"]) * strategy.weight(str(plan["type"]))
	plans.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["score"]) > float(b["score"]))
	last_scores = plans.duplicate(true)
	return plans

## 态势扩展战术：只生成当前态势菜单里的类型；分数基线略低于原战术，靠态势权重胜出。
func _extend(plans: Array[Dictionary], snapshot: Dictionary, ledger: DoctorLedger, strategy: DoctorStrategy) -> void:
	var time: float = float(snapshot.get("time", 0.0))
	var cost_ratio: float = clampf(ledger.available_cost() / ledger.cost_cap(), 0.0, 1.0)
	var hp: float = clampf(float(snapshot.get("hp_ratio", 1.0)), 0.0, 1.0)
	var center: Vector2 = snapshot.get("friendly_center", Vector2(INF, INF)) as Vector2
	var squad: Vector2 = snapshot.get("squad_center", Vector2(INF, INF)) as Vector2
	var front: Vector2 = snapshot.get("front", Vector2(INF, INF)) as Vector2
	var exposure: float = clampf(1.0 - float(snapshot.get("escort", 0.0)) / 4.0, 0.0, 1.0)
	var road: DoctorMap = snapshot.get("map") as DoctorMap
	var open: Array[Dictionary] = []
	for raw: Variant in snapshot.get("gates", []) as Array:
		if not bool((raw as Dictionary)["captured"]):
			open.append(raw as Dictionary)
	## 据点加固：无人看守、尚无威胁的蓝门预先布防，离我方越近越优先，中央另加分。
	if strategy.offers("fortify"):
		var best: Dictionary = {}
		var best_value: float = -INF
		for gate: Dictionary in open:
			if gate_threat(gate) >= 0.2 or int(gate["doctor_near"]) > 0 or int(gate.get("doctor_pending_groups", 0)) > 0 or int(gate.get("hostile_near", 0)) >= 3:
				continue
			var closeness: float = 1.0 - clampf(center.distance_to(gate["point"] as Vector2) / 900.0, 0.0, 1.0) if center.is_finite() else 0.0
			var value: float = closeness * 0.12 + (0.06 if bool(gate["central"]) else 0.0)
			if value > best_value:
				best_value = value
				best = gate
		if not best.is_empty():
			plans.append(_plan("fortify", 0.26 + best_value, best["point"] as Vector2, ["line", "melee"], 1, "defend", str(best["id"])))
	## 拦截：在我方与受威胁蓝门之间横插一队，先挡住再说。
	if strategy.offers("screen") and center.is_finite():
		var worst: Dictionary = {}
		var worst_threat: float = 0.15
		for gate: Dictionary in open:
			var threat: float = gate_threat(gate)
			if threat > worst_threat:
				worst_threat = threat
				worst = gate
		if not worst.is_empty():
			var block: Vector2 = road.point_along(center, worst["point"] as Vector2, 0.55) if road != null else center.lerp(worst["point"] as Vector2, 0.55)
			plans.append(_plan("screen", 0.28 + worst_threat * 0.35, block, ["line", "ranged", "melee"], 1, "hold", str(worst["id"])))
	## 收缩防线：放弃已救不回的侧门，转守离它最近的下一扇蓝门。
	if strategy.offers("fallback"):
		for gate: Dictionary in open:
			if bool(gate["central"]) or float(gate["progress"]) <= 0.85 or int(gate["doctor_near"]) > 0:
				continue
			var next: Dictionary = {}
			var nearest: float = INF
			for other: Dictionary in open:
				var distance: float = _gap(road, gate["point"] as Vector2, other["point"] as Vector2)
				if other != gate and distance < nearest:
					nearest = distance
					next = other
			if not next.is_empty():
				plans.append(_plan("fallback", 0.36, next["point"] as Vector2, ["line", "melee"], 1, "defend", str(next["id"])))
				break
	## 侧翼迂回：落在前线一侧，再从侧面压向我方主力；左右每10秒轮换，避免总从同一边来。
	## 有道路图时优先取沿道路接近主力的来向与正面不同的一侧（真正从另一条路包抄）。
	if strategy.offers("flank") and front.is_finite() and center.is_finite() and center.distance_to(front) > 1.0:
		var side: Vector2 = center.direction_to(front).orthogonal() * (1.0 if int(time / 10.0) % 2 == 0 else -1.0)
		var spot: Vector2 = front + side * 120.0
		if road != null and road.ready():
			var main_key: String = road.approach_key(front, center)
			if road.approach_key(spot, center) == main_key and road.approach_key(front - side * 120.0, center) != main_key:
				spot = front - side * 120.0
		var flank: Dictionary = _plan("flank", 0.28 + cost_ratio * 0.15, spot, ["fast", "assault", "melee"], 1, "attack", "")
		flank["goal"] = center
		plans.append(flank)
	if squad.is_finite():
		## 猎杀小队：越过小兵，两路直扑队员；护卫越少越想打。
		if strategy.offers("hunt_squad"):
			var hunt: Dictionary = _plan("hunt_squad", 0.26 + exposure * 0.25 + float(int(snapshot.get("downed_players", 0))) * 0.08, squad, ["fast", "assault", "melee"], 2, "hunt", "")
			hunt["directions"] = 2
			plans.append(hunt)
		## 伏击：在小队前往最近蓝门的路上提前落位守株待兔。
		if strategy.offers("ambush"):
			var ahead: Vector2 = Vector2(INF, INF)
			var nearest_gate: float = INF
			for gate: Dictionary in open:
				var distance: float = _gap(road, squad, gate["point"] as Vector2)
				if distance > 120.0 and distance < nearest_gate:
					nearest_gate = distance
					ahead = gate["point"] as Vector2
			if ahead.is_finite():
				var lurk: Vector2 = road.point_along(squad, ahead, 0.6) if road != null else squad.lerp(ahead, 0.6)
				plans.append(_plan("ambush", 0.3, lurk, ["melee", "line", "fast"], 1, "hold", ""))
		## 远程压制：炮兵与射手远距离点名小队。
		if strategy.offers("snipe") and time > 20.0:
			plans.append(_plan("snipe", 0.27 + exposure * 0.1, squad, ["artillery", "ranged"], 1, "attack", ""))
	## 截击援军：打离队员较远、成团行军的我方小兵。
	var cluster: Vector2 = snapshot.get("support_cluster", Vector2(INF, INF)) as Vector2
	if strategy.offers("intercept") and cluster.is_finite():
		plans.append(_plan("intercept", 0.28 + minf(float(int(snapshot.get("support_cluster_size", 0))), 12.0) * 0.01, cluster, ["melee", "ranged", "line"], 1, "attack", ""))
	## 死守核心：中央蓝门不论有无威胁都压上重兵，生命越低越坚决。
	if strategy.offers("last_stand"):
		for gate: Dictionary in open:
			if bool(gate["central"]):
				plans.append(_plan("last_stand", 0.3 + (1.0 - hp) * 0.35, gate["point"] as Vector2, ["line", "melee", "boss"], 2, "defend", str(gate["id"])))
				break

## 两点距离：有道路图走道路，否则直线。
static func _gap(road: DoctorMap, a: Vector2, b: Vector2) -> float:
	return road.road_distance(a, b) if road != null else a.distance_to(b)

## 在接近的高分计划中用独立随机源择一；与当前计划比较切换门槛和最短承诺。
## 不信任传入顺序：先剔除不可执行（分数≤0）的计划并按分数重排，再按真实最高分计算近分。
## 已产生的中央救援候选在近分随机与承诺之前硬仲裁（floor5.md「中央大门告急最优先」）。
func choose(plans: Array[Dictionary], current: Dictionary, now: float, rng: RandomNumberGenerator) -> Dictionary:
	var ranked: Array[Dictionary] = []
	for plan: Dictionary in plans:
		if float(plan["score"]) > 0.0:
			ranked.append(plan)
	if ranked.is_empty():
		return {}
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["score"]) > float(b["score"]))
	ranked = _urgent_central(ranked)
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
	## 承诺期未满：只从本轮新候选里找同类型同门的计划，继承 id 与承诺期。
	for plan: Dictionary in ranked:
		if str(plan["type"]) == str(current["type"]) and str(plan["gate"]) == str(current["gate"]):
			plan["id"] = current.get("id", 0)
			plan["commit_until"] = current.get("commit_until", 0.0)
			return plan
	## 找不到同类（目标已消失、战术前提已破）就不履行旧承诺：返回本轮真实候选，绝不把旧字典原样交回执行层。
	return pick

## 已产生的中央救援候选优先于近分随机与承诺；没有中央候选时原样返回，未触发中央的局面不受影响。
func _urgent_central(ranked: Array[Dictionary]) -> Array[Dictionary]:
	var central: Array[Dictionary] = []
	for plan: Dictionary in ranked:
		if str(plan["type"]) == "central":
			central.append(plan)
	return central if not central.is_empty() else ranked

## 配兵：按计划角色从可用槽贪心挑选；同类多槽只看最低价可用槽。返回槽ID列表（可能为空）。
## allowed：本模式可用编制过滤（接管教学只用小编制），在挑选前生效。
## saving：正在为Boss攒费时，非紧急计划不动用会让费用跌破该价格的编制。
## profile：构筑画像，按编制角色与人数加减分（经济计划只看价格，不受影响）。
func pick_slots(plan: Dictionary, ledger: DoctorLedger, saving_price: int = 0, allowed: Callable = Callable(), profile: DoctorProfile = null) -> Array[String]:
	var report: Dictionary = pick_slots_report(plan, ledger, saving_price, allowed, profile)
	var slots: Array[String] = []
	slots.assign(report.get("slots", []))
	return slots

## 配兵并给出拒绝原因：返回 {slots, reason}。reason 为空表示配齐；否则为
## cost / quota / inflight / budget（主动攒费，不降级）或 cooldown / busy / no_target（本轮执行不了，可降级）。
func pick_slots_report(plan: Dictionary, ledger: DoctorLedger, saving_price: int = 0, allowed: Callable = Callable(), profile: DoctorProfile = null) -> Dictionary:
	var wanted: Array = plan.get("roles", []) as Array
	var count: int = int(plan.get("count", 0))
	var result: Array[String] = []
	var report: Dictionary = {"slots": result, "reason": ""}
	if wanted.is_empty() or count <= 0:
		report["reason"] = "no_target"
		return report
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
			if profile != null:
				value += float(profile.counter_weights.get(definition_id, 0.0))
				value += profile.role_bonus(ledger.roster.definition(definition_id).get("roles", []) as Array, ledger.roster.roster(definition_id).size())
			if float(price) > cost_left / float(count - round_index) + 0.0001:
				value -= 3.0 ## 多队计划按剩余队数分摊费用，避免一队吃光预算让另一翼落空。
			if str(plan["type"]) == "economy":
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
	if result.size() < count:
		report["reason"] = _slot_block(plan, ledger, result, wanted, allowed, saving_price)
	return report

## 配兵没配齐的原因：按“本轮执行不了 > 主动攒费”的优先级合并各可用槽的阻塞码。
func _slot_block(plan: Dictionary, ledger: DoctorLedger, picked: Array[String], wanted: Array, allowed: Callable, saving_price: int) -> String:
	var reason: String = ""
	for entry: Dictionary in ledger.slots:
		var definition_id: String = str(entry["definition_id"])
		if picked.has(str(entry["slot_id"])):
			continue
		if allowed.is_valid() and not bool(allowed.call(definition_id)):
			continue
		var match_count: int = 0
		for role: Variant in wanted:
			if ledger.roster.has_role(definition_id, str(role)):
				match_count += 1
		if match_count == 0:
			continue
		var state: String = str(entry["state"])
		if state == DoctorLedger.COOLDOWN:
			reason = _merge_reason(reason, "cooldown")
			continue
		if state != DoctorLedger.READY:
			reason = _merge_reason(reason, "busy")
			continue
		var price: int = ledger.price_of(str(entry["slot_id"]))
		var quota: int = ledger.quota_of(str(entry["slot_id"]))
		if saving_price > 0 and str(plan["type"]) not in URGENT and not bool(plan.get("emergency", false)) and not ledger.roster.has_role(definition_id, "boss") and ledger.available_cost() - float(price) < float(saving_price):
			reason = _merge_reason(reason, "budget")
			continue
		if float(price) > ledger.available_cost() + 0.0001:
			reason = _merge_reason(reason, "cost")
			continue
		if quota > ledger.available_quota():
			reason = _merge_reason(reason, "quota")
			continue
		## 状态可用却没能入选：同类更便宜的槽已占用，或本轮前面已经挑走了同种编制。
		reason = _merge_reason(reason, "busy")
	return reason if not reason.is_empty() else "no_target"

## 合并两个阻塞码：优先保留“本轮执行不了”的那一个；两个都是主动攒费时保留先到的。
static func _merge_reason(current: String, next: String) -> String:
	if current.is_empty():
		return next
	if current in SAVE_BLOCKS:
		return next if next not in SAVE_BLOCKS else current
	return current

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
