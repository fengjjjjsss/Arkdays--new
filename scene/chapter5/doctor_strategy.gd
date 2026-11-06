## ===== 博士战略态势：全局快照 -> 五种态势评分 -> 带滞回的随机应变切换；态势给战术菜单加权，战果评估回写士气 =====
## 指挥链：战略态势（本类，全局）-> 战术选择（DoctorTactics，局部）-> 据点与路线分配 -> 编队执行（DoctorController）-> 战果评估（record）。
## 态势不是固定流程：每轮按门压力、深入程度、生命、费用、落单与倒地重新评分，维持期内只有紧急情况或明显更优才切换。
## 构筑画像（DoctorProfile）在评分上加小幅偏置，并在菜单权重上再乘一层画像权重；未设画像时行为不变。
extends RefCounted
class_name DoctorStrategy

const POSTURES: Array[String] = ["economy", "defense", "counter", "hunt", "decisive"] ## 经营 / 防御 / 反攻 / 猎杀 / 决战。
const NAMES: Dictionary = {"economy": "经营", "defense": "防御", "counter": "反攻", "hunt": "猎杀", "decisive": "决战"} ## HUD与调试显示名。
const MIN_DWELL: float = 8.0 ## 态势最短维持秒数（中央告急除外）。
const SWITCH_MARGIN: float = 0.08 ## 维持期满后新态势需高出当前态势这么多才切换。
const URGENT_MARGIN: float = 0.2 ## 维持期内只有领先这么多（局势骤变）才提前切换。
const MORALE_DECAY: float = 0.015 ## 战果士气每秒向0回归。
const MORALE_LIMIT: float = 0.3 ## 战果士气上下限。
const CENTRAL_EMERGENCY: float = 0.55 ## 中央门威胁超过此值时立即转入防御或决战。
const CENTRAL_BREACH: float = 0.6 ## 中央门占领进度达到此比例即将失守：无视评分与维持期强制决战，低于此比例才恢复常规评估。
const OFF_MENU: float = 0.5 ## 不在当前态势菜单内的战术折算权重。
## 每种态势的战术菜单：战术类型 -> 权重（乘在候选分数上）；“保存资源”不加权。
const MENUS: Dictionary = {
	"economy": {"economy": 1.5, "guard_income": 1.3, "fortify": 1.2, "regroup": 1.2, "central": 1.0, "save_gate": 1.0, "screen": 0.9,
		"recapture": 0.8, "fire_support": 0.8, "red_raid": 0.8, "push": 0.7, "encircle": 0.7, "intercept": 0.7, "decapitate": 0.6, "counter": 0.6, "all_out": 0.4},
	"defense": {"save_gate": 1.4, "screen": 1.4, "central": 1.3, "fortify": 1.3, "fallback": 1.3, "fire_support": 1.3, "guard_income": 1.1,
		"encircle": 1.0, "intercept": 1.0, "counter": 1.0, "regroup": 1.0, "recapture": 0.9, "economy": 0.8, "push": 0.6, "decapitate": 0.5, "red_raid": 0.5, "all_out": 0.5},
	"counter": {"recapture": 1.5, "flank": 1.4, "counter": 1.4, "encircle": 1.35, "push": 1.3, "all_out": 1.2, "red_raid": 1.2, "intercept": 1.2,
		"ambush": 1.1, "fire_support": 1.0, "central": 1.0, "save_gate": 1.0, "guard_income": 0.8, "economy": 0.7, "fortify": 0.6},
	"hunt": {"decapitate": 1.8, "hunt_squad": 1.6, "ambush": 1.5, "snipe": 1.4, "flank": 1.1, "central": 1.0, "save_gate": 0.8, "guard_income": 0.8,
		"push": 0.7, "economy": 0.6, "recapture": 0.6, "fortify": 0.5},
	"decisive": {"central": 1.5, "last_stand": 1.5, "all_out": 1.5, "counter": 1.3, "fallback": 1.2, "decapitate": 1.1, "hunt_squad": 1.1, "screen": 1.0,
		"push": 1.0, "save_gate": 0.9, "fortify": 0.6, "regroup": 0.5, "guard_income": 0.3, "economy": 0.15},
}

var posture: String = "economy" ## 当前战略态势。
var since: float = 0.0 ## 进入当前态势的战斗钟。
var scores: Dictionary = {} ## 最近一轮态势评分（调试视图与测试读取）。
var morale: Dictionary = {} ## 态势 -> 战果士气（成功为正、受挫为负，随时间回归）。
var outcomes: Array[Dictionary] = [] ## 战果流水（定长，调试与测试读取）。
var _last_time: float = 0.0 ## 上次评估的战斗钟（士气衰减用）。
var _assessed: bool = false ## 首轮评估直接取最优态势（开局默认值不是一次真实决策，不受维持期约束）。
var profile: DoctorProfile = null ## 玩家构筑画像；为空时不偏置。

## 只读评分：返回每种态势的分数（含战果士气），不改当前态势。
func assess(snapshot: Dictionary, ledger: DoctorLedger) -> Dictionary:
	var time: float = float(snapshot.get("time", 0.0))
	var cost_ratio: float = clampf(ledger.available_cost() / ledger.cost_cap(), 0.0, 1.0)
	var hp: float = clampf(float(snapshot.get("hp_ratio", 1.0)), 0.0, 1.0)
	var pressure: float = 0.0
	var central: float = 0.0
	var threatened: int = 0
	var recoverable: int = 0
	for raw: Variant in snapshot.get("gates", []) as Array:
		var gate: Dictionary = raw as Dictionary
		if bool(gate["captured"]):
			if int(gate["friendly_near"]) <= 2:
				recoverable += 1
			continue
		var threat: float = DoctorTactics.gate_threat(gate)
		if bool(gate["central"]):
			central = maxf(central, threat)
		else:
			pressure = maxf(pressure, threat)
		if threat > 0.3:
			threatened += 1
	var flags: float = minf(float(int(snapshot.get("flags_live", 0))), 2.0)
	var incursion: float = deep_incursion(snapshot)
	var exposure: float = clampf(1.0 - float(snapshot.get("escort", 0.0)) / 4.0, 0.0, 1.0)
	var isolated: float = minf(float((snapshot.get("isolated_players", []) as Array).size()), 1.0)
	var downed: float = float(int(snapshot.get("downed_players", 0)))
	var losses: float = minf(float(int(snapshot.get("recent_losses", 0))), 4.0)
	var result: Dictionary = {}
	result["economy"] = 0.42 + (0.22 if time < 40.0 else 0.0) * (1.0 - incursion) + 0.12 * (1.0 - flags / 2.0) - cost_ratio * 0.3 - pressure * 0.45 - central * 0.7 - incursion * 0.45 - (1.0 - hp) * 0.6
	result["defense"] = 0.18 + pressure * 0.65 + central * 0.55 + incursion * 0.35 + losses * 0.04 + (0.08 if threatened >= 2 else 0.0)
	result["counter"] = 0.12 + float(recoverable) * 0.1 + cost_ratio * 0.3 + (0.12 if bool(snapshot.get("boss_ready", false)) else 0.0) + incursion * 0.3 - pressure * 0.25 - central * 0.4
	result["hunt"] = 0.05 + isolated * 0.25 + exposure * 0.18 + downed * 0.12 + cost_ratio * 0.08 - (0.3 if time < 30.0 else 0.0) - incursion * 0.2
	result["decisive"] = -0.15 + (1.0 - hp) * 0.9 + central * 0.35 + (0.1 if time > 360.0 else 0.0)
	for key: String in POSTURES:
		result[key] = float(result[key]) + float(morale.get(key, 0.0))
		if profile != null:
			result[key] = float(result[key]) + profile.posture_bias(key)
	return result

## 我方集中深入博士半场的程度（0..1）：人数越多、越过纵深线越明显。
static func deep_incursion(snapshot: Dictionary) -> float:
	var center: Vector2 = snapshot.get("friendly_center", Vector2(INF, INF)) as Vector2
	if not center.is_finite() or center.x <= float(snapshot.get("deep_x", 520.0)):
		return 0.0
	return clampf((float(int(snapshot.get("friendly_count", 0))) - 6.0) / 8.0, 0.0, 1.0)

## 一轮态势决策：衰减士气、评分、按滞回规则切换。返回是否换了态势。
func update(snapshot: Dictionary, ledger: DoctorLedger) -> bool:
	var now: float = float(snapshot.get("time", 0.0))
	var elapsed: float = maxf(0.0, now - _last_time)
	_last_time = now
	for key: Variant in morale.keys():
		var value: float = float(morale[key])
		morale[key] = signf(value) * maxf(0.0, absf(value) - MORALE_DECAY * elapsed)
	scores = assess(snapshot, ledger)
	var best: String = posture
	for key: String in POSTURES:
		if float(scores[key]) > float(scores[best]):
			best = key
	var central: float = 0.0
	var breached: bool = false
	for raw: Variant in snapshot.get("gates", []) as Array:
		var gate: Dictionary = raw as Dictionary
		if bool(gate["central"]) and not bool(gate["captured"]):
			central = DoctorTactics.gate_threat(gate)
			breached = float(gate["progress"]) >= CENTRAL_BREACH
	if breached:
		return _switch("decisive", now)
	if central > CENTRAL_EMERGENCY and posture not in ["defense", "decisive"]:
		best = "decisive" if float(scores["decisive"]) > float(scores["defense"]) else "defense"
		return _switch(best, now)
	if not _assessed:
		_assessed = true
		since = now
		return _switch(best, now)
	if best == posture:
		return false
	if now - since < MIN_DWELL and float(scores[best]) < float(scores[posture]) + URGENT_MARGIN:
		return false
	if float(scores[best]) < float(scores[posture]) + SWITCH_MARGIN:
		return false
	return _switch(best, now)

## 进入新态势并记入战果流水。
func _switch(next: String, now: float) -> bool:
	_assessed = true
	if next == posture:
		return false
	outcomes.append({"time": now, "event": "posture", "from": posture, "to": next})
	_trim()
	posture = next
	since = now
	return true

## 当前态势下某战术的菜单权重，再乘构筑画像权重。
func weight(type: String) -> float:
	var base: float = float((MENUS.get(posture, {}) as Dictionary).get(type, OFF_MENU))
	return base * profile.tactic_weight(type) if profile != null else base

## 战术是否在当前态势菜单内（扩展战术只在菜单内的态势生成）。
func offers(type: String) -> bool:
	return (MENUS.get(posture, {}) as Dictionary).has(type)

## 战果评估：把一次成败记到当前态势的士气上（正为得手，负为受挫），并留流水。
func record(event: String, delta: float, now: float) -> void:
	morale[posture] = clampf(float(morale.get(posture, 0.0)) + delta, -MORALE_LIMIT, MORALE_LIMIT)
	outcomes.append({"time": now, "event": event, "posture": posture, "delta": delta})
	_trim()

## 显示名。
func display_name() -> String:
	return str(NAMES.get(posture, posture))

## 流水定长。
func _trim() -> void:
	while outcomes.size() > 48:
		outcomes.remove_at(0)
