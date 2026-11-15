## ===== 存档 / 开始界面 / 结算档案 / 设置：真实场景回归 =====
## 用独立的存档目录与设置文件，不碰玩家自己的 user://saves 与 settings.cfg。
## 覆盖：开始界面三人立绘与菜单、新游戏建立进度档案、永久档案与中断局分离、
## 操作指引按存档只播一次、首胜庞贝后开局奖励房改为开局补给三选一、
## 每档独立银行、失败/通关结算后档案保留、改键与特效质量、暂停菜单。
extends "res://_tools/tests/support/test_harness.gd"

const TEST_DIR: String = "user://test_saves"


func _initialize() -> void:
	_run.call_deferred()


## 等场景切换完成并多跑几帧。
func _goto(path: String) -> void:
	check(change_scene_to_file(path) == OK, "load " + path)
	await scene_changed
	for frame: int in range(12):
		await process_frame


func _wait_scene(path: String, seconds: float) -> bool:
	var deadline: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if current_scene != null and current_scene.scene_file_path == path:
			return true
		await process_frame
	return current_scene != null and current_scene.scene_file_path == path


## 房间衔接（渐黑→换场→渐亮）全部结束。
func _wait_fade() -> void:
	await process_frame
	var fade: Node = root.get_node("RoomFade")
	var deadline: int = Time.get_ticks_msec() + 4000
	while bool(fade.get("busy")) and Time.get_ticks_msec() < deadline:
		await process_frame


func _key_event(code: Key) -> InputEventKey:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	return event


## 直接读槽位文件，确认档案里没有任何当局状态。
func _raw_slot(saves: Node, slot: int) -> Dictionary:
	var path: String = str(saves.call("slot_path", slot))
	if not FileAccess.file_exists(path):
		return {}
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	var value: Variant = file.get_var()
	file.close()
	return value as Dictionary if value is Dictionary else {}


## 每档独立银行：路径跟随当前槽位，删除存档一并清掉银行。
func _check_slot_banks(saves: Node) -> void:
	var bank: Script = load("res://scene/economy/shop_progress.gd")
	saves.set("active_slot", 0)
	check(str(bank.call("get_save_path")) == str(saves.call("bank_path", 0)), "bank path follows slot 0")
	check(bool(bank.call("add", 3)) and int(bank.call("balance")) == 3, "slot 0 bank deposit")
	saves.set("active_slot", 1)
	check(int(bank.call("balance")) == 0, "slot 1 bank is independent")
	saves.set("active_slot", -1)
	check(str(bank.call("get_save_path")) == "user://shop_progress.cfg", "no slot keeps dev bank path")
	saves.call("delete_slot", 0)
	check(not FileAccess.file_exists(str(saves.call("bank_path", 0))), "deleting slot removes its bank")


func _run() -> void:
	var saves: Node = root.get_node("SaveManager")
	var settings: Node = root.get_node("GameSettings")
	var state: Node = root.get_node("GameState")
	var unlocks: Node = saves.get_node("PermanentUnlocks")
	saves.set("save_dir", TEST_DIR)
	settings.set("settings_path", "user://test_settings.cfg")
	## 快速关闭菜单：延迟焦点目标在同帧释放，下一帧不得读取已释放的lambda捕获。
	var fleeting_button: Button = Button.new()
	root.add_child(fleeting_button)
	var fleeting_id: int = fleeting_button.get_instance_id()
	MenuStyle.focus_later(fleeting_button)
	fleeting_button.free()
	await process_frame
	await process_frame
	check(not is_instance_id_valid(fleeting_id), "deferred focus tolerates immediate button destruction without engine errors")
	for slot: int in range(5):
		saves.call("delete_slot", slot)

	## 旧版当局存档视为空槽。
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	var legacy: FileAccess = FileAccess.open(str(saves.call("slot_path", 2)), FileAccess.WRITE)
	legacy.store_var({"version": 1, "scene_path": "res://scene/floor1/floor1_0.tscn", "state": {}})
	legacy.close()
	check(not bool(saves.call("has_slot", 2)), "legacy run save is treated as an empty slot")

	## 开始界面：三人立绘、标题与四个菜单项，无存档时读档置灰。
	await _goto("res://scene/title_screen.tscn")
	var title: Node = current_scene
	check(title.is_in_group(&"menu_scene"), "title screen is a menu scene")
	check(title.find_child("Title", true, false) is Label and (title.find_child("Title", true, false) as Label).text == "ARKDAYS!", "title text ARKDAYS!")
	for node_name: String in ["Actor_idle_right", "Actor_idle_down", "Actor_skull"]:
		check(title.find_child(node_name, true, false) != null, "title actor present: " + node_name)
	var kingslayer: Node2D = title.find_child("Actor_idle_right", true, false) as Node2D
	var w: Node2D = title.find_child("Actor_idle_down", true, false) as Node2D
	var skull: Node2D = title.find_child("Actor_skull", true, false) as Node2D
	check(kingslayer.position.x < w.position.x and w.position.x < skull.position.x, "Kingslayer left, W centre, Skullshatterer right")
	for node_name: String in ["Menu_新游戏", "Menu_继续游戏", "Menu_管理存档", "Menu_设置", "Menu_退出游戏"]:
		check(title.find_child(node_name, true, false) is Button, "menu button " + node_name)
	check((title.find_child("Menu_继续游戏", true, false) as Button).disabled, "continue disabled before first run")
	check(int(saves.call("slot_count")) == 5 and int(saves.get("active_slot")) == 0 and bool(saves.call("has_slot", 0)), "first launch automatically creates and selects slot 0")
	check(not PermanentUnlocks.enforced(), "title selection does not enable formal-run tracking")
	title.call("_open_slots")
	await process_frame
	for index: int in range(5):
		check(title.find_child("Slot%d" % index, true, false) is Button, "five visible management slots: %d" % index)
	check((title.find_child("Menu_新游戏", true, false) as Button).disabled, "management locks background new-game button")
	title.call("_choose_slot", 4)
	check(int(saves.get("active_slot")) == 4 and bool(saves.call("has_slot", 4)) and not bool(state.get("run_timer_active")), "creating fifth slot selects without starting")
	check(not bool(saves.call("create_slot", 4)), "cannot overwrite occupied slot by creating")
	check(bool(saves.call("select_slot", 0)), "select initial slot without beginning run")
	title.call("_refresh_menu")
	check(bool(root.get_node("CharacterPanel").call("_title_playing")), "B panel blocked on title")

	## 新游戏 → 建立全新进度档案并进入初始房，出口通往本局抽到的平行图（小试牛刀已移出路线）。
	saves.call("start_new_game", 0)
	check(await _wait_scene("res://scene/tutorial.tscn", 3.0), "new game enters tutorial")
	check(not paused, "tutorial no longer waits on old start screen")
	check(bool(state.get("run_timer_active")), "run timer active after new game")
	check(int(saves.get("active_slot")) == 0, "active slot 0")
	check(bool(saves.call("has_slot", 0)), "new game writes a progress profile")
	var info: Dictionary = saves.call("slot_info", 0) as Dictionary
	check(int(info.get("runs", -1)) == 0 and not bool(info.get("veteran", true)), "fresh profile starts from zero: " + str(info))
	check(int(state.get("originium_ingots")) == 0 and not bool(state.call("has_effect", "w", "surprise")), "fresh profile has no starting perks")
	await _goto("res://scene/floor1/floor1_tutorial_reward.tscn")
	check(str(current_scene.call("_loot_tier")) == "tutorial", "fresh profile keeps the guided effect pick")

	## 操作指引：不再按存档记录判定；剧情模式每局完整播放，战斗模式一律不播；剧情对白两种模式都播。
	check(str(state.get("run_mode")) == "story" and not bool(saves.call("guide_seen", "tutorial")), "story mode plays the tutorial guide")
	saves.call("mark_guide_seen", "tutorial")
	saves.call("mark_guide_seen", "floor1_intro")
	state.call("reset_run")
	state.set("crisis_level", 0)
	check(not bool(saves.call("guide_seen", "tutorial")), "story mode replays guides in every run")
	## 运行期再加载：脚本引用 GameState autoload，不能在测试脚本编译期依赖。
	var dialogue: Script = load("res://scene/systems/campaign_dialogue.gd") as Script
	check(not bool(dialogue.call("has_seen", "floor1_intro")), "CampaignDialogue replays guides in story mode")
	state.set("run_mode", "battle")
	check(bool(dialogue.call("has_seen", "floor1_intro")) and bool(saves.call("guide_seen", "tutorial")), "battle mode never plays operation guides")
	check(not bool(dialogue.call("has_seen", "ch3_intro")), "story dialogue is not an operation guide")
	state.set("run_mode", "story")

	## 永久档案与中断局分离：进入战斗房后文件里没有房间与 GameState 快照。
	state.set("current_level_index", 0)
	await _goto("res://scene/floor1/floor1_0.tscn")
	for frame: int in range(30):
		await process_frame
	var raw: Dictionary = _raw_slot(saves, 0)
	check(not raw.is_empty() and not raw.has("scene_path") and not raw.has("state"), "slot holds progress only, no run snapshot: " + str(raw.keys()))

	## 暂停菜单：Esc 打开、含设置与返回标题。
	var ui: Node = current_scene.get_node("UI")
	ui.call("_pause_game")
	await process_frame
	var pause: Node = ui.get_node("PauseScreen")
	check(paused and bool(pause.call("is_open")), "pause menu opens and pauses")
	for node_name: String in ["Pause_继续游戏", "Pause_设置", "Pause_返回标题"]:
		check(pause.find_child(node_name, true, false) is Button, "pause button " + node_name)
	pause.emit_signal("resume_requested")
	await process_frame
	check(not paused and not bool(pause.call("is_open")), "resume closes pause")

	## 失败：全员倒地 → 1.6 秒后结算；本局清空，进度档案保留并记一次出击。
	state.set("originium_ingots", 17)
	state.set("collectibles", {"C001": 1})
	state.set("run_play_seconds", 90.0)
	ui.call("_show_game_over")
	check(await _wait_scene("res://scene/run_summary.tscn", 4.0), "failure opens run summary")
	var summary: Dictionary = saves.get("pending_summary") as Dictionary
	check(not bool(summary.get("victory", true)), "failure summary not victory")
	check(str(summary.get("room_title", "")) == "小试牛刀" and str(summary.get("floor_label", "")) == "第一层", "failure summary location")
	check(int(summary.get("ingots", 0)) == 17 and (summary.get("collectibles", {}) as Dictionary).has("C001"), "summary captured run data before reset")
	check(bool(saves.call("has_slot", 0)), "failure keeps the progress profile")
	check(not bool(saves.call("can_continue")), "failure removes interrupted-run file")
	info = saves.call("slot_info", 0) as Dictionary
	check(int(info.get("runs", 0)) == 1 and float(info.get("play_seconds", 0.0)) >= 90.0, "failure records a sortie and play time: " + str(info))
	check(int(state.get("originium_ingots")) == 0 and (state.get("collectibles") as Dictionary).is_empty(), "failure resets run state")
	for frame: int in range(10):
		await process_frame
	var dossier: Node = current_scene
	check(dossier.find_child("Card_w", true, false) != null, "summary shows W member card")
	check(dossier.find_child("Summary_再来一局", true, false) is Button and dossier.find_child("Summary_返回标题", true, false) is Button, "summary buttons")
	check(dossier.find_child("Stamp", true, false) != null, "summary stamp")

	## 再来一局：沿用同一份进度档案从初始房开始，指引记录仍在。
	(dossier.find_child("Summary_再来一局", true, false) as Button).emit_signal("pressed")
	check(await _wait_scene("res://scene/tutorial.tscn", 3.0), "restart from summary enters tutorial")
	check(int(saves.get("active_slot")) == 0, "restart keeps slot")
	check(str(state.get("run_mode")) == "story" and not bool(saves.call("guide_seen", "tutorial")), "restart stays in story mode with guides")

	## 首次击败庞贝：之后的开局仍一无所有，开局奖励房改发开局补给三选一。
	check(not bool(saves.call("veteran_start")), "no veteran start before Pompeii")
	PermanentUnlocks.on_boss_defeated("pompeii")
	check(bool(saves.call("veteran_start")), "first Pompeii kill enables veteran start")
	saves.call("return_to_title")
	check(await _wait_scene("res://scene/title_screen.tscn", 3.0), "return to title")
	check(int(saves.get("active_slot")) == 0, "title retains selected slot")
	check(bool((saves.call("slot_info", 0) as Dictionary).get("veteran", false)), "slot info shows Pompeii cleared")
	check(bool(saves.call("load_slot", 0)), "load selects a profile without starting")
	check(not bool(state.get("run_timer_active")), "selecting profile does not start timer")
	saves.call("start_new_game")
	check(await _wait_scene("res://scene/tutorial.tscn", 3.0), "loaded profile starts in tutorial")
	check(not bool(state.call("has_effect", "w", "surprise")) and not bool(state.get("w_bomb_unlocked")), "veteran run starts without 惊喜I")
	check(int(state.get("originium_ingots")) == 0, "veteran run starts without ingots")
	await _goto("res://scene/floor1/floor1_tutorial_reward.tscn")
	check(str(current_scene.call("_loot_tier")) == "opening", "veteran reward room offers the opening choice")

	## 另一个存档是独立的：从零开始，没有指引记录与开局福利。
	saves.call("return_to_title")
	check(await _wait_scene("res://scene/title_screen.tscn", 3.0), "return before creating second profile")
	saves.call("start_new_game", 1)
	check(await _wait_scene("res://scene/tutorial.tscn", 3.0), "slot 1 new game enters tutorial")
	check(not bool(saves.call("veteran_start")) and not bool(saves.call("guide_seen", "tutorial")), "slot 1 profile is independent")
	check(int(state.get("originium_ingots")) == 0, "slot 1 has no veteran ingots")

	## 战斗模式（危机1）：跳过初始教学房，三人组从初次补给出发，开局补给保留惊喜I一项。
	saves.call("return_to_title")
	check(await _wait_scene("res://scene/title_screen.tscn", 3.0), "return before battle-mode run")
	saves.call("start_new_game", 1, 1)
	check(await _wait_scene("res://scene/floor1/floor1_tutorial_reward.tscn", 3.0), "battle mode skips the tutorial room")
	check(str(state.get("run_mode")) == "battle" and int(state.get("crisis_level")) == 1, "crisis 1 starts battle mode")
	check(bool(state.get("kingslayer_unlocked")) and bool(state.get("skullshatterer_unlocked")), "battle mode starts with the full squad")
	check(bool(saves.call("veteran_start")) and str(current_scene.call("_loot_tier")) == "opening", "battle mode always offers the opening choice")
	for frame: int in range(12):
		await physics_frame
	var battle_squad: Node = current_scene.get_node_or_null("MainlineSquad")
	check(battle_squad != null and (battle_squad.get("members") as Array).size() == 3, "battle opening room installs the trio")
	check(str((saves.call("_read_run", 1) as Dictionary).get("scene_path", "")) == "res://scene/floor1/floor1_tutorial_reward.tscn", "battle run checkpoint starts at the opening room")
	saves.call("return_to_title")
	check(await _wait_scene("res://scene/title_screen.tscn", 3.0), "return after battle-mode run")
	await _wait_fade()
	## 旧中断局保存实际进过的关底和入房藏品账本；即使抽签记录不同也要恢复该场景。
	var legacy_battle_room: String = RunMode.BATTLE_ROOT + "chapter3/chapter3_piercer.tscn"
	state.get("chapter4_events")[RunMode.LAYER2_BOSS_KEY] = {"boss": "centurion"}
	check(bool(state.call("claim_collectible_entry_shield", legacy_battle_room)), "legacy battle room records its entry shield")
	check(bool(saves.call("_write_run", legacy_battle_room, "马拉松大赛")), "write a checkpoint with the previous battle path")
	check(bool(saves.call("can_continue", 1)) and bool(saves.call("continue_game")), "old battle checkpoint can continue")
	check(await _wait_scene(RunMode.LAYER2_PIERCER_ROOM, 3.0), "old checkpoint resumes the exact boss in the layer 2 folder")
	check(not bool(state.call("claim_collectible_entry_shield", RunMode.LAYER2_PIERCER_ROOM)), "renamed battle room honours the saved shield claim")
	await _wait_fade()
	saves.call("return_to_title")
	check(await _wait_scene("res://scene/title_screen.tscn", 3.0), "return after resuming the old battle checkpoint")
	saves.call("start_new_game", 1, 0)
	check(await _wait_scene("res://scene/tutorial.tscn", 3.0), "story mode returns to the tutorial room")

	## 通关：结算记录胜利与通关次数。
	await _goto("res://scene/floor1/floor1_0.tscn")
	current_scene.get_node("UI").call("_show_victory")
	check(await _wait_scene("res://scene/run_summary.tscn", 3.0), "victory opens run summary")
	check(bool((saves.get("pending_summary") as Dictionary).get("victory", false)), "victory summary flag")
	check(not bool(saves.call("can_continue")), "victory cannot resume an ended run")
	check(int((saves.call("slot_info", 1) as Dictionary).get("clears", 0)) == 1, "victory records a clear in slot 1")
	saves.call("return_to_title")
	check(await _wait_scene("res://scene/title_screen.tscn", 3.0), "summary returns to title")
	var slot_button_text: String = str(current_scene.call("_slot_text", 1, saves.call("slot_info", 1)))
	check(slot_button_text.contains("通关 1") and slot_button_text.contains("永久解锁"), "slot row shows profile progress: " + slot_button_text)

	## 中断局：真实房间返回标题，重置内存模拟重启后恢复；新局只覆盖本局。
	check(bool(saves.call("select_slot", 0)), "select veteran profile for resume regression")
	saves.call("start_new_game")
	check(await _wait_scene("res://scene/tutorial.tscn", 3.0), "resume setup tutorial")
	await _goto("res://scene/floor1/floor1_0.tscn")
	for frame: int in range(12):
		await physics_frame
	check(bool(saves.call("save_checkpoint")), "room-entry autosave ready")
	var entry_hp: float = float((state.get("room_checkpoint") as Dictionary).get("hp", -1.0))
	state.set("originium_ingots", 23)
	state.set("collectibles", {"C001": 1})
	state.set("chapter4_shops", {"resume_shop": {"bought": [0]}})
	state.set("chapter4_events", {"resume_event": {"done": true}})
	state.set("chapter4_bank_run", {"deposited": 2, "withdrawals": 3})
	state.set("early_floor_route_state", {"floor": 2, "seed_value": 12345})
	(state.get("room_checkpoint") as Dictionary)["early_floor_route"] = {"floor": 2, "seed_value": 12345}
	(state.get("claimed_rewards") as Array).append("resume_reward")
	(state.get("run_unlocks") as Array).append("resume_unlock")
	state.set("run_play_seconds", 123.0)
	state.call("grant_effect", "w_surprise_1")
	var bank: Script = load("res://scene/economy/shop_progress.gd") as Script
	check(bool(bank.call("add", 7)), "resume profile bank seeded")
	saves.call("return_to_title")
	check(await _wait_scene("res://scene/title_screen.tscn", 3.0), "interrupted room returns to title")
	check(bool(saves.call("can_continue")) and int(saves.get("active_slot")) == 0, "interrupted game remains in current slot")
	check(not (current_scene.find_child("Menu_继续游戏", true, false) as Button).disabled, "continue button enabled for interrupted game")
	check(not bool(saves.call("create_slot", 5)) and not bool(saves.call("select_slot", -1)), "invalid slots rejected")
	check(bool(saves.call("select_slot", 4)), "select independent fifth profile")
	check(not bool(saves.call("can_continue")), "new fifth profile has no interrupted game")
	check(bool(saves.call("can_continue", 0)), "switching profiles preserves other interrupted run")
	state.call("reset_run")
	saves.set("active_slot", -1)
	saves.set("_selection_dir", "")
	check(int(saves.call("ensure_active_slot")) == 4, "startup remembers last selected profile from disk")
	check(bool(saves.call("select_slot", 0)), "return to interrupted profile")
	check(bool(bank.call("add", 1)), "simulate bank committed before crash checkpoint")
	check(bool(saves.call("continue_game")), "continue loads saved run from disk")
	check(int(bank.call("balance")) == 7, "resume reconciles bank and wallet to same committed snapshot")
	check(await _wait_scene("res://scene/floor1/floor1_0.tscn", 3.0), "continue rebuilds interrupted room rather than tutorial")
	check(int(state.get("originium_ingots")) == 23 and (state.get("collectibles") as Dictionary).has("C001"), "resume preserves currency and collectibles")
	check((state.get("chapter4_shops") as Dictionary).has("resume_shop") and (state.get("chapter4_events") as Dictionary).has("resume_event"), "resume preserves purchases and event claims")
	check(int((state.get("chapter4_bank_run") as Dictionary).get("withdrawals", 0)) == 3, "resume preserves bank run counters")
	check((state.get("claimed_rewards") as Array).has("resume_reward") and (state.get("run_unlocks") as Array).has("resume_unlock"), "typed string arrays survive serialization: %s / %s" % [str(state.get("claimed_rewards")), str(state.get("run_unlocks"))])
	check(int((state.get("early_floor_route_state") as Dictionary).get("seed_value", 0)) == 12345, "resume retains route seed")
	check(float(state.get("run_play_seconds")) >= 123.0 and bool(state.call("has_effect", "w", "surprise")), "resume keeps elapsed time and effects")
	check(is_equal_approx(float(state.get("player_hp")), entry_hp), "resume uses room-entry health checkpoint")
	for frame: int in range(12):
		await physics_frame
	saves.call("return_to_title")
	check(await _wait_scene("res://scene/title_screen.tscn", 3.0), "second interruption returns to title")
	saves.call("start_new_game")
	check(await _wait_scene("res://scene/tutorial.tscn", 3.0), "new game in current profile starts tutorial")
	check(int(state.get("originium_ingots")) == 0 and (state.get("collectibles") as Dictionary).is_empty(), "new game abandons old run and starts empty")
	check(not bool(saves.call("guide_seen", "tutorial")) and bool(saves.call("veteran_start")) and int(bank.call("balance")) == 7, "new game retains unlocks and bank and replays story guides")
	check(bool(saves.call("can_continue")) and str((saves.call("_read_run", 0) as Dictionary).get("scene_path", "")) == "res://scene/tutorial.tscn", "old interrupted room replaced by new run")
	saves.call("return_to_title")
	check(await _wait_scene("res://scene/title_screen.tscn", 3.0), "new run can be interrupted at initial room")
	## 正式第四层路线与三人小队，启用实际渐黑验证场景初始化后的恢复。
	var route_script: Script = load("res://scene/chapter4/chapter4_route.gd") as Script
	var route: RefCounted = route_script.new() as RefCounted
	route.call("start", 71923)
	var first: Dictionary = (route.call("choices") as Array)[0] as Dictionary
	check(bool(route.call("choose", str(first["id"]))), "prepare actual fourth-floor route")
	state.call("reset_run")
	state.set("chapter4_route_state", route.call("capture"))
	state.set("kingslayer_unlocked", true)
	state.set("skullshatterer_unlocked", true)
	state.set("squad_controlled_role", "kingslayer")
	state.set("squad_formation", "spread")
	state.set("squad_member_states", {"w": {"hp": 2.0, "shield": 0.5}, "kingslayer": {"hp": 1.0, "shield": 1.0}, "skull": {"hp": 2.5, "shield": 0.0}})
	state.set("run_timer_active", true)
	var fourth_path: String = str(first["scene_path"])
	await _goto(fourth_path)
	for frame: int in range(12):
		await physics_frame
	check(not bool(current_scene.get("standalone_preview")), "saved route matches real fourth-floor room")
	var party: Node = current_scene.get_node("MainlineSquad")
	check((party.get("members") as Array).size() == 3, "fourth-floor party has three members before save")
	check(bool(saves.call("save_checkpoint")), "fourth-floor initialized checkpoint saved")
	var before_route: Dictionary = (state.get("chapter4_route_state") as Dictionary).duplicate(true)
	var before_members: Dictionary = (state.get("squad_member_states") as Dictionary).duplicate(true)
	var fade: Node = root.get_node("RoomFade")
	fade.set("force_fade", true)
	saves.call("return_to_title")
	check(await _wait_scene("res://scene/title_screen.tscn", 3.0), "real fade returns fourth-floor room to title")
	await _wait_fade()
	state.call("reset_run")
	check(bool(saves.call("continue_game")), "continue fourth-floor game with real fade")
	check(await _wait_scene(fourth_path, 3.0), "real fade resumes exact fourth-floor map")
	await _wait_fade()
	check(not bool(current_scene.get("standalone_preview")) and state.get("chapter4_route_state") == before_route, "fourth-floor route restored without generating new choices")
	party = current_scene.get_node("MainlineSquad")
	check((party.get("members") as Array).size() == 3 and str(party.get("formation")) == "spread", "resumed party has three members and same formation")
	var controlled: Node = (party.get("members") as Array)[int(party.get("controlled_index"))] as Node
	check(str(controlled.get("role_id")) == "kingslayer", "resumed controlled role matches saved role")
	for member: Node in party.get("members") as Array:
		var role: String = str(member.get("role_id"))
		check(is_equal_approx(float(member.get("current_hp")), float((before_members[role] as Dictionary)["hp"])), "resumed room-entry health for " + role)
	saves.call("return_to_title")
	check(await _wait_scene("res://scene/title_screen.tscn", 3.0), "fourth-floor interruption saved again")
	await _wait_fade()
	fade.set("force_fade", false)
	## 损坏的中断局不影响永久档案，继续按钮所用判断拒绝错误数据。
	var valid_data: Dictionary = saves.call("_read_run", 0) as Dictionary
	var damaged: FileAccess = FileAccess.open(str(saves.call("run_path", 0)), FileAccess.WRITE)
	valid_data["state"] = {"originium_ingots": "bad type"}
	damaged.store_var(valid_data)
	damaged.close()
	check(not bool(saves.call("can_continue")) and bool(saves.call("has_slot", 0)), "malformed interrupted run rejected while profile remains usable")
	check(not bool(saves.call("continue_game")) and int(bank.call("balance")) == 7, "malformed run never mutates profile bank")

	saves.call("delete_slot", 0)
	check(not FileAccess.file_exists(str(saves.call("run_path", 0))) and not bool(saves.call("has_slot", 0)), "delete removes profile and interrupted run")
	check(int(saves.get("active_slot")) != 0, "delete current selects another existing profile")
	for index: int in range(5):
		saves.call("delete_slot", index)
	check(int(saves.get("active_slot")) == -1, "all slots can be deleted in manager")
	check(bool(saves.call("create_slot", 4)), "create works after deleting all slots")
	check(not bool(saves.call("can_continue")), "recreated slot cannot resume deleted run")
	check(not bool(saves.call("continue_game")), "continue with no interrupted run fails safely")
	## 银行隔离测试仍独立建立自己的档案。
	saves.call("create_slot", 0)

	_check_slot_banks(saves)
	unlocks.call("flush")

	## 设置：改键后 InputActions 识别新键、旧键失效；恢复默认。
	settings.call("set_action_key", "switch_member", KEY_T)
	check(InputActions.pressed(_key_event(KEY_T), &"switch_member"), "rebound switch key T recognised")
	check(not InputActions.pressed(_key_event(KEY_Q), &"switch_member"), "old Q no longer switches")
	check(str(settings.call("key_label", "switch_member")) == "T", "key label updates")
	settings.call("set_action_key", "interact", KEY_G)
	var enter: InputEventKey = InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.pressed = true
	check(InputActions.pressed(enter, &"interact"), "interact keeps Enter after rebinding E")
	settings.call("reset_keys")
	check(InputActions.pressed(_key_event(KEY_Q), &"switch_member") and InputActions.pressed(_key_event(KEY_E), &"interact"), "reset restores defaults")
	settings.call("set_fx_quality", 2)
	check(is_equal_approx(float(settings.call("fx_particle_scale")), 0.3), "low fx quality scales particles")
	settings.call("set_fx_quality", 0)
	settings.call("set_music_volume", 0.5)
	var music_bus: int = AudioServer.get_bus_index(&"Music")
	check(music_bus >= 0 and absf(AudioServer.get_bus_volume_db(music_bus) - linear_to_db(0.5)) < 0.01, "music volume applies to Music bus")
	check(AudioServer.get_bus_index(&"SFX") >= 0, "SFX bus exists")
	var bgm: AudioStreamPlayer = root.get_node("AudioManager").get_node("BGM") as AudioStreamPlayer
	check(bgm.bus == &"Music", "BGM routed to Music bus")

	## 结局“不可原谅”：达成后开始界面换曲，删掉达成的存档后恢复原曲。
	saves.call("start_new_game", 1)
	check(await _wait_scene("res://scene/tutorial.tscn", 3.0), "ending run enters tutorial")
	await _wait_fade()
	check(not bool(saves.call("title_theme_unlocked")), "title theme locked before the ending")
	(state.get("chapter4_events") as Dictionary)["run:ending"] = "skull_sacrifice"
	saves.call("end_run", true)
	check(await _wait_scene("res://scene/run_summary.tscn", 4.0), "ending opens run summary")
	await _wait_fade()
	check(bool(saves.call("title_theme_unlocked")), "ending unlocks the title theme")
	var audio_manager: Node = root.get_node("AudioManager")
	check(bgm.stream == audio_manager.get("BGM_TITLE_ENDING") and bgm.playing, "summary already plays the ending theme")
	## 回开始界面走完整渐黑，同一首曲子不淡出、不重播。
	var room_fade: Node = root.get_node("RoomFade")
	room_fade.set("force_fade", true)
	await create_timer(0.3).timeout
	var theme_position: float = bgm.get_playback_position()
	saves.call("return_to_title")
	check(await _wait_scene("res://scene/title_screen.tscn", 3.0), "ending returns to title")
	await _wait_fade()
	room_fade.set("force_fade", false)
	check(bgm.playing and bgm.get_playback_position() > theme_position and absf(bgm.volume_db - float(audio_manager.get("BGM_VOLUME_DB"))) < 0.01, "theme keeps playing into the title")
	check(bgm.stream == audio_manager.get("BGM_TITLE_ENDING") and bgm.playing, "title plays the ending theme")
	check(bool(current_scene.get("_dusk")) and current_scene.find_child("Actor_skull", true, false) == null and current_scene.find_child("Actor_rescue", true, false) != null and current_scene.find_child("Actor_dusk_w", true, false) != null and current_scene.find_child("Actor_idle_down", true, false) != null and current_scene.find_child("Actor_prone_soldier", true, false) != null and current_scene.find_children("Actor_soldier_*", "Node2D", true, false).size() == 3, "title switches to the dusk cast")
	## 切换存档：背景与音乐跟随选中的存档。
	current_scene.call("_choose_slot", 0)
	check(not bool(current_scene.get("_dusk")) and current_scene.find_child("Actor_skull", true, false) != null and current_scene.find_child("Actor_dusk_w", true, false) == null, "other save shows the night title")
	check(bgm.stream == audio_manager.get("BGM_SAFE_RELAXED"), "other save plays the original music")
	current_scene.call("_choose_slot", 1)
	check(bool(current_scene.get("_dusk")) and current_scene.find_child("Actor_dusk_w", true, false) != null, "ending save restores the dusk title")
	check(bgm.stream == audio_manager.get("BGM_TITLE_ENDING"), "ending save restores the theme")
	current_scene.call("_delete_slot", 1)
	check(not bool(saves.call("title_theme_unlocked")) and not bool(current_scene.get("_dusk")), "deleting the ending save returns to the night title")
	check(bgm.stream == audio_manager.get("BGM_SAFE_RELAXED"), "deleting the ending save restores the music")

	print("SAVE_SYSTEM checks=%d failures=%d" % [checks, failures])
	for slot: int in range(5):
		saves.call("delete_slot", slot)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_settings.cfg"))
	paused = false
	if current_scene != null:
		current_scene.queue_free()
		current_scene = null
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.1).timeout
	quit(1 if failures > 0 else 0)
