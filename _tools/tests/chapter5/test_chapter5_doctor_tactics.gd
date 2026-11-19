## ===== 博士战术情境：真实博士房构造可复现初态，核对选中计划、实际落点与距离规则 =====
## Run with Godot --headless --path . --script res://_tools/tests/chapter5/test_chapter5_doctor_tactics.gd
## 每个情境暂停固定波、清空我方支援并关闭自主决策，只手动执行一次决策；不以函数被调用代替行为。
extends "res://_tools/tests/support/test_harness.gd"

const BOSS: String = "res://scene/chapter5/chapter5_boss.tscn"
var gs: Node = null ## GameState。
var room: Node2D = null ## 博士房。
var battle: Node = null ## 博士战场。
var doctor: Node = null ## 博士指挥（动态访问）。
var squad: Array = [] ## 三名队员。

## 单例就绪后运行。
func _initialize() -> void:
	_run.call_deferred()

## 博士账本。
func ledger() -> DoctorLedger:
	return doctor.get("ledger") as DoctorLedger

## 进入真实博士房并清成可控初态。
func enter() -> void:
	gs.call("reset_run")
	gs.set("floor5_route_state", {})
	(gs.get("campaign_dialogue_seen") as Dictionary)["chapter5_doctor_intro"] = true ## 开战剧情由路线测试覆盖。
	check(change_scene_to_file(BOSS) == OK, "load the Boss arena")
	await scene_changed
	room = current_scene as Node2D
	for index: int in range(12):
		await process_frame
	var manager: Node = room.get_node("MainlineSquad")
	manager.set("cinematic", false)
	squad = manager.get("members") as Array
	for member: Node in squad:
		member.set("dev_invincible", true)
		member.set_physics_process(false)
	var ui: Node = room.get_node_or_null("UI")
	if ui != null:
		ui.set("level_intro_playing", false)
	room.process_mode = Node.PROCESS_MODE_INHERIT
	for index: int in range(6):
		await process_frame
	battle = room.get_node("WaveSpawner")
	battle.set("opening_hostile_delay", 0.0) ## 开场等待由 test_chapter5_battle 专项覆盖。
	battle.set("opening_support_delay", 0.0)
	if int(battle.get("_current_wave_index")) < 0:
		battle.call("_start_next_wave")
	doctor = battle.get("doctor") as Node
	doctor.set("autonomous", false)
	battle.call("_debug_clear_current_hostiles")
	battle.set("_gap_left", 100000.0)
	for unit: Node in (battle.get("units") as Array).duplicate():
		if is_instance_valid(unit):
			(battle.get("units") as Array).erase(unit)
			unit.queue_free()
	for door: Node in battle.get("doors") as Array:
		door.set("support_left", 100000.0)
	await process_frame
	await process_frame

## 把三名队员放到指定位置（不动的身体）。
func place_squad(points: Array) -> void:
	for index: int in range(squad.size()):
		(squad[index] as Node2D).global_position = points[mini(index, points.size() - 1)] as Vector2

## 门节点。
func door(gate_id: String) -> Node2D:
	for entry: Node in battle.get("doors") as Array:
		if str(entry.get("gate_id")) == gate_id:
			return entry as Node2D
	return null

## 执行一次决策，返回本次新开的事务。
func decide() -> Array:
	var before: int = (doctor.get("jobs") as Array).size()
	doctor.call("_decide")
	var jobs: Array = doctor.get("jobs") as Array
	return jobs.slice(before)

## 当前计划类型。
func plan_type() -> String:
	return str((doctor.get("plan") as Dictionary).get("type", ""))

## 撤销所有未落地事务（释放预留）。
func reset_jobs() -> void:
	for job: Dictionary in (doctor.get("jobs") as Array).duplicate():
		doctor.call("_cancel_job", job, "test")
	(doctor.get("jobs") as Array).clear()
	doctor.set("plan", {})

## 开局低威胁低费：先补执旗手经济，落在远离我方的后方。
func opening_case() -> void:
	await enter()
	place_squad([Vector2(168, 408), Vector2(180, 420), Vector2(160, 396)])
	check(ledger().cost < 1.0, "the doctor starts with no cost (%.2f after the first frames)" % ledger().cost)
	ledger().cost = 20.0 ## 开局0费，攒到执旗手价格后再决策。
	var jobs: Array = decide()
	check(plan_type() == "economy", "opening chooses economy (%s)" % plan_type())
	check(jobs.size() == 1 and str(jobs[0]["definition_id"]) == "flag", "the first deployment is a flag squad")
	if jobs.size() == 1:
		var point: Vector2 = jobs[0]["point"] as Vector2
		check(point.x > 640.0 and point.distance_to((squad[0] as Node2D).global_position) > 300.0, "flag lands in the rear, away from the squad (%s)" % str(point))
	reset_jobs()

## 门将失守时救门；固定敌军已经守住时愿意攒钱；中央门告急优先。
func gate_cases() -> void:
	await enter()
	var blue2: Node2D = door("Blue2")
	place_squad([blue2.global_position + Vector2(-30, -40), blue2.global_position + Vector2(-10, -50), blue2.global_position + Vector2(10, -45)])
	blue2.set("support_progress", 6.0)
	ledger().cost = 60.0
	var jobs: Array = decide()
	check(plan_type() == "save_gate" and str((doctor.get("plan") as Dictionary).get("gate", "")) == "Blue2", "a gate about to fall triggers a rescue (%s)" % plan_type())
	check(not jobs.is_empty() and (jobs[0]["point"] as Vector2).distance_to(blue2.global_position) <= 170.0, "the rescue lands next to the threatened gate")
	reset_jobs()
	var guard: Node = battle.call("doctor_spawn", "strong_phalanx_mixed8", Array(["police_melee", "police_melee", "police_melee", "police_melee", "police_ranged", "police_ranged", "police_ranged", "police_ranged"]), blue2.global_position + Vector2(40, -60), 5) as Node
	guard.set_meta(&"chapter5_source", "wave")
	blue2.set("support_progress", 3.0)
	await process_frame
	decide()
	check(plan_type() != "save_gate", "a gate already held by nearby troops is not reinforced (%s)" % plan_type())
	reset_jobs()
	(battle.get("units") as Array).erase(guard)
	guard.queue_free()
	var blue6: Node2D = door("Blue6")
	place_squad([blue6.global_position + Vector2(-60, 0), blue6.global_position + Vector2(-60, 20), blue6.global_position + Vector2(-60, -20)])
	blue6.set("support_progress", 20.0)
	ledger().cost = 99.0
	await process_frame
	jobs = decide()
	check(plan_type() == "central" and bool((doctor.get("plan") as Dictionary).get("emergency", false)), "central gate pressure is the emergency plan (%s)" % plan_type())
	check(not jobs.is_empty(), "the central defence actually deploys")
	reset_jobs()
	await process_frame
	var tactics: DoctorTactics = doctor.get("tactics") as DoctorTactics
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1
	var picks: Dictionary = {}
	for index: int in range(100):
		var restricted: Array[Dictionary] = tactics.restrict_roles(tactics.evaluate(doctor.call("_snapshot") as Dictionary, ledger(), Callable(doctor.get("placement"), "region_of")), ["boss"])
		var picked: Dictionary = tactics.choose(restricted, {}, 0.0, rng)
		picks[str(picked.get("type", ""))] = int(picks.get(str(picked.get("type", "")), 0)) + 1
	check(int(picks.get("central", 0)) == 100, "with Boss roles removed the central rescue still wins every time (%s)" % str(picks))
	var restricted_once: Array[Dictionary] = tactics.restrict_roles(tactics.evaluate(doctor.call("_snapshot") as Dictionary, ledger()), ["boss"])
	var boss_left: bool = false
	for plan: Dictionary in restricted_once:
		boss_left = boss_left or (plan["roles"] as Array).has("boss")
	check(not boss_left, "restricted plans never ask for Boss roles")
	var shuffled: Array[Dictionary] = [{"type": "broken", "score": -1.0, "gate": ""}, {"type": "push", "score": 0.3, "gate": ""}, {"type": "save_gate", "score": 0.9, "gate": "Blue2"}]
	check(str(tactics.choose(shuffled, {}, 0.0, rng).get("type", "")) == "save_gate", "choose ranks by real score and ignores unusable plans regardless of input order")

## 斩首是低优先的机会战术：未建经济不抢先，经济就绪后才选，出兵后冷却；猎犬贴脸落在落单队员身边。集中深入触发两个方向的包围。
func strike_cases() -> void:
	await enter()
	place_squad([Vector2(840, 360), Vector2(170, 400), Vector2(840, 120)])
	ledger().cost = 25.0
	var tactics: DoctorTactics = doctor.get("tactics") as DoctorTactics
	var snapshot: Dictionary = doctor.call("_snapshot") as Dictionary
	check((snapshot["isolated_players"] as Array).size() == 1, "only one isolated member is considered per round (%d)" % (snapshot["isolated_players"] as Array).size())
	var opening: Array[Dictionary] = tactics.evaluate(snapshot, ledger())
	check(str(opening[0]["type"]) != "decapitate", "without income the doctor does not open with a decapitation (%s)" % str(opening[0]["type"]))
	snapshot["flags_live"] = 2
	snapshot["time"] = 60.0
	var settled: Array[Dictionary] = tactics.evaluate(snapshot, ledger())
	check(str(settled[0]["type"]) == "decapitate", "with income running an isolated member draws a decapitation (%s)" % str(settled[0]["type"]))
	var landing: Vector2 = doctor.call("_landing_for", "D#1", {"type": "decapitate", "target": Vector2(840, 360)}, Vector2.ZERO, Array([], TYPE_VECTOR2, &"", null)) as Vector2
	var distance: float = landing.distance_to(Vector2(840, 360))
	check(landing.is_finite() and distance <= band("FACE_BAND").y + 8.0, "decapitating hounds land in the isolated member's face (%.0f px)" % distance)
	doctor.set("_last_decapitate", ledger().time)
	check(((doctor.call("_snapshot") as Dictionary)["isolated_players"] as Array).is_empty(), "after a decapitation the doctor stops hunting isolated members for a while")
	doctor.set("_last_decapitate", -INF)
	var jobs: Array = []
	reset_jobs()
	place_squad([Vector2(840, 330), Vector2(852, 340), Vector2(830, 320)])
	for index: int in range(3):
		battle.call("_spawn_unit", "c5_support_assault", "support", Vector2(820 + index * 16, 350), "", "", Array(["support_soldier", "support_soldier", "support_reunion_mortar"]), 9 + index)
	await process_frame
	await process_frame
	ledger().cost = 25.0
	jobs = decide()
	check(plan_type() == "encircle", "a concentrated deep push triggers encirclement (%s)" % plan_type())
	if plan_type() == "encircle":
		check(jobs.size() == 2, "encirclement lands from two places or not at all (%d) %s" % [jobs.size(), str((doctor.get("decision_log") as Array).slice(-4))])
		if jobs.size() == 2:
			var target: Vector2 = (doctor.get("plan") as Dictionary)["target"] as Vector2
			var a: Vector2 = target.direction_to(jobs[0]["point"] as Vector2)
			var b: Vector2 = target.direction_to(jobs[1]["point"] as Vector2)
			check(rad_to_deg(a.angle_to(b)) > 60.0 or rad_to_deg(a.angle_to(b)) < -60.0, "encirclement approaches from two directions (%.0f°)" % rad_to_deg(a.angle_to(b)))
	reset_jobs()

## 红门无人防守：外围奇袭落在保护区外；额度满调动现有编队；受挫惩罚降低原打法得分；计划不抖动。
func misc_cases() -> void:
	await enter()
	place_squad([Vector2(640, 400), Vector2(650, 410), Vector2(630, 390)])
	var placement: Variant = doctor.get("placement")
	var zone: Dictionary = (placement.get("red_zones") as Array)[0] as Dictionary
	var raid: Vector2 = doctor.call("_landing_for", "P#1", {"type": "red_raid", "target": (zone["point"] as Vector2) + Vector2(float(zone["radius"]) + 24.0, 0.0)}, Vector2.ZERO, Array([], TYPE_VECTOR2, &"", null)) as Vector2
	check(raid.is_finite() and not bool(placement.call("in_red_zone", raid)), "a red-gate raid lands outside the protection zone")
	var snapshot: Dictionary = doctor.call("_snapshot") as Dictionary
	var raids: int = 0
	for plan: Dictionary in (doctor.get("tactics") as DoctorTactics).evaluate(snapshot, ledger()):
		if str(plan["type"]) == "red_raid":
			raids += 1
	check(raids >= 1, "unguarded red gates become raid candidates")
	ledger().cost = 99.0
	var jobs: Array = decide()
	var until: float = float(battle.get("battle_time")) + 6.0
	while float(battle.get("battle_time")) < until and not (doctor.get("jobs") as Array).is_empty():
		await process_frame
	var landed: Node = null
	for unit: Node in battle.get("units") as Array:
		if is_instance_valid(unit) and unit.has_meta(&"doctor_formation"):
			landed = unit
	check(landed != null, "a decision lands a real formation")
	var used: int = ledger().quota_used
	ledger().quota_used = ledger().quota_cap()
	## 受压门取离已落地编队最远的小蓝门：贴脸编制可能就落在附近，那时门已有守军、本不该救。
	var blue2: Node2D = door("Blue2")
	if landed != null:
		for gate_id: String in ["Blue0", "Blue1", "Blue2", "Blue3", "Blue4", "Blue5"]:
			if door(gate_id).global_position.distance_to(landed.call("center") as Vector2) > blue2.global_position.distance_to(landed.call("center") as Vector2):
				blue2 = door(gate_id)
	place_squad([blue2.global_position + Vector2(-30, -40), blue2.global_position + Vector2(-10, -50), blue2.global_position + Vector2(10, -45)])
	blue2.set("support_progress", 7.0)
	doctor.set("plan", {})
	decide()
	if landed != null:
		var order: Dictionary = landed.get_meta(&"doctor_order", {}) as Dictionary
		check((order.get("point", Vector2(INF, INF)) as Vector2).distance_to(blue2.global_position + (blue2.get("spawn_offset") as Vector2)) < 4.0, "with quota full the doctor redirects an existing formation")
	ledger().quota_used = used
	var tactics: DoctorTactics = doctor.get("tactics") as DoctorTactics
	var region_of: Callable = Callable(placement, "region_of")
	var base: float = _score(tactics.evaluate(snapshot, ledger(), region_of), "push")
	var front: Vector2 = snapshot.get("front", Vector2.ZERO) as Vector2
	for index: int in range(3):
		ledger().losses.append({"time": ledger().time, "region": str(region_of.call(front)), "plan_type": "push", "price": 30, "quota": 3, "survived": 4.0, "definition_id": "G"})
	var after: float = _score(tactics.evaluate(snapshot, ledger(), region_of), "push")
	check(after < base, "quick expensive losses lower the same plan's score (%.2f -> %.2f)" % [base, after])
	ledger().losses.clear()
	reset_jobs()
	blue2.set("support_progress", 0.0)
	place_squad([Vector2(168, 408), Vector2(180, 420), Vector2(160, 396)])
	ledger().cost = 5.0
	decide()
	var first_id: int = int((doctor.get("plan") as Dictionary).get("id", -1))
	decide()
	check(int((doctor.get("plan") as Dictionary).get("id", -2)) == first_id, "repeated decisions on the same state keep the committed plan")
	var hud: Node = doctor.get("hud") as Node
	check(str(hud.call("debug_text")).contains("计划"), "the debug view explains the current plan")

## 态势落地：决战撤回执旗手；猎杀命令越过小兵直扑队员；我方小兵按F键号令跟随队员或镇守已占蓝门。
func posture_cases() -> void:
	await enter()
	place_squad([Vector2(168, 408), Vector2(180, 420), Vector2(160, 396)])
	ledger().cost = 20.0
	var jobs: Array = decide()
	var until: float = float(battle.get("battle_time")) + 6.0
	while float(battle.get("battle_time")) < until and not (doctor.get("jobs") as Array).is_empty():
		await process_frame
	check(not jobs.is_empty() and ledger().live_formations().size() == 1, "an economy flag lands before the decisive case")
	ledger().hp = 30
	ledger().cost = 10.0
	doctor.set("plan", {})
	(doctor.get("strategy") as DoctorStrategy).since = -100.0
	decide()
	var strategy: DoctorStrategy = doctor.get("strategy") as DoctorStrategy
	check(strategy.posture == "decisive", "low health turns the doctor decisive (%s)" % strategy.posture)
	var flags: int = 0
	for record: Dictionary in ledger().live_formations():
		if str(record["definition_id"]) == "flag":
			flags += 1
	check(flags == 0, "the decisive stand withdraws every flag squad")
	check(str(hud_text()).contains("态势"), "the debug view shows the posture")
	reset_jobs()
	var hunter: Node = battle.call("doctor_spawn", "weak_squad_police4", Array(["police_melee", "police_melee", "police_melee", "police_melee"]), Vector2(700, 400), 21) as Node
	hunter.set_meta(&"doctor_order", {"mode": "hunt", "point": Vector2(1000, 400), "gate": ""})
	await process_frame
	var goal: Vector2 = battle.call("_goal_for", hunter) as Vector2
	var nearest: float = INF
	for member: Node in squad:
		nearest = minf(nearest, goal.distance_to((member as Node2D).global_position))
	check(nearest < 1.0 and str(hunter.get("tactical_mode")) == "hunt", "a hunt order targets a squad member directly (%.0f)" % nearest)
	(battle.get("units") as Array).erase(hunter)
	hunter.queue_free()
	battle.call("_debug_clear_current_hostiles")
	var ally: Node = battle.call("_spawn_unit", "c5_support_assault", "support", Vector2(420, 300), "", "", Array(["support_soldier", "support_soldier", "support_reunion_mortar"]), 31) as Node
	await process_frame
	gs.set("squad_formation", "compact")
	gs.set("squad_support_order", "attack")
	var follow: Vector2 = battle.call("_route_goal", ally) as Vector2
	check(follow.distance_to((squad[0] as Node2D).global_position) <= 64.0 and str(ally.get("tactical_mode")) == "follow_leader", "compact formation keeps minions beside the nearest member")
	gs.set("squad_formation", "spread")
	var free_goal: Vector2 = battle.call("_route_goal", ally) as Vector2
	check(str(ally.get("tactical_mode")) != "follow_leader" and free_goal.is_finite(), "spread attack lets minions act on their own (%s)" % str(ally.get("tactical_mode")))
	var held: Node2D = door("Blue0")
	held.set("captured", true)
	gs.set("squad_support_order", "defend")
	var guard: Vector2 = battle.call("_route_goal", ally) as Vector2
	check(str(ally.get("tactical_mode")) == "guard_held" and guard.distance_to(held.global_position) <= 65.0, "spread defend holds the nearest captured gate")
	held.set("captured", false)
	gs.set("squad_formation", "compact")
	gs.set("squad_support_order", "attack")
	(battle.get("units") as Array).erase(ally)
	ally.queue_free()

## 站位：猎犬贴脸落在队员身边；炮兵落在受压蓝门一侧的射程边缘，以火力支援命令保持距离、不压进阵线。
func stance_cases() -> void:
	await enter()
	var blue2: Node2D = door("Blue2")
	var gate: Vector2 = blue2.global_position + (blue2.get("spawn_offset") as Vector2)
	place_squad([gate + Vector2(-90, -20), gate + Vector2(-100, 0), gate + Vector2(-95, 20)])
	await process_frame
	var anchor: Vector2 = Vector2(INF, INF)
	for member: Node in squad:
		if (member as Node2D).global_position.distance_to(gate) < anchor.distance_to(gate):
			anchor = (member as Node2D).global_position
	var none: Array[Vector2] = []
	var hound: Vector2 = doctor.call("_landing_for", "D#1", {"type": "save_gate", "target": gate}, Vector2.ZERO, none) as Vector2
	check(hound.is_finite() and hound.distance_to(anchor) <= band("FACE_BAND").y + 8.0, "hounds rescuing a gate land in the squad's face (%.0f px)" % hound.distance_to(anchor))
	var mortar: Vector2 = doctor.call("_landing_for", "Q#1", {"type": "save_gate", "target": gate}, Vector2.ZERO, none) as Vector2
	var nearest: float = INF
	for member: Node in squad:
		nearest = minf(nearest, mortar.distance_to((member as Node2D).global_position))
	check(mortar.is_finite() and nearest >= band("REAR_BAND").x - 48.0, "mortars land at the edge of their range, not on the squad (%.0f px)" % nearest)
	check(mortar.is_finite() and anchor.direction_to(mortar).dot(anchor.direction_to(gate)) < 0.0, "mortars land outside the contested ground, behind the squad (D12)")
	check(order_for("rear", "defend") == "support" and order_for("rear", "attack") == "support", "rear formations always take the fire-support order")
	check(order_for("face", "defend") == "attack" and order_for("face", "hunt") == "hunt" and order_for("face", "recapture") == "recapture", "face formations engage instead of holding, but keep hunt and recapture orders")
	check(order_for("line", "defend") == "defend", "line formations follow the plan order")
	var post: Vector2 = mortar if mortar.is_finite() else gate + Vector2(80, 0)
	var battery: Node = battle.call("doctor_spawn", "c5_strong_squad_mortar_suppress5", Array(["c5_police_mortar", "c5_police_mortar", "c5_police_mortar", "c5_police_mortar"]), post, 41) as Node
	battery.set_meta(&"doctor_order", {"mode": "support", "point": post, "gate": ""})
	await process_frame
	var center: Vector2 = battery.call("center") as Vector2
	var near_point: Vector2 = center + center.direction_to(gate) * 200.0
	place_squad([near_point])
	var goal: Vector2 = battle.call("_goal_for", battery) as Vector2
	check(absf(goal.distance_to(near_point) - 120.0) < 2.0 and battery.get("priority_target") != null, "a support order advances only to standoff range (%.0f px from the target)" % goal.distance_to(near_point))
	place_squad([center + Vector2(40, 0)])
	goal = battle.call("_goal_for", battery) as Vector2
	check(goal == (battery.get("anchor_position") as Vector2), "a support order never closes in on a target already inside standoff range")
	place_squad([center + Vector2(600, 0)])
	goal = battle.call("_goal_for", battery) as Vector2
	check(goal == post, "with nothing in reach the battery returns to its post")
	(battle.get("units") as Array).erase(battery)
	battery.queue_free()

## 博士指挥脚本的落点距离带常量（动态读取，测试脚本不静态依赖指挥类）。
func band(name: String) -> Vector2:
	return (doctor.get_script() as Script).get_script_constant_map()[name] as Vector2

## 站位改写后的命令。
func order_for(stance: String, order: String) -> String:
	return str(doctor.call("_order_for", stance, order))

## HUD调试文本。
func hud_text() -> String:
	return str((doctor.get("hud") as Node).call("debug_text"))

## 某计划类型的分数。
func _score(plans: Array, type: String) -> float:
	for plan: Dictionary in plans:
		if str(plan["type"]) == type:
			return float(plan["score"])
	return -INF

## ===== 追加：D03 / D05 / D09 / D12 =====

## 我方士兵逐个进门占领（真实门接口）。
func capture(door: Node) -> void:
	var serial: int = 900000 + door.get_instance_id() % 1000 * 100
	while not bool(door.get("captured")):
		serial += 1
		door.call("accept_support", serial)

## D03：第一名候选因冷却执行不了时沿已排序候选降级；缺钱时保留费用，不硬填额度。
func fallback_cases() -> void:
	await enter()
	## 保留审计的出生点：加固与红门奇袭会连续找不到落点，必须轮转到后续合法推进候选。
	ledger().cost = 12.0
	## 两面旗刚施放完、30 秒冷却：审计 D03 的现场（有兵可用却连空 15 轮）。
	for entry: Dictionary in ledger().slots:
		if str(entry["definition_id"]) == "flag":
			entry["state"] = DoctorLedger.COOLDOWN
			entry["cooldown_left"] = 30.0
	var deployed: int = 0
	for round_index: int in range(15):
		var jobs: Array = decide()
		deployed += jobs.size()
		if deployed > 0:
			break
		ledger().call("advance", 1.0)
	check(deployed >= 1, "a plan whose only squads are cooling down falls back instead of idling fifteen rounds (%d deployed, log %s)" % [deployed, str((doctor.get("decision_log") as Array).slice(-4))])
	var downgraded: bool = false
	for entry: Dictionary in doctor.get("decision_log") as Array:
		downgraded = downgraded or str(entry.get("note", "")).contains("降级到")
	check(downgraded, "the debug log explains the downgrade to the next candidate")
	reset_jobs()
	## 全部候选都缺钱：保留费用（主动攒费），不把额度硬填掉。
	for entry: Dictionary in ledger().slots:
		if str(entry["definition_id"]) == "flag":
			entry["state"] = DoctorLedger.READY
			entry["cooldown_left"] = 0.0
	ledger().cost = 0.0
	ledger().reserved_cost = 0.0
	doctor.set("plan", {})
	place_squad([Vector2(300, 250), Vector2(310, 258), Vector2(295, 245)])
	var broke: Array = decide()
	check(broke.is_empty() and ledger().available_cost() < 1.0, "with nothing affordable the doctor keeps saving instead of spending")
	var kept: bool = false
	for entry: Dictionary in (doctor.get("decision_log") as Array).slice(-3):
		var note: String = str(entry.get("note", ""))
		kept = kept or note.contains("保留费用") or note.contains("低分")
	check(kept, "the debug log says the saved cost is kept")
	reset_jobs()

## D05：计划前提（门权）失效时承诺作废；纯选择器不再把已消失的旧计划交回执行层。
func commitment_cases() -> void:
	await enter()
	var blue1: Node2D = door("Blue1")
	var gate: Vector2 = blue1.global_position + (blue1.get("spawn_offset") as Vector2)
	place_squad([gate + Vector2(-90, -20), gate + Vector2(-100, 0), gate + Vector2(-95, 20)])
	blue1.set("support_progress", 6.0)
	ledger().cost = 60.0
	decide()
	check(plan_type() == "save_gate" and str((doctor.get("plan") as Dictionary).get("gate", "")) == "Blue1", "a side gate under pressure commits a rescue (%s)" % plan_type())
	var defend: Dictionary = {"type": "save_gate", "order": "defend", "gate": "Blue1"}
	var snapshot: Dictionary = doctor.call("_snapshot") as Dictionary
	check(bool(doctor.call("_plan_premise_ok", defend, snapshot)), "a defend plan on our own gate holds its premise")
	capture(blue1)
	await process_frame
	snapshot = doctor.call("_snapshot") as Dictionary
	check(not bool(doctor.call("_plan_premise_ok", defend, snapshot)), "the same defend plan loses its premise once the gate flips")
	check(bool(doctor.call("_plan_premise_ok", {"type": "recapture", "order": "recapture", "gate": "Blue1"}, snapshot)), "a recapture plan on the lost gate stays valid")
	decide()
	var after: Dictionary = doctor.get("plan") as Dictionary
	check(not (str(after.get("type", "")) == "save_gate" and str(after.get("gate", "")) == "Blue1"), "the stale rescue plan is not re-committed (%s/%s)" % [str(after.get("type", "")), str(after.get("gate", ""))])
	reset_jobs()
	## 纯选择器：新候选只剩 push 时，承诺期未满也不返回已经消失的 decapitate。
	var tactics: DoctorTactics = DoctorTactics.new()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 11
	var current: Dictionary = {"type": "decapitate", "gate": "", "score": 0.9, "id": 5, "commit_until": 999.0, "emergency": false}
	var fresh: Array[Dictionary] = [{"type": "push", "score": 0.3, "gate": "", "target": Vector2(500, 400)},
		{"type": "save", "score": 0.22, "gate": "", "target": Vector2(INF, INF)}]
	var picked: Dictionary = tactics.choose(fresh, current, 10.0, rng)
	check(str(picked.get("type", "")) == "push" and int(picked.get("id", -1)) != 5, "a disappeared plan is not handed back to the executor (%s id=%d)" % [str(picked.get("type", "")), int(picked.get("id", -1))])

## D09：已产生的中央救援候选在近分随机与承诺之前仲裁（审计快照：中央进度 0.16、侧门 0.75）。
func central_cases() -> void:
	var tactics: DoctorTactics = DoctorTactics.new()
	var book: DoctorLedger = DoctorLedger.new()
	book.setup(Chapter5DoctorRoster.load_default())
	book.cost = 40.0
	var snapshot: Dictionary = {"time": 90.0, "gates": [
		{"id": "Blue6", "captured": false, "central": true, "point": Vector2(1104, 408), "progress": 0.16, "friendly_near": 0, "doctor_near": 1, "hostile_near": 0},
		{"id": "Blue2", "captured": false, "central": false, "point": Vector2(616, 520), "progress": 0.75, "friendly_near": 1, "doctor_near": 0, "hostile_near": 0}],
		"friendly_center": Vector2(640, 400), "friendly_count": 6, "front": Vector2(700, 420), "rear": Vector2(1000, 400),
		"flags_live": 2, "squad_center": Vector2(640, 400), "escort": 4.0, "downed_players": 0, "hp_ratio": 1.0}
	var strategy: DoctorStrategy = DoctorStrategy.new()
	strategy.posture = "defense"
	var plans: Array[Dictionary] = tactics.evaluate(snapshot, book, Callable(), strategy)
	var middle: float = _score(plans, "central")
	var side: float = _score(plans, "save_gate")
	check(side > 0.0 and middle > 0.0, "the snapshot produces both a central and a side-gate rescue (%.4f/%.4f)" % [middle, side])
	check(side > middle and side - middle < DoctorTactics.TIE_MARGIN, "the audited numbers land inside the tie band (%.4f vs %.4f)" % [middle, side])
	var picks: Dictionary = {}
	for seed_value: int in range(100):
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = 7071 + seed_value
		var picked: Dictionary = tactics.choose(plans, {}, 0.0, rng)
		var key: String = str(picked.get("type", ""))
		picks[key] = int(picks.get(key, 0)) + 1
	check(int(picks.get("central", 0)) == 100, "the central rescue wins every seed instead of half of them (%s)" % str(picks))
	var committed: Dictionary = {"type": "save_gate", "gate": "Blue2", "score": 0.99, "emergency": true, "id": 77, "commit_until": 999.0}
	var urgent: RandomNumberGenerator = RandomNumberGenerator.new()
	urgent.seed = 3
	check(str(tactics.choose(plans, committed, 10.0, urgent).get("type", "")) == "central", "a central rescue outranks an already-committed emergency plan")

## D12：后排落在该单位背向计划目标的一侧（争夺地之外），并保持在射程带的近端之外。
func rear_side_cases() -> void:
	await enter()
	var blue2: Node2D = door("Blue2")
	var gate: Vector2 = blue2.global_position + (blue2.get("spawn_offset") as Vector2)
	var near: Vector2 = gate + Vector2(90, 20)
	place_squad([near, near + Vector2(0, 12), near + Vector2(0, -12)])
	await process_frame
	var none: Array[Vector2] = []
	var mortar: Vector2 = doctor.call("_landing_for", "Q#1", {"type": "save_gate", "target": gate}, Vector2.ZERO, none) as Vector2
	check(mortar.is_finite(), "the rear landing point is legal")
	if not mortar.is_finite():
		return
	check((mortar - near).dot(gate - near) < 0.0, "the rear squad lands outside the contested ground, behind the squad (dot %.1f)" % (mortar - near).dot(gate - near))
	check(mortar.distance_to(near) >= band("REAR_BAND").x - 8.0, "and it stays at or beyond the band's near edge (%.0f px)" % mortar.distance_to(near))

## 依次运行。
func _run() -> void:
	gs = root.get_node("GameState")
	load("res://scene/systems/battle_interlude.gd").call("set_forced", {"none": true})
	await opening_case()
	await gate_cases()
	await strike_cases()
	await misc_cases()
	await posture_cases()
	await stance_cases()
	await fallback_cases()
	await commitment_cases()
	central_cases()
	await rear_side_cases()
	paused = false
	if current_scene != null:
		current_scene.queue_free()
	for index: int in range(6):
		await process_frame
	gs.call("reset_run")
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2, true, false, true).timeout
	print("CHAPTER5_DOCTOR_TACTICS_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
