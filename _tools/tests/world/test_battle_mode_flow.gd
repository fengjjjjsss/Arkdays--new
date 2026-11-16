## ===== 战斗模式：三人组走第一层战斗副本、接第3章章首，规则层与剧情模式分开 =====
extends "res://_tools/tests/support/test_harness.gd"

const AFTER_FLOOR1: String = "res://scene/chapter3/chapter3_reward0.tscn" ## 战斗模式第一层之后的章首。
const STORY_AFTER_FLOOR1: String = "res://scene/floor2/floor2_start.tscn" ## 剧情模式第一层之后的章首。

## 等autoload进入树后运行。
func _initialize() -> void:
	_run.call_deferred()

## 依次覆盖战斗模式各房与剧情模式对照。
func _run() -> void:
	root.get_node("SaveManager").set("active_slot", -1)
	root.get_node("RoomFade").set("force_fade", true)
	await _battle_floor1_case()
	await _hound_boss_case()
	await _battle_chapter3_case()
	await _story_contrast_case()
	await _battle_dev_jump_case()
	await _story_dev_jump_case()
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

## 第一层各房：三人组入场，备战补给经安全房接关底，关底接第二层。
func _battle_floor1_case() -> void:
	_begin("battle")
	for path: String in ["res://scene/floor1/floor1_1.tscn", "res://scene/floor1/floor1_2.tscn", "res://scene/floor1/floor1_3.tscn", "res://scene/floor1/floor1_5.tscn", "res://scene/chapter4/chapter4_shop_floor1.tscn"]:
		var room: Node = await _enter(path)
		if path == RunMode.FLOOR1_AVENUES[0] or room.scene_file_path == RunMode.FLOOR1_AVENUES[1]:
			check(str(room.get_node("LevelGate").get("next_level_path")) == "res://scene/pompeii_reward.tscn", "both battle avenues lead to preparation")
		check(_roles(room).size() == 3, "battle trio enters " + path.get_file() + ": " + str(_roles(room)))
		if path.contains("/floor1/"):
			check(room.scene_file_path.begins_with("res://scene/battle/layer1/layer1_") and RunMode.canonical(room.scene_file_path) == path, "battle loads its own copy of " + path.get_file())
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
	var events: Dictionary = root.get_node("GameState").get("chapter4_events")
	events[RunMode.LAYER1_BOSS_KEY] = {"boss": "pompeii"}
	var pompeii: Node = await _enter(RunMode.LAYER1_BOSS_ROOM)
	check(is_equal_approx(float(pompeii.get_meta(&"boss_hp_multiplier", 1.0)), 2.0), "battle Pompeii doubles boss health")
	var squad: Node = pompeii.get_node_or_null("MainlineSquad")
	check(squad != null and _roles(pompeii).size() == 3, "battle Pompeii fields the trio")
	if squad != null:
		check(str(squad.get("phase")) == "playing" and not bool(squad.get("cinematic")), "battle Pompeii skips the recruitment intro")
		var before: int = int(squad.get("controlled_index"))
		squad.call("switch_control")
		check(int(squad.get("controlled_index")) != before, "battle Pompeii allows switching before the clear")
	check(str(pompeii.get_node("LevelGate").get("next_level_path")) == AFTER_FLOOR1, "battle Pompeii leads directly to layer 2")
	for safety_path: String in ["res://scene/floor1/floor1_reward.tscn", "res://scene/events/floor1_event_workshop.tscn"]:
		events["route:floor1_workshop"] = {"scene_path": safety_path}
		var preparation: Node = await _enter("res://scene/pompeii_reward.tscn")
		var workshop: bool = safety_path.ends_with("floor1_event_workshop.tscn")
		var destination: String = safety_path if workshop else RunMode.LAYER1_BOSS_ROOM
		check(str(preparation.get_node("LevelGate").get("next_level_path")) == destination, "preparation routes to the workshop or directly to the boss")
		var chest: Node2D = preparation.get_node("RewardChest") as Node2D
		var preparation_squad: Node = preparation.get_node("MainlineSquad")
		var player: Node2D = preparation_squad.get("members")[int(preparation_squad.get("controlled_index"))] as Node2D
		player.global_position = chest.global_position + Vector2(0, 16)
		check(bool(chest.call("try_open")), "the battle preparation chest opens")
		var loot: Dictionary = root.get_node("GameState").get("chapter4_loot")
		var items: Array = loot["early:1:pompeii_reward"]["items"]
		check(items.size() == (1 if workshop else 2), "the chest combines both rewards only on the direct boss route")
		for item: Dictionary in items:
			check(item["kind"] == "collectible", "preparation offers a collectible")
		if not workshop and items.size() == 2:
			check(items[0]["collectible_id"] != items[1]["collectible_id"], "the combined chest rolls distinct collectibles when available")
		var flow: Node = preparation.get_node("EarlyFloorFlow")
		flow.get("loot_ui").call("close_loot")
		if not workshop:
			var resumed: Node = await _enter("res://scene/pompeii_reward.tscn")
			check(bool(resumed.get_node("RewardChest").get("is_open")), "the reopened preparation room keeps its chest open")
			check(str(resumed.get_node("LevelGate").get("next_level_path")) == RunMode.LAYER1_BOSS_ROOM, "the reopened combined room still skips the duplicate reward room")
		loot.erase("early:1:pompeii_reward")
		if workshop:
			var safety: Node = await _enter(safety_path)
			check(str(safety.get_node("LevelGate").get("next_level_path")) == RunMode.LAYER1_BOSS_ROOM, "the battle workshop leads to the floor-one boss")

## 第3章章首按战斗模式第二层取规则，不播碎骨高台教学。
func _battle_chapter3_case() -> void:
	_begin("battle")
	var quarry: Node = await _enter("res://scene/chapter3/chapter3_quarry.tscn")
	check(quarry.scene_file_path == "res://scene/battle/layer2/layer2_quarry.tscn", "battle quarry uses the layer 2 directory and filename")
	check(is_equal_approx(float(quarry.get_meta(&"ordinary_enemy_hp_multiplier", 0.0)), 1.25) and is_equal_approx(float(quarry.get_meta(&"boss_hp_multiplier", 0.0)), 1.0), "battle layer 2 uses the chapter 2 health multipliers")
	var baoling: PackedScene = load("res://resources/enemies/drone/enemy_drone_baoling.tscn") as PackedScene
	var swapped: PackedScene = quarry.get_node("WaveSpawner").call("_substituted", baoling) as PackedScene
	check(swapped != null and swapped.resource_path.get_file() == "enemy_sarkaz_archer.tscn", "battle layer 2 replaces Baoling drones")
	check(str(root.get_node("SaveManager").call("floor_label", quarry.scene_file_path)) == "第二层", "battle chapter 3 is labelled layer 2")
	var canyon_level: Resource = load("res://resources/config/battle_chapter3_level_3.tres") as Resource
	var canyon_scene: String = FileAccess.get_file_as_string("res://scene/battle/layer2/layer2_canyon.tscn")
	check(canyon_level != null and (canyon_level.get("waves") as Array).size() == 5 and canyon_scene.contains("/battle_chapter3_level_3.tres"), "the canyon fields five waves")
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
	check(room.scene_file_path == "res://scene/battle/layer2/layer2_reward0.tscn" and RunMode.canonical(room.scene_file_path) == AFTER_FLOOR1, "battle supply room keeps its route identity")
	var ground: TileMapLayer = room.get_node("GroundTileMapLayer") as TileMapLayer
	check(ground.get_used_rect().size == Vector2i(18, 12), "battle supply room uses the standard reward-room size")
	check(get_nodes_in_group(&"tactical_platform").is_empty(), "battle supply room has no practice platform")
	check(str(room.get("practice_stage")) == "done", "battle mode skips the platform practice")
	check(bool(room.get_node("LevelGate").get("gate_active")), "battle supply exit opens on entry")
	var chest: Node2D = room.get_node_or_null("RewardChest") as Node2D
	check(chest != null, "battle supply room has a chest")
	if chest == null:
		return
	check(chest.position == Vector2(152, 72), "battle supply chest sits on the center marker")
	Input.action_press(&"move_up")
	for frame: int in range(30):
		if bool(chest.call("in_reach")):
			break
		await physics_frame
	Input.action_release(&"move_up")
	check(bool(chest.call("try_open")), "the active operator can walk up and open the supply chest")
	var flow: Node = room.get_node("EarlyFloorFlow")
	var loot_key: String = str(flow.get("loot_key"))
	var rewards: Script = load("res://scene/chapter4/chapter4_rewards.gd")
	var items: Array = rewards.call("items", loot_key)
	check(items.size() == 1 and str(items[0]["kind"]) == "collectible", "the chest offers one collectible")
	if items.size() == 1:
		var loot_ui: Node = flow.get("loot_ui") as Node
		loot_ui.call("claim_item", str(items[0]["id"]))
		var claimed: Array = rewards.call("items", loot_key)
		check(bool(claimed[0]["claimed"]), "the collectible can be claimed")
		loot_ui.call("close_loot")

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
	var supply: Node = await _enter(AFTER_FLOOR1)
	check(CollectibleCatalog.current_chapter() == 3, "story chapter 3 keeps chapter rules")
	check(supply.scene_file_path == AFTER_FLOOR1 and supply.has_node("PracticePlatform"), "story supply room keeps its practice platform")

## 用真实F1入口跳关、跳波并走战后出口，验证本局模式贯穿整个流程。
func _battle_dev_jump_case() -> void:
	var dev: Node = root.get_node("DevMenu")
	var state: Node = root.get_node("GameState")
	var entries: Array = dev.call("room_entries")
	var centurion_copy: String = "res://scene/battle/layer2/layer2_heart.tscn"
	var targets: Dictionary = {
		RunMode.LAYER2_BOSS_ROOM: centurion_copy,
		RunMode.LAYER2_SENTINEL_ROOM: RunMode.LAYER2_SENTINEL_ROOM,
		RunMode.LAYER2_PIERCER_ROOM: RunMode.LAYER2_PIERCER_ROOM,
	}
	for entry: Dictionary in entries:
		var path: String = str(entry["path"])
		if not targets.has(path):
			continue
		_begin(RunMode.BATTLE)
		state.set("run_timer_active", true)
		state.set("crisis_level", 4)
		## 即使本局抽中其他Boss，F1明确点名的房间也要照选。
		state.get("chapter4_events")[RunMode.LAYER2_BOSS_KEY] = {"boss": "piercer"}
		dev.call("_goto_level", entry)
		await scene_changed
		for frame: int in range(8):
			await physics_frame
		check(current_scene.scene_file_path == str(targets[path]), "F1 loads the selected battle boss: " + path)
		check(RunMode.is_battle() and int(state.get("crisis_level")) == 4, "F1 preserves battle mode and crisis 4")
		targets.erase(path)
		await _settle()
		await _follow_dev_boss_exit(dev, RunMode.LAYER3_START)
	check(targets.is_empty(), "F1 offers all three layer 2 boss rooms")

## 用剧情0档检验F1仍按剧情模式接第4章。
func _story_dev_jump_case() -> void:
	_begin(RunMode.STORY)
	var state: Node = root.get_node("GameState")
	state.set("run_timer_active", true)
	var dev: Node = root.get_node("DevMenu")
	for entry: Dictionary in dev.call("room_entries"):
		if entry["path"] != RunMode.LAYER2_BOSS_ROOM:
			continue
		dev.call("_goto_level", entry)
		await scene_changed
		for frame: int in range(8):
			await physics_frame
		check(current_scene.scene_file_path == RunMode.LAYER2_BOSS_ROOM, "F1 story jump loads the story Centurion")
		check(RunMode.is_story() and int(state.get("crisis_level")) == 0, "F1 preserves story mode and crisis 0")
		await _settle()
		check(current_scene.get_node("LevelGate").get("next_level_path") == "res://scene/chapter4/chapter4_room.tscn", "story Centurion leads to chapter 4")
		return
	check(false, "F1 offers the story Centurion")

## 结束波次、推进实际战后对白，随后用主控触发出口。
func _follow_dev_boss_exit(dev: Node, destination: String) -> void:
	var room: Node = current_scene
	var spawner: Node = room.get_node("WaveSpawner")
	var waves: Array = spawner.get("level_config").get("waves")
	if room.scene_file_path == RunMode.LAYER2_SENTINEL_ROOM:
		## 跳波会释放驻场哨兵且绕开持旗交接。用真实致死和物理帧推进本房。
		for member: Node in room.get_node("MainlineSquad").get("members"):
			member.set("dev_invincible", true)
		## 各波带延时编队，按战斗时间加速等待，保留持旗门槛与完整的交接过程。
		var previous_time_scale: float = Engine.time_scale
		Engine.time_scale = 4.0
		var clear_deadline: int = Time.get_ticks_msec() + 30000
		while Time.get_ticks_msec() < clear_deadline and bool(spawner.get("deferred_final_clear")):
			for enemy: Node in get_nodes_in_group(&"enemy"):
				if room.is_ancestor_of(enemy) and not bool(enemy.get("is_dead")):
					enemy.call("_take_damage", 9999.0)
			await physics_frame
		Engine.time_scale = previous_time_scale
	else:
		for wave: int in range(waves.size() + 1):
			if int(spawner.call("get_current_wave_index")) >= waves.size():
				break
			dev.call("_skip_wave")
			await process_frame
	if RunMode.content_scene(room.scene_file_path) == RunMode.LAYER2_BOSS_ROOM:
		## 百夫长驻场与两批定时增援也走房间自己的清场逻辑。
		dev.call("_skip_wave")
		await process_frame
		room.call("_process", 20.0)
		for enemy: Node in spawner.get("_alive_enemies").duplicate():
			if is_instance_valid(enemy):
				enemy.queue_free()
		await process_frame
	var gate: Node = room.get_node("LevelGate")
	var loot: Node = room.get_node("EarlyFloorFlow").get("loot_ui")
	var deadline: int = Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < deadline:
		if bool(gate.get("gate_active")) and not bool(loot.get("presentation_busy")) and paused:
			break
		_dialogues(room)
		await create_timer(0.02, true, false, true).timeout
	check(bool(gate.get("gate_active")) and not bool(loot.get("presentation_busy")), "boss clear opens the exit")
	check(str(gate.get("next_level_path")) == destination, "boss exit targets the next floor")
	loot.call("close_loot")
	var squad: Node = room.get_node("MainlineSquad")
	gate.call("_try_transition", squad.get("members")[int(squad.get("controlled_index"))])
	deadline = Time.get_ticks_msec() + 10000
	while (current_scene == null or current_scene == room) and Time.get_ticks_msec() < deadline:
		await create_timer(0.02, true, false, true).timeout
	check(current_scene != null and current_scene.scene_file_path == destination, "boss exit arrives at the battle layer 3 start")
	## 让第三层完成入场初始化再跳到下一例。
	for frame: int in range(8):
		await physics_frame

## 真实关底图执行四波，波次和Boss动作照常推进，以直接伤害清除测试目标。
func _hound_boss_case() -> void:
	_begin("battle")
	var state: Node = root.get_node("GameState")
	var events: Dictionary = state.get("chapter4_events")
	var chosen: String = RunMode.scene_for(RunMode.LAYER1_BOSS_ROOM)
	check(chosen in [RunMode.LAYER1_HOUND_ROOM, "res://scene/battle/layer1/layer1_4.tscn"], "floor-one boss draw")
	check(RunMode.scene_for(RunMode.LAYER1_BOSS_ROOM) == chosen and events.has(RunMode.LAYER1_BOSS_KEY), "floor-one draw is frozen")
	events[RunMode.LAYER1_BOSS_KEY] = {"boss": "rabid_hound_promax"}
	check(RunMode.scene_for(RunMode.LAYER1_BOSS_ROOM, false).ends_with("/layer1_4.tscn"), "explicit Pompeii jump skips draw")
	var room: Node = await _enter(RunMode.LAYER1_BOSS_ROOM)
	check(room.scene_file_path == RunMode.LAYER1_HOUND_ROOM and RunMode.canonical(room.scene_file_path) == RunMode.LAYER1_BOSS_ROOM, "hound boss room identity")
	check(str(root.get_node("SaveManager").call("room_title", room)) == "见利忘义" and _roles(room).size() == 3, "hound room title and squad")
	check(RoomPresentation.is_boss_destination(room.scene_file_path), "hound room is a boss destination")
	var flow: Node = room.get_node("EarlyFloorFlow")
	var gate: Node = room.get_node("LevelGate")
	check(flow.loot_key == "early:1:floor1_4" and str(gate.get("next_level_path")) == AFTER_FLOOR1, "hound shares floor-one boss loot and exits to layer 2")
	var squad: Node = room.get_node("MainlineSquad")
	var members: Array = squad.get("members")
	for actor: Node2D in members:
		actor.dev_invincible = true
		actor.set_physics_process(false)
	var spawner: Node = room.get_node("WaveSpawner")
	var config: LevelConfig = spawner.get("level_config") as LevelConfig
	check(config.waves.size() == 4, "four authored waves")
	var platform: Node2D = room.get_node("BattlePlatform1") as Node2D
	var ground: TileMapLayer = room.get_node("GroundTileMapLayer") as TileMapLayer
	var actor_canvas: Node2D = members[0] as Node2D
	check(ground.z_index < platform.z_index and platform.z_index < actor_canvas.z_index, "platform draws above the floor and below the party")
	var second_hounds: int = 0
	var second_other: int = 0
	for group: SpawnGroup in config.waves[1].spawn_groups:
		for entry: SpawnEntry in group.spawn_entries:
			if entry.enemy_scene.resource_path == EnemyPaths.scene_path("enemy_reunion_hound"):
				second_hounds += entry.count
			else:
				second_other += entry.count
	check(second_hounds > second_other, "hounds are the majority of wave two")
	var saw_wave: Dictionary = {}
	var saw_boss: bool = false
	var saw_second_hound: bool = false
	## 固定掉落抽签结果，用真实致死、清波及搜刮入口核对追加。
	var claims: Dictionary = state.get("collectible_boss_claims")
	var boss_key: String = "rabid_hound_promax"
	for frame: int in range(3000):
		if flow.completed:
			break
		var wave: int = int(spawner.get("_current_wave_index"))
		for node: Node in get_nodes_in_group(&"enemy"):
			var enemy: Node = node
			if enemy == null or enemy.is_dead:
				continue
			saw_wave[wave] = true
			if wave == 1 and enemy.config.is_hound:
				saw_second_hound = true
			if enemy.config.enemy_type == EnemyConfig.EnemyType.BOSS:
				saw_boss = true
				check(wave == 2 and enemy.max_hp == 180 and enemy.config.touch_damage == 1.5, "boss spawns in wave three with authored stats")
				check(enemy.get_defense() == 0.0 and enemy.get_magic_resistance() == 0.0, "boss defenses are zero")
				await _hound_actions_and_vaccine(room, enemy, members)
				enemy._take_damage(999.0)
				check(enemy.is_dead and enemy.animated_sprite.animation == &"death" and claims.has(boss_key), "lethal hit plays death and settles exclusive claim")
				claims[boss_key]["collectible_id"] = "C072"
				claims[boss_key]["pending_loot"] = true
			else:
				enemy._take_damage(999.0)
		await physics_frame
	check(saw_wave.size() == 4 and saw_boss and saw_second_hound and flow.completed, "real spawner runs all four waves and clears")
	var loot: Node = flow.get("loot_ui")
	var deadline: int = Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline and (bool(loot.get("presentation_busy")) or not paused):
		await process_frame
	check(bool(gate.get("gate_active")) and paused and not bool(loot.get("presentation_busy")), "hound clear opens exit and presents loot")
	var drops: int = 0
	var rewards: Script = load("res://scene/chapter4/chapter4_rewards.gd")
	for item: Dictionary in rewards.call("items", flow.loot_key):
		if bool(item.get("boss_drop", false)) and item.get("collectible_id") == "C072":
			drops += 1
			check(bool(rewards.call("claim_item", flow.loot_key, str(item["id"]))), "vaccine can be claimed from boss loot")
	check(drops == 1 and int(state.get("collectibles").get("C072", 0)) == 1, "vaccine is listed and granted once in the real room")
	loot.call("close_loot")
	for safety_path: String in ["res://scene/floor1/floor1_reward.tscn", "res://scene/events/floor1_event_workshop.tscn"]:
		var safety: Node = await _enter(safety_path)
		check(str(safety.get_node("LevelGate").get("next_level_path")) == AFTER_FLOOR1, "old post-boss safety checkpoint continues to layer 2")

## 在开阔处跑完攻击动画，再检查疫苗随最后一条猎犬离场关闭额外防御。
func _hound_actions_and_vaccine(room: Node, boss: Node2D, members: Array) -> void:
	var actor: Node2D = members[0] as Node2D
	for member: Node2D in members:
		member.global_position = Vector2(280, 248) if member == actor else Vector2(200, 280)
	boss.global_position = Vector2(160, 248)
	boss.call("_return_to_run")
	boss.set("_recovery", 0.0)
	boss.set("_combat_target", actor)
	boss.set("_target_switch_left", 5.0)
	actor.dev_invincible = false
	actor.is_invincible = false
	actor.shield_cells = 0
	var hp: float = float(actor.current_hp)
	var start: Vector2 = boss.global_position
	var furthest: float = start.x
	var hop_start: float = 0.0
	var hop_hp: float = 0.0
	var saw_pounce: bool = false
	var pounce_hp: float = hp
	var saw_bite: bool = false
	var saw_hop: bool = false
	for frame: int in range(240):
		await physics_frame
		var action: StringName = boss.get("_action")
		furthest = maxf(furthest, boss.global_position.x)
		if action == &"pounce":
			if not saw_pounce:
				check(is_equal_approx(float(boss.get("_pounce_cooldown_left")), 4.5), "pounce starts its 4.5 second cooldown")
			saw_pounce = true
			pounce_hp = minf(pounce_hp, float(actor.current_hp))
		saw_bite = saw_bite or action == &"bite"
		if action == &"backhop" and not saw_hop:
			saw_hop = true
			hop_start = boss.global_position.x
			hop_hp = float(actor.current_hp)
		if saw_hop and action == &"run":
			break
	check(saw_pounce and furthest > start.x + 76.0 and pounce_hp < hp, "pounce=%s forward=%.2f initial_hp=%.2f pounce_hp=%.2f" % [saw_pounce, furthest - start.x, hp, pounce_hp])
	check(saw_bite and saw_hop and boss.global_position.x < hop_start - 12.0 and is_equal_approx(actor.current_hp, hop_hp), "bite=%s hop=%s retreat=%.2f hop_hp=%.2f after_hp=%.2f" % [saw_bite, saw_hop, hop_start - boss.global_position.x, hop_hp, actor.current_hp])
	actor.global_position = boss.global_position + Vector2(110, 0)
	boss.set("_recovery", 0.0)
	await physics_frame
	await physics_frame
	check(boss.get("_action") == &"run" and float(boss.get("_pounce_cooldown_left")) > 0.0, "pounce cannot restart within its cooldown")
	actor.dev_invincible = true
	var close_start: Vector2 = Vector2(160, 248)
	boss.global_position = close_start
	actor.global_position = close_start + Vector2(40, 0)
	boss.set("_pounce_cooldown_left", 0.0)
	boss.set("_recovery", 0.0)
	boss.set("_target_switch_left", 5.0)
	var close_travel: float = 0.0
	var close_hit: bool = false
	for frame: int in range(60):
		await physics_frame
		if boss.get("_action") == &"pounce":
			close_travel = maxf(close_travel, boss.global_position.x - close_start.x)
			close_hit = close_hit or not (boss.get("_hit_targets") as Dictionary).is_empty()
		elif close_travel > 0.0:
			break
	check(close_hit and close_travel >= 56.0 and close_travel < 66.0, "close hit continues to one body length: %.2f" % close_travel)
	var state: Node = root.get_node("GameState")
	var owned: Dictionary = state.get("collectibles")
	var defense: float = state.call("get_defense_bonus")
	var resistance: float = state.call("get_magic_resistance_bonus")
	owned["C072"] = 1
	for member: Node2D in members:
		check(is_equal_approx(member.get_magic_resistance(), resistance + 1.0), "vaccine adds one resistance to each team member")
	check(is_equal_approx(float(state.call("get_defense_bonus")), defense + 1.0), "boss activates vaccine defense")
	boss.remove_from_group(&"hound_enemy")
	for node: Node in get_nodes_in_group(&"hound_enemy"):
		if room.is_ancestor_of(node):
			node.queue_free()
	await process_frame
	check(is_equal_approx(float(state.call("get_defense_bonus")), defense), "no living hound removes only the conditional defense")
	boss.add_to_group(&"hound_enemy")
	owned.erase("C072")
