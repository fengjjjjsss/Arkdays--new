## ===== 战斗模式：三人组走第一层战斗副本、接第3章章首，规则层与剧情模式分开 =====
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

## 按正式换房口径（战斗模式改用 scene/battle/ 副本）换到真实房间并等标题、对白结算。
func _enter(path: String) -> Node:
	var target: String = RunMode.scene_for(path)
	check(change_scene_to_file(target) == OK, "load " + target)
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

## 房间波次里出现的全部敌人场景名（不含扩展名）。
func _level_enemies(room: Node) -> Array[String]:
	var config: Resource = room.get_node("WaveSpawner").get("level_config") as Resource
	return _level_enemies_of(config.resource_path)

## 关卡配置里出现的全部敌人场景名（不含扩展名）。
func _level_enemies_of(path: String) -> Array[String]:
	var names: Array[String] = []
	var config: Resource = load(path) as Resource
	for wave: Resource in config.get("waves"):
		for group: Resource in wave.get("spawn_groups"):
			for entry: Resource in group.get("spawn_entries"):
				var packed: PackedScene = entry.get("enemy_scene") as PackedScene
				if packed != null and not names.has(packed.resource_path.get_file().get_basename()):
					names.append(packed.resource_path.get_file().get_basename())
	return names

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
	for path: String in ["res://scene/floor1/floor1_1.tscn", "res://scene/floor1/floor1_2.tscn", "res://scene/floor1/floor1_3.tscn", "res://scene/floor1/floor1_5.tscn", "res://scene/chapter4/chapter4_shop_floor1.tscn"]:
		var room: Node = await _enter(path)
		check(_roles(room).size() == 3, "battle trio enters " + path.get_file() + ": " + str(_roles(room)))
		if path.contains("/floor1/"):
			check(room.scene_file_path.begins_with(RunMode.BATTLE_ROOT) and RunMode.canonical(room.scene_file_path) == path, "battle loads its own copy of " + path.get_file())
			var platform: Node = room.get_node_or_null("BattlePlatform1")
			check(platform != null and platform.is_in_group(&"tactical_platform"), "battle copy adds platforms to " + path.get_file())
		if path.ends_with("chapter4_shop_floor1.tscn"):
			var avenue: String = str(room.get_node("LevelGate").get("next_level_path"))
			check(avenue in RunMode.FLOOR1_AVENUES, "battle shop leads to one of the parallel avenues: " + avenue)
	var nest: Node = await _enter("res://scene/floor1/floor1_5.tscn")
	check(_level_enemies(nest).has("enemy_reunion_hound") and _level_enemies(nest).has("enemy_reunion_scavenger"), "battle floor1 waves add hounds and scavengers")
	check(not _level_enemies_of("res://resources/config/level_3.tres").has("enemy_reunion_hound"), "story floor1 waves stay unchanged")
	var hound: Node = (load("res://resources/enemies/reunion/enemy_reunion_hound.tscn") as PackedScene).instantiate()
	nest.add_child(hound)
	check(int(hound.get("max_hp")) == 4, "floor1 hound keeps base health without floor-2 numbers: %d" % int(hound.get("max_hp")))
	hound.queue_free()
	var ground: TileMapLayer = nest.get_node("GroundTileMapLayer") as TileMapLayer
	check(ground.get_used_cells().size() == 22 * 16, "southeast nest paints its layout")
	for index: int in range(1, 5):
		var marker: Node2D = nest.get_node("SpawnPoint%d" % index) as Node2D
		check(ground.get_cell_atlas_coords(ground.local_to_map(marker.position)) != Vector2i(2, 0), "nest spawn point %d stands on floor" % index)
	check(str(root.get_node("SaveManager").call("room_title", nest)) == "东南巢穴", "nest room title")
	var pompeii: Node = await _enter("res://scene/floor1/floor1_4.tscn")
	check(is_equal_approx(float(pompeii.get_meta(&"boss_hp_multiplier", 1.0)), 2.0), "battle Pompeii doubles boss health")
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
	var quarry: Node = await _enter("res://scene/chapter3/chapter3_quarry.tscn")
	check(quarry.scene_file_path.begins_with(RunMode.BATTLE_ROOT), "battle layer 2 loads its own chapter 3 copy")
	check(is_equal_approx(float(quarry.get_meta(&"ordinary_enemy_hp_multiplier", 0.0)), 1.25) and is_equal_approx(float(quarry.get_meta(&"boss_hp_multiplier", 0.0)), 1.0), "battle layer 2 uses the chapter 2 health multipliers")
	var baoling: PackedScene = load("res://resources/enemies/drone/enemy_drone_baoling.tscn") as PackedScene
	var swapped: PackedScene = quarry.get_node("WaveSpawner").call("_substituted", baoling) as PackedScene
	check(swapped != null and swapped.resource_path.get_file() == "enemy_sarkaz_archer.tscn", "battle layer 2 replaces Baoling drones")
	check(str(root.get_node("SaveManager").call("floor_label", quarry.scene_file_path)) == "第二层", "battle chapter 3 is labelled layer 2")
	var canyon_level: Resource = load("res://resources/config/chapter3_level_3.tres") as Resource
	var canyon_scene: String = FileAccess.get_file_as_string("res://scene/battle/chapter3/chapter3_canyon.tscn")
	check(canyon_level != null and (canyon_level.get("waves") as Array).size() == 5 and canyon_scene.contains("/chapter3_level_3.tres"), "the canyon fields five waves")
	check(EarlyFloorRoute.tier_for_path("res://scene/chapter3/chapter3_canyon.tscn") == "hard", "battle canyon is a hard room")
	var openers: Dictionary = {}
	for seed_number: int in range(200):
		var route: EarlyFloorRoute = EarlyFloorRoute.new()
		route.start(3, seed_number)
		openers[str((route.choices()[0] as Dictionary)["id"])] = true
	check(not openers.has("chapter3_canyon") and openers.has("chapter3_sandridge") and openers.has("chapter3_quarry") and openers.has("chapter3_wreck"), "layer 2 never opens with the canyon")
	var legacy: EarlyFloorRoute = EarlyFloorRoute.new()
	legacy.start(3, 1, true, 6)
	check(str(legacy.descriptor("chapter3_canyon")["tier"]) == "normal", "v6 snapshots replay the canyon as a normal room")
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
	check(room.scene_file_path == "res://scene/floor1/floor1_1.tscn" and room.get_node_or_null("BattlePlatform1") == null, "story floor1 keeps the original map")
	check(RunMode.scene_for("res://scene/chapter3/chapter3_quarry.tscn") == "res://scene/chapter3/chapter3_quarry.tscn", "story mode ignores battle copies")
	check(EarlyFloorRoute.tier_for_path("res://scene/chapter3/chapter3_canyon.tscn") == "hard", "story canyon is a hard room too")
	var reward: Node = await _enter("res://scene/floor1/floor1_reward.tscn")
	var gate: Node = reward.get_node_or_null("LevelGate")
	check(gate != null and str(gate.get("next_level_path")) == STORY_AFTER_FLOOR1, "story floor1 safety room leads to chapter 2")
	await _enter(AFTER_FLOOR1)
	check(CollectibleCatalog.current_chapter() == 3, "story chapter 3 keeps chapter rules")
