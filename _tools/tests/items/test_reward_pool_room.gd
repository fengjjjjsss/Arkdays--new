## ===== 奖励房现行契约：中央宝箱打开后搜刮页列出一件遗物、无效果池、重试不重发；新号初次补给房开出惊喜教学池 =====
extends "res://_tools/tests/support/test_harness.gd"

## 等待autoload后运行。
func _initialize() -> void:
	_run.call_deferred()

## 显式记录失败。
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

## 走到中央宝箱前打开：开箱前清单不生成，远处按键不开箱。
func open_chest() -> void:
	var chest: Node2D = current_scene.get_node_or_null("RewardChest") as Node2D
	check(chest != null and not bool(chest.get("is_open")), "closed chest waits in the room")
	if chest == null:
		return
	var key: String = str(current_scene.get_node("EarlyFloorFlow").get("loot_key"))
	check(not (root.get_node("GameState").get("chapter4_loot") as Dictionary).has(key), "loot is not generated before the chest opens")
	check(not bool(chest.call("try_open")), "chest ignores a distant actor")
	(current_scene.get_node("Player") as Node2D).global_position = chest.global_position + Vector2(0, 14)
	await physics_frame
	check(bool(chest.call("try_open")), "chest opens from its front")
	for index: int in range(30):
		await process_frame

## 奖励房遗物列在搜刮页：取本房唯一未领藏品，经真实搜刮界面领取并关闭。
func claim_room_relic() -> bool:
	var flow: Node = current_scene.get_node_or_null("EarlyFloorFlow")
	var loot_ui: Node = flow.get("loot_ui") as Node if flow != null else null
	if loot_ui == null:
		return false
	var backend: Script = load("res://scene/chapter4/chapter4_rewards.gd")
	var relics: Array[Dictionary] = []
	for item: Dictionary in backend.call("items", str(loot_ui.get("room_key"))):
		if str(item["kind"]) == "collectible" and not bool(item["claimed"]) and not bool(item["abandoned"]):
			relics.append(item)
	check(relics.size() == 1, "loot lists exactly one relic")
	if relics.is_empty():
		return false
	loot_ui.call("claim_item", str(relics[0]["id"]))
	loot_ui.call("close_loot")
	return true

## 新号初次补给房：开箱后 W 引导，宝箱里是一次必含惊喜I的效果三选一并默认聚焦惊喜I；出口通往平行首战。
func newcomer_room(state: Node) -> void:
	state.call("reset_run")
	check(change_scene_to_file("res://scene/floor1/floor1_tutorial_reward.tscn") == OK, "load newcomer reward room")
	await settle()
	var gate: Node = current_scene.get_node("LevelGate")
	check(str(gate.get("next_level_path")).ends_with("floor1_1.tscn") or str(gate.get("next_level_path")).ends_with("floor1_2.tscn"), "newcomer room leads to the parallel first battle")
	await open_chest()
	for index: int in range(400):
		var dialogue: Node = current_scene.get_node_or_null("CampaignDialogue")
		if dialogue == null and index > 10:
			break
		for line: Node in current_scene.find_children("*", "SquadDialogue", true, false):
			if bool(line.get("_playing")):
				line.call("_process", 30.0)
		await process_frame
	check(bool((state.get("campaign_dialogue_seen") as Dictionary).get("first_loot_surprise", false)), "W surprise guidance plays after the chest opens")
	var loot_ui: Node = current_scene.get_node("EarlyFloorFlow").get("loot_ui") as Node
	var key: String = str(loot_ui.get("room_key"))
	var backend: Script = load("res://scene/chapter4/chapter4_rewards.gd")
	var items: Array = backend.call("items", key)
	check(items.size() == 1 and str(items[0]["kind"]) == "effect", "newcomer chest holds one effect pick")
	if items.is_empty():
		return
	var item_id: String = str(items[0]["id"])
	loot_ui.call("open_effect", item_id)
	var options: Array = backend.call("effect_options", key, item_id)
	check(options.size() == 3 and options.has("w_surprise_1"), "newcomer pick always offers Surprise I")
	var focused: Control = current_scene.get_viewport().gui_get_focus_owner()
	check(focused is Button and (focused as Button).text.ends_with(str(backend.call("effect_label", "w_surprise_1"))), "Surprise I is focused by default")
	loot_ui.call("choose_effect", "w_surprise_1")
	check(bool(state.get("w_bomb_unlocked")), "claiming the pick unlocks the clown box")
	loot_ui.call("close_loot")

## 开局补给候选：首项固定，后两项不重复，四种随机项都能出现。
func opening_pool(state: Node, backend: Script) -> void:
	var seen: Dictionary = {}
	for seed_value: int in range(60):
		state.call("reset_run")
		var loot: Dictionary = backend.call("ensure_loot", "opening_pool", "opening", 0, 0, seed_value, 1)
		var options: Array = ((loot["items"] as Array)[0] as Dictionary)["options"]
		check(options.size() == 3 and str(options[0]) == "surprise" and str(options[1]) != str(options[2]) and not options.slice(1).has("surprise"), "fixed option plus two distinct picks: " + str(options))
		for option: Variant in options.slice(1):
			seen[str(option)] = true
	check(seen.size() == 4, "all four random options can appear: " + str(seen.keys()))

## 单个选项经真实后端领取，返回本房清单。
func claim_option(state: Node, backend: Script, option: String) -> Array:
	state.call("reset_run")
	var key: String = "opening_" + option
	var loot: Dictionary = backend.call("ensure_loot", key, "opening", 0, 0, 7, 1)
	var entry: Dictionary = (loot["items"] as Array)[0] as Dictionary
	entry["options"] = ["surprise", option]
	check(not bool(backend.call("claim_opening", key, "loot_0", "not_offered")), "option outside the frozen list is rejected")
	check(bool(backend.call("claim_opening", key, "loot_0", option)), "claim option " + option)
	check(not bool(backend.call("claim_opening", key, "loot_0", option)), "option cannot be claimed twice " + option)
	return backend.call("items", key)

## 开局补给四种奖励的数额与层权重。
func opening_rewards(state: Node, backend: Script) -> void:
	var items: Array = claim_option(state, backend, "surprise")
	check(bool(state.get("w_bomb_unlocked")) and int(state.get("originium_ingots")) == 8 and items.size() == 1, "fixed option grants Surprise I and 8 ingots")
	for crisis: int in [0, 3, 5]:
		state.call("reset_run")
		state.set("crisis_level", crisis)
		check(int(backend.call("opening_ingots")) == 16 + 2 * crisis, "ingots follow crisis level %d" % crisis)
	state.call("reset_run")
	state.set("crisis_level", 4)
	var ingot_key: String = "opening_ingots_crisis"
	var ingot_loot: Dictionary = backend.call("ensure_loot", ingot_key, "opening", 0, 0, 7, 1)
	((ingot_loot["items"] as Array)[0] as Dictionary)["options"] = ["ingots"]
	backend.call("claim_opening", ingot_key, "loot_0", "ingots")
	check(int(state.get("originium_ingots")) == 24, "crisis ingot penalty does not shrink the formula")
	items = claim_option(state, backend, "common")
	check(items.size() == 3 and str(items[1]["kind"]) == "collectible" and str(items[1]["collectible_id"]) != str(items[2]["collectible_id"]), "two distinct collectibles")
	for index: int in [1, 2]:
		check(str(CollectibleCatalog.row(str(items[index]["collectible_id"])).get("rarity", "")) == "普通", "common option rolls common relics")
	items = claim_option(state, backend, "rare")
	check(items.size() == 2 and str(CollectibleCatalog.row(str(items[1]["collectible_id"])).get("rarity", "")) == "稀有", "rare option rolls one rare relic")
	items = claim_option(state, backend, "effects")
	check(items.size() == 3 and str(items[1]["kind"]) == "effect" and int(items[1]["size"]) == 3 and int(items[2]["size"]) == 3, "effect option lists two three-way picks")
	for item_id: String in ["loot_1", "loot_2"]:
		var options: Array = backend.call("effect_options", "opening_effects", item_id)
		check(options.size() == 3, "floor one pool fills the pick")
		for effect_id: Variant in options:
			check(int(EffectCatalog.effect_row(str(effect_id)).get("rarity", 0)) == 1, "picks use floor one weights: " + str(effect_id))
		check(bool(backend.call("claim_effect", "opening_effects", item_id, str(options[0]))), "claim floor one pick")

## 开局补给界面：列出三项，选定后回到清单，重载房间不再出现选项。
func opening_page(state: Node, backend: Script) -> void:
	state.call("reset_run")
	check(change_scene_to_file("res://scene/floor1/floor1_tutorial_reward.tscn") == OK, "load opening room")
	await settle()
	var loot_ui: Node = current_scene.get_node("EarlyFloorFlow").get("loot_ui") as Node
	var key: String = str(loot_ui.get("room_key"))
	var loot: Dictionary = backend.call("ensure_loot", key, "opening", 0, 0, 11, 1)
	((loot["items"] as Array)[0] as Dictionary)["options"] = ["surprise", "rare", "effects"]
	loot_ui.call("show_loot")
	var rows: Node = loot_ui.find_child("LootItems", true, false)
	check(rows.get_child_count() == 3, "page lists three options")
	var first: Button = rows.get_child(0) as Button
	check(first.text.contains(str(backend.call("effect_label", "w_surprise_1"))) and first.text.contains("8"), "fixed option names Surprise I and 8 ingots: " + first.text)
	(rows.get_node("rare") as Button).pressed.emit()
	await process_frame
	var relics: Array = (backend.call("items", key) as Array).filter(func(item: Dictionary) -> bool: return str(item["kind"]) == "collectible")
	check(relics.size() == 1 and rows.get_child_count() >= 1 and rows.get_node_or_null("rare") == null, "choosing returns to the loot list")
	loot_ui.call("claim_item", str(relics[0]["id"]))
	check((state.get("collectibles") as Dictionary).size() == 1, "listed relic is claimed normally")
	loot_ui.call("close_loot")

## 七间旧奖励房均走遗物规则，房间身份仍保留。
func _run() -> void:
	var state: Node = root.get_node("GameState")
	for path: String in ["res://scene/pompeii_reward.tscn", "res://scene/floor1/floor1_reward.tscn", "res://scene/floor2/floor2_reward1.tscn", "res://scene/floor2/floor2_reward2.tscn", "res://scene/chapter3/chapter3_reward0.tscn", "res://scene/chapter3/chapter3_reward3a.tscn", "res://scene/chapter3/chapter3_reward3b.tscn"]:
		state.call("reset_run")
		check(change_scene_to_file(path) == OK, "load " + path)
		await settle()
		check(bool(current_scene.get("_reward_done")), "reward completed")
		check(bool(current_scene.get_node("LevelGate").get("gate_active")), "exit opens beside the closed chest")
		await open_chest()
		check((state.get("collectibles") as Dictionary).is_empty(), "relic waits in loot page")
		check(claim_room_relic(), "relic claimed from loot page")
		check((state.get("collectibles") as Dictionary).size() == 1, "one relic")
		check((state.get("role_effect_levels") as Dictionary).is_empty(), "no effect granted")
		check(current_scene.get("_panel") == null, "no choice panel")
		var before: Dictionary = state.get("collectibles").duplicate(true)
		current_scene.call("open_pool_panel")
		check(state.get("collectibles") == before, "duplicate input safe")
		check(reload_current_scene() == OK, "reload")
		await settle()
		check(state.get("collectibles") == before, "retry safe")
		var reopened: Node = current_scene.get_node_or_null("RewardChest")
		check(reopened != null and bool(reopened.get("is_open")), "retry keeps the opened chest")
	await newcomer_room(state)
	var backend: Script = load("res://scene/chapter4/chapter4_rewards.gd")
	opening_pool(state, backend)
	opening_rewards(state, backend)
	await opening_page(state, backend)
	print("RELIC_ROOM checks=%d failures=%d" % [checks, failures])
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
