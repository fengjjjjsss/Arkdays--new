## ===== 博士构筑画像与道路图：先验读取效果与藏品、权重上下限、生命≤80%才混合后验；真实博士房的道路图与阵亡归因接线 =====
## Run with Godot --headless --path . --script res://_tools/tests/chapter5/test_chapter5_doctor_profile.gd
## 纯逻辑部分直接构造 DoctorProfile；场景部分进真实博士房，关闭自主决策后手动触发一次决策与击杀回调。
## 博士指挥与门按 Node 动态访问：静态类型会在自动加载就绪前提前编译敌人脚本。
extends "res://_tools/tests/support/test_harness.gd"

const BOSS: String = "res://scene/chapter5/chapter5_boss.tscn"
const BLAST_BUILD: Dictionary = {"w": {"w_surprise": 1, "w_fuse": 1, "w_shrapnel": 1, "w_aftermath": 1}} ## 典型爆破构筑。
var gs: Node = null ## GameState。

## 单例就绪后运行。
func _initialize() -> void:
	_run.call_deferred()

## 空画像不改变任何分数。
func neutral_case() -> void:
	var profile: DoctorProfile = DoctorProfile.new()
	profile.read_build({}, {})
	check(profile.dominant().is_empty(), "an empty build has no dominant style")
	var neutral: bool = true
	for type: String in ["push", "flank", "intercept", "decapitate", "counter", "economy"]:
		neutral = neutral and is_equal_approx(profile.tactic_weight(type), 1.0)
	for posture: String in DoctorStrategy.POSTURES:
		neutral = neutral and is_zero_approx(profile.posture_bias(posture))
	check(neutral and is_zero_approx(profile.role_bonus(["melee", "cheap"], 11)), "an empty profile leaves weights, posture scores and slot values untouched")

## 效果先验：爆破构筑识别为爆破，偏向侧翼包围、远离大团廉价编制，权重在上下限内。
func effect_prior_case() -> void:
	var profile: DoctorProfile = DoctorProfile.new()
	profile.read_build(BLAST_BUILD, {})
	check(profile.dominant() == "blast", "an explosive W build reads as blast (%s)" % profile.describe())
	check(profile.tactic_weight("flank") > 1.05 and profile.tactic_weight("push") < 0.95, "blast favours flanking over a frontal push (%.2f / %.2f)" % [profile.tactic_weight("flank"), profile.tactic_weight("push")])
	var crowd: float = profile.role_bonus(["melee", "ranged", "line"], 11)
	var air: float = profile.role_bonus(["air", "artillery"], 4)
	check(crowd < 0.0 and air > 0.0, "blast discourages big cheap crowds and favours air (%.2f / %.2f)" % [crowd, air])

## 藏品先验：援军类藏品读成人海。
func collectible_prior_case() -> void:
	var owned: Dictionary = {}
	for row: Variant in CollectibleCatalog.config().get("collectibles", []) as Array:
		var entry: Dictionary = row as Dictionary
		if str(entry.get("effect_type", "")) in ["support_squad_extra_members", "natural_support_duplicate", "support_interval_reduction"]:
			owned[str(entry["collectible_id"])] = 1
	check(owned.size() == 3, "the three reinforcement collectibles exist (%d)" % owned.size())
	var profile: DoctorProfile = DoctorProfile.new()
	profile.read_build({}, owned)
	check(profile.dominant() == "horde", "reinforcement collectibles read as a horde build (%s)" % profile.describe())
	check(profile.tactic_weight("intercept") > 1.1, "a horde build makes intercepting reinforcements more attractive (%.2f)" % profile.tactic_weight("intercept"))

## 强度上限：任何构筑都只在 0.75—1.35、±0.1、±1.2 内调整。
func clamp_case() -> void:
	var profile: DoctorProfile = DoctorProfile.new()
	var raw: Dictionary = {}
	for key: String in DoctorProfile.DIMENSIONS:
		raw[key] = 100.0
	profile.set_prior_raw(raw)
	var bounded: bool = true
	for type: String in ["push", "flank", "intercept", "decapitate", "hunt_squad", "counter", "all_out", "economy", "snipe", "fortify"]:
		var weight: float = profile.tactic_weight(type)
		bounded = bounded and weight >= DoctorProfile.WEIGHT_MIN - 0.0001 and weight <= DoctorProfile.WEIGHT_MAX + 0.0001
	for posture: String in DoctorStrategy.POSTURES:
		bounded = bounded and absf(profile.posture_bias(posture)) <= DoctorProfile.POSTURE_LIMIT + 0.0001
	for roles: Array in [["cheap", "melee"], ["air", "artillery", "ranged"], ["boss", "assault"]]:
		bounded = bounded and absf(profile.role_bonus(roles, 11)) <= DoctorProfile.ROLE_LIMIT + 0.0001
	check(bounded, "a saturated profile stays inside every strength bound")

## 后验：生命高于80%只累计不混合；首次≤80%启用并只报告一次；猎杀扑空记为机动。
func posterior_case() -> void:
	var profile: DoctorProfile = DoctorProfile.new()
	profile.read_build(BLAST_BUILD, {})
	var prior_blast: float = float(profile.values["blast"])
	for index: int in range(30):
		profile.note_kill(&"direct", "", false)
	check(not profile.update(85) and is_equal_approx(float(profile.values["blast"]), prior_blast), "above 80% health the posterior is collected but not applied")
	check(profile.update(80), "the posterior switches on at 80% health")
	check(not profile.update(60), "the posterior switch is reported only once")
	check(profile.dominant() == "horde", "kills by minions shift the read towards horde (%s)" % profile.describe())
	check(profile.mix <= DoctorProfile.POSTERIOR_MAX + 0.0001, "the posterior never fully replaces the prior (%.2f)" % profile.mix)
	var hunts: DoctorProfile = DoctorProfile.new()
	hunts.update(80)
	hunts.note_hunt("push", 5.0, false)
	hunts.note_hunt("decapitate", 6.0, true)
	check(hunts.misses == 0, "non-hunt plans and hunts that downed someone are not misses")
	hunts.note_hunt("hunt_squad", 8.0, false)
	hunts.note_hunt("decapitate", 40.0, false)
	check(hunts.misses == 1 and hunts.stalls == 1 and float(hunts.values["evasive"]) > 0.0, "a quick wipe is a miss and a long fruitless hunt is a stall")

## 真实博士房：道路图可用、沿路插点落在路上、开战读入构筑、成员阵亡归因、生命80%时宣告后验。
func arena_case() -> void:
	gs.call("reset_run")
	gs.set("floor5_route_state", {})
	(gs.get("campaign_dialogue_seen") as Dictionary)["chapter5_doctor_intro"] = true
	gs.set("role_effect_levels", BLAST_BUILD.duplicate(true))
	check(change_scene_to_file(BOSS) == OK, "load the Boss arena")
	await scene_changed
	var room: Node2D = current_scene as Node2D
	for index: int in range(12):
		await process_frame
	(room.get_node("MainlineSquad") as Node).set("cinematic", false)
	var ui: Node = room.get_node_or_null("UI")
	if ui != null:
		ui.set("level_intro_playing", false)
	room.process_mode = Node.PROCESS_MODE_INHERIT
	for index: int in range(6):
		await process_frame
	var battle: Node = room.get_node("WaveSpawner")
	battle.set("opening_hostile_delay", 0.0)
	battle.set("opening_support_delay", 0.0)
	if int(battle.get("_current_wave_index")) < 0:
		battle.call("_start_next_wave")
	var doctor: Node = battle.get("doctor") as Node
	doctor.set("autonomous", false)
	await process_frame
	var map: DoctorMap = doctor.get("map") as DoctorMap
	var profile: DoctorProfile = doctor.get("profile") as DoctorProfile
	check(map.ready(), "the Boss room exposes a road graph to the doctor")
	check(profile.dominant() == "blast", "the doctor reads the run's effects when the fight starts (%s)" % profile.describe())
	var gates: Array[Vector2] = []
	for door: Node in battle.get("doors") as Array:
		if door != null and door.get("initial_blue") == true:
			gates.append((door as Node2D).global_position + (door.get("spawn_offset") as Vector2))
	check(gates.size() >= 2, "the arena has blue gates to measure between")
	if gates.size() >= 2:
		var straight: float = gates[0].distance_to(gates[1])
		var walk: float = map.road_distance(gates[0], gates[1])
		check(walk >= straight - 1.0 and walk < INF, "road distance is never shorter than a straight line (%.0f vs %.0f)" % [walk, straight])
		var middle: Vector2 = map.point_along(gates[0], gates[1], 0.5)
		var road: Vector2 = map.router.call("nearest_road", middle) as Vector2
		check(road.distance_to(middle) <= 24.0, "a point halfway along the road lies on the road (%.0f px off)" % road.distance_to(middle))
	check(((doctor.call("_snapshot") as Dictionary).get("map")) == map, "decision snapshots carry the road graph")
	var victim: Node = Node.new()
	room.add_child(victim)
	(doctor.get("_member_formation") as Dictionary)[victim.get_instance_id()] = 1
	doctor.call("on_enemy_killed", victim, null)
	check(profile.kills == 1 and float(profile.kill_counts["horde"]) == 1.0, "a doctor member killed by minions counts as horde evidence")
	doctor.call("on_enemy_killed", victim, null)
	check(profile.kills == 1, "each member is counted once")
	victim.queue_free()
	var ledger: DoctorLedger = doctor.get("ledger") as DoctorLedger
	ledger.hp = 80
	ledger.cost = 30.0
	doctor.call("_decide")
	var announced: bool = false
	for entry: Dictionary in doctor.get("decision_log") as Array:
		announced = announced or (str(entry.get("event", "")) == "profile" and str(entry.get("note", "")) == "后验启用")
	check(profile.posterior_active and announced, "at 80% health the doctor switches on the posterior and says so")
	check(str((doctor.get("hud") as Node).call("debug_text")).contains("画像"), "the debug view shows the profile")

## D11：倒地按事件计数——同一个决策间隔内先救起甲、乙再倒下，也是两次真实事件（旧的“总数差”会漏记）。
func downed_events_case() -> void:
	gs.call("reset_run")
	gs.set("floor5_route_state", {})
	(gs.get("campaign_dialogue_seen") as Dictionary)["chapter5_doctor_intro"] = true
	check(change_scene_to_file(BOSS) == OK, "load the Boss arena for the down-event case")
	await scene_changed
	var room: Node2D = current_scene as Node2D
	for index: int in range(12):
		await process_frame
	(room.get_node("MainlineSquad") as Node).set("cinematic", false)
	var ui: Node = room.get_node_or_null("UI")
	if ui != null:
		ui.set("level_intro_playing", false)
	room.process_mode = Node.PROCESS_MODE_INHERIT
	for index: int in range(6):
		await process_frame
	var battle: Node = room.get_node("WaveSpawner")
	battle.set("opening_hostile_delay", 0.0)
	battle.set("opening_support_delay", 0.0)
	if int(battle.get("_current_wave_index")) < 0:
		battle.call("_start_next_wave")
	var manager: Node = room.get_node("MainlineSquad")
	for member: Node in manager.get("members") as Array:
		member.set("dev_invincible", true) ## 只由本用例手动置倒地，真实伤害不得插队。
	battle.call("_debug_clear_current_hostiles")
	battle.set("_gap_left", 100000.0)
	var doctor: Node = battle.get("doctor") as Node
	doctor.set("autonomous", false)
	await process_frame
	var squad: Array = manager.get("members") as Array
	var strategy: DoctorStrategy = doctor.get("strategy") as DoctorStrategy
	(squad[0] as Node).set("is_downed", true)
	doctor.call("_sample_downed_events")
	(squad[0] as Node).set("is_downed", false)
	(squad[1] as Node).set("is_downed", true)
	doctor.call("_sample_downed_events")
	check(int(doctor.get("_downed_seq")) == 2, "a swapped downed member is a second event (%d)" % int(doctor.get("_downed_seq")))
	var downs: int = 0
	for entry: Dictionary in strategy.outcomes:
		if str(entry.get("event", "")) == "player_downed":
			downs += 1
	check(downs == 2, "both down events reach the posture morale (%d)" % downs)
	(squad[1] as Node).set("is_downed", false)
	doctor.call("_sample_downed_events")
	check(int(doctor.get("_downed_seq")) == 2, "standing back up is not a new event (%d)" % int(doctor.get("_downed_seq")))

## 依次运行。
func _run() -> void:
	gs = root.get_node("GameState")
	load("res://scene/systems/battle_interlude.gd").call("set_forced", {"none": true})
	neutral_case()
	effect_prior_case()
	collectible_prior_case()
	clamp_case()
	posterior_case()
	await arena_case()
	await downed_events_case()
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
	print("CHAPTER5_DOCTOR_PROFILE_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
