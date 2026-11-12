## ===== 前三层路线、遗物、商店和真实换房回归 =====
extends "res://_tools/tests/support/test_harness.gd"

## 等autoload就绪后执行真实场景测试。
func _initialize() -> void:
	_run.call_deferred()

## 保留失败上下文，全部测试结束后返回非零。
## 等待真实标题与对白完成，避免跨过章首回调或手动提前发奖励。
func settle() -> void:
	var stable_frames: int = 0
	for index: int in range(1200):
		await process_frame
		await physics_frame
		if current_scene == null:
			continue
		var ui: Node = current_scene.get_node_or_null("UI")
		if ui != null and bool(ui.get("level_intro_playing")):
			stable_frames = 0
			continue
		for dialogue: Node in current_scene.find_children("*", "SquadDialogue", true, false):
			if bool(dialogue.get("_playing")):
				dialogue.call("_process", 30.0)
		var squad: Node = current_scene.get_node_or_null("MainlineSquad")
		if squad != null and bool(squad.get("cinematic")):
			stable_frames = 0
			continue
		stable_frames += 1
		if stable_frames >= 12:
			return
	check(false, "room title/dialogue did not finish")

## 路线遍历与真实房间入口分别验证。
func _run() -> void:
	for chapter: int in [2, 3]:
		for seed: int in range(100):
			var route: EarlyFloorRoute = EarlyFloorRoute.new()
			route.start(chapter, seed)
			check(route.room_count() == (6 if chapter == 2 else 8), "room count")
			check(int(route.capture()["version"]) == 7, "new routes use version seven")
			while not route.choices().is_empty():
				var options: Array[Dictionary] = route.choices()
				var next_depth: int = route.visited.size()
				for option: Dictionary in options:
					var tier: String = str(option["tier"])
					if next_depth == route.room_count() - 2:
						check(options.size() == 1 and tier == "extreme", "one random high difficulty immediately before boss")
					elif next_depth == route.room_count() - 1:
						check(tier == "boss", "boss is the only final tier")
					else:
						check(tier in ["normal", "hard", "reward", "shop", "event"], "no premature high difficulty or fixed challenge")
				check(not route.choose("invalid"), "reject invalid")
				check(route.choose(str(options[seed % options.size()]["id"])), "accept candidate")
				var restored: EarlyFloorRoute = EarlyFloorRoute.new()
				check(restored.restore(route.capture()), "restore replay")
				check(restored.choices() == route.choices(), "retry candidates stable")
				check(restored.restore(JSON.parse_string(JSON.stringify(route.capture()))), "JSON snapshot replay")
			check(route.visited.size() == route.room_count(), "complete route length")
			check(str(route.current_room()["tier"]) == "boss", "boss last")
	var state: Node = root.get_node("GameState")
	_test_currency_gradient(state)
	await _test_first_floor(state)
	state.call("reset_run")
	state.set("kingslayer_unlocked", true)
	var entry_route: EarlyFloorRoute = EarlyFloorRoute.new()
	entry_route.start(2, 42)
	state.set("early_floor_route_state", entry_route.capture())
	var first_path: String = str(entry_route.current_room()["scene_path"])
	check(change_scene_to_file(first_path) == OK, "open seeded random first combat")
	await settle()
	var flow: Node = current_scene.get_node_or_null("EarlyFloorFlow")
	check(flow != null, "flow installed")
	if flow != null:
		check(flow.get("route") != null, "route started")
		check((flow.get("gates") as Array).size() == 2, "two exits")
		current_scene.get_node("WaveSpawner").set("enabled", false)
		current_scene.get_node("WaveSpawner").emit_signal("all_waves_cleared")
		await _wait_presentation()
		var loot: Dictionary = state.get("chapter4_loot").get(flow.get("loot_key"), {})
		check(int(loot.get("total", -1)) == 0, "no capture rewards")
		check((loot.get("items", []) as Array).size() == 3, "normal effects and currency")
		flow.get("loot_ui").call("close_loot")
		check(bool(current_scene.get_node("EarlyRouteRight").get("gate_active")), "story gate sync")
		var before: Dictionary = state.get("early_floor_route_state").duplicate(true)
		var squad: Node = current_scene.get_node("MainlineSquad")
		var members: Array = squad.get("members")
		flow.call("take_exit", current_scene.get_node("LevelGate"), members[int(squad.get("controlled_index"))])
		await settle()
		check(state.get("early_floor_route_state") != before, "transition committed")
		check(current_scene.scene_file_path != first_path, "actual scene changed")
		check(bool(loot.get("abandoned", false)), "leftover loot abandoned")
	await _test_centurion_exit(state)
	state.call("reset_run")
	check(change_scene_to_file("res://scene/chapter4/chapter4_shop_floor1.tscn") == OK, "open single shop")
	await settle()
	check(current_scene.get_node_or_null("MainlineSquad") == null, "no early recruitment")
	check(not bool(state.get("skullshatterer_unlocked")), "skull stays locked")
	flow = current_scene.get_node_or_null("EarlyFloorFlow")
	check(flow != null and flow.get("shop_ui") != null, "single shop UI")
	check(str(current_scene.get_node("LevelGate").get("next_level_path")) == "res://scene/floor1/floor1_3.tscn", "shop returns to queen avenue")
	state.call("reset_run")
	check(change_scene_to_file("res://scene/floor2/floor2_reward1.tscn") == OK, "open relic room")
	await settle()
	var chest: Node2D = current_scene.get_node("RewardChest") as Node2D
	(current_scene.get_node("Player") as Node2D).global_position = chest.global_position + Vector2(0, 14)
	await physics_frame
	check(bool(chest.call("try_open")), "relic room chest opens")
	for frame: int in range(30):
		await process_frame
	var relic_ui: Node = current_scene.get_node("EarlyFloorFlow").get("loot_ui") as Node
	for item: Dictionary in (load("res://scene/chapter4/chapter4_rewards.gd") as Script).call("items", str(relic_ui.get("room_key"))):
		if str(item["kind"]) == "collectible":
			relic_ui.call("claim_item", str(item["id"]))
	relic_ui.call("close_loot")
	check((state.get("collectibles") as Dictionary).size() == 1, "one relic from loot page")
	check((state.get("role_effect_levels") as Dictionary).is_empty(), "no legacy effect selection")
	var relics: Dictionary = state.get("collectibles").duplicate(true)
	check(reload_current_scene() == OK, "retry relic room")
	await settle()
	check(state.get("collectibles") == relics, "retry cannot duplicate relic")
	print("EARLY_FLOOR_TEST checks=%d failures=%d" % [checks, failures])
	current_scene.queue_free()
	current_scene = null
	await process_frame
	for voice: Node in root.get_node("AudioManager").get_children():
		if voice is AudioStreamPlayer:
			(voice as AudioStreamPlayer).stop()
			(voice as AudioStreamPlayer).stream = null
	var cleanup_started: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - cleanup_started < 300:
		await process_frame
	quit(1 if failures > 0 else 0)

## 第三层尾房百夫长：清场不弹 VICTORY，出口经第四章路线入口进入第一张第四章地图，成长与藏品带入。
func _test_centurion_exit(state: Node) -> void:
	state.call("reset_run")
	state.set("kingslayer_unlocked", true)
	state.set("skullshatterer_unlocked", true)
	var route: EarlyFloorRoute = EarlyFloorRoute.new()
	route.start(3, 7)
	while not route.choices().is_empty():
		route.choose(str(route.choices()[0]["id"]))
	state.set("early_floor_route_state", route.capture())
	state.set("chapter4_route_state", {"stale": true})
	check(change_scene_to_file("res://scene/chapter3/chapter3_heart.tscn") == OK, "open centurion room")
	await settle()
	var flow: Node = current_scene.get_node_or_null("EarlyFloorFlow")
	var gate: Node = current_scene.get_node("LevelGate")
	check(flow != null and flow.get("route") != null, "centurion room keeps the formal route")
	check(str(gate.get("next_level_path")) == "res://scene/chapter4/chapter4_room.tscn", "centurion exit leads to chapter four")
	check((state.get("chapter4_route_state") as Dictionary).is_empty(), "stale chapter four route cleared")
	var squad: Node = current_scene.get_node("MainlineSquad")
	current_scene.get_node("WaveSpawner").set("enabled", false)
	flow.call("complete_combat")
	squad.call("_on_all_waves_cleared")
	await _wait_presentation()
	flow.get("loot_ui").call("close_loot")
	await process_frame
	check(int(current_scene.get_node("UI").get("_game_state")) != 4, "no victory screen after centurion")
	check(bool(gate.get("gate_active")), "centurion clear opens the exit")
	check(bool(state.call("grant_effect", "w_attack")), "grant a real effect before leaving")
	var growth: Dictionary = (state.get("role_effect_levels") as Dictionary).duplicate(true)
	var members: Array = squad.get("members")
	flow.call("take_exit", gate, members[int(squad.get("controlled_index"))])
	await settle()
	await settle()
	var path: String = current_scene.scene_file_path if current_scene != null else ""
	check(path == "res://scene/chapter4/chapter4_start.tscn", "centurion exit opens chapter four start room: " + path)
	check(str(current_scene.get("practice_stage")) == "done", "chapter four introduction completed through real dialogue")
	check(bool(current_scene.get_node("LevelGate").get("gate_active")), "chapter four introduction opens its real gate")
	check(not (state.get("chapter4_route_state") as Dictionary).is_empty(), "fresh chapter four route started")
	check(state.get("role_effect_levels") == growth, "squad growth carries into chapter four")
	check(current_scene != null and current_scene.get_node_or_null("MainlineSquad") != null and (current_scene.get_node("MainlineSquad").get("members") as Array).size() == 3, "three-person squad continues in chapter four")
	await settle()

## 第一次清房只发一次普通效果选择（不再引导惊喜），平行图结果跨重试固定。
func _test_first_floor(state: Node) -> void:
	state.call("reset_run")
	check(change_scene_to_file("res://scene/floor1/floor1_0.tscn") == OK, "first floor entry")
	await settle()
	var chosen: String = str(current_scene.get_node("LevelGate").get("next_level_path"))
	check(chosen in ["res://scene/floor1/floor1_1.tscn", "res://scene/floor1/floor1_2.tscn"], "parallel map random choice")
	var flow: Node = current_scene.get_node("EarlyFloorFlow")
	current_scene.get_node("WaveSpawner").set("enabled", false)
	flow.call("complete_combat")
	await _wait_presentation()
	var backend: Script = load("res://scene/chapter4/chapter4_rewards.gd")
	var key: String = str(flow.get("loot_key"))
	var items: Array = backend.call("items", key)
	var effect_count: int = 0
	var currency_count: int = 0
	for item: Dictionary in items:
		if str(item["kind"]) == "effect":
			effect_count += 1
		elif str(item["kind"]) == "currency":
			currency_count += 1
	check(effect_count == 1, "floor one grants only one effect selection")
	check(currency_count == 1, "floor one retains currency reward")
	check(int(items.back()["amount"]) == 5, "floor one actual clear gives five ingots")
	var first: Dictionary = items[0]
	check(not first.has("tutorial_surprise"), "first clear carries no surprise teaching marker")
	var options: Array = backend.call("effect_options", key, str(first["id"]))
	check(not options.is_empty() and options == backend.call("effect_options", key, str(first["id"])), "first clear effect cache stable")
	var ui: Node = flow.get("loot_ui")
	ui.call("open_effect", str(first["id"]))
	check(not (state.get("campaign_dialogue_seen") as Dictionary).has("first_loot_surprise"), "first clear plays no surprise dialogue")
	check(not bool(ui.get("_subtitle").visible), "effect page has no redundant subtitle")
	ui.call("close_loot")
	check(reload_current_scene() == OK, "retry first map")
	await settle()
	check(str(current_scene.get_node("LevelGate").get("next_level_path")) == chosen, "parallel choice stable on retry")
	for path: String in ["res://scene/floor1/floor1_1.tscn", "res://scene/floor1/floor1_2.tscn"]:
		var packed: PackedScene = load(path) as PackedScene
		var candidate: Node = packed.instantiate()
		check(str(candidate.get_node("LevelGate").get("next_level_path")) == "res://scene/chapter4/chapter4_shop_floor1.tscn", "both parallel maps enter shop")
		candidate.free()

## 四层梯度、遗物乘法与重复领取使用真实后端结算。
func _test_currency_gradient(state: Node) -> void:
	state.call("reset_run")
	var backend: Script = load("res://scene/chapter4/chapter4_rewards.gd")
	for chapter: int in [1, 2, 3, 4]:
		for tier: String in ["normal", "hard", "extreme"]:
			var baseline: int = 8 if tier == "normal" else 12 if tier == "hard" else 15
			var expected: int = baseline - (4 - chapter)
			var key: String = "gradient:%d:%s" % [chapter, tier]
			var loot: Dictionary = backend.call("ensure_loot", key, tier, 0, 0, 42, chapter)
			check(int(loot["base_ingots"]) == expected, "chapter base ingots")
			check(int(loot["point_ingots"]) == 0, "no early capture coins")
			for item: Dictionary in backend.call("items", key):
				if str(item["kind"]) == "currency":
					check(int(item["amount"]) == expected, "actual currency item")
					var before: int = int(state.get("originium_ingots"))
					check(bool(backend.call("claim_item", key, str(item["id"]))), "currency claim succeeds")
					check(int(state.get("originium_ingots")) == before + expected, "currency credited")
					check(not bool(backend.call("claim_item", key, str(item["id"]))), "no repeat currency claim")
			check(backend.call("ensure_loot", key, tier, 0, 0, 99, chapter) == loot, "cached amounts cannot reroll")
	state.set("collectibles", {"C004": 1, "C028": 1})
	var boosted: Dictionary = backend.call("ensure_loot", "gradient:boosted", "extreme", 0, 0, 42, 2)
	check(int(boosted["base_ingots"]) == 26 and int(boosted["c004_ingots"]) == 5, "floor two base 13 doubled by C028, C004 adds 20% of the total")
	var suppressed: Dictionary = backend.call("ensure_loot", "gradient:suppressed", "normal", 0, 0, 42, 1)
	check(int(suppressed["base_ingots"]) == 0, "C028 still suppresses normal base currency")
	state.call("reset_run")

## 完成条按真实时间播放；真实对白逐句快进，等待弹窗完成才执行后续动作。
func _wait_presentation() -> void:
	var start: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < 12000:
		for panel: Node in current_scene.find_children("*", "SquadDialogue", true, false):
			if panel.is_processing() and bool(panel.get("_playing")):
				panel.call("_process", 30.0)
		var flow: Node = current_scene.get_node_or_null("EarlyFloorFlow")
		var ui: Node = flow.get("loot_ui") if flow != null else current_scene.get("loot_ui")
		if ui != null and not bool(ui.get("presentation_busy")) and str(ui.get("phase")) == "list":
			return
		await create_timer(0.01, true, false, true).timeout
	check(false, "presentation timeout at " + current_scene.scene_file_path)
