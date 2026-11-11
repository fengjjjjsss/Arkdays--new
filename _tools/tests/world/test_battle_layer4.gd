## ===== 战斗模式第四层：第三层出口接入、门战讲解移到第三层、规则层、加量编制与先行一步 =====
## 依赖 autoload 的脚本一律在运行时 load，测试脚本本身不静态引用它们。
extends "res://_tools/tests/support/test_harness.gd"

const REGISTRY: String = "res://resources/config/chapter4_rooms.json" ## 第四层注册表。
const CATALOG: String = "res://resources/config/chapter4_unit_catalog.gd" ## 第四层编制目录。
const BAKE: String = "res://_tools/data/bake_battle_chapter4_encounters.gd" ## 加量编制的派生规则。
const DIALOGUE: String = "res://scene/systems/campaign_dialogue.gd" ## 剧情旁支。
const CHAPTER4_ENTRY: String = "res://scene/chapter4/chapter4_room.tscn" ## 第四层入口。
const CHAPTER4_START: String = "res://scene/chapter4/chapter4_start.tscn" ## 第四层初始房。

## 等autoload进入树后运行。
func _initialize() -> void:
	_run.call_deferred()

## 依次覆盖对白、入口、编制与先行一步。
func _run() -> void:
	root.get_node("RoomFade").set("force_fade", true)
	_dialogue_case()
	await _entry_case()
	_encounter_data_case()
	await _encounter_room_case()
	_scout_case()
	if current_scene != null:
		current_scene.queue_free()
		current_scene = null
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.1).timeout
	print("BATTLE_LAYER4 checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

## 战斗模式正式开局状态。
func _begin(mode: String = "battle") -> Node:
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	state.set("crisis_level", 2)
	state.set("run_mode", mode)
	state.set("kingslayer_unlocked", true)
	state.set("skullshatterer_unlocked", true)
	return state

## 第4章开场：剧情模式整段十句（第4句交代核心城钥匙）；战斗模式第四层只播前两句，门战六句原样在第三层初始房播放。
func _dialogue_case() -> void:
	var dialogue: Script = load(DIALOGUE) as Script
	_begin("story")
	var story: Resource = dialogue.call("story_lines", "chapter4_intro") as Resource
	var full: Array = story.get("lines") as Array
	check(full.size() == 10 and str(full[3].get("text")).contains("核心城的钥匙"), "story mode keeps the whole chapter 4 opening and mentions the core city key: %d" % full.size())
	_begin()
	var opening: Array = (dialogue.call("story_lines", "chapter4_intro") as Resource).get("lines") as Array
	var gates: Array = (dialogue.call("story_lines", "battle_layer3_gates") as Resource).get("lines") as Array
	check(opening.size() == 2 and str(opening[0].get("text")) == str(full[0].get("text")) and str(opening[1].get("text")) == str(full[1].get("text")), "battle layer 4 opening keeps only the first two lines")
	check(gates.size() == 6 and gates == full.slice(4, 10), "the six gate-war lines move to the layer 3 start room unchanged")
	var intro: Array = (dialogue.call("story_lines", "battle_layer3_intro") as Resource).get("lines") as Array
	var intro_text: String = ""
	for line: Resource in intro:
		intro_text += str(line.get("text"))
	check(intro_text.contains("部下") and intro_text.contains("核心城的钥匙"), "the layer 3 opening introduces the men and the key")
	check(bool(dialogue.call("has_story", "battle_layer3_gates")) and not bool(dialogue.call("has_story", "battle_layer4_missing")), "sliced stories are registered")
	check((story.get("lines") as Array).size() == 10, "battle variants never edit the shared dialogue resource")

## 推进真实对白，不覆盖剧情状态标记。
func _advance_dialogues(node: Node) -> void:
	if node is SquadDialogue and bool(node.get("_playing")):
		node.call("_process", 100.0)
	for child: Node in node.get_children():
		_advance_dialogues(child)

## 第三层Boss出口指向的入口在新路线下进入第四层初始房：三人组、第四层标签与规则层，开场三句播完，不播操作指引。
func _entry_case() -> void:
	var state: Node = _begin()
	var layer3_room: GDScript = load("res://scene/battle/layer3/layer3_room.gd") as GDScript
	check(str(layer3_room.get_script_constant_map()["CHAPTER4_ENTRY"]) == CHAPTER4_ENTRY, "layer 3 Boss exit targets the layer 4 entry")
	check(change_scene_to_file(CHAPTER4_ENTRY) == OK, "layer 4 entry loads")
	var deadline: int = Time.get_ticks_msec() + 6000
	while (current_scene == null or current_scene.scene_file_path != CHAPTER4_START) and Time.get_ticks_msec() < deadline:
		await process_frame
	var room: Node = current_scene
	check(room != null and room.scene_file_path == CHAPTER4_START, "a fresh layer 4 route enters the layer 4 start room")
	if room == null:
		return
	deadline = Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline:
		_advance_dialogues(room)
		var hud: Node = room.get_node_or_null("UI")
		var squad: Node = room.get_node_or_null("MainlineSquad")
		if (hud == null or not bool(hud.get("level_intro_playing"))) and (squad == null or not bool(squad.get("cinematic"))) and room.get_node_or_null("CampaignDialogue") == null and bool(room.get_node("LevelGate").get("gate_active")):
			break
		await create_timer(0.02, true, false, true).timeout
	var seen: Dictionary = state.get("campaign_dialogue_seen") as Dictionary
	check(bool(seen.get("chapter4_intro", false)) and not seen.has("guide_floor4_orders"), "layer 4 opening plays and the order guide is skipped")
	check(bool(room.get_node("LevelGate").get("gate_active")) and not (state.get("chapter4_route_state") as Dictionary).is_empty(), "layer 4 start opens its exit on a fresh route")
	var squad_node: Node = room.get_node_or_null("MainlineSquad")
	check(squad_node != null and (squad_node.get("members") as Array).size() == 3, "the trio enters layer 4")
	check(str(root.get_node("SaveManager").call("floor_label", CHAPTER4_START)) == "第四层", "chapter 4 content is labelled layer 4")
	var collectibles: Script = load("res://scene/items/collectible_catalog.gd") as Script
	check(int(collectibles.call("current_chapter")) == 4 and int(collectibles.call("content_chapter")) == 4, "layer 4 runs on layer 4 rules")

## 加量编制：原波次、门与槽位原样保留，只在规定波次末尾追加小队；人数、种子与峰值一致，第四层插曲槽仍对得上。
func _encounter_data_case() -> void:
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(REGISTRY))
	var catalog: Script = load(CATALOG) as Script
	var additions: Dictionary = (load(BAKE) as GDScript).get_script_constant_map()["ADDITIONS"] as Dictionary
	var overridden: Array[String] = []
	for entry: Dictionary in registry["rooms"]:
		var room_id: String = str(entry["id"])
		var tier: String = str(entry["tier"])
		if not entry.has("battle_encounter_path"):
			check(tier not in ["normal", "hard"], "every normal and hard map has a battle encounter: " + room_id)
			continue
		overridden.append(room_id)
		var source: Resource = load(str(entry["encounter_path"]))
		var derived: Resource = load(str(entry["battle_encounter_path"]))
		check(derived != null and str(derived.get("room_id")) == room_id, "battle encounter belongs to " + room_id)
		if derived == null:
			continue
		var planned: Array = additions.get(tier, []) as Array
		var source_waves: Array = source.get("waves") as Array
		var waves: Array = derived.get("waves") as Array
		var ok: bool = waves.size() == source_waves.size() and derived.get("checkpoint_routes") == source.get("checkpoint_routes")
		var added_actors: int = 0
		var peak: int = 0
		for index: int in range(mini(waves.size(), source_waves.size())):
			var before: Dictionary = source_waves[index] as Dictionary
			var after: Dictionary = waves[index] as Dictionary
			var extra: Array[String] = []
			var total: int = 0
			var seeds_seen: Dictionary = {}
			for gate: Variant in (after["gates"] as Dictionary).keys():
				var old_templates: Array = (before["gates"] as Dictionary).get(gate, []) as Array
				var new_templates: Array = (after["gates"] as Dictionary)[gate] as Array
				var rosters: Array = (after["rosters"] as Dictionary)[gate] as Array
				var seeds: Array = (after["seeds"] as Dictionary)[gate] as Array
				ok = ok and new_templates.slice(0, old_templates.size()) == old_templates and rosters.slice(0, old_templates.size()) == ((before["rosters"] as Dictionary)[gate] as Array)
				ok = ok and rosters.size() == new_templates.size() and seeds.size() == new_templates.size()
				for slot: int in range(new_templates.size()):
					total += (rosters[slot] as Array).size()
					ok = ok and not seeds_seen.has(seeds[slot])
					seeds_seen[seeds[slot]] = true
					if slot >= old_templates.size():
						extra.append(str(new_templates[slot]))
						added_actors += (rosters[slot] as Array).size()
						ok = ok and Array(rosters[slot]) == Array(catalog.call("roster", str(new_templates[slot]), int(seeds[slot])))
			var expected: Array[String] = []
			if index < planned.size():
				expected.append(str(planned[index]))
			ok = ok and extra == expected and int(after["hostile_count"]) == total and str(after["name"]) == str(before["name"])
			peak = maxi(peak, total)
		check(ok, "battle encounter appends only the planned squads in " + room_id)
		check(int(derived.get("peak_budget")) == peak and added_actors > 0, "battle encounter population and peak budget in %s (+%d)" % [room_id, added_actors])
	check(overridden.size() == 11, "six normal and five hard maps carry battle encounters: %d" % overridden.size())
	var interludes: Script = load("res://scene/systems/battle_interlude.gd") as Script
	var rows: int = 0
	for value: Variant in (interludes.call("config") as Dictionary)["candidates"]:
		var row: Dictionary = value as Dictionary
		if int(row.get("floor", 0)) != 4 or not ResourceLoader.exists("res://resources/config/battle_chapter4_%s.tres" % str(row["room"])):
			continue
		rows += 1
		var wave: Dictionary = ((load("res://resources/config/battle_chapter4_%s.tres" % str(row["room"])) as Resource).get("waves") as Array)[int(row["wave"])] as Dictionary
		var templates: Array = (wave["gates"] as Dictionary).get(str(row["gate"]), []) as Array
		check(int(row["slot"]) < templates.size() and str(templates[int(row["slot"])]) == str(row["replaces"]), "layer 4 interlude slot still matches the battle encounter " + str(row["id"]))
	check(rows > 0, "layer 4 interludes cover battle encounters: %d" % rows)

## 把门战图装进树（停住进程，不自动开战），返回房间。
func _mount(path: String) -> Node2D:
	var room: Node2D = (load(path) as PackedScene).instantiate() as Node2D
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	current_scene = room
	await physics_frame
	await physics_frame
	return room

## 卸下房间：先等房间真正释放，再清空 current_scene，避免队友AI在释放前一帧读到空场景。
func _unmount(room: Node) -> void:
	room.queue_free()
	await process_frame
	await physics_frame
	current_scene = null

## 真实房间：战斗模式改读加量编制并按编制出兵；剧情模式仍用原编制。
func _encounter_room_case() -> void:
	load("res://scene/systems/battle_interlude.gd").call("set_forced", {"none": true})
	_begin("story")
	var story_room: Node2D = await _mount("res://scene/chapter4/chapter4_normal_1.tscn")
	check((story_room.get("encounter") as Resource).resource_path == "res://resources/config/chapter4_normal_1.tres", "story mode keeps the chapter 4 encounter")
	await _unmount(story_room)
	for room_id: String in ["normal_1", "hard_2"]:
		_begin()
		var room: Node2D = await _mount("res://scene/chapter4/chapter4_%s.tscn" % room_id)
		var encounter: Resource = room.get("encounter") as Resource
		check(encounter.resource_path == "res://resources/config/battle_chapter4_%s.tres" % room_id, "battle mode reads the reinforced encounter in " + room_id)
		var battle: Variant = room.get_node("WaveSpawner")
		battle.rules = battle.rules.duplicate(true)
		battle.rules.max_support_units = 0
		battle._start_next_wave()
		battle._schedule_hostile_batch(99.0)
		var actual: int = 0
		for unit: Node in battle.units:
			if str(unit.get("team")) == "enemy":
				actual += (unit.get("members") as Array).size()
		var first: Dictionary = (encounter.get("waves") as Array)[0] as Dictionary
		check(actual == int(first["hostile_count"]), "reinforced first wave deploys in full in %s: %d / %d" % [room_id, actual, int(first["hostile_count"])])
		await _unmount(room)
	load("res://scene/systems/battle_interlude.gd").call("set_forced", {})

## 第四层先行一步：战斗模式在第五层初始房归队。
func _scout_case() -> void:
	_begin()
	var transactions: Script = load("res://scene/events/event_transactions.gd") as Script
	check(int(transactions.call("scout_next_floor", 4)) == 5 and str(transactions.call("scout_return_scene", 5)) == "res://scene/chapter5/chapter5_start.tscn", "layer 4 scout returns at the layer 5 start room")
