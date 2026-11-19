## ===== 博士纯逻辑账本：名册、费用、预留事务、击溃、回费周期、门伤害与情报的边界用例（不依赖地图） =====
## Run with Godot --headless --path . --script res://_tools/tests/chapter5/test_chapter5_doctor_ledger.gd
extends "res://_tools/tests/support/test_harness.gd"

var roster: Chapter5DoctorRoster = null ## 默认名册。

## 单例就绪后运行。
func _initialize() -> void:
	_run.call_deferred()

## 新账本（同一份名册）。
func fresh() -> DoctorLedger:
	var ledger: DoctorLedger = DoctorLedger.new()
	ledger.setup(roster)
	return ledger

## 第 index 个属于 definition_id 的槽ID。
func slot_of(ledger: DoctorLedger, definition_id: String, index: int = 0) -> String:
	var found: int = 0
	for entry: Dictionary in ledger.slots:
		if str(entry["definition_id"]) == definition_id:
			if found == index:
				return str(entry["slot_id"])
			found += 1
	return ""

## 预留并立即提交一支编队，返回编队ID。
func deploy(ledger: DoctorLedger, slot_id: String, formation_id: int, members: int, guards: int = 0) -> bool:
	var reservation: int = ledger.reserve(slot_id)
	if reservation == 0:
		return false
	var ids: Array = []
	for index: int in range(members):
		ids.append(formation_id * 100 + index)
	return ledger.commit(reservation, formation_id, ids, formation_id * 100, guards)

## 名册：17种23槽、无H、价格曲线、队长槽。
func roster_cases() -> void:
	check(roster.errors.is_empty(), "default roster validates (%s)" % ", ".join(roster.errors))
	check(roster.definitions.size() == 17 and roster.slot_layout().size() == 23, "17 definitions and 23 slots")
	check(roster.slot_layout().filter(func(slot: Dictionary) -> bool: return str(slot["definition_id"]) == "D").size() == 1, "elite hounds occupy a single roster slot")
	var doubles: int = 0
	for entry: Dictionary in roster.definitions:
		check(str(entry["template"]) != "strong_group_heli1_police4", "H stays out of the roster")
		if int(entry["slots"]) == 2:
			doubles += 1
		var members: Array = entry["roster"] as Array
		check(str(members[int(entry["leader_slot"])]) == str(entry["leader_actor"]), str(entry["id"]) + " leader slot binds the named captain")
	check(doubles == 6, "six definitions have two slots")
	var tagged: bool = true
	for entry: Dictionary in roster.definitions:
		tagged = tagged and str(entry.get("position", "")) in Chapter5DoctorRoster.POSITIONS and not str(entry.get("function", "")).is_empty()
	check(tagged, "every definition carries a function and a position tag")
	check(roster.position("Q") == "rear" and roster.position("A") == "rear" and roster.position("eyjafjalla") == "rear", "artillery and air fire support stand in the rear")
	check(roster.position("D") == "face" and roster.position("chen") == "face" and roster.position("flag") == "back" and roster.position("G") == "line", "hounds go for the face, the flag stays back, infantry holds the line")
	check(not roster.has_role("texas", "income"), "only the flag squad answers the economy plan")
	var untagged: Chapter5DoctorRoster = Chapter5DoctorRoster.new()
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Chapter5DoctorRoster.PATH)) as Dictionary
	((raw["definitions"] as Array)[1] as Dictionary).erase("position")
	check(not untagged.load_data(raw), "a definition without a position tag is rejected")
	check(roster.price("texas", 0) == 28 and roster.price("texas", 1) == 52 and roster.price("texas", 2) == 99 and roster.price("texas", 5) == 99, "Texas costs 28/52/99/99")
	check(roster.price("chen", 1) == 48 and roster.price("eyjafjalla", 1) == 54, "Boss second prices follow the table")
	check(roster.price("P", 0) == 8 and roster.price("P", 3) == 14 and roster.price("J", 20) == 99, "ordinary price = min(99, first + n*step)")
	var layout: Array[Dictionary] = roster.slot_layout()
	check(str(layout[0]["definition_id"]) == "flag" and str(layout[1]["definition_id"]) == "flag" and str(layout[2]["definition_id"]) == "P", "same definitions are adjacent in a fixed order")
	var bad: Chapter5DoctorRoster = Chapter5DoctorRoster.new()
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Chapter5DoctorRoster.PATH)) as Dictionary
	(data["definitions"] as Array).append({"id": "H", "template": "strong_group_heli1_police4", "quota": 3, "first": 20, "step": 5, "cooldown": 30.0, "slots": 1, "leader_slot": 0, "leader_actor": "helicopter"})
	check(not bad.load_data(data), "a roster with H and 27 slots is rejected")

## 费用：初值0、每秒1、上限99、溢出丢弃；不同步长累计一致。
func economy_cases() -> void:
	var coarse: DoctorLedger = fresh()
	var fine: DoctorLedger = fresh()
	check(is_equal_approx(coarse.cost, 0.0) and coarse.available_quota() == 20, "start with 0 cost and 20 quota")
	coarse.advance(7.0)
	for index: int in range(700):
		fine.advance(0.01)
	check(absf(coarse.cost - 7.0) < 0.001 and absf(fine.cost - coarse.cost) < 0.01, "different deltas accumulate the same cost")
	coarse.advance(500.0)
	check(is_equal_approx(coarse.cost, 99.0), "cost caps at 99 and discards overflow")
	coarse.advance(0.0)
	check(is_equal_approx(coarse.cost, 99.0) and is_equal_approx(coarse.time, 507.0), "zero delta (pause) changes nothing")

## 预留：费用/额度/冷却/占用拒绝不扣费不涨价；同帧多请求不能重复使用资源。
func reservation_cases() -> void:
	var ledger: DoctorLedger = fresh()
	var chen: String = slot_of(ledger, "chen")
	check(ledger.reserve_block(chen) == "cost" and ledger.reserve(chen) == 0, "insufficient cost refuses a Boss")
	check(is_equal_approx(ledger.cost, 0.0) and ledger.price_of(chen) == 30, "refusal neither spends nor raises price")
	ledger.advance(99.0)
	var hoshiguma: String = slot_of(ledger, "hoshiguma")
	var first: int = ledger.reserve(chen)
	check(first > 0 and ledger.reserve(chen) == 0, "a reserved slot cannot be reserved twice")
	var second: int = ledger.reserve(hoshiguma)
	check(second > 0 and ledger.available_quota() == 6 and is_equal_approx(ledger.available_cost(), 99.0 - 30.0 - 32.0), "two Bosses reserve 14 quota and both prices")
	var texas: String = slot_of(ledger, "texas")
	check(ledger.reserve_block(texas) in ["quota", "cost"] and ledger.reserve(texas) == 0, "a third Boss (21 quota) is refused")
	check(ledger.cancel(first) and not ledger.cancel(first), "cancel is idempotent")
	check(ledger.available_quota() == 13 and str(ledger.slot(chen)["state"]) == DoctorLedger.READY and ledger.price_of(chen) == 30, "cancel frees quota without raising price or cooldown")
	ledger.cancel(second)
	var quotas: Dictionary = {"P": 1, "Q": 2, "G": 3, "J": 4}
	for definition_id: String in quotas:
		check(ledger.quota_of(slot_of(ledger, definition_id)) == int(quotas[definition_id]), "%s occupies %d quota" % [definition_id, int(quotas[definition_id])])
	var r1: String = slot_of(ledger, "R", 0)
	var r2: String = slot_of(ledger, "R", 1)
	check(deploy(ledger, r1, 11, 5) and deploy(ledger, r2, 12, 5), "both R slots deploy at once")
	check(ledger.price_of(r1) == 15 and ledger.price_of(r2) == 15, "each slot raises its own next price after landing")
	check(str(ledger.slot(r1)["state"]) == DoctorLedger.ACTIVE and ledger.reserve_block(r1) == "busy", "a live slot is locked")
	var reservation: int = ledger.reserve(slot_of(ledger, "P"))
	check(ledger.commit(reservation, 13, [1, 2, 3, 4], 1) and not ledger.commit(reservation, 13, [1, 2, 3, 4], 1), "commit is idempotent")
	var before: float = ledger.cost
	check(ledger.reserve_block(slot_of(ledger, "P", 1)) == "" and ledger.cost == before, "checking a reservation spends nothing")

## 击溃：队长死且存活不超过 floor(初始/3)；Boss 只数护卫；一次释放额度并起冷却。
func routing_cases() -> void:
	var ledger: DoctorLedger = fresh()
	ledger.advance(79.0)
	var g: String = slot_of(ledger, "G")
	check(deploy(ledger, g, 21, 11), "G lands")
	var used: int = ledger.quota_used
	check(not ledger.update_formation(21, false, 6), "captain dead with six alive keeps fighting")
	check(ledger.quota_used == used and str(ledger.slot(g)["state"]) == DoctorLedger.ACTIVE, "remnant squad still occupies quota without cooldown")
	check(not ledger.update_formation(21, false, 4), "four of eleven is above floor(11/3)")
	check(ledger.update_formation(21, false, 3), "three of eleven routes")
	check(ledger.quota_used == used - 3 and str(ledger.slot(g)["state"]) == DoctorLedger.COOLDOWN and is_equal_approx(float(ledger.slot(g)["cooldown_left"]), 35.0), "route frees quota once and starts cooldown")
	check(not ledger.update_formation(21, false, 0) and ledger.quota_used == used - 3, "repeated death reports never double release")
	check(not ledger.update_formation(21, true, 11), "a routed formation never rebinds")
	var price: int = ledger.price_of(g)
	ledger.advance(35.0)
	check(str(ledger.slot(g)["state"]) == DoctorLedger.READY and ledger.price_of(g) == price, "cooldown ends ready at the raised price")
	var flag: String = slot_of(ledger, "flag")
	check(deploy(ledger, flag, 22, 3), "flag squad lands")
	check(not ledger.update_formation(22, true, 1), "a living captain never routes")
	check(ledger.update_formation(22, false, 1), "flag squad routes when the captain dies with one left")
	var chen: String = slot_of(ledger, "chen")
	ledger.cost = 99.0
	check(deploy(ledger, chen, 23, 19, 18), "Chen group lands")
	check(not ledger.update_formation(23, false, 7, 7), "Boss dead with seven guards keeps fighting")
	check(not ledger.update_formation(23, true, 2, 1), "living Boss never routes")
	check(ledger.update_formation(23, false, 6, 6), "six of eighteen guards routes (floor(18/3))")
	ledger.cost = 99.0
	var p: String = slot_of(ledger, "P")
	check(deploy(ledger, p, 24, 4), "P lands")
	var quota: int = ledger.quota_used
	check(ledger.depart(24) and not ledger.depart(24), "departure is idempotent")
	check(ledger.quota_used == quota - 1 and str(ledger.slot(p)["state"]) == DoctorLedger.READY and ledger.losses.size() == 3, "departure frees quota without cooldown or a loss record")
	check(ledger.loss_penalty(str(ledger.losses[0]["region"]), "nothing") >= 0.0, "loss penalty is finite")

## 执旗手：3秒后首技能，10秒内每1.25秒1费共8次，15秒冷却；被控冻结；阵亡作废；大delta不漏不补。
func flag_cases() -> void:
	var ledger: DoctorLedger = fresh()
	ledger.cost = 20.0
	check(deploy(ledger, slot_of(ledger, "flag"), 31, 3), "flag lands")
	ledger.cost = 0.0
	ledger.advance(3.0)
	check(ledger.income_log.is_empty(), "no income before the first cast")
	ledger.advance(1.25)
	check(_flag_income(ledger) == 1, "first tick at 1.25s into the skill")
	ledger.advance(8.75)
	check(_flag_income(ledger) == 8 and str(ledger.flag_cycle(31)["phase"]) == "cooldown", "eight ticks then cooldown")
	ledger.advance(14.9)
	check(_flag_income(ledger) == 8, "no income during cooldown")
	ledger.advance(0.1 + 1.25)
	check(_flag_income(ledger) == 9, "cycle repeats after the fifteen-second cooldown")
	ledger.advance(1.25, [31])
	check(_flag_income(ledger) == 9, "a stunned flag bearer pauses the skill clock")
	var bulk: DoctorLedger = fresh()
	var steps: DoctorLedger = fresh()
	for target: DoctorLedger in [bulk, steps]:
		target.cost = 20.0
		deploy(target, slot_of(target, "flag"), 32, 3)
		target.cost = 0.0
	bulk.advance(53.0)
	for index: int in range(5300):
		steps.advance(0.01)
	check(_flag_income(bulk) == 16 and _flag_income(steps) == 16, "large and small deltas both pay two full cycles (%d/%d)" % [_flag_income(bulk), _flag_income(steps)])
	var dead: DoctorLedger = fresh()
	dead.cost = 20.0
	deploy(dead, slot_of(dead, "flag"), 33, 3)
	dead.advance(5.0)
	var paid: int = _flag_income(dead)
	dead.update_formation(33, false, 2)
	dead.advance(30.0)
	check(_flag_income(dead) == paid, "a dead flag bearer stops income without back pay")
	var capped: DoctorLedger = fresh()
	capped.cost = 20.0
	deploy(capped, slot_of(capped, "flag"), 34, 3)
	capped.cost = 99.0
	capped.advance(5.0)
	check(is_equal_approx(capped.cost, 99.0), "flag overflow at the cap is discarded, not banked")

## 本账本执旗手入账次数。
func _flag_income(ledger: DoctorLedger) -> int:
	var count: int = 0
	for entry: Dictionary in ledger.income_log:
		if str(entry["source"]) == "flag":
			count += 1
	return count

## 门伤害、情报、夺回回费、德克萨斯与百夫长请求。
func gate_cases() -> void:
	var ledger: DoctorLedger = fresh()
	var result: Dictionary = ledger.gate_captured("Blue0")
	check(bool(result["first"]) and int(result["damage"]) == 10 and ledger.hp == 90 and ledger.intel_level() == 1, "a small gate takes 10% and unlocks intel 1")
	check(not bool(ledger.gate_captured("Blue0")["first"]) and ledger.hp == 90, "recapturing the same gate deals no more damage")
	check(int(ledger.gate_captured("Blue6")["damage"]) == 40 and ledger.hp == 50, "the central gate takes 40%")
	for gate: String in ["Blue1", "Blue2", "Blue3", "Blue4", "Blue5"]:
		ledger.gate_captured(gate)
	check(ledger.hp == 0 and ledger.intel_level() == 4 and ledger.distinct_captures() == 7, "seven distinct gates reach exactly zero")
	var refund: DoctorLedger = fresh()
	refund.cost = 0.0
	check(is_equal_approx(refund.gate_recaptured("Blue2"), 8.0), "small gate recapture refunds 8")
	refund.advance(29.9)
	var before: float = refund.cost
	check(is_equal_approx(refund.gate_recaptured("Blue2"), 0.0) and is_equal_approx(refund.cost, before), "no refund inside thirty seconds")
	refund.advance(0.1)
	check(is_equal_approx(refund.gate_recaptured("Blue2"), 8.0), "refund again at thirty seconds")
	check(is_equal_approx(refund.gate_recaptured("Blue6"), 15.0), "central recapture refunds 15 on its own cooldown")
	var texas: DoctorLedger = fresh()
	texas.cost = 99.0
	check(deploy(texas, slot_of(texas, "texas"), 41, 21, 20), "Texas group lands")
	texas.cost = 10.0
	check(is_equal_approx(texas.texas_skill(41, "a:1"), 12.0) and is_equal_approx(texas.texas_skill(41, "a:1"), 0.0), "one cast refunds 12 exactly once")
	check(is_equal_approx(texas.texas_skill(99, "b:1"), 0.0), "a non-doctor Texas never refunds")
	texas.cost = 99.0
	deploy(texas, slot_of(texas, "P"), 42, 4)
	check(is_equal_approx(texas.texas_skill(42, "c:1"), 0.0), "other formations cannot use the Texas refund")
	check(texas.request_centurion("two_gates") and not texas.request_centurion("wave3") and texas.centurion_reason == "two_gates", "Centurion is requested once with the first reason")

## 战术：同种子同输入选择可复现；配兵只取同种最低价可用槽。
func tactics_cases() -> void:
	var ledger: DoctorLedger = fresh()
	ledger.cost = 60.0
	var tactics: DoctorTactics = DoctorTactics.new()
	var snapshot: Dictionary = {"time": 10.0, "gates": [{"id": "Blue2", "captured": false, "central": false, "point": Vector2(600, 480), "progress": 0.6, "friendly_near": 5, "doctor_near": 0}],
		"friendly_center": Vector2(400, 400), "friendly_count": 9, "front": Vector2(500, 420), "rear": Vector2(1000, 400), "flags_live": 0}
	var picks: Array[String] = []
	for attempt: int in range(2):
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = 77
		var plans: Array[Dictionary] = tactics.evaluate(snapshot, ledger)
		picks.append(str(tactics.choose(plans, {}, 10.0, rng)["type"]))
	check(picks[0] == picks[1], "same seed and snapshot pick the same plan")
	var plans: Array[Dictionary] = tactics.evaluate(snapshot, ledger)
	check(str(plans[0]["type"]) == "save_gate", "a gate under pressure outranks economy (%s)" % str(plans[0]["type"]))
	deploy(ledger, slot_of(ledger, "R", 0), 51, 5)
	ledger.update_formation(51, false, 0)
	ledger.advance(25.0)
	var slots: Array[String] = tactics.pick_slots({"type": "push", "roles": ["melee"], "count": 1}, ledger)
	check(not slots.has(slot_of(ledger, "R", 0)), "the pricier duplicate R slot is skipped for the cheaper one")
	var central: Array[Dictionary] = tactics.evaluate({"gates": [{"id": "Blue6", "captured": false, "central": true, "point": Vector2(1000, 408), "progress": 0.5, "friendly_near": 8, "doctor_near": 0}]}, ledger)
	check(str(central[0]["type"]) == "central" and bool(central[0]["emergency"]), "central gate defence is the emergency priority")

## 战略态势：五种态势各由对应局势选出；维持期与紧急切换；态势菜单生成扩展战术并加权；战果士气影响评分并回归。
func strategy_cases() -> void:
	var ledger: DoctorLedger = fresh()
	var tactics: DoctorTactics = DoctorTactics.new()
	var quiet_gate: Dictionary = {"id": "Blue2", "captured": false, "central": false, "point": Vector2(600, 480), "progress": 0.0, "friendly_near": 0, "doctor_near": 0, "hostile_near": 0}
	var central_gate: Dictionary = {"id": "Blue6", "captured": false, "central": true, "point": Vector2(1000, 408), "progress": 0.0, "friendly_near": 0, "doctor_near": 0, "hostile_near": 0}
	var base: Dictionary = {"time": 5.0, "gates": [quiet_gate, central_gate], "friendly_center": Vector2(200, 400), "friendly_count": 3, "front": Vector2(300, 420),
		"rear": Vector2(1000, 400), "flags_live": 0, "squad_center": Vector2(200, 400), "escort": 4.0, "downed_players": 0, "hp_ratio": 1.0}
	ledger.cost = 10.0
	var opening: DoctorStrategy = DoctorStrategy.new()
	opening.update(base, ledger)
	check(opening.posture == "economy", "a quiet opening with little cost is economy (%s)" % opening.posture)
	var plain: Array[Dictionary] = tactics.evaluate(base, ledger)
	check(not plain.any(func(plan: Dictionary) -> bool: return str(plan["type"]) in ["fortify", "screen", "hunt_squad", "last_stand"]), "without a posture no extended tactic is generated")
	var pressed: Dictionary = base.duplicate(true)
	(pressed["gates"] as Array)[0] = {"id": "Blue2", "captured": false, "central": false, "point": Vector2(600, 480), "progress": 0.6, "friendly_near": 4, "doctor_near": 0, "hostile_near": 0}
	var defense: DoctorStrategy = DoctorStrategy.new()
	defense.update(pressed, ledger)
	check(defense.posture == "defense", "a side gate under pressure selects defense (%s)" % defense.posture)
	var defended: Array[Dictionary] = tactics.evaluate(pressed, ledger, Callable(), defense)
	check(str(defended[0]["type"]) == "save_gate" and defended.any(func(plan: Dictionary) -> bool: return str(plan["type"]) == "screen"), "defense rescues the gate first and offers a screen (%s)" % str(defended[0]["type"]))
	var lost: Dictionary = base.duplicate(true)
	lost["time"] = 80.0
	(lost["gates"] as Array)[0] = {"id": "Blue2", "captured": true, "central": false, "point": Vector2(600, 480), "progress": 1.0, "friendly_near": 0, "doctor_near": 0, "hostile_near": 0}
	lost["flags_live"] = 2
	ledger.cost = 99.0
	var counter: DoctorStrategy = DoctorStrategy.new()
	counter.update(lost, ledger)
	check(counter.posture == "counter", "a full chest and an empty lost gate select counter-attack (%s)" % counter.posture)
	var countered: Array[Dictionary] = tactics.evaluate(lost, ledger, Callable(), counter)
	check(str(countered[0]["type"]) in ["recapture", "push", "counter", "all_out", "flank"] and countered.any(func(plan: Dictionary) -> bool: return str(plan["type"]) == "flank"), "counter-attack prefers offensive tactics including a flank (%s)" % str(countered[0]["type"]))
	var exposed: Dictionary = base.duplicate(true)
	exposed["time"] = 90.0
	exposed["flags_live"] = 2
	exposed["escort"] = 0.0
	exposed["isolated_players"] = [Vector2(400, 300)]
	exposed["downed_players"] = 1
	ledger.cost = 40.0
	var hunt: DoctorStrategy = DoctorStrategy.new()
	hunt.update(exposed, ledger)
	check(hunt.posture == "hunt", "an exposed squad with a member down selects hunting (%s)" % hunt.posture)
	var hunted: Array[Dictionary] = tactics.evaluate(exposed, ledger, Callable(), hunt)
	var squad_hunt: Array = hunted.filter(func(plan: Dictionary) -> bool: return str(plan["type"]) == "hunt_squad")
	check(str(hunted[0]["type"]) in ["decapitate", "hunt_squad", "ambush", "snipe"] and squad_hunt.size() == 1 and int(squad_hunt[0]["directions"]) == 2 and str(squad_hunt[0]["order"]) == "hunt", "hunting goes past minions at the squad from two directions (%s)" % str(hunted[0]["type"]))
	var dying: Dictionary = base.duplicate(true)
	dying["time"] = 200.0
	dying["flags_live"] = 2
	dying["hp_ratio"] = 0.3
	ledger.cost = 50.0
	var decisive: DoctorStrategy = DoctorStrategy.new()
	decisive.update(dying, ledger)
	check(decisive.posture == "decisive", "low doctor health selects the decisive stand (%s)" % decisive.posture)
	var final_plans: Array[Dictionary] = tactics.evaluate(dying, ledger, Callable(), decisive)
	check(final_plans.any(func(plan: Dictionary) -> bool: return str(plan["type"]) == "last_stand" and str(plan["gate"]) == "Blue6") and decisive.weight("economy") < 0.2, "the decisive stand guards the core and gives up economy")
	var steady: DoctorStrategy = DoctorStrategy.new()
	steady.update(base, ledger)
	var drift: Dictionary = base.duplicate(true)
	drift["time"] = 7.0
	(drift["gates"] as Array)[0] = {"id": "Blue2", "captured": false, "central": false, "point": Vector2(600, 480), "progress": 0.25, "friendly_near": 2, "doctor_near": 0, "hostile_near": 0}
	var before: String = steady.posture
	steady.update(drift, ledger)
	check(steady.posture == before, "inside the dwell window a mild shift keeps the posture (%s)" % steady.posture)
	var raid: Dictionary = drift.duplicate(true)
	(raid["gates"] as Array)[1] = {"id": "Blue6", "captured": false, "central": true, "point": Vector2(1000, 408), "progress": 0.5, "friendly_near": 6, "doctor_near": 0, "hostile_near": 0}
	steady.update(raid, ledger)
	check(steady.posture in ["defense", "decisive"], "a central emergency switches at once (%s)" % steady.posture)
	var breach: Dictionary = raid.duplicate(true)
	((breach["gates"] as Array)[1] as Dictionary)["progress"] = 0.65
	steady.posture = "defense"
	steady.update(breach, ledger)
	check(steady.posture == "decisive", "a central gate about to fall forces the decisive stand even from defense inside the dwell window (%s)" % steady.posture)
	breach["time"] = 40.0
	steady.update(breach, ledger)
	check(steady.posture == "decisive", "the decisive stand holds while the central gate stays near capture (%s)" % steady.posture)
	var morale: DoctorStrategy = DoctorStrategy.new()
	morale.update(base, ledger)
	var calm: float = float(morale.assess(base, ledger)[morale.posture])
	morale.record("formation_lost", -0.2, 5.0)
	check(float(morale.assess(base, ledger)[morale.posture]) < calm - 0.15 and morale.outcomes.back()["event"] == "formation_lost", "setbacks lower the current posture's score")
	var later: Dictionary = base.duplicate(true)
	later["time"] = 25.0
	morale.update(later, ledger)
	check(absf(float(morale.morale[morale.posture])) < 0.2, "outcome morale fades back over time")

## 撤回按实际支付价返一半，走歼灭冷却与损失；上限、重复调用与技能尾回调不能重复入账。
func withdrawal_cases() -> void:
	var ledger: DoctorLedger = fresh()
	ledger.cost = 99.0
	var slot_id: String = slot_of(ledger, "P")
	check(deploy(ledger, slot_id, 700, 4), "withdrawal fixture deploys")
	var paid: int = int(ledger.formations[700]["price"])
	ledger.cost = 10.0
	check(is_equal_approx(ledger.withdraw(700), float(paid) / 2.0) and is_equal_approx(ledger.cost, 10.0 + float(paid) / 2.0), "withdrawal refunds half paid cost rather than next price")
	check(ledger.quota_used == 0 and ledger.live_formations().is_empty() and str(ledger.slot(slot_id)["state"]) == DoctorLedger.COOLDOWN, "withdrawal counts as annihilation and frees quota with cooldown")
	check(ledger.losses.size() == 1 and bool(ledger.formations[700]["withdrawn"]), "withdrawal records one combat loss")
	check(is_zero_approx(ledger.withdraw(700)) and not ledger.update_formation(700, false, 0) and ledger.losses.size() == 1, "repeat withdrawal and delayed death cannot refund or route again")
	ledger.advance(100.0)
	check(deploy(ledger, slot_id, 701, 4), "withdrawn slot redeploys after cooldown")
	ledger.cost = 98.0
	check(is_equal_approx(ledger.withdraw(701), 1.0) and is_equal_approx(ledger.cost, 99.0), "withdrawal obeys cost cap")
	var texas: String = slot_of(ledger, "texas")
	check(deploy(ledger, texas, 702, 7, 6), "Texas withdrawal fixture deploys")
	ledger.withdraw(702)
	check(is_zero_approx(ledger.texas_skill(702, "late_cast")), "withdrawn Texas cannot pay a delayed skill refund")
	var flag: String = slot_of(ledger, "flag")
	check(deploy(ledger, flag, 703, 1), "flag withdrawal fixture deploys")
	ledger.withdraw(703)
	check(ledger.flag_cycle(703).is_empty(), "withdrawal cancels flag income cycle")

## D08：队长死亡刚好跨过回费临界帧时不给这一费；残队仍占槽与额度（不提前松槽）。
## 审计现场：把回费推进到 1.245/1.25 秒，旗手死亡，再推进一个物理步。
func flag_death_frame_cases() -> void:
	var ledger: DoctorLedger = fresh()
	ledger.cost = 20.0
	check(deploy(ledger, slot_of(ledger, "flag"), 81, 3), "the flag squad lands for the critical-frame case")
	ledger.cost = 0.0
	ledger.advance(3.0 + 1.245)
	check(_flag_income(ledger) == 0, "1.245s into the skill still pays nothing")
	var used: int = ledger.quota_used
	check(not ledger.update_formation(81, false, 2), "a dead bearer with two escorts is a remnant, not a route")
	ledger.advance(1.0 / 60.0)
	check(_flag_income(ledger) == 0, "the tick that crosses 1.25s is not paid once the death is registered first")
	check(ledger.quota_used == used and str(ledger.slot(slot_of(ledger, "flag"))["state"]) == DoctorLedger.ACTIVE, "the remnant squad still occupies its slot and quota")
	ledger.advance(30.0)
	check(_flag_income(ledger) == 0, "a dead bearer never resumes income")

## 依次运行并汇报。
func _run() -> void:
	roster = Chapter5DoctorRoster.load_default()
	roster_cases()
	economy_cases()
	reservation_cases()
	routing_cases()
	withdrawal_cases()
	flag_cases()
	flag_death_frame_cases()
	gate_cases()
	tactics_cases()
	strategy_cases()
	print("CHAPTER5_DOCTOR_LEDGER_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
