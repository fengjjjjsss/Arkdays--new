## ===== 战斗模式第一阶段：三人组走第一层、接第3章章首，规则层与剧情模式分开 =====
extends "res://_tools/tests/support/test_harness.gd"

const AFTER_FLOOR1: String = "res://scene/chapter3/chapter3_reward0.tscn" ## 战斗模式第一层之后的章首。
const STORY_AFTER_FLOOR1: String = "res://scene/floor2/floor2_start.tscn" ## 剧情模式第一层之后的章首。

## 等autoload进入树后运行。
func _initialize() -> void:
	_run.call_deferred()

## 依次覆盖战斗模式各房与剧情模式对照。
func _run() -> void:
	root.get_node("RoomFade").set("force_fade", true)
	await _battle_floor1_case()
	await _battle_chapter3_case()
	await _story_contrast_case()
	current_scene.queue_free()
	current_scene = null
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.1).timeout
	print("BATTLE_MODE_FLOW checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

## 按正式开局口径进入战斗模式：危机1、三人组已入队。
func _begin(mode: String) -> void:
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	state.set("crisis_level", 1 if mode == "battle" else 0)
	state.set("run_mode", mode)
	if mode == "battle":
		state.set("kingslayer_unlocked", true)
		state.set("skullshatterer_unlocked", true)

## 换到真实房间并等标题、对白结算。
func _enter(path: String) -> Node:
	check(change_scene_to_file(path) == OK, "load " + path)
	await scene_changed
	for frame: int in range(8):
		await physics_frame
	await _settle()
	return current_scene

## 推进真实对白，不覆盖剧情状态标记。
func _dialogues(node: Node) -> void:
	if node is SquadDialogue and bool(node.get("_playing")):
		node.call("_process", 100.0)
	for child: Node in node.get_children():
		_dialogues(child)

## 等真实标题淡出及对白结算。
func _settle() -> void:
	var deadline: int = Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline:
		_dialogues(current_scene)
		var hud: Node = current_scene.get_node_or_null("UI")
		var squad: Node = current_scene.get_node_or_null("MainlineSquad")
		if (hud == null or not bool(hud.get("level_intro_playing"))) and (squad == null or not bool(squad.get("cinematic"))) and current_scene.get_node_or_null("CampaignDialogue") == null:
			await process_frame
			return
		await create_timer(0.02, true, false, true).timeout
	check(false, "entry timeout " + current_scene.scene_file_path)

## 本房队伍的角色列表；没有队伍时为空。
func _roles(room: Node) -> Array[String]:
	var roles: Array[String] = []
	var squad: Node = room.get_node_or_null("MainlineSquad")
	if squad != null:
		for member: Node in squad.get("members"):
			roles.append(str(member.get("role_id")))
	return roles

## 第一层各房：三人组入场、庞贝不播招募对白且可切人，安全房出口接第3章章首。
func _battle_floor1_case() -> void:
	_begin("battle")
	for path: String in ["res://scene/floor1/floor1_1.tscn", "res://scene/floor1/floor1_2.tscn", "res://scene/floor1/floor1_3.tscn", "res://scene/chapter4/chapter4_shop_floor1.tscn"]:
		var room: Node = await _enter(path)
		check(_roles(room).size() == 3, "battle trio enters " + path.get_file() + ": " + str(_roles(room)))
	var pompeii: Node = await _enter("res://scene/floor1/floor1_4.tscn")
	var squad: Node = pompeii.get_node_or_null("MainlineSquad")
	check(squad != null and _roles(pompeii).size() == 3, "battle Pompeii fields the trio")
	if squad != null:
		check(str(squad.get("phase")) == "playing" and not bool(squad.get("cinematic")), "battle Pompeii skips the recruitment intro")
		var before: int = int(squad.get("controlled_index"))
		squad.call("switch_control")
		check(int(squad.get("controlled_index")) != before, "battle Pompeii allows switching before the clear")
	var reward: Node = await _enter("res://scene/floor1/floor1_reward.tscn")
	var gate: Node = reward.get_node_or_null("LevelGate")
	check(gate != null and str(gate.get("next_level_path")) == AFTER_FLOOR1, "battle floor1 safety room leads to chapter 3")
	check(reward.find_child("SquadFloorHint0", true, false) == null, "battle mode hides floor operation hints")
	check(_roles(reward).size() == 3, "battle safety room keeps the trio")
	var workshop: Node = await _enter("res://scene/events/floor1_event_workshop.tscn")
	var workshop_gate: Node = workshop.get_node_or_null("LevelGate")
	check(workshop_gate != null and str(workshop_gate.get("next_level_path")) == AFTER_FLOOR1, "battle floor1 workshop leads to chapter 3")

## 第3章章首按战斗模式第二层取规则，不播碎骨高台教学。
func _battle_chapter3_case() -> void:
	_begin("battle")
	var room: Node = await _enter(AFTER_FLOOR1)
	check(CollectibleCatalog.current_chapter() == 2 and CollectibleCatalog.content_chapter() == 3, "chapter 3 content runs on battle layer 2 rules")
	var squad: Node = room.get_node_or_null("MainlineSquad")
	check(squad != null and _roles(room).size() == 3, "battle chapter 3 entry keeps the trio")
	if squad != null:
		squad.call("request_reward_exit")
		await process_frame
		check(str(squad.get("phase")) != "skull_tutorial", "battle mode skips the skull platform tutorial")
		check(str(room.get("practice_stage")) == "done", "battle mode skips the platform practice")

## 剧情模式对照：第一层仍是W单人，安全房出口仍接第2章章首。
func _story_contrast_case() -> void:
	_begin("story")
	var room: Node = await _enter("res://scene/floor1/floor1_1.tscn")
	check(room.get_node_or_null("MainlineSquad") == null, "story floor1 stays W solo")
	var reward: Node = await _enter("res://scene/floor1/floor1_reward.tscn")
	var gate: Node = reward.get_node_or_null("LevelGate")
	check(gate != null and str(gate.get("next_level_path")) == STORY_AFTER_FLOOR1, "story floor1 safety room leads to chapter 2")
	await _enter(AFTER_FLOOR1)
	check(CollectibleCatalog.current_chapter() == 3, "story chapter 3 keeps chapter rules")
