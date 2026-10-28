## ===== 博士纯逻辑账本：费用、额度、24槽状态机、预留事务、编队击溃、门伤害与情报、回费来源 =====
## 不持有节点；所有外部事件以ID与数值传入，便于脱离地图做边界测试。
## 槽状态：READY -> RESERVED -> DESCENDING -> ACTIVE -> COOLDOWN -> READY。
## 预留/提交/取消、击溃、夺回回费和德克萨斯回费都幂等，重复调用不会双扣、双放或双回。
extends RefCounted
class_name DoctorLedger

const READY: String = "ready"
const RESERVED: String = "reserved"
const DESCENDING: String = "descending"
const ACTIVE: String = "active"
const COOLDOWN: String = "cooldown"
const LOSS_LIMIT: int = 16 ## 近期损失队列定长。
const EPSILON: float = 0.0001 ## 计时边界容差。

var roster: Chapter5DoctorRoster = null ## 名册与参数。
var time: float = 0.0 ## 账本战斗钟（暂停不推进）。
var cost: float = 0.0 ## 实际费用（含已预留部分）。
var reserved_cost: float = 0.0 ## 已预留未提交的费用。
var quota_used: int = 0 ## 已落地且未击溃编队占用的额度。
var reserved_quota: int = 0 ## 已预留未提交的额度。
var hp: int = 100 ## 博士生命百分比，整数避免浮点残血。
var slots: Array[Dictionary] = [] ## 稳定顺序的槽状态。
var reservations: Dictionary = {} ## 预留ID -> 预留记录。
var formations: Dictionary = {} ## 编队实例ID -> 编队记录。
var first_captures: Dictionary = {} ## 首次被我方攻陷的门 -> 账本时刻（伤害/情报/百夫长同一来源）。
var damage_log: Array[Dictionary] = [] ## 门伤害流水。
var refund_paid_at: Dictionary = {} ## 门ID -> 上次夺回回费时刻（独立于伤害集合）。
var income_log: Array[Dictionary] = [] ## 回费流水（来源、数额、实际入账）。
var losses: Array[Dictionary] = [] ## 近期击溃记录（受挫惩罚输入）。
var centurion_requested: bool = false ## 百夫长只请求一次。
var centurion_reason: String = "" ## 首个满足的触发条件。
var _slot_index: Dictionary = {} ## 槽ID -> slots 下标。
var _reservation_serial: int = 0 ## 预留ID自增。
var _flag_cycles: Dictionary = {} ## 旗手编队实例ID -> 技能周期。
var _texas_casts: Dictionary = {} ## 已结算的德克萨斯施放键。

## 用名册初始化：初费、全部槽 READY。
func setup(data: Chapter5DoctorRoster) -> void:
	roster = data
	time = 0.0
	cost = float(roster.economy.get("start_cost", 20.0))
	reserved_cost = 0.0
	quota_used = 0
	reserved_quota = 0
	hp = 100
	slots.clear()
	_slot_index.clear()
	for layout: Dictionary in roster.slot_layout():
		_slot_index[str(layout["slot_id"])] = slots.size()
		slots.append({"slot_id": str(layout["slot_id"]), "definition_id": str(layout["definition_id"]), "state": READY,
			"deployments": 0, "cooldown_left": 0.0, "formation_id": 0, "reservation_id": 0})

## 费用上限。
func cost_cap() -> float:
	return float(roster.economy.get("cost_cap", 99.0))

## 额度上限。
func quota_cap() -> int:
	return int(roster.economy.get("quota_cap", 20))

## 可动用费用 = 实际费用 - 已预留。
func available_cost() -> float:
	return cost - reserved_cost

## 可动用额度 = 上限 - 已用 - 已预留。
func available_quota() -> int:
	return quota_cap() - quota_used - reserved_quota

## 推进战斗钟：费用回复（溢出丢弃）、槽冷却与旗手周期；返回本步旗手回费流水。
## stunned_flags：本帧被控的旗手编队ID，其技能钟冻结。
func advance(delta: float, stunned_flags: Array = []) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if delta <= 0.0:
		return events
	time += delta
	add_cost(float(roster.economy.get("cost_per_second", 1.0)) * delta, "base")
	for entry: Dictionary in slots:
		if str(entry["state"]) == COOLDOWN:
			entry["cooldown_left"] = maxf(0.0, float(entry["cooldown_left"]) - delta)
			if float(entry["cooldown_left"]) <= EPSILON:
				entry["cooldown_left"] = 0.0
				entry["state"] = READY
	for formation_id: Variant in _flag_cycles.keys():
		if stunned_flags.has(int(formation_id)):
			continue
		events.append_array(_advance_flag(int(formation_id), delta))
	return events

## 入账：封顶99，超出部分丢弃；返回实际入账数。
func add_cost(amount: float, source: String) -> float:
	if amount <= 0.0:
		return 0.0
	var before: float = cost
	cost = minf(cost_cap(), cost + amount)
	var applied: float = cost - before
	if source != "base":
		income_log.append({"source": source, "amount": amount, "applied": applied, "time": time})
	return applied

## 槽当前状态副本。
func slot(slot_id: String) -> Dictionary:
	return slots[int(_slot_index[slot_id])] if _slot_index.has(slot_id) else {}

## 槽下一次部署的价格（成功落地次数决定）。
func price_of(slot_id: String) -> int:
	var state: Dictionary = slot(slot_id)
	return roster.price(str(state["definition_id"]), int(state["deployments"])) if not state.is_empty() else 0

## 槽占用额度。
func quota_of(slot_id: String) -> int:
	var state: Dictionary = slot(slot_id)
	return int(roster.definition(str(state["definition_id"])).get("quota", 0)) if not state.is_empty() else 0

## 预留前置检查；返回空串表示可行，否则为拒绝原因。
func reserve_block(slot_id: String) -> String:
	var state: Dictionary = slot(slot_id)
	if state.is_empty():
		return "unknown_slot"
	if str(state["state"]) == COOLDOWN:
		return "cooldown"
	if str(state["state"]) != READY:
		return "busy"
	if float(price_of(slot_id)) > available_cost() + EPSILON:
		return "cost"
	if quota_of(slot_id) > available_quota():
		return "quota"
	return ""

## 预留费用与额度；同一槽不能重复预留。返回预留ID，0 表示失败。
func reserve(slot_id: String, plan_id: int = 0, point: Vector2 = Vector2.ZERO, expiry: float = 8.0) -> int:
	if not reserve_block(slot_id).is_empty():
		return 0
	_reservation_serial += 1
	var state: Dictionary = slot(slot_id)
	var price: int = price_of(slot_id)
	var quota: int = quota_of(slot_id)
	reservations[_reservation_serial] = {"id": _reservation_serial, "slot_id": slot_id, "price": price, "quota": quota, "plan_id": plan_id,
		"point": point, "created_at": time, "expiry": time + expiry, "state": RESERVED}
	reserved_cost += float(price)
	reserved_quota += quota
	state["state"] = RESERVED
	state["reservation_id"] = _reservation_serial
	return _reservation_serial

## 预留进入降落阶段（已发话、已显示落点）。
func mark_descending(reservation_id: int) -> bool:
	var entry: Dictionary = reservations.get(reservation_id, {}) as Dictionary
	if entry.is_empty() or str(entry["state"]) != RESERVED:
		return false
	entry["state"] = DESCENDING
	slot(str(entry["slot_id"]))["state"] = DESCENDING
	return true

## 取消预留：释放费用与额度，不涨价、不进冷却；幂等。
func cancel(reservation_id: int, reason: String = "") -> bool:
	var entry: Dictionary = reservations.get(reservation_id, {}) as Dictionary
	if entry.is_empty() or str(entry["state"]) not in [RESERVED, DESCENDING]:
		return false
	entry["state"] = "cancelled"
	entry["reason"] = reason
	reserved_cost = maxf(0.0, reserved_cost - float(entry["price"]))
	reserved_quota = maxi(0, reserved_quota - int(entry["quota"]))
	var state: Dictionary = slot(str(entry["slot_id"]))
	if int(state["reservation_id"]) == reservation_id:
		state["state"] = READY
		state["reservation_id"] = 0
	reservations.erase(reservation_id)
	return true

## 完整编队落地后提交：扣费、占额度、次数+1（下次价格立即更新）、锁槽并登记编队；幂等。
## leader_id：稳定队长实例ID；guards：Boss 护卫初始数（普通编队传 0）。
func commit(reservation_id: int, formation_id: int, member_ids: Array, leader_id: int, guards: int = 0, region: String = "", plan_type: String = "") -> bool:
	var entry: Dictionary = reservations.get(reservation_id, {}) as Dictionary
	if entry.is_empty() or str(entry["state"]) not in [RESERVED, DESCENDING] or formations.has(formation_id):
		return false
	var state: Dictionary = slot(str(entry["slot_id"]))
	reserved_cost = maxf(0.0, reserved_cost - float(entry["price"]))
	reserved_quota = maxi(0, reserved_quota - int(entry["quota"]))
	cost = maxf(0.0, cost - float(entry["price"]))
	quota_used += int(entry["quota"])
	state["deployments"] = int(state["deployments"]) + 1
	state["state"] = ACTIVE
	state["reservation_id"] = 0
	state["formation_id"] = formation_id
	var definition_id: String = str(state["definition_id"])
	formations[formation_id] = {"instance_id": formation_id, "slot_id": str(entry["slot_id"]), "definition_id": definition_id,
		"member_ids": member_ids.duplicate(), "leader_id": leader_id, "initial_count": member_ids.size(), "initial_guard_count": guards,
		"quota": int(entry["quota"]), "price": int(entry["price"]), "spawn_time": time, "region": region, "plan_type": plan_type,
		"plan_id": int(entry["plan_id"]), "routed": false, "quota_released": false, "leader_dead": false, "departed": false}
	reservations.erase(reservation_id)
	if definition_id == "flag":
		_flag_cycles[formation_id] = {"phase": "prep", "left": float(roster.income.get("flag_first_delay", 3.0)), "elapsed": 0.0, "ticks": 0}
	return true

## 编队存活状况更新：队长死亡且活成员不超过阈值才击溃（Boss 只数护卫）。返回是否本次击溃。
## alive_guards：Boss 编队存活护卫数；普通编队传 -1，按 alive_members 计算。
func update_formation(formation_id: int, leader_alive: bool, alive_members: int, alive_guards: int = -1) -> bool:
	var record: Dictionary = formations.get(formation_id, {}) as Dictionary
	if record.is_empty() or bool(record["routed"]) or bool(record["departed"]):
		return false
	if not leader_alive and not bool(record["leader_dead"]):
		record["leader_dead"] = true
		_flag_cycles.erase(formation_id) ## 旗手阵亡：未结算周期作废，不补发。
	if leader_alive:
		return false
	var threshold: int = 0
	var living: int = alive_members
	if int(record["initial_guard_count"]) > 0:
		threshold = floori(float(record["initial_guard_count"]) / 3.0)
		living = maxi(alive_guards, 0)
	else:
		threshold = floori(float(record["initial_count"]) / 3.0)
	if living > threshold:
		return false
	_route(record)
	return true

## 击溃原子执行：标记、释放额度一次、起冷却、登记损失；残兵留场但不再绑定此槽。
func _route(record: Dictionary) -> void:
	record["routed"] = true
	if not bool(record["quota_released"]):
		record["quota_released"] = true
		quota_used = maxi(0, quota_used - int(record["quota"]))
	_flag_cycles.erase(int(record["instance_id"]))
	var state: Dictionary = slot(str(record["slot_id"]))
	if int(state["formation_id"]) == int(record["instance_id"]):
		state["formation_id"] = 0
		state["state"] = COOLDOWN
		state["cooldown_left"] = float(roster.definition(str(record["definition_id"])).get("cooldown", 30.0))
	losses.append({"time": time, "region": str(record["region"]), "plan_type": str(record["plan_type"]), "price": int(record["price"]),
		"quota": int(record["quota"]), "survived": time - float(record["spawn_time"]), "definition_id": str(record["definition_id"])})
	while losses.size() > LOSS_LIMIT:
		losses.remove_at(0)

## 主动撤回视作歼灭：按实际部署价返一半，释放额度、开始冷却并登记损失；重复撤回不回费。
## 返回实际入账（费用上限可能截断），成功与否由 withdrawn 标记区分，不能用入账是否为零判断。
func withdraw(formation_id: int) -> float:
	var record: Dictionary = formations.get(formation_id, {}) as Dictionary
	if record.is_empty() or bool(record["routed"]) or bool(record["departed"]) or bool(record.get("withdrawn", false)):
		return 0.0
	record["withdrawn"] = true
	record["leader_dead"] = true
	record["departed"] = true
	_route(record)
	return add_cost(float(record["price"]) * 0.5, "withdraw:" + str(record["slot_id"]))

## 非战斗离场（终局清理/退房）：释放额度，不起冷却、不记损失、不回费；幂等。
func depart(formation_id: int) -> bool:
	var record: Dictionary = formations.get(formation_id, {}) as Dictionary
	if record.is_empty() or bool(record["departed"]):
		return false
	record["departed"] = true
	_flag_cycles.erase(formation_id)
	if not bool(record["quota_released"]):
		record["quota_released"] = true
		quota_used = maxi(0, quota_used - int(record["quota"]))
	var state: Dictionary = slot(str(record["slot_id"]))
	if int(state["formation_id"]) == formation_id:
		state["formation_id"] = 0
		state["state"] = READY
	return true

## 我方首次攻陷某门：返回 {first, damage, distinct}；重复攻陷不再扣血。
func gate_captured(gate_id: String) -> Dictionary:
	if first_captures.has(gate_id):
		return {"first": false, "damage": 0, "distinct": first_captures.size()}
	first_captures[gate_id] = time
	var central: bool = gate_id == str(roster.gates.get("central_gate", "Blue6"))
	var damage: int = int(roster.gates.get("central_damage" if central else "small_damage", 10))
	var before: int = hp
	hp = maxi(0, hp - damage)
	damage_log.append({"gate": gate_id, "damage": before - hp, "time": time, "hp": hp})
	return {"first": true, "damage": before - hp, "distinct": first_captures.size()}

## 博士正常夺回一扇门：同门30秒内不重复回费，不补发；返回实际入账。
func gate_recaptured(gate_id: String) -> float:
	var last: float = float(refund_paid_at.get(gate_id, -INF))
	if time - last < float(roster.economy.get("recapture_refund_cooldown", 30.0)) - EPSILON:
		return 0.0
	refund_paid_at[gate_id] = time
	var central: bool = gate_id == str(roster.gates.get("central_gate", "Blue6"))
	var amount: float = float(roster.economy.get("recapture_refund_central" if central else "recapture_refund_small", 8.0))
	return add_cost(amount, "recapture:" + gate_id)

## 德克萨斯一次真实施放：只认博士来源且仍在场的编队，同一施放键只结算一次。
func texas_skill(formation_id: int, cast_key: String) -> float:
	var record: Dictionary = formations.get(formation_id, {}) as Dictionary
	if record.is_empty() or str(record["definition_id"]) != "texas" or bool(record["departed"]) or _texas_casts.has(cast_key):
		return 0.0
	_texas_casts[cast_key] = true
	return add_cost(float(roster.income.get("texas_skill_refund", 12.0)), "texas")

## 旗手周期：准备3秒 -> 10秒内每1.25秒回1费共8次 -> 冷却15秒 -> 再次施放；按剩余时长逐段推进，大delta不漏次。
func _advance_flag(formation_id: int, delta: float) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	var cycle: Dictionary = _flag_cycles[formation_id]
	var duration: float = float(roster.income.get("flag_duration", 10.0))
	var tick: float = float(roster.income.get("flag_tick", 1.25))
	var total: int = int(roster.income.get("flag_ticks", 8))
	var remaining: float = delta
	var guard: int = 0
	while remaining > 0.0 and guard < 64:
		guard += 1
		var phase: String = str(cycle["phase"])
		if phase == "active":
			var step: float = minf(remaining, duration - float(cycle["elapsed"]))
			cycle["elapsed"] = float(cycle["elapsed"]) + step
			remaining -= step
			var due: int = mini(total, floori(float(cycle["elapsed"]) / tick + EPSILON))
			while int(cycle["ticks"]) < due:
				cycle["ticks"] = int(cycle["ticks"]) + 1
				var applied: float = add_cost(float(roster.income.get("flag_amount", 1.0)), "flag")
				events.append({"formation_id": formation_id, "tick": int(cycle["ticks"]), "applied": applied})
			if float(cycle["elapsed"]) >= duration - EPSILON:
				cycle["phase"] = "cooldown"
				cycle["left"] = float(roster.income.get("flag_cooldown", 15.0))
		else:
			var wait: float = minf(remaining, float(cycle["left"]))
			cycle["left"] = float(cycle["left"]) - wait
			remaining -= wait
			if float(cycle["left"]) <= EPSILON:
				cycle["phase"] = "active"
				cycle["elapsed"] = 0.0
				cycle["ticks"] = 0
	return events

## 旗手技能状态快照（HUD/测试）；无记录返回空字典。
func flag_cycle(formation_id: int) -> Dictionary:
	return (_flag_cycles.get(formation_id, {}) as Dictionary).duplicate()

## 已首次攻陷的不同门数（情报等级与百夫长条件同源）。
func distinct_captures() -> int:
	return first_captures.size()

## 情报等级 0~4：0费用机制、1编制、2冷却与状态、3下次费用、4当前费用与回复速度。
func intel_level() -> int:
	return mini(4, first_captures.size())

## 百夫长请求：两门首次攻陷或第3波实际开始，任一先满足请求一次；同帧双条件只记一次。
func request_centurion(reason: String) -> bool:
	if centurion_requested:
		return false
	centurion_requested = true
	centurion_reason = reason
	return true

## 区域/战术近期受挫惩罚：快速覆灭的高价编队记入，60秒尺度衰减。
func loss_penalty(region: String, plan_type: String) -> float:
	var penalty: float = 0.0
	for loss: Dictionary in losses:
		if str(loss["region"]) != region and str(loss["plan_type"]) != plan_type:
			continue
		var quick: float = clampf(1.0 - float(loss["survived"]) / 30.0, 0.0, 1.0)
		var weight: float = (float(loss["price"]) / 30.0 + float(loss["quota"]) / 7.0) * quick
		penalty += weight * exp(-(time - float(loss["time"])) / 60.0) * (1.0 if str(loss["region"]) == region else 0.5)
	return penalty

## 实际回复速度（基础每秒 + 当前作战中旗手的平均回费），供情报4显示。
func income_rate() -> float:
	var rate: float = float(roster.economy.get("cost_per_second", 1.0))
	for cycle: Dictionary in _flag_cycles.values():
		if str(cycle["phase"]) == "active":
			rate += float(roster.income.get("flag_amount", 1.0)) / float(roster.income.get("flag_tick", 1.25))
	return rate

## 存活且未击溃的博士编队记录。
func live_formations() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for record: Dictionary in formations.values():
		if not bool(record["routed"]) and not bool(record["departed"]):
			result.append(record)
	return result
