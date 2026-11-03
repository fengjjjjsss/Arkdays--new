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
