## ===== 第五层十一房正式路线：保底、候选规则、重放存档、真实初始房选路与安全房/事件房/博士关底、魔剑百夫长事件 =====
## Run with Godot --headless --path . --script res://_tools/tests/chapter5/test_chapter5_route.gd
extends "res://_tools/tests/support/test_harness.gd"

const REQUIRED: Dictionary = {"shop": 1, "reward": 1, "event": 2, "normal": 1, "extreme": 1} ## 每条完整路线至少包含。
const SAFE: Array[String] = ["shop", "reward"]
var gs: Node ## GameState单例。
var events: Script = null ## 事件交易脚本；命令行预编译时不能静态引用依赖单例的类。
var seen: Dictionary = {} ## 候选形态覆盖：三选项、同类型、两个安全房。

## 单例就绪后运行。
func _initialize() -> void:
	_run.call_deferred()

## 注册表房间类型。
func tier_of(route: RefCounted, room_id: String) -> String:
	return str(((route.get("_rooms") as Dictionary).get(room_id, {}) as Dictionary).get("tier", ""))

## 检查一组候选：数量、互不重复、战斗/事件未走过、安全房至多两个、最早深度；最后一间选路房固定商店。
func check_options(route: RefCounted, options: Array[Dictionary]) -> void:
	var slot: int = int(route.get("depth")) + 1
	var count: int = int(route.call("room_count"))
	if slot == count - 1:
		check(options.size() == 1 and str(options[0]["id"]) == "c5_boss", "the last route room leads only to the Boss")
		return
	if slot == count - 2 and int(route.get("rules_version")) >= 2:
		check(options.size() == 1 and str(options[0]["tier"]) == "shop", "the room before the Boss is a fixed shop")
		return
	check(options.size() >= 2 and options.size() <= 3, "every exit offers two or three choices (depth %d got %d)" % [slot, options.size()])
	var ids: Dictionary = {}
	var tiers: Dictionary = {}
	var safe: int = 0
	for option: Dictionary in options:
		var id: String = str(option["id"])
		var tier: String = str(option["tier"])
		check(not ids.has(id), "one option set never repeats a room")
		ids[id] = true
		tiers[tier] = int(tiers.get(tier, 0)) + 1
		if tier in SAFE:
			safe += 1
		else:
			check(not (route.get("visited") as Array).has(id), "battle and event rooms never repeat on a route")
		if tier == "hard":
			check(slot >= 2, "hard maps start from depth two")
		if tier == "extreme":
			check(slot >= 4, "extreme maps start from depth four")
		check(slot >= int(option.get("min_depth", 0)), "a room never appears before its earliest depth: " + id)
		if tier == "event":
			seen[id] = true
	check(safe <= 2, "at most two safe corners per exit set")
	if options.size() == 3:
		seen["three"] = true
	if safe == 2:
		seen["two_safe"] = true
	for tier: Variant in tiers:
		if int(tiers[tier]) > 1:
			seen["same_tier"] = true

## 随机走完多条路线：每步候选合规、重放一致，终点满足全部保底。
func route_cases() -> void:
	for route_seed: int in range(1500):
		var route: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
		route.call("start", route_seed * 7919 + 13)
		var picker: RandomNumberGenerator = RandomNumberGenerator.new()
		picker.seed = route_seed
		check(int(route.call("room_count")) == 11, "new floor five routes have eleven rooms")
		while int(route.get("depth")) < int(route.call("room_count")) - 1:
			var options: Array[Dictionary] = route.call("choices")
			check_options(route, options)
			var again: Array[Dictionary] = route.call("choices")
			check(str(again) == str(options), "choices are stable for the same route state")
			if options.is_empty():
				break
			var replay: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
			check(bool(replay.call("restore", route.call("capture"))) and str(replay.call("choices")) == str(options), "a restored snapshot offers the same choices")
			check(bool(route.call("choose", str(options[picker.randi_range(0, options.size() - 1)]["id"]))), "an offered choice is accepted")
		var counts: Dictionary = {}
		var visited: Array = route.get("visited")
		check(visited.size() == 11 and str(visited[0]) == "c5_start" and str(visited.back()) == "c5_boss", "a finished route is start + nine rooms + Boss")
		for index: int in range(1, 10):
			var tier: String = tier_of(route, str(visited[index]))
			counts[tier] = int(counts.get(tier, 0)) + 1
		for tier: String in REQUIRED:
			check(int(counts.get(tier, 0)) >= int(REQUIRED[tier]), "route %d holds at least %d %s (got %s)" % [route_seed, int(REQUIRED[tier]), tier, str(counts)])
		check(tier_of(route, str(visited[9])) == "shop", "every route ends in a shop before the Boss")
		check(int(counts.get("shop", 0)) <= 2 and int(counts.get("reward", 0)) <= 2, "shops and rewards each stay within two per route")
	check(bool(seen.get("three", false)), "three-option exits occur")
	check(bool(seen.get("same_tier", false)), "an exit may offer the same type twice")
	check(bool(seen.get("two_safe", false)), "an exit may offer two safe corners")
	for event_id: String in ["c5_event_exchange", "c5_event_lottery", "c5_event_duel", "c5_event_drink", "c5_event_workshop"]:
		check(bool(seen.get(event_id, false)), "the floor five event pool offers " + event_id)
	var route: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
	route.call("start", 99)
	check(not bool(route.call("choose", "c5_boss")) and not bool(route.call("choose", "c5_start")), "rooms outside the offered set are rejected")
	var bad: Dictionary = route.call("capture")
	bad["visited"] = ["c5_normal_1"]
	check(not bool(route.call("restore", bad)), "a snapshot not starting at the start room is rejected")
	bad = route.call("capture")
	bad["floor"] = 4
	check(not bool(route.call("restore", bad)), "a floor-four snapshot never restores as floor five")

## 旧v1快照按原规则重放：最后一房不固定商店，v2新增事件不进候选，重放候选不变；v2快照仍按十二房重放。
func legacy_cases() -> void:
	var free_final: int = 0
	for route_seed: int in range(300):
		var route: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
		route.call("start", route_seed * 104729 + 7)
		route.set("rules_version", 1)
		var picker: RandomNumberGenerator = RandomNumberGenerator.new()
		picker.seed = route_seed
		while int(route.get("depth")) < 11:
			var options: Array[Dictionary] = route.call("choices")
			if options.is_empty():
				break
			for option: Dictionary in options:
				check(not str(option["id"]) in ["c5_event_drink", "c5_event_workshop"], "v1 routes never offer rooms introduced in v2")
			if int(route.get("depth")) + 1 == 10 and (options.size() != 1 or str(options[0]["tier"]) != "shop"):
				free_final += 1
			var snapshot: Dictionary = route.call("capture")
			check(int(snapshot.get("version", 0)) == 1, "a v1 route keeps saving as v1")
			var replay: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
			check(bool(replay.call("restore", snapshot)) and int(replay.get("rules_version")) == 1 and str(replay.call("choices")) == str(options), "a v1 snapshot replays with its original choices")
			route.call("choose", str(options[picker.randi_range(0, options.size() - 1)]["id"]))
	check(free_final > 0, "v1 routes keep a freely chosen last route room")
	var v2: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
	v2.call("start", 777)
	v2.set("rules_version", 2)
	check(int(v2.call("room_count")) == 12, "a v2 route keeps its twelve rooms")
	while int(v2.get("depth")) < 11:
		var options: Array[Dictionary] = v2.call("choices")
		if options.is_empty():
			break
		var replay: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
		check(bool(replay.call("restore", v2.call("capture"))) and int(replay.get("rules_version")) == 2 and str(replay.call("choices")) == str(options), "a v2 snapshot replays with its original twelve-room choices")
		v2.call("choose", str(options[0]["id"]))
	var finished: Array = v2.get("visited")
	check(finished.size() == 12 and str(finished.back()) == "c5_boss" and tier_of(v2, str(finished[10])) == "shop", "a v2 route still ends with its fixed shop at depth ten")

## 魔剑专属事件：开局持有魔剑的路线在事件候选中优先给出百夫长，未持有的路线从不出现；重放只认快照里的开局持有清单。
func centurion_route_cases() -> Dictionary:
	var reached: Dictionary = {}
	for route_seed: int in range(200):
		gs.set("collectibles", {})
		var plain: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
		plain.call("start", route_seed * 31 + 5)
		plain.call("open_collectible_gates")
		check((plain.get("held_gates") as Array).is_empty(), "a route started without the sword opens no gated room")
		var sworded: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
		sworded.call("start", route_seed * 31 + 5)
		gs.set("collectibles", {"C036": 1})
		sworded.call("open_collectible_gates")
		check(str(sworded.get("held_gates")) == str(["C036"]), "holding the sword at floor start opens the Centurion event")
		for route: RefCounted in [plain, sworded]:
			var picker: RandomNumberGenerator = RandomNumberGenerator.new()
			picker.seed = route_seed
			while int(route.get("depth")) < int(route.call("room_count")) - 1:
				var options: Array[Dictionary] = route.call("choices")
				if options.is_empty():
					break
				var has_event: bool = false
				var has_centurion: bool = false
				for option: Dictionary in options:
					has_event = has_event or str(option["tier"]) == "event"
					has_centurion = has_centurion or str(option["id"]) == "c5_event_centurion"
				if route == plain:
					check(not has_centurion, "the Centurion event never appears without the sword")
				elif not (route.get("visited") as Array).has("c5_event_centurion"):
					check(has_centurion == has_event, "an unvisited Centurion event leads every event offer while the sword was held")
				gs.set("collectibles", {})
				var replay: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
				check(bool(replay.call("restore", route.call("capture"))) and str(replay.call("choices")) == str(options), "replay keeps gated choices even after the sword is gone")
				var pick: String = str(options[picker.randi_range(0, options.size() - 1)]["id"])
				if has_centurion and reached.is_empty():
					pick = "c5_event_centurion"
				route.call("choose", pick)
				if pick == "c5_event_centurion" and reached.is_empty():
					reached = route.call("capture")
	gs.set("collectibles", {})
	return reached

## 百夫长事件房：留下魔剑全队回满且关底不驰援；交出魔剑失去藏品并记账；进房前魔剑已换走则直接结案。
func centurion_event_cases(snapshot: Dictionary) -> void:
	check(not snapshot.is_empty(), "some sworded route reaches the Centurion event")
	if snapshot.is_empty():
		return
	gs.call("reset_run")
	gs.set("kingslayer_unlocked", true)
	gs.set("collectibles", {"C036": 1})
	gs.set("floor5_route_state", snapshot)
	var room: Node2D = await enter("res://scene/chapter5/chapter5_event_centurion.tscn")
	var controller: Node = room.get_node_or_null("Chapter4Event")
	check(controller != null and str(controller.get("kind")) == "centurion" and not bool(room.get("standalone_preview")), "the Centurion event runs on the formal route")
	if controller == null:
		return
	check((controller.get("props") as Array).size() == 3, "the Centurion stands between two choices")
	check(str(controller.call("_description", "centurion:pledge")).contains("驰援") and str(controller.call("_description", "centurion:keep")).contains("回满"), "both choices explain their outcome")
	var manager: Node = room.get_node("MainlineSquad")
	for member: Node in manager.get("members") as Array:
		member.set("current_hp", 1.0)
	check(bool(controller.call("_execute_expansion", "centurion:keep")), "keeping the sword resolves the event")
	var healed: bool = true
	for member: Node in manager.get("members") as Array:
		healed = healed and is_equal_approx(float(member.get("current_hp")), float(member.call("get_max_health")))
	check(healed, "keeping the sword fully heals the squad")
	check(int((gs.get("collectibles") as Dictionary).get("C036", 0)) == 1 and not bool(events.call("centurion_pledged")), "keeping the sword keeps it and the Centurion stays away")
	check(bool(room.get("room_cleared")) and (controller.get("props") as Array).size() == 1, "the event closes and opens its exits")
	check(not events.call("centurion_choose", str(controller.get("key")), true, [], 5), "the event resolves only once")
	check(events.call("centurion_choose", "test:centurion", true, [], 5) and not (gs.get("collectibles") as Dictionary).has("C036") and bool(events.call("centurion_pledged")), "handing over the sword removes it and pledges the Centurion")
	check(not events.call("centurion_choose", "test:centurion_empty", false, [], 5), "without the sword there is nothing to choose")
	gs.call("reset_run")
	gs.set("floor5_route_state", snapshot)
	room = await enter("res://scene/chapter5/chapter5_event_centurion.tscn")
	controller = room.get_node_or_null("Chapter4Event")
	for frame: int in range(10):
		await process_frame
	check(controller != null and (controller.get("props") as Array).size() == 1 and bool(room.get("room_cleared")), "a route whose sword was traded away finds the Centurion silent and the exits open")

## 切到真实场景，等队伍初始化完成后关闭标题与剧情锁。
func enter(path: String) -> Node2D:
	check(change_scene_to_file(path) == OK, "load " + path)
	await scene_changed
	var room: Node2D = current_scene as Node2D
	for index: int in range(12):
		await process_frame
	var manager: Node = room.get_node_or_null("MainlineSquad")
	if manager != null:
		manager.set("cinematic", false)
		manager.set("failed", false)
	var ui: Node = room.get_node_or_null("UI")
	if ui != null:
		ui.set("level_intro_playing", false)
	## 标题动画期间房间被停用；跳过动画时同样恢复，出口与物理才会响应。
	room.process_mode = Node.PROCESS_MODE_INHERIT
	for index: int in range(20):
		await process_frame
	return room

## 主控走进出口，等换到对应场景。
func walk_into(room: Node2D, gate: Node2D) -> Node2D:
	var path: String = str(gate.get("next_level_path"))
	var manager: Node = room.get_node("MainlineSquad")
	var leader: Node2D = (manager.get("members") as Array)[int(manager.get("controlled_index"))] as Node2D
	leader.global_position = gate.global_position
	for frame: int in range(300):
		if current_scene != null and current_scene != room and current_scene.scene_file_path == path:
			break
		await process_frame
	for index: int in range(20):
		await process_frame
	var next: Node2D = current_scene as Node2D
	var manager_next: Node = next.get_node_or_null("MainlineSquad")
	if manager_next != null:
		manager_next.set("cinematic", false)
	return next

## 已开启的出口与候选一一对应；三项时用上第三个出口。
func check_exits(room: Node2D, options: Array[Dictionary], label: String) -> void:
	var active: int = 0
	for name: String in ["LevelGate", "LevelGateRight", "LevelGateMid"]:
		var gate: Node = room.get_node_or_null(name)
		if gate != null and bool(gate.get("gate_active")):
			check(active < options.size() and str(gate.get("option_id")) == str(options[active]["id"]), label + " exit order matches the route choices")
			active += 1
	check(active == options.size(), label + " opens one exit per choice (%d/%d)" % [active, options.size()])

## 找一条能先进入指定类型（或指定房间）的路线快照（按候选前进，命中即停）。
func route_reaching(tier: String, room_id: String = "") -> Dictionary:
	for route_seed: int in range(400):
		var route: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
		route.call("start", 5000 + route_seed)
		while int(route.get("depth")) < 10:
			var options: Array[Dictionary] = route.call("choices")
			var pick: String = str(options[0]["id"])
			for option: Dictionary in options:
				if str(option["tier"]) == tier and (room_id.is_empty() or str(option["id"]) == room_id):
					pick = str(option["id"])
			route.call("choose", pick)
			if tier_of(route, pick) == tier and (room_id.is_empty() or pick == room_id):
				return route.call("capture")
	return {}

## 初始房选路→第一间房；安全房与事件房在正式路线上开门；博士关底真实开战，博士生命归零后开放中央蓝门。
func live_cases() -> void:
	gs.call("reset_run")
	for story: String in ["chapter5_start", "guide_floor5_route", "chapter5_misha_doubt", "chapter5_doctor_shadow", "chapter5_misha_choice", "chapter5_bomb", "guide_fortress", "guide_misha_seize", "guide_doctor_takeover"]:
		(gs.get("campaign_dialogue_seen") as Dictionary)[story] = true
	gs.set("kingslayer_unlocked", true)
	gs.set("skullshatterer_unlocked", true)
	var room: Node2D = await enter("res://scene/chapter5/chapter5_start.tscn")
	for frame: int in range(120):
		if bool(room.get_node("LevelGate").get("gate_active")):
			break
		await process_frame
	var route: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
	check(bool(route.call("restore", gs.get("floor5_route_state"))) and int(route.get("depth")) == 0, "start room creates the floor five route at depth zero")
	var options: Array[Dictionary] = route.call("choices")
	check_exits(room, options, "start room")
	var gate: Node2D = room.get_node("LevelGate") as Node2D
	var chosen: String = str(gate.get("option_id"))
	room = await walk_into(room, gate)
	check(str(room.get("room_id")) == chosen and not bool(room.get("standalone_preview")), "start exit enters the chosen room on the route")
	check(int(gs.get("current_level_index")) == 37 and int((gs.get("floor5_route_state") as Dictionary).get("depth", -1)) == 1, "route depth and level index advance once")
	gs.call("capture_room_checkpoint", 5.0, 0.0)
	var entry_state: Dictionary = (gs.get("floor5_route_state") as Dictionary).duplicate(true)
	gs.set("floor5_route_state", {})
	gs.call("restore_room_checkpoint")
	check(str(gs.get("floor5_route_state")) == str(entry_state), "room retry restores the floor five route snapshot")
	for target: Array in [["shop", ""], ["reward", ""], ["event", "c5_event_duel"], ["event", "c5_event_drink"], ["event", "c5_event_workshop"]]:
		var tier: String = str(target[0])
		var snapshot: Dictionary = route_reaching(tier, str(target[1]))
		check(not snapshot.is_empty(), "some route reaches a %s room %s" % [tier, str(target[1])])
		if snapshot.is_empty():
			continue
		gs.set("floor5_route_state", snapshot)
		var probe: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
		probe.call("restore", snapshot)
		var current: Dictionary = probe.call("current_room")
		room = await enter(str(current["scene_path"]))
		check(not bool(room.get("standalone_preview")) and str(room.get("room_id")) == str(current["id"]), tier + " room runs on the formal route")
		if tier == "shop":
			check(room.get("shop_ui") != null, "floor five shop opens its trade counter")
		if tier == "event":
			var controller: Node = room.get_node_or_null("Chapter4Event")
			check(controller != null and str(controller.get("kind")) == str(current["id"]).trim_prefix("c5_event_") and int(controller.get("chapter")) == 5, "floor five event keeps its kind and floor")
			check(not (controller.get("props") as Array).is_empty(), "floor five event builds its physical choices")
			if str(controller.get("kind")) in ["lottery", "exchange", "duel", "workshop"]:
				for frame: int in range(10):
					await process_frame
			if str(controller.get("kind")) == "drink":
				check(bool(controller.call("_execute_expansion", "drink:1")) and bool((gs.get("chapter4_events") as Dictionary).get(str(room.get("loot_key")), {}).get("resolved", false)), "floor five drink machine resolves a choice")
		if tier == "reward":
			var loot: Node = room.get_node_or_null("Chapter4LootUI")
			for frame: int in range(60):
				if loot != null and not bool(loot.get("presentation_busy")):
					break
				await process_frame
			if loot != null:
				loot.call("close_loot")
		for frame: int in range(30):
			if bool(room.get("room_cleared")):
				break
			await process_frame
		check(bool(room.get("room_cleared")), tier + " room opens its exits")
		check_exits(room, probe.call("choices"), tier + " room")
		paused = false
	var final: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
	final.call("start", 4242)
	while int(final.get("depth")) < int(final.call("room_count")) - 1:
		final.call("choose", str((final.call("choices") as Array)[0]["id"]))
	gs.set("floor5_route_state", final.call("capture"))
	room = await enter("res://scene/chapter5/chapter5_boss.tscn")
	check(not bool(room.get("standalone_preview")) and str(room.get("room_id")) == "c5_boss", "Boss arena runs as the route's last room")
	check(Vector2i(room.get("map_size")) == Vector2i(72, 50), "Boss arena matches the floor four Boss hall size")
	var tall: Array[String] = []
	var blue: int = 0
	var red: int = 0
	for door: Node in room.get("door_list"):
		if int(door.get("door_rows")) > 1:
			tall.append(str(door.get("gate_id")))
			check(int(door.get("door_columns")) == 2 and int(door.get("door_rows")) == 10, "Boss tall gates keep the authored two-column, ten-row footprint")
		if bool(door.get("initial_blue")):
			blue += 1
		else:
			red += 1
	check(blue == 7 and red == 3 and tall.has("Blue6") and tall.has("Red2") and tall.size() == 2, "Boss arena has 6+1 blue and 2+1 red gates with the two tall doors (%s)" % str(tall))
	check(room.find_child("Chapter4Placeholder", true, false) == null and not bool(room.get("reward_room")), "the Boss arena is a real battle, not a placeholder")
	var briefing: Node = room.get_node_or_null("CampaignDialogue")
	check(briefing != null and room.process_mode == Node.PROCESS_MODE_DISABLED, "the Boss arena opens with the doctor briefing dialogue and freezes the room")
	if briefing != null:
		briefing.call("_on_dialogue_finished")
	for frame: int in range(4):
		await process_frame
	check(bool((gs.get("campaign_dialogue_seen") as Dictionary).get("chapter5_doctor_intro", false)) and room.process_mode != Node.PROCESS_MODE_DISABLED, "the briefing completes once and releases the room")
	var battle: Node = room.get_node("WaveSpawner")
	if int(battle.get("_current_wave_index")) < 0:
		battle.call("_start_next_wave")
	var doctor: Node = battle.get("doctor") as Node
	check(doctor != null and not bool(doctor.get("active")), "the doctor waits out the opening delay instead of deploying on frame zero")
	var guard: int = 0
	while float(battle.get("battle_time")) < float(battle.get("opening_hostile_delay")) + 0.1 and guard < 2000:
		await process_frame
		guard += 1
	check(doctor != null and bool(doctor.get("active")), "the doctor commands once the opening delay has passed")
	battle.call("request_centurion", "two_gates")
	check(not bool((doctor.get("ledger") as Object).get("centurion_requested")), "without handing over the sword the Centurion never joins the formal doctor battle")
	(gs.get("chapter4_events") as Dictionary)["run:centurion"] = {"pledged": true}
	battle.call("request_centurion", "two_gates")
	check(bool((doctor.get("ledger") as Object).get("centurion_requested")), "handing over the sword lets the Centurion join the doctor battle")
	for door: Node in room.get("door_list"):
		var serial: int = 700000 + door.get_instance_id() % 1000 * 100
		while bool(door.get("initial_blue")) and not bool(door.get("captured")):
			serial += 1
			door.call("accept_support", serial)
	for frame: int in range(6):
		await process_frame
	check(bool(battle.get("completed")) and str(battle.get("completion_reason")) == "doctor", "seven first captures defeat the doctor and end the battle")
	var ending: Node = null
	for frame: int in range(600):
		ending = room.get_node_or_null("Chapter4Finale")
		var outro: Node = room.get_node_or_null("CampaignDialogue")
		if outro != null:
			outro.call("_on_dialogue_finished")
		if ending != null and str(ending.get("phase")) == "gate":
			break
		await process_frame
	check(ending != null and str(ending.get("phase")) == "gate" and room.find_child("ToBeContinued", true, false) == null, "defeating the doctor opens the central gate without TO BE CONTINUED")

## 依次运行，退出前释放音频与暂停。
func _run() -> void:
	gs = root.get_node("GameState")
	events = load("res://scene/events/event_transactions.gd") as Script
	route_cases()
	legacy_cases()
	await centurion_event_cases(centurion_route_cases())
	paused = false
	await live_cases()
	paused = false
	if current_scene != null:
		current_scene.queue_free()
	await process_frame
	gs.call("reset_run")
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2, true, false, true).timeout
	print("CHAPTER5_ROUTE: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
