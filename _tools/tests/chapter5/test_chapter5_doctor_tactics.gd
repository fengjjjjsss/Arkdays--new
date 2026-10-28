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

## 开局低威胁低费：先补旗手经济，落在远离我方的后方。
func opening_case() -> void:
	await enter()
	place_squad([Vector2(168, 408), Vector2(180, 420), Vector2(160, 396)])
	check(ledger().cost < 1.0, "the doctor starts with no cost (%.2f after the first frames)" % ledger().cost)
	ledger().cost = 20.0 ## 开局0费，攒到旗手价格后再决策。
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

## 斩首是低优先的机会战术：未建经济不抢先，经济就绪后才选，出兵后冷却；落点保持反应距离。集中深入触发两个方向的包围。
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
	check(landing.is_finite() and distance >= 100.0 and distance <= 200.0, "decapitation lands at reaction distance (%.0f px)" % distance)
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
	var blue2: Node2D = door("Blue2")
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

## 某计划类型的分数。
func _score(plans: Array, type: String) -> float:
	for plan: Dictionary in plans:
		if str(plan["type"]) == type:
			return float(plan["score"])
	return -INF

## 依次运行。
func _run() -> void:
	gs = root.get_node("GameState")
	load("res://scene/systems/battle_interlude.gd").call("set_forced", {"none": true})
	await opening_case()
	await gate_cases()
	await strike_cases()
	await misc_cases()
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
