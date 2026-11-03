## ===== 庞贝前备战房：单人遗物教学，惊喜I不再固定赠送 =====
extends "res://_tools/tests/support/test_harness.gd"

## 等autoload后执行。
func _initialize() -> void:
	_run.call_deferred()

## 显式记录失败。
## 保留W独白、Boss衔接与正式技能前置。
func _run() -> void:
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	check(change_scene_to_file("res://scene/pompeii_reward.tscn") == OK, "load")
	for index: int in range(12):
		await process_frame
	var squad: Node = current_scene.get_node("MainlineSquad")
	check((squad.get("members") as Array).size() == 1, "only W before meeting")
	check(not bool(state.get("w_bomb_unlocked")), "no guaranteed skill")
	for index: int in range(300):
		if bool(current_scene.get("_reward_done")):
			break
		if str(squad.get("phase")) == "pompeii_reward":
			squad.get("_dialogue").call("_process", 30.0)
		await create_timer(0.02).timeout
	check(bool(current_scene.get("_reward_done")), "story grants relic")
	for index: int in range(30):
		await process_frame
	var loot_ui: Node = current_scene.get_node("EarlyFloorFlow").get("loot_ui") as Node
	var chest: Node2D = current_scene.get_node_or_null("RewardChest") as Node2D
	check(chest != null and not (state.get("chapter4_loot") as Dictionary).has(str(loot_ui.get("room_key"))), "relic waits in the closed chest after the story")
	if chest != null:
		((squad.get("members") as Array)[0] as Node2D).global_position = chest.global_position + Vector2(0, 14)
		await physics_frame
		check(bool(chest.call("try_open")), "W opens the chest")
	for index: int in range(30):
		await process_frame
	var backend: Script = load("res://scene/chapter4/chapter4_rewards.gd")
	var relics: Array[Dictionary] = []
	for item: Dictionary in backend.call("items", str(loot_ui.get("room_key"))):
		if str(item["kind"]) == "collectible" and not bool(item["claimed"]):
			relics.append(item)
	check(relics.size() == 1 and (state.get("collectibles") as Dictionary).is_empty(), "relic listed in loot page")
	if not relics.is_empty():
		loot_ui.call("claim_item", str(relics[0]["id"]))
	loot_ui.call("close_loot")
	check((state.get("collectibles") as Dictionary).size() == 1, "one relic")
	check(not bool(state.get("w_bomb_unlocked")), "relic does not unlock surprise")
	var gate: Node = current_scene.get_node("LevelGate")
	check(bool(gate.get("gate_active")), "exit opens after story")
	check(str(gate.get("next_level_path")) == "res://scene/floor1/floor1_4.tscn", "Pompeii next")
	check(bool(squad.call("can_exit", (squad.get("members") as Array)[0])), "single W can exit")
	check(bool(state.call("grant_effect", "w_surprise_1")), "surprise can be granted normally")
	check(bool(state.get("w_bomb_unlocked")), "normal effect unlocks skill")
	print("POMPEII_REWARD checks=%d failures=%d" % [checks, failures])
	current_scene.queue_free()
	current_scene = null
	for voice: Node in root.get_node("AudioManager").get_children():
		if voice is AudioStreamPlayer:
			(voice as AudioStreamPlayer).stop()
			(voice as AudioStreamPlayer).stream = null
	await create_timer(0.1).timeout
	quit(1 if failures > 0 else 0)
