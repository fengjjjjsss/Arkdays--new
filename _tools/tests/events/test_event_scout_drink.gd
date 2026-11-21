## ===== 饮料机与先行一步：投放层段、真实事件房、离队换主控与本层Boss战前归队（含随机关底与旧账目兼容） =====
extends "res://_tools/tests/support/test_harness.gd"

const NEW_EARLY_EVENTS: Array[String] = ["floor2_event_drink", "chapter3_event_drink", "chapter3_event_scout"] ## v6新增早层事件。
var gs: Node ## GameState单例。
var room: Node2D ## 当前真实房间。
var controller: Node ## 当前事件控制器，初始房为null。
var transactions: Script ## 运行时加载，避免命令行入口提前编译依赖链。
var rewards: Script ## 搜刮账本读取入口。

## 单例就绪后运行。
func _initialize() -> void:
	_run.call_deferred()

## 切到真实场景，等队伍初始化完成后关闭标题与剧情锁。
func enter(path: String) -> void:
	check(change_scene_to_file(path) == OK, "load " + path)
	await scene_changed
	room = current_scene as Node2D
	for index: int in range(12):
		await process_frame
	var manager: Node = room.get_node_or_null("MainlineSquad")
	if manager != null:
		manager.set("cinematic", false)
		manager.set("failed", false)
	room.get_node("UI").set("level_intro_playing", false)
	for index: int in range(8):
		await process_frame
	controller = room.get_node_or_null("Chapter4Event")

## 当前在场队员的归一角色名。
func roles() -> Array[String]:
	var result: Array[String] = []
	for member: Node in room.get_node("MainlineSquad").get("members"):
		result.append(str(gs.call("normalize_role", str(member.get("role_id")))))
	return result

## 与真实物件交互两次，确认前不会执行选择。
func choose(action: String) -> void:
	for entry: Dictionary in controller.get("props"):
		if str(entry["action"]) != action:
			continue
		var actor: Node2D = controller.call("controlled_actor") as Node2D
		actor.global_position = (entry["node"] as Node2D).global_position + Vector2(0, 20)
		controller.call("_process", 0.0)
		check(bool(controller.call("try_interact")), "first physical key " + action)
		check(bool(controller.call("try_interact")), "confirm physical key " + action)
		return
	check(false, "physical choice exists " + action)

## 新事件只进入新版本路线；先行一步只在三、四层后段候选中出现。
func route_cases() -> void:
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(EarlyFloorRoute.REGISTRY))
	var minimum: Dictionary = {}
	for row: Dictionary in registry["rooms"]:
		if row.has("min_depth"):
			minimum[str(row["id"])] = int(row["min_depth"])
	var early_seen: Dictionary = {}
	for route_seed: int in range(256):
		for floor_number: int in [2, 3]:
			for version: int in [5, 6]:
				var route: EarlyFloorRoute = EarlyFloorRoute.new()
				route.start(floor_number, route_seed, true, version)
				for index: int in range(route.room_count()):
					var options: Array[Dictionary] = route.choices()
					for option: Dictionary in options:
						var id: String = str(option["id"])
						if version < 6:
							check(not NEW_EARLY_EVENTS.has(id), "v5 routes never offer new events")
						elif NEW_EARLY_EVENTS.has(id):
							early_seen[id] = true
						if minimum.has(id):
							check(route.visited.size() >= int(minimum[id]), "scout only offered in floor back half")
					if not options.is_empty():
						route.choose(str(options[route_seed % options.size()]["id"]))
	check(early_seen.size() == NEW_EARLY_EVENTS.size(), "drink on floors two/three and scout on floor three reachable")
	var fourth_seen: bool = false
	for route_seed: int in range(512):
		for version: int in [7, 8]:
			var route: Chapter4Route = Chapter4Route.new()
			route.start(route_seed, false, true, version)
			var options: Array[Dictionary] = route.choices()
			while not options.is_empty():
				for option: Dictionary in options:
					if str(option["id"]) == "event_scout":
						check(version >= 8, "v7 fourth-floor routes never offer scout")
						check(route.depth + 1 >= 4, "fourth-floor scout only offered in back half")
						fourth_seen = true
				check(route.choose(str(options[route_seed % options.size()]["id"])), "offered fourth-floor choice accepted")
				options = route.choices()
	check(fourth_seen, "fourth-floor scout reachable")

## 三个饮料各自结算一次：主控上限+1回满、全队回血、全队回盾。
func drink_cases() -> void:
	for option: int in range(3):
		gs.call("reset_run")
		gs.set("kingslayer_unlocked", true)
		await enter("res://scene/events/floor2_event_drink.tscn")
		check(controller != null and str(controller.get("kind")) == "drink", "drink controller installed")
		room.process_mode = Node.PROCESS_MODE_DISABLED
		var manager: Node = room.get_node("MainlineSquad")
		var members: Array = manager.get("members")
		var controlled_index: int = int(manager.get("controlled_index"))
		var controlled: Node2D = members[controlled_index] as Node2D
		var other: Node2D = members[1 - controlled_index] as Node2D
		for member: Node2D in members:
			member.set("current_hp", 1.0)
			member.set("shield_cells", 0.0)
		var base_max: int = int(controlled.call("get_max_health"))
		check(str(controller.call("_description", "drink:%d" % option)).length() > 4, "drink choice explains its effect")
		await choose("drink:%d" % option)
		var key: String = str(controller.get("key"))
		check(bool(transactions.call("state", key)["resolved"]) and bool(room.get("room_cleared")), "one drink resolves the room and opens exits")
		if option == 0:
			check(int(controlled.call("get_max_health")) == base_max + 1 and float(controlled.get("current_hp")) == float(base_max + 1), "controlled max hp +1 and full heal")
			check(float(other.get("current_hp")) == 1.0, "teammate untouched by controlled drink")
			check((gs.call("export_run_state")["role_max_health_bonus"] as Dictionary).has(str(gs.call("role_of", controlled))), "max hp bonus saved with run")
		elif option == 1:
			check(float(controlled.get("current_hp")) == 2.0 and float(other.get("current_hp")) == 2.0, "every member heals one")
		else:
			check(float(controlled.get("shield_cells")) == 2.0 and float(other.get("shield_cells")) == 2.0, "every member gains two shields")
		check(not bool(transactions.call("choose_drink", key, (option + 1) % 3, members, controlled, 2)), "machine cannot be used twice")
		check((controller.get("props") as Array).size() == 1, "drink choices removed after use")

## 当前主控先行：像倒地一样换主控，后续普通房间不在场，本层Boss战前归队并带回藏品与效果选择。
func scout_cases() -> void:
	gs.call("reset_run")
	gs.set("kingslayer_unlocked", true)
	gs.set("skullshatterer_unlocked", true)
	gs.set("squad_controlled_role", "kingslayer")
	await enter("res://scene/events/chapter3_event_scout.tscn")
	room.process_mode = Node.PROCESS_MODE_DISABLED
	check(roles().size() == 3 and str(gs.get("squad_controlled_role")) == "kingslayer", "trio enters scout event with kingslayer in control")
	check(str(controller.call("_description", "scout:kingslayer")).contains("主控"), "controlled departure explains control handoff")
	check(str(controller.call("_description", "scout:kingslayer")).contains("Boss战前"), "departure explains return before this floor boss")
	var original: Node2D = room.get_node("Kingslayer") as Node2D
	original.set("current_hp", 1.5)
	original.set("shield_cells", 1.0)
	await choose("scout:kingslayer")
	var manager: Node = room.get_node("MainlineSquad")
	var members: Array = manager.get("members")
	check(members.size() == 2 and not roles().has("kingslayer"), "kingslayer leaves the squad")
	check(str(gs.get("squad_controlled_role")) != "kingslayer" and not bool(members[int(manager.get("controlled_index"))].get("is_downed")), "control hands off to a standing member")
	var parked: Node2D = room.get_node("Kingslayer") as Node2D
	check(not parked.visible and not parked.is_in_group(&"player") and parked.process_mode == Node.PROCESS_MODE_DISABLED, "departed member fully removed from play")
	check(str(gs.call("scout_away_role")) == "kingslayer" and (gs.get("squad_member_states") as Dictionary).has("kingslayer"), "ledger records departure and keeps carry state")
	check(bool(room.get("room_cleared")) and (controller.get("props") as Array).size() == 1, "departure resolves the event")
	check(not bool(transactions.call("scout_depart", "test:second", "w", 3)), "only one member away at a time")
	await enter("res://scene/events/chapter3_event_drink.tscn")
	check(roles().size() == 2 and not roles().has("kingslayer"), "member stays away in later rooms")
	check(not room.get_node("Kingslayer").is_in_group(&"player"), "away member parked again after room change")
	await enter("res://scene/chapter3/chapter3_heart.tscn")
	check(roles().size() == 3 and roles().has("kingslayer"), "member returns before the same floor boss")
	check(is_equal_approx(float(room.get_node("Kingslayer").get("current_hp")), 1.5) and is_equal_approx(float(room.get_node("Kingslayer").get("shield_cells")), 1.0), "return preserves departure health and shield")
	check(int(room.get_node("WaveSpawner").get("_current_wave_index")) < 0, "boss waves wait until return loot is closed")
	check(str(gs.call("scout_away_role")).is_empty(), "ledger closed on return")
	for frame: int in range(20):
		await process_frame
	check(room.get_node_or_null("ScoutLootUI") != null, "return room presents scout loot")
	var items: Array = rewards.call("items", "scout:boss:3")
	var effect_id: String = ""
	var collectible: bool = false
	for item: Dictionary in items:
		collectible = collectible or str(item["kind"]) == "collectible"
		if str(item["kind"]) == "effect":
			effect_id = str(item["id"])
			check(int(item["size"]) == 3, "returned effect choice is three-pick")
	check(collectible and not effect_id.is_empty(), "return brings a collectible and an effect choice")
	var options: Array = rewards.call("effect_options", "scout:boss:3", effect_id)
	check(options.size() > 0 and options.size() <= 3, "effect choice generates real candidates")
	var count: int = items.size()
	(room.get_node("ScoutLootUI") as Node).call("close_loot")
	paused = false
	await enter("res://scene/chapter3/chapter3_heart.tscn")
	check((rewards.call("items", "scout:boss:3") as Array).size() == count and roles().size() == 3, "re-entering the boss room never regrants")
	if room.has_node("ScoutLootUI"):
		room.get_node("ScoutLootUI").call("close_loot")
	paused = false

## W也能先行：第四层离队，本层Boss战前归队并先处理带回奖励。
func w_scout_case() -> void:
	gs.call("reset_run")
	gs.set("kingslayer_unlocked", true)
	gs.set("skullshatterer_unlocked", true)
	gs.set("squad_controlled_role", "w")
	await enter("res://scene/chapter4/chapter4_event_scout.tscn")
	room.process_mode = Node.PROCESS_MODE_DISABLED
	check(controller != null and int(controller.get("chapter")) == 4, "fourth-floor scout uses floor four rules")
	var offered: Array[String] = []
	for entry: Dictionary in controller.get("props"):
		offered.append(str(entry["action"]))
	check(offered.has("scout:w") and offered.has("scout:kingslayer") and not offered.has("scout:skullshatterer") and offered.has("scout_stay"), "fourth-floor scout never offers Skullshatterer: " + str(offered))
	check(not bool(transactions.call("scout_role_allowed", "skullshatterer", 4)) and bool(transactions.call("scout_role_allowed", "skullshatterer", 3)) and bool(transactions.call("scout_role_allowed", "skullshatterer", 2)), "Skullshatterer is excluded only from chapter 4 content")
	check(not bool(transactions.call("scout_depart", "test:skull4", "skullshatterer", 4)) and str(gs.call("scout_away_role")).is_empty(), "the ledger also refuses Skullshatterer on floor four")
	await choose("scout:w")
	check(roles().size() == 2 and not roles().has("w") and str(gs.get("squad_controlled_role")) != "w", "W leaves and control moves on")
	var w: Node2D = room.get_node("Player") as Node2D
	check(not w.visible and not w.is_in_group(&"player"), "W node stays parked")
	(gs.get("campaign_dialogue_seen") as Dictionary)["chapter4_boss_intro"] = true
	await enter("res://scene/chapter4/chapter4_boss.tscn")
	check(roles().size() == 3 and roles().has("w"), "W returns before the floor four boss")
	check((gs.get("chapter4_loot") as Dictionary).has("scout:boss:4") and room.get_node_or_null("ScoutLootUI") != null, "floor four boss entry presents scout loot")
	check(int(room.get_node("WaveSpawner").get("_current_wave_index")) < 0, "floor four boss waits for return rewards")
	var loot_ui: Node = room.get_node_or_null("ScoutLootUI")
	if loot_ui != null:
		loot_ui.call("close_loot")
	paused = false
	for frame: int in range(5):
		await process_frame
	check(int(room.get_node("WaveSpawner").get("_current_wave_index")) >= 0, "closing return loot allows the boss encounter to begin")

## 战斗模式在本层关底前归队：第二层三种随机Boss与第三层两种Boss共用正确的层号与奖励。
func battle_scout_case() -> void:
	gs.call("reset_run")
	gs.set("run_mode", "battle")
	gs.set("kingslayer_unlocked", true)
	gs.set("skullshatterer_unlocked", true)
	gs.set("squad_controlled_role", "w")
	var run_mode: Script = load("res://scene/systems/run_mode.gd")
	await enter(str(run_mode.call("scene_for", "res://scene/events/chapter3_event_scout.tscn")))
	room.process_mode = Node.PROCESS_MODE_DISABLED
	await choose("scout:kingslayer")
	var ledger: Dictionary = (gs.get("chapter4_events") as Dictionary).get("run:scout", {}) as Dictionary
	check(int(ledger.get("return_floor", 0)) == 2, "battle layer two scout returns before its own boss")
	for path: String in ["res://scene/battle/layer2/layer2_heart.tscn", "res://scene/battle/layer2/layer2_sentinel.tscn", "res://scene/battle/layer2/layer2_piercer.tscn"]:
		check(bool(transactions.call("scout_returns_here", path)), "each layer two random boss accepts the scout: " + path)
	paused = false
	await enter("res://scene/battle/layer2/layer2_sentinel.tscn")
	check(roles().size() == 3 and roles().has("kingslayer"), "member returns before the layer two sentinel boss")
	check(str(gs.call("scout_away_role")).is_empty(), "battle ledger closed on return")
	for frame: int in range(20):
		await process_frame
	check(room.get_node_or_null("ScoutLootUI") != null, "random boss entry presents scout loot")
	var collectible: bool = false
	for item: Dictionary in rewards.call("items", "scout:boss:2"):
		collectible = collectible or str(item["kind"]) == "collectible"
	check(collectible and int((gs.get("chapter4_loot") as Dictionary)["scout:boss:2"].get("chapter", 0)) == 2, "layer two return loot follows layer two")
	var loot_ui: Node = room.get_node_or_null("ScoutLootUI")
	if loot_ui != null:
		loot_ui.call("close_loot")
	paused = false
	await enter("res://scene/battle/layer3/layer3_event_scout.tscn")
	room.process_mode = Node.PROCESS_MODE_DISABLED
	check(controller != null and str(controller.get("kind")) == "scout" and int(controller.get("chapter")) == 2, "layer three scout room uses layer three content")
	await choose("scout:skullshatterer")
	ledger = (gs.get("chapter4_events") as Dictionary).get("run:scout", {}) as Dictionary
	check(int(ledger.get("return_floor", 0)) == 3, "layer three scout returns on layer three")
	for path: String in ["res://scene/battle/layer3/layer3_boss_penguin.tscn", "res://scene/battle/layer3/layer3_boss_volcano.tscn"]:
		check(bool(transactions.call("scout_returns_here", path)), "each layer three boss accepts scout: " + path)
	await enter("res://scene/battle/layer3/layer3_boss_volcano.tscn")
	check(roles().size() == 3 and roles().has("skull"), "Skull returns before the layer three volcano boss")
	check(room.has_node("ScoutLootUI") and int(room.get_node("WaveSpawner").get("_current_wave_index")) < 0, "layer three boss also waits for return loot")
	room.get_node("ScoutLootUI").call("close_loot")
	paused = false
	for frame: int in range(4):
		await process_frame
	var seen: bool = false
	var route_script: Script = load("res://scene/battle/layer3/layer3_route.gd")
	for route_seed: int in range(256):
		var route: RefCounted = route_script.new()
		route.call("start", route_seed)
		var options: Array = route.call("choices")
		while not options.is_empty():
			for option: Dictionary in options:
				if str(option["id"]) == "l3_event_scout":
					check(int(route.get("depth")) + 1 >= 4, "layer three scout only offered in back half")
					seen = true
			if not bool(route.call("choose", str(options[route_seed % options.size()]["id"]))):
				break
			options = route.call("choices")
	check(seen, "layer three scout reachable")
	paused = false
	gs.set("run_mode", "story")

## 旧中断局还在原层时提前到Boss归队；已经跨层时沿用原初始房兜底，不遗失队员或重发奖励。
func legacy_scout_cases() -> void:
	gs.call("reset_run")
	var events: Dictionary = gs.get("chapter4_events") as Dictionary
	events["run:scout"] = {"role": "kingslayer", "return_floor": 4, "returned": false, "seed": 7}
	check(bool(transactions.call("scout_returns_here", "res://scene/chapter3/chapter3_heart.tscn")), "old scout ledger migrates to its own boss")
	check(bool(transactions.call("scout_returns_here", "res://scene/chapter4/chapter4_start.tscn")), "old ledger already across floor can still return at old start")
	var key: String = str(transactions.call("scout_return", "res://scene/chapter3/chapter3_heart.tscn"))
	check(key == "scout:boss:3" and str(gs.call("scout_away_role")).is_empty(), "old boss return uses the original floor reward")
	check(str(transactions.call("scout_return", "res://scene/chapter3/chapter3_heart.tscn")).is_empty(), "returned legacy ledger cannot grant twice")
	gs.call("reset_run")
	events = gs.get("chapter4_events") as Dictionary
	events["run:scout"] = {"role": "w", "return_floor": 5, "returned": false, "seed": 8}
	key = str(transactions.call("scout_return", "res://scene/chapter5/chapter5_start.tscn"))
	check(key == "scout:5", "legacy cross-floor fallback preserves its old reward tier")
	gs.call("reset_run")
	events = gs.get("chapter4_events") as Dictionary
	events["run:scout"] = {"role": "kingslayer", "return_floor": 4, "returned": false, "seed": 9}
	key = str(transactions.call("scout_return", "res://scene/chapter4/chapter4_start.tscn"))
	check(key == "scout:4", "legacy third-floor return keeps its old fourth-floor loot key")
	var previous_items: Array = (rewards.call("items", key) as Array).duplicate(true)
	check(bool(transactions.call("scout_depart", "test:after_legacy", "w", 4)), "new fourth-floor scout can depart after the legacy return")
	var new_key: String = str(transactions.call("scout_return", "res://scene/chapter4/chapter4_boss.tscn"))
	check(new_key == "scout:boss:4" and new_key != key, "new boss reward has an identity distinct from the legacy return")
	check((rewards.call("items", new_key) as Array).size() == 2, "new boss return still grants a collectible and effect after legacy return")
	check((rewards.call("items", key) as Array) == previous_items, "new return leaves old frozen reward items untouched")
	check(str(transactions.call("scout_boss_loot_here", "res://scene/chapter4/chapter4_start.tscn")).is_empty(), "new boss reward is never presented at the start room")

## 依次运行，退出前释放音频与暂停。
func _run() -> void:
	gs = root.get_node("GameState")
	transactions = load("res://scene/events/event_transactions.gd")
	rewards = load("res://scene/chapter4/chapter4_rewards.gd")
	route_cases()
	await drink_cases()
	await scout_cases()
	await w_scout_case()
	await battle_scout_case()
	legacy_scout_cases()
	paused = false
	current_scene.queue_free()
	await process_frame
	gs.call("reset_run")
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(1.0, true, false, true).timeout
	print("EVENT_SCOUT_DRINK: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
