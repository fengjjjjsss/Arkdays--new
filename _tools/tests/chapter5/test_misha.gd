## ===== 米莎：骨肉效果、跟随／救援／拾取／榴弹、夺取成败与路线跳转 =====
## Run with Godot --headless --path . --script res://_tools/tests/chapter5/test_misha.gd
extends "res://_tools/tests/support/test_harness.gd"

const ROOM_ID: String = "c5_normal_1"
const ROOM: String = "res://scene/chapter5/chapter5_normal_1.tscn"
var gs: Node = null ## GameState。
var state: Script = null ## MishaState（动态载入）。
var seize: Script = null ## MishaSeize。
var route_script: Script = null ## Chapter5Route。
var rewards: Script = null ## Chapter4Rewards。
var catalog: Script = null ## Chapter5UnitCatalog。

## 单例就绪后运行。
func _initialize() -> void:
	_run.call_deferred()

## 走到指定普通房的正式路线快照。
func route_snapshot() -> Dictionary:
	for seed_value: int in range(1, 4000):
		var route: RefCounted = route_script.new() as RefCounted
		route.call("start", seed_value)
		for option: Dictionary in route.call("choices") as Array[Dictionary]:
			if str(option["id"]) == ROOM_ID:
				route.call("choose", ROOM_ID)
				return route.call("capture") as Dictionary
	return {}

## 骨肉不进普通池；计划概率、互斥与一局一次；路线跳转随快照重放。
func pure_cases() -> void:
	gs.call("reset_run")
	gs.set("kingslayer_unlocked", true)
	gs.set("skullshatterer_unlocked", true)
	check(load("res://scene/items/effect_catalog.gd").call("effect_label", "misha_bone_1") == "米莎·骨肉I", "effect label reads Misha series")
	check(int(load("res://scene/items/effect_catalog.gd").call("rarity", "misha_bone", 1)) == 2 and int(load("res://scene/items/effect_catalog.gd").call("rarity", "misha_bone", 2)) == 3 and int(load("res://scene/items/effect_catalog.gd").call("rarity", "misha_bone", 3)) == 4, "levels are blue, purple and gold")
	var drawn: bool = false
	for seed_value: int in range(300):
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = seed_value
		var request: Dictionary = {"chapter": 5, "stage": "final", "pool_type": "high_build", "size": 5, "role_effects": gs.call("effect_table"), "unlocked": gs.call("unlocked_roles"), "lv4_enabled": true, "protection": {}, "lv4_protection": {}, "starvation": {}}
		for id: Variant in (load("res://scene/items/effect_pool_engine.gd").call("generate", request, rng) as Dictionary).get("effect_ids", []):
			drawn = drawn or str(id).begins_with("misha_bone")
	check(not drawn, "the normal pool never draws the Misha series")
	check(bool(gs.call("grant_effect", "misha_bone_1")) and not bool(gs.call("grant_effect", "misha_bone_3")) and int(state.call("level")) == 1, "growth advances one level at a time")
	check(str(state.call("next_effect_id")) == "misha_bone_2", "the next offer is the next level")
	gs.call("grant_effect", "misha_bone_2")
	gs.call("grant_effect", "misha_bone_3")
	check(str(state.call("next_effect_id")).is_empty() and not bool(state.call("grow")), "a full series stops offering")
	gs.call("reset_run")
	check(int(state.call("level")) == 0 and not bool(state.call("taken")), "a new run clears Misha")
	var hits: int = 0
	for seed_value: int in range(2000):
		if str((seize.call("generate_plan", "c5_hard_1", "hard", true, false, false, seed_value * 7919) as Dictionary)["type"]) == "misha_seize":
			hits += 1
	check(hits > 380 and hits < 620, "an eligible room rolls about 25%% (%d/2000)" % hits)
	check(str((seize.call("generate_plan", "c5_hard_1", "hard", true, true, false, 1) as Dictionary)["reason"]) == "ineligible", "another interlude blocks the seizure")
	check(str((seize.call("generate_plan", "c5_hard_1", "hard", true, false, true, 1) as Dictionary)["reason"]) == "ineligible", "the seizure happens at most once per run")
	check(str((seize.call("generate_plan", "c5_boss", "boss", true, false, false, 1) as Dictionary)["reason"]) == "ineligible", "the Boss room never hosts the seizure")
	check(str((seize.call("generate_plan", "c5_hard_1", "hard", false, false, false, 1) as Dictionary)["reason"]) == "ineligible", "direct previews never host the seizure")
	var snapshot: Dictionary = route_snapshot()
	var route: RefCounted = route_script.new() as RefCounted
	check(not snapshot.is_empty() and bool(route.call("restore", snapshot)), "a formal route reaches the test room")
	route.call("jump_to_boss")
	var options: Array[Dictionary] = route.call("choices") as Array[Dictionary]
	check(options.size() == 1 and str(options[0]["id"]) == "c5_boss", "after the seizure the only exit is the Boss")
	check(bool(route.call("choose", "c5_boss")) and (route.call("choices") as Array[Dictionary]).is_empty(), "the Boss room has no further exits")
	var replay: RefCounted = route_script.new() as RefCounted
	check(bool(replay.call("restore", route.call("capture"))) and str((replay.call("current_room") as Dictionary).get("id", "")) == "c5_boss", "a jumped route replays from its snapshot")

## 进入正式路线上的真实门战房。
func enter() -> Node2D:
	gs.call("reset_run")
	for story: String in ["chapter5_start", "guide_floor5_route", "chapter5_misha_doubt", "chapter5_doctor_shadow", "chapter5_misha_choice", "chapter5_bomb", "guide_fortress", "guide_misha_seize", "guide_doctor_takeover"]:
		(gs.get("campaign_dialogue_seen") as Dictionary)[story] = true
	gs.set("kingslayer_unlocked", true)
	gs.set("skullshatterer_unlocked", true)
	gs.set("floor5_route_state", route_snapshot())
	check(change_scene_to_file(ROOM) == OK, "load the room")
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
		ui.set("level_intro_playing", false)
	room.process_mode = Node.PROCESS_MODE_INHERIT
	for index: int in range(10):
		await process_frame
	return room

## 等待若干物理帧的战斗时间。
func wait(seconds: float) -> void:
	await create_timer(seconds, true, true).timeout

## 取指定角色队员。
func member(room: Node2D, role: String) -> Node2D:
	for value: Variant in room.get_node("MainlineSquad").get("members") as Array:
		if str((value as Node).get("role_id")) == role:
			return value as Node2D
	return null

## 她当前播放的动作名。
func animation(misha: Node2D) -> String:
	return str((misha.get("_sprite") as AnimatedSprite2D).animation)

## 她与附近敌人身体圆的最大重叠深度，没有重叠时不大于零。
func overlap(misha: Node2D) -> float:
	var deepest: float = -INF
	var feet: Vector2 = misha.global_position + (misha.get_script() as Script).get_script_constant_map()["FOOT_OFFSET"] as Vector2
	for body: Dictionary in misha.get("_bodies") as Array[Dictionary]:
		deepest = maxf(deepest, float(body["gap"]) - feet.distance_to(body["center"] as Vector2))
	return deepest

## 把米莎放到某队员身边，避开路线行走时间。
func place(misha: Node2D, target: Node2D) -> void:
	misha.global_position = target.global_position + Vector2(10.0, 0.0)

## 不可选中、跟随碎骨；三级行为逐级解锁。
func companion_cases() -> void:
	var room: Node2D = await enter()
	var manager: Node = room.get_node("MainlineSquad")
	var misha: Node2D = manager.get("misha") as Node2D
	check(misha != null, "Misha joins on the formal route")
	if misha == null:
		return
	check(not misha.is_in_group(&"player") and not misha.is_in_group(&"enemy") and not misha.is_in_group(&"squad_member"), "Misha is in no targetable group")
	var battle: Node = room.get_node("WaveSpawner")
	battle.set("enabled", false)
	var skull: Node2D = member(room, "skullshatterer")
	var w: Node2D = member(room, "w")
	var king: Node2D = member(room, "kingslayer")
	misha.global_position = skull.global_position + Vector2(64.0, 0.0)
	await wait(1.6)
	check(misha.global_position.distance_to(skull.global_position) <= 40.0, "Misha walks back to Skullshatterer")
	w.call("force_down")
	place(misha, w)
	await wait(0.6)
	check(float(((manager.get("_rescue_states") as Dictionary).get(w.get_instance_id(), {"progress": 0.0}) as Dictionary)["progress"]) < 0.01, "at level zero Misha does not rescue")
	gs.call("grant_effect", "misha_bone_1")
	king.global_position = manager.call("_safe_spawn", w.global_position + Vector2(120.0, 0.0)) as Vector2
	skull.global_position = manager.call("_safe_spawn", w.global_position + Vector2(-80.0, 0.0)) as Vector2
	for ai: Node in manager.get("_ais") as Array:
		ai.set("enabled", false)
	await wait(1.0)
	var progress: float = float(((manager.get("_rescue_states") as Dictionary).get(w.get_instance_id(), {"progress": 0.0}) as Dictionary)["progress"])
	check(progress > 0.3 and progress < 0.65, "Misha rescues at half speed (%.2f in 1s)" % progress)
	skull.call("force_down")
	await wait(0.4)
	check(misha.get("_rescue_target") == w, "a rescue under way is not interrupted when Skullshatterer falls")
	check(animation(misha) == "rescue", "she kneels while reviving")
	await wait(6.5)
	check(w.get("is_downed") != true, "Misha finishes the rescue")
	check(misha.get("_rescue_target") == skull or skull.get("is_downed") != true or manager.call("rescue_helper", skull) != null, "she then goes to Skullshatterer unless a teammate stands beside them (w=%.0f king=%.0f)" % [w.global_position.distance_to(skull.global_position), king.global_position.distance_to(skull.global_position)])
	await wait(13.0)
	check(skull.get("is_downed") != true, "Misha revives Skullshatterer too")
	check(int(state.call("level")) == 1, "level holds")
	gs.call("grant_effect", "misha_bone_2")
	var leader: Node2D = (manager.get("members") as Array)[int(manager.get("controlled_index"))] as Node2D
	leader.call("take_damage", 1.0)
	leader.set("dev_invincible", true)
	leader.set("current_hp", 1.0)
	var pickup: Node2D = (load("res://scene/pickup.tscn") as PackedScene).instantiate() as Node2D
	pickup.set("config", load("res://resources/pickups/pickup_shield.tres"))
	room.add_child(pickup)
	pickup.global_position = leader.global_position + Vector2(90.0, 0.0)
	var shields: float = float(leader.get("shield_cells"))
	await wait(0.4)
	misha.global_position = pickup.global_position + Vector2(20.0, 0.0)
	await wait(1.0)
	check(not is_instance_valid(pickup) or misha.get("carried_config") != null or float(leader.get("shield_cells")) > shields, "Misha picks the drop up")
	await wait(3.0)
	check(float(leader.get("shield_cells")) > shields and misha.get("carried_config") == null, "she hands it to the controlled member")
	gs.call("grant_effect", "misha_bone_3")
	var enemy: Node2D = spawn_target(room, battle, misha)
	misha.set("_fire_left", 0.0)
	var grenades: Array[Node] = []
	for frame: int in range(30):
		await physics_frame
		grenades = get_nodes_in_group_safe(&"skull_grenade")
		if not grenades.is_empty():
			break
	check(not grenades.is_empty() and grenades[0].get("source") == skull, "Misha's grenade is credited to Skullshatterer")
	check(float(misha.get("_fire_left")) > 4.0, "the grenade has a long cooldown")
	check(animation(misha) == "aim", "she stands and raises the launcher to fire")
	check(is_instance_valid(enemy), "the target stayed valid")
	await avoid_case(misha, skull, enemy)
	battle.call("debug_clear_room")
	w.global_position = manager.call("_safe_spawn", king.global_position + Vector2(-90.0, 0.0)) as Vector2
	skull.global_position = manager.call("_safe_spawn", king.global_position + Vector2(90.0, 0.0)) as Vector2
	w.call("force_down")
	skull.call("force_down")
	misha.set("_rescue_target", null)
	place(misha, w)
	await wait(0.2)
	check(misha.get("_rescue_target") == skull, "an idle Misha goes to Skullshatterer first even when another member is closer")

## 站着时纵向呼吸，脚底不动。
func breath_case() -> void:
	var room: Node2D = await enter()
	room.get_node("WaveSpawner").set("enabled", false)
	var manager: Node = room.get_node("MainlineSquad")
	var misha: Node2D = manager.get("misha") as Node2D
	var skull: Node2D = member(room, "skullshatterer")
	var post: Vector2 = skull.global_position
	await wait(2.0)
	var sprite: AnimatedSprite2D = misha.get("_sprite") as AnimatedSprite2D
	var shortest: float = INF
	var tallest: float = 0.0
	var drift: float = 0.0
	for frame: int in range(70):
		skull.global_position = post
		misha.global_position = post + Vector2(16.0, 12.0)
		await physics_frame
		shortest = minf(shortest, sprite.scale.y)
		tallest = maxf(tallest, sprite.scale.y)
		drift = maxf(drift, absf(sprite.position.y + 32.0 * sprite.scale.y - 12.0))
	check(str(sprite.animation).begins_with("idle") and tallest - shortest > 0.015, "she breathes while standing (%s %.3f to %.3f)" % [sprite.animation, shortest, tallest])
	check(drift < 0.001 and is_equal_approx(sprite.scale.x, 0.365625), "breathing keeps her feet and width fixed")

## 敌人压上来就让开，挡路就绕开，全程不和敌人重叠。
func avoid_case(misha: Node2D, skull: Node2D, enemy: Node2D) -> void:
	await wait(0.6)
	for node: Node in get_nodes_in_group_safe(&"enemy"):
		(node as Node2D).set_physics_process(false)
		if node != enemy:
			(node as Node2D).global_position += Vector2(4000.0, 0.0)
	misha.global_position = enemy.global_position
	await wait(0.4)
	check(overlap(misha) <= 0.5, "she steps out from under an enemy (%.1f)" % overlap(misha))
	var between: Vector2 = skull.global_position + Vector2(60.0, 0.0)
	enemy.global_position = between
	misha.global_position = between + Vector2(60.0, 0.0)
	await physics_frame
	await physics_frame
	var deepest: float = -INF
	for frame: int in range(180):
		await physics_frame
		deepest = maxf(deepest, overlap(misha))
	check(deepest <= 0.5, "she walks around an enemy in her way (%.1f)" % deepest)
	check(misha.global_position.distance_to(skull.global_position) <= 40.0, "the detour still reaches Skullshatterer (%.0f)" % misha.global_position.distance_to(skull.global_position))

## 她头顶当前的字幕，没在说话时为空。
func caption(barks: Node, misha: Node2D) -> String:
	var label: Label = ((barks.get("_states") as Dictionary)[misha.get_instance_id()] as Dictionary)["label"] as Label
	return label.text if label.visible else ""

## 清掉字幕冷却，让下一句立刻能说。
func ready_to_speak(barks: Node, misha: Node2D) -> void:
	var line_state: Dictionary = (barks.get("_states") as Dictionary)[misha.get_instance_id()] as Dictionary
	line_state["cooldown"] = 0.0
	line_state["flavor_left"] = 0.0
	line_state["life"] = 0.0
	barks.set("_global_cooldown", 0.0)

## 等她说出这句：队友的喊话可能先占住全局冷却，这里逐帧放行，至多等1秒。
func wait_caption(barks: Node, misha: Node2D, text: String) -> void:
	for frame: int in range(60):
		if caption(barks, misha) == text:
			return
		barks.set("_global_cooldown", 0.0)
		await physics_frame

## 碎骨那句随米莎在场切换；她在战斗、倒地、救援、交付时各有台词。
func bark_case() -> void:
	var room: Node2D = await enter()
	var manager: Node = room.get_node("MainlineSquad")
	var battle: Node = room.get_node("WaveSpawner")
	battle.set("enabled", false)
	for ai: Node in manager.get("_ais") as Array:
		ai.set("enabled", false)
	var barks: Node = manager.get("_barks") as Node
	barks.call("set_enabled", true)
	var misha: Node2D = manager.get("misha") as Node2D
	var skull: Node2D = member(room, "skullshatterer")
	var w: Node2D = member(room, "w")
	var said: Dictionary = {}
	for index: int in range(80):
		said[str(barks.call("_attack_line", skull, index))] = true
	check(said.has("跟着我，米莎") and not said.has("等着我，米莎"), "with Misha beside them Skullshatterer says follow me")
	misha.set("_carrier", weakref(room))
	said.clear()
	for index: int in range(80):
		said[str(barks.call("_attack_line", skull, index))] = true
	check(said.has("等着我，米莎") and not said.has("跟着我，米莎"), "once she is taken the line goes back to wait for me")
	misha.set("_carrier", null)
	ready_to_speak(barks, misha)
	await wait(0.5)
	check(caption(barks, misha).is_empty(), "with no enemy near she stays quiet")
	spawn_target(room, battle, misha)
	ready_to_speak(barks, misha)
	await wait(0.5)
	check(str(caption(barks, misha)) in ["感染者，为何自相残杀", "这就是......战场", "我到底该相信谁"], "she mutters in battle (%s)" % caption(barks, misha))
	ready_to_speak(barks, misha)
	w.call("force_down")
	await wait_caption(barks, misha, "不要倒下")
	check(caption(barks, misha) == "不要倒下", "she calls out when a member falls (%s)" % caption(barks, misha))
	ready_to_speak(barks, misha)
	gs.call("grant_effect", "misha_bone_1")
	await wait_caption(barks, misha, "这次换我来救你们")
	check(caption(barks, misha) == "这次换我来救你们", "she speaks up when she grows (%s)" % caption(barks, misha))
	ready_to_speak(barks, misha)
	place(misha, w)
	await wait(0.3)
	check(caption(barks, misha) == "一定要撑住", "she encourages the member she revives (%s)" % caption(barks, misha))
	ready_to_speak(barks, misha)
	misha.emit_signal("supply_delivered")
	await wait(0.1)
	check(caption(barks, misha) == "我带来了补给，加油", "she announces a delivery (%s)" % caption(barks, misha))
	barks.call("bind_members", manager.get("members") as Array[Node2D])
	barks.call("set_enabled", true)
	ready_to_speak(barks, misha)
	misha.emit_signal("supply_delivered")
	await wait(0.1)
	check(caption(barks, misha) == "我带来了补给，加油", "rebinding the squad keeps her lines")

## 生成一个真实敌方编队，放到米莎身边当靶子。
func spawn_target(room: Node2D, battle: Node, misha: Node2D) -> Node2D:
	var unit: Node = battle.call("_spawn_unit", "c5_interlude_breach_column5", "enemy", misha.global_position + Vector2(50.0, 0.0), "", "", catalog.call("roster", "c5_interlude_breach_column5", 0), 7) as Node
	return (unit.call("alive_members") as Array)[0] as Node2D

## 组内节点快照。
func get_nodes_in_group_safe(group: StringName) -> Array[Node]:
	return get_nodes_in_group(group)

## 强制本房出现夺取并让小队出发。
func launch() -> Dictionary:
	seize.call("set_forced", {"room": ROOM_ID})
	var room: Node2D = await enter()
	var battle: Node = room.get_node("WaveSpawner")
	var task: Node = room.get_node_or_null("MishaSeize")
	check(task != null, "the forced seizure is installed")
	if task == null:
		return {}
	check(str(load("res://scene/chapter5/doctor_takeover.gd").call("plan_for", ROOM_ID, "normal", 6, true, str(room.get("loot_key"))).get("type", "")) == "none", "the takeover yields the room to the seizure")
	battle.set("_current_wave_index", 1)
	await wait(0.2)
	check(str(task.get("stage")) == "hunt", "the squad leaves on the second wave")
	var unit: Node = task.get("unit") as Node
	check(unit != null and (unit.call("alive_members") as Array).size() == 8, "the squad is a full eight")
	check(not bool(unit.get("network_march")), "the squad is not confined to the road network")
	return {"room": room, "battle": battle, "task": task, "unit": unit, "captain": task.get("captain"), "misha": room.get_node("MainlineSquad").get("misha")}

## 接触2秒掳走、减速、示警；击杀队长＝成功，搜刮列出成长。
func success_case() -> void:
	var live: Dictionary = await launch()
	if live.is_empty():
		return
	var captain: Node2D = live["captain"] as Node2D
	var misha: Node2D = live["misha"] as Node2D
	var task: Node = live["task"] as Node
	var speed: float = float(captain.get("config").get("move_speed"))
	misha.set_physics_process(false)
	captain.global_position = misha.global_position + Vector2(40.0, 0.0)
	await wait(0.4)
	captain.global_position = misha.global_position + Vector2(40.0, 0.0)
	check(float(task.get("contact")) < 0.2, "distance resets contact")
	captain.global_position = misha.global_position + Vector2(8.0, 0.0)
	await wait(1.2)
	check(str(task.get("stage")) == "hunt", "one second is not enough")
	captain.global_position = misha.global_position + Vector2(8.0, 0.0)
	await wait(1.2)
	check(str(task.get("stage")) == "carry", "two seconds of contact takes her")
	misha.set_physics_process(true)
	check(bool(misha.call("is_carried")), "Misha is carried")
	await wait(0.1)
	check(animation(misha) == "dragged", "she struggles while carried")
	check(is_equal_approx(float(captain.get("config").get("move_speed")), speed * 0.75), "the return speed is 75%")
	check(captain.is_in_group(&"offscreen_alert"), "the captain raises the off-screen alert")
	var room: Node2D = live["room"] as Node2D
	var indicators: Node = room.get_node("MainlineSquad").find_child("OffscreenIndicators", true, false)
	captain.global_position += Vector2(2000.0, 0.0)
	indicators.call("refresh")
	var alerted: bool = false
	for mark: Dictionary in indicators.get("marks") as Array[Dictionary]:
		alerted = alerted or bool(mark.get("alert", false))
	check(alerted, "an off-screen captain gets the enlarged triangle")
	captain.global_position -= Vector2(2000.0, 0.0)
	captain.call("take_bleed_damage", 9999.0)
	await wait(0.3)
	check(str(task.get("stage")) == "done" and str((task.get("plan") as Dictionary).get("state", "")) == "success", "killing the captain stops the seizure")
	check(not bool(misha.call("is_carried")) and not bool(state.call("taken")), "Misha is released")
	check(not ((live["unit"] as Node).call("alive_members") as Array).is_empty(), "the guards keep fighting")
	var battle: Node = live["battle"] as Node
	var key: String = str(room.get("loot_key"))
	battle.call("debug_clear_room")
	await wait(0.2)
	var growth: Dictionary = {}
	for item: Dictionary in rewards.call("items", key) as Array:
		if str(item["kind"]) == "misha_growth":
			growth = item
	check(not growth.is_empty(), "the loot lists one Misha growth")
	check(bool(rewards.call("claim_item", key, str(growth.get("id", "")))) and int(state.call("level")) == 1, "claiming it grows Misha")
	var options: Array[String] = []
	for item: Dictionary in rewards.call("items", key) as Array:
		if str(item["kind"]) == "effect" and bool(rewards.call("effect_available", key, str(item["id"]))):
			options.assign(rewards.call("effect_options", key, str(item["id"])) as Array)
			check(options.has("misha_bone_2"), "every effect choice carries the next Bone level")
			check(bool(rewards.call("claim_effect", key, str(item["id"]), "misha_bone_2")) and int(state.call("level")) == 2, "choosing it grows Misha")
			break
	check(not options.is_empty(), "the room offered an effect choice")

## 带回蓝门：全队与米莎消失，出口只通Boss。
func escape_case() -> void:
	var live: Dictionary = await launch()
	if live.is_empty():
		return
	var captain: Node2D = live["captain"] as Node2D
	var misha: Node2D = live["misha"] as Node2D
	var task: Node = live["task"] as Node
	var room: Node2D = live["room"] as Node2D
	var unit: Node = live["unit"] as Node
	captain.global_position = misha.global_position + Vector2(30.0, 0.0)
	for frame: int in range(240):
		await physics_frame
		if float(task.get("contact")) > 0.5:
			break
	check(float(task.get("contact")) > 0.5, "stepping aside does not break the captain's contact")
	task.set("contact", 1.99)
	captain.global_position = misha.global_position + Vector2(8.0, 0.0)
	await wait(0.2)
	check(str(task.get("stage")) == "carry", "the captain takes Misha")
	var point: Vector2 = task.get("_return_point") as Vector2
	captain.global_position = point
	await wait(0.3)
	check(str((task.get("plan") as Dictionary).get("state", "")) == "escaped", "reaching the gate ends the seizure")
	check(bool(state.call("taken")) and not is_instance_valid(misha), "Misha leaves for this run")
	check((unit.call("alive_members") as Array).is_empty(), "the whole squad vanishes with her")
	var manager: Node = room.get_node("MainlineSquad")
	check(manager.get("misha") == null, "the squad no longer holds Misha")
	room.call("_configure_exits")
	check(str(room.get_node("LevelGate").get("option_id")) == "c5_boss", "the next map is replaced by the Boss")
	check(int((gs.get("floor5_route_state") as Dictionary).get("boss_jump_depth", -1)) == 1, "the jump is saved with the route")
	var offers: Array[String] = ["w_attack_1"]
	state.call("append_offer", offers)
	check(offers.size() == 1, "a taken Misha is no longer offered")

## 依次运行。
func _run() -> void:
	gs = root.get_node("GameState")
	state = load("res://scene/squad/misha_state.gd") as Script
	seize = load("res://scene/chapter5/misha_seize.gd") as Script
	route_script = load("res://scene/chapter5/chapter5_route.gd") as Script
	rewards = load("res://scene/chapter4/chapter4_rewards.gd") as Script
	catalog = load("res://resources/config/chapter5_unit_catalog.gd") as Script
	load("res://scene/systems/battle_interlude.gd").call("set_forced", {"none": true})
	load("res://scene/chapter5/doctor_takeover.gd").call("set_forced", {"none": true})
	pure_cases()
	seize.call("set_forced", {"none": true})
	await breath_case()
	await bark_case()
	await companion_cases()
	await success_case()
	await escape_case()
	seize.call("set_forced", {})
	load("res://scene/systems/battle_interlude.gd").call("set_forced", {})
	load("res://scene/chapter5/doctor_takeover.gd").call("set_forced", {})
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
	print("MISHA_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
