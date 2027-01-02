## ===== 博士接管插曲：保底/随机/互斥计划冻结与真实普通房接管生命周期 =====
## Run with Godot --headless --path . --script res://_tools/tests/chapter5/test_chapter5_doctor_takeover.gd
extends "res://_tools/tests/support/test_harness.gd"

const ROOM: String = "res://scene/chapter5/chapter5_normal_1.tscn"
var gs: Node = null ## GameState。
var takeover: Script = null ## DoctorTakeover（动态载入）。

## 单例就绪后运行。
func _initialize() -> void:
	_run.call_deferred()

## 纯计划：深度4之前不接管，深度4起首间合格房保底一次，其后约四分之一随机；互斥、直达与非战斗难度排除。
func plan_cases() -> void:
	for early: int in [1, 2, 3]:
		var shallow: Dictionary = takeover.call("generate_plan", "c5_normal_1", "normal", early, true, false, false, 1) as Dictionary
		check(str(shallow["type"]) == "none" and str(shallow["reason"]) == "too_early" and not bool(shallow["guarantee"]), "no takeover at depth %d" % early)
		var rolled: Dictionary = takeover.call("generate_plan", "c5_normal_1", "normal", early, true, false, true, 1) as Dictionary
		check(str(rolled["type"]) == "none", "no random takeover at depth %d" % early)
	var first: Dictionary = takeover.call("generate_plan", "c5_normal_1", "normal", 4, true, false, false, 1) as Dictionary
	check(str(first["type"]) == "doctor_takeover" and bool(first["guarantee"]), "the first eligible room at depth four takes the guarantee")
	for late: int in [7, 8]:
		var deferred: Dictionary = takeover.call("generate_plan", "c5_normal_1", "normal", late, true, false, false, 1) as Dictionary
		check(str(deferred["type"]) == "doctor_takeover" and bool(deferred["guarantee"]) and str(deferred["reason"]) == "guarantee", "an unused guarantee moves to the first eligible room at depth %d" % late)
	check(str((takeover.call("generate_plan", "c5_normal_1", "normal", 6, true, true, false, 1) as Dictionary)["type"]) == "none", "a room with another interlude never adds a takeover")
	check(str((takeover.call("generate_plan", "c5_normal_1", "normal", 6, false, false, false, 1) as Dictionary)["type"]) == "none", "direct previews do not roll takeovers")
	check(str((takeover.call("generate_plan", "c5_boss", "boss", 11, true, false, false, 1) as Dictionary)["type"]) == "none", "the Boss room never hosts a takeover")
	var hits: int = 0
	for seed_value: int in range(2000):
		if str((takeover.call("generate_plan", "c5_hard_1", "hard", 7, true, false, true, seed_value * 7919) as Dictionary)["type"]) == "doctor_takeover":
			hits += 1
	check(hits > 380 and hits < 620, "after the guarantee each eligible room rolls about 25%% (%d/2000)" % hits)
	gs.call("reset_run")
	var opener: Dictionary = takeover.call("plan_for", "c5_normal_3", "normal", 1, true, "1:c5_normal_3") as Dictionary
	var a: Dictionary = takeover.call("plan_for", "c5_normal_1", "normal", 6, true, "6:c5_normal_1") as Dictionary
	var b: Dictionary = takeover.call("plan_for", "c5_normal_2", "normal", 7, true, "7:c5_normal_2") as Dictionary
	check(str(opener["type"]) == "none" and not (gs.get("chapter4_events") as Dictionary).get("doctor_takeover:guarantee", "") == "1:c5_normal_3", "a shallow room neither hosts nor spends the guarantee")
	check(bool(a["guarantee"]) and not bool(b["guarantee"]), "the guarantee is consumed once per run")
	check(takeover.call("plan_for", "c5_normal_1", "normal", 6, true, "6:c5_normal_1") == a, "retrying a room reads back the frozen plan")
	gs.call("reset_run")
	var late_rooms: Array = []
	for late: int in [7, 8, 9]:
		late_rooms.append(takeover.call("plan_for", "c5_normal_%d" % late, "normal", late, true, "%d:c5_normal_%d" % [late, late]) as Dictionary)
	check(bool((late_rooms[0] as Dictionary)["guarantee"]) and not bool((late_rooms[1] as Dictionary)["guarantee"]) and not bool((late_rooms[2] as Dictionary)["guarantee"]), "a run with nothing eligible at depth four still gets one deferred guarantee, then random rolls")
	check(str((late_rooms[1] as Dictionary)["reason"]) in ["roll", "roll_miss"], "rooms after the deferred guarantee use the random roll")
	gs.call("reset_run")
	check(not (gs.get("chapter4_events") as Dictionary).has("doctor_takeover:guarantee"), "a new run clears the takeover ledger")

## 进入真实普通房（直达身份 + 开发强制接管）。
func enter() -> Node2D:
	gs.call("reset_run")
	for story: String in ["chapter5_start", "guide_floor5_route", "chapter5_misha_doubt", "chapter5_doctor_shadow", "chapter5_misha_choice", "chapter5_bomb", "guide_fortress", "guide_misha_seize", "guide_doctor_takeover"]:
		(gs.get("campaign_dialogue_seen") as Dictionary)[story] = true
	gs.set("floor5_route_state", {})
	check(change_scene_to_file(ROOM) == OK, "load a normal floor-five room")
	await scene_changed
	var room: Node2D = current_scene as Node2D
	for index: int in range(12):
		await process_frame
	var manager: Node = room.get_node("MainlineSquad")
	manager.set("cinematic", false)
	for member: Node in manager.get("members") as Array:
		member.set("dev_invincible", true)
	var ui: Node = room.get_node_or_null("UI")
	if ui != null:
		## 关卡标题卡自己也会把房间根切成 DISABLED，并在淡出结束（tween 回调）时还原成原模式。
		## 先等它播完再强制放开房间，否则它的还原会落在接管开场对白中间，把对白期间的冻结解掉：
		## 房间不冻结 -> 战斗时间与 takeover_left 照走（“the room freezes during the line” 的偶发假失败）。
		var intro_guard: int = 0
		while bool(ui.get("level_intro_playing")) and intro_guard < 6000:
			await process_frame
			intro_guard += 1
		ui.set("level_intro_playing", false)
	room.process_mode = Node.PROCESS_MODE_INHERIT
	for index: int in range(10):
		await process_frame
	var battle: Node = room.get_node("WaveSpawner")
	if int(battle.get("_current_wave_index")) < 0:
		battle.call("_start_next_wave")
	await process_frame
	return room

## 推进战斗时间。
func advance(battle: Node, seconds: float) -> void:
	var target: float = float(battle.get("battle_time")) + seconds
	var guard: int = 0
	while float(battle.get("battle_time")) < target and guard < 40000 and not bool(battle.get("completed")):
		await process_frame
		guard += 1

## 接管开场：博士说一句剧情，期间房间冻结、时间不走，播完自动放开。
func opening_story(room: Node2D, doctor: Node) -> void:
	var host: Node = null
	for frame: int in range(8):
		host = room.get_node_or_null("CampaignDialogue")
		if host != null:
			break
		await process_frame
	check(host != null, "the takeover opens with a story line")
	if host == null:
		return
	var panel: Node = host.get("_dialogue") as Node
	check((panel.get("_lines") as Array) == ["接下来交给我吧"] and str((panel.get("_name_label") as Label).text) == "博士", "the doctor speaks the opening line")
	check(room.process_mode == Node.PROCESS_MODE_DISABLED, "the room freezes during the line")
	var left: float = float(doctor.get("takeover_left"))
	var guard: int = 0
	while is_instance_valid(host) and guard < 2000:
		await process_frame
		guard += 1
	check(room.process_mode != Node.PROCESS_MODE_DISABLED and float(doctor.get("takeover_left")) >= left - 0.2, "the line ends by itself without spending takeover time")
	check(not bool((gs.get("campaign_dialogue_seen") as Dictionary).has("")), "a repeatable line leaves no seen record")

## 接管HUD：时间条替换生命条，不画博士与额度；名册按初始费用升序并居中，费用不足的卡片变暗。
func hud_cases(doctor: Node, hud: Node) -> void:
	var ledger: DoctorLedger = doctor.get("ledger") as DoctorLedger
	var bar: ProgressBar = hud.find_child("DoctorTakeoverTime", true, false) as ProgressBar
	check(bar != null and bar.visible and is_equal_approx(bar.max_value, 90.0) and bar.value <= 90.0 and bar.value > 60.0, "a blue time bar counts down ninety seconds in place of the health bar")
	check(not (hud.find_child("DoctorPortrait", true, false) as Control).visible, "the doctor portrait stays hidden")
	check(not (hud.get("_economy") as Control).visible, "the deployment quota stays hidden")
	check((hud.get("_cost_box") as Control).visible, "the deployment cost stays visible")
	var cards: Dictionary = hud.get("_cards") as Dictionary
	var grid: GridContainer = hud.get("_grid") as GridContainer
	var prices: Array[int] = []
	for slot_id: Variant in cards:
		prices.append(ledger.roster.price(str(ledger.slot(str(slot_id))["definition_id"]), 0))
	var sorted: Array[int] = prices.duplicate()
	sorted.sort()
	check(prices == sorted and prices.size() == 9, "the roster runs from cheapest to dearest %s" % str(prices))
	check(is_equal_approx(grid.position.x * 2.0 + float(prices.size()) * 30.0 - 2.0, 720.0), "the roster sits centred under the time bar")
	ledger.cost = 0.0
	ledger.reserved_cost = 0.0
	await create_timer(0.3, true, false, true).timeout
	var all_dim: bool = true
	for slot_id: Variant in cards:
		all_dim = all_dim and ((cards[slot_id] as Dictionary)["dim"] as ColorRect).visible
	check(all_dim, "every card dims at zero cost")
	ledger.cost = 9.0
	await create_timer(0.3, true, false, true).timeout
	var cheap: bool = not ((cards["P#1"] as Dictionary)["dim"] as ColorRect).visible
	var dear: bool = ((cards["R#1"] as Dictionary)["dim"] as ColorRect).visible
	check(cheap and dear, "only cards the cost cannot pay for stay dim")
	check(grid.find_children("*", "Label", true, false).is_empty(), "roster uses no text overlays")
	var first: Control = cards["P#1"]["price"] as Control
	var second: Control = cards["R#1"]["price"] as Control
	check(first.visible and second.visible and int(first.get("cost")) == 8 and int(second.get("cost")) == 12, "two rows encode the exact next costs")
	for value: int in [30, 31, 32, 33, 99]:
		first.call("update_price", value)
		var marks: Vector2i = first.get("marks")
		check(marks.x * 10 + marks.y == value and marks.y < 10, "distinct prices have distinct lit segments")
	first.call("update_price", 8)

## 真实接管：只用小编制、无Boss、不显示生命；到时停止新增并撤销未落地；已落地单位仍计入清场；提前结束同样收尾。
func live_cases() -> void:
	takeover.call("set_forced", {"room": "c5_normal_1"})
	var room: Node2D = await enter()
	var battle: Node = room.get_node("WaveSpawner")
	var doctor: Node = battle.get("doctor") as Node
	check(doctor != null and str(doctor.get("mode")) == "takeover" and not bool(doctor.get("active")), "the takeover waits out the opening delay instead of deploying on frame zero")
	if doctor == null:
		return
	var opening_guard: int = 0
	while not bool(doctor.get("active")) and opening_guard < 2000:
		await process_frame
		opening_guard += 1
	check(bool(doctor.get("active")), "the takeover starts with the room's hostile opening")
	await opening_story(room, doctor)
	check(not bool(doctor.call("allows", "chen")) and bool(doctor.call("allows", "flag")) and bool(doctor.call("allows", "P")), "takeover offers small squads and flags only")
	var hud: Node = doctor.get("hud") as Node
	var bar: Node = hud.find_child("DoctorTop", true, false)
	check(bar != null, "takeover HUD is shown")
	doctor.set("autonomous", false)
	await hud_cases(doctor, hud)
	doctor.set("autonomous", true)
	(doctor.get("ledger") as DoctorLedger).cost = 40.0
	await advance(battle, 8.0)
	var landed: Array = []
	for unit: Node in battle.get("units") as Array:
		if is_instance_valid(unit) and unit.has_meta(&"doctor_formation"):
			landed.append(unit)
			check(not Chapter5BossCatalog.has_template(str(unit.get("template_id"))), "takeover never lands a Boss group")
	check(not landed.is_empty(), "the takeover lands at least one formation within eight seconds %s cands=%d hostile=%d/%d" % [str((doctor.get("decision_log") as Array).slice(-5)), (doctor.get("placement").get("candidates") as Array).size(), int(battle.call("hostile_formations")), int(battle.call("hostile_actors"))])
	check(int(battle.call("hostile_target_count")) >= landed.size(), "landed takeover units count toward the room clear")
	doctor.set("takeover_left", 0.05)
	await advance(battle, 0.5)
	check(not bool(doctor.get("active")) and (doctor.get("jobs") as Array).is_empty(), "the takeover stops after its time and cancels pending landings")
	var count: int = 0
	for unit: Node in battle.get("units") as Array:
		if is_instance_valid(unit) and unit.has_meta(&"doctor_formation"):
			count += 1
	await advance(battle, 6.0)
	var after: int = 0
	for unit: Node in battle.get("units") as Array:
		if is_instance_valid(unit) and unit.has_meta(&"doctor_formation"):
			after += 1
	check(after <= count, "no new doctor formations arrive after the takeover ends")
	check(not bool(battle.get("completed")) or str(battle.get("completion_reason")) in ["clear", "occupation"], "the takeover never decides the room outcome")
	room = await enter()
	battle = room.get_node("WaveSpawner")
	doctor = battle.get("doctor") as Node
	(doctor.get("ledger") as DoctorLedger).cost = 40.0
	await advance(battle, 1.0)
	battle.call("debug_clear_room")
	check(not bool(doctor.get("active")) and (doctor.get("jobs") as Array).is_empty(), "an early room end stops the takeover cleanly")
	takeover.call("set_forced", {})

## 依次运行。
func _run() -> void:
	gs = root.get_node("GameState")
	takeover = load("res://scene/chapter5/doctor_takeover.gd") as Script
	load("res://scene/systems/battle_interlude.gd").call("set_forced", {"none": true})
	Engine.time_scale = 4.0
	plan_cases()
	await live_cases()
	Engine.time_scale = 1.0
	paused = false
	if current_scene != null:
		current_scene.queue_free()
	for index: int in range(6):
		await process_frame
	gs.call("reset_run")
	await release_test_audio(self)
	print("CHAPTER5_DOCTOR_TAKEOVER_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
