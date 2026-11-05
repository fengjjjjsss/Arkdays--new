## ===== Campaign real-room flow acceptance; debug wave skip is not balance testing =====
extends "res://_tools/tests/support/test_harness.gd"
var state: Node = null ## Real autoload.
var rooms_seen: Array[String] = [] ## Actual scene sequence.
var tiers_seen: Array[String] = [] ## Actual fourth-floor tiers.
var dialogue_lines: int = 0 ## Real dialogue advances.
var early_counts: Dictionary = {2: 0, 3: 0} ## Actual formal route room counts.
var run_seed: int = 731 ## 可复现随机种子。
var branch_mode: int = -1 ## -1保留原覆盖，其余交替选路。
var occupy_enabled: bool = true ## 覆盖清敌与占领两种胜利。
var title_checks: Dictionary = {} ## One real title input-lock assertion per scene.

## Start after autoload initialization.
func _initialize() -> void:
	_run.call_deferred()

## Record meaningful failures with room context.
## Advance one actual SquadDialogue line; its production callback completes the story.
func _advance_dialogues(node: Node) -> void:
	if node is SquadDialogue and bool(node.get("_playing")):
		node.call("_process", 100.0)
		dialogue_lines += 1
	for child: Node in node.get_children():
		_advance_dialogues(child)

## Chapter four combat rooms expose a descriptor; early event rooms also have completion callbacks.
func _fourth(room: Node) -> bool:
	return room.get("descriptor") is Dictionary

## Dispatch actual pressed/released input through the viewport.
func _key(code: Key) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	await process_frame
	event = InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = false
	Input.parse_input_event(event)
	await process_frame

## Preserve real frame processing and banner wall clock.
func _pump() -> void:
	if current_scene != null:
		var ui: Node = current_scene.get_node_or_null("UI")
		if ui != null and bool(ui.get("level_intro_playing")) and not title_checks.has(current_scene.scene_file_path):
			title_checks[current_scene.scene_file_path] = true
			check(current_scene.process_mode == Node.PROCESS_MODE_DISABLED, "title disables room input: " + current_scene.scene_file_path)
			for actor: Node in get_nodes_in_group("player"):
				check(not actor.can_process(), "title freezes actor " + actor.name)
		_advance_dialogues(current_scene)
	await create_timer(0.02, true, false, true).timeout

## Wait for title and story readiness without changing cinematic or seen flags.
func _settle() -> void:
	for frame: int in range(12):
		await _pump()
	for frame: int in range(400):
		var room: Node = current_scene
		if room == null:
			await _pump()
			continue
		if bool(root.get_node("RoomFade").get("busy")):
			await _pump()
			continue
		var ui: Node = room.get_node_or_null("UI")
		var squad: Node = room.get_node_or_null("MainlineSquad")
		if (ui == null or not bool(ui.get("level_intro_playing"))) and (squad == null or not bool(squad.get("cinematic"))) and room.get_node_or_null("CampaignDialogue") == null:
			return
		await _pump()
	check(false, "entry/story timeout " + current_scene.scene_file_path)

## Retrieve actual controlled actor for exit validation.
func _main(room: Node) -> Node:
	var squad: Node = room.get_node_or_null("MainlineSquad")
	if squad != null:
		var members: Array = squad.get("members")
		return members[int(squad.get("controlled_index"))] if not members.is_empty() else null
	return room.get_node_or_null("Player")

## Check live resources and persistent squad at each actual room.
func _record_room() -> void:
	var room: Node = current_scene
	rooms_seen.append(room.scene_file_path)
	print("CAMPAIGN_ROOM ", rooms_seen.size(), " ", room.scene_file_path)
	print("CAMPAIGN_ROUTE ", JSON.stringify({"early":state.get("early_floor_route_state"), "fourth":state.get("chapter4_route_state")}))
	var flow: Node = room.get_node_or_null("EarlyFloorFlow")
	if flow != null and flow.get("route") != null:
		var chapter: int = int(flow.get("chapter"))
		early_counts[chapter] = int(early_counts[chapter]) + 1
	check(room.get_node_or_null("GroundTileMapLayer") != null, "authored ground exists")
	check(_main(room) != null, "live controlled actor exists")
	var bgm: AudioStreamPlayer = root.get_node("AudioManager/BGM") as AudioStreamPlayer
	check(bgm.stream != null and (bgm.playing or paused), "room music is live or paused with loot")
	if _fourth(room):
		var tier: String = str(room.get("descriptor")["tier"])
		if not tiers_seen.has(tier):
			tiers_seen.append(tier)
		var expected: AudioStream = root.get_node("AudioManager").call("bgm_for_scene", room.scene_file_path, str(room.get("room_id")))
		check(bgm.stream == expected, "fourth-floor authored music mapping")
		check((room.get_node("MainlineSquad").get("members") as Array).size() == 3, "three recruited members persist")

## Real developer skip API still emits production completion and story signals.
func _clear_combat(room: Node) -> void:
	if room.get("start_floor") != null:
		return
	if room.get("event_floor") != null:
		room.call("_on_room_completed", "event")
		return
	var battle: Node = room.get_node_or_null("WaveSpawner")
	if battle == null:
		return
	if _fourth(room):
		if str(room.get("descriptor")["tier"]) == "event":
			room.call("_on_room_completed", "event")
			return
		if str(room.get("descriptor")["tier"]) in ["shop", "reward"]:
			return
		for wave: int in range(20):
			if bool(battle.get("completed")):
				break
			battle.call("force_complete_current_wave")
			await _pump()
	else:
		if room.get("reward_room") == true or (room.get_node_or_null("EarlyFloorFlow") != null and room.get_node("EarlyFloorFlow").get("shop_ui") != null):
			return
		var config: Resource = battle.get("level_config")
		var wave_count: int = (config.get("waves") as Array).size()
		for wave: int in range(wave_count + 1):
			battle.call("force_complete_current_wave")
			await _pump()
			if int(battle.get("_current_wave_index")) >= wave_count:
				break
		if room.scene_file_path.ends_with("chapter3_heart.tscn"):
			for frame: int in range(250):
				if bool(room.get("_completion_sent")):
					break
				for enemy: Node in (battle.get("_alive_enemies") as Array).duplicate():
					if is_instance_valid(enemy):
						enemy.queue_free()
				await _pump()
			check(bool(room.get("_completion_sent")), "centurion and post-death supplies complete through room controller")

## 奖励房先走到中央宝箱前按交互打开，搜刮清单才生成。
func _open_chest(room: Node) -> void:
	var chest: Node2D = room.get_node_or_null("RewardChest") as Node2D
	if chest == null or bool(chest.get("is_open")):
		return
	check(not (state.get("chapter4_loot") as Dictionary).has(str(room.get("loot_key")) if _fourth(room) else str(room.get_node("EarlyFloorFlow").get("loot_key"))), "reward chest holds loot until opened")
	for frame: int in range(400):
		var walker: Node2D = _main(room) as Node2D
		if walker != null:
			walker.global_position = chest.global_position + Vector2(0, 14)
		if bool(chest.call("try_open")):
			break
		await _pump()
	check(bool(chest.get("is_open")), "reward chest opens from its front: " + room.scene_file_path)

## Wait for presentation, then claim using the real UI with duplicate-claim guards.
func _take_loot(room: Node) -> void:
	await _open_chest(room)
	var flow: Node = room.get_node_or_null("EarlyFloorFlow")
	var loot: Node = room.get("loot_ui") if _fourth(room) else flow.get("loot_ui") if flow != null else null
	if loot == null:
		return
	await _pump()
	if bool(loot.get("presentation_busy")):
		room.get_node("LevelGate").call("_try_transition", _main(room))
		await _pump()
		check(current_scene == room, "presentation blocks real exit")
	for frame: int in range(400):
		if not bool(loot.get("presentation_busy")):
			break
		await _pump()
	check(not bool(loot.get("presentation_busy")), "banner/story returns control")
	var key: String = str(loot.get("room_key"))
	var backend: Script = load("res://scene/chapter4/chapter4_rewards.gd")
	var items: Array = backend.call("items", key)
	check(items.size() <= 12, "finite loot list")
	for item: Dictionary in items:
		if bool(item.get("claimed", false)):
			continue
		var id: String = str(item["id"])
		if str(item["kind"]) == "effect":
			loot.call("open_effect", id)
			var options: Array = backend.call("effect_options", key, id)
			if not options.is_empty():
				loot.call("choose_effect", "w_surprise_1" if options.has("w_surprise_1") else str(options[0]))
		else:
			loot.call("claim_item", id)
	var currency: int = int(state.get("originium_ingots"))
	for item: Dictionary in items:
		if str(item["kind"]) != "effect":
			check(not bool(backend.call("claim_item", key, str(item["id"]))), "claimed item cannot duplicate")
	check(int(state.get("originium_ingots")) == currency, "duplicate attempts preserve balance")
	loot.call("close_loot")
	await _pump()
	var bgm: AudioStreamPlayer = root.get_node("AudioManager/BGM") as AudioStreamPlayer
	check(bgm.stream != null and (bgm.playing or paused), "room music resumes after rewards or pauses at final victory")

## Actual support acceptance emits ownership_changed; do not forge route unlocks.
func _occupy(room: Node) -> void:
	if not occupy_enabled:
		return
	if str(room.get("descriptor")["tier"]) not in ["normal", "hard"]:
		return
	var battle: Node = room.get_node("WaveSpawner")
	var serial: int = 100000
	for door: Node in (battle.call("active_blue_doors") as Array).duplicate():
		for count: int in range(80):
			if bool(door.get("captured")):
				break
			serial += 1
			door.call("accept_support", serial)
	await _pump()

## Real exit callback commits state and changes the actual scene.
func _exit(room: Node, branch: int = 0) -> bool:
	var gate: Node = room.get_node("LevelGate")
	var flow: Node = room.get_node_or_null("EarlyFloorFlow")
	if _fourth(room):
		gate = (room.get("exits") as Array)[branch]
	elif flow != null and (flow.get("gates") as Array).size() > branch:
		gate = (flow.get("gates") as Array)[branch]
	check(bool(gate.get("gate_active")), "completed room has usable exit")
	var destination: String = str(gate.get("next_level_path"))
	var growth: Dictionary = state.get("role_effect_levels").duplicate(true)
	var relics: Dictionary = state.get("collectibles").duplicate(true)
	if OS.get_cmdline_user_args().has("--physical-exits"):
		var actor: Node2D = _main(room) as Node2D
		actor.global_position = (gate as Node2D).global_position
		var deadline: int = Time.get_ticks_msec() + 5000
		while is_instance_valid(room) and current_scene == room and Time.get_ticks_msec() < deadline:
			await physics_frame
	else:
		## 真实玩家要走到出口才会离开：先把主控放到出口上，避免停在事件选项旁被二次确认拦下。
		var walker: Node2D = _main(room) as Node2D
		if walker != null:
			walker.global_position = (gate as Node2D).global_position
		gate.call("_try_transition", walker)
	await _settle()
	check(current_scene != room, "real gate changes scene: " + destination)
	if current_scene == room:
		return false
	check(current_scene.scene_file_path == destination or destination.ends_with("chapter4_room.tscn"), "selected authored destination loaded")
	check(state.get("role_effect_levels") == growth, "run effects persist across actual exit")
	check(state.get("collectibles") == relics or current_scene.get("reward_room") == true, "relics persist across actual exit")
	return true

## Regression: automatic relic grants during the title must eventually open the real exit.
func _test_reward_title_exit() -> void:
	state.call("reset_run")
	state.set("kingslayer_unlocked", true)
	state.set("skullshatterer_unlocked", true)
	check(change_scene_to_file("res://scene/chapter3/chapter3_reward3a.tscn") == OK, "reward-title regression loads")
	await _settle()
	check(bool(current_scene.get("_reward_done")), "reward is actually granted during entry")
	check(bool(current_scene.get_node("LevelGate").get("gate_active")), "automatic reward opens exit after title")
	await _exit(current_scene)
## Complement the exclusive hidden branch with a real high-difficulty room and exit.
func _test_extreme() -> void:
	state.call("reset_run")
	state.set("kingslayer_unlocked", true)
	state.set("skullshatterer_unlocked", true)
	check(change_scene_to_file("res://scene/chapter4/chapter4_extreme_1.tscn") == OK, "high-difficulty representative loads")
	await _settle()
	_record_room()
	await _clear_combat(current_scene)
	await _settle()
	await _take_loot(current_scene)
	check(bool(current_scene.get("room_cleared")), "high-difficulty real controller completes")
	await _exit(current_scene)
## Exercise the real central Area2D, real two-second fade and final dialogue.
func _finish_finale(room: Node) -> void:
	var finale: Node = room.get_node("Chapter4Finale")
	var deadline: int = Time.get_ticks_msec() + 6000
	while str(finale.get("phase")) != "gate" and Time.get_ticks_msec() < deadline:
		await _pump()
	check(str(finale.get("phase")) == "gate" and not paused, "Boss outro opens central gate without pausing the world")
	check(int(room.get_node("UI").get("_game_state")) != 4, "Boss outro does not show obsolete VICTORY")
	var entrance: Area2D = room.get_node("FinaleEntrance") as Area2D
	var squad: Node = room.get_node("MainlineSquad")
	var members: Array = squad.get("members")
	var main: Node2D = members[int(squad.get("controlled_index"))] as Node2D
	var entries: Array[int] = [0]
	var main_id: int = main.get_instance_id()
	entrance.body_entered.connect(func(body: Node) -> void:
		if body.get_instance_id() == main_id:
			entries[0] += 1)
	entrance.process_mode = Node.PROCESS_MODE_ALWAYS
	main.process_mode = Node.PROCESS_MODE_ALWAYS
	main.set_physics_process(false)
	main.global_position = entrance.global_position + Vector2(0, 100)
	await physics_frame
	await physics_frame
	var entered_ms: int = Time.get_ticks_msec()
	main.global_position = entrance.global_position
	deadline = Time.get_ticks_msec() + 8000
	## 米莎对白后终局随换房释放：只等场景切到第五层初始房，不再读取旧终局节点。
	while is_instance_valid(room) and current_scene == room and Time.get_ticks_msec() < deadline:
		await _pump()
	check(entries[0] == 1, "Actual controlled body entered central Area2D exactly once")
	check(current_scene != null and current_scene.scene_file_path == "res://scene/chapter5/chapter5_start.tscn" and Time.get_ticks_msec() - entered_ms >= 1950, "Real two-second fade and Misha dialogue continue into the floor five start room")

## 第五层：初始房按正式路线开门并真实走进第一间；按路线直达Boss房，击败博士后走进中央蓝门到终局房。
func _finish_floor5() -> void:
	await _settle()
	var start: Node = current_scene
	rooms_seen.append(start.scene_file_path)
	var gate: Node = start.get_node("LevelGate")
	var deadline: int = Time.get_ticks_msec() + 6000
	while not bool(gate.get("gate_active")) and Time.get_ticks_msec() < deadline:
		await _pump()
	check(bool(gate.get("gate_active")) and not str(gate.get("option_id")).is_empty(), "floor five start room opens its route exits")
	if not await _exit(start):
		return
	check(not bool(current_scene.get("standalone_preview")) and int((state.get("floor5_route_state") as Dictionary).get("depth", -1)) == 1, "first floor five room runs on the formal route")
	var route: RefCounted = load("res://scene/chapter5/chapter5_route.gd").new() as RefCounted
	check(bool(route.call("restore", state.get("floor5_route_state"))), "floor five route snapshot restores")
	while int(route.get("depth")) < int(route.call("room_count")) - 1:
		route.call("choose", str((route.call("choices") as Array)[0]["id"]))
	state.set("floor5_route_state", route.call("capture"))
	check(change_scene_to_file("res://scene/chapter5/chapter5_boss.tscn") == OK, "floor five Boss arena loads")
	await scene_changed
	await _settle()
	## 博士关底：确认开战剧情后攻陷全部蓝门，博士生命归零即结束本局。
	var boss: Node = current_scene
	var briefing: Node = boss.get_node_or_null("CampaignDialogue")
	if briefing != null:
		briefing.call("_on_dialogue_finished")
	for frame: int in range(4):
		await _pump()
	var battle: Node = boss.get_node("WaveSpawner")
	if int(battle.get("_current_wave_index")) < 0:
		battle.call("_start_next_wave")
	var guard: int = 0
	while float(battle.get("battle_time")) < float(battle.get("opening_hostile_delay")) + 0.1 and guard < 2000:
		await _pump()
		guard += 1
	for door: Node in boss.get("door_list"):
		var serial: int = 700000 + door.get_instance_id() % 1000 * 100
		while bool(door.get("initial_blue")) and not bool(door.get("captured")):
			serial += 1
			door.call("accept_support", serial)
	for frame: int in range(6):
		await _pump()
	check(bool(battle.get("completed")) and str(battle.get("completion_reason")) == "doctor", "capturing every blue gate defeats the doctor")
	deadline = Time.get_ticks_msec() + 6000
	var ending: Node = current_scene.get_node_or_null("Chapter4Finale")
	while (ending == null or str(ending.get("phase")) != "gate") and Time.get_ticks_msec() < deadline:
		await _pump()
		ending = current_scene.get_node_or_null("Chapter4Finale")
		var outro: Node = current_scene.get_node_or_null("CampaignDialogue")
		if outro != null:
			outro.call("_on_dialogue_finished")
	check(ending != null and str(ending.get("phase")) == "gate", "doctor defeat opens the central blue gate")
	var squad: Node = current_scene.get_node("MainlineSquad")
	ending.call("_on_entered", (squad.get("members") as Array)[int(squad.get("controlled_index"))])
	deadline = Time.get_ticks_msec() + 6000
	while current_scene.scene_file_path != FINALE_ROOM and Time.get_ticks_msec() < deadline:
		await _pump()
	check(current_scene.scene_file_path == FINALE_ROOM, "central blue gate leads to the finale room")

const FINALE_ROOM: String = "res://scene/chapter5/chapter5_finale.tscn"

## Complete each new initial room through real input and the live platform controller.
func _practice(room: Node) -> void:
	if room.get("start_floor") == null:
		return
	if OS.get_cmdline_user_args().has("--skip-practice"):
		check(bool(room.get_node("LevelGate").get("gate_active")), "initial room can leave without optional practice")
		return
	var floor_number: int = int(room.get("start_floor"))
	var gate: Node = room.get_node("LevelGate")
	if floor_number == 2:
		check(str(room.get("practice_stage")) == "squad" and bool(gate.get("gate_active")), "second-floor squad practice is optional")
		await _key(KEY_Q)
		await _key(KEY_F)
	elif floor_number == 3:
		check(str(room.get("practice_stage")) == "mount" and bool(gate.get("gate_active")), "third-floor platform practice is optional")
		## 章首补给遗物列在搜刮页并暂停战场：玩家先关闭搜刮再练习。
		var flow: Node = room.get_node_or_null("EarlyFloorFlow")
		var loot_ui: Node = flow.get("loot_ui") as Node if flow != null else null
		for frame: int in range(30):
			if loot_ui == null or str(loot_ui.get("phase")) != "closed":
				break
			await process_frame
		if loot_ui != null and str(loot_ui.get("phase")) != "closed":
			loot_ui.call("close_loot")
		var squad: Node = room.get_node("MainlineSquad")
		for attempt: int in range(3):
			if str(_main(room).get("role_id")) == "skullshatterer":
				break
			await _key(KEY_Q)
		var skull: Node2D = _main(room) as Node2D
		check(str(skull.get("role_id")) == "skullshatterer", "Q selects actual Skullshatterer")
		var platform: Node2D = room.get_node("PracticePlatform") as Node2D
		skull.global_position = platform.global_position + Vector2(32, 0)
		await physics_frame
		check(bool(skull.call("request_platform_toggle")), "actual platform accepts Skullshatterer mount")
		for frame: int in range(100):
			if str(room.get("practice_stage")) == "dismount":
				break
			await _pump()
		check(bool(skull.get("is_elevated")) and str(room.get("practice_stage")) == "dismount", "platform occupancy advances the real practice")
		check(bool(gate.get("gate_active")), "optional mounting leaves exit open")
		for frame: int in range(300):
			if float(skull.get("mount_cooldown")) <= 0.0 and float(skull.get("_transition_left")) <= 0.0:
				break
			await _pump()
		check(bool(skull.call("request_platform_toggle")), "actual platform accepts dismount after cooldown")
	for frame: int in range(100):
		if str(room.get("practice_stage")) == "done":
			break
		await _pump()
	check(str(room.get("practice_stage")) == "done" and bool(gate.get("gate_active")), "initial room practice opens real exit: floor %d" % floor_number)
	if floor_number in [2, 4]:
		check(room.get_node_or_null("EarlyFloorFlow") == null, "extra initial room consumes no existing route slot")

## Start from the real first-floor initial room and leave through its proximity exit.
func _start_tutorial() -> void:
	check(change_scene_to_file("res://scene/tutorial.tscn") == OK, "load first-floor initial room")
	for frame: int in range(6):
		await _pump()
	check(not paused, "first initial room starts directly (start screen moved to title_screen)")
	for frame: int in range(400):
		if not bool(current_scene.get("_intro_playing")):
			break
		await _pump()
	check(not bool(current_scene.get("_intro_playing")), "first initial-room title and story finish")
	rooms_seen.append(current_scene.scene_file_path)
	(current_scene.get_node("Player") as Node2D).global_position = current_scene.get("EXIT_POS")
	for frame: int in range(150):
		await _pump()
		if current_scene != null and current_scene.scene_file_path.ends_with("floor1_tutorial_reward.tscn"):
			break
	check(current_scene.scene_file_path.ends_with("floor1_tutorial_reward.tscn"), "new profile leaves the initial room into the newcomer reward room")
	await _settle()
	var gate: Node = current_scene.get_node("LevelGate")
	check(str(gate.get("next_level_path")).ends_with("floor1_1.tscn") or str(gate.get("next_level_path")).ends_with("floor1_2.tscn"), "newcomer reward room leads to the parallel first battle")
	var flow: Node = current_scene.get_node("EarlyFloorFlow")
	var key: String = str(flow.get("loot_key"))
	await _open_chest(current_scene)
	for frame: int in range(400):
		if not bool(flow.get("loot_ui").get("presentation_busy")):
			break
		await _pump()
	check(bool(state.get("campaign_dialogue_seen").get("first_loot_surprise", false)), "W surprise guidance plays when the newcomer chest opens")
	var items: Array = load("res://scene/chapter4/chapter4_rewards.gd").call("items", key)
	check(items.size() == 1 and str(items[0]["kind"]) == "effect", "newcomer chest holds one effect pick")
	var options: Array = load("res://scene/chapter4/chapter4_rewards.gd").call("effect_options", key, str(items[0]["id"]))
	check(options.size() == 3 and options.has("w_surprise_1"), "newcomer effect pick always offers Surprise I")

## Dispose previous acceptance fixtures before another authored navigation map enters the tree.
func _cleanup_scene() -> void:
	paused = false
	if current_scene != null:
		current_scene.queue_free()
		current_scene = null
	await process_frame
	await physics_frame
	await physics_frame
	await create_timer(0.3, true, false, true).timeout

## Traverse complete campaign from first room through final victory.
func _run() -> void:
	Engine.time_scale = 8.0
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--seed="):
			run_seed = int(argument.trim_prefix("--seed="))
		elif argument.begins_with("--branch="):
			branch_mode = int(argument.trim_prefix("--branch="))
		elif argument == "--no-occupation":
			occupy_enabled = false
		elif argument == "--fade":
			root.get_node("RoomFade").set("force_fade", true)
	seed(run_seed)
	root.get_node("SaveManager").set("save_dir", "D:/myproject/_artifacts/campaign_soak/saves_%d" % run_seed)
	print("CAMPAIGN_RUN seed=%d branch=%d occupy=%s fade=%s" % [run_seed, branch_mode, str(occupy_enabled), str(root.get_node("RoomFade").get("force_fade"))])
	state = root.get_node("GameState")
	await _test_reward_title_exit()
	await _cleanup_scene()
	await _test_extreme()
	await _cleanup_scene()
	state.call("reset_run")
	await _start_tutorial()
	if paused and current_scene.get_node_or_null("EarlyFloorFlow") == null:
		current_scene.get_node("UI").call("_start_game")
	await _settle()
	for step: int in range(40):
		var room: Node = current_scene
		if room == null:
			check(false, "room disappeared")
			break
		await _practice(room)
		_record_room()
		if _fourth(room):
			await _occupy(room)
		await _clear_combat(room)
		await _settle()
		await _take_loot(room)
		await _settle()
		if not _fourth(room):
			check(current_scene == room and int(room.get_node("UI").get("_game_state")) != 4, "early floor completion never ends campaign")
		if _fourth(room) and str(room.get("descriptor")["tier"]) == "boss":
			check(bool(room.get("room_cleared")), "final boss controller completes")
			await _finish_finale(room)
			check((state.get("chapter4_route_state")["visited"] as Array).size() == 9, "nine actual fourth-floor rooms")
			await _finish_floor5()
			check(current_scene.scene_file_path == FINALE_ROOM, "campaign reaches the finale room")
			break
		var branch: int = 0
		if branch_mode >= 0:
			var flow: Node = room.get_node_or_null("EarlyFloorFlow")
			var count: int = (room.get("route").call("choices") as Array).size() if _fourth(room) else (flow.get("options") as Array).size() if flow != null else 1
			branch = (rooms_seen.size() + branch_mode) % maxi(1, count)
		if _fourth(room):
			var choices: Array = room.get("route").call("choices")
			for index: int in range(choices.size()):
				if branch_mode < 0 and str(choices[index]["id"]) == "hidden":
					branch = index
		if not await _exit(room, branch):
			break
	check(rooms_seen.has("res://scene/floor2/floor2_start.tscn"), "second-floor initial room traversed")
	check(rooms_seen.has("res://scene/chapter4/chapter4_start.tscn"), "fourth-floor initial room traversed")
	check(int(early_counts[2]) == 6, "six actual second-floor route rooms")
	check(int(early_counts[3]) == 8, "eight actual third-floor route rooms")
	check(rooms_seen.has("res://scene/chapter4/chapter4_shop_floor1.tscn"), "first-floor shop traversed")
	check(rooms_seen.has("res://scene/pompeii_reward.tscn"), "Pompeii preparation reward traversed")
	check(rooms_seen.has("res://scene/chapter3/chapter3_heart.tscn"), "centurion finale traversed")
	check(bool(state.get("kingslayer_unlocked")) and bool(state.get("skullshatterer_unlocked")), "story recruitment persists")
	for story: String in ["floor1_intro", "floor2_intro", "chapter3_outro", "chapter4_intro"]:
		check(bool(state.get("campaign_dialogue_seen").get(story, false)), "actual dialogue completed: " + story)
	for tier: String in (["normal", "hard", "extreme", "reward", "shop", "hidden", "boss"] if branch_mode < 0 else ["normal", "hard", "reward", "shop", "boss"]):
		check(tiers_seen.has(tier), "fourth-floor route covered " + tier)
	check(dialogue_lines > 10, "real dialogue processor advanced story")
	if current_scene.scene_file_path == FINALE_ROOM:
		current_scene.call("begin_run")
		current_scene.call("detonate")
		for frame: int in range(400):
			await _pump()
			if current_scene != null and current_scene.scene_file_path == "res://scene/run_summary.tscn":
				break
		check(current_scene.scene_file_path == "res://scene/run_summary.tscn", "the bomb's white screen opens the victory run summary")
		check(bool((root.get_node("SaveManager").get("pending_summary") as Dictionary).get("victory", false)), "run summary records victory")
		check((state.get("chapter4_route_state") as Dictionary).is_empty() and (state.get("campaign_dialogue_seen") as Dictionary).is_empty(), "new run clears completed routes and dialogue flags")
	print("CAMPAIGN_FLOW_RESULT checks=%d failures=%d rooms=%d dialogue_lines=%d tiers=%s" % [checks, failures, rooms_seen.size(), dialogue_lines, str(tiers_seen)])
	await _cleanup_scene()
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.3, true, false, true).timeout
	quit(0 if failures == 0 else 1)